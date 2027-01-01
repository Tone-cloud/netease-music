#include "NeteasePlayer.h"
#include <QDebug>
#include <QByteArray>
#include <QVector>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QDirIterator>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QCryptographicHash>
#include <dlfcn.h>

#include <elf.h>
#include <fcntl.h>
#include <unistd.h>
#include <cstdio>
#include <cstring>
#include <cstdlib>

#include <QHash>

// 宿主 YMediaPlayerManager::playState() 的取值。
// 与 PenMods 的 YEnum.h / doc/REVERSE_ENGINEERING.md 一致：
//   0 = PLAYING, 1 = PAUSED, 2 = STOPPED
// 旧代码按 0=STOPPED / 2=PLAYING 处理，会导致播放被立刻暂停、
// 且播完检测永远不触发（自动切歌失效）。
enum HostPlayState {
    HOST_PLAYING = 0,
    HOST_PAUSED  = 1,
    HOST_STOPPED = 2,
};

// ========== ELF .symtab 符号解析器（带缓存） ==========
// dlsym 只能查 .dynsym（动态符号表），有道主程序的 C++ 符号在 .symtab（静态符号表）中，
// 没有被导出，所以需要自己解析 ELF 文件查找符号地址。
//
// 性能优化：符号表和字符串表只在第一次调用时读取并缓存，后续调用直接在缓存中搜索。
// 避免每次播放都重复读取 1MB 符号表 + 1.8MB 字符串表（约 200ms 开销）。

/// 缓存的 ELF 符号表数据
struct ElfSymbolCache {
    bool              inited = false;
    quint64           base = 0;
    QByteArray        strtab;        // 字符串表
    QVector<Elf64_Sym> symtab;      // 符号表
    QHash<QByteArray, void*> resolved;  // 已解析的符号地址缓存
};

static ElfSymbolCache &symbolCache() {
    static ElfSymbolCache cache;
    return cache;
}

/// 获取主程序路径
static QString getExePath() {
    char exePath[512];
    ssize_t len = readlink("/proc/self/exe", exePath, sizeof(exePath) - 1);
    if (len <= 0) return QString();
    exePath[len] = '\0';
    return QString::fromLocal8Bit(exePath);
}

/// 从 /proc/self/maps 获取主程序加载基地址
static quint64 getMainBase() {
    QString exePath = getExePath();
    if (exePath.isEmpty()) return 0;
    QByteArray exeBa = exePath.toLocal8Bit();
    const char *exeName = exeBa.constData();

    FILE *f = fopen("/proc/self/maps", "r");
    if (!f) return 0;
    char line[1024];
    quint64 base = 0;
    while (fgets(line, sizeof(line), f)) {
        if (strstr(line, exeName)) {
            char *p = strtok(line, "-");
            base = strtoul(p, nullptr, 16);
            if (base == 0x8000) base = 0;
            break;
        }
    }
    fclose(f);
    qDebug() << "[resolveSymbol] exe:" << exePath << "base:" << (void*)base;
    return base;
}

