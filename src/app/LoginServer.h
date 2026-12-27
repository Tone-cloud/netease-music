#pragma once

#include <QByteArray>
#include <QHash>
#include <QObject>
#include <QPointer>

class QTcpServer;
class QTcpSocket;
class NeteaseWeapi;

// 进程内极简 HTTP 登录页服务（监听 0.0.0.0:8667），与旧 Go server 的 8667 端口行为一致：
// GET  /verify.html（或任意路径）→ 粘贴 MUSIC_U 的页面
// POST /cookies/import             → 导入 MUSIC_U，刷新 cookies.json
class NeteaseLoginServer : public QObject {
    Q_OBJECT

public:
    explicit NeteaseLoginServer(NeteaseWeapi *weapi, QObject *parent = nullptr);
    ~NeteaseLoginServer() override;

    void start();
    void stop();
    bool isListening() const;
    quint16 port() const;

private slots:
    void onNewConnection();

private:
    void onReadyRead(QTcpSocket *sock);
    void handleRequest(QTcpSocket *sock, const QByteArray &method, const QByteArray &path,
                       const QByteArray &body);
    void respond(QTcpSocket *sock, const char *status, const char *contentType,
                 const QByteArray &body);

    NeteaseWeapi *m_weapi = nullptr;
    QTcpServer *m_server = nullptr;
    QHash<QTcpSocket *, QByteArray> m_buffers;
};
