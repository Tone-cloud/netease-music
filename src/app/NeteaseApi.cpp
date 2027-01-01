#include "app/NeteaseApi.h"
#include "app/LocalLibrary.h"
#include "app/NeteaseDownloads.h"
#include "core/AppPaths.h"
#include "core/QrCode.h"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QPointer>
#include <QRegularExpression>
#include <QTimer>
#include <QUrl>
#include <QVariant>

#include <memory>

namespace {

QJsonObject errorObject(const QString &message) {
    QJsonObject o;
    o.insert(QStringLiteral("code"), 500);
    o.insert(QStringLiteral("msg"), message);
    return o;
}

QString idToString(const QJSValue &v) {
    if (v.isString()) return v.toString();
    if (v.isNumber()) return QString::number(static_cast<qint64>(v.toNumber()));
    const QVariant var = v.toVariant();
    return var.toString();
}

qint64 idToInt64(const QJSValue &v, qint64 fallback = 0) {
    if (v.isNumber()) return static_cast<qint64>(v.toNumber());
    if (v.isString()) {
        bool ok = false;
        const qint64 n = v.toString().toLongLong(&ok);
        return ok ? n : fallback;
    }
    return fallback;
}

QJsonValue num(qint64 v) { return QJsonValue(static_cast<double>(v)); }

bool numericIdString(const QJSValue &v, QString &out) {
    out = idToString(v);
    bool ok = false;
    out.toLongLong(&ok);
    return !out.isEmpty() && ok;
}

} // namespace

NeteaseApi::NeteaseApi(QJSEngine *engine, QObject *parent) : QObject(parent), m_engine(engine) {
    m_weapi = new NeteaseWeapi(this);
    m_downloads = new NeteaseDownloads(m_weapi, this);
}

NeteaseApi::~NeteaseApi() { shutdown(); }

void NeteaseApi::start() {
    if (m_started) return;
    m_started = true;

    m_offline.load();
    // 旧版单曲独立目录归并 / 7 天缓存清理：放到事件循环里，不阻塞插件加载
    QTimer::singleShot(0, this, []() {
        netease::local::flattenLegacySongFolders();
        netease::local::cleanOldCache();
    });
    m_weapi->initializeCookies();
    qInfo() << "[NeteaseApi] in-process backend started, plugin dir:" << netease::pluginDir();
}

void NeteaseApi::shutdown() {
    if (m_shuttingDown) return;
    m_shuttingDown = true;
    if (m_weapi) m_weapi->cancelAll();
    if (m_downloads) m_downloads->shutdown();
    m_offline.flush();
}

void NeteaseApi::deliver(QJSValue callback, const QJsonObject &data) {
    if (!callback.isCallable() || !m_engine) return;
    callback.call(QJSValueList() << m_engine->toScriptValue(data));
}

void NeteaseApi::deliverBool(QJSValue callback, bool value) {
    if (!callback.isCallable()) return;
    callback.call(QJSValueList() << QJSValue(value));
}

void NeteaseApi::deliverFailure(QJSValue onSuccess, QJSValue onError, const QString &message) {
    if (onError.isCallable()) {
        onError.call(QJSValueList() << QJSValue(message));
    } else {
        deliver(onSuccess, errorObject(message));
    }
}

void NeteaseApi::postJson(const QString &path, const QJsonObject &body, const QJSValue &onSuccess,
                          const QJSValue &onError) {
    QPointer<NeteaseApi> self(this);
    m_weapi->weapiPost(path, body,
                       [self, onSuccess, onError](const QJsonObject &data, const QString &error) {
                           if (!self || self->m_shuttingDown) return;
                           if (error.isEmpty()) self->deliver(onSuccess, data);
                           else self->deliverFailure(onSuccess, onError, error);
                       });
}

void NeteaseApi::getJson(const QString &path, const QJSValue &onSuccess, const QJSValue &onError) {
    QPointer<NeteaseApi> self(this);
    m_weapi->simpleGet(path, [self, onSuccess, onError](const QJsonObject &data,
                                                      const QString &error) {
        if (!self || self->m_shuttingDown) return;
        if (error.isEmpty()) self->deliver(onSuccess, data);
        else self->deliverFailure(onSuccess, onError, error);
    });
}

void NeteaseApi::serveUserEndpoint(const QString &key,
                                   const std::function<void(NeteaseWeapi::JsonCallback)> &fetch,
                                   const QJSValue &onSuccess, const QJSValue &onError) {
    if (m_offline.offline()) {
        if (!m_offline.has(key)) {
            deliverFailure(onSuccess, onError, QStringLiteral("离线且无缓存数据"));
            return;
        }
        deliver(onSuccess, m_offline.get(key));
        return;
    }
    QPointer<NeteaseApi> self(this);
    fetch([self, key, onSuccess, onError](const QJsonObject &data, const QString &error) {
        if (!self || self->m_shuttingDown) return;
        if (error.isEmpty()) {
            self->m_offline.put(key, data);
            self->scheduleOfflineFlush();
            self->deliver(onSuccess, data);
        } else if (self->m_offline.has(key)) {
            self->deliver(onSuccess, self->m_offline.get(key));
        } else {
            self->deliverFailure(onSuccess, onError, error);
        }
    });
}

void NeteaseApi::scheduleOfflineFlush() {
    if (m_offlineFlushQueued) return;
    m_offlineFlushQueued = true;
    QPointer<NeteaseApi> self(this);
    QTimer::singleShot(0, this, [self]() {
        if (!self) return;
        self->m_offlineFlushQueued = false;
        self->m_offline.flush();
    });
}

// ───────────────────────── 基础 ─────────────────────────

void NeteaseApi::ping(const QJSValue &onSuccess) { deliverBool(onSuccess, true); }

// ───────────────────────── 内容 ─────────────────────────

