#include "app/NeteaseImageProvider.h"

#include "core/AppPaths.h"

#include <QBuffer>
#include <QCache>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QImageReader>
#include <QList>
#include <QMetaObject>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPainter>
#include <QPainterPath>
#include <QReadWriteLock>
#include <QSaveFile>
#include <QSharedPointer>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>

#include <climits>
#include <memory>

// ───────────────────────── 请求共享（同一 URL 只下载一次） ─────────────────────────

struct NeteaseImageRequest {
    QAtomicInt consumers{0};
    QAtomicInt stopped{0};
    QList<QPointer<NeteaseImageResponse>> responses;
    QPointer<QNetworkReply> reply;
    QPointer<QThreadPool> pool;
    QRunnable *task = nullptr;
};

namespace {

constexpr int kMaxImageBytes = 8 * 1024 * 1024;
constexpr qint64 kMaxDiskCacheBytes = 32LL * 1024 * 1024;
constexpr qint64 kMaxDiskEntryBytes = 6LL * 1024 * 1024;

QCache<QString, QImage> &imageCache() {
    static QCache<QString, QImage> cache(NeteaseImageProvider::MAX_CACHE_COST);
    return cache;
}

QReadWriteLock &imageCacheLock() {
    static QReadWriteLock lock;
    return lock;
}

QMutex &requestsMutex() {
    static QMutex mutex;
    return mutex;
}

QHash<QString, QSharedPointer<NeteaseImageRequest>> &inflightRequests() {
    static QHash<QString, QSharedPointer<NeteaseImageRequest>> map;
    return map;
}

struct ImageSpec {
    int px = 0;       // 目标方形边长（像素）；0 表示不缩放
    int radius = 0;   // 圆角像素；0 表示直角
    bool circle = false;
    QString url;
};

// id 形如 "<px>/<mode>/<percentEncodedUrl>"；mode: c=圆形, rN=N 像素圆角, p=直角
ImageSpec parseSpec(const QString &id) {
    ImageSpec spec;
    QString rest = id;
    const int s1 = rest.indexOf(QLatin1Char('/'));
    if (s1 > 0) {
        bool ok = false;
        const int px = rest.left(s1).toInt(&ok);
        if (ok && px > 0) spec.px = qBound(16, px, 1024);
        rest = rest.mid(s1 + 1);
        const int s2 = rest.indexOf(QLatin1Char('/'));
        if (s2 > 0) {
            const QString mode = rest.left(s2);
            rest = rest.mid(s2 + 1);
            if (mode == QLatin1String("c")) {
                spec.circle = true;
            } else if (mode.startsWith(QLatin1Char('r'))) {
                bool okR = false;
                const int r = mode.mid(1).toInt(&okR);
                if (okR && r > 0) spec.radius = qBound(1, r, 512);
            }
        }
    }
    spec.url = QUrl::fromPercentEncoding(rest.toUtf8()).trimmed();
    if (spec.url.startsWith(QLatin1String("//"))) spec.url.prepend(QLatin1String("https:"));
    if (spec.url.startsWith(QLatin1String("data:image/"))) return spec;
    if (spec.url.startsWith(QLatin1String("http://")) ||
        spec.url.startsWith(QLatin1String("https://"))) {
        const QUrl u(spec.url);
        const QString host = u.host().toLower();
        if (host.endsWith(QLatin1String("music.126.net")) && !u.hasQuery()) {
            QUrl sized = u;
            QUrlQuery q;
            const int px = spec.px > 0 ? spec.px : 128;
            q.addQueryItem(QStringLiteral("param"), QStringLiteral("%1y%1").arg(px));
            sized.setQuery(q);
            spec.url = sized.toString();
        }
    } else {
        spec.url.clear();
    }
    return spec;
}

// ───────────────────────── 磁盘缓存 ─────────────────────────

QString resolveDiskCacheDir() {
    const QStringList candidates = {
        netease::pluginDir() + QStringLiteral("/image_cache"),
        QStringLiteral("/tmp/netease-image-cache")
    };
    for (const QString &path : candidates) {
        QDir dir(path);
        if ((dir.exists() || dir.mkpath(QStringLiteral("."))) &&
            QFileInfo(dir.absolutePath()).isWritable()) {
            return dir.absolutePath();
        }
    }
    return QString();
}

const QString &diskCacheDir() {
    static const QString dir = resolveDiskCacheDir();
    return dir;
}

QString diskPathForUrl(const QString &url) {
    const QString &dir = diskCacheDir();
    if (dir.isEmpty()) return QString();
    const QByteArray hash = QCryptographicHash::hash(url.toUtf8(), QCryptographicHash::Sha1).toHex();
    return dir + QLatin1Char('/') + QString::fromLatin1(hash) + QStringLiteral(".img");
}

QByteArray readDiskCache(const QString &url) {
    const QString path = diskPathForUrl(url);
    if (path.isEmpty()) return QByteArray();
    QByteArray data;
    {
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly)) return QByteArray();
        data = file.readAll();
    }
    if (!data.isEmpty()) {
        // 刷新 mtime，让清理接近 LRU
        QFile touch(path);
        if (touch.open(QIODevice::ReadWrite)) {
            touch.setFileTime(QDateTime::currentDateTime(), QFileDevice::FileModificationTime);
        }
    }
    return data;
}

