# Netease Music - 词典笔网易云音乐插件
# 结构参考 BiliPocket v2.0.0：单个 .so 内运行 C++ 后端 + 系统播放器桥接 + QML 前端。

QT       += core network
CONFIG   += shared c++17
TEMPLATE  = lib
TARGET    = netease_player

# 编译产物：libnetease_player.so（仓库根目录 build/）
DESTDIR = $$PWD/build

INCLUDEPATH += $$PWD/src

SOURCES += \
    src/plugin/PluginEntry.cpp \
    src/core/Crypto.cpp \
    src/core/QrCode.cpp \
    src/third_party/qrcodegen/qrcodegen.cpp \
    src/api/WeapiClient.cpp \
    src/app/LocalLibrary.cpp \
    src/app/NeteaseDownloads.cpp \
    src/app/NeteaseApi.cpp \
    src/app/SystemPlayerHook.cpp \
    src/player/NeteasePlayer.cpp

HEADERS += \
    src/core/Crypto.h \
    src/core/QrCode.h \
    src/core/AppPaths.h \
    src/api/WeapiClient.h \
    src/app/LocalLibrary.h \
    src/app/NeteaseDownloads.h \
    src/app/NeteaseApi.h \
    src/app/SystemPlayerHook.h \
    src/player/NeteasePlayer.h

# QtQml 手动包含（交叉编译时 qmake 的 qml 模块检测可能失败，沿用原方案）
INCLUDEPATH += $$PWD/qt-5.15.2-for-aarch64-dictpen-linux/include/QtQml
INCLUDEPATH += $$PWD/qt-5.15.2-for-aarch64-dictpen-linux/include/QtQml/5.15.2
INCLUDEPATH += $$PWD/qt-5.15.2-for-aarch64-dictpen-linux/include

LIBS += -L$$PWD/qt-5.15.2-for-aarch64-dictpen-linux/lib
exists($$PWD/dictpen-libs) {
    LIBS += -L$$PWD/dictpen-libs
}
# 只链接实际用到的 Qt 模块；插件不碰 GL/EGL
LIBS += -lQt5Qml

QMAKE_CXXFLAGS += -Wno-deprecated-declarations -Wno-unused-parameter
QMAKE_LFLAGS += -Wl,--as-needed

# 安装路径（make install 时用；与 metadata.json / QML 里的插件目录一致）
target.path = /userdisk/PenMods/plugins/com.netease.music
INSTALLS += target
