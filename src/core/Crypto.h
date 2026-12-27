#pragma once

#include <QByteArray>
#include <QString>

// NetEase weapi 加密（AES-128-CBC 双层 + RSA 无填充模幂）。
// 与旧 Go 版 crypto.go 输出逐字节一致，纯 C++ 实现，不依赖 OpenSSL。
namespace netease {

QString aesEncryptCbc(const QString &text, const QString &key);
QString rsaEncryptWeapi(const QString &text);

// eapi（AES-128-ECB，大写十六进制，PKCS7）与匿名设备注册用户名
QByteArray aesEcbEncrypt(const QByteArray &data, const QByteArray &key);
QByteArray aesEcbDecrypt(const QByteArray &data, const QByteArray &key);
QString aesEcbEncryptHex(const QByteArray &data, const QByteArray &key);
QString md5Hex(const QByteArray &data);
QString anonymousUsername(const QString &deviceId);

QString randomAlnum(int n);
QString randomHex(int n);

// 生成 weapi 的 params / encSecKey。secKeyOverride 仅用于单元测试。
void weapiEncrypt(const QString &json, QString *params, QString *encSecKey,
                  const QString &secKeyOverride = QString());

} // namespace netease