void NeteaseApi::search(const QString &keywords, const QJSValue &onSuccess,
                        const QJSValue &onError) {
    searchType(keywords, 1, 30, 0, onSuccess, onError);
}

void NeteaseApi::searchType(const QString &keywords, int type, int limit, int offset,
                            const QJSValue &onSuccess, const QJSValue &onError) {
    if (keywords.trimmed().isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 keywords"));
        return;
    }
    if (limit <= 0 || limit > 50) limit = 30;
    if (offset < 0) offset = 0;
    QJsonObject body;
    body.insert(QStringLiteral("s"), keywords);
    body.insert(QStringLiteral("type"), type);
    body.insert(QStringLiteral("limit"), limit);
    body.insert(QStringLiteral("offset"), offset);
    postJson(QStringLiteral("/weapi/search/get"), body, onSuccess, onError);
}

void NeteaseApi::searchHot(const QJSValue &onSuccess, const QJSValue &onError) {
    QJsonObject body;
    body.insert(QStringLiteral("type"), 1111);
    postJson(QStringLiteral("/weapi/search/hot"), body, onSuccess, onError);
}

void NeteaseApi::songDetail(const QString &ids, const QJSValue &onSuccess,
                            const QJSValue &onError) {
    QJsonArray arr;
    const QStringList parts = ids.split(QLatin1Char(','));
    for (const QString &raw : parts) {
        const QString s = raw.trimmed();
        if (s.isEmpty() || s.startsWith(QStringLiteral("local:"))) continue;
        bool ok = false;
        const qint64 id = s.toLongLong(&ok);
        if (!ok || id <= 0) continue;
        QJsonObject item;
        item.insert(QStringLiteral("id"), num(id));
        arr.append(item);
    }
    if (arr.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 ids"));
        return;
    }
    QJsonObject body;
    body.insert(QStringLiteral("c"),
                QString::fromUtf8(QJsonDocument(arr).toJson(QJsonDocument::Compact)));
    postJson(QStringLiteral("/weapi/v3/song/detail"), body, onSuccess, onError);
}

void NeteaseApi::recommend(const QJSValue &onSuccess, const QJSValue &onError) {
    QJsonObject body;
    body.insert(QStringLiteral("cat"), QStringLiteral("全部"));
    body.insert(QStringLiteral("limit"), 10);
    body.insert(QStringLiteral("offset"), 0);
    body.insert(QStringLiteral("total"), true);
    postJson(QStringLiteral("/weapi/v1/discovery/recommend/resource"), body, onSuccess, onError);
}

void NeteaseApi::recommendMore(int offset, const QJSValue &onSuccess, const QJSValue &onError) {
    if (offset < 0) offset = 0;
    QJsonObject body;
    body.insert(QStringLiteral("limit"), 12);
    body.insert(QStringLiteral("offset"), offset);
    body.insert(QStringLiteral("total"), true);
    postJson(QStringLiteral("/weapi/personalized/playlist"), body, onSuccess, onError);
}

void NeteaseApi::dailyRecommend(const QJSValue &onSuccess, const QJSValue &onError) {
    QJsonObject body;
    body.insert(QStringLiteral("limit"), 30);
    body.insert(QStringLiteral("offset"), 0);
    body.insert(QStringLiteral("total"), true);
    postJson(QStringLiteral("/weapi/v2/discovery/recommend/songs"), body, onSuccess, onError);
}

void NeteaseApi::toplist(const QJSValue &onSuccess, const QJSValue &onError) {
    getJson(QStringLiteral("/api/toplist"), onSuccess, onError);
}

void NeteaseApi::topListDetail(const QJSValue &id, const QJSValue &onSuccess,
                               const QJSValue &onError) {
    playlistDetail(id, onSuccess, onError); // 排行榜详情与歌单详情是同一接口
}

void NeteaseApi::playlistDetail(const QJSValue &id, const QJSValue &onSuccess,
                                const QJSValue &onError) {
    const QString sid = idToString(id);
    if (sid.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 id"));
        return;
    }
    QJsonObject body;
    body.insert(QStringLiteral("id"), static_cast<double>(sid.toLongLong()));
    body.insert(QStringLiteral("n"), 1000);
    body.insert(QStringLiteral("s"), 8);
    postJson(QStringLiteral("/weapi/v6/playlist/detail"), body, onSuccess, onError);
}

void NeteaseApi::personalFM(const QJSValue &onSuccess, const QJSValue &onError) {
    postJson(QStringLiteral("/weapi/v1/radio/get"), QJsonObject(), onSuccess, onError);
}

void NeteaseApi::recentSong(const QJSValue &limit, const QJSValue &onSuccess,
                            const QJSValue &onError) {
    QString lim = idToString(limit);
    if (lim.isEmpty() || lim == QLatin1String("0") || lim == QLatin1String("undefined"))
        lim = QStringLiteral("100");
    getJson(QStringLiteral("/api/record/recent/song?limit=") + lim, onSuccess, onError);
}

void NeteaseApi::songUrl(const QJSValue &id, const QJSValue &onSuccess, const QJSValue &onError) {
    const QString sid = idToString(id);
    if (sid.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 id"));
        return;
    }
    QJsonObject body;
    body.insert(QStringLiteral("ids"), QStringLiteral("[") + sid + QStringLiteral("]"));
    body.insert(QStringLiteral("level"), QStringLiteral("standard"));
    body.insert(QStringLiteral("encodeType"), QStringLiteral("mp3"));
    postJson(QStringLiteral("/weapi/song/enhance/player/url/v1"), body, onSuccess, onError);
}

