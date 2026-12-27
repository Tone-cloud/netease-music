#pragma once

#include <QString>

namespace netease {

// 把文本编码成二维码，写入 24 位 BMP（QML Image 可直接加载，无需 QtGui 依赖）。
// 成功返回文件路径；失败返回空串。
QString writeQrBmp(const QString &text, const QString &path, int scale = 4, int border = 4);

} // namespace netease
