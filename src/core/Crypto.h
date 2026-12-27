#pragma once

#include <QString>

// NetEase weapi 加密（AES-128-CBC 双层 + RSA 无填充模幂）。
// 与旧 Go 版 crypto.go 输出逐字节一致，纯 C++ 实现，不依赖 OpenSSL。
namespace netease {

QString aesEncryptCbc(const QString &text, const QString &key);
QString rsaEncryptWeapi(const QString &text);

QString randomAlnum(int n);
QString randomHex(int n);

// 生成 weapi 的 params / encSecKey。secKeyOverride 仅用于单元测试。
void weapiEncrypt(const QString &json, QString *params, QString *encSecKey,
                  const QString &secKeyOverride = QString());

} // namespace netease
