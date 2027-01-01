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

bool isLosslessLevel(const QString &level) {
    return level == QLatin1String("lossless") || level == QLatin1String("hires")
           || level == QLatin1String("jyeffect") || level == QLatin1String("sky")
           || level == QLatin1String("jymaster");
}

// 支持 标准/较高/极高/无损/Hi-Res/超清母带/沉浸声/大师，其余回退标准音质
QString normalizeLevel(const QString &level) {
    const QString l = level.trimmed().toLower();
    if (l == QLatin1String("standard") || l == QLatin1String("higher")
        || l == QLatin1String("exhigh") || l == QLatin1String("lossless")
        || l == QLatin1String("hires") || l == QLatin1String("jyeffect")
        || l == QLatin1String("sky") || l == QLatin1String("jymaster"))
        return l;
    if (l == QLatin1String("flac") || l == QLatin1String("sq")) return QStringLiteral("lossless");
    if (l == QLatin1String("hi-res") || l == QLatin1String("hi_res"))
        return QStringLiteral("hires");
    if (l == QLatin1String("master")) return QStringLiteral("jyeffect");
    return QStringLiteral("standard");
}

int levelRank(const QString &level) {
    if (level == QLatin1String("standard")) return 1;
    if (level == QLatin1String("higher")) return 2;
    if (level == QLatin1String("exhigh")) return 3;
    if (level == QLatin1String("lossless")) return 4;
    if (level == QLatin1String("hires")) return 5;
    if (level == QLatin1String("jyeffect")) return 6;
    if (level == QLatin1String("sky")) return 6;
    if (level == QLatin1String("jymaster")) return 7;
    return 0;
}

QString extForType(const QString &type, bool losslessRequested) {
    const QString t = type.trimmed().toLower();
    if (t.contains(QStringLiteral("flac"))) return QStringLiteral(".flac");
    if (t.contains(QStringLiteral("m4a")) || t.contains(QStringLiteral("aac"))
        || t.contains(QStringLiteral("mp4")) || t.contains(QStringLiteral("alac")))
        return QStringLiteral(".m4a");
    if (t.contains(QStringLiteral("mp3"))) return QStringLiteral(".mp3");
    if (t.isEmpty()) return losslessRequested ? QStringLiteral(".flac") : QStringLiteral(".mp3");
    return QStringLiteral(".mp3");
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
    m_batch.paused = false;
    abortActive();
    m_active.clear();
}

void NeteaseDownloads::abortActive() {
    if (m_active && m_active->reply && m_active->reply->isRunning()) {
        m_active->reply->abort();
    } else if (m_activeReply && m_activeReply->isRunning()) {
        m_activeReply->abort();
    }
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
    if (!running) {
        m_transfer.speed = 0;
        m_transfer.paused = false;
    }
    m_transfer.updatedAt = QDateTime::currentMSecsSinceEpoch();
    if (m_batch.running && action == QLatin1String("download")) {
        m_batch.speed = m_transfer.speed;
        m_batch.paused = m_transfer.paused;
        m_batch.currentSize = done;
        m_batch.currentTotal = total;
    }
}

