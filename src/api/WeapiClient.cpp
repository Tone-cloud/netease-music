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
#include <QRandomGenerator>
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

    // eapi 用独立 NAM/CookieJar：android 设备指纹与主 jar 的 os=pc 互不污染
    m_eapiJar = new NeteaseCookieJar(this);
    m_eapiNam = new QNetworkAccessManager(this);
    m_eapiNam->setCookieJar(m_eapiJar);

    // 穿戴端网关（短信登录）：独立 jar，避免手表设备指纹污染主会话
    m_wearJar = new NeteaseCookieJar(this);
    m_wearNam = new QNetworkAccessManager(this);
    m_wearNam->setCookieJar(m_wearJar);
}

NeteaseWeapi::~NeteaseWeapi() { cancelAll(); }

QString NeteaseWeapi::deviceId() const { return m_jar->value(QStringLiteral("deviceId")); }

QString NeteaseWeapi::watchDeviceId() {
    if (!m_watchDeviceId.isEmpty()) return m_watchDeviceId;
    QFile f(netease::watchDeviceIdFile());
    if (f.open(QIODevice::ReadOnly)) {
        const QString saved = QString::fromLatin1(f.readAll()).trimmed();
        if (saved.size() >= 16) {
            m_watchDeviceId = saved;
            return m_watchDeviceId;
        }
    }
    m_watchDeviceId = netease::randomHex(32);
    QFile w(netease::watchDeviceIdFile());
    if (w.open(QIODevice::WriteOnly)) {
        w.write(m_watchDeviceId.toLatin1());
        w.close();
    }
    return m_watchDeviceId;
}

void NeteaseWeapi::prepareWearJar() {
    m_wearJar->clearAll();
    m_wearJar->setSimpleCookie(QStringLiteral("osver"), QStringLiteral("13"));
    m_wearJar->setSimpleCookie(QStringLiteral("appver"), QStringLiteral("2.9.105"));
    m_wearJar->setSimpleCookie(QStringLiteral("versioncode"), QStringLiteral("29105"));
    m_wearJar->setSimpleCookie(QStringLiteral("mobilename"), QStringLiteral("Z9"));
    m_wearJar->setSimpleCookie(QStringLiteral("buildver"), QStringLiteral("1776866597"));
    m_wearJar->setSimpleCookie(QStringLiteral("resolution"), QStringLiteral("360x320"));
    m_wearJar->setSimpleCookie(QStringLiteral("brand"), QStringLiteral("XTC"));
    m_wearJar->setSimpleCookie(QStringLiteral("os"), QStringLiteral("andrwear"));
    m_wearJar->setSimpleCookie(QStringLiteral("channel"), QStringLiteral("xtc-store"));
    m_wearJar->setSimpleCookie(QStringLiteral("deviceId"), watchDeviceId());
    const QStringList shared = {QStringLiteral("MUSIC_U"), QStringLiteral("MUSIC_A"),
                                QStringLiteral("__csrf"), QStringLiteral("NMTID")};
    for (const QString &k : shared) {
        const QString v = m_jar->value(k);
        if (!v.isEmpty()) m_wearJar->setSimpleCookie(k, v);
    }
}

void NeteaseWeapi::syncWearToMain() {
    bool changed = false;
    const QStringList keys = {QStringLiteral("MUSIC_U"), QStringLiteral("MUSIC_A"),
                              QStringLiteral("__csrf"), QStringLiteral("NMTID")};
    for (const QString &k : keys) {
        if (!m_wearJar->hasCookie(k)) continue;
        const QString v = m_wearJar->value(k);
        if (!v.isEmpty() && m_jar->value(k) != v) {
            m_jar->setSimpleCookie(k, v);
            changed = true;
        }
    }
    if (changed) m_jar->saveToFile(netease::cookiesFile());
}

QString NeteaseWeapi::csrfToken() const {
    const QString a = m_jar->value(QStringLiteral("__csrf"));
    if (!a.isEmpty()) return a;
    return m_jar->value(QStringLiteral("_csrf"));
}