void NeteaseApi::lyric(const QJSValue &id, const QJSValue &onSuccess, const QJSValue &onError) {
    const QString sid = idToString(id);
    if (sid.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 id"));
        return;
    }
    QJsonObject body;
    body.insert(QStringLiteral("id"), static_cast<double>(sid.toLongLong()));
    body.insert(QStringLiteral("lv"), -1);
    body.insert(QStringLiteral("tv"), -1);
    postJson(QStringLiteral("/weapi/song/lyric"), body, onSuccess, onError);
}

void NeteaseApi::lyricFile(const QString &path, const QJSValue &onSuccess,
                           const QJSValue &onError) {
    const QJsonObject r = netease::local::localLyric(path);
    if (r.value(QStringLiteral("code")).toInt() == 200) deliver(onSuccess, r);
    else deliverFailure(onSuccess, onError, r.value(QStringLiteral("msg")).toString());
}

void NeteaseApi::categoryPlaylists(const QString &cat, int limit, int offset,
                                   const QJSValue &onSuccess, const QJSValue &onError) {
    if (limit <= 0 || limit > 50) limit = 30;
    if (offset < 0) offset = 0;
    QJsonObject body;
    body.insert(QStringLiteral("cat"),
                cat.trimmed().isEmpty() ? QStringLiteral("全部") : cat.trimmed());
    body.insert(QStringLiteral("order"), QStringLiteral("hot"));
    body.insert(QStringLiteral("limit"), limit);
    body.insert(QStringLiteral("offset"), offset);
    body.insert(QStringLiteral("total"), true);
    postJson(QStringLiteral("/weapi/playlist/list"), body, onSuccess, onError);
}

void NeteaseApi::artistSongs(const QJSValue &id, const QJSValue &onSuccess,
                             const QJSValue &onError) {
    QString sid;
    if (!numericIdString(id, sid)) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 id"));
        return;
    }
    postJson(QStringLiteral("/weapi/v1/artist/") + sid, QJsonObject(), onSuccess, onError);
}

void NeteaseApi::albumSongs(const QJSValue &id, const QJSValue &onSuccess,
                            const QJSValue &onError) {
    QString sid;
    if (!numericIdString(id, sid)) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 id"));
        return;
    }
    postJson(QStringLiteral("/weapi/v1/album/") + sid, QJsonObject(), onSuccess, onError);
}

// ───────────────────────── 评论 / 喜欢 ─────────────────────────

void NeteaseApi::comments(const QJSValue &songId, int offset, int limit,
                          const QJSValue &beforeTime, const QJSValue &onSuccess,
                          const QJSValue &onError) {
    const QString sid = idToString(songId);
    bool ok = false;
    const qint64 id = sid.toLongLong(&ok);
    if (sid.isEmpty() || !ok || id <= 0) {
        deliverFailure(onSuccess, onError, QStringLiteral("请选择一首在线歌曲"));
        return;
    }
    if (limit <= 0 || limit > 50) limit = 20;
    if (offset < 0) offset = 0;
    const qint64 before = idToInt64(beforeTime, 0);
    QJsonObject body;
    body.insert(QStringLiteral("rid"), num(id));
    body.insert(QStringLiteral("limit"), limit);
    body.insert(QStringLiteral("offset"), offset);
    body.insert(QStringLiteral("beforeTime"), num(before > 0 ? before : 0));
    postJson(QStringLiteral("/weapi/v1/resource/comments/R_SO_4_") + sid, body, onSuccess,
             onError);
}

void NeteaseApi::commentCounts(const QString &ids, const QJSValue &onSuccess,
                               const QJSValue &onError) {
    Q_UNUSED(onError);
    // 评论总数缓存 10 分钟：重复搜索同一批歌曲时不再逐个请求
    static const qint64 kTtlMs = 10 * 60 * 1000;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (m_commentCounts.size() > 512) {
        for (auto it = m_commentCounts.begin(); it != m_commentCounts.end();) {
            if (now - it.value().second >= kTtlMs) it = m_commentCounts.erase(it);
            else ++it;
        }
    }

    QJsonObject counts;
    QStringList pendingIds;
    const QStringList parts = ids.split(QLatin1Char(','));
    for (const QString &raw : parts) {
        const QString s = raw.trimmed();
        bool ok = false;
        const qint64 id = s.toLongLong(&ok);
        if (s.isEmpty() || !ok || id <= 0) continue;
        if (counts.contains(s) || pendingIds.contains(s)) continue;
        const auto hit = m_commentCounts.constFind(s);
        if (hit != m_commentCounts.constEnd() && now - hit.value().second < kTtlMs) {
            counts.insert(s, hit.value().first);
            continue;
        }
        if (pendingIds.size() >= 15) break;
        pendingIds.append(s);
    }
    if (pendingIds.isEmpty()) {
        counts.insert(QStringLiteral("code"), 200);
        deliver(onSuccess, counts);
        return;
    }

    QPointer<NeteaseApi> self(this);
    struct State {
        QJsonObject counts;
        int pending = 0;
    };
    auto state = std::make_shared<State>();
    state->counts = counts;
    state->pending = pendingIds.size();
    for (const QString &s : pendingIds) {
        QJsonObject body;
        body.insert(QStringLiteral("rid"), num(s.toLongLong()));
        body.insert(QStringLiteral("limit"), 1);
        body.insert(QStringLiteral("offset"), 0);
        body.insert(QStringLiteral("beforeTime"), 0);
        m_weapi->weapiPost(
            QStringLiteral("/weapi/v1/resource/comments/R_SO_4_") + s, body,
            [self, state, s, onSuccess](const QJsonObject &data, const QString &error) {
                if (!self || self->m_shuttingDown) return;
                const int total = error.isEmpty() ? data.value(QStringLiteral("total")).toInt(0) : 0;
                state->counts.insert(s, total);
                self->m_commentCounts.insert(
                    s, qMakePair(total, QDateTime::currentMSecsSinceEpoch()));
                state->pending -= 1;
                if (state->pending <= 0) {
                    QJsonObject out = state->counts;
                    out.insert(QStringLiteral("code"), 200);
                    self->deliver(onSuccess, out);
                }
            });
    }
}

