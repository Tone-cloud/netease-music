// 手动触发的真机同款 C++ 登录链路探针（仅 QR 出码 + 轮询，不产生真实登录/短信）。
// 工作流 .github/workflows/build.yml 的 workflow_dispatch 输入 live_probe=true 时运行：
//   1) initializeCookies（加载/生成设备指纹）
//   2) ensureAnonymousToken（register/anonimous 换 MUSIC_A，带重试）
//   3) eapi login/qrcode/unikey 获取 unikey
//   4) eapi login/qrcode/client/login 轮询，期望 code=801（等待扫码）
#include "api/WeapiClient.h"
#include "core/AppPaths.h"

#include <QCoreApplication>
#include <QJsonObject>
#include <QTextStream>
#include <QTimer>

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    QTextStream out(stdout);

    auto *weapi = new NeteaseWeapi(&app);
    bool done = false;
    auto finish = [&](int code) {
        if (done) return;
        done = true;
        out << "RESULT=" << code << "\n";
        out.flush();
        QTimer::singleShot(0, &app, [&app, code]() { app.exit(code); });
    };

    weapi->initializeCookies([&, weapi]() {
        out << "STEP cookies loaded, deviceIdLen=" << weapi->deviceId().size() << "\n";
        out.flush();
        weapi->ensureAnonymousToken([&, weapi](bool ok) {
            out << "STEP anon ok=" << ok
                << " MUSIC_A_len=" << weapi->jar()->value(QStringLiteral("MUSIC_A")).size() << "\n";
            out.flush();
            if (!ok) {
                finish(2);
                return;
            }
            QJsonObject data;
            data.insert(QStringLiteral("type"), 3);
            weapi->eapiPost(
                QStringLiteral("/login/qrcode/unikey"),
                QStringLiteral("/api/login/qrcode/unikey"), data,
                [&, weapi](const QJsonObject &resp, const QString &err) {
                    const QString unikey = resp.value(QStringLiteral("unikey")).toString();
                    out << "STEP eapi unikey err=" << err
                        << " code=" << resp.value(QStringLiteral("code")).toInt()
                        << " unikey=" << unikey << "\n";
                    out.flush();
                    if (unikey.isEmpty()) {
                        finish(3);
                        return;
                    }
                    QJsonObject check;
                    check.insert(QStringLiteral("key"), unikey);
                    check.insert(QStringLiteral("type"), 3);
                    weapi->eapiPost(
                        QStringLiteral("/login/qrcode/client/login"),
                        QStringLiteral("/api/login/qrcode/client/login"), check,
                        [&, weapi](const QJsonObject &r2, const QString &e2) {
                            const int code = r2.value(QStringLiteral("code")).toInt();
                            out << "STEP eapi check err=" << e2 << " code=" << code
                                << " msg=" << r2.value(QStringLiteral("message")).toString()
                                << "\n";
                            out.flush();
                            if (code != 801) {
                                finish(4);
                                return;
                            }
                            // 穿戴端网关实测（仅无效手机号/占位验证码，不发真实短信）：
                            // 期望不被 -462 人机验证拦截：发码返回 400 号码不规范；登录返回 503 验证码错误。
                            QJsonObject captchaParams;
                            captchaParams.insert(QStringLiteral("cellphone"), QStringLiteral("12345"));
                            captchaParams.insert(QStringLiteral("ctcode"), QStringLiteral("86"));
                            captchaParams.insert(QStringLiteral("secrete"),
                                                 QStringLiteral("music_middleuser_andrwarelogin"));
                            weapi->wearablePost(
                                QStringLiteral("/api/sms/captcha/sent"), captchaParams,
                                [&, weapi](const QJsonObject &r3, const QString &e3) {
                                    const int c3 = r3.value(QStringLiteral("code")).toInt();
                                    out << "STEP wearable captcha_sent err=" << e3 << " code=" << c3
                                        << " msg="
                                        << r3.value(QStringLiteral("message")).toString() << "\n";
                                    out.flush();
                                    QJsonObject loginParams;
                                    loginParams.insert(QStringLiteral("phone"), QStringLiteral("12345"));
                                    loginParams.insert(QStringLiteral("countrycode"), QStringLiteral("86"));
                                    loginParams.insert(QStringLiteral("captcha"), QStringLiteral("0000"));
                                    weapi->wearablePost(
                                        QStringLiteral("/api/login/cellphone"), loginParams,
                                        [&, c3](const QJsonObject &r4, const QString &e4) {
                                            const int c4 = r4.value(QStringLiteral("code")).toInt();
                                            out << "STEP wearable login err=" << e4 << " code=" << c4
                                                << " msg="
                                                << r4.value(QStringLiteral("message")).toString()
                                                << "\n";
                                            out.flush();
                                            const bool ok = (c3 == 400) && (c4 == 503);
                                            finish(ok ? 0 : 6);
                                        });
                                });
                        });
                });
        });
    });

    QTimer::singleShot(60000, &app, [&]() {
        out << "TIMEOUT\n";
        out.flush();
        finish(5);
    });
    return app.exec();
}