QJsonObject NeteaseDownloads::transferStatusJson() const {
    QJsonObject s;
    s.insert(QStringLiteral("action"), m_transfer.action);
    s.insert(QStringLiteral("fileName"), m_transfer.fileName);
    s.insert(QStringLiteral("total"), static_cast<double>(m_transfer.total));
    s.insert(QStringLiteral("done"), static_cast<double>(m_transfer.done));
    s.insert(QStringLiteral("percent"), m_transfer.percent);
    s.insert(QStringLiteral("speed"), static_cast<double>(m_transfer.speed));
    s.insert(QStringLiteral("paused"), m_transfer.paused);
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
    s.insert(QStringLiteral("upgraded"), m_batch.upgraded);
    s.insert(QStringLiteral("currentIdx"), m_batch.currentIdx);
    s.insert(QStringLiteral("currentName"), m_batch.currentName);
    s.insert(QStringLiteral("currentSize"), static_cast<double>(m_batch.currentSize));
    s.insert(QStringLiteral("currentTotal"), static_cast<double>(m_batch.currentTotal));
    s.insert(QStringLiteral("finished"), m_batch.finished);
    s.insert(QStringLiteral("cancelled"), m_batch.cancelled);
    s.insert(QStringLiteral("paused"), m_batch.paused);
    s.insert(QStringLiteral("speed"), static_cast<double>(m_batch.speed));
    s.insert(QStringLiteral("session"), m_batch.session);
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
    const bool losslessReq = isLosslessLevel(songLevel);

    QString targetDir = netease::musicDir();
    const QString safeFolder = netease::local::sanitizeFilename(folder);
    if (!safeFolder.isEmpty()) targetDir += QLatin1Char('/') + safeFolder;
    QDir().mkpath(targetDir);

    QJsonObject body;
    body.insert(QStringLiteral("ids"), QStringLiteral("[") + QString::number(id) + QStringLiteral("]"));
    body.insert(QStringLiteral("level"), songLevel);
    body.insert(QStringLiteral("encodeType"), losslessReq ? QStringLiteral("flac")
                                                          : QStringLiteral("mp3"));

    m_weapi->weapiPost(QStringLiteral("/weapi/song/enhance/player/url/v1"), body,
                       [this, id, name, artist, targetDir, trackIndex, includeLrc, songLevel,
                        losslessReq, done, failed](const QJsonObject &data, const QString &err) {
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
        const QJsonObject item = songs.at(0).toObject();
        const QString songUrl = item.value(QStringLiteral("url")).toString();
        if (songUrl.isEmpty()) {
            if (failed) failed(QStringLiteral("歌曲无可用播放地址（可能需要 VIP）"));
            return;
        }
        if (!songUrl.startsWith(QStringLiteral("http://"))
            && !songUrl.startsWith(QStringLiteral("https://"))) {
            if (failed) failed(QStringLiteral("播放地址无效"));
            return;
        }

        const QString type = item.value(QStringLiteral("type")).toString();
        const QString ext = extForType(type, losslessReq);
        const QString rawLevel = item.value(QStringLiteral("level")).toString().trimmed().toLower();
        const QString actualLevel = rawLevel.isEmpty() ? songLevel : normalizeLevel(rawLevel);

        const QString idStr = QString::number(id);
        QString safeName = netease::local::sanitizeFilename(name);
        if (safeName.isEmpty()) safeName = idStr;

        auto findExisting = [&](const QString &b, QString &outPath, QString &outLevel) -> bool {
            const QStringList exts = {QStringLiteral(".mp3"), QStringLiteral(".flac"),
                                      QStringLiteral(".m4a")};
            for (const QString &e : exts) {
                const QString p = targetDir + QLatin1Char('/') + b + e;
                if (!fileNonEmpty(p)) continue;
                if (netease::local::readSongId(p) == idStr) {
                    outPath = p;
                    outLevel = netease::local::readSongLevel(p);
                    return true;
                }
            }
            return false;
        };
        auto occupiedByOther = [&](const QString &b) -> bool {
            const QStringList exts = {QStringLiteral(".mp3"), QStringLiteral(".flac"),
                                      QStringLiteral(".m4a")};
            for (const QString &e : exts) {
                const QString p = targetDir + QLatin1Char('/') + b + e;
                if (!fileNonEmpty(p)) continue;
                if (netease::local::readSongId(p) != idStr) return true;
            }
            return false;
        };

        QString base = safeName;
        QString existingPath;
        QString existingLevel;
        bool found = findExisting(base, existingPath, existingLevel);
        if (!found && occupiedByOther(base)) {
            QString alt = netease::local::sanitizeFilename(name + QStringLiteral(" - ") + artist);
            if (alt.isEmpty() || alt == safeName) alt = safeName + QStringLiteral(" - ") + idStr;
            base = alt;
            found = findExisting(base, existingPath, existingLevel);
            if (!found && occupiedByOther(base)) {
                base = safeName + QStringLiteral(" - ") + idStr;
                found = findExisting(base, existingPath, existingLevel);
            }
        }

        const QString dlFile = targetDir + QLatin1Char('/') + base + ext;
        const QString lrcFile = targetDir + QLatin1Char('/') + base + QStringLiteral(".lrc");

        auto reportExisting = [this, id, name, artist, existingPath, existingLevel, songLevel,
                               trackIndex, includeLrc, done]() {
            const QString path = existingPath;
            const QString recLevel = existingLevel.isEmpty() ? songLevel : existingLevel;
            netease::local::writeSongMetadata(id, name, artist, path, trackIndex, recLevel);
            const QFileInfo efi(path);
            const QString eLrc = efi.absolutePath() + QLatin1Char('/') + efi.completeBaseName()
                                 + QStringLiteral(".lrc");
            auto after = [this, path, eLrc, recLevel, done](bool lrcOk) {
                if (m_shuttingDown) return;
                QJsonObject r;
                r.insert(QStringLiteral("code"), 200);
                r.insert(QStringLiteral("path"), path);
                r.insert(QStringLiteral("lrcPath"), eLrc);
                r.insert(QStringLiteral("lrc"), lrcOk);
                r.insert(QStringLiteral("level"), recLevel);
                r.insert(QStringLiteral("msg"), QStringLiteral("已存在"));
                r.insert(QStringLiteral("existed"), true);
                r.insert(QStringLiteral("upgraded"), false);
                if (done) done(r, true);
            };
            if (includeLrc) ensureLyric(id, eLrc, after);
            else after(fileNonEmpty(eLrc));
        };

        if (found) {
            const int existingRank = existingLevel.isEmpty() ? 1 : levelRank(existingLevel);
            const int requestedRank = levelRank(songLevel);
            if (existingRank >= requestedRank) {
                reportExisting();
                return;
            }
        }

        // 已存在但音质更低：继续下载新音质并替换（升级音质）
        const bool upgrading = found;
        const QString oldPath = existingPath;

        downloadUrl(songUrl, dlFile, QStringLiteral("download"),
                    [this, id, name, artist, dlFile, lrcFile, trackIndex, includeLrc,
                     songLevel, actualLevel, done, failed, upgrading, oldPath]
                    (bool ok, const QString &dlErr) {
            if (m_shuttingDown) return;
            if (!ok) {
                if (failed) failed(QStringLiteral("下载失败: ") + dlErr);
                return;
            }
            const QString recLevel = actualLevel.isEmpty() ? songLevel : actualLevel;
            netease::local::writeSongMetadata(id, name, artist, dlFile, trackIndex, recLevel);
            if (upgrading && !oldPath.isEmpty() && oldPath != dlFile) {
                QFile::remove(oldPath);
                const QFileInfo ofi(oldPath);
                const QFileInfo nfi(dlFile);
                if (ofi.absolutePath() == nfi.absolutePath()
                    && ofi.completeBaseName() != nfi.completeBaseName()) {
                    const QString ob = ofi.absolutePath() + QLatin1Char('/')
                                       + ofi.completeBaseName();
                    QFile::remove(ob + QStringLiteral(".json"));
                    QFile::remove(ob + QStringLiteral(".lrc"));
                }
            }
            auto finish = [this, dlFile, lrcFile, recLevel, upgrading, done, name, artist](bool lrcOk) {
                if (m_shuttingDown) return;
                setTransfer(QStringLiteral("download"), QFileInfo(dlFile).fileName(), 1, 1,
                            false, QString());
                QJsonObject r;
                r.insert(QStringLiteral("code"), 200);
                r.insert(QStringLiteral("path"), dlFile);
                r.insert(QStringLiteral("lrcPath"), lrcFile);
                r.insert(QStringLiteral("name"), name);
                r.insert(QStringLiteral("artist"), artist);
                r.insert(QStringLiteral("lrc"), lrcOk);
                r.insert(QStringLiteral("level"), recLevel);
                r.insert(QStringLiteral("upgraded"), upgrading);
                if (done) done(r, false);
            };
            if (includeLrc) fetchLyric(id, lrcFile, finish);
            else finish(fileNonEmpty(lrcFile));
        });
    });
}

