// 主机端加密回归测试（本机 g++ + Qt5Core 编译运行）：
//   g++ -std=c++17 -fPIC -Isrc tests/crypto_test.cpp src/core/Crypto.cpp \
//       $(pkg-config --cflags --libs Qt5Core) -o /tmp/crypto_test && /tmp/crypto_test
// 向量由早期 Go 实现的 crypto.go 生成，保证 C++ 实现输出逐字节一致。
#include "core/Crypto.h"

#include <QString>
#include <cstdio>

static int g_failed = 0;

static void expectEq(const char *name, const QString &actual, const QString &expected) {
    if (actual == expected) {
        std::printf("ok   %s\n", name);
        return;
    }
    ++g_failed;
    std::printf("FAIL %s\n  expected: %s\n  actual:   %s\n", name,
                expected.toUtf8().constData(), actual.toUtf8().constData());
}

int main() {
    using namespace netease;

    expectEq("aes(hello, presetKey)", aesEncryptCbc(QStringLiteral("hello"),
                                                    QStringLiteral("0CoJUm6Qyw8W8jud")),
             QStringLiteral("+J9Q3vLzLGFuqlWFQh3T3A=="));
    expectEq("aes(long, 0102030405060708)",
             aesEncryptCbc(QStringLiteral("{\"id\":123,\"name\":\"测试\"}"),
                           QStringLiteral("0102030405060708")),
             QStringLiteral("ni36F0JC8cCzeK5VO1MAVNS3c/37tkdqwTgJXiPzzW0="));
    expectEq("aes(empty, presetKey)",
             aesEncryptCbc(QString(), QStringLiteral("0CoJUm6Qyw8W8jud")),
             QStringLiteral("1xTJV2ZGPuPADQZntVnwzA=="));

    expectEq("rsa(0123456789abcdef)", rsaEncryptWeapi(QStringLiteral("0123456789abcdef")),
             QStringLiteral("35701388baf89fed412e11269b9c76625d095ecaf17f03fa018abe19ea2d38b9"
                            "49debf242ee39a71ca1f6cda71b1b86a45aa909ee27f7e78e267d34e732f0de9"
                            "48206c3340a788d0003372183e2f753c1f78b66ac23d134ac1fc9b993156520ea8"
                            "26b8aa89a962d4491b4b8d7e08738e1da9b07aa39bf4a7ef0b1c210728cd52"));
    expectEq("rsa(abcdefghijklmnop)", rsaEncryptWeapi(QStringLiteral("abcdefghijklmnop")),
             QStringLiteral("d15a1683c992095d0c234c19966605c5c5964911268bbeda8cb8d08d834913e5"
                            "9d53b32358903a121b5fca784c1f5ae44951fd02524df58ecc98e52cc7cf8689"
                            "b42c2e93ddf05b0592512d87f5960467e2f086c018849d76014d323500e30f13"
                            "ef4cafbb0cf5a66731a3f1776c75ca35d0062dac70a3e33245afabcf47938487"));

    QString params, key;
    weapiEncrypt(QStringLiteral("{\"id\":123,\"s\":\"测试\"}"), &params, &key,
                 QStringLiteral("abcdefghijklmnop"));
    expectEq("weapi params (fixed secKey)", params,
             QStringLiteral("BhIHm/LYfk2Y2MXcMot52USjWxL2IXMyZPX+uCOPk4s+qOwsOpNtPneVERRy5yLq"));
    expectEq("weapi encSecKey (fixed secKey)", key,
             QStringLiteral("d15a1683c992095d0c234c19966605c5c5964911268bbeda8cb8d08d834913e5"
                            "9d53b32358903a121b5fca784c1f5ae44951fd02524df58ecc98e52cc7cf8689"
                            "b42c2e93ddf05b0592512d87f5960467e2f086c018849d76014d323500e30f13"
                            "ef4cafbb0cf5a66731a3f1776c75ca35d0062dac70a3e33245afabcf47938487"));

    // eapi（AES-128-ECB）与匿名设备注册用户名
    expectEq("md5(abc)", md5Hex(QByteArrayLiteral("abc")),
             QStringLiteral("900150983cd24fb0d6963f7d28e17f72"));
    expectEq("eapi aes-ecb(hello)",
             aesEcbEncryptHex(QByteArrayLiteral("hello"), QByteArrayLiteral("e82ckenh8dichen8")),
             QStringLiteral("3329CABA8FB561FF0086A5823D14F529"));
    expectEq("eapi aes-ecb(abc)",
             aesEcbEncryptHex(QByteArrayLiteral("abc"), QByteArrayLiteral("e82ckenh8dichen8")),
             QStringLiteral("527F86669B8067F97D699B71FEF4A51B"));
    expectEq("eapi aes-ecb decrypt(hello)",
             QString::fromLatin1(aesEcbDecrypt(
                 QByteArray::fromHex("3329CABA8FB561FF0086A5823D14F529"),
                 QByteArrayLiteral("e82ckenh8dichen8"))),
             QStringLiteral("hello"));
    expectEq("eapi aes-ecb decrypt(abc)",
             QString::fromLatin1(aesEcbDecrypt(
                 QByteArray::fromHex("527F86669B8067F97D699B71FEF4A51B"),
                 QByteArrayLiteral("e82ckenh8dichen8"))),
             QStringLiteral("abc"));
    expectEq("anonymousUsername",
             anonymousUsername(QStringLiteral(
                 "dab97472bbd76028e2e8a00cc958a889bb9c88647f2585dbd70b")),
             QStringLiteral("ZGFiOTc0NzJiYmQ3NjAyOGUyZThhMDBjYzk1OGE4ODliYjljODg2NDdmMjU4NWRi"
                            "ZDcwYiB5cjQzcXNNNTIyMmx4Qjl5WVRtamxBPT0="));

    const QString r16 = randomAlnum(16);
    const QString h32 = randomHex(32);
    expectEq("randomAlnum(16) length", QString::number(r16.size()), QStringLiteral("16"));
    expectEq("randomHex(32) length", QString::number(h32.size()), QStringLiteral("32"));

    // 默认 secKey 路径：params / encSecKey 长度应为 108 字符左右 / 256 字符
    weapiEncrypt(QStringLiteral("{}"), &params, &key);
    if (key.size() != 256) {
        ++g_failed;
        std::printf("FAIL default encSecKey length %d\n", key.size());
    }
    if (params.size() < 12 || params.size() % 4 != 0) {
        ++g_failed;
        std::printf("FAIL default params length %d\n", params.size());
    }

    std::printf(g_failed == 0 ? "ALL OK\n" : "%d FAILED\n", g_failed);
    return g_failed == 0 ? 0 : 1;
}
