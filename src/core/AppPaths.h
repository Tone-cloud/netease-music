#pragma once

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QString>

// 设备端路径。插件目录通过 /proc/self/maps 中 libnetease_player.so 的映射路径推导，
// 兼容自定义安装目录；找不到时回退到默认目录。数据目录与旧 Go server 保持一致
// （cookies.json / user_cache.json 在插件目录，音乐在 /userdisk/Music/netease）。
namespace netease {

inline QString defaultPluginDir() {
    return QStringLiteral("/userdisk/PenMods/plugins/com.netease.music");
}

inline QString pluginDir() {
    static QString cached;
    if (!cached.isEmpty()) return cached;

    const QByteArray env = qgetenv("NETEASE_PLUGIN_DIR");
    if (!env.isEmpty()) {
        const QString dir = QString::fromLocal8Bit(env);
        if (QDir(dir).exists()) {
            cached = dir;
            return cached;
        }
    }

    QFile maps(QStringLiteral("/proc/self/maps"));
    if (maps.open(QIODevice::ReadOnly)) {
        const QList<QByteArray> lines = maps.readAll().split('\n');
        for (const QByteArray &line : lines) {
            if (!line.contains("/libnetease_player.so")) continue;
            const int space = line.lastIndexOf(' ');
            if (space < 0) continue;
            const QString path = QString::fromLocal8Bit(line.mid(space + 1).trimmed());
            const QString dir = QFileInfo(path).absolutePath();
            if (QDir(dir).exists()) {
                cached = dir;
                return cached;
            }
        }
    }

    cached = defaultPluginDir();
    return cached;
}

inline QString musicDir() { return QStringLiteral("/userdisk/Music/netease"); }
inline QString cacheDir() { return musicDir() + QStringLiteral("/cache"); }
inline QString localMusicRoot() { return QStringLiteral("/userdisk/Music"); }
inline QString searchHistoryFile() { return musicDir() + QStringLiteral("/search_history.json"); }
inline QString cookiesFile() { return QDir(pluginDir()).filePath(QStringLiteral("cookies.json")); }
inline QString userCacheFile() { return QDir(pluginDir()).filePath(QStringLiteral("user_cache.json")); }
inline QString watchDeviceIdFile() {
    return QDir(pluginDir()).filePath(QStringLiteral("watch_device_id"));
}

} // namespace netease