void NeteaseApi::commentLike(const QJSValue &songId, const QJSValue &commentId, bool like,
                             const QJSValue &onSuccess, const QJSValue &onError) {
    QString sid;
    const qint64 cid = idToInt64(commentId, 0);
    if (!numericIdString(songId, sid) || cid <= 0) {
        deliverFailure(onSuccess, onError, QStringLiteral("评论参数无效"));
        return;
    }
    QJsonObject body;
    body.insert(QStringLiteral("threadId"), QStringLiteral("R_SO_4_") + sid);
    body.insert(QStringLiteral("commentId"), num(cid));
    postJson(like ? QStringLiteral("/weapi/v1/comment/like")
                  : QStringLiteral("/weapi/v1/comment/unlike"),
             body, onSuccess, onError);
}

void NeteaseApi::commentPost(const QJSValue &songId, const QString &content,
                             const QJSValue &replyId, const QJSValue &onSuccess,
                             const QJSValue &onError) {
    QString sid;
    const QString text = content.trimmed();
    if (!numericIdString(songId, sid)) {
        deliverFailure(onSuccess, onError, QStringLiteral("请选择一首在线歌曲"));
        return;
    }
    if (text.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("评论内容不能为空"));
        return;
    }
    if (text.length() > 140) {
        deliverFailure(onSuccess, onError, QStringLiteral("评论最多 140 字"));
        return;
    }
    const qint64 reply = idToInt64(replyId, 0);
    QJsonObject body;
    body.insert(QStringLiteral("threadId"), QStringLiteral("R_SO_4_") + sid);
    body.insert(QStringLiteral("content"), text);
    if (reply > 0) {
        body.insert(QStringLiteral("commentId"), num(reply));
        postJson(QStringLiteral("/weapi/resource/comments/reply"), body, onSuccess, onError);
    } else {
        postJson(QStringLiteral("/weapi/resource/comments/add"), body, onSuccess, onError);
    }
}

void NeteaseApi::likeList(const QJSValue &uid, const QJSValue &onSuccess,
                          const QJSValue &onError) {
    QString suid;
    if (!numericIdString(uid, suid)) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 uid"));
        return;
    }
    QJsonObject body;
    body.insert(QStringLiteral("uid"), suid);
    postJson(QStringLiteral("/weapi/song/like/get"), body, onSuccess, onError);
}

// ───────────────────────── 账号 ─────────────────────────

void NeteaseApi::loginStatus(const QJSValue &onSuccess, const QJSValue &onError) {
    serveUserEndpoint(
        QStringLiteral("login_status"),
        [this](NeteaseWeapi::JsonCallback cb) {
            m_weapi->weapiPost(QStringLiteral("/weapi/w/nuser/account/get"), QJsonObject(),
                               std::move(cb));
        },
        onSuccess, onError);
}

void NeteaseApi::logout(const QJSValue &onSuccess) {
    m_offline.clear();
    QPointer<NeteaseApi> self(this);
    m_weapi->weapiPost(QStringLiteral("/weapi/logout"), QJsonObject(),
                       [self, onSuccess](const QJsonObject &data, const QString &error) {
        if (!self || self->m_shuttingDown) return;
        self->m_weapi->clearAuthCookies();
        if (!error.isEmpty()) {
            QJsonObject o;
            o.insert(QStringLiteral("code"), 200);
            o.insert(QStringLiteral("offline"), true);
            o.insert(QStringLiteral("msg"), QStringLiteral("离线退出（本地已清除）"));
            self->deliver(onSuccess, o);
        } else {
            self->deliver(onSuccess, data);
        }
    });
}

void NeteaseApi::offlineMode(const QJSValue &onSuccess) {
    QJsonObject o;
    o.insert(QStringLiteral("code"), 200);
    o.insert(QStringLiteral("offline"), m_offline.offline());
    o.insert(QStringLiteral("cachedItems"), m_offline.count());
    deliver(onSuccess, o);
}

void NeteaseApi::setOfflineMode(bool on, const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    m_offline.setOffline(on);
    QJsonObject o;
    o.insert(QStringLiteral("code"), 200);
    o.insert(QStringLiteral("offline"), on);
    deliver(onSuccess, o);
}

void NeteaseApi::userPlaylist(const QJSValue &uid, const QJSValue &onSuccess,
                              const QJSValue &onError) {
    const QString suid = idToString(uid);
    if (suid.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 uid"));
        return;
    }
    serveUserEndpoint(
        QStringLiteral("user_playlist"),
        [this, suid](NeteaseWeapi::JsonCallback cb) {
            QJsonObject body;
            body.insert(QStringLiteral("uid"), static_cast<double>(suid.toLongLong()));
            body.insert(QStringLiteral("limit"), 30);
            body.insert(QStringLiteral("offset"), 0);
            body.insert(QStringLiteral("includeVideo"), true);
            m_weapi->weapiPost(QStringLiteral("/weapi/user/playlist"), body, std::move(cb));
        },
        onSuccess, onError);
}

void NeteaseApi::userDetail(const QJSValue &uid, const QJSValue &onSuccess,
                            const QJSValue &onError) {
    const QString suid = idToString(uid);
    if (suid.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 uid"));
        return;
    }
    serveUserEndpoint(
        QStringLiteral("user_detail"),
        [this, suid](NeteaseWeapi::JsonCallback cb) {
            m_weapi->weapiPost(QStringLiteral("/weapi/v1/user/detail/") + suid, QJsonObject(),
                               std::move(cb));
        },
        onSuccess, onError);
}