void NeteaseWeapi::ensureDeviceIdentity() {
    if (m_jar->value(QStringLiteral("deviceId")).isEmpty())
        m_jar->setSimpleCookie(QStringLiteral("deviceId"), netease::randomHex(52));
    if (m_jar->value(QStringLiteral("os")).isEmpty())
        m_jar->setSimpleCookie(QStringLiteral("os"), QStringLiteral("pc"));
    if (m_jar->value(QStringLiteral("osver")).isEmpty())
        m_jar->setSimpleCookie(QStringLiteral("osver"), QStringLiteral("10"));
    if (m_jar->value(QStringLiteral("appver")).isEmpty())
        m_jar->setSimpleCookie(QStringLiteral("appver"), QStringLiteral("2.10.2.200154"));
    if (m_jar->value(QStringLiteral("channel")).isEmpty())
        m_jar->setSimpleCookie(QStringLiteral("channel"), QStringLiteral("netease"));
    if (m_jar->value(QStringLiteral("WNMCID")).isEmpty())
        m_jar->setSimpleCookie(QStringLiteral("WNMCID"), netease::randomAlnum(20));
    if (m_jar->value(QStringLiteral("_ntes_nnid")).isEmpty()) {
        m_jar->setSimpleCookie(
            QStringLiteral("_ntes_nnid"),
            netease::randomHex(32) + QLatin1Char(',')
                + QString::number(QDateTime::currentMSecsSinceEpoch()));
    }
    if (m_jar->value(QStringLiteral("WEVNSM")).isEmpty())
        m_jar->setSimpleCookie(QStringLiteral("WEVNSM"), QStringLiteral("1.0.0"));
}

void NeteaseWeapi::ensureAnonymousToken(std::function<void(bool)> cb) {
    if (!m_jar->value(QStringLiteral("MUSIC_A")).isEmpty()) {
        if (cb) cb(true);
        return;
    }
    if (cb) m_anonWaiters.append(cb);
    if (m_anonInFlight) return; // 已有请求在途，合并等待
    m_anonInFlight = true;
    m_anonAttempts = 0;
    startAnonymousAttempt();
}

void NeteaseWeapi::startAnonymousAttempt() {
    // 每次尝试都用新的 deviceId：随机 deviceId 约有概率被网易云拒绝（code 400），重试一次通常就好
    ensureDeviceIdentity();
    if (m_anonAttempts > 0) {
        m_jar->setSimpleCookie(QStringLiteral("deviceId"), netease::randomHex(52));
        m_jar->removeCookie(QStringLiteral("MUSIC_A"));
    }
    ++m_anonAttempts;
    QJsonObject body;
    body.insert(QStringLiteral("username"), netease::anonymousUsername(deviceId()));
    weapiPost(QStringLiteral("/weapi/register/anonimous"), body,
              [this](const QJsonObject &data, const QString &err) {
        bool ok = err.isEmpty();
        QString msg = err;
        if (ok) {
            if (m_jar->value(QStringLiteral("MUSIC_A")).isEmpty()) {
                const QString token = data.value(QStringLiteral("token")).toString();
                if (!token.isEmpty()) m_jar->setSimpleCookie(QStringLiteral("MUSIC_A"), token);
            }
            if (m_jar->value(QStringLiteral("MUSIC_A")).isEmpty()) {
                ok = false;
                msg = QStringLiteral("匿名注册未返回 MUSIC_A (code=%1 %2)")
                          .arg(data.value(QStringLiteral("code")).toInt())
                          .arg(data.value(QStringLiteral("message")).toString());
            }
        }
        if (ok) {
            m_anonInFlight = false;
            m_jar->saveToFile(netease::cookiesFile());
            qInfo() << "[identity] anonymous device token (MUSIC_A) acquired on attempt" << m_anonAttempts;
            auto waiters = m_anonWaiters;
            m_anonWaiters.clear();
            for (auto &w : waiters) { if (w) w(true); }
            return;
        }
        if (m_anonAttempts < 5) {
            qWarning() << "[identity] register anonymous failed (attempt" << m_anonAttempts
                       << "):" << msg << "- retrying with new deviceId";
            startAnonymousAttempt();
            return;
        }
        m_anonInFlight = false;
        qWarning() << "[identity] register anonymous failed after" << m_anonAttempts
                   << "attempts:" << msg;
        auto waiters = m_anonWaiters;
        m_anonWaiters.clear();
        for (auto &w : waiters) { if (w) w(false); }
    });
}