/// 初始化符号缓存（只执行一次）
static bool initSymbolCache() {
    ElfSymbolCache &cache = symbolCache();
    if (cache.inited) return true;

    cache.base = getMainBase();
    if (!cache.base) {
        qWarning() << "[resolveSymbol] failed to get base address";
        return false;
    }

    QString exePath = getExePath();
    if (exePath.isEmpty()) return false;
    QByteArray exeBa = exePath.toLocal8Bit();

    int fd = open(exeBa.constData(), O_RDONLY);
    if (fd < 0) {
        qWarning() << "[resolveSymbol] open failed:" << exePath;
        return false;
    }

    // 读取 ELF header
    Elf64_Ehdr ehdr;
    memset(&ehdr, 0, sizeof(ehdr));
    ssize_t r = read(fd, &ehdr, sizeof(ehdr));
    if (r != (ssize_t)sizeof(ehdr) || memcmp(ehdr.e_ident, ELFMAG, SELFMAG) != 0) {
        qWarning() << "[resolveSymbol] invalid ELF file";
        close(fd);
        return false;
    }

    if (ehdr.e_shnum == 0 || ehdr.e_shoff == 0) {
        qWarning() << "[resolveSymbol] no section headers";
        close(fd);
        return false;
    }

    // 读取 section header table
    size_t shdrSize = sizeof(Elf64_Shdr) * ehdr.e_shnum;
    QVector<Elf64_Shdr> shdrs(ehdr.e_shnum);
    lseek(fd, ehdr.e_shoff, SEEK_SET);
    r = read(fd, shdrs.data(), shdrSize);
    if (r != (ssize_t)shdrSize) {
        qWarning() << "[resolveSymbol] read shdrs failed";
        close(fd);
        return false;
    }

    // 找到 .symtab 段和对应的 .strtab 字符串表
    Elf64_Shdr *symtabSec = nullptr;
    Elf64_Shdr *strtabSec = nullptr;
    for (int i = 0; i < (int)ehdr.e_shnum; i++) {
        if (shdrs[i].sh_type == SHT_SYMTAB) {
            symtabSec = &shdrs[i];
            if (symtabSec->sh_link < ehdr.e_shnum) {
                strtabSec = &shdrs[symtabSec->sh_link];
            }
            break;
        }
    }
    if (!symtabSec || !strtabSec) {
        qWarning() << "[resolveSymbol] .symtab not found";
        close(fd);
        return false;
    }

    qDebug() << "[resolveSymbol] caching symtab:" << symtabSec->sh_size
             << "bytes, strtab:" << strtabSec->sh_size << "bytes";

    // 读取字符串表到缓存
    cache.strtab.resize(strtabSec->sh_size);
    lseek(fd, strtabSec->sh_offset, SEEK_SET);
    read(fd, cache.strtab.data(), strtabSec->sh_size);

    // 读取符号表到缓存
    int symCount = (int)(symtabSec->sh_size / sizeof(Elf64_Sym));
    cache.symtab.resize(symCount);
    lseek(fd, symtabSec->sh_offset, SEEK_SET);
    read(fd, cache.symtab.data(), symtabSec->sh_size);

    close(fd);
    cache.inited = true;
    qDebug() << "[resolveSymbol] symbol cache initialized, total symbols:" << symCount;
    return true;
}

/// 解析主程序 ELF 的 .symtab 段，按符号名查找地址（带缓存）
static void *resolveSymbol(const char *name) {
    if (!name) return nullptr;

    ElfSymbolCache &cache = symbolCache();

    // 先查已解析缓存
    QByteArray key(name);
    auto it = cache.resolved.constFind(key);
    if (it != cache.resolved.constEnd()) {
        return it.value();
    }

    // 初始化符号表（只执行一次）
    if (!cache.inited && !initSymbolCache()) {
        return nullptr;
    }

    // 在缓存的符号表中搜索
    void *result = nullptr;
    const char *strs = cache.strtab.constData();
    int symCount = cache.symtab.size();
    for (int i = 0; i < symCount; i++) {
        const Elf64_Sym &sym = cache.symtab[i];
        if (sym.st_name >= (quint64)cache.strtab.size()) continue;
        const char *symName = strs + sym.st_name;
        if (!symName) continue;
        if (strcmp(symName, name) == 0 && sym.st_value != 0) {
            result = reinterpret_cast<void*>(sym.st_value);
            qDebug() << "[resolveSymbol] found" << name << "->" << result;
            break;
        }
    }

    if (!result) {
        qWarning() << "[resolveSymbol] symbol not found:" << name;
    }

    // 存入已解析缓存（包括 nullptr，避免重复查找不存在的符号）
    cache.resolved.insert(key, result);
    return result;
}

static bool hasSystemPlayerSymbols() {
    const char *required[] = {
        "_ZN10YSingletonI13YMediaManagerE8instanceEv",
        "_ZN18YColumnMediaEntityC2EP7QObject",
        "_ZN13YMediaManager9playAudioERK18YColumnMediaEntityb",
        "_ZN7YGlobal23setAudioPlayingColomnIdERK7QString",
        "_ZN7YGlobal15showAudioPlayerEv",
        "_ZN19YMediaPlayerManager13onClickedPlayEv",
        "_ZNK19YMediaPlayerManager9playStateEv"
    };

    for (const char *name : required) {
        if (!resolveSymbol(name)) {
            qWarning() << "[systemPlayer] missing required symbol:" << name;
            return false;
        }
    }
    return true;
}

