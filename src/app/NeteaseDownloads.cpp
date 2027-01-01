#include "app/NeteaseDownloads.h"
#include "api/WeapiClient.h"
#include "app/LocalLibrary.h"
#include "core/AppPaths.h"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QSaveFile>
#include <QTimer>
#include <memory>

namespace {

bool fileNonEmpty(const QString &path) {
    const QFileInfo fi(path);
    return fi.exists() && fi.size() > 0;
}

// 音质仅接受网易云播放地址接口支持的 3 档，其余回退标准音质
QString normalizeLevel(const QString &level) {
    if (level == QLatin1String("higher") || level == QLatin1String("exhigh"))
        return level;
    return QStringLiteral("standard");
}

} // namespace

NeteaseDownloads::NeteaseDownloads(NeteaseWeapi *weapi, QObject *parent)
    : QObject(parent), m_weapi(weapi) {}

NeteaseDownloads::~NeteaseDownloads() { shutdown(); }

void NeteaseDownloads::shutdown() {
    if (m_shuttingDown) return;
    m_shuttingDown = true;
    m_batchCancel = true;
    m_batch.running = false;
    if (m_activeReply && m_activeReply->isRunning()) m_activeReply->abort();
}

void NeteaseDownloads::setTransfer(const QString &action, const QString &fileName,
                                   qint64 total, qint64 done, bool running,
                                   const QString &error) {
    m_transfer.action = action;
    m_transfer.fileName = fileName;
    m_transfer.total = total;
    m_transfer.done = done;
    m_transfer.percent = total > 0 ? (static_cast<double>(done) * 100.0 / static_cast<double>(total))
                                    : 0.0;
    m_transfer.running = running;
    m_transfer.finished = !running;
    m_transfer.error = error;
    m_transfer.updatedAt = QDateTime::currentMSecsSinceEpoch();
}

QJsonObject NeteaseDownloads::transferStatusJson() const {
    QJsonObject s;
    s.insert(QStringLiteral("action"), m_transfer.action);
    s.insert(QStringLiteral("fileName"), m_transfer.fileName);
    s.insert(QStringLiteral("total"), static_cast<double>(m_transfer.total));
    s.insert(QStringLiteral("done"), static_cast<double>(m_transfer.done));
    s.insert(QStringLiteral("percent"), m_transfer.percent);
    s.insert(QStringLiteral("running"), m_transfer.running);
    s.insert(QStringLiteral("finished"), m_transfer.finished);
    s.insert(QStringLiteral("error"), m_transfer.error);
    s.insert(QStringLiteral("updatedAt"), static_cast<double>(m_transfer.updatedAt));
    QJsonObject out;
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("status"), s);
    return out;
}

QJsonObject NeteaseDownloads::batchStatusJson() const {
    QJsonObject s;
    s.insert(QStringLiteral("running"), m_batch.running);
    s.insert(QStringLiteral("total"), m_batch.total);
    s.insert(QStringLiteral("done"), m_batch.done);
    s.insert(QStringLiteral("failed"), m_batch.failed);
    s.insert(QStringLiteral("skipped"), m_batch.skipped);
    s.insert(QStringLiteral("currentIdx"), m_batch.currentIdx);
    s.insert(QStringLiteral("currentName"), m_batch.currentName);
    s.insert(QStringLiteral("currentSize"), static_cast<double>(m_batch.currentSize));
    s.insert(QStringLiteral("currentTotal"), static_cast<double>(m_batch.currentTotal));
    s.insert(QStringLiteral("finished"), m_batch.finished);
    s.insert(QStringLiteral("cancelled"), m_batch.cancelled);
    s.insert(QStringLiteral("level"), m_batch.level);
    QJsonObject out;
    out.insert(QStringLiteral("code"), 200);
    out.insert(QStringLiteral("status"), s);
    return out;
}

// ───────────────────────── 单曲下载 ─────────────────────────

