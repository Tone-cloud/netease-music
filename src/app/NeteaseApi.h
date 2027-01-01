#pragma once

#include "api/WeapiClient.h"

#include <QHash>
#include <QJSValue>
#include <QJsonObject>
#include <QObject>
#include <QPair>
#include <QString>
#include <QVariant>

class QJSEngine;
class NeteaseDownloads;

// QML 侧的 `ApiClient`（取代旧版走本地 HTTP 的 QML singleton）。
// 由 attach_engine() 通过 rootContext()->setContextProperty("ApiClient", api) 注入，
// 方法名/参数/回调形状与旧 ApiClient.qml 完全一致，QML 页面无需改写调用方式。
class NeteaseApi : public QObject {
    Q_OBJECT

public:
    explicit NeteaseApi(QJSEngine *engine, QObject *parent = nullptr);
    ~NeteaseApi() override;

    void start();    // 事件循环启动后调用：加载 cookies/缓存、归并旧目录、启动登录页
    void shutdown();

    // ── 基础 ──
    Q_INVOKABLE void ping(const QJSValue &onSuccess);

    // ── 内容 ──
    Q_INVOKABLE void search(const QString &keywords, const QJSValue &onSuccess,
                            const QJSValue &onError);
    // 分类搜索：type 1=单曲 10=专辑 100=歌手 1000=歌单
    Q_INVOKABLE void searchType(const QString &keywords, int type, int limit, int offset,
                                const QJSValue &onSuccess, const QJSValue &onError);
    // 热搜词（动态数据源，取代前端硬编码）
    Q_INVOKABLE void searchHot(const QJSValue &onSuccess, const QJSValue &onError);
    // 歌曲详情（评论数、封面等），ids 逗号分隔
    Q_INVOKABLE void songDetail(const QString &ids, const QJSValue &onSuccess,
                                const QJSValue &onError);
    Q_INVOKABLE void recommend(const QJSValue &onSuccess, const QJSValue &onError);
    // 推荐歌单「换一批」：按 offset 拉取新一批个性化歌单
    Q_INVOKABLE void recommendMore(int offset, const QJSValue &onSuccess,
                                   const QJSValue &onError);
    Q_INVOKABLE void dailyRecommend(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void toplist(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void topListDetail(const QJSValue &id, const QJSValue &onSuccess,
                                   const QJSValue &onError);
    Q_INVOKABLE void playlistDetail(const QJSValue &id, const QJSValue &onSuccess,
                                    const QJSValue &onError);
    Q_INVOKABLE void personalFM(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void recentSong(const QJSValue &limit, const QJSValue &onSuccess,
                                const QJSValue &onError);
    Q_INVOKABLE void songUrl(const QJSValue &id, const QJSValue &onSuccess,
                             const QJSValue &onError);
    Q_INVOKABLE void lyric(const QJSValue &id, const QJSValue &onSuccess,
                           const QJSValue &onError);
    Q_INVOKABLE void lyricFile(const QString &path, const QJSValue &onSuccess,
                               const QJSValue &onError);
    // 分类歌单（场景电台：学习/夜晚/驾车/运动…）
    Q_INVOKABLE void categoryPlaylists(const QString &cat, int limit, int offset,
                                       const QJSValue &onSuccess, const QJSValue &onError);
    // 歌手热门歌曲 / 专辑歌曲
    Q_INVOKABLE void artistSongs(const QJSValue &id, const QJSValue &onSuccess,
                                 const QJSValue &onError);
    Q_INVOKABLE void albumSongs(const QJSValue &id, const QJSValue &onSuccess,
                                const QJSValue &onError);

    // ── 评论 / 喜欢 ──
    // 歌曲评论列表（含热评）：offset/limit 分页，beforeTime 用于时间游标
    Q_INVOKABLE void comments(const QJSValue &songId, int offset, int limit,
                              const QJSValue &beforeTime, const QJSValue &onSuccess,
                              const QJSValue &onError);
    // 批量取评论总数（ids 逗号分隔，最多 15 首），回调返回 { code, counts: { "<id>": n } }
    Q_INVOKABLE void commentCounts(const QString &ids, const QJSValue &onSuccess,
                                   const QJSValue &onError);
    Q_INVOKABLE void commentLike(const QJSValue &songId, const QJSValue &commentId, bool like,
                                 const QJSValue &onSuccess, const QJSValue &onError);
    // 发评论 / 回复评论（replyId > 0 时为回复）
    Q_INVOKABLE void commentPost(const QJSValue &songId, const QString &content,
                                 const QJSValue &replyId, const QJSValue &onSuccess,
                                 const QJSValue &onError);
    // 我喜欢的音乐 id 列表
    Q_INVOKABLE void likeList(const QJSValue &uid, const QJSValue &onSuccess,
                              const QJSValue &onError);

    // ── 账号 ──
    Q_INVOKABLE void loginStatus(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void logout(const QJSValue &onSuccess);
    Q_INVOKABLE void offlineMode(const QJSValue &onSuccess);
    Q_INVOKABLE void setOfflineMode(bool on, const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void userPlaylist(const QJSValue &uid, const QJSValue &onSuccess,
                                  const QJSValue &onError);
    Q_INVOKABLE void userDetail(const QJSValue &uid, const QJSValue &onSuccess,
                                const QJSValue &onError);
    Q_INVOKABLE void userLevel(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void userSubcount(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void dailySignin(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void scrobble(const QJSValue &id, const QJSValue &sourceid, const QJSValue &time,
                              const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void like(const QJSValue &id, const QJSValue &like, const QJSValue &onSuccess,
                          const QJSValue &onError);

    // ── 扫码 / 短信登录 ──
    Q_INVOKABLE void qrLoginStart(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void qrLoginCheck(const QString &unikey, const QJSValue &onSuccess,
                                  const QJSValue &onError);
    Q_INVOKABLE void sendSmsCaptcha(const QString &phone, const QJSValue &onSuccess,
                                    const QJSValue &onError);
    Q_INVOKABLE void loginBySms(const QString &phone, const QString &captcha,
                                const QJSValue &onSuccess, const QJSValue &onError);

    // ── 下载 / 本地 ──
    // level: standard(128k) | higher(192k) | exhigh(320k) | lossless(FLAC) |
    //        hires(Hi-Res) | jyeffect(超清母带) | sky(沉浸声) | jymaster(大师)
    Q_INVOKABLE void download(const QJSValue &id, const QString &name, const QString &artist,
                              const QJSValue &withLyrics, const QString &level,
                              const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void cache(const QJSValue &id, const QString &name, const QString &artist,
                           const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void downloadList(const QJSValue &onSuccess, const QJSValue &onError);
    // 同步查已下载文件：优先按歌曲 id，匹配不到再按歌名（切歌时兜底解析本地路径）
    Q_INVOKABLE QString localPathOf(const QVariant &id, const QString &name);
    Q_INVOKABLE void batchStart(const QJSValue &songs, const QString &level,
                                const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void batchStatus(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void batchCancel(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void transferStatus(const QJSValue &onSuccess, const QJSValue &onError);
    // 暂停 / 继续当前下载（单曲或批量当前曲目）
    Q_INVOKABLE void pauseDownload(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void resumeDownload(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void localList(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void localDelete(const QString &path, const QJSValue &onSuccess,
                                 const QJSValue &onError);
    Q_INVOKABLE void localDeleteMany(const QJSValue &paths, const QJSValue &onSuccess,
                                     const QJSValue &onError);

    // ── 搜索历史 ──
    Q_INVOKABLE void getSearchHistory(const QJSValue &onSuccess, const QJSValue &onError);
    Q_INVOKABLE void addSearchHistory(const QString &keyword, const QJSValue &onSuccess,
                                      const QJSValue &onError);
    Q_INVOKABLE void clearSearchHistory(const QJSValue &onSuccess);

private:
    using FetchFn = std::function<void(const NeteaseWeapi::JsonCallback &)>;

    void deliver(QJSValue callback, const QJsonObject &data);
    void deliverBool(QJSValue callback, bool value);
    void deliverFailure(QJSValue onSuccess, QJSValue onError, const QString &message);
    void serveUserEndpoint(const QString &key,
                           const std::function<void(NeteaseWeapi::JsonCallback)> &fetch,
                           const QJSValue &onSuccess, const QJSValue &onError);
    void scheduleOfflineFlush();
    void postJson(const QString &path, const QJsonObject &body, const QJSValue &onSuccess,
                  const QJSValue &onError);
    void getJson(const QString &path, const QJSValue &onSuccess, const QJSValue &onError);

    void qrStartPlain(const QJSValue &onSuccess, const QJSValue &onError);
    void deliverQr(const QString &unikey, const QJSValue &onSuccess, const QJSValue &onError,
                   const QString &mode);
    void absorbLoginCookies(const QString &cookieHeader);
    void saveCookies();

    QJSEngine *m_engine = nullptr;
    NeteaseWeapi *m_weapi = nullptr;
    NeteaseDownloads *m_downloads = nullptr;
    NeteaseOfflineStore m_offline;
    QHash<QString, QPair<int, qint64>> m_commentCounts; // songId → (评论总数, 写入时间 ms)
    QString m_qrMode = QStringLiteral("eapi");
    bool m_started = false;
    bool m_shuttingDown = false;
    bool m_offlineFlushQueued = false;
};