void NeteaseApi::userLevel(const QJSValue &onSuccess, const QJSValue &onError) {
    serveUserEndpoint(
        QStringLiteral("user_level"),
        [this](NeteaseWeapi::JsonCallback cb) {
            m_weapi->weapiPost(QStringLiteral("/weapi/user/level"), QJsonObject(), std::move(cb));
        },
        onSuccess, onError);
}

void NeteaseApi::userSubcount(const QJSValue &onSuccess, const QJSValue &onError) {
    postJson(QStringLiteral("/weapi/user/subcount"), QJsonObject(), onSuccess, onError);
}

void NeteaseApi::dailySignin(const QJSValue &onSuccess, const QJSValue &onError) {
    QJsonObject body;
    body.insert(QStringLiteral("type"), 1);
    postJson(QStringLiteral("/weapi/point/dailyTask"), body, onSuccess, onError);
}

void NeteaseApi::scrobble(const QJSValue &id, const QJSValue &sourceid, const QJSValue &time,
                          const QJSValue &onSuccess, const QJSValue &onError) {
    const qint64 songId = idToInt64(id);
    const qint64 srcId = idToInt64(sourceid);
    const qint64 seconds = idToInt64(time);
    QJsonObject play;
    play.insert(QStringLiteral("id"), num(songId));
    play.insert(QStringLiteral("sourceId"), num(srcId));
    play.insert(QStringLiteral("time"), num(seconds));
    play.insert(QStringLiteral("download"), 0);
    play.insert(QStringLiteral("end"), QStringLiteral("ui"));
    play.insert(QStringLiteral("type"), QStringLiteral("song"));
    play.insert(QStringLiteral("wifi"), 0);
    QJsonObject entry;
    entry.insert(QStringLiteral("action"), QStringLiteral("play"));
    entry.insert(QStringLiteral("json"), play);
    QJsonArray logs;
    logs.append(entry);
    QJsonObject body;
    body.insert(QStringLiteral("logs"), logs);
    postJson(QStringLiteral("/weapi/feedback/weblog"), body, onSuccess, onError);
}

void NeteaseApi::like(const QJSValue &id, const QJSValue &likeValue, const QJSValue &onSuccess,
                      const QJSValue &onError) {
    const qint64 songId = idToInt64(id);
    QJsonObject body;
    body.insert(QStringLiteral("alg"), QStringLiteral("itembased"));
    body.insert(QStringLiteral("trackId"), num(songId));
    body.insert(QStringLiteral("like"), likeValue.toBool());
    body.insert(QStringLiteral("time"), 25);
    postJson(QStringLiteral("/weapi/radio/like"), body, onSuccess, onError);
}

// ───────────────────────── 下载 / 本地 ─────────────────────────

void NeteaseApi::download(const QJSValue &id, const QString &name, const QString &artist,
                          const QJSValue &withLyrics, const QString &level,
                          const QJSValue &onSuccess, const QJSValue &onError) {
    const bool includeLrc = withLyrics.toBool();
    QPointer<NeteaseApi> self(this);
    m_downloads->downloadSong(
        idToInt64(id), name, artist, QString(), 0, includeLrc, level,
        [self, onSuccess](const QJsonObject &result, bool) {
            if (self && !self->m_shuttingDown) self->deliver(onSuccess, result);
        },
        [self, onSuccess, onError](const QString &message) {
            if (self && !self->m_shuttingDown) self->deliverFailure(onSuccess, onError, message);
        });
}

void NeteaseApi::cache(const QJSValue &id, const QString &name, const QString &artist,
                       const QJSValue &onSuccess, const QJSValue &onError) {
    QPointer<NeteaseApi> self(this);
    m_downloads->downloadSong(
        idToInt64(id), name, artist, QStringLiteral("cache"), 0, false,
        QStringLiteral("standard"),
        [self, onSuccess](const QJsonObject &result, bool) {
            if (self && !self->m_shuttingDown) self->deliver(onSuccess, result);
        },
        [self, onSuccess, onError](const QString &message) {
            if (self && !self->m_shuttingDown) self->deliverFailure(onSuccess, onError, message);
        });
}

void NeteaseApi::downloadList(const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    deliver(onSuccess, netease::local::downloadsList());
}

QString NeteaseApi::localPathOf(const QVariant &id, const QString &name) {
    QString wantId;
    if (id.type() == QVariant::String) {
        wantId = id.toString().trimmed();
    } else if (id.isValid() && id.canConvert<qlonglong>()) {
        const qlonglong n = id.toLongLong();
        if (n > 0) wantId = QString::number(n);
    }
    const QString wantName = name.trimmed().toLower();
    const QJsonArray files = netease::local::downloadsList().value(QStringLiteral("files")).toArray();
    if (!wantId.isEmpty()) {
        for (const QJsonValue &v : files) {
            const QJsonObject f = v.toObject();
            if (f.value(QStringLiteral("id")).toString().trimmed() == wantId)
                return f.value(QStringLiteral("path")).toString();
        }
    }
    if (!wantName.isEmpty()) {
        for (const QJsonValue &v : files) {
            const QJsonObject f = v.toObject();
            if (f.value(QStringLiteral("name")).toString().trimmed().toLower() == wantName)
                return f.value(QStringLiteral("path")).toString();
        }
    }
    return QString();
}