void NeteaseDownloads::downloadSong(qint64 id, const QString &name, const QString &artist,
                                    const QString &folder, int trackIndex,
                                    bool includeLrc, const QString &level,
                                    Done done, Failed failed) {
    if (m_shuttingDown) return;
    const QString songLevel = normalizeLevel(level);

    QString targetDir = netease::musicDir();
    const QString safeFolder = netease::local::sanitizeFilename(folder);
    if (!safeFolder.isEmpty()) targetDir += QLatin1Char('/') + safeFolder;
    QDir().mkpath(targetDir);

    QString safeName = netease::local::sanitizeFilename(name);
    if (safeName.isEmpty()) safeName = QString::number(id);
    QString dlFile = targetDir + QLatin1Char('/') + safeName + QStringLiteral(".mp3");

    const QString existId = netease::local::readSongId(dlFile);
    if (!existId.isEmpty() && existId != QString::number(id)) {
        // 同名不同曲：用「歌名 - 歌手」区分
        QString alt = netease::local::sanitizeFilename(name + QStringLiteral(" - ") + artist);
        if (alt.isEmpty() || alt == safeName)
            alt = safeName + QStringLiteral(" - ") + QString::number(id);
        dlFile = targetDir + QLatin1Char('/') + alt + QStringLiteral(".mp3");
    }
    const QString lrcFile = dlFile.left(dlFile.size() - 4) + QStringLiteral(".lrc");

    auto reportExisting = [=]() {
        netease::local::writeSongMetadata(id, name, artist, dlFile, trackIndex);
        auto after = [=](bool lrcOk) {
            QJsonObject r;
            r.insert(QStringLiteral("code"), 200);
            r.insert(QStringLiteral("path"), dlFile);
            r.insert(QStringLiteral("lrcPath"), lrcFile);
            r.insert(QStringLiteral("lrc"), lrcOk);
            r.insert(QStringLiteral("level"), songLevel);
            r.insert(QStringLiteral("msg"), QStringLiteral("已存在"));
            if (done) done(r, true);
        };
        if (includeLrc) {
            ensureLyric(id, lrcFile, after);
        } else {
            after(fileNonEmpty(lrcFile));
        }
    };

    if (fileNonEmpty(dlFile)) {
        reportExisting();
        return;
    }

    QJsonObject body;
    body.insert(QStringLiteral("ids"), QStringLiteral("[") + QString::number(id) + QStringLiteral("]"));
    body.insert(QStringLiteral("level"), songLevel);
    body.insert(QStringLiteral("encodeType"), QStringLiteral("mp3"));

    m_weapi->weapiPost(QStringLiteral("/weapi/song/enhance/player/url/v1"), body,
                       [this, id, name, artist, dlFile, lrcFile, trackIndex, includeLrc,
                        songLevel, done, failed](const QJsonObject &data, const QString &err) {
        if (m_shuttingDown) return;
        if (!err.isEmpty()) {
            if (failed) failed(err);
            return;
        }
        const QJsonArray songs = data.value(QStringLiteral("data")).toArray();
        if (songs.isEmpty()) {
            if (failed) failed(QStringLiteral("无法获取播放地址"));
            return;
        }
        const QString songUrl = songs.at(0).toObject().value(QStringLiteral("url")).toString();
        if (songUrl.isEmpty()) {
            if (failed) failed(QStringLiteral("歌曲无可用播放地址（可能需要 VIP）"));
            return;
        }

        downloadUrl(songUrl, dlFile, QStringLiteral("download"),
                    [this, id, name, artist, dlFile, lrcFile, trackIndex, includeLrc,
                     songLevel, done, failed](bool ok, const QString &dlErr) {
            if (m_shuttingDown) return;
            if (!ok) {
                if (failed) failed(QStringLiteral("下载失败: ") + dlErr);
                return;
            }
            netease::local::writeSongMetadata(id, name, artist, dlFile, trackIndex);
            auto finish = [=](bool lrcOk) {
                setTransfer(QStringLiteral("download"), QFileInfo(dlFile).fileName(), 1, 1,
                            false, QString());
                QJsonObject r;
                r.insert(QStringLiteral("code"), 200);
                r.insert(QStringLiteral("path"), dlFile);
                r.insert(QStringLiteral("lrcPath"), lrcFile);
                r.insert(QStringLiteral("name"), name);
                r.insert(QStringLiteral("artist"), artist);
                r.insert(QStringLiteral("lrc"), lrcOk);
                r.insert(QStringLiteral("level"), songLevel);
                if (done) done(r, false);
            };
            if (includeLrc) {
                fetchLyric(id, lrcFile, finish);
            } else {
                finish(fileNonEmpty(lrcFile));
            }
        });
    });
}

