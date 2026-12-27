#include "core/Crypto.h"

#include <QByteArray>
#include <QCryptographicHash>
#include <QRandomGenerator>
#include <QtGlobal>
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <vector>

namespace {

// ───────────────────────── AES-128 ─────────────────────────

const uint8_t kSbox[256] = {
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
};

const char kPresetKey[] = "0CoJUm6Qyw8W8jud";
const char kWeapiIv[] = "0102030405060708";
const char kWeapiModulus[] =
    "00e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5a"
    "a76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c368"
    "5b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0"
    "462db0a22b8e7";

inline uint8_t xtime(uint8_t x) { return static_cast<uint8_t>((x << 1) ^ ((x & 0x80) ? 0x1b : 0)); }

inline uint8_t gfMul(uint8_t a, uint8_t b) {
    uint8_t p = 0;
    for (int i = 0; i < 8; ++i) {
        if (b & 1) p ^= a;
        const uint8_t hi = static_cast<uint8_t>(a & 0x80);
        a = static_cast<uint8_t>(a << 1);
        if (hi) a ^= 0x1b;
        b = static_cast<uint8_t>(b >> 1);
    }
    return p;
}

void aesKeyExpansion(const uint8_t key[16], uint8_t rk[176]) {
    std::memcpy(rk, key, 16);
    int bytes = 16;
    uint8_t rcon = 1;
    while (bytes < 176) {
        uint8_t t[4];
        std::memcpy(t, rk + bytes - 4, 4);
        if (bytes % 16 == 0) {
            const uint8_t first = t[0];
            t[0] = t[1];
            t[1] = t[2];
            t[2] = t[3];
            t[3] = first;
            for (int i = 0; i < 4; ++i) t[i] = kSbox[t[i]];
            t[0] ^= rcon;
            rcon = xtime(rcon);
        }
        for (int i = 0; i < 4; ++i) {
            rk[bytes] = static_cast<uint8_t>(rk[bytes - 16] ^ t[i]);
            ++bytes;
        }
    }
}

void aesEncryptBlock(const uint8_t in[16], const uint8_t rk[176], uint8_t out[16]) {
    uint8_t s[16];
    std::memcpy(s, in, 16);
    for (int i = 0; i < 16; ++i) s[i] ^= rk[i];

    for (int round = 1; round <= 10; ++round) {
        for (int i = 0; i < 16; ++i) s[i] = kSbox[s[i]];

        // ShiftRows（列主序，state[r + 4*c]）
        uint8_t t;
        t = s[1]; s[1] = s[5]; s[5] = s[9]; s[9] = s[13]; s[13] = t;
        t = s[2]; s[2] = s[10]; s[10] = t;
        t = s[6]; s[6] = s[14]; s[14] = t;
        t = s[3]; s[3] = s[15]; s[15] = s[11]; s[11] = s[7]; s[7] = t;

        if (round != 10) {
            for (int c = 0; c < 4; ++c) {
                const uint8_t a0 = s[c * 4 + 0];
                const uint8_t a1 = s[c * 4 + 1];
                const uint8_t a2 = s[c * 4 + 2];
                const uint8_t a3 = s[c * 4 + 3];
                s[c * 4 + 0] = static_cast<uint8_t>(gfMul(a0, 2) ^ gfMul(a1, 3) ^ a2 ^ a3);
                s[c * 4 + 1] = static_cast<uint8_t>(a0 ^ gfMul(a1, 2) ^ gfMul(a2, 3) ^ a3);
                s[c * 4 + 2] = static_cast<uint8_t>(a0 ^ a1 ^ gfMul(a2, 2) ^ gfMul(a3, 3));
                s[c * 4 + 3] = static_cast<uint8_t>(gfMul(a0, 3) ^ a1 ^ a2 ^ gfMul(a3, 2));
            }
        }
        for (int i = 0; i < 16; ++i) s[i] ^= rk[round * 16 + i];
    }
    std::memcpy(out, s, 16);
}

uint8_t invSbox(uint8_t x) {
    static uint8_t table[256];
    static bool ready = false;
    if (!ready) {
        for (int i = 0; i < 256; ++i) table[kSbox[i]] = static_cast<uint8_t>(i);
        ready = true;
    }
    return table[x];
}

void aesDecryptBlock(const uint8_t in[16], const uint8_t rk[176], uint8_t out[16]) {
    uint8_t s[16];
    std::memcpy(s, in, 16);
    for (int i = 0; i < 16; ++i) s[i] ^= rk[160 + i];

    for (int round = 9; round >= 1; --round) {
        // InvShiftRows
        uint8_t t[16];
        for (int r = 0; r < 4; ++r)
            for (int c = 0; c < 4; ++c)
                t[r + 4 * c] = s[r + 4 * ((c - r + 16) % 4)];
        std::memcpy(s, t, 16);
        // InvSubBytes
        for (int i = 0; i < 16; ++i) s[i] = invSbox(s[i]);
        // AddRoundKey
        for (int i = 0; i < 16; ++i) s[i] ^= rk[round * 16 + i];
        // InvMixColumns
        for (int c = 0; c < 4; ++c) {
            const uint8_t a0 = s[c * 4 + 0];
            const uint8_t a1 = s[c * 4 + 1];
            const uint8_t a2 = s[c * 4 + 2];
            const uint8_t a3 = s[c * 4 + 3];
            s[c * 4 + 0] = static_cast<uint8_t>(gfMul(a0, 14) ^ gfMul(a1, 11) ^ gfMul(a2, 13) ^ gfMul(a3, 9));
            s[c * 4 + 1] = static_cast<uint8_t>(gfMul(a0, 9) ^ gfMul(a1, 14) ^ gfMul(a2, 11) ^ gfMul(a3, 13));
            s[c * 4 + 2] = static_cast<uint8_t>(gfMul(a0, 13) ^ gfMul(a1, 9) ^ gfMul(a2, 14) ^ gfMul(a3, 11));
            s[c * 4 + 3] = static_cast<uint8_t>(gfMul(a0, 11) ^ gfMul(a1, 13) ^ gfMul(a2, 9) ^ gfMul(a3, 14));
        }
    }

    // final round
    uint8_t t[16];
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 4; ++c)
            t[r + 4 * c] = s[r + 4 * ((c - r + 16) % 4)];
    for (int i = 0; i < 16; ++i) t[i] = invSbox(t[i]);
    for (int i = 0; i < 16; ++i) out[i] = static_cast<uint8_t>(t[i] ^ rk[i]);
}