void NeteaseApi::batchStart(const QJSValue &songs, const QString &level,
                            const QJSValue &onSuccess, const QJSValue &onError) {
    QVector<NeteaseDownloads::Task> tasks;
    const int n = songs.property(QStringLiteral("length")).toInt();
    for (int i = 0; i < n; ++i) {
        const QJSValue item = songs.property(static_cast<quint32>(i));
        NeteaseDownloads::Task t;
        t.id = idToInt64(item.property(QStringLiteral("id")));
        t.name = item.property(QStringLiteral("name")).toString();
        t.artist = item.property(QStringLiteral("artist")).toString();
        t.folder = item.property(QStringLiteral("folder")).toString();
        t.level = level.isEmpty() ? QStringLiteral("standard") : level;
        tasks.append(t);
    }
    if (tasks.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("歌曲列表为空"));
        return;
    }
    const int session = m_downloads->startBatch(tasks);
    if (session <= 0) {
        deliverFailure(onSuccess, onError, QStringLiteral("无法启动批量下载"));
        return;
    }
    QJsonObject o;
    o.insert(QStringLiteral("code"), 200);
    o.insert(QStringLiteral("msg"), QStringLiteral("已开始批量下载"));
    o.insert(QStringLiteral("total"), tasks.size());
    o.insert(QStringLiteral("session"), session);
    o.insert(QStringLiteral("level"), level.isEmpty() ? QStringLiteral("standard") : level);
    deliver(onSuccess, o);
}

void NeteaseApi::batchStatus(const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    deliver(onSuccess, m_downloads->batchStatusJson());
}

void NeteaseApi::batchCancel(const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    m_downloads->cancelBatch();
    QJsonObject o;
    o.insert(QStringLiteral("code"), 200);
    o.insert(QStringLiteral("msg"), QStringLiteral("已取消"));
    deliver(onSuccess, o);
}

void NeteaseApi::transferStatus(const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    deliver(onSuccess, m_downloads->transferStatusJson());
}

void NeteaseApi::pauseDownload(const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    m_downloads->pauseTransfer();
    QJsonObject o;
    o.insert(QStringLiteral("code"), 200);
    o.insert(QStringLiteral("msg"), QStringLiteral("已暂停"));
    deliver(onSuccess, o);
}

void NeteaseApi::resumeDownload(const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    m_downloads->resumeTransfer();
    QJsonObject o;
    o.insert(QStringLiteral("code"), 200);
    o.insert(QStringLiteral("msg"), QStringLiteral("继续下载"));
    deliver(onSuccess, o);
}

void NeteaseApi::localList(const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    deliver(onSuccess, netease::local::localList());
}

void NeteaseApi::localDelete(const QString &path, const QJSValue &onSuccess,
                             const QJSValue &onError) {
    Q_UNUSED(onError);
    deliver(onSuccess, netease::local::localDelete(path));
}

void NeteaseApi::localDeleteMany(const QJSValue &paths, const QJSValue &onSuccess,
                                 const QJSValue &onError) {
    Q_UNUSED(onError);
    QStringList list;
    if (paths.isArray()) {
        const int n = paths.property(QStringLiteral("length")).toInt();
        for (int i = 0; i < n; ++i) {
            const QJSValue item = paths.property(static_cast<quint32>(i));
            if (item.isString()) list.append(item.toString());
            else if (item.isObject()) list.append(item.property(QStringLiteral("path")).toString());
        }
    } else if (paths.isString()) {
        list.append(paths.toString());
    }
    deliver(onSuccess, netease::local::localDeleteMany(list));
}

// ───────────────────────── 搜索历史 ─────────────────────────

void NeteaseApi::getSearchHistory(const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    deliver(onSuccess, netease::local::searchHistoryGet());
}

void NeteaseApi::addSearchHistory(const QString &keyword, const QJSValue &onSuccess,
                                  const QJSValue &onError) {
    Q_UNUSED(onError);
    deliver(onSuccess, netease::local::searchHistoryAdd(keyword));
}

void NeteaseApi::clearSearchHistory(const QJSValue &onSuccess) {
    deliver(onSuccess, netease::local::searchHistoryClear());
}

// ───────────────────────── 扫码 / 短信登录 ─────────────────────────

void NeteaseApi::absorbLoginCookies(const QString &cookieHeader) {
    if (cookieHeader.trimmed().isEmpty()) return;
    const QStringList parts = cookieHeader.split(QLatin1Char(';'));
    for (const QString &raw : parts) {
        const QString part = raw.trimmed();
        const int eq = part.indexOf(QLatin1Char('='));
        if (eq <= 0) continue;
        const QString key = part.left(eq).trimmed();
        const QString value = part.mid(eq + 1).trimmed();
        const QString lower = key.toLower();
        if (lower == QLatin1String("path") || lower == QLatin1String("domain")
            || lower == QLatin1String("expires") || lower == QLatin1String("max-age")
            || lower == QLatin1String("httponly") || lower == QLatin1String("secure")
            || lower == QLatin1String("samesite") || value.isEmpty())
            continue;
        m_weapi->jar()->setSimpleCookie(key, value);
    }
}

void NeteaseApi::saveCookies() {
    m_weapi->jar()->saveToFile(netease::cookiesFile());
}

void NeteaseApi::deliverQr(const QString &unikey, const QJSValue &onSuccess,
                           const QJSValue &onError, const QString &mode) {
    const QString qrUrl = QStringLiteral("https://music.163.com/login?codekey=") + unikey;
    const QString qrPath = QStringLiteral("/tmp/netease-login-qr-%1.bmp").arg(unikey);
    // 111px（37 模块 × 3），在 320×170 上按原始像素显示最清晰
    const QString written = netease::writeQrBmp(qrUrl, qrPath, 3, 2);
    if (written.isEmpty()) {
        qWarning() << "[login] cannot render QR bitmap to" << qrPath;
        deliverFailure(onSuccess, onError, QStringLiteral("二维码生成失败"));
        return;
    }
    QJsonObject o;
    o.insert(QStringLiteral("code"), 200);
    o.insert(QStringLiteral("unikey"), unikey);
    o.insert(QStringLiteral("qrUrl"), qrUrl);
    o.insert(QStringLiteral("qrImage"), QStringLiteral("file://") + written);
    o.insert(QStringLiteral("qrPath"), written);
    o.insert(QStringLiteral("mode"), mode);
    deliver(onSuccess, o);
}

