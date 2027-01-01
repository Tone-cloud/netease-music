#pragma once

#include <QJsonObject>
#include <QObject>
#include <QPointer>
#include <QSaveFile>
#include <QSharedPointer>
#include <QString>
#include <QVector>
#include <functional>
#include <memory>

class NeteaseWeapi;
class QNetworkReply;

// 下载与批量下载（原 Go server 的 handleDownload / handleCache / 批量队列）。
// 全部运行在 GUI 线程：QNetworkAccessManager 异步读写，不阻塞界面。
class NeteaseDownloads : public QObject {
    Q_OBJECT

public:
    struct Task {
        qint64 id = 0;
        QString name;
        QString artist;
        QString folder;
        QString level = QStringLiteral("standard"); // standard|higher|exhigh|lossless|hires|jyeffect|sky|jymaster
    };
    using Done = std::function<void(const QJsonObject &result, bool existed)>;
    using Failed = std::function<void(const QString &message)>;

    explicit NeteaseDownloads(NeteaseWeapi *weapi, QObject *parent = nullptr);
    ~NeteaseDownloads() override;

    void downloadSong(qint64 id, const QString &name, const QString &artist,
                      const QString &folder, int trackIndex, bool includeLrc,
                      const QString &level, Done done, Failed failed);

    // 返回本轮批量任务编号（>0）；已有任务在跑时会中止旧任务并重新开始
    int startBatch(const QVector<Task> &tasks);
    void cancelBatch();
    void pauseTransfer();
    void resumeTransfer();
    bool isBatchRunning() const { return m_batch.running; }
    QJsonObject batchStatusJson() const;
    QJsonObject transferStatusJson() const;

    void shutdown();
    bool isBusy() const { return m_transfer.running; }

private:
    struct TransferStatus {
        QString action;
        QString fileName;
        QString error;
        qint64 total = 0;
        qint64 done = 0;
        double percent = 0;
        qint64 speed = 0; // bytes/s
        qint64 updatedAt = 0;
        bool running = false;
        bool finished = true;
        bool paused = false;
    };
    struct BatchState {
        bool running = false;
        bool finished = false;
        bool cancelled = false;
        bool paused = false;
        int total = 0;
        int done = 0;
        int failed = 0;
        int skipped = 0;
        int upgraded = 0;
        int currentIdx = 0;
        int session = 0;
        QString currentName;
        QString level;
        qint64 currentSize = 0;
        qint64 currentTotal = 0;
        qint64 speed = 0; // bytes/s
    };
    struct ActiveDownload {
        bool paused = false;
        bool writeFailed = false;
        qint64 done = 0;
        qint64 total = 0;
        QPointer<QNetworkReply> reply;
        std::shared_ptr<QSaveFile> file;
        std::function<void()> drain;
    };

    void setTransfer(const QString &action, const QString &fileName, qint64 total,
                     qint64 done, bool running, const QString &error);
    void downloadUrl(const QString &url, const QString &dest, const QString &action,
                     std::function<void(bool, const QString &)> cb);
    void fetchLyric(qint64 id, const QString &dest, std::function<void(bool)> cb);
    void ensureLyric(qint64 id, const QString &dest, std::function<void(bool)> cb);
    void runNextBatch();
    void abortActive();

    NeteaseWeapi *m_weapi = nullptr;
    TransferStatus m_transfer;
    BatchState m_batch;
    QVector<Task> m_tasks;
    int m_batchIdx = 0;
    int m_batchGen = 0;
    bool m_batchCancel = false;
    bool m_shuttingDown = false;
    QPointer<QNetworkReply> m_activeReply;
    QSharedPointer<ActiveDownload> m_active;
    qint64 m_speedLastAt = 0;
    qint64 m_speedLastBytes = 0;
};
