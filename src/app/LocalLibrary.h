#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QString>
#include <QStringList>

// 本地音乐 / 下载列表 / 搜索历史的扫描与读写（原 Go server 的本地逻辑）。
namespace netease {
namespace local {

QString sanitizeFilename(const QString &name);

// 读取 <base>.json 里的歌曲 id（读不到返回空串）
QString readSongId(const QString &audioPath);

bool writeSongMetadata(qint64 id, const QString &name, const QString &artist,
                       const QString &audioPath, int trackIndex,
                       const QString &level = QString());

// 读取侧车里的音质（缺失时按扩展名推断：.flac → lossless，其余返回空）
QString readSongLevel(const QString &audioPath);

// 按「文件夹 + 歌单内序号 + 曲名」排序的已下载音频绝对路径（排除 cache），
// 供系统播放页接管切歌时使用。
QStringList downloadedAudioPathsOrdered();

// /downloads：只列 /userdisk/Music/netease（不含 cache）
QJsonObject downloadsList();

// /local/list：列 /userdisk/Music 下全部音频（跳过缓存目录）
QJsonObject localList();

QJsonObject localDelete(const QString &path);
QJsonObject localDeleteMany(const QStringList &paths);
QJsonObject localLyric(const QString &pathOrId);

QString findDownloadedLrcById(const QString &id);

void flattenLegacySongFolders();
void cleanOldCache();

// 搜索历史（/userdisk/Music/netease/search_history.json，最多 20 条）
QStringList loadSearchHistory();
bool saveSearchHistory(const QStringList &list);
QJsonObject searchHistoryGet();
QJsonObject searchHistoryAdd(const QString &keyword);
QJsonObject searchHistoryClear();

} // namespace local
} // namespace netease