void NeteaseWeapi::prepareEapiJar() {
    // 从主 jar 带过去登录态与设备标识
    const QStringList keys = {QStringLiteral("deviceId"),   QStringLiteral("__csrf"),
                              QStringLiteral("NMTID"),      QStringLiteral("MUSIC_A"),
                              QStringLiteral("WNMCID"),     QStringLiteral("_ntes_nnid"),
                              QStringLiteral("WEVNSM")};
    for (const QString &k : keys) {
        const QString v = m_jar->value(k);
        if (!v.isEmpty()) m_eapiJar->setSimpleCookie(k, v);
    }
    m_eapiJar->setSimpleCookie(QStringLiteral("os"), QStringLiteral("android"));
    m_eapiJar->setSimpleCookie(QStringLiteral("osver"), QStringLiteral("13"));
    m_eapiJar->setSimpleCookie(QStringLiteral("appver"), QStringLiteral("8.7.01"));
    m_eapiJar->setSimpleCookie(QStringLiteral("channel"), QStringLiteral("netease"));
}

void NeteaseWeapi::syncEapiToMain() {
    // 只回写登录态相关 cookie，不把 android 指纹覆盖到主 jar
    const QStringList keys = {QStringLiteral("MUSIC_U"), QStringLiteral("__csrf"),
                              QStringLiteral("NMTID"),   QStringLiteral("MUSIC_A"),
                              QStringLiteral("deviceId"), QStringLiteral("WNMCID"),
                              QStringLiteral("_ntes_nnid"), QStringLiteral("WEVNSM")};
    bool changed = false;
    for (const QString &k : keys) {
        if (!m_eapiJar->hasCookie(k)) continue;
        const QString v = m_eapiJar->value(k);
        if (m_jar->value(k) != v) {
            m_jar->setSimpleCookie(k, v);
            changed = true;
        }
    }
    if (changed) m_jar->saveToFile(netease::cookiesFile());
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
    ensureDeviceIdentity();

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
    ensureDeviceIdentity();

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
    // 登出只清用户登录态；设备指纹与匿名令牌 MUSIC_A 要保留（否则下一次登录会被风控）
    const QStringList keep = {QStringLiteral("__csrf"),  QStringLiteral("NMTID"),
                              QStringLiteral("os"),      QStringLiteral("osver"),
                              QStringLiteral("appver"),  QStringLiteral("channel"),
                              QStringLiteral("deviceId"), QStringLiteral("WNMCID"),
                              QStringLiteral("_ntes_nnid"), QStringLiteral("WEVNSM"),
                              QStringLiteral("MUSIC_A")};
    QMap<QString, QString> saved;
    for (const QString &k : keep) saved.insert(k, m_jar->value(k));
    m_jar->clearAll();
    for (auto it = saved.constBegin(); it != saved.constEnd(); ++it) {
        if (!it.value().isEmpty()) m_jar->setSimpleCookie(it.key(), it.value());
    }
    ensureDeviceIdentity();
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

void NeteaseWeapi::desktopGet(const QString &path, JsonCallback cb) {
    QNetworkRequest req(QUrl(QStringLiteral("https://music.163.com") + path));
    req.setRawHeader(
        "User-Agent",
        "Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) "
        "Safari/537.36 Chrome/91.0.4472.164 NeteaseMusicDesktop/2.10.2.200154");
    req.setRawHeader("Referer", "https://music.163.com/");
    req.setRawHeader("Origin", "https://music.163.com");
    req.setRawHeader("Accept", "application/json, text/plain, */*");
    req.setRawHeader("Accept-Language", "zh-CN,zh;q=0.9,en;q=0.8");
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
            qWarning() << "[desktopGet]" << path << "network error:" << errStr;
            if (cb) cb(QJsonObject(), errStr);
            return;
        }
        QJsonParseError pe{};
        const QJsonDocument doc = QJsonDocument::fromJson(data, &pe);
        if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
            qWarning() << "[desktopGet]" << path << "json parse error:" << pe.errorString();
            if (cb) cb(QJsonObject(), QStringLiteral("响应解析失败"));
            return;
        }
        if (cb) cb(doc.object(), QString());
    });
}

