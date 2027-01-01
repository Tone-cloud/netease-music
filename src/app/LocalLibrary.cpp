#include "app/LocalLibrary.h"
#include "core/AppPaths.h"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QSaveFile>
#include <QVector>
#include <algorithm>

namespace netease {
namespace local {

namespace {

bool isAudioExt(const QString &ext, bool includeWavOgg) {
    if (ext == QLatin1String(".mp3") || ext == QLatin1String(".flac")
        || ext == QLatin1String(".m4a") || ext == QLatin1String(".aac"))
        return true;
    if (includeWavOgg
        && (ext == QLatin1String(".wav") || ext == QLatin1String(".ogg")))
        return true;
    return false;
}

bool isUnderCache(const QString &path) {
    const QString clean = QDir::cleanPath(path);
    const QString cache = QDir::cleanPath(netease::cacheDir());
    return clean == cache || clean.startsWith(cache + QLatin1Char('/'));
}

QString extWithDot(const QString &path) {
    const QString ext = QFileInfo(path).suffix().toLower();
    return ext.isEmpty() ? QString() : QStringLiteral(".") + ext;
}

QString lrcPathIfOk(const QString &lrcPath) {
    const QFileInfo fi(lrcPath);
    return (fi.exists() && fi.size() > 0) ? lrcPath : QString();
}

// 读取音频同目录同名的 .json 侧车元数据（id / artist / index 等）
QJsonObject readSidecarMeta(const QFileInfo &audio) {
    QFile f(audio.absolutePath() + QLatin1Char('/') + audio.completeBaseName()
            + QStringLiteral(".json"));
    if (!f.open(QIODevice::ReadOnly)) return QJsonObject();
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    return doc.isObject() ? doc.object() : QJsonObject();
}

QString levelFromMeta(const QJsonObject &meta, const QString &audioPath) {
    const QString lv = meta.value(QStringLiteral("level")).toString().trimmed();
    if (!lv.isEmpty()) return lv;
    if (audioPath.endsWith(QStringLiteral(".flac"), Qt::CaseInsensitive))
        return QStringLiteral("lossless");
    return QString();
}

} // namespace

QString sanitizeFilename(const QString &name) {
    QString s = name;
    const QString bad = QStringLiteral("/\\:*?\"<>|");
    for (const QChar &c : bad) s.replace(c, QLatin1Char('_'));
    return s.trimmed();
}

QString readSongId(const QString &audioPath) {
    const QFileInfo fi(audioPath);
    const QString metaPath = fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName()
                             + QStringLiteral(".json");
    QFile f(metaPath);
    if (!f.open(QIODevice::ReadOnly)) return QString();
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isObject()) return QString();
    const QJsonValue v = doc.object().value(QStringLiteral("id"));
    if (v.isString()) return v.toString();
    if (v.isDouble()) return QString::number(static_cast<qint64>(v.toDouble()));
    return QString();
}

bool writeSongMetadata(qint64 id, const QString &name, const QString &artist,
                       const QString &audioPath, int trackIndex, const QString &level) {
    QJsonObject meta;
    meta.insert(QStringLiteral("id"), QString::number(id));
    meta.insert(QStringLiteral("name"), name);
    meta.insert(QStringLiteral("artist"), artist);
    meta.insert(QStringLiteral("index"), trackIndex);
    if (!level.isEmpty()) meta.insert(QStringLiteral("level"), level);
    const QFileInfo fi(audioPath);
    const QString metaPath = fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName()
                             + QStringLiteral(".json");
    QSaveFile f(metaPath);
    if (!f.open(QIODevice::WriteOnly)) return false;
    f.write(QJsonDocument(meta).toJson(QJsonDocument::Compact));
    return f.commit();
}

QString readSongLevel(const QString &audioPath) {
    const QFileInfo fi(audioPath);
    return levelFromMeta(readSidecarMeta(fi), audioPath);
}

QStringList downloadedAudioPathsOrdered() {
    struct Entry {
        QString folder;
        int index = 0;
        QString name;
        QString path;
    };
    QVector<Entry> entries;
    const QString root = netease::musicDir();
    QDir rootDir(root);
    QDirIterator it(root, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        const QFileInfo fi = it.fileInfo();
        if (!fi.isFile() || isUnderCache(fi.absoluteFilePath())) continue;
        if (!isAudioExt(extWithDot(fi.fileName()), false)) continue;
        QJsonObject meta = readSidecarMeta(fi);
        Entry e;
        e.path = fi.absoluteFilePath();
        QString folder = rootDir.relativeFilePath(fi.absolutePath());
        if (folder == QLatin1String(".")) folder.clear();
        e.folder = folder;
        e.index = meta.value(QStringLiteral("index")).toInt();
        e.name = meta.value(QStringLiteral("name")).toString();
        if (e.name.isEmpty()) e.name = fi.completeBaseName();
        entries.append(e);
    }
    std::sort(entries.begin(), entries.end(), [](const Entry &a, const Entry &b) {
        if (a.folder != b.folder) return a.folder < b.folder;
        const int ia = a.index > 0 ? a.index : 1000000;
        const int ib = b.index > 0 ? b.index : 1000000;
        if (ia != ib) return ia < ib;
        return a.name.localeAwareCompare(b.name) < 0;
    });
    QStringList out;
    out.reserve(entries.size());
    for (const Entry &e : entries) out.append(e.path);
    return out;
}

QJsonObject downloadsList() {
    QJsonArray list;
    const QString root = netease::musicDir();
    QDirIterator it(root, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        const QFileInfo fi = it.fileInfo();
        if (!fi.isFile() || isUnderCache(fi.absoluteFilePath())) continue;
        const QString ext = extWithDot(fi.fileName());
        if (!isAudioExt(ext, false)) continue;

        QJsonObject meta = readSidecarMeta(fi);
        QString name = meta.value(QStringLiteral("name")).toString();
        if (name.isEmpty()) name = fi.completeBaseName();
        const QString lrc = fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName()
                            + QStringLiteral(".lrc");
        const QString lrcOk = lrcPathIfOk(lrc);

        QJsonObject o;
        o.insert(QStringLiteral("id"), meta.value(QStringLiteral("id")).toVariant().toString());
        o.insert(QStringLiteral("name"), name);
        o.insert(QStringLiteral("artist"), meta.value(QStringLiteral("artist")).toString());
        o.insert(QStringLiteral("path"), fi.absoluteFilePath());
        o.insert(QStringLiteral("size"),
                 QString::number(fi.size() / 1024.0 / 1024.0, 'f', 1) + QStringLiteral("MB"));
        o.insert(QStringLiteral("lrc"), !lrcOk.isEmpty());
        o.insert(QStringLiteral("lrcPath"), lrcOk);
        o.insert(QStringLiteral("level"), levelFromMeta(meta, fi.fileName()));
        o.insert(QStringLiteral("index"), meta.value(QStringLiteral("index")).toInt());
        list.append(o);
    }
    QJsonObject out;
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("files"), list);
    return out;
}