void NeteaseDownloads::downloadUrl(const QString &url, const QString &dest,
                                   const QString &action,
                                   std::function<void(bool, const QString &)> cb) {
    QNetworkReply *reply = m_weapi->getRaw(url);
    m_activeReply = reply;

    auto file = std::make_shared<QSaveFile>(dest);
    if (!file->open(QIODevice::WriteOnly)) {
        reply->abort();
        cb(false, QStringLiteral("无法创建文件"));
        return;
    }
    auto writeFailed = std::make_shared<bool>(false);
    const QString fileName = QFileInfo(dest).fileName();
    setTransfer(action, fileName, 0, 0, true, QString());

    connect(reply, &QNetworkReply::downloadProgress, this,
            [this, action, fileName](qint64 received, qint64 total) {
                if (total > 0) setTransfer(action, fileName, total, received, true, QString());
            });
    connect(reply, &QNetworkReply::readyRead, this, [reply, file, writeFailed]() {
        if (*writeFailed) return;
        const QByteArray data = reply->readAll();
        if (!data.isEmpty() && file->write(data) != data.size()) {
            *writeFailed = true;
            reply->abort();
        }
    });
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, file, writeFailed, action, dest, fileName, cb]() {
                if (m_activeReply == reply) m_activeReply.clear();
                if (!*writeFailed && reply->bytesAvailable() > 0) {
                    const QByteArray rest = reply->readAll();
                    if (!rest.isEmpty() && file->write(rest) != rest.size())
                        *writeFailed = true;
                }
                const QNetworkReply::NetworkError err = reply->error();
                const QString errStr = reply->errorString();
                reply->deleteLater();

                bool ok = err == QNetworkReply::NoError && !*writeFailed;
                if (ok && !file->commit()) ok = false;
                if (ok) {
                    QFile::setPermissions(dest, QFileDevice::ReadOwner | QFileDevice::WriteOwner
                                                   | QFileDevice::ReadGroup | QFileDevice::ReadOther);
                    cb(true, QString());
                } else {
                    file->cancelWriting();
                    QFile::remove(dest);
                    const QString msg = *writeFailed ? QStringLiteral("写入文件失败（磁盘空间可能不足）")
                                                     : errStr;
                    setTransfer(action, fileName, m_transfer.total, m_transfer.done, false, msg);
                    cb(false, msg);
                }
            });
}

void NeteaseDownloads::fetchLyric(qint64 id, const QString &dest, std::function<void(bool)> cb) {
    QJsonObject body;
    body.insert(QStringLiteral("id"), static_cast<double>(id));
    body.insert(QStringLiteral("lv"), -1);
    body.insert(QStringLiteral("tv"), -1);
    m_weapi->weapiPost(QStringLiteral("/weapi/song/lyric"), body,
                       [this, dest, cb](const QJsonObject &data, const QString &err) {
        if (m_shuttingDown) {
            if (cb) cb(false);
            return;
        }
        if (!err.isEmpty()) {
            if (cb) cb(false);
            return;
        }
        const QString lyrics = data.value(QStringLiteral("lrc")).toObject()
                                   .value(QStringLiteral("lyric")).toString();
        if (lyrics.trimmed().isEmpty()) {
            if (cb) cb(false);
            return;
        }
        QDir().mkpath(QFileInfo(dest).absolutePath());
        QSaveFile f(dest);
        if (!f.open(QIODevice::WriteOnly)) {
            if (cb) cb(false);
            return;
        }
        f.write(lyrics.toUtf8());
        if (cb) cb(f.commit());
    });
}

void NeteaseDownloads::ensureLyric(qint64 id, const QString &dest, std::function<void(bool)> cb) {
    if (fileNonEmpty(dest)) {
        if (cb) cb(true);
        return;
    }
    fetchLyric(id, dest, cb);
}

// ───────────────────────── 批量下载 ─────────────────────────

void NeteaseDownloads::startBatch(const QVector<Task> &tasks) {
    if (m_shuttingDown || tasks.isEmpty()) return;
    if (m_batch.running) return; // 与旧 Go 版一致：已有任务在跑时忽略新请求

    m_tasks = tasks;
    m_batchIdx = 0;
    m_batchCancel = false;
    m_batch = BatchState();
    m_batch.running = true;
    m_batch.total = tasks.size();
    m_batch.currentName = tasks.at(0).name;
    m_batch.level = normalizeLevel(tasks.at(0).level);
    QTimer::singleShot(0, this, &NeteaseDownloads::runNextBatch);
}

void NeteaseDownloads::runNextBatch() {
    if (m_shuttingDown || !m_batch.running) return;
    if (m_batchCancel || m_batchIdx >= m_tasks.size()) {
        m_batch.running = false;
        m_batch.finished = !m_batchCancel;
        m_batch.cancelled = m_batchCancel;
        return;
    }

    const Task task = m_tasks.at(m_batchIdx);
    m_batch.currentIdx = m_batchIdx;
    m_batch.currentName = task.name;
    m_batch.currentSize = 0;
    m_batch.currentTotal = 0;
    const int idx = m_batchIdx;

    auto next = [this]() {
        if (m_shuttingDown) return;
        ++m_batchIdx;
        QTimer::singleShot(0, this, &NeteaseDownloads::runNextBatch);
    };

    downloadSong(task.id, task.name, task.artist, task.folder, idx + 1, true, task.level,
                 [this, next](const QJsonObject &, bool existed) {
                     if (m_shuttingDown) return;
                     if (existed) ++m_batch.skipped;
                     else ++m_batch.done;
                     next();
                 },
                 [this, next](const QString &err) {
                     if (m_shuttingDown) return;
                     ++m_batch.failed;
                     qWarning() << "[batch] download failed:" << err;
                     next();
                 });
}

void NeteaseDownloads::cancelBatch() { m_batchCancel = true; }
