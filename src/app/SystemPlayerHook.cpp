#include "app/SystemPlayerHook.h"
#include "app/LocalLibrary.h"
#include "core/AppPaths.h"
#include "player/NeteasePlayer.h"

#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QString>
#include <QtGlobal>

namespace {

// 与 PenMods PluginSDK.h 中 PluginHookAPI 保持一致的最小 ABI 定义
// （仓库独立构建，不引入 PenMods 源码）。
struct HookApi {
    void *(*querySymbol)(const char *symbolName);
    int (*hookFunction)(void *targetAddr, void *detourFunc, void **originalFunc);
};

using PrevNextFn = quint64 (*)(void *, bool);
using SoundEndFn = void *(*)(void *, quint32);
using PlayStateFn = int (*)(void *);
using LocalFileFn = QString (*)(void *);

HookApi *g_api = nullptr;
PrevNextFn g_origNext = nullptr;
PrevNextFn g_origPrev = nullptr;
SoundEndFn g_origSoundEnd = nullptr;
PlayStateFn g_playState = nullptr;
LocalFileFn g_localFile = nullptr;

// 读宿主当前播放媒体的 localFile（YMediaPlayerManager 的 mCurrentAudio 在 +0x20，
// YMediaEntity 从 +0x10 开始；与 PenMods MusicPlayer::hostLocalFile 一致）。
QString hostLocalFile(void *mpm) {
    if (!mpm || !g_localFile) return QString();
    const quintptr holder = *reinterpret_cast<quintptr *>(reinterpret_cast<quintptr>(mpm) + 0x20);
    if (!holder) return QString();
    return g_localFile(reinterpret_cast<void *>(holder + 0x10));
}

QString canonicalPath(const QString &file) {
    if (file.isEmpty()) return QString();
    const QFileInfo fi(file);
    const QString canon = fi.canonicalFilePath();
    return canon.isEmpty() ? QDir::cleanPath(file) : canon;
}

bool isUnderDir(const QString &path, const QString &dir) {
    if (path.isEmpty() || dir.isEmpty()) return false;
    return path == dir || path.startsWith(dir + QLatin1Char('/'));
}

// 当前宿主播放的文件是否属于网易云下载目录（排除 cache；兼容临时 .mp3 软链接）
bool isNeteasePlayback(void *mpm) {
    const QString raw = hostLocalFile(mpm);
    if (raw.isEmpty()) return false;
    const QString root = QDir::cleanPath(netease::musicDir());
    const QString cache = QDir::cleanPath(netease::cacheDir());
    const QString canon = canonicalPath(raw);
    if (isUnderDir(canon, cache)) return false;
    if (isUnderDir(canon, root)) return true;
    // 软链接尚未解析或目标已删除：路径本身在下载目录或插件链接目录内
    const QString clean = QDir::cleanPath(raw);
    if (isUnderDir(clean, root) && !isUnderDir(clean, cache)) return true;
    if (clean.contains(QLatin1String("/netease-audiolinks/"))) return true;
    return false;
}

bool playAdjacent(void *mpm, int step) {
    QStringList files = netease::local::downloadedAudioPathsOrdered();
    if (files.isEmpty()) return false;
    NeteasePlayer *player = NeteasePlayer::instance();
    if (!player) return false;

    const QString current = canonicalPath(hostLocalFile(mpm));
    int idx = -1;
    for (int i = 0; i < files.size(); ++i) {
        if (canonicalPath(files.at(i)) == current) {
            idx = i;
            break;
        }
    }
    const int n = files.size();
    int next = 0;
    if (idx < 0) next = step >= 0 ? 0 : n - 1;
    else next = ((idx + step) % n + n) % n;

    qInfo() << "[NeteaseHook] switch track step=" << step << "from" << current
            << "to" << files.at(next);
    player->playWithSystemPlayer(files.at(next));
    return true;
}

quint64 detourPrev(void *self, bool a2) {
    if (isNeteasePlayback(self) && playAdjacent(self, -1)) return 0;
    if (g_origPrev) return g_origPrev(self, a2);
    return 0;
}

quint64 detourNext(void *self, bool a2) {
    if (isNeteasePlayback(self) && playAdjacent(self, 1)) return 0;
    if (g_origNext) return g_origNext(self, a2);
    return 0;
}

void *detourSoundEnd(void *self, quint32 a2) {
    if (isNeteasePlayback(self)) {
        const int state = g_playState ? g_playState(self) : 0;
        // 0 = PLAYING（仅播放态曲末才续播下一首）
        if (state == 0 && playAdjacent(self, 1)) return self;
    }
    if (g_origSoundEnd) return g_origSoundEnd(self, a2);
    return self;
}

} // namespace

void neteaseInstallSystemPlayerHook(void *hookApi) {
    HookApi *api = static_cast<HookApi *>(hookApi);
    if (!api || !api->querySymbol || !api->hookFunction) {
        qWarning() << "[NeteaseHook] invalid hook api";
        return;
    }
    g_api = api;

    g_playState = reinterpret_cast<PlayStateFn>(
        api->querySymbol("_ZNK19YMediaPlayerManager9playStateEv"));
    g_localFile = reinterpret_cast<LocalFileFn>(
        api->querySymbol("_ZNK12YMediaEntity9localFileEv"));

    void *nextAddr = api->querySymbol("_ZN19YMediaPlayerManager13onClickedNextEb");
    void *prevAddr = api->querySymbol("_ZN19YMediaPlayerManager13onClickedPrevEb");
    void *endAddr = api->querySymbol("_ZN19YMediaPlayerManager10onSoundEndEj");
    qInfo() << "[NeteaseHook] symbols next=" << nextAddr << "prev=" << prevAddr
            << "soundEnd=" << endAddr
            << "playState=" << reinterpret_cast<void *>(g_playState)
            << "localFile=" << reinterpret_cast<void *>(g_localFile);

    if (nextAddr) {
        const int r = api->hookFunction(nextAddr, reinterpret_cast<void *>(&detourNext),
                                        reinterpret_cast<void **>(&g_origNext));
        qInfo() << "[NeteaseHook] hook next ret=" << r
                << "orig=" << reinterpret_cast<void *>(g_origNext);
    }
    if (prevAddr) {
        const int r = api->hookFunction(prevAddr, reinterpret_cast<void *>(&detourPrev),
                                        reinterpret_cast<void **>(&g_origPrev));
        qInfo() << "[NeteaseHook] hook prev ret=" << r
                << "orig=" << reinterpret_cast<void *>(g_origPrev);
    }
    if (endAddr) {
        const int r = api->hookFunction(endAddr, reinterpret_cast<void *>(&detourSoundEnd),
                                        reinterpret_cast<void **>(&g_origSoundEnd));
        qInfo() << "[NeteaseHook] hook soundEnd ret=" << r
                << "orig=" << reinterpret_cast<void *>(g_origSoundEnd);
    }
}