// ───────────────────────── BigUInt（只做 weapi 需要的运算）─────────────────────────

class BigUInt {
public:
    std::vector<uint32_t> d; // little-endian 32-bit limbs

    void trim() {
        while (!d.empty() && d.back() == 0) d.pop_back();
    }
    bool isZero() const { return d.empty(); }

    static BigUInt fromU32(uint32_t v) {
        BigUInt r;
        if (v) r.d.push_back(v);
        return r;
    }

    static BigUInt fromHex(const QString &hex) {
        BigUInt r;
        int nibble = 0;
        for (int i = hex.size() - 1; i >= 0; --i, ++nibble) {
            const ushort ch = hex.at(i).unicode();
            int v = -1;
            if (ch >= '0' && ch <= '9') v = ch - '0';
            else if (ch >= 'a' && ch <= 'f') v = ch - 'a' + 10;
            else if (ch >= 'A' && ch <= 'F') v = ch - 'A' + 10;
            if (v < 0) continue; // 忽略空白/前缀
            const int limb = nibble / 8;
            const int shift = (nibble % 8) * 4;
            if (static_cast<int>(r.d.size()) <= limb) r.d.resize(limb + 1, 0);
            r.d[limb] |= static_cast<uint32_t>(v) << shift;
        }
        r.trim();
        return r;
    }

    QString toHex() const {
        if (d.empty()) return QStringLiteral("0");
        QString out = QString::number(d.back(), 16);
        for (int i = static_cast<int>(d.size()) - 2; i >= 0; --i) {
            QString part = QString::number(d[i], 16);
            out += part.rightJustified(8, '0');
        }
        return out;
    }

    int bitLength() const {
        if (d.empty()) return 0;
        uint32_t top = d.back();
        int bits = 0;
        while (top) { ++bits; top >>= 1; }
        return (static_cast<int>(d.size()) - 1) * 32 + bits;
    }

    bool bitAt(int index) const {
        const int limb = index / 32;
        if (limb < 0 || limb >= static_cast<int>(d.size())) return false;
        return ((d[limb] >> (index % 32)) & 1u) != 0;
    }

    int compare(const BigUInt &o) const {
        if (d.size() != o.d.size()) return d.size() < o.d.size() ? -1 : 1;
        for (int i = static_cast<int>(d.size()) - 1; i >= 0; --i) {
            if (d[i] != o.d[i]) return d[i] < o.d[i] ? -1 : 1;
        }
        return 0;
    }