void NeteaseDownloads::downloadUrl(const QString &url, const QString &dest,
                                   const QString &action,
                                   std::function<void(bool, const QString &)> cb) {
    QNetworkReply *reply = m_weapi->getRaw(url, 0);
    m_activeReply = reply;

    auto file = std::make_shared<QSaveFile>(dest);
    if (!file->open(QIODevice::WriteOnly)) {
        reply->abort();
        reply->deleteLater();
        cb(false, QStringLiteral("无法创建文件"));
        return;
    }

    QSharedPointer<ActiveDownload> active(new ActiveDownload);
    active->reply = reply;
    active->file = file;
    ActiveDownload *self = active.data();
    active->drain = [self]() {
        if (self->paused || self->writeFailed) return;
        QNetworkReply *r = self->reply;
        if (!r) return;
        while (r->bytesAvailable() > 0) {
            const QByteArray data = r->readAll();
            if (data.isEmpty()) break;
            if (self->file->write(data) != data.size()) {
                self->writeFailed = true;
                r->abort();
                return;
            }
        }
    };
    m_active = active;
    m_speedLastAt = 0;
    m_speedLastBytes = 0;
    m_transfer.speed = 0;
    m_transfer.paused = false;
    if (m_batch.running) {
        m_batch.speed = 0;
        m_batch.paused = false;
    }

    const QString fileName = QFileInfo(dest).fileName();
    setTransfer(action, fileName, 0, 0, true, QString());

    connect(reply, &QNetworkReply::downloadProgress, this,
            [this, active, action, fileName](qint64 received, qint64 total) {
                if (active->paused) return;
                if (total > 0) active->total = total;
                active->done = received;
                const qint64 now = QDateTime::currentMSecsSinceEpoch();
                if (m_speedLastAt <= 0) {
                    m_speedLastAt = now;
                    m_speedLastBytes = received;
                }
                const qint64 dt = now - m_speedLastAt;
                if (dt >= 300) {
                    qint64 delta = received - m_speedLastBytes;
                    if (delta < 0) delta = 0;
                    const qint64 inst = delta * 1000 / (dt > 0 ? dt : 1);
                    if (m_transfer.speed <= 0) m_transfer.speed = inst;
                    else m_transfer.speed = (m_transfer.speed * 2 + inst) / 3;
                    m_speedLastAt = now;
                    m_speedLastBytes = received;
                }
                setTransfer(action, fileName, active->total, received, true, QString());
            });
    connect(reply, &QNetworkReply::readyRead, this, [active]() {
        if (active->paused) return;
        if (active->drain) active->drain();
    });
    connect(reply, &QNetworkReply::finished, this,
            [this, active, reply, action, dest, fileName, cb]() {
                const bool wasActive = (m_active == active);
                if (wasActive) {
                    m_active.clear();
                    m_activeReply.clear();
                }
                if (!active->writeFailed) {
                    while (reply->bytesAvailable() > 0) {
                        const QByteArray rest = reply->readAll();
                        if (rest.isEmpty()) break;
                        if (active->file->write(rest) != rest.size()) {
                            active->writeFailed = true;
                            break;
                        }
                    }
                }
                const QNetworkReply::NetworkError err = reply->error();
                const QString errStr = reply->errorString();
                reply->deleteLater();

                bool ok = err == QNetworkReply::NoError && !active->writeFailed;
                if (ok && !active->file->commit()) ok = false;
                if (ok) {
                    QFile::setPermissions(dest, QFileDevice::ReadOwner | QFileDevice::WriteOwner
                                                   | QFileDevice::ReadGroup | QFileDevice::ReadOther);
                    if (wasActive) {
                        const qint64 total = active->total > 0 ? active->total : active->done;
                        setTransfer(action, fileName, total > 0 ? total : 1,
                                    total > 0 ? total : 1, false, QString());
                    }
                    cb(true, QString());
                } else {
                    active->file->cancelWriting();
                    QFile::remove(dest);
                    const bool cancelled = (err == QNetworkReply::OperationCanceledError);
                    const QString msg = active->writeFailed
                            ? QStringLiteral("写入文件失败（磁盘空间可能不足）")
                            : (cancelled ? QStringLiteral("已取消") : errStr);
                    if (wasActive) {
                        setTransfer(action, fileName, m_transfer.total, m_transfer.done, false, msg);
                    }
                    cb(false, msg);
                }
            });
}