QJsonObject localList() {
    QJsonArray list;
    const QString root = netease::localMusicRoot();
    QDir rootDir(root);
    QDirIterator it(root, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        const QFileInfo fi = it.fileInfo();
        if (!fi.isFile()) continue;
        const QString path = fi.absoluteFilePath();
        if (path.contains(QStringLiteral("/cache/"))) continue;
        const QString ext = extWithDot(path);
        if (!isAudioExt(ext, true)) continue;

        const QString lrc = fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName()
                            + QStringLiteral(".lrc");
        const QString lrcOk = lrcPathIfOk(lrc);

        const QJsonObject meta = readSidecarMeta(fi);
        const QString artist = meta.value(QStringLiteral("artist")).toString();
        const int index = meta.value(QStringLiteral("index")).toInt();
        QString folder = rootDir.relativeFilePath(fi.absolutePath());
        if (folder == QLatin1String(".")) folder.clear();

        QJsonObject o;
        o.insert(QStringLiteral("name"), fi.completeBaseName());
        o.insert(QStringLiteral("path"), path);
        o.insert(QStringLiteral("size"), static_cast<double>(fi.size()));
        o.insert(QStringLiteral("sizeStr"),
                 QString::number(fi.size() / 1024.0 / 1024.0, 'f', 1) + QStringLiteral("MB"));
        o.insert(QStringLiteral("modTime"), static_cast<double>(fi.lastModified().toSecsSinceEpoch()));
        o.insert(QStringLiteral("ext"), ext);
        o.insert(QStringLiteral("lrc"), !lrcOk.isEmpty());
        o.insert(QStringLiteral("lrcPath"), lrcOk);
        o.insert(QStringLiteral("artist"), artist);
        o.insert(QStringLiteral("index"), index);
        o.insert(QStringLiteral("folder"), folder);
        o.insert(QStringLiteral("level"), levelFromMeta(meta, path));
        list.append(o);
    }
    QJsonObject out;
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("files"), list);
    out.insert(QStringLiteral("count"), list.size());
    return out;
}