    void shl1() {
        uint32_t carry = 0;
        for (size_t i = 0; i < d.size(); ++i) {
            const uint32_t nextCarry = d[i] >> 31;
            d[i] = (d[i] << 1) | carry;
            carry = nextCarry;
        }
        if (carry) d.push_back(carry);
    }

    void setBit0(bool one) {
        if (one) {
            if (d.empty()) d.push_back(1);
            else d[0] |= 1u;
        }
    }

    static BigUInt add(const BigUInt &a, const BigUInt &b) {
        BigUInt r;
        const size_t n = std::max(a.d.size(), b.d.size());
        r.d.assign(n, 0);
        uint64_t carry = 0;
        for (size_t i = 0; i < n; ++i) {
            uint64_t cur = carry;
            if (i < a.d.size()) cur += a.d[i];
            if (i < b.d.size()) cur += b.d[i];
            r.d[i] = static_cast<uint32_t>(cur);
            carry = cur >> 32;
        }
        if (carry) r.d.push_back(static_cast<uint32_t>(carry));
        r.trim();
        return r;
    }

    // a >= b
    static BigUInt sub(const BigUInt &a, const BigUInt &b) {
        BigUInt r;
        r.d.assign(a.d.size(), 0);
        int64_t borrow = 0;
        for (size_t i = 0; i < a.d.size(); ++i) {
            int64_t cur = static_cast<int64_t>(a.d[i]) - borrow;
            if (i < b.d.size()) cur -= static_cast<int64_t>(b.d[i]);
            if (cur < 0) {
                cur += (int64_t(1) << 32);
                borrow = 1;
            } else {
                borrow = 0;
            }
            r.d[i] = static_cast<uint32_t>(cur);
        }
        r.trim();
        return r;
    }

    static BigUInt mul(const BigUInt &a, const BigUInt &b) {
        BigUInt r;
        if (a.isZero() || b.isZero()) return r;
        r.d.assign(a.d.size() + b.d.size(), 0);
        for (size_t i = 0; i < a.d.size(); ++i) {
            uint64_t carry = 0;
            const uint64_t ai = a.d[i];
            for (size_t j = 0; j < b.d.size(); ++j) {
                const uint64_t cur = ai * b.d[j] + r.d[i + j] + carry;
                r.d[i + j] = static_cast<uint32_t>(cur);
                carry = cur >> 32;
            }
            size_t k = i + b.d.size();
            while (carry) {
                const uint64_t cur = r.d[k] + carry;
                r.d[k] = static_cast<uint32_t>(cur);
                carry = cur >> 32;
                ++k;
            }
        }
        r.trim();
        return r;
    }

    static BigUInt mod(const BigUInt &a, const BigUInt &m) {
        BigUInt r;
        for (int i = a.bitLength() - 1; i >= 0; --i) {
            r.shl1();
            if (a.bitAt(i)) r.setBit0(true);
            if (r.compare(m) >= 0) r = sub(r, m);
        }
        r.trim();
        return r;
    }

    static BigUInt powMod(const BigUInt &base, uint32_t exp, const BigUInt &m) {
        BigUInt result = fromU32(1);
        BigUInt b = mod(base, m);
        uint32_t e = exp;
        while (e) {
            if (e & 1u) result = mod(mul(result, b), m);
            e >>= 1;
            if (e) b = mod(mul(b, b), m);
        }
        return result;
    }
};

} // namespace