NeteasePlayer::NeteasePlayer(QObject *parent) : QObject(parent) {}

NeteasePlayer::~NeteasePlayer() { stop(); }

void NeteasePlayer::play(const QString &source) {
    qDebug() << "[NeteasePlayer] play called, source:" << source;
    if (source.isEmpty()) {
        qWarning() << "[NeteasePlayer] source is empty, return";
        return;
    }
    stop();
    m_source = source;
    m_errorString.clear();

    if (source.startsWith("http://") || source.startsWith("https://")) {
        // v2.0.0 起后端在插件进程内，不再有 Go server 的 /cache 拉流接口；
        // 播放统一走「先下载到本地再交给系统播放器」。
        m_errorString = QStringLiteral("请先下载歌曲再播放");
        emit errorOccurred(m_errorString);
        return;
    }

    // 设备上只有系统播放器（宿主自带），不走内置解码器分支
    playWithSystemPlayer(source);
}

void NeteasePlayer::stop() {
    if (m_systemPlayerTimer) m_systemPlayerTimer->stop();
    m_usingSystemPlayer = false;
    m_playing = false;
}

void NeteasePlayer::setPlaying(bool p) {
    if (m_playing != p) {
        m_playing = p;
    }
}

// 宿主按文件后缀选择解码路径；非 .mp3 文件需要给宿主一个 <原名>.mp3 的软链接，
// 否则 flac/m4a/wav/ogg 会被当成未知格式（PenMods 的 MusicPlayer 也是这么做的）。
// 链接保留到进程结束：暂停中的会话仍可能持有该路径，不能边播边删。
static QString prepareTempAudioLink(const QString &filePath) {
    if (filePath.endsWith(".mp3", Qt::CaseInsensitive)) return filePath;

    QFileInfo fi(filePath);
    const QByteArray hash =
        QCryptographicHash::hash(filePath.toUtf8(), QCryptographicHash::Sha1).toHex().left(8);
    const QString dir =
        QString("/userdata/PenMods/netease-audiolinks/%1")
            .arg(QString::fromLatin1(hash.constData(), hash.size()));
    if (!QDir().mkpath(dir)) {
        qWarning() << "[NeteasePlayer] cannot create audiolink dir:" << dir;
        return filePath;
    }

    const QString linkPath = dir + "/" + fi.completeBaseName() + ".mp3";
    // 同一首歌重复播放时重建链接：目标不变，宿主已打开的 fd 不受影响。
    QFile::remove(linkPath);
    if (!QFile::link(fi.absoluteFilePath(), linkPath)) {
        qWarning() << "[NeteasePlayer] cannot create audiolink:" << linkPath
                   << "->" << fi.absoluteFilePath();
        return filePath;
    }
    return linkPath;
}