void NeteaseApi::qrStartPlain(const QJSValue &onSuccess, const QJSValue &onError) {
    QPointer<NeteaseApi> self(this);
    const QString path = QStringLiteral("/api/login/qrcode/unikey?type=1&timestamp=%1")
                             .arg(QDateTime::currentMSecsSinceEpoch());
    m_weapi->desktopGet(path, [self, onSuccess, onError](const QJsonObject &resp,
                                                       const QString &err) {
        if (!self || self->m_shuttingDown) return;
        const QString unikey = resp.value(QStringLiteral("unikey")).toString();
        if (!err.isEmpty() || unikey.isEmpty()) {
            QString msg = resp.value(QStringLiteral("message")).toString();
            if (msg.isEmpty()) msg = resp.value(QStringLiteral("msg")).toString();
            if (msg.isEmpty()) msg = err;
            if (msg.isEmpty()) msg = QStringLiteral("获取二维码失败");
            qWarning() << "[login] plain qrcode unikey failed:" << msg;
            self->deliverFailure(onSuccess, onError, msg);
            return;
        }
        self->m_qrMode = QStringLiteral("plain");
        self->deliverQr(unikey, onSuccess, onError, self->m_qrMode);
    });
}

void NeteaseApi::qrLoginStart(const QJSValue &onSuccess, const QJSValue &onError) {
    QPointer<NeteaseApi> self(this);
    // 先做匿名设备注册拿 MUSIC_A：登录类接口缺它会触发风控（-462 / 环境异常）
    m_weapi->ensureAnonymousToken([self, onSuccess, onError](bool ok) {
        if (!self || self->m_shuttingDown) return;
        if (!ok) qWarning() << "[login] anonymous token unavailable, trying QR anyway";
        self->m_qrMode = QStringLiteral("eapi");
        QJsonObject data;
        data.insert(QStringLiteral("type"), 3);
        self->m_weapi->eapiPost(
            QStringLiteral("/login/qrcode/unikey"),
            QStringLiteral("/api/login/qrcode/unikey"), data,
            [self, onSuccess, onError](const QJsonObject &resp, const QString &err) {
                if (!self || self->m_shuttingDown) return;
                QString unikey = resp.value(QStringLiteral("unikey")).toString();
                if (unikey.isEmpty())
                    unikey = resp.value(QStringLiteral("data")).toObject()
                                 .value(QStringLiteral("unikey")).toString();
                if (!err.isEmpty() || unikey.isEmpty()) {
                    QString msg = resp.value(QStringLiteral("message")).toString();
                    if (msg.isEmpty()) msg = err;
                    if (msg.isEmpty()) msg = QStringLiteral("eapi 获取二维码失败");
                    qWarning() << "[login] eapi qrcode unikey failed:" << msg
                               << "-> fallback plain /api";
                    self->qrStartPlain(onSuccess, onError);
                    return;
                }
                self->deliverQr(unikey, onSuccess, onError, self->m_qrMode);
            });
    });
}

void NeteaseApi::qrLoginCheck(const QString &unikey, const QJSValue &onSuccess,
                              const QJSValue &onError) {
    if (unikey.trimmed().isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("请先获取二维码"));
        return;
    }
    QPointer<NeteaseApi> self(this);

    auto handleResult = [self, onSuccess, onError](const QJsonObject &resp, const QString &err) {
        if (!self || self->m_shuttingDown) return;
        if (!err.isEmpty()) {
            self->deliverFailure(onSuccess, onError, err);
            return;
        }
        QJsonObject result = resp;
        QJsonObject data = resp.value(QStringLiteral("data")).toObject();
        int code = resp.value(QStringLiteral("code")).toInt(-1);
        if (code < 0 && data.contains(QStringLiteral("code")))
            code = data.value(QStringLiteral("code")).toInt(-1);
        result.insert(QStringLiteral("code"), code);
        QString msg = resp.value(QStringLiteral("message")).toString();
        if (msg.isEmpty()) msg = resp.value(QStringLiteral("msg")).toString();
        if (msg.isEmpty()) msg = data.value(QStringLiteral("message")).toString();
        if (msg.isEmpty()) msg = data.value(QStringLiteral("msg")).toString();
        if (msg.isEmpty()) msg = data.value(QStringLiteral("blockText")).toString();

        if (code == 803) {
            QString cookie = resp.value(QStringLiteral("cookie")).toString();
            if (cookie.isEmpty()) cookie = data.value(QStringLiteral("cookie")).toString();
            self->absorbLoginCookies(cookie);
            self->saveCookies();
            const bool loggedIn = !self->m_weapi->jar()->value(QStringLiteral("MUSIC_U")).isEmpty();
            if (loggedIn) {
                self->m_offline.setOffline(false);
                msg = msg.isEmpty() ? QStringLiteral("登录成功") : msg;
            } else if (msg.isEmpty() || msg == QLatin1String("授权登录成功")) {
                msg = QStringLiteral("登录信息不完整，请刷新二维码重试");
            }
            result.insert(QStringLiteral("loggedIn"), loggedIn);
            result.insert(QStringLiteral("message"), msg);
            result.insert(QStringLiteral("msg"), msg);
            qInfo() << "[login] QR check 803, loggedIn:" << loggedIn;
        } else {
            result.insert(QStringLiteral("message"), msg);
            result.insert(QStringLiteral("msg"), msg);
        }
        self->deliver(onSuccess, result);
    };

    if (m_qrMode == QLatin1String("plain")) {
        const QString path = QStringLiteral("/api/login/qrcode/client/login?key=%1&type=1&timestamp=%2")
                                 .arg(QString::fromUtf8(QUrl::toPercentEncoding(unikey)))
                                 .arg(QDateTime::currentMSecsSinceEpoch());
        m_weapi->desktopGet(path, handleResult);
        return;
    }

    QJsonObject data;
    data.insert(QStringLiteral("key"), unikey);
    data.insert(QStringLiteral("type"), 3);
    m_weapi->eapiPost(QStringLiteral("/login/qrcode/client/login"),
                      QStringLiteral("/api/login/qrcode/client/login"), data, handleResult);
}