void writeDiskCache(const QString &url, const QByteArray &data) {
    if (data.isEmpty() || static_cast<qint64>(data.size()) > kMaxDiskEntryBytes) return;
    const QString path = diskPathForUrl(url);
    if (path.isEmpty()) return;
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) return;
    if (file.write(data) != data.size()) {
        file.cancelWriting();
        return;
    }
    file.commit();
}

void pruneDiskCache() {
    const QString &dirPath = diskCacheDir();
    if (dirPath.isEmpty()) return;
    QDir dir(dirPath);
    const QFileInfoList files = dir.entryInfoList(
        QDir::Files | QDir::NoSymLinks, QDir::Time | QDir::Reversed);
    qint64 total = 0;
    for (const QFileInfo &info : files) total += info.size();
    for (const QFileInfo &info : files) {
        if (total <= kMaxDiskCacheBytes) break;
        if (QFile::remove(info.absoluteFilePath())) total -= info.size();
    }
}

class PruneDiskCacheTask final : public QRunnable {
public:
    void run() override { pruneDiskCache(); }
};

// ───────────────────────── 下载 ─────────────────────────

// 每线程复用 NAM：下载在 worker 线程内用局部事件循环同步驱动，复用可保持 keep-alive 连接。
QNetworkAccessManager *threadNetworkManager() {
    thread_local std::unique_ptr<QNetworkAccessManager> nam;
    if (!nam) nam.reset(new QNetworkAccessManager);
    return nam.get();
}

// ───────────────────────── 解码 / 缩放 / 裁剪 ─────────────────────────