void NeteasePlayer::playWithSystemPlayer(const QString &filePath) {
    qDebug() << "[NeteasePlayer] playWithSystemPlayer (PenMods style), file:" << filePath;

    if (filePath.isEmpty()) {
        emit errorOccurred("文件路径为空");
        return;
    }

    QFileInfo fi(filePath);
    if (!fi.exists()) {
        emit errorOccurred("文件不存在: " + filePath);
        return;
    }

    if (!hasSystemPlayerSymbols()) {
        qCritical() << "[systemPlayer] required PenMods symbols missing; this device only supports the system player";
        emit errorOccurred("当前设备缺少系统播放器符号，无法播放");
        return;
    }

    // ========== 函数指针类型定义（完全对齐 PenMods） ==========
    typedef void* (*InstanceFunc)();
    typedef void  (*CtorFunc)(void*, void*);
    typedef void* (*PlayAudioFunc)(void*, YColumnMediaEntity*, bool);
    typedef void* (*ShowPlayerFunc)(void*);
    typedef void  (*WipeDataFunc)(void*);
    typedef bool  (*SetColumnFunc)(void*, const QString&);
    typedef void  (*OnClickedPlayFunc)(void*);
    typedef int   (*PlayStateFunc)(void*);
    typedef void  (*SetHasLrcFunc)(void*, bool);
    typedef void  (*CloseRepeatFunc)(void*);

    // ========== 获取所有系统符号（通过 ELF .symtab 解析） ==========
    InstanceFunc mediaManagerInstance = (InstanceFunc)resolveSymbol("_ZN10YSingletonI13YMediaManagerE8instanceEv");
    InstanceFunc mpmInstance = (InstanceFunc)resolveSymbol("_ZN10YSingletonI19YMediaPlayerManagerE8instanceEv");
    CtorFunc entityCtor = (CtorFunc)resolveSymbol("_ZN18YColumnMediaEntityC2EP7QObject");
    PlayAudioFunc playAudio = (PlayAudioFunc)resolveSymbol("_ZN13YMediaManager9playAudioERK18YColumnMediaEntityb");
    WipeDataFunc wipeData = (WipeDataFunc)resolveSymbol("_ZN19YMediaPlayerManager8wipeDataEv");
    SetColumnFunc setColumn = (SetColumnFunc)resolveSymbol("_ZN7YGlobal23setAudioPlayingColomnIdERK7QString");
    InstanceFunc globalInstance = (InstanceFunc)resolveSymbol("_ZN10YSingletonI7YGlobalE8instanceEv");
    ShowPlayerFunc showPlayer = (ShowPlayerFunc)resolveSymbol("_ZN7YGlobal15showAudioPlayerEv");
    OnClickedPlayFunc onClickedPlay = (OnClickedPlayFunc)resolveSymbol("_ZN19YMediaPlayerManager13onClickedPlayEv");
    PlayStateFunc playState = (PlayStateFunc)resolveSymbol("_ZNK19YMediaPlayerManager9playStateEv");
    SetHasLrcFunc setHasLrc = (SetHasLrcFunc)resolveSymbol("_ZN19YMediaPlayerManager9setHasLrcEb");
    CloseRepeatFunc closeRepeat = (CloseRepeatFunc)resolveSymbol("_ZN19YMediaPlayerManager11closeRepeatEv");

    qDebug() << "[NeteasePlayer] symbols:"
             << "mediaMgrInst=" << (void*)mediaManagerInstance
             << "mpmInst=" << (void*)mpmInstance
             << "entityCtor=" << (void*)entityCtor
             << "playAudio=" << (void*)playAudio
             << "wipeData=" << (void*)wipeData
             << "setColumn=" << (void*)setColumn
             << "globalInst=" << (void*)globalInstance
             << "showPlayer=" << (void*)showPlayer
             << "onClickedPlay=" << (void*)onClickedPlay
             << "playState=" << (void*)playState;

    if (!mediaManagerInstance || !entityCtor || !playAudio) {
        emit errorOccurred("缺少核心符号: mediaManager/entityCtor/playAudio");
        return;
    }

    // ========== Step 1: 获取单例（用 instance() 方法，安全） ==========
    qDebug() << "[NeteasePlayer] step1: get instances...";
    void* mediaManager = mediaManagerInstance();
    void* mpm = mpmInstance ? mpmInstance() : nullptr;
    void* global = globalInstance ? globalInstance() : nullptr;
    qDebug() << "[NeteasePlayer] instances: mediaManager=" << mediaManager
             << "mpm=" << mpm << "global=" << global;

    // ========== Step 2: wipeData（PenMods 必备） ==========
    if (wipeData && mpm) {
        qDebug() << "[NeteasePlayer] step2: wipeData...";
        wipeData(mpm);
        qDebug() << "[NeteasePlayer] step2: wipeData done";
    }

    // ========== Step 3: setAudioPlayingColomnId("myimport")（PenMods 必备） ==========
    if (setColumn && global) {
        qDebug() << "[NeteasePlayer] step3: setAudioPlayingColomnId(myimport)...";
        bool ret = setColumn(global, QString("myimport"));
        qDebug() << "[NeteasePlayer] step3: setColumn returned" << ret;
    }

    // ========== Step 4: 创建 YColumnMediaEntity（完全对齐 PenMods 字段） ==========
    qDebug() << "[NeteasePlayer] step4: create entity, sizeof=" << sizeof(YColumnMediaEntity);
    char* memory = new char[sizeof(YColumnMediaEntity)];
    memset(memory, 0, sizeof(YColumnMediaEntity));
    entityCtor(memory, nullptr);
    YColumnMediaEntity* entity = reinterpret_cast<YColumnMediaEntity*>(memory);

    static int mediaId = 0;
    mediaId--;
    entity->mId              = mediaId;
    entity->mMediaId         = QString::number(mediaId);
    entity->mOwnerId         = "fake_column_hsxjsbw";  // PenMods 的 PLAYER_FAKE_COLUMN_ID
    entity->mColumnId        = "fake_column_hsxjsbw";
    entity->mIsDir           = false;
    entity->mDownloadState   = 1;  // DownloadState::SUCCEED (PenMods 枚举值)
    entity->mTitle           = fi.fileName();
    // 非 mp3 交给宿主时需要临时 .mp3 软链接（见 prepareTempAudioLink）
    entity->mLocalFile       = prepareTempAudioLink(filePath);
    // 查找同目录同名 .lrc，交给系统播放器显示歌词
    bool hasLrc = false;
    {
        QString lrcPath = fi.absolutePath() + "/" + fi.completeBaseName() + ".lrc";
        if (QFileInfo::exists(lrcPath)) {
            entity->mLrcFile = lrcPath;
            hasLrc = true;
        }
    }
    entity->mDuration        = 0;
    entity->mProgress        = 0;
    entity->mSrcAudioVisible = true;
    qDebug() << "[NeteasePlayer] step4: entity ready, title=" << entity->mTitle
             << "file=" << entity->mLocalFile;

    // ========== Step 5: playAudio（核心播放） ==========
    qDebug() << "[NeteasePlayer] step5: playAudio...";
    void* result = playAudio(mediaManager, entity, true);
    qDebug() << "[NeteasePlayer] step5: playAudio returned" << result;

    // Step 6 已移除：不弹出宿主系统播放器界面，避免宿主用自带列表接管播放；
    // 播放队列完全由插件播放页按插件歌单列表控制。
    Q_UNUSED(showPlayer);

    // ========== Step 7: 校正播放状态 ==========
    if (mpm && playState && onClickedPlay) {
        int state = playState(mpm);
        qDebug() << "[NeteasePlayer] step7: playState=" << state
                 << "(PLAYING=0/PAUSED=1/STOPPED=2)";
        // 只有「没在播放」时才需要补一次播放点击；正在播放时再点会变成暂停。
        if (state != HOST_PLAYING) {
            qDebug() << "[NeteasePlayer] step7: not playing, calling onClickedPlay...";
            onClickedPlay(mpm);
            qDebug() << "[NeteasePlayer] step7: onClickedPlay done";
        }
        // 歌词标记与关闭单曲循环必须每次都执行：playAudio 可能已经直接进入播放态，
        // 此时上面的 onClickedPlay 分支不会走到。
        if (setHasLrc) {
            setHasLrc(mpm, hasLrc);
            qDebug() << "[NeteasePlayer] step7: setHasLrc =" << hasLrc << "lrc=" << entity->mLrcFile;
        }
        // 关掉单曲循环，否则一首歌播完会从头再放、也不会触发下一首
        if (closeRepeat) {
            closeRepeat(mpm);
            qDebug() << "[NeteasePlayer] step7: closeRepeat done";
        }
    }

    // ========== 清理 ==========
    // 宿主会拷贝实体；这里按 PenMods 的做法销毁实体本身（而不是只释放 char[]），
    // 否则实体里的 QString/QObject 成员不会析构，每首歌泄漏一份。
    delete entity;
    entity = nullptr;
    m_source = filePath;
    emit sourceChanged(filePath);
    setPlaying(true);
    m_usingSystemPlayer = true;

    // 启动定时器轮询系统播放器状态，检测播放完成
    m_sawPlaying = false;
    if (!m_systemPlayerTimer) {
        m_systemPlayerTimer = new QTimer(this);
        connect(m_systemPlayerTimer, &QTimer::timeout, this, &NeteasePlayer::checkSystemPlayerState);
    }
    m_systemPlayerTimer->start(2000);  // 每2秒检查一次
    qDebug() << "[NeteasePlayer] DONE: system player playback started, monitoring...";
}

