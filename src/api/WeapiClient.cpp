#include "api/WeapiClient.h"
#include "core/AppPaths.h"
#include "core/Crypto.h"

#include <QDateTime>
#include <QDebug>
#include <QFile>
#include <QJsonDocument>
#include <QNetworkCookie>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>

// ───────────────────────── CookieJar ─────────────────────────

NeteaseCookieJar::NeteaseCookieJar(QObject *parent) : QNetworkCookieJar(parent) {}

bool NeteaseCookieJar::loadFromFile(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) return false;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject()) return false;
    const QJsonObject obj = doc.object();
    const QUrl url(QStringLiteral("https://music.163.com"));
    QList<QNetworkCookie> cookies;
    for (auto it = obj.constBegin(); it != obj.constEnd(); ++it) {
        const QString value = it.value().toString();
        if (it.key().isEmpty() || value.isEmpty()) continue;
        QNetworkCookie c(it.key().toUtf8(), value.toUtf8());
        c.setDomain(QStringLiteral(".music.163.com"));
        c.setPath(QStringLiteral("/"));
        cookies.append(c);
    }
    if (!cookies.isEmpty()) setCookiesFromUrl(cookies, url);
    qInfo() << "[cookies] loaded" << cookies.size() << "cookies from" << path;
    return true;
}

bool NeteaseCookieJar::saveToFile(const QString &path) const {
    QJsonObject obj;
    const auto cookies = allCookies();
    for (const QNetworkCookie &c : cookies)
        obj.insert(QString::fromUtf8(c.name()), QString::fromUtf8(c.value()));
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly)) return false;
    f.write(QJsonDocument(obj).toJson(QJsonDocument::Indented));
    return f.commit();
}

void NeteaseCookieJar::setSimpleCookie(const QString &name, const QString &value) {
    QNetworkCookie c(name.toUtf8(), value.toUtf8());
    c.setDomain(QStringLiteral(".music.163.com"));
    c.setPath(QStringLiteral("/"));
    // 同名的旧 cookie 先移除，保证只保留最新值
    QList<QNetworkCookie> kept;
    for (const QNetworkCookie &old : allCookies()) {
        if (QString::fromUtf8(old.name()) != name) kept.append(old);
    }
    kept.append(c);
    setAllCookies(kept);
}

QString NeteaseCookieJar::value(const QString &name) const {
    for (const QNetworkCookie &c : allCookies()) {
        if (QString::fromUtf8(c.name()) == name) return QString::fromUtf8(c.value());
    }
    return QString();
}

bool NeteaseCookieJar::hasCookie(const QString &name) const {
    for (const QNetworkCookie &c : allCookies()) {
        if (QString::fromUtf8(c.name()) == name) return true;
    }
    return false;
}

void NeteaseCookieJar::removeCookie(const QString &name) {
    QList<QNetworkCookie> kept;
    for (const QNetworkCookie &c : allCookies()) {
        if (QString::fromUtf8(c.name()) != name) kept.append(c);
    }
    setAllCookies(kept);
}

void NeteaseCookieJar::clearAll() { setAllCookies(QList<QNetworkCookie>()); }

// ───────────────────────── Weapi ─────────────────────────

NeteaseWeapi::NeteaseWeapi(QObject *parent) : QObject(parent) {
    m_jar = new NeteaseCookieJar(this);
    m_nam = new QNetworkAccessManager(this);
    m_nam->setCookieJar(m_jar); // takes ownership of jar (already parented here)
}

NeteaseWeapi::~NeteaseWeapi() { cancelAll(); }

QString NeteaseWeapi::csrfToken() const {
    const QString a = m_jar->value(QStringLiteral("__csrf"));
    if (!a.isEmpty()) return a;
    return m_jar->value(QStringLiteral("_csrf"));
}