void NeteaseDownloads::pauseTransfer() {
    if (m_shuttingDown) return;
    if (!m_active) return;
    if (!m_transfer.running && !m_batch.running) return;
    m_active->paused = true;
    m_transfer.paused = true;
    m_transfer.speed = 0;
    m_transfer.updatedAt = QDateTime::currentMSecsSinceEpoch();
    if (m_active->reply) m_active->reply->setReadBufferSize(1);
    if (m_batch.running) {
        m_batch.paused = true;
        m_batch.speed = 0;
        m_batch.currentSize = m_active->done;
        m_batch.currentTotal = m_active->total;
    }
}

void NeteaseDownloads::resumeTransfer() {
    if (m_shuttingDown) return;
    if (!m_active) return;
    m_active->paused = false;
    m_transfer.paused = false;
    m_transfer.updatedAt = QDateTime::currentMSecsSinceEpoch();
    if (m_active->reply) m_active->reply->setReadBufferSize(0);
    m_speedLastAt = QDateTime::currentMSecsSinceEpoch();
    m_speedLastBytes = m_active->done;
    if (m_active->drain) m_active->drain();
    if (m_batch.running) m_batch.paused = false;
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

int NeteaseDownloads::startBatch(const QVector<Task> &tasks) {
    if (m_shuttingDown || tasks.isEmpty()) return 0;
    ++m_batchGen;
    // 若上一轮仍在进行：立即中断旧任务，旧回调会因 session 不匹配被丢弃
    abortActive();
    m_batchCancel = false;
    m_tasks = tasks;
    m_batchIdx = 0;
    m_batch = BatchState();
    m_batch.running = true;
    m_batch.session = m_batchGen;
    m_batch.total = tasks.size();
    m_batch.currentName = tasks.at(0).name;
    m_batch.level = normalizeLevel(tasks.at(0).level);
    m_transfer = TransferStatus();
    const int gen = m_batchGen;
    QTimer::singleShot(0, this, [this, gen]() {
        if (gen == m_batchGen) runNextBatch();
    });
    return m_batchGen;
}

void NeteaseDownloads::runNextBatch() {
    if (m_shuttingDown || !m_batch.running) return;
    if (m_batch.session != m_batchGen) return;
    if (m_batchCancel || m_batchIdx >= m_tasks.size()) {
        m_batch.running = false;
        m_batch.finished = !m_batchCancel && m_batch.session == m_batchGen;
        m_batch.cancelled = m_batchCancel;
        m_batch.paused = false;
        m_batch.speed = 0;
        return;
    }

    const int gen = m_batch.session;
    const Task task = m_tasks.at(m_batchIdx);
    m_batch.currentIdx = m_batchIdx;
    m_batch.currentName = task.name;
    m_batch.currentSize = 0;
    m_batch.currentTotal = 0;
    const int idx = m_batchIdx;

    auto next = [this, gen]() {
        if (m_shuttingDown || gen != m_batchGen) return;
        ++m_batchIdx;
        QTimer::singleShot(0, this, [this, gen]() {
            if (gen == m_batchGen) runNextBatch();
        });
    };

    downloadSong(task.id, task.name, task.artist, task.folder, idx + 1, true, task.level,
                 [this, gen, next](const QJsonObject &res, bool existed) {
                     if (m_shuttingDown || gen != m_batchGen) return;
                     if (existed) {
                         ++m_batch.skipped;
                     } else {
                         ++m_batch.done;
                         if (res.value(QStringLiteral("upgraded")).toBool()) ++m_batch.upgraded;
                     }
                     next();
                 },
                 [this, gen, next](const QString &err) {
                     if (m_shuttingDown || gen != m_batchGen) return;
                     if (!m_batchCancel) ++m_batch.failed;
                     qWarning() << "[batch] download failed:" << err;
                     next();
                 });
}

void NeteaseDownloads::cancelBatch() {
    m_batchCancel = true;
    if (m_batch.running) abortActive();
}