void NeteaseWeapi::eapiPost(const QString &endpoint, const QString &innerPath,
                            const QJsonObject &data, JsonCallback cb) {
    prepareEapiJar();

    QJsonObject header;
    header.insert(QStringLiteral("os"), QStringLiteral("android"));
    header.insert(QStringLiteral("appver"), QStringLiteral("8.7.01"));
    header.insert(QStringLiteral("versioncode"), QStringLiteral("140"));
    header.insert(QStringLiteral("deviceId"), deviceId());
    header.insert(QStringLiteral("buildver"),
                  QString::number(QDateTime::currentSecsSinceEpoch()));
    header.insert(QStringLiteral("resolution"), QStringLiteral("1920x1080"));
    header.insert(QStringLiteral("__csrf"), csrfToken());
    header.insert(QStringLiteral("osver"), QStringLiteral("13"));
    header.insert(QStringLiteral("channel"), QStringLiteral("netease"));
    header.insert(QStringLiteral("requestId"),
                  QString::number(QDateTime::currentMSecsSinceEpoch()) + QStringLiteral("_0001"));

    QJsonObject payload = data;
    payload.insert(QStringLiteral("header"), header);
    const QByteArray text = QJsonDocument(payload).toJson(QJsonDocument::Compact);

    const QString digest = netease::md5Hex(QByteArrayLiteral("nobody") + innerPath.toUtf8()
                                           + QByteArrayLiteral("use") + text
                                           + QByteArrayLiteral("md5forencrypt"));
    const QByteArray plain = innerPath.toUtf8() + QByteArrayLiteral("-36cd479b6b5-") + text
                             + QByteArrayLiteral("-36cd479b6b5-") + digest.toUtf8();
    const QString params = netease::aesEcbEncryptHex(plain, QByteArrayLiteral("e82ckenh8dichen8"));
    QByteArray form = QByteArrayLiteral("params=") + QUrl::toPercentEncoding(params);

    QNetworkRequest req(QUrl(QStringLiteral("https://interface.music.163.com/eapi") + endpoint));
    req.setHeader(QNetworkRequest::ContentTypeHeader,
                  QStringLiteral("application/x-www-form-urlencoded"));
    req.setRawHeader(
        "User-Agent",
        "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/124.0 Mobile Safari/537.36");
    req.setRawHeader("Referer", "https://music.163.com");
    req.setRawHeader("Accept", "application/json, text/plain, */*");
    req.setTransferTimeout(30000);

    QNetworkReply *reply = m_eapiNam->post(req, form);
    track(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, endpoint, cb]() {
        untrack(reply);
        const QByteArray data = reply->readAll();
        const QNetworkReply::NetworkError err = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();
        syncEapiToMain();

        if (err != QNetworkReply::NoError) {
            qWarning() << "[eapi]" << endpoint << "network error:" << errStr;
            if (cb) cb(QJsonObject(), errStr);
            return;
        }
        QJsonParseError pe{};
        const QJsonDocument doc = QJsonDocument::fromJson(data, &pe);
        if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
            qWarning() << "[eapi]" << endpoint << "parse error:" << pe.errorString()
                       << data.left(200);
            if (cb) cb(QJsonObject(), QStringLiteral("响应解析失败"));
            return;
        }
        if (cb) cb(doc.object(), QString());
    });
}