void NeteaseWeapi::applyCommonHeaders(QNetworkRequest &req, bool weapi) {
    req.setRawHeader("User-Agent",
                     "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                     "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36");
    req.setRawHeader("Referer", "https://music.163.com/");
    req.setRawHeader("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8");
    if (weapi) {
        req.setHeader(QNetworkRequest::ContentTypeHeader,
                      QStringLiteral("application/x-www-form-urlencoded"));
        req.setRawHeader("Origin", "https://music.163.com");
        req.setRawHeader("Accept", "application/json, text/plain, */*");
        req.setRawHeader("X-Requested-With", "XMLHttpRequest");
        req.setRawHeader("sec-ch-ua",
                         "\"Not_A Brand\";v=\"8\", \"Chromium\";v=\"120\", \"Google Chrome\";v=\"120\"");
        req.setRawHeader("sec-ch-ua-mobile", "?0");
        req.setRawHeader("sec-ch-ua-platform", "\"Windows\"");
        req.setRawHeader("sec-fetch-dest", "empty");
        req.setRawHeader("sec-fetch-mode", "cors");
        req.setRawHeader("sec-fetch-site", "same-origin");
    } else {
        req.setRawHeader("Accept", "application/json, text/plain, */*");
    }
}

void NeteaseWeapi::track(QNetworkReply *reply) {
    m_replies.insert(reply);
    connect(reply, &QObject::destroyed, this, [this, reply]() { m_replies.remove(reply); });
}

void NeteaseWeapi::untrack(QNetworkReply *reply) { m_replies.remove(reply); }

void NeteaseWeapi::initializeCookies(std::function<void()> onFinished) {
    m_jar->loadFromFile(netease::cookiesFile());
    if (!m_jar->hasCookie(QStringLiteral("__csrf")))
        m_jar->setSimpleCookie(QStringLiteral("__csrf"), netease::randomHex(32));
    if (!m_jar->hasCookie(QStringLiteral("NMTID")))
        m_jar->setSimpleCookie(QStringLiteral("NMTID"), netease::randomAlnum(22));
    if (!m_jar->hasCookie(QStringLiteral("os")))
        m_jar->setSimpleCookie(QStringLiteral("os"), QStringLiteral("pc"));

    QNetworkRequest req(QUrl(QStringLiteral("https://music.163.com/")));
    req.setRawHeader("User-Agent",
                     "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                     "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36");
    req.setRawHeader(
        "Accept",
        "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8");
    req.setRawHeader("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8");
    QNetworkReply *reply = m_nam->get(req);
    track(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, onFinished]() {
        untrack(reply);
        reply->deleteLater();
        m_jar->saveToFile(netease::cookiesFile());
        if (onFinished) onFinished();
    });
}

void NeteaseWeapi::importMusicU(const QString &musicU, std::function<void(bool, const QString &)> cb) {
    if (musicU.isEmpty()) {
        if (cb) cb(false, QStringLiteral("MUSIC_U 不能为空"));
        return;
    }
    m_jar->setSimpleCookie(QStringLiteral("MUSIC_U"), musicU);
    if (!m_jar->hasCookie(QStringLiteral("__csrf")))
        m_jar->setSimpleCookie(QStringLiteral("__csrf"), netease::randomHex(32));
    if (!m_jar->hasCookie(QStringLiteral("NMTID")))
        m_jar->setSimpleCookie(QStringLiteral("NMTID"), netease::randomAlnum(22));
    m_jar->setSimpleCookie(QStringLiteral("os"), QStringLiteral("pc"));

    // 访问首页，让服务器补 __csrf / NMTID 等并验证登录态
    QNetworkRequest req(QUrl(QStringLiteral("https://music.163.com/")));
    req.setRawHeader("User-Agent",
                     "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                     "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36");
    req.setRawHeader("Accept", "text/html,application/xhtml+xml,*/*;q=0.8");
    req.setRawHeader("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8");
    QNetworkReply *reply = m_nam->get(req);
    track(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, cb]() {
        untrack(reply);
        const int http = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        reply->deleteLater();
        m_jar->saveToFile(netease::cookiesFile());
        const bool ok = http >= 200 && http < 500;
        if (cb) cb(ok, ok ? QString() : QStringLiteral("无法连接网易云音乐"));
    });
}

void NeteaseWeapi::clearAuthCookies() {
    const QString csrf = m_jar->value(QStringLiteral("__csrf"));
    const QString nmtid = m_jar->value(QStringLiteral("NMTID"));
    m_jar->clearAll();
    m_jar->setSimpleCookie(QStringLiteral("__csrf"),
                           csrf.isEmpty() ? netease::randomHex(32) : csrf);
    m_jar->setSimpleCookie(QStringLiteral("NMTID"),
                           nmtid.isEmpty() ? netease::randomAlnum(22) : nmtid);
    m_jar->setSimpleCookie(QStringLiteral("os"), QStringLiteral("pc"));
    m_jar->saveToFile(netease::cookiesFile());
}

void NeteaseWeapi::weapiPost(const QString &path, const QJsonObject &body, JsonCallback cb) {
    QJsonObject payload = body;
    const QString csrf = csrfToken();
    if (!csrf.isEmpty()) payload.insert(QStringLiteral("csrf_token"), csrf);

    const QByteArray json = QJsonDocument(payload).toJson(QJsonDocument::Compact);
    QString params, encSecKey;
    netease::weapiEncrypt(QString::fromUtf8(json), &params, &encSecKey);

    QByteArray form;
    form += "params=";
    form += QUrl::toPercentEncoding(params);
    form += "&encSecKey=";
    form += QUrl::toPercentEncoding(encSecKey);

    QNetworkRequest req(QUrl(QStringLiteral("https://music.163.com") + path));
    applyCommonHeaders(req, true);
    req.setTransferTimeout(30000);

    QNetworkReply *reply = m_nam->post(req, form);
    track(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, path, cb]() {
        untrack(reply);
        const QByteArray data = reply->readAll();
        const QNetworkReply::NetworkError err = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();

        if (err != QNetworkReply::NoError) {
            qWarning() << "[weapi]" << path << "network error:" << errStr;
            if (cb) cb(QJsonObject(), errStr);
            return;
        }
        QJsonParseError pe{};
        const QJsonDocument doc = QJsonDocument::fromJson(data, &pe);
        if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
            qWarning() << "[weapi]" << path << "json parse error:" << pe.errorString()
                       << data.left(200);
            if (cb) cb(QJsonObject(), QStringLiteral("响应解析失败"));
            return;
        }
        if (cb) cb(doc.object(), QString());
    });
}

