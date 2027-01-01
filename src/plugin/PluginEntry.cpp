// PenMods 插件入口（参考 BiliPocket v2.0.0 的结构）：
//   init_plugin()    → 注册 QML 类型（全局，不依赖引擎）
//   attach_engine()  → 在 GUI 线程创建进程内 C++ 后端、图片加载器，并以 ApiClient 暴露给 QML
//   destroy_plugin() → 取消网络请求、停止登录页服务、释放后端
//
// v2.0.0 起不再有外部 Go server 进程：接口请求、登录、下载、缓存全部在插件进程内完成。

#include "app/NeteaseApi.h"
#include "app/NeteaseImageProvider.h"
#include "core/AppPaths.h"
#include "player/NeteasePlayer.h"

#include <QDebug>
#include <QFileInfo>
#include <QPointer>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QTimer>
#include <QUrl>
#include <QVariant>

static QQmlEngine *s_engine = nullptr;
static NeteaseApi *s_api = nullptr;

extern "C" {

void init_plugin() {
    qInfo() << "[NeteasePlugin] init_plugin: registering NeteasePlayer";
    qmlRegisterType<NeteasePlayer>("NeteasePlayer", 1, 0, "NeteasePlayer");
}

void attach_engine(QQmlEngine *engine) {
    if (!engine) return;
    if (s_api) return; // 同一个 .so 只 attach 一次

    s_engine = engine;
    // PenMods 的外部 QML 模块目录（FFmpegPlayer 等），宿主通常已添加，这里兜底保证插件可用
    engine->addImportPath(QStringLiteral("/userdata/PenMods/qml"));
    // 封面 / 头像异步加载器：image://netease/<px>/<mode>/<encodedUrl>
    engine->addImageProvider(QStringLiteral("netease"), new NeteaseImageProvider());

    s_api = new NeteaseApi(engine);
    engine->rootContext()->setContextProperty("ApiClient", s_api);

    // 与 BiliPocket 一致：后端的网络对象/初始化放到事件循环里，不在加载线程阻塞等待。
    QPointer<NeteaseApi> guard(s_api);
    QTimer::singleShot(0, s_api, [guard]() {
        if (guard) guard->start();
    });

    // 持久化的内嵌 FFmpeg 音频引擎：不挂在插件页面上，退出插件页后仍可继续播放。
    // 设备未部署 FFmpegPlayer 模块时创建失败，QML 自动回退系统播放器。
    const QString engineQml =
        netease::pluginDir() + QStringLiteral("/qml/components/FfmpegEngine.qml");
    if (QFileInfo::exists(engineQml)) {
        QQmlComponent comp(engine, QUrl::fromLocalFile(engineQml));
        if (!comp.isReady()) {
            qWarning() << "[NeteasePlugin] FFmpeg audio engine unavailable:"
                       << comp.errorString();
        } else {
            QObject *obj = comp.create();
            if (!obj) {
                qWarning() << "[NeteasePlugin] FFmpeg audio engine create failed:"
                           << comp.errorString();
            } else {
                obj->setParent(engine);
                engine->rootContext()->setContextProperty(QStringLiteral("AudioEngine"), obj);
                qInfo() << "[NeteasePlugin] persistent FFmpeg audio engine ready";
            }
        }
    }

    qInfo() << "[NeteasePlugin] attach_engine: in-process backend exposed as ApiClient";
}

void destroy_plugin() {
    if (!s_api) return;
    qInfo() << "[NeteasePlugin] destroy_plugin: stopping in-process backend";
    s_api->shutdown();
    if (s_engine) s_engine->rootContext()->setContextProperty("ApiClient", QVariant());
    delete s_api;
    s_api = nullptr;
    s_engine = nullptr;
}

} // extern "C"
