#include "core/QrCode.h"
#include "third_party/qrcodegen/qrcodegen.hpp"

#include <QByteArray>
#include <QDir>
#include <QFile>
#include <QFileInfo>

namespace {

void appendLE16(QByteArray &out, quint16 v) {
    out.append(static_cast<char>(v & 0xff));
    out.append(static_cast<char>((v >> 8) & 0xff));
}

void appendLE32(QByteArray &out, quint32 v) {
    out.append(static_cast<char>(v & 0xff));
    out.append(static_cast<char>((v >> 8) & 0xff));
    out.append(static_cast<char>((v >> 16) & 0xff));
    out.append(static_cast<char>((v >> 24) & 0xff));
}

} // namespace

namespace netease {

QString writeQrBmp(const QString &text, const QString &path, int scale, int border) {
    if (text.isEmpty() || scale < 1 || border < 0) return QString();

    try {
        const qrcodegen::QrCode qr =
            qrcodegen::QrCode::encodeText(text.toUtf8().constData(), qrcodegen::QrCode::Ecc::LOW);
        const int n = qr.getSize();
        const int dim = (n + border * 2) * scale;
        const int rowBytes = (dim * 3 + 3) & ~3;
        const int pixelBytes = rowBytes * dim;

        QByteArray bmp;
        bmp.reserve(54 + pixelBytes);
        bmp.append("BM");
        appendLE32(bmp, static_cast<quint32>(54 + pixelBytes));
        appendLE32(bmp, 0);
        appendLE32(bmp, 54);
        appendLE32(bmp, 40); // BITMAPINFOHEADER
        appendLE32(bmp, static_cast<quint32>(dim));
        appendLE32(bmp, static_cast<quint32>(dim));
        appendLE16(bmp, 1);
        appendLE16(bmp, 24);
        appendLE32(bmp, 0); // BI_RGB
        appendLE32(bmp, static_cast<quint32>(pixelBytes));
        appendLE32(bmp, 2835); // ~72 DPI
        appendLE32(bmp, 2835);
        appendLE32(bmp, 0);
        appendLE32(bmp, 0);

        // BMP 像素自底向上，24 位 BGR
        for (int y = dim - 1; y >= 0; --y) {
            QByteArray row(rowBytes, '\0');
            for (int x = 0; x < dim; ++x) {
                const int mx = x / scale - border;
                const int my = y / scale - border;
                bool black = false;
                if (mx >= 0 && my >= 0 && mx < n && my < n) black = qr.getModule(mx, my);
                const char c = black ? 0x00 : static_cast<char>(0xff);
                row[x * 3 + 0] = c;
                row[x * 3 + 1] = c;
                row[x * 3 + 2] = c;
            }
            bmp.append(row);
        }

        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly)) return QString();
        if (f.write(bmp) != bmp.size()) return QString();
        f.close();
        return path;
    } catch (...) {
        return QString();
    }
}

} // namespace netease