void NeteasePlayer::togglePause() {
    typedef void *(*InstanceFunc)();
    typedef int (*PlayStateFunc)(void *);
    typedef void (*ClickFunc)(void *);
    auto mpmInstance = (InstanceFunc)resolveSymbol("_ZN10YSingletonI19YMediaPlayerManagerE8instanceEv");
    auto playState = (PlayStateFunc)resolveSymbol("_ZNK19YMediaPlayerManager9playStateEv");
    auto onClickedPlay = (ClickFunc)resolveSymbol("_ZN19YMediaPlayerManager13onClickedPlayEv");
    auto onClickedPause = (ClickFunc)resolveSymbol("_ZN19YMediaPlayerManager14onClickedPauseEv");
    if (!mpmInstance || !playState) return;
    void *mpm = mpmInstance();
    if (!mpm) return;
    const int state = playState(mpm);
    if (state == HOST_PLAYING) {
        if (onClickedPause) onClickedPause(mpm);
    } else {
        if (onClickedPlay) onClickedPlay(mpm);
    }
    qDebug() << "[NeteasePlayer] togglePause, previous state:" << state;
}

int NeteasePlayer::hostPlayState() {
    typedef void *(*InstanceFunc)();
    typedef int (*PlayStateFunc)(void *);
    auto mpmInstance = (InstanceFunc)resolveSymbol("_ZN10YSingletonI19YMediaPlayerManagerE8instanceEv");
    auto playState = (PlayStateFunc)resolveSymbol("_ZNK19YMediaPlayerManager9playStateEv");
    if (!mpmInstance || !playState) return -1;
    void *mpm = mpmInstance();
    if (!mpm) return -1;
    return playState(mpm);
}

