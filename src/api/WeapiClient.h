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

    // 启动时调用：从磁盘加载 cookies、补 __csrf/NMTID/os，再访问首页拿其它 cookie
    void initializeCookies(std::function<void()> onFinished = nullptr);

    // 导入 MUSIC_U 登录：写 cookie → 访问首页刷新 → 保存 cookies.json
    void importMusicU(const QString &musicU, std::function<void(bool, const QString &)> cb);

    // 退出登录：清除本地 cookies（保留机器生成的 __csrf/NMTID/os）
    void clearAuthCookies();

    void weapiPost(const QString &path, const QJsonObject &body, JsonCallback cb);
    void simpleGet(const QString &path, JsonCallback cb);

    // 下载直链（音频/歌词等）——返回 reply；调用者负责 finished 处理
    QNetworkReply *getRaw(const QString &url, int timeoutMs = 30000);

    void cancelAll();
    int pendingCount() const { return m_replies.size(); }

private:
    void track(QNetworkReply *reply);
    void untrack(QNetworkReply *reply);
    void applyCommonHeaders(class QNetworkRequest &req, bool weapi);

    QNetworkAccessManager *m_nam = nullptr;
    NeteaseCookieJar *m_jar = nullptr;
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