void NeteaseApi::sendSmsCaptcha(const QString &phone, const QJSValue &onSuccess,
                                const QJSValue &onError) {
    const QString p = phone.trimmed();
    static const QRegularExpression re(QStringLiteral("^1[3-9]\\d{9}$"));
    if (!re.match(p).hasMatch()) {
        deliverFailure(onSuccess, onError, QStringLiteral("请输入正确的 11 位手机号"));
        return;
    }
    QPointer<NeteaseApi> self(this);
    // 走穿戴端（手表）eapi 网关：PC 端发码/登录在部分网络会返回 -462 人机验证，
    // 穿戴端网关不触发该风控（无效号码返回 400，正常发码返回 200）。
    QJsonObject params;
    params.insert(QStringLiteral("cellphone"), p);
    params.insert(QStringLiteral("ctcode"), QStringLiteral("86"));
    params.insert(QStringLiteral("secrete"), QStringLiteral("music_middleuser_andrwarelogin"));
    m_weapi->wearablePost(
        QStringLiteral("/api/sms/captcha/sent"), params,
        [self, p, onSuccess, onError](const QJsonObject &resp, const QString &err) {
        if (!self || self->m_shuttingDown) return;
        if (!err.isEmpty()) {
            self->deliverFailure(onSuccess, onError, err);
            return;
        }
        QJsonObject out = resp;
        QString msg = resp.value(QStringLiteral("message")).toString();
        if (msg.isEmpty()) msg = resp.value(QStringLiteral("msg")).toString();
        const QJsonObject data = resp.value(QStringLiteral("data")).toObject();
        if (msg.isEmpty()) msg = data.value(QStringLiteral("message")).toString();
        if (msg.isEmpty()) msg = data.value(QStringLiteral("blockText")).toString();
        if (msg.isEmpty() && resp.contains(QStringLiteral("data"))
            && resp.value(QStringLiteral("data")).isBool()
            && resp.value(QStringLiteral("data")).toBool())
            msg = QStringLiteral("验证码已发送");
        out.insert(QStringLiteral("message"), msg);
        out.insert(QStringLiteral("msg"), msg);
        qInfo() << "[login] wearable captcha_sent code:" << resp.value(QStringLiteral("code")).toInt()
                << "msg:" << msg;
        self->deliver(onSuccess, out);
    });
}

void NeteaseApi::loginBySms(const QString &phone, const QString &captcha,
                            const QJSValue &onSuccess, const QJSValue &onError) {
    const QString p = phone.trimmed();
    const QString code = captcha.trimmed();
    static const QRegularExpression phoneRe(QStringLiteral("^1[3-9]\\d{9}$"));
    if (!phoneRe.match(p).hasMatch()) {
        deliverFailure(onSuccess, onError, QStringLiteral("请输入正确的 11 位手机号"));
        return;
    }
    if (code.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("请输入短信验证码"));
        return;
    }
    QPointer<NeteaseApi> self(this);
    QJsonObject params;
    params.insert(QStringLiteral("phone"), p);
    params.insert(QStringLiteral("countrycode"), QStringLiteral("86"));
    params.insert(QStringLiteral("captcha"), code);
    m_weapi->wearablePost(
        QStringLiteral("/api/login/cellphone"), params,
        [self, onSuccess, onError](const QJsonObject &resp, const QString &err) {
        if (!self || self->m_shuttingDown) return;
        if (!err.isEmpty()) {
            self->deliverFailure(onSuccess, onError, err);
            return;
        }
        QJsonObject out = resp;
        QString msg = resp.value(QStringLiteral("message")).toString();
        if (msg.isEmpty()) msg = resp.value(QStringLiteral("msg")).toString();
        const QJsonObject data = resp.value(QStringLiteral("data")).toObject();
        if (msg.isEmpty()) msg = data.value(QStringLiteral("message")).toString();
        if (msg.isEmpty()) msg = data.value(QStringLiteral("blockText")).toString();
        const int codeInt = resp.value(QStringLiteral("code")).toInt(-1);
        bool loggedIn = false;
        if (codeInt == 200) {
            self->absorbLoginCookies(resp.value(QStringLiteral("cookie")).toString());
            if (self->m_weapi->jar()->value(QStringLiteral("MUSIC_U")).isEmpty()) {
                const QString token = resp.value(QStringLiteral("token")).toString();
                if (!token.isEmpty())
                    self->m_weapi->jar()->setSimpleCookie(QStringLiteral("MUSIC_U"), token);
            }
            self->saveCookies();
            loggedIn = !self->m_weapi->jar()->value(QStringLiteral("MUSIC_U")).isEmpty();
            if (loggedIn) {
                self->m_offline.setOffline(false);
                if (msg.isEmpty()) msg = QStringLiteral("登录成功");
            } else if (msg.isEmpty()) {
                msg = QStringLiteral("登录信息不完整，请重试");
            }
        }
        out.insert(QStringLiteral("loggedIn"), loggedIn);
        out.insert(QStringLiteral("message"), msg);
        out.insert(QStringLiteral("msg"), msg);
        qInfo() << "[login] wearable login code:" << codeInt << "loggedIn:" << loggedIn
                << "msg:" << msg;
        self->deliver(onSuccess, out);
    });
}