qint64 NeteasePlayer::positionMs() {
    typedef void *(*InstanceFunc)();
    typedef qint64 (*PosFunc)(void *);
    auto mpmInstance = (InstanceFunc)resolveSymbol("_ZN10YSingletonI19YMediaPlayerManagerE8instanceEv");
    auto posFn = (PosFunc)resolveSymbol("_ZNK19YMediaPlayerManager10currentPosEv");
    if (!mpmInstance || !posFn) return 0;
    void *mpm = mpmInstance();
    if (!mpm) return 0;
    const qint64 v = posFn(mpm);
    return v > 0 ? v : 0;
}

qint64 NeteasePlayer::durationMs() {
    typedef void *(*InstanceFunc)();
    typedef qint64 (*DurFunc)(void *);
    auto mpmInstance = (InstanceFunc)resolveSymbol("_ZN10YSingletonI19YMediaPlayerManagerE8instanceEv");
    auto durFn = (DurFunc)resolveSymbol("_ZNK19YMediaPlayerManager8durationEv");
    if (!mpmInstance || !durFn) return 0;
    void *mpm = mpmInstance();
    if (!mpm) return 0;
    const qint64 v = durFn(mpm);
    return v > 0 ? v : 0;
}

// 跳转进度：宿主符号 _ZN19YMediaPlayerManager13setCurrentPosERKx（const qint64&），
// 与 PenMods MusicPlayer 切歌归零进度用的是同一个符号。
bool NeteasePlayer::seekTo(qint64 ms) {
    if (ms < 0) ms = 0;
    typedef void *(*InstanceFunc)();
    typedef void *(*SetPosFunc)(void *, const qint64 &);
    auto mpmInstance = (InstanceFunc)resolveSymbol("_ZN10YSingletonI19YMediaPlayerManagerE8instanceEv");
    auto setPos = (SetPosFunc)resolveSymbol("_ZN19YMediaPlayerManager13setCurrentPosERKx");
    if (!mpmInstance || !setPos) return false;
    void *mpm = mpmInstance();
    if (!mpm) return false;
    qint64 pos = ms;
    setPos(mpm, pos);
    qDebug() << "[NeteasePlayer] seekTo" << ms << "ok";
    return true;
}

