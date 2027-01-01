#pragma once
#include <QObject>
#include <QString>
#include <QTimer>

// 有道词典笔系统原生播放器相关结构体（参考 PenMods）
struct YMediaEntity {
    char    unk[10];
    QString mMediaId;
    QString mOwnerId;
    QString mTitle;
    int     mDuration;
    int     mDownloadState;
    QString mUrl;
    QString mLocalFile;
    QString mLrcFile;
    int     mLrcState;
    bool    mSrcAudioVisible;
};

struct YColumnMediaEntity : public YMediaEntity {
    int     mId;
    QString mColumnId;
    int     mProgress;
    bool    mIsDir;
};

/**
 * @brief 网易云音乐播放器 QML 类型
 *
 * 仅桥接 PenMods 系统播放器：本地文件（含非 mp3 的临时 .mp3 软链接）交给
 * 宿主系统播放器，并轮询播放状态检测播完。下载/缓存由进程内 C++ 后端完成。
 */
class NeteasePlayer : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString source READ source NOTIFY sourceChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorOccurred)
    // 设备是否部署了 PenMods 内嵌 FFmpeg 播放器（/userdata/PenMods/qml/FFmpegPlayer）
    Q_PROPERTY(bool embeddedAvailable READ embeddedAvailable CONSTANT)

public:
    explicit NeteasePlayer(QObject *parent = nullptr);
    ~NeteasePlayer() override;

    // 当前进程内的播放器实例（供系统播放页切歌接管调用）
    static NeteasePlayer *instance();

    QString source() const { return m_source; }
    QString errorString() const { return m_errorString; }
    bool embeddedAvailable() const;

public slots:
    /// 播放本地文件（下载后的歌曲或本地音乐）
    void play(const QString &source);
    /// 停止（仅停止轮询，不打断宿主系统播放器）
    void stop();
    /// 使用系统原生播放器播放本地文件
    Q_INVOKABLE void playWithSystemPlayer(const QString &filePath);
    /// 播放 / 暂停切换（调用宿主 YMediaPlayerManager）
    Q_INVOKABLE void togglePause();
    /// 宿主播放状态：0=PLAYING 1=PAUSED 2=STOPPED，取不到返回 -1
    Q_INVOKABLE int hostPlayState();
    /// 当前播放进度 / 总时长（毫秒，取不到返回 0）
    Q_INVOKABLE qint64 positionMs();
    Q_INVOKABLE qint64 durationMs();
    /// 跳转到指定进度（ms）：调用宿主 YMediaPlayerManager::setCurrentPos，失败返回 false
    Q_INVOKABLE bool seekTo(qint64 ms);
    /// 直接扫描本地音乐目录（/userdisk/Music），返回 JSON 数组
    /// 不依赖网络，离线时本地音乐页用它兜底
    Q_INVOKABLE QString scanLocalMusic();

signals:
    void sourceChanged(const QString &source);
    void finished();
    void errorOccurred(const QString &message);

private slots:
    void checkSystemPlayerState();  // 轮询系统播放器状态，检测播放完成

private:
    void setPlaying(bool p);

    QTimer *m_systemPlayerTimer = nullptr;  // 系统播放器状态轮询
    bool m_usingSystemPlayer = false;       // 是否使用系统播放器
    bool m_playing = false;
    bool m_sawPlaying = false;              // 本次播放是否真的进入过播放状态（避免启动瞬间误判结束）

    QString m_source;
    QString m_errorString;
    static NeteasePlayer *s_instance;
};
