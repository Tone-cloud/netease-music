#include "app/NeteaseApi.h"
#include "app/LocalLibrary.h"
#include "app/LoginServer.h"
#include "app/NeteaseDownloads.h"
#include "core/AppPaths.h"

#include <QDebug>
#include <QJSEngine>
#include <QJsonArray>
#include <QPointer>
#include <QTimer>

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

} // namespace

NeteaseApi::NeteaseApi(QJSEngine *engine, QObject *parent) : QObject(parent), m_engine(engine) {
    m_weapi = new NeteaseWeapi(this);
    m_downloads = new NeteaseDownloads(m_weapi, this);
    m_login = new NeteaseLoginServer(m_weapi, this);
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
    m_login->start();
    qInfo() << "[NeteaseApi] in-process backend started, plugin dir:" << netease::pluginDir();
}

void NeteaseApi::shutdown() {
    if (m_shuttingDown) return;
    m_shuttingDown = true;
    if (m_weapi) m_weapi->cancelAll();
    if (m_downloads) m_downloads->shutdown();
    if (m_login) m_login->stop();
}

void NeteaseApi::deliver(const QJSValue &callback, const QJsonObject &data) {
    if (!callback.isCallable() || !m_engine) return;
    callback.call(QJSValueList() << m_engine->toScriptValue(data));
}

void NeteaseApi::deliverBool(const QJSValue &callback, bool value) {
    if (!callback.isCallable()) return;
    callback.call(QJSValueList() << QJSValue(value));
}

void NeteaseApi::deliverFailure(const QJSValue &onSuccess, const QJSValue &onError,
                                const QString &message) {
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
            self->deliver(onSuccess, data);
        } else if (self->m_offline.has(key)) {
            self->deliver(onSuccess, self->m_offline.get(key));
        } else {
            self->deliverFailure(onSuccess, onError, error);
        }
    });
}

// ───────────────────────── 基础 ─────────────────────────

void NeteaseApi::ping(const QJSValue &onSuccess) { deliverBool(onSuccess, true); }

// ───────────────────────── 内容 ─────────────────────────

void NeteaseApi::search(const QString &keywords, const QJSValue &onSuccess,
                        const QJSValue &onError) {
    if (keywords.trimmed().isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("缺少 keywords"));
        return;
    }
    QJsonObject body;
    body.insert(QStringLiteral("s"), keywords);
    body.insert(QStringLiteral("type"), 1);
    body.insert(QStringLiteral("limit"), 30);
    body.insert(QStringLiteral("offset"), 0);
    postJson(QStringLiteral("/weapi/search/get"), body, onSuccess, onError);
}

void NeteaseApi::recommend(const QJSValue &onSuccess, const QJSValue &onError) {
    QJsonObject body;
    body.insert(QStringLiteral("cat"), QStringLiteral("全部"));
    body.insert(QStringLiteral("limit"), 10);
    body.insert(QStringLiteral("offset"), 0);
    body.insert(QStringLiteral("total"), true);
    postJson(QStringLiteral("/weapi/v1/discovery/recommend/resource"), body, onSuccess, onError);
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

void NeteaseApi::importCookies(const QString &musicU, const QJSValue &onSuccess,
                               const QJSValue &onError) {
    QPointer<NeteaseApi> self(this);
    m_weapi->importMusicU(musicU, [self, onSuccess, onError](bool ok, const QString &error) {
        if (!self || self->m_shuttingDown) return;
        if (!ok) {
            self->deliverFailure(onSuccess, onError, error);
            return;
        }
        QJsonObject o;
        o.insert(QStringLiteral("code"), 200);
        o.insert(QStringLiteral("msg"), QStringLiteral("登录成功"));
        self->deliver(onSuccess, o);
    });
}

// ───────────────────────── 下载 / 本地 ─────────────────────────

void NeteaseApi::download(const QJSValue &id, const QString &name, const QString &artist,
                          const QJSValue &withLyrics, const QJSValue &onSuccess,
                          const QJSValue &onError) {
    bool includeLrc = false;
    QJSValue okCb = onSuccess;
    QJSValue errCb = onError;
    if (withLyrics.isCallable()) {
        // 旧版重载：download(id, name, artist, onSuccess, onError)
        errCb = onSuccess;
        okCb = withLyrics;
    } else {
        includeLrc = withLyrics.toBool();
    }

    QPointer<NeteaseApi> self(this);
    m_downloads->downloadSong(
        idToInt64(id), name, artist, QString(), 0, includeLrc,
        [self, okCb](const QJsonObject &result, bool) {
            if (self && !self->m_shuttingDown) self->deliver(okCb, result);
        },
        [self, okCb, errCb](const QString &message) {
            if (self && !self->m_shuttingDown) self->deliverFailure(okCb, errCb, message);
        });
}

void NeteaseApi::cache(const QJSValue &id, const QString &name, const QString &artist,
                       const QJSValue &onSuccess, const QJSValue &onError) {
    QPointer<NeteaseApi> self(this);
    m_downloads->downloadSong(
        idToInt64(id), name, artist, QStringLiteral("cache"), 0, false,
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

void NeteaseApi::batchStart(const QJSValue &songs, const QJSValue &onSuccess,
                            const QJSValue &onError) {
    QVector<NeteaseDownloads::Task> tasks;
    const int n = songs.property(QStringLiteral("length")).toInt();
    for (int i = 0; i < n; ++i) {
        const QJSValue item = songs.property(static_cast<quint32>(i));
        NeteaseDownloads::Task t;
        t.id = idToInt64(item.property(QStringLiteral("id")));
        t.name = item.property(QStringLiteral("name")).toString();
        t.artist = item.property(QStringLiteral("artist")).toString();
        t.folder = item.property(QStringLiteral("folder")).toString();
        tasks.append(t);
    }
    if (tasks.isEmpty()) {
        deliverFailure(onSuccess, onError, QStringLiteral("歌曲列表为空"));
        return;
    }
    m_downloads->startBatch(tasks);
    QJsonObject o;
    o.insert(QStringLiteral("code"), 200);
    o.insert(QStringLiteral("msg"), QStringLiteral("已开始批量下载"));
    o.insert(QStringLiteral("total"), tasks.size());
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

void NeteaseApi::localList(const QJSValue &onSuccess, const QJSValue &onError) {
    Q_UNUSED(onError);
    deliver(onSuccess, netease::local::localList());
}

void NeteaseApi::localDelete(const QString &path, const QJSValue &onSuccess,
                             const QJSValue &onError) {
    Q_UNUSED(onError);
    deliver(onSuccess, netease::local::localDelete(path));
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