void NeteaseWeapi::simpleGet(const QString &path, JsonCallback cb) {
    QNetworkRequest req(QUrl(QStringLiteral("https://music.163.com") + path));
    applyCommonHeaders(req, false);
    req.setTransferTimeout(30000);

    QNetworkReply *reply = m_nam->get(req);
    track(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, path, cb]() {
        untrack(reply);
        const QByteArray data = reply->readAll();
        const QNetworkReply::NetworkError err = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();
        if (err != QNetworkReply::NoError) {
            qWarning() << "[simpleGet]" << path << "network error:" << errStr;
            if (cb) cb(QJsonObject(), errStr);
            return;
        }
        QJsonParseError pe{};
        const QJsonDocument doc = QJsonDocument::fromJson(data, &pe);
        if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
            qWarning() << "[simpleGet]" << path << "json parse error:" << pe.errorString();
            if (cb) cb(QJsonObject(), QStringLiteral("响应解析失败"));
            return;
        }
        if (cb) cb(doc.object(), QString());
    });
}

QNetworkReply *NeteaseWeapi::getRaw(const QString &url, int timeoutMs) {
    QNetworkRequest req(url);
    req.setRawHeader("User-Agent",
                     "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                     "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36");
    req.setRawHeader("Referer", "https://music.163.com/");
    req.setRawHeader("Accept", "*/*");
    req.setTransferTimeout(timeoutMs);
    QNetworkReply *reply = m_nam->get(req);
    track(reply);
    return reply;
}

void NeteaseWeapi::cancelAll() {
    const auto replies = m_replies;
    for (QNetworkReply *reply : replies) {
        if (reply && reply->isRunning()) reply->abort();
    }
}

// ───────────────────────── Offline store ─────────────────────────

void NeteaseOfflineStore::load() {
    QFile f(netease::userCacheFile());
    if (!f.open(QIODevice::ReadOnly)) return;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject()) return;
    const QJsonObject root = doc.object();
    m_offline = root.value(QStringLiteral("offline")).toBool(false);
    m_cache.clear();
    const QJsonObject cache = root.value(QStringLiteral("cache")).toObject();
    for (auto it = cache.constBegin(); it != cache.constEnd(); ++it) {
        if (it.value().isObject()) m_cache.insert(it.key(), it.value().toObject());
    }
    qInfo() << "[offline] loaded" << m_cache.size() << "cached responses, offline:" << m_offline;
}

void NeteaseOfflineStore::save() const {
    QJsonObject cache;
    for (auto it = m_cache.constBegin(); it != m_cache.constEnd(); ++it)
        cache.insert(it.key(), it.value());
    QJsonObject root;
    root.insert(QStringLiteral("offline"), m_offline);
    root.insert(QStringLiteral("cache"), cache);
    QSaveFile f(netease::userCacheFile());
    if (!f.open(QIODevice::WriteOnly)) return;
    f.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    f.commit();
}

void NeteaseOfflineStore::clear() {
    m_cache.clear();
    m_offline = false;
    save();
}

void NeteaseOfflineStore::setOffline(bool on) {
    m_offline = on;
    save();
}

QJsonObject NeteaseOfflineStore::get(const QString &key) const {
    QJsonObject obj = m_cache.value(key);
    obj.insert(QStringLiteral("offline"), true);
    obj.insert(QStringLiteral("cachedAt"),
               QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm")));
    return obj;
}

void NeteaseOfflineStore::put(const QString &key, const QJsonObject &data) {
    m_cache.insert(key, data);
    save();
}