// 直接扫描本地音乐目录，离线兜底（字段与 Go server /local/list 保持一致）
QString NeteasePlayer::scanLocalMusic() {
    QJsonArray arr;
    const QString root = "/userdisk/Music";
    QDirIterator it(root, QDirIterator::Subdirectories | QDirIterator::FollowSymlinks);
    while (it.hasNext()) {
        it.next();
        QFileInfo fi = it.fileInfo();
        if (!fi.isFile()) continue;
        const QString path = fi.absoluteFilePath();
        if (path.contains("/cache/")) continue;
        const QString ext = fi.suffix().toLower();
        if (ext != "mp3" && ext != "flac" && ext != "m4a" && ext != "aac" && ext != "wav" && ext != "ogg") continue;

        QJsonObject obj;
        const QString baseName = fi.completeBaseName();
        obj.insert("name", baseName);
        obj.insert("path", path);
        obj.insert("size", fi.size());
        obj.insert("sizeStr", QString("%1MB").arg(fi.size() / 1024.0 / 1024.0, 0, 'f', 1));
        obj.insert("modTime", fi.lastModified().toSecsSinceEpoch());
        obj.insert("ext", "." + ext);

        // 同名 .lrc（与系统播放器歌词逻辑一致）
        QString lrcPath = fi.absolutePath() + "/" + baseName + ".lrc";
        QFileInfo lrcInfo(lrcPath);
        bool lrcOK = lrcInfo.exists() && lrcInfo.size() > 0;
        obj.insert("lrc", lrcOK);
        obj.insert("lrcPath", lrcOK ? lrcPath : QString());

        // 同名 .json 元数据（歌单内顺序 index、歌手 artist），尽力而为
        QFile metaFile(fi.absolutePath() + "/" + baseName + ".json");
        if (metaFile.open(QIODevice::ReadOnly)) {
            QJsonDocument md = QJsonDocument::fromJson(metaFile.readAll());
            metaFile.close();
            if (md.isObject()) {
                QJsonObject mo = md.object();
                obj.insert("artist", mo.value("artist").toString());
                obj.insert("index", mo.value("index").toInt());
            }
        }

        // 所属目录（相对 /userdisk/Music），与 server 一致："netease" / "netease/<歌单名>"
        QString folder = fi.absolutePath();
        if (folder.startsWith(root)) folder = folder.mid(root.length());
        while (folder.startsWith("/")) folder.remove(0, 1);
        folder.replace('\\', '/');
        obj.insert("folder", folder);

        arr.append(obj);
    }
    return QString::fromUtf8(QJsonDocument(arr).toJson(QJsonDocument::Compact));
}

// 轮询系统播放器状态，检测播放完成
void NeteasePlayer::checkSystemPlayerState() {
    if (!m_usingSystemPlayer || !m_playing) return;

    typedef int (*PlayStateFunc)(void*);
    PlayStateFunc playState = (PlayStateFunc)resolveSymbol("_ZNK19YMediaPlayerManager9playStateEv");
    typedef void* (*InstanceFunc)();
    InstanceFunc mpmInstance = (InstanceFunc)resolveSymbol("_ZN10YSingletonI19YMediaPlayerManagerE8instanceEv");

    if (!mpmInstance || !playState) return;

    void* mpm = mpmInstance();
    if (!mpm) return;

    int state = playState(mpm);
    // PlayState: 0=PLAYING, 1=PAUSED, 2=STOPPED
    if (state == HOST_PLAYING) {
        m_sawPlaying = true;
        return;
    }
    // 暂停(1)不算播放结束；只有「播放过且已停止(2)」才认为这首放完了
    if (state == HOST_STOPPED && m_sawPlaying) {
        qDebug() << "[NeteasePlayer] system player finished, state=" << state;
        m_systemPlayerTimer->stop();
        m_usingSystemPlayer = false;
        m_sawPlaying = false;
        setPlaying(false);
        emit finished();
    }
}