QJsonObject localDelete(const QString &path) {
    QJsonObject out;
    if (path.isEmpty()) {
        out.insert(QStringLiteral("code"), 500);
        out.insert(QStringLiteral("msg"), QStringLiteral("缺少 path"));
        return out;
    }
    const QString cleanRoot = QDir::cleanPath(netease::localMusicRoot());
    const QString cleanPath = QDir::cleanPath(path);
    if (!cleanPath.startsWith(cleanRoot + QLatin1Char('/'))) {
        out.insert(QStringLiteral("code"), 500);
        out.insert(QStringLiteral("msg"), QStringLiteral("路径不合法"));
        return out;
    }
    const QFileInfo fi(cleanPath);
    if (!fi.isFile() || !isAudioExt(extWithDot(cleanPath), true)) {
        out.insert(QStringLiteral("code"), 500);
        out.insert(QStringLiteral("msg"), QStringLiteral("只能删除音频文件"));
        return out;
    }
    if (!QFile::remove(cleanPath)) {
        out.insert(QStringLiteral("code"), 500);
        out.insert(QStringLiteral("msg"), QStringLiteral("删除失败"));
        return out;
    }
    // 同步清理同目录同名的歌词与侧车元数据，避免留下孤立文件
    const QString base = fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName();
    QFile::remove(base + QStringLiteral(".lrc"));
    QFile::remove(base + QStringLiteral(".json"));
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("msg"), QStringLiteral("已删除"));
    return out;
}

QJsonObject localDeleteMany(const QStringList &paths) {
    QJsonObject out;
    if (paths.isEmpty()) {
        out.insert(QStringLiteral("code"), 500);
        out.insert(QStringLiteral("msg"), QStringLiteral("未选择歌曲"));
        return out;
    }
    int deleted = 0;
    int failed = 0;
    for (const QString &p : paths) {
        const QJsonObject r = localDelete(p);
        if (r.value(QStringLiteral("code")).toInt() == 200) ++deleted;
        else ++failed;
    }
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("deleted"), deleted);
    out.insert(QStringLiteral("failed"), failed);
    out.insert(QStringLiteral("msg"), QStringLiteral("已删除 %1 首").arg(deleted));
    return out;
}

QJsonObject localLyric(const QString &pathOrId) {
    QString p = pathOrId;
    QJsonObject out;
    if (p.isEmpty()) {
        out.insert(QStringLiteral("code"), 500);
        out.insert(QStringLiteral("msg"), QStringLiteral("未找到本地歌词"));
        return out;
    }
    // 本地音乐/下载歌曲都可以读取同目录同名 .lrc，统一限定在 /userdisk/Music 下
    const QString cleanRoot = QDir::cleanPath(netease::localMusicRoot());
    const QString cleanPath = QDir::cleanPath(p);
    if (cleanPath != cleanRoot && !cleanPath.startsWith(cleanRoot + QLatin1Char('/'))) {
        out.insert(QStringLiteral("code"), 500);
        out.insert(QStringLiteral("msg"), QStringLiteral("路径不合法"));
        return out;
    }
    QFile f(cleanPath);
    if (!f.open(QIODevice::ReadOnly)) {
        out.insert(QStringLiteral("code"), 500);
        out.insert(QStringLiteral("msg"), QStringLiteral("读取歌词失败"));
        return out;
    }
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("lyric"), QString::fromUtf8(f.readAll()));
    out.insert(QStringLiteral("path"), cleanPath);
    return out;
}

QString findDownloadedLrcById(const QString &id) {
    if (id.isEmpty()) return QString();
    QDirIterator it(netease::musicDir(), QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        const QFileInfo fi = it.fileInfo();
        if (!fi.isFile() || isUnderCache(fi.absoluteFilePath())) continue;
        if (fi.suffix().toLower() != QLatin1String("json")) continue;
        QFile f(fi.absoluteFilePath());
        if (!f.open(QIODevice::ReadOnly)) continue;
        const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
        if (!doc.isObject()) continue;
        const QString mid = doc.object().value(QStringLiteral("id")).toVariant().toString();
        if (mid != id) continue;
        const QString lrc = fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName()
                            + QStringLiteral(".lrc");
        if (!lrcPathIfOk(lrc).isEmpty()) return lrc;
    }
    return QString();
}

