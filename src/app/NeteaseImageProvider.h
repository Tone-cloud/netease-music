#pragma once

// 网易云图片异步加载器（image://netease/...）：
// QML 侧 Image 直接绑定 image://netease/<px>/<mode>/<urlEncodedUrl>，
// 由独立线程池并发下载 + 解码 + 缩放 + 圆角/圆形裁剪，结果进内存缓存与磁盘缓存。
// 相比 QML Canvas.loadImage：不阻塞 UI 线程、滚动/回收不会丢失已加载图片（不再变纯色）。

#include <QAtomicInt>
#include <QImage>
#include <QPointer>
#include <QQuickAsyncImageProvider>
#include <QQuickImageResponse>
#include <QSharedPointer>
#include <QThreadPool>

class QQuickTextureFactory;

struct NeteaseImageRequest;
class NeteaseImageTask;

class NeteaseImageResponse : public QQuickImageResponse {
    Q_OBJECT
public:
    explicit NeteaseImageResponse(const QImage &image);
    explicit NeteaseImageResponse(const QSharedPointer<NeteaseImageRequest> &request);
    ~NeteaseImageResponse() override;

    QQuickTextureFactory *textureFactory() const override;
    void cancel() override;
    void complete(const QImage &image);

private:
    QImage m_image;
    QSharedPointer<NeteaseImageRequest> m_request;
    QAtomicInt m_cancelled;
};

class NeteaseImageProvider : public QQuickAsyncImageProvider {
public:
    NeteaseImageProvider();
    ~NeteaseImageProvider() override;

    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

    static constexpr int MAX_CACHE_COST = 20 * 1024 * 1024;
    static constexpr int MAX_CONCURRENT = 4;

private:
    QThreadPool m_pool;
};
