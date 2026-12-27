#pragma once

#include <QJsonObject>
#include <QList>
#include <QMap>
#include <QNetworkAccessManager>
#include <QNetworkCookieJar>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QString>
#include <QVector>
#include <functional>

class QNetworkReply;

// 持久化到 cookies.json 的 CookieJar（name → value，与旧 Go server 同格式）。
class NeteaseCookieJar : public QNetworkCookieJar {
public:
    explicit NeteaseCookieJar(QObject *parent = nullptr);

    bool loadFromFile(const QString &path);
    bool saveToFile(const QString &path) const;
    void setSimpleCookie(const QString &name, const QString &value);
    QString value(const QString &name) const;
    bool hasCookie(const QString &name) const;
    void removeCookie(const QString &name);
    void clearAll();
};

// weapi 请求客户端：QNetworkAccessManager + CookieJar + 加密 POST / 明文 GET。
// 所有调用都在 GUI 线程（QNAM 所属线程）执行；回调通过 lambda 返回。
class NeteaseWeapi : public QObject {
    Q_OBJECT

public:
    using JsonCallback = std::function<void(const QJsonObject &data, const QString &error)>;

    explicit NeteaseWeapi(QObject *parent = nullptr);
    ~NeteaseWeapi() override;

    NeteaseCookieJar *jar() const { return m_jar; }
    QNetworkAccessManager *nam() const { return m_nam; }

    QString csrfToken() const;
    QString deviceId() const;

    // 启动时调用：从磁盘加载 cookies、补 __csrf/NMTID/os/设备指纹，再访问首页拿其它 cookie
    void initializeCookies(std::function<void()> onFinished = nullptr);

    // 设备指纹（deviceId/os/osver/appver/channel/WNMCID/_ntes_nnid/WEVNSM）
    void ensureDeviceIdentity();

    // 匿名设备注册：POST /weapi/register/anonimous 换取 MUSIC_A（登录类接口的风控凭证）。
    // 已有 MUSIC_A 时直接回调 true；并发调用会合并为一次请求。
    void ensureAnonymousToken(std::function<void(bool)> cb);

    // 导入 MUSIC_U 登录：写 cookie → 访问首页刷新 → 保存 cookies.json
    void importMusicU(const QString &musicU, std::function<void(bool, const QString &)> cb);

    // 退出登录：清除登录 cookie，保留设备指纹 / __csrf / MUSIC_A
    void clearAuthCookies();

    void weapiPost(const QString &path, const QJsonObject &body, JsonCallback cb);
    void simpleGet(const QString &path, JsonCallback cb);
    // 桌面客户端 UA 的明文 GET（/api/... 旧接口，如扫码 unikey / check）
    void desktopGet(const QString &path, JsonCallback cb);

    // eapi：POST https://interface.music.163.com/eapi<endpoint>，AES-128-ECB 加密
    void eapiPost(const QString &endpoint, const QString &innerPath, const QJsonObject &data,
                  JsonCallback cb);

    // 穿戴端（手表）eapi 网关：POST https://interface3.music.163.com/eapi/...（apiPath 为 /api/...）。
    // 用于短信验证码发送与登录：PC 端 /weapi/w/login/cellphone 会触发 -462 人机验证，
    // 穿戴端网关不做该拦截（错误验证码返回 503 验证码错误，可正常登录）。
    void wearablePost(const QString &apiPath, const QJsonObject &params, JsonCallback cb);

    // 下载直链（音频/歌词等）——返回 reply；调用者负责 finished 处理
    QNetworkReply *getRaw(const QString &url, int timeoutMs = 30000);

    void cancelAll();
    int pendingCount() const { return m_replies.size(); }

private:
    void track(QNetworkReply *reply);
    void untrack(QNetworkReply *reply);
    void applyCommonHeaders(class QNetworkRequest &req, bool weapi);
    void syncEapiToMain();
    void prepareEapiJar();
    void startAnonymousAttempt();
    void prepareWearJar();
    void syncWearToMain();
    QString watchDeviceId();

    QNetworkAccessManager *m_nam = nullptr;
    NeteaseCookieJar *m_jar = nullptr;
    QNetworkAccessManager *m_eapiNam = nullptr;
    NeteaseCookieJar *m_eapiJar = nullptr;
    QNetworkAccessManager *m_wearNam = nullptr;
    NeteaseCookieJar *m_wearJar = nullptr;
    QString m_watchDeviceId;
    bool m_anonInFlight = false;
    int m_anonAttempts = 0;
    QVector<std::function<void(bool)>> m_anonWaiters;
    QSet<QNetworkReply *> m_replies;
};

// ---------------------------------------------------------------------------
// 进程内“用户缓存 + 离线模式”存储（user_cache.json）
// 与旧 Go 版一致：离线模式开启 → 只读缓存；关闭 → 先请求上游，失败回退缓存。
// ---------------------------------------------------------------------------
class NeteaseOfflineStore {
public:
    void load();
    void save() const;
    void clear();

    bool offline() const { return m_offline; }
    void setOffline(bool on);

    bool has(const QString &key) const { return m_cache.contains(key); }
    QJsonObject get(const QString &key) const; // 已注入 offline/cachedAt
    void put(const QString &key, const QJsonObject &data);
    int count() const { return m_cache.size(); }

private:
    bool m_offline = false;
    QMap<QString, QJsonObject> m_cache;
};