void flattenLegacySongFolders() {
    const QString root = netease::musicDir();
    QDir rootDir(root);
    if (!rootDir.exists()) return;
    const QFileInfoList entries = rootDir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);
    int moved = 0;
    for (const QFileInfo &e : entries) {
        const QString dir = e.absoluteFilePath();
        if (isUnderCache(dir)) continue;
        const QString srcAudio = dir + QLatin1Char('/') + e.fileName() + QStringLiteral(".mp3");
        if (!QFileInfo::exists(srcAudio)) continue;

        bool single = true;
        const QFileInfoList files = QDir(dir).entryInfoList(QDir::Files);
        for (const QFileInfo &f : files) {
            if (f.suffix().toLower() == QLatin1String("mp3")
                && f.fileName() != e.fileName() + QStringLiteral(".mp3")) {
                single = false;
                break;
            }
        }
        if (!single) continue;
        const QString destBase = root + QLatin1Char('/') + e.fileName();
        if (QFileInfo::exists(destBase + QStringLiteral(".mp3"))) continue;

        const QStringList exts = {QStringLiteral(".mp3"), QStringLiteral(".lrc"),
                                  QStringLiteral(".json")};
        for (const QString &ext : exts) {
            const QString src = dir + QLatin1Char('/') + e.fileName() + ext;
            if (!QFileInfo::exists(src)) continue;
            QFile::rename(src, destBase + ext);
        }
        QDir().rmdir(dir);
        ++moved;
    }
    if (moved > 0)
        qInfo() << "[flatten] moved" << moved << "legacy single-song folders to" << root;
}

void cleanOldCache() {
    QDir dir(netease::cacheDir());
    if (!dir.exists()) return;
    const QDateTime cutoff = QDateTime::currentDateTime().addDays(-7);
    int cleaned = 0;
    const QFileInfoList files = dir.entryInfoList(QDir::Files);
    for (const QFileInfo &fi : files) {
        if (fi.lastModified() < cutoff) {
            QFile::remove(fi.absoluteFilePath());
            ++cleaned;
        }
    }
    if (cleaned > 0) qInfo() << "[cache] removed" << cleaned << "expired cache files";
}

// ── search history ──

QStringList loadSearchHistory() {
    QStringList list;
    QFile f(netease::searchHistoryFile());
    if (!f.open(QIODevice::ReadOnly)) return list;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    if (!doc.isArray()) return list;
    for (const QJsonValue &v : doc.array()) {
        if (v.isString()) list.append(v.toString());
    }
    return list;
}

bool saveSearchHistory(const QStringList &list) {
    QDir().mkpath(netease::musicDir());
    QSaveFile f(netease::searchHistoryFile());
    if (!f.open(QIODevice::WriteOnly)) return false;
    QJsonArray arr;
    for (const QString &s : list) arr.append(s);
    f.write(QJsonDocument(arr).toJson(QJsonDocument::Compact));
    return f.commit();
}

QJsonObject searchHistoryGet() {
    QJsonArray arr;
    for (const QString &s : loadSearchHistory()) arr.append(s);
    QJsonObject out;
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("history"), arr);
    return out;
}

QJsonObject searchHistoryAdd(const QString &keyword) {
    const QString kw = keyword.trimmed();
    QJsonObject out;
    if (kw.isEmpty()) {
        out.insert(QStringLiteral("code"), 500);
        out.insert(QStringLiteral("msg"), QStringLiteral("关键词为空"));
        return out;
    }
    QStringList list = loadSearchHistory();
    QStringList next;
    next.append(kw);
    for (const QString &item : list) {
        if (item != kw) next.append(item);
    }
    while (next.size() > 20) next.removeLast();
    saveSearchHistory(next);
    QJsonArray arr;
    for (const QString &s : next) arr.append(s);
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("history"), arr);
    return out;
}

QJsonObject searchHistoryClear() {
    saveSearchHistory(QStringList());
    QJsonObject out;
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("msg"), QStringLiteral("已清除"));
    return out;
}

} // namespace local
} // namespace netease
