#include "app/LoginServer.h"
#include "api/WeapiClient.h"

#include <QDebug>
#include <QHostAddress>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTcpServer>
#include <QTcpSocket>

namespace {

const char kLoginHtml[] = R"__NETEASE_HTML__(<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>网易云登录</title>
<style>body{font-family:sans-serif;max-width:500px;margin:40px auto;padding:20px}
h1{font-size:20px;color:#c20c0c}.tip{color:#666;font-size:14px;line-height:1.8;margin:15px 0}
textarea{width:100%;height:80px;padding:10px;box-sizing:border-box;border:1px solid #ddd;border-radius:4px;font-family:monospace;font-size:13px}
button{padding:10px 30px;background:#c20c0c;color:white;border:none;border-radius:4px;cursor:pointer;font-size:15px}
button:hover{background:#a00a0a}#result{margin-top:15px;font-weight:bold}</style></head>
<body><h1>网易云音乐登录</h1>
<div class="tip">1. 电脑浏览器打开 <b>music.163.com</b> 并登录<br>
2. 打开浏览器的 <b>Cookie-Editor</b> 扩展<br>
3. 找到 <b>MUSIC_U</b>，复制它的值，粘贴到下面，点击导入</div>
<textarea id="musicU" placeholder="粘贴 MUSIC_U 的值（一长串字符）"></textarea>
<br><br><button onclick="doImport()">导入登录</button>
<p id="result"></p>
<script>function doImport(){var v=document.getElementById("musicU").value.trim();
if(!v){alert("请输入 MUSIC_U");return}
fetch("/cookies/import",{method:"POST",headers:{"Content-Type":"application/json"},
body:JSON.stringify({MUSIC_U:v})}).then(r=>r.json()).then(d=>{
if(d.code===200){document.getElementById("result").innerHTML='<span style="color:green">登录成功！可以关闭此页面，回到词典笔查看</span>'}
else{document.getElementById("result").innerHTML='<span style="color:red">失败: '+(d.msg||"未知错误")+'</span>'}
}).catch(e=>{document.getElementById("result").innerHTML='<span style="color:red">请求失败: '+e+'</span>'})}</script>
</body></html>)__NETEASE_HTML__";

} // namespace

NeteaseLoginServer::NeteaseLoginServer(NeteaseWeapi *weapi, QObject *parent)
    : QObject(parent), m_weapi(weapi) {
    m_server = new QTcpServer(this);
    connect(m_server, &QTcpServer::newConnection, this, &NeteaseLoginServer::onNewConnection);
}

NeteaseLoginServer::~NeteaseLoginServer() { stop(); }

void NeteaseLoginServer::start() {
    if (m_server->isListening()) return;
    if (!m_server->listen(QHostAddress::AnyIPv4, 8667)) {
        qWarning() << "[login] cannot listen on 0.0.0.0:8667:" << m_server->errorString();
        return;
    }
    qInfo() << "[login] browser login page at http://<pen-ip>:8667/verify.html";
}

void NeteaseLoginServer::stop() {
    if (m_server && m_server->isListening()) m_server->close();
    const auto sockets = m_buffers.keys();
    for (QTcpSocket *s : sockets) {
        if (s) s->disconnectFromHost();
    }
    m_buffers.clear();
}

bool NeteaseLoginServer::isListening() const { return m_server && m_server->isListening(); }
quint16 NeteaseLoginServer::port() const { return m_server ? m_server->serverPort() : 0; }

void NeteaseLoginServer::onNewConnection() {
    while (QTcpSocket *sock = m_server->nextPendingConnection()) {
        m_buffers.insert(sock, QByteArray());
        connect(sock, &QTcpSocket::readyRead, this, [this, sock]() { onReadyRead(sock); });
        connect(sock, &QTcpSocket::disconnected, this, [this, sock]() {
            m_buffers.remove(sock);
            sock->deleteLater();
        });
    }
}

void NeteaseLoginServer::onReadyRead(QTcpSocket *sock) {
    QByteArray &buf = m_buffers[sock];
    buf += sock->readAll();
    if (buf.size() > 256 * 1024) {
        sock->disconnectFromHost();
        return;
    }

    const int headerEnd = buf.indexOf("\r\n\r\n");
    if (headerEnd < 0) return;

    const QByteArray head = buf.left(headerEnd);
    const QList<QByteArray> lines = head.split('\n');
    if (lines.isEmpty()) return;
    const QList<QByteArray> requestLine = lines.at(0).trimmed().split(' ');
    if (requestLine.size() < 2) {
        respond(sock, "400 Bad Request", "text/plain; charset=utf-8", "bad request");
        return;
    }
    const QByteArray method = requestLine.at(0);
    const QByteArray path = requestLine.at(1);

    int contentLength = 0;
    for (const QByteArray &line : lines) {
        const int colon = line.indexOf(':');
        if (colon <= 0) continue;
        if (line.left(colon).trimmed().toLower() == "content-length")
            contentLength = line.mid(colon + 1).trimmed().toInt();
    }
    contentLength = qBound(0, contentLength, 64 * 1024);

    const int bodyStart = headerEnd + 4;
    if (buf.size() < bodyStart + contentLength) return; // 等待完整 body

    const QByteArray body = buf.mid(bodyStart, contentLength);
    buf.clear();
    handleRequest(sock, method, path, body);
}

void NeteaseLoginServer::handleRequest(QTcpSocket *sock, const QByteArray &method,
                                       const QByteArray &path, const QByteArray &body) {
    if (method == "POST" && path.startsWith("/cookies/import")) {
        const QJsonDocument doc = QJsonDocument::fromJson(body);
        QString musicU;
        if (doc.isObject()) musicU = doc.object().value(QStringLiteral("MUSIC_U")).toString().trimmed();
        if (musicU.isEmpty()) {
            respond(sock, "200 OK", "application/json; charset=utf-8",
                    QByteArray("{\"code\":500,\"msg\":\"MUSIC_U 不能为空\"}"));
            return;
        }
        QPointer<QTcpSocket> guard(sock);
        QPointer<NeteaseLoginServer> self(this);
        m_weapi->importMusicU(musicU, [self, guard](bool ok, const QString &err) {
            if (!self || !guard) return;
            QJsonObject out;
            out.insert(QStringLiteral("code"), ok ? 200 : 500);
            out.insert(QStringLiteral("msg"), ok ? QStringLiteral("登录成功") : err);
            self->respond(guard, "200 OK", "application/json; charset=utf-8",
                          QJsonDocument(out).toJson(QJsonDocument::Compact));
        });
        return;
    }

    if (method == "GET") {
        respond(sock, "200 OK", "text/html; charset=utf-8", QByteArray(kLoginHtml));
        return;
    }
    respond(sock, "405 Method Not Allowed", "application/json; charset=utf-8",
            QByteArray("{\"code\":500,\"msg\":\"不支持的方法\"}"));
}

void NeteaseLoginServer::respond(QTcpSocket *sock, const char *status, const char *contentType,
                                 const QByteArray &body) {
    if (!sock) return;
    QByteArray resp;
    resp += "HTTP/1.1 ";
    resp += status;
    resp += "\r\nContent-Type: ";
    resp += contentType;
    resp += "\r\nContent-Length: ";
    resp += QByteArray::number(body.size());
    resp += "\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n";
    resp += body;
    sock->write(resp);
    sock->disconnectFromHost();
}