namespace netease {

QString aesEncryptCbc(const QString &text, const QString &key) {
    const QByteArray k = key.toUtf8();
    if (k.size() != 16) return QString();

    QByteArray in = text.toUtf8();
    const int pad = 16 - (in.size() % 16);
    in.append(static_cast<char>(pad), pad);

    uint8_t rk[176];
    aesKeyExpansion(reinterpret_cast<const uint8_t *>(k.constData()), rk);

    uint8_t prev[16];
    std::memcpy(prev, kWeapiIv, 16);

    QByteArray out;
    out.resize(in.size());
    for (int off = 0; off < in.size(); off += 16) {
        uint8_t block[16];
        for (int i = 0; i < 16; ++i)
            block[i] = static_cast<uint8_t>(in[off + i]) ^ prev[i];
        uint8_t enc[16];
        aesEncryptBlock(block, rk, enc);
        std::memcpy(out.data() + off, enc, 16);
        std::memcpy(prev, enc, 16);
    }
    return QString::fromLatin1(out.toBase64());
}

QString rsaEncryptWeapi(const QString &text) {
    // Go: 反转字符串 → 每个字符取十六进制 → 模幂 → 左补零到 256 位
    QString hex;
    hex.reserve(text.size() * 2);
    for (int i = text.size() - 1; i >= 0; --i)
        hex += QString::number(text.at(i).unicode(), 16);

    const BigUInt x = BigUInt::fromHex(hex);
    const BigUInt m = BigUInt::fromHex(QString::fromLatin1(kWeapiModulus));
    const BigUInt r = BigUInt::powMod(x, 0x10001u, m);
    return r.toHex().rightJustified(256, QLatin1Char('0'));
}

QString randomAlnum(int n) {
    static const char chars[] =
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    QString out;
    out.reserve(n);
    for (int i = 0; i < n; ++i)
        out += QLatin1Char(chars[QRandomGenerator::global()->bounded(62)]);
    return out;
}

QString randomHex(int n) {
    static const char chars[] = "0123456789abcdef";
    QString out;
    out.reserve(n);
    for (int i = 0; i < n; ++i)
        out += QLatin1Char(chars[QRandomGenerator::global()->bounded(16)]);
    return out;
}

void weapiEncrypt(const QString &json, QString *params, QString *encSecKey,
                  const QString &secKeyOverride) {
    const QString secKey = secKeyOverride.isEmpty() ? randomAlnum(16) : secKeyOverride;
    if (params) {
        *params = aesEncryptCbc(aesEncryptCbc(json, QString::fromLatin1(kPresetKey)), secKey);
    }
    if (encSecKey) *encSecKey = rsaEncryptWeapi(secKey);
}

QByteArray aesEcbEncrypt(const QByteArray &data, const QByteArray &key) {
    if (key.size() != 16) return QByteArray();

    QByteArray in = data;
    const int pad = 16 - (in.size() % 16);
    in.append(static_cast<char>(pad), pad);

    uint8_t rk[176];
    aesKeyExpansion(reinterpret_cast<const uint8_t *>(key.constData()), rk);

    QByteArray out;
    out.resize(in.size());
    for (int off = 0; off < in.size(); off += 16) {
        uint8_t enc[16];
        aesEncryptBlock(reinterpret_cast<const uint8_t *>(in.constData()) + off, rk, enc);
        std::memcpy(out.data() + off, enc, 16);
    }
    return out;
}

QByteArray aesEcbDecrypt(const QByteArray &data, const QByteArray &key) {
    if (key.size() != 16 || data.isEmpty() || data.size() % 16 != 0) return QByteArray();
    uint8_t rk[176];
    aesKeyExpansion(reinterpret_cast<const uint8_t *>(key.constData()), rk);
    QByteArray out;
    out.resize(data.size());
    for (int off = 0; off < data.size(); off += 16) {
        uint8_t dec[16];
        aesDecryptBlock(reinterpret_cast<const uint8_t *>(data.constData()) + off, rk, dec);
        std::memcpy(out.data() + off, dec, 16);
    }
    if (!out.isEmpty()) {
        const int pad = static_cast<uint8_t>(out.at(out.size() - 1));
        if (pad > 0 && pad <= 16 && pad <= out.size()) out.chop(pad);
    }
    return out;
}

QString aesEcbEncryptHex(const QByteArray &data, const QByteArray &key) {
    return QString::fromLatin1(aesEcbEncrypt(data, key).toHex().toUpper());
}

QString md5Hex(const QByteArray &data) {
    return QString::fromLatin1(QCryptographicHash::hash(data, QCryptographicHash::Md5).toHex());
}

QString anonymousUsername(const QString &deviceId) {
    static const char xorKey[] = "3go8&$8*3*3h0k(2)2";
    const QByteArray raw = deviceId.toUtf8();
    QByteArray xored;
    xored.resize(raw.size());
    for (int i = 0; i < raw.size(); ++i)
        xored[i] = static_cast<char>(raw.at(i) ^ xorKey[i % 18]);

    const QByteArray digest = QCryptographicHash::hash(xored, QCryptographicHash::Md5);
    const QByteArray combined = raw + ' ' + digest.toBase64();
    return QString::fromLatin1(combined.toBase64());
}

} // namespace netease