QImage decodeImage(const QByteArray &data, int targetPx) {
    if (data.size() < 4) return QImage();
    const uchar *d = reinterpret_cast<const uchar *>(data.constData());
    const bool looksImage =
        (d[0] == 0xFF && d[1] == 0xD8) ||                                   // JPEG
        (d[0] == 0x89 && d[1] == 0x50 && d[2] == 0x4E && d[3] == 0x47) ||   // PNG
        (d[0] == 'G' && d[1] == 'I' && d[2] == 'F') ||                      // GIF
        (d[0] == 'B' && d[1] == 'M') ||                                     // BMP
        (data.size() >= 12 && d[8] == 'W' && d[9] == 'E' && d[10] == 'B');  // WebP
    if (!looksImage) return QImage();

    QBuffer buffer;
    buffer.setData(data);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    reader.setAutoTransform(true);
    const QSize orig = reader.size();
    if (orig.isValid() && targetPx > 0 &&
        (orig.width() > targetPx || orig.height() > targetPx)) {
        const QSize scaled = orig.scaled(targetPx, targetPx, Qt::KeepAspectRatioByExpanding);
        if (scaled.width() > 0 && scaled.height() > 0) reader.setScaledSize(scaled);
    }
    QImage img = reader.read();
    if (img.isNull()) return img;
    if (img.width() > 2048 || img.height() > 2048)
        img = img.scaled(2048, 2048, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    return img;
}

// 输出 px × px 的方形图（居中裁剪），QML Image 再用 PreserveAspectCrop 适配控件比例
QImage squareScaled(const QImage &src, int px) {
    if (src.isNull() || px <= 0) return src;
    QImage img = src;
    if (img.width() != px || img.height() != px) {
        img = img.scaled(px, px, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
        if (img.width() > px || img.height() > px) {
            const int x = (img.width() - px) / 2;
            const int y = (img.height() - px) / 2;
            img = img.copy(x, y, px, px);
        }
    }
    if (img.format() != QImage::Format_ARGB32_Premultiplied)
        img = img.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    return img;
}

QImage maskImage(const QImage &src, bool circle, int radius) {
    if (src.isNull() || (!circle && radius <= 0)) return src;
    QImage out(src.size(), QImage::Format_ARGB32_Premultiplied);
    out.fill(Qt::transparent);
    QPainter p(&out);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.drawImage(0, 0, src);
    QPainterPath path;
    const QRectF r(0, 0, src.width(), src.height());
    if (circle) {
        path.addEllipse(r);
    } else {
        const qreal rad = qMin(qreal(radius), qMin(r.width(), r.height()) / 2.0);
        path.addRoundedRect(r, rad, rad);
    }
    // DestinationIn + 抗锯齿填充作为遮罩，边缘平滑（setClipPath 不做抗锯齿）
    p.setCompositionMode(QPainter::CompositionMode_DestinationIn);
    p.fillPath(path, Qt::black);
    p.end();
    return out;
}

} // namespace

// ───────────────────────── NeteaseImageResponse ─────────────────────────

NeteaseImageResponse::NeteaseImageResponse(const QImage &image)
    : m_image(image), m_cancelled(0) {
    QTimer::singleShot(0, this, [this]() { emit finished(); });
}

NeteaseImageResponse::NeteaseImageResponse(const QSharedPointer<NeteaseImageRequest> &request)
    : m_request(request), m_cancelled(0) {
    m_request->consumers.fetchAndAddRelaxed(1);
}

NeteaseImageResponse::~NeteaseImageResponse() { cancel(); }

void NeteaseImageResponse::cancel() {
    if (m_cancelled.fetchAndStoreRelaxed(1) || !m_request) return;
    if (m_request->consumers.fetchAndAddRelaxed(-1) == 1) {
        QMutexLocker locker(&requestsMutex());
        if (m_request->reply)
            QMetaObject::invokeMethod(m_request->reply.data(), "abort", Qt::QueuedConnection);
    }
}

void NeteaseImageResponse::complete(const QImage &image) {
    m_image = image;
    emit finished();
}

QQuickTextureFactory *NeteaseImageResponse::textureFactory() const {
    return QQuickTextureFactory::textureFactoryForImage(m_image);
}

// ───────────────────────── NeteaseImageTask ─────────────────────────

class NeteaseImageTask final : public QRunnable {
public:
    NeteaseImageTask(const QString &id, const QString &cacheKey,
                     const QSharedPointer<NeteaseImageRequest> &request)
        : m_id(id), m_cacheKey(cacheKey), m_request(request) {}
    ~NeteaseImageTask() override {
        if (!m_finished) finish();
    }

    void run() override;

private:
    bool cancelled() const {
        return m_request->stopped.loadRelaxed() != 0 || m_request->consumers.loadRelaxed() <= 0;
    }

    void finish();
    QByteArray download(const QString &url);

    QString m_id;
    QString m_cacheKey;
    QSharedPointer<NeteaseImageRequest> m_request;
    QImage m_image;
    bool m_finished = false;
};

QByteArray NeteaseImageTask::download(const QString &url) {
    if (cancelled()) return QByteArray();
    QNetworkAccessManager *nam = threadNetworkManager();
    QNetworkRequest request;
    request.setUrl(QUrl(url));
    request.setRawHeader("User-Agent", "Mozilla/5.0 (Linux; Android 10) NeteaseMusicPen/3.4");
    request.setRawHeader("Referer", "https://music.163.com/");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                         QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setMaximumRedirectsAllowed(3);
    request.setTransferTimeout(15000);

    QNetworkReply *reply = nam->get(request);
    if (!reply) return QByteArray();

    {
        QMutexLocker locker(&requestsMutex());
        m_request->reply = reply;
    }
    QEventLoop loop;
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    QObject::connect(reply, &QNetworkReply::downloadProgress, reply,
                     [this, reply](qint64 received, qint64 total) {
                         if (cancelled() || received > kMaxImageBytes || total > kMaxImageBytes)
                             reply->abort();
                     });
    if (cancelled()) reply->abort();
    if (!reply->isFinished()) loop.exec(QEventLoop::ExcludeUserInputEvents);

    QByteArray data;
    if (reply->error() == QNetworkReply::NoError && !cancelled()) {
        data = reply->readAll();
        if (static_cast<qint64>(data.size()) > kMaxImageBytes) data.clear();
    }
    {
        QMutexLocker locker(&requestsMutex());
        if (m_request->reply == reply) m_request->reply.clear();
    }
    reply->disconnect();
    delete reply;
    return data;
}

void NeteaseImageTask::finish() {
    if (m_finished) return;
    m_finished = true;
    QList<QPointer<NeteaseImageResponse>> responses;
    {
        QMutexLocker locker(&requestsMutex());
        if (inflightRequests().value(m_cacheKey) == m_request)
            inflightRequests().remove(m_cacheKey);
        responses.swap(m_request->responses);
        m_request->reply.clear();
        m_request->task = nullptr;
        m_request->pool.clear();
    }
    for (const auto &response : responses) {
        if (!response) continue;
        const QImage result = m_image;
        QMetaObject::invokeMethod(response.data(), [response, result]() {
            if (response) response->complete(result);
        }, Qt::QueuedConnection);
    }
}

void NeteaseImageTask::run() {
    {
        QWriteLocker locker(&imageCacheLock());
        if (QImage *cached = imageCache().object(m_cacheKey)) {
            m_image = *cached;
            finish();
            return;
        }
    }
    if (cancelled()) {
        finish();
        return;
    }

    const ImageSpec spec = parseSpec(m_id);
    if (spec.url.isEmpty()) {
        finish(); // 空图 → QML Image 失败，显示渐变占位
        return;
    }

    QByteArray data;
    if (spec.url.startsWith(QLatin1String("data:image/"))) {
        const int comma = spec.url.indexOf(QLatin1Char(','));
        if (comma >= 0) data = QByteArray::fromBase64(spec.url.mid(comma + 1).toUtf8());
    } else {
        data = readDiskCache(spec.url);
        if (data.isEmpty()) {
            data = download(spec.url);
            if (!data.isEmpty()) writeDiskCache(spec.url, data);
        }
    }
    if (cancelled()) {
        finish();
        return;
    }

    QImage img = decodeImage(data, spec.px);
    if (img.isNull()) {
        finish();
        return;
    }
    if (spec.px > 0) img = squareScaled(img, spec.px);
    if (spec.circle || spec.radius > 0) img = maskImage(img, spec.circle, spec.radius);
    if (img.isNull()) {
        finish();
        return;
    }
    m_image = img;

    {
        QWriteLocker locker(&imageCacheLock());
        const qint64 bytes = static_cast<qint64>(img.bytesPerLine()) * img.height();
        const int cost = qMax(static_cast<int>(qMin<qint64>(bytes, INT_MAX)), 1024);
        if (cost < NeteaseImageProvider::MAX_CACHE_COST / 2)
            imageCache().insert(m_cacheKey, new QImage(img), cost);
    }
    finish();
}

// ───────────────────────── NeteaseImageProvider ─────────────────────────

NeteaseImageProvider::NeteaseImageProvider() {
    m_pool.setMaxThreadCount(MAX_CONCURRENT);
    // 延长空闲线程存活，避免滚动间隙丢掉每线程 NAM 的 keep-alive 连接
    m_pool.setExpiryTimeout(60 * 1000);
    m_pool.start(new PruneDiskCacheTask);
}

NeteaseImageProvider::~NeteaseImageProvider() {
    {
        QMutexLocker locker(&requestsMutex());
        const auto all = inflightRequests();
        for (const auto &request : all) {
            if (request->pool != &m_pool) continue;
            request->stopped.storeRelaxed(1);
            if (request->reply)
                QMetaObject::invokeMethod(request->reply.data(), "abort", Qt::QueuedConnection);
        }
    }
    m_pool.clear();
    m_pool.waitForDone(3000);
}

QQuickImageResponse *NeteaseImageProvider::requestImageResponse(const QString &id,
                                                                const QSize &requestedSize) {
    Q_UNUSED(requestedSize);
    const QString key = id;

    {
        QWriteLocker locker(&imageCacheLock());
        if (QImage *cached = imageCache().object(key)) return new NeteaseImageResponse(*cached);
    }

    QMutexLocker locker(&requestsMutex());
    auto request = inflightRequests().value(key);
    if (request && request->stopped.loadRelaxed() == 0 &&
        request->consumers.loadRelaxed() > 0) {
        auto *response = new NeteaseImageResponse(request);
        request->responses.append(response);
        return response;
    }

    request = QSharedPointer<NeteaseImageRequest>::create();
    auto *response = new NeteaseImageResponse(request);
    request->responses.append(response);
    inflightRequests().insert(key, request);
    request->pool = &m_pool;
    auto *task = new NeteaseImageTask(id, key, request);
    request->task = task;
    m_pool.start(task);
    return response;
}
