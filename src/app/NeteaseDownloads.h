#pragma once

#include <QJsonObject>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QVector>
#include <functional>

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
        QString level = QStringLiteral("standard"); // standard | higher | exhigh
    };
    using Done = std::function<void(const QJsonObject &result, bool existed)>;
    using Failed = std::function<void(const QString &message)>;

    explicit NeteaseDownloads(NeteaseWeapi *weapi, QObject *parent = nullptr);
    ~NeteaseDownloads() override;

    void downloadSong(qint64 id, const QString &name, const QString &artist,
                      const QString &folder, int trackIndex, bool includeLrc,
                      const QString &level, Done done, Failed failed);

    void startBatch(const QVector<Task> &tasks);
    void cancelBatch();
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
        bool running = false;
        bool finished = true;
        qint64 updatedAt = 0;
    };
    struct BatchState {
        bool running = false;
        bool finished = false;
        bool cancelled = false;
        int total = 0;
        int done = 0;
        int failed = 0;
        int skipped = 0;
        int currentIdx = 0;
        QString currentName;
        QString level;
        qint64 currentSize = 0;
        qint64 currentTotal = 0;
    };

    void setTransfer(const QString &action, const QString &fileName, qint64 total,
                     qint64 done, bool running, const QString &error);
    void downloadUrl(const QString &url, const QString &dest, const QString &action,
                     std::function<void(bool, const QString &)> cb);
    void fetchLyric(qint64 id, const QString &dest, std::function<void(bool)> cb);
    void ensureLyric(qint64 id, const QString &dest, std::function<void(bool)> cb);
    void runNextBatch();

    NeteaseWeapi *m_weapi = nullptr;
    TransferStatus m_transfer;
    BatchState m_batch;
    QVector<Task> m_tasks;
    int m_batchIdx = 0;
    bool m_batchCancel = false;
    bool m_shuttingDown = false;
    QPointer<QNetworkReply> m_activeReply;
};
