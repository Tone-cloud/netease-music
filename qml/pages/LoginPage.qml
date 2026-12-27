import QtQuick 2.12
import "../components"

// 登录页（320×170）：扫码登录 + 手机号短信验证码登录
Rectangle {
    id: loginPage
    objectName: "login"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: Theme.bgPrimary
    clip: true

    signal backClicked()
    signal loggedIn()

    property string mode: "qr"          // "qr" | "sms"

    // ── 扫码状态 ──
    property string qrUnikey: ""
    property string qrImage: ""
    property string qrStatus: "正在获取二维码..."
    property string qrError: ""
    property bool qrLoading: false
    property bool qrChecking: false
    property bool qrExpired: false
    property int qrFails: 0

    // ── 短信状态 ──
    property string smsPhone: ""
    property string smsCaptcha: ""
    property string smsStatus: ""
    property bool smsStatusError: false
    property bool smsSending: false
    property bool smsSubmitting: false
    property int smsCountdown: 0
    property string pendingField: "phone"

    function isPhone(v) {
        return /^1[3-9]\d{9}$/.test(String(v || ""))
    }
    function isCaptcha(v) {
        return /^\d{4,6}$/.test(String(v || ""))
    }

    // ───────────── 扫码登录 ─────────────
    function startQr() {
        if (qrLoading) return
        qrLoading = true
        qrUnikey = ""
        qrImage = ""
        qrError = ""
        qrExpired = false
        qrFails = 0
        qrStatus = "正在获取二维码..."
        qrPollTimer.stop()

        ApiClient.qrLoginStart(function(d) {
            loginPage.qrLoading = false
            if (!d || d.code !== 200 || !d.unikey) {
                loginPage.qrStatus = ""
                loginPage.qrError = (d && (d.msg || d.message)) ? (d.msg || d.message) : "获取二维码失败"
                return
            }
            loginPage.qrUnikey = d.unikey
            loginPage.qrImage = d.qrImage || ""
            loginPage.qrStatus = "等待扫码"
            loginPage.qrFails = 0
            loginPage.qrExpired = false
            qrPollTimer.restart()
        }, function(e) {
            loginPage.qrLoading = false
            loginPage.qrStatus = ""
            loginPage.qrError = e || "获取二维码失败"
        })
    }

    function pollQr() {
        if (!loginPage.qrUnikey || loginPage.qrChecking || loginPage.qrExpired) return
        loginPage.qrChecking = true
        ApiClient.qrLoginCheck(loginPage.qrUnikey, function(d) {
            loginPage.qrChecking = false
            if (!d) return
            var code = d.code
            if (code === 801) {
                loginPage.qrStatus = "等待扫码"
                loginPage.qrError = ""
                loginPage.qrFails = 0
            } else if (code === 802) {
                loginPage.qrStatus = "已扫码，请在手机上确认"
                loginPage.qrError = ""
                loginPage.qrFails = 0
            } else if (code === 803) {
                if (d.loggedIn) {
                    qrPollTimer.stop()
                    loginPage.qrStatus = "登录成功"
                    loginPage.qrError = ""
                    loginPage.loggedIn()
                } else {
                    qrPollTimer.stop()
                    loginPage.qrExpired = true
                    loginPage.qrStatus = ""
                    loginPage.qrError = d.msg || "登录信息不完整，请刷新二维码"
                }
            } else if (code === 800) {
                qrPollTimer.stop()
                loginPage.qrExpired = true
                loginPage.qrStatus = ""
                loginPage.qrError = "二维码已过期，请点击刷新"
            } else {
                loginPage.qrFails += 1
                loginPage.qrStatus = ""
                loginPage.qrError = d.msg || ("登录状态异常 (" + code + ")")
                if (loginPage.qrFails >= 3) {
                    qrPollTimer.stop()
                    loginPage.qrExpired = true
                }
            }
        }, function(e) {
            loginPage.qrChecking = false
            loginPage.qrFails += 1
            if (loginPage.qrFails >= 3) {
                qrPollTimer.stop()
                loginPage.qrExpired = true
                loginPage.qrError = "网络错误: " + e
            }
        })
    }

    Timer {
        id: qrPollTimer
        interval: 2000
        repeat: true
        running: loginPage.mode === "qr" && loginPage.qrUnikey !== "" && !loginPage.qrExpired && loginPage.visible
        onTriggered: loginPage.pollQr()
    }

    // ───────────── 短信登录 ─────────────
    function openKeyboard(field) {
        loginPage.pendingField = field
        smsKeyboard.open(field === "phone" ? loginPage.smsPhone : loginPage.smsCaptcha)
    }

    function sendCaptcha() {
        if (loginPage.smsSending || loginPage.smsCountdown > 0) return
        if (!loginPage.isPhone(loginPage.smsPhone)) {
            loginPage.smsStatusError = true
            loginPage.smsStatus = "请输入正确的 11 位手机号"
            return
        }
        loginPage.smsSending = true
        loginPage.smsStatusError = false
        loginPage.smsStatus = "正在发送验证码..."
        ApiClient.sendSmsCaptcha(loginPage.smsPhone, function(d) {
            loginPage.smsSending = false
            var ok = !!d && (d.code === 200 || d.data === true)
            if (ok) {
                loginPage.smsStatusError = false
                loginPage.smsStatus = "验证码已发送，请注意查收"
                loginPage.smsCountdown = 60
                smsCodeTimer.restart()
            } else {
                loginPage.smsStatusError = true
                var msg = d ? (d.msg || d.message || ("发送失败 (code " + d.code + ")")) : "发送失败"
                loginPage.smsStatus = msg
            }
        }, function(e) {
            loginPage.smsSending = false
            loginPage.smsStatusError = true
            loginPage.smsStatus = "发送失败: " + e
        })
    }

    function submitSms() {
        if (loginPage.smsSubmitting) return
        if (!loginPage.isPhone(loginPage.smsPhone)) {
            loginPage.smsStatusError = true
            loginPage.smsStatus = "请输入正确的 11 位手机号"
            return
        }
        if (!loginPage.isCaptcha(loginPage.smsCaptcha)) {
            loginPage.smsStatusError = true
            loginPage.smsStatus = "请输入 4-6 位短信验证码"
            return
        }
        loginPage.smsSubmitting = true
        loginPage.smsStatusError = false
        loginPage.smsStatus = "正在登录..."
        ApiClient.loginBySms(loginPage.smsPhone, loginPage.smsCaptcha, function(d) {
            loginPage.smsSubmitting = false
            if (d && d.code === 200 && d.loggedIn) {
                loginPage.smsStatusError = false
                loginPage.smsStatus = "登录成功"
                loginPage.loggedIn()
            } else {
                loginPage.smsStatusError = true
                var msg = d ? (d.msg || d.message || ("登录失败 (code " + d.code + ")")) : "登录失败"
                loginPage.smsStatus = msg
            }
        }, function(e) {
            loginPage.smsSubmitting = false
            loginPage.smsStatusError = true
            loginPage.smsStatus = "登录失败: " + e
        })
    }

    Timer {
        id: smsCodeTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (loginPage.smsCountdown > 0) loginPage.smsCountdown -= 1
            if (loginPage.smsCountdown <= 0) stop()
        }
    }

    function switchMode(next) {
        if (loginPage.mode === next) return
        loginPage.mode = next
        if (next === "qr") {
            if (!loginPage.qrUnikey || loginPage.qrExpired) loginPage.startQr()
        }
    }

    // ── 顶部栏 ──
    Rectangle {
        id: topBar
        width: parent.width
        height: Theme.titleBarHeight
        color: Theme.bgSecondary

        Rectangle {
            width: parent.width
            height: 1
            anchors.bottom: parent.bottom
            color: Theme.borderLight
        }

        Rectangle {
            id: backBtn
            width: 26
            height: 26
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            color: backMouse.pressed ? Theme.withAlpha(Theme.primary, 0.2) : "transparent"
            radius: Theme.radiusSmall

            Text {
                anchors.centerIn: parent
                text: "<"
                color: Theme.textPrimary
                font.pixelSize: Theme.fontNormal
                font.bold: true
                font.family: Theme.fontFamily
            }
            MouseArea {
                id: backMouse
                anchors.fill: parent
                anchors.margins: -3
                onClicked: loginPage.backClicked()
            }
        }

        Text {
            anchors.left: backBtn.right
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: "登录"
            color: Theme.textPrimary
            font.pixelSize: Theme.fontNormal
            font.bold: true
            font.family: Theme.fontFamily
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            Rectangle {
                width: 52
                height: 22
                radius: 11
                color: loginPage.mode === "qr" ? Theme.primary : Theme.bgCard
                border.color: loginPage.mode === "qr" ? Theme.primary : Theme.borderLight
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "扫码登录"
                    color: loginPage.mode === "qr" ? "white" : Theme.textSecondary
                    font.pixelSize: Theme.fontTiny
                    font.bold: loginPage.mode === "qr"
                    font.family: Theme.fontFamily
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -2
                    onClicked: loginPage.switchMode("qr")
                }
            }

            Rectangle {
                width: 52
                height: 22
                radius: 11
                color: loginPage.mode === "sms" ? Theme.primary : Theme.bgCard
                border.color: loginPage.mode === "sms" ? Theme.primary : Theme.borderLight
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "短信登录"
                    color: loginPage.mode === "sms" ? "white" : Theme.textSecondary
                    font.pixelSize: Theme.fontTiny
                    font.bold: loginPage.mode === "sms"
                    font.family: Theme.fontFamily
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -2
                    onClicked: loginPage.switchMode("sms")
                }
            }
        }
    }

    // ───────────── 内容区 ─────────────
    Item {
        anchors.top: topBar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        // ── 扫码模式 ──
        Item {
            anchors.fill: parent
            visible: loginPage.mode === "qr"

            // 二维码白底卡片（111px 原始像素 + 4px 白边 = 119）
            Rectangle {
                id: qrCard
                x: 10
                y: 9
                width: 119
                height: 119
                radius: 6
                color: "#FFFFFF"
                border.color: loginPage.qrExpired ? Theme.error : "transparent"
                border.width: 1

                Image {
                    anchors.centerIn: parent
                    width: 111
                    height: 111
                    source: loginPage.qrImage
                    fillMode: Image.PreserveAspectFit
                    asynchronous: false
                    cache: false
                    smooth: false
                    visible: loginPage.qrImage !== "" && !loginPage.qrLoading
                }

                Text {
                    anchors.centerIn: parent
                    width: 100
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: loginPage.qrLoading ? "正在生成二维码..."
                          : (loginPage.qrError !== "" ? "二维码不可用\n点击右侧刷新" : "")
                    color: "#555555"
                    font.pixelSize: Theme.fontSmall
                    font.family: Theme.fontFamily
                    visible: loginPage.qrLoading || loginPage.qrError !== ""
                }
            }

            Column {
                x: 137
                y: 9
                width: 173
                spacing: 4

                Text {
                    text: "网易云音乐扫码登录"
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    font.family: Theme.fontFamily
                    width: parent.width
                    elide: Text.ElideRight
                }

                Text {
                    text: "打开网易云音乐 App\n扫一扫，在手机上确认"
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                    lineHeight: 1.15
                    width: parent.width
                }

                Row {
                    width: parent.width
                    spacing: 4

                    Rectangle {
                        width: 7
                        height: 7
                        radius: 4
                        anchors.top: parent.top
                        anchors.topMargin: 4
                        color: loginPage.qrError !== "" ? Theme.error
                               : (loginPage.qrStatus.indexOf("已扫码") === 0 ? Theme.warning : Theme.primary)
                    }

                    Text {
                        width: parent.width - 11
                        text: loginPage.qrError !== "" ? loginPage.qrError : loginPage.qrStatus
                        color: loginPage.qrError !== "" ? Theme.error
                               : (loginPage.qrStatus.indexOf("已扫码") === 0 ? Theme.warning : Theme.textSecondary)
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    width: 88
                    height: 28
                    radius: 14
                    color: refreshMouse.pressed ? Theme.primaryDark : Theme.primary
                    opacity: loginPage.qrLoading ? 0.55 : 1.0

                    Text {
                        anchors.centerIn: parent
                        text: loginPage.qrLoading ? "生成中..." : "刷新二维码"
                        color: "white"
                        font.pixelSize: Theme.fontTiny
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        id: refreshMouse
                        anchors.fill: parent
                        anchors.margins: -2
                        enabled: !loginPage.qrLoading
                        onClicked: loginPage.startQr()
                    }
                }
            }
        }

        // ── 短信模式 ──
        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.topMargin: 8
            spacing: 6
            visible: loginPage.mode === "sms"

            // 手机号
            Row {
                width: parent.width
                height: 28
                spacing: 6

                Text {
                    width: 44
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: "手机号"
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontSmall
                    font.family: Theme.fontFamily
                }

                Rectangle {
                    width: parent.width - 44 - 6
                    height: parent.height
                    radius: Theme.radiusMedium
                    color: Theme.bgInput
                    border.color: loginPage.pendingField === "phone" ? Theme.primary : Theme.borderLight
                    border.width: 1

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        text: loginPage.smsPhone !== "" ? loginPage.smsPhone : "请输入 11 位手机号"
                        color: loginPage.smsPhone !== "" ? Theme.textPrimary : Theme.textTertiary
                        font.pixelSize: Theme.fontSmall
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: loginPage.openKeyboard("phone")
                    }
                }
            }

            // 验证码
            Row {
                width: parent.width
                height: 28
                spacing: 6

                Text {
                    width: 44
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: "验证码"
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontSmall
                    font.family: Theme.fontFamily
                }

                Rectangle {
                    width: parent.width - 44 - 6 - 92 - 6
                    height: parent.height
                    radius: Theme.radiusMedium
                    color: Theme.bgInput
                    border.color: loginPage.pendingField === "captcha" ? Theme.primary : Theme.borderLight
                    border.width: 1

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        text: loginPage.smsCaptcha !== "" ? loginPage.smsCaptcha : "短信验证码"
                        color: loginPage.smsCaptcha !== "" ? Theme.textPrimary : Theme.textTertiary
                        font.pixelSize: Theme.fontSmall
                        font.family: Theme.fontFamily
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: loginPage.openKeyboard("captcha")
                    }
                }

                Rectangle {
                    width: 92
                    height: parent.height
                    radius: Theme.radiusMedium
                    color: sendMouse.pressed ? Theme.primaryDark : Theme.primary
                    opacity: (loginPage.smsCountdown > 0 || loginPage.smsSending) ? 0.5 : 1.0

                    Text {
                        anchors.centerIn: parent
                        text: loginPage.smsSending ? "发送中..."
                              : (loginPage.smsCountdown > 0 ? (loginPage.smsCountdown + "s 后重发")
                                                            : (loginPage.smsStatus.indexOf("已发送") >= 0 ? "重新发送" : "发送验证码"))
                        color: "white"
                        font.pixelSize: Theme.fontTiny
                        font.bold: true
                        font.family: Theme.fontFamily
                    }
                    MouseArea {
                        id: sendMouse
                        anchors.fill: parent
                        anchors.margins: -2
                        enabled: loginPage.smsCountdown <= 0 && !loginPage.smsSending
                        onClicked: loginPage.sendCaptcha()
                    }
                }
            }

            // 登录按钮
            Rectangle {
                width: parent.width
                height: 30
                radius: 15
                color: submitMouse.pressed ? Theme.primaryDark : Theme.primary
                opacity: loginPage.smsSubmitting ? 0.6 : 1.0

                Text {
                    anchors.centerIn: parent
                    text: loginPage.smsSubmitting ? "登录中..." : "登录"
                    color: "white"
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    font.family: Theme.fontFamily
                }
                MouseArea {
                    id: submitMouse
                    anchors.fill: parent
                    enabled: !loginPage.smsSubmitting
                    onClicked: loginPage.submitSms()
                }
            }

            // 状态提示
            Text {
                width: parent.width
                text: loginPage.smsStatus !== "" ? loginPage.smsStatus : "未注册的手机号验证后将自动注册"
                color: loginPage.smsStatusError ? Theme.error
                       : (loginPage.smsStatus === "登录成功" ? Theme.success : Theme.textTertiary)
                font.pixelSize: Theme.fontTiny
                font.family: Theme.fontFamily
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeight: 1.1
            }
        }
    }

    // 宿主虚拟键盘（复用 2 代 PenMods 的 YInputPage）
    VirtualKeyboardInput {
        id: smsKeyboard
        z: 99
        onAccepted: function(content) {
            var v = String(content || "").trim()
            if (loginPage.pendingField === "phone") {
                var digits = v.replace(/\D/g, "")
                if (digits.length > 11) digits = digits.substring(0, 11)
                loginPage.smsPhone = digits
            } else {
                var code = v.replace(/\D/g, "")
                if (code.length > 6) code = code.substring(0, 6)
                loginPage.smsCaptcha = code
            }
        }
    }

    Component.onCompleted: {
        startQr()
    }
}