void NeteaseWeapi::wearablePost(const QString &apiPath, const QJsonObject &params, JsonCallback cb) {
    prepareWearJar();

    QJsonObject header;
    header.insert(QStringLiteral("osver"), QStringLiteral("13"));
    header.insert(QStringLiteral("appver"), QStringLiteral("2.9.105"));
    header.insert(QStringLiteral("versioncode"), QStringLiteral("29105"));
    header.insert(QStringLiteral("mobilename"), QStringLiteral("Z9"));
    header.insert(QStringLiteral("distributeChannel"),
                  QStringLiteral("andrwear${\"channel\":\"xtc-store\"}"));
    header.insert(QStringLiteral("buildver"), QStringLiteral("1776866597"));
    header.insert(QStringLiteral("resolution"), QStringLiteral("360x320"));
    header.insert(QStringLiteral("brand"), QStringLiteral("XTC"));
    header.insert(QStringLiteral("os"), QStringLiteral("andrwear"));
    header.insert(QStringLiteral("channel"), QStringLiteral("xtc-store"));
    header.insert(QStringLiteral("deviceId"), watchDeviceId());
    header.insert(QStringLiteral("requestId"),
                  QString::number(QDateTime::currentMSecsSinceEpoch()) + QLatin1Char('_')
                      + QString::number(1000 + QRandomGenerator::global()->bounded(9000)));
    for (const QString &k : {QStringLiteral("MUSIC_U"), QStringLiteral("MUSIC_A"),
                             QStringLiteral("__csrf")}) {
        const QString v = m_jar->value(k);
        if (!v.isEmpty()) header.insert(k, v);
    }

    QJsonObject payload = params;
    payload.insert(QStringLiteral("header"), header);
    payload.insert(QStringLiteral("e_r"), QStringLiteral("true"));
    const QByteArray text = QJsonDocument(payload).toJson(QJsonDocument::Compact);

    // 签名使用未改写的 /api/... 路径（与参考实现一致）
    const QString digest = netease::md5Hex(QByteArrayLiteral("nobody") + apiPath.toUtf8()
                                           + QByteArrayLiteral("use") + text
                                           + QByteArrayLiteral("md5forencrypt"));
    const QByteArray plain = apiPath.toUtf8() + QByteArrayLiteral("-36cd479b6b5-") + text
                             + QByteArrayLiteral("-36cd479b6b5-") + digest.toUtf8();
    const QString paramsEnc = netease::aesEcbEncryptHex(plain, QByteArrayLiteral("e82ckenh8dichen8"));
    const QByteArray form = QByteArrayLiteral("params=") + QUrl::toPercentEncoding(paramsEnc);

    QString endpoint = apiPath;
    endpoint.replace(0, 5, QStringLiteral("/eapi/"));
    QNetworkRequest req(QUrl(QStringLiteral("https://interface3.music.163.com") + endpoint));
    req.setHeader(QNetworkRequest::ContentTypeHeader,
                  QStringLiteral("application/x-www-form-urlencoded"));
    req.setRawHeader(
        "User-Agent",
        "NeteaseMusic/2.9.105.1776866597(29105);Dalvik/2.1.0 (Linux; U; Android 13; Z9 "
        "Build/OPM1.171019.026)");
    req.setRawHeader("cmpageid", "WatchMergePlayerActivity");
    req.setRawHeader("mconfig-info",
                     "{\"IuRPVVmc3WWul9fT\":{\"version\":\"135168\",\"appver\":\"2.9.105\"}}");
    // 要求明文响应：穿戴端 e_r 响应在 gzip 下是二进制密文，identity 时直接返回 JSON
    req.setRawHeader("Accept-Encoding", "identity");
    req.setRawHeader("Accept", "application/json");
    req.setTransferTimeout(30000);

    QNetworkReply *reply = m_wearNam->post(req, form);
    track(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, apiPath, cb]() {
        untrack(reply);
        const QByteArray data = reply->readAll();
        const QNetworkReply::NetworkError err = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();
        syncWearToMain();

        if (err != QNetworkReply::NoError) {
            qWarning() << "[wearable]" << apiPath << "network error:" << errStr;
            if (cb) cb(QJsonObject(), errStr);
            return;
        }
        QJsonParseError pe{};
        QByteArray plain = data;
        QJsonDocument doc = QJsonDocument::fromJson(plain, &pe);
        if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
            // e_r=true 时穿戴端返回 AES-128-ECB 原始密文（非 hex），先解密再解析
            const QByteArray dec = netease::aesEcbDecrypt(data, QByteArrayLiteral("e82ckenh8dichen8"));
            if (dec.size() >= 2 && static_cast<unsigned char>(dec.at(0)) == 0x1f
                && static_cast<unsigned char>(dec.at(1)) == 0x8b) {
                qWarning() << "[wearable]" << apiPath << "decrypted response is gzip, bytes:" << dec.size();
            } else if (!dec.isEmpty()) {
                plain = dec;
                pe = QJsonParseError();
                doc = QJsonDocument::fromJson(plain, &pe);
            }
        }
        if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
            qWarning() << "[wearable]" << apiPath << "parse error:" << pe.errorString()
                       << "bytes:" << data.size()
                       << "encoding:" << reply->rawHeader("Content-Encoding")
                       << "hex:" << data.left(24).toHex()
                       << "plainHex:" << plain.left(24).toHex();
            if (cb) cb(QJsonObject(), QStringLiteral("响应解析失败"));
            return;
        }
        const QJsonObject obj = doc.object();
        qInfo() << "[wearable]" << apiPath << "code:" << obj.value(QStringLiteral("code")).toInt()
                << "msg:" << obj.value(QStringLiteral("message")).toString();
        if (cb) cb(obj, QString());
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
