import QtQuick 2.12
import "../components"

// 登录页（320×170）：网易云红品牌背景 + 扫码登录 / 手机号短信登录
Rectangle {
    id: loginPage
    objectName: "login"
    width: Theme.screenWidth
    height: Theme.screenHeight
    color: "#B72424"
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

    // 背景：网易云红渐变 + 装饰圆
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: "#D84040" }
            GradientStop { position: 0.5; color: "#B32525" }
            GradientStop { position: 1.0; color: "#651212" }
        }
    }
    Rectangle {
        width: 180
        height: 180
        radius: 90
        color: "#12FFFFFF"
        anchors.right: parent.right
        anchors.rightMargin: -80
        anchors.top: parent.top
        anchors.topMargin: -70
    }
    Rectangle {
        width: 120
        height: 120
        radius: 60
        color: "#10FFFFFF"
        anchors.left: parent.left
        anchors.leftMargin: -55
        anchors.bottom: parent.bottom
        anchors.bottomMargin: -45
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
                    loginPage.qrExpired = true
                    loginPage.qrStatus = "登录成功"
                    loginPage.qrError = ""
                    loginPage.loggedIn()
                } else {
                    loginPage.qrExpired = true
                    loginPage.qrStatus = ""
                    loginPage.qrError = d.msg || "登录信息不完整，请刷新二维码"
                }
            } else if (code === 800) {
                loginPage.qrExpired = true
                loginPage.qrStatus = ""
                loginPage.qrError = "二维码已过期，请点击刷新"
            } else {
                loginPage.qrFails += 1
                loginPage.qrStatus = ""
                loginPage.qrError = d.msg || ("登录状态异常 (" + code + ")")
                if (loginPage.qrFails >= 3) loginPage.qrExpired = true
            }
        }, function(e) {
            loginPage.qrChecking = false
            loginPage.qrFails += 1
            loginPage.qrError = "网络错误: " + e
            if (loginPage.qrFails >= 3) loginPage.qrExpired = true
        })
    }

    Timer {
        id: qrPollTimer
        interval: 2000
        repeat: true
        running: loginPage.mode === "qr" && loginPage.qrUnikey !== ""
                 && !loginPage.qrExpired && loginPage.visible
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
    Item {
        id: topBar
        width: parent.width
        height: Theme.titleBarHeight
        z: 2

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: "#26FFFFFF"
        }

        Rectangle {
            id: backBtn
            width: 30
            height: 24
            radius: 12
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            color: backMouse.pressed ? "#44FFFFFF" : "#26FFFFFF"

            AppIcon {
                anchors.centerIn: parent
                size: 14
                name: "chevron-left"
                color: "#FFFFFF"
            }
            MouseArea {
                id: backMouse
                anchors.fill: parent
                anchors.margins: -4
                onClicked: loginPage.backClicked()
            }
        }

        Text {
            anchors.left: backBtn.right
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: "登录网易云音乐"
            color: "white"
            font.pixelSize: Theme.fontBody
            font.bold: true
            font.family: Theme.fontFamily
            font.hintingPreference: Theme.textHinting
            renderType: Theme.textRender
        }

        // 登录方式切换
        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 126
            height: 24
            radius: 12
            color: "#2A000000"
            border.color: "#33FFFFFF"
            border.width: 1

            Row {
                anchors.fill: parent
                anchors.margins: 2
                spacing: 2

                Rectangle {
                    width: 60
                    height: 20
                    radius: 10
                    color: loginPage.mode === "qr" ? "white" : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "扫码登录"
                        color: loginPage.mode === "qr" ? Theme.primaryDark : "#D9FFFFFF"
                        font.pixelSize: Theme.fontTiny
                        font.bold: loginPage.mode === "qr"
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -2
                        onClicked: loginPage.switchMode("qr")
                    }
                }

                Rectangle {
                    width: 60
                    height: 20
                    radius: 10
                    color: loginPage.mode === "sms" ? "white" : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "短信登录"
                        color: loginPage.mode === "sms" ? Theme.primaryDark : "#D9FFFFFF"
                        font.pixelSize: Theme.fontTiny
                        font.bold: loginPage.mode === "sms"
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -2
                        onClicked: loginPage.switchMode("sms")
                    }
                }
            }
        }
    }

    // ───────────── 扫码模式 ─────────────
    Item {
        anchors.top: topBar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: loginPage.mode === "qr"

        // 二维码白卡
        Rectangle {
            id: qrCard
            x: 14
            y: 12
            width: 116
            height: 116
            radius: 12
            color: "white"
            border.color: loginPage.qrExpired ? Theme.warning : "#33FFFFFF"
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
                         && !loginPage.qrExpired && loginPage.qrError === ""
            }

            Column {
                anchors.centerIn: parent
                width: 92
                spacing: 4
                visible: loginPage.qrLoading || loginPage.qrError !== "" || loginPage.qrExpired

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: loginPage.qrLoading ? "…" : "↻"
                    color: Theme.primary
                    font.pixelSize: Theme.fontLarge
                    font.bold: true
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: loginPage.qrLoading ? "正在生成二维码..."
                          : (loginPage.qrError !== "" ? "二维码不可用\n点击右侧刷新" : "")
                    color: "#777777"
                    font.pixelSize: Theme.fontTiny
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
            }
        }

        // 右侧说明
        Column {
            x: 142
            y: 8
            width: 166
            spacing: 4

            Rectangle {
                width: 30
                height: 3
                radius: 2
                color: "white"
                opacity: 0.85
            }
            Text {
                text: "扫码登录"
                color: "white"
                font.pixelSize: Theme.fontMedium
                font.bold: true
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
            }
            Text {
                width: parent.width
                text: "打开网易云音乐 App\n扫一扫并确认登录"
                color: "#D9FFFFFF"
                font.pixelSize: Theme.fontTiny
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                lineHeight: 1.25
                wrapMode: Text.Wrap
            }

            // 状态行
            Rectangle {
                width: parent.width
                height: 24
                radius: 8
                color: loginPage.qrError !== "" ? "#40000000" : "#26FFFFFF"
                border.color: loginPage.qrError !== "" ? "#66FF9A9A" : "#22FFFFFF"
                border.width: 1

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 7
                    anchors.rightMargin: 6
                    spacing: 5

                    Rectangle {
                        width: 6
                        height: 6
                        radius: 3
                        anchors.verticalCenter: parent.verticalCenter
                        color: loginPage.qrError !== "" ? "#FFD0D0"
                               : (loginPage.qrStatus.indexOf("已扫码") === 0 ? "#FFE08A" : "#9BF2B0")
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 16
                        text: loginPage.qrError !== "" ? loginPage.qrError : loginPage.qrStatus
                        color: loginPage.qrError !== "" ? "#FFE3E3" : "white"
                        font.pixelSize: Theme.fontTiny
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                }
            }

            Rectangle {
                width: 92
                height: 28
                radius: 14
                color: refreshMouse.pressed ? "#F2F2F2" : "white"
                opacity: loginPage.qrLoading ? 0.6 : 1.0
                scale: refreshMouse.pressed ? 0.95 : 1.0
                Behavior on scale { NumberAnimation { duration: 80 } }

                Text {
                    anchors.centerIn: parent
                    text: loginPage.qrLoading ? "生成中..." : "刷新二维码"
                    color: Theme.primaryDark
                    font.pixelSize: Theme.fontTiny
                    font.bold: true
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                MouseArea {
                    id: refreshMouse
                    anchors.fill: parent
                    anchors.margins: -3
                    enabled: !loginPage.qrLoading
                    onClicked: loginPage.startQr()
                }
            }
        }
    }

    // ───────────── 短信模式 ─────────────
    Rectangle {
        id: smsCard
        visible: loginPage.mode === "sms"
        x: 16
        y: 34
        width: parent.width - 32
        height: 130
        radius: 16
        color: "white"

        Column {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.topMargin: 8
            anchors.bottomMargin: 6
            spacing: 5

            // 手机号
            Rectangle {
                width: parent.width
                height: 28
                radius: 14
                color: "#F3F4F6"
                border.color: loginPage.pendingField === "phone" ? Theme.primary : "transparent"
                border.width: 1.5

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: "手机号"
                    color: Theme.primaryDark
                    font.pixelSize: Theme.fontTiny
                    font.bold: true
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 54
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: loginPage.smsPhone !== "" ? loginPage.smsPhone : "请输入 11 位手机号"
                    color: loginPage.smsPhone !== "" ? "#1A1A1F" : "#9AA0AC"
                    font.pixelSize: Theme.fontSmall
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                    elide: Text.ElideRight
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: loginPage.openKeyboard("phone")
                }
            }

            // 验证码 + 发送
            Row {
                width: parent.width
                height: 28
                spacing: 6

                Rectangle {
                    width: parent.width - 98 - 6
                    height: parent.height
                    radius: 14
                    color: "#F3F4F6"
                    border.color: loginPage.pendingField === "captcha" ? Theme.primary : "transparent"
                    border.width: 1.5

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: "验证码"
                        color: Theme.primaryDark
                        font.pixelSize: Theme.fontTiny
                        font.bold: true
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 54
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: loginPage.smsCaptcha !== "" ? loginPage.smsCaptcha : "短信验证码"
                        color: loginPage.smsCaptcha !== "" ? "#1A1A1F" : "#9AA0AC"
                        font.pixelSize: Theme.fontSmall
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
                        elide: Text.ElideRight
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: loginPage.openKeyboard("captcha")
                    }
                }

                Rectangle {
                    width: 98
                    height: parent.height
                    radius: 14
                    color: sendMouse.pressed ? Theme.primaryDark : Theme.primary
                    opacity: (loginPage.smsCountdown > 0 || loginPage.smsSending) ? 0.55 : 1.0
                    scale: sendMouse.pressed ? 0.96 : 1.0
                    Behavior on scale { NumberAnimation { duration: 80 } }

                    Text {
                        anchors.centerIn: parent
                        text: loginPage.smsSending ? "发送中..."
                              : (loginPage.smsCountdown > 0 ? (loginPage.smsCountdown + "s 后重发")
                                                            : "发送验证码")
                        color: "white"
                        font.pixelSize: Theme.fontTiny
                        font.bold: true
                        font.family: Theme.fontFamily
                        font.hintingPreference: Theme.textHinting
                        renderType: Theme.textRender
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
                radius: 16
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#E24848" }
                    GradientStop { position: 1.0; color: "#C62F2F" }
                }
                opacity: loginPage.smsSubmitting ? 0.65 : 1.0
                scale: submitMouse.pressed ? 0.97 : 1.0
                Behavior on scale { NumberAnimation { duration: 80 } }

                Text {
                    anchors.centerIn: parent
                    text: loginPage.smsSubmitting ? "登录中..." : "登 录"
                    color: "white"
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    font.family: Theme.fontFamily
                    font.hintingPreference: Theme.textHinting
                    renderType: Theme.textRender
                }
                MouseArea {
                    id: submitMouse
                    anchors.fill: parent
                    anchors.margins: -2
                    enabled: !loginPage.smsSubmitting
                    onClicked: loginPage.submitSms()
                }
            }

            // 状态提示
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: loginPage.smsStatus !== "" ? loginPage.smsStatus : "未注册的手机号验证后将自动注册"
                color: loginPage.smsStatusError ? "#D93030"
                       : (loginPage.smsStatus === "登录成功" ? "#2E9E5B" : "#8A8F9A")
                font.pixelSize: Theme.fontTiny
                font.family: Theme.fontFamily
                font.hintingPreference: Theme.textHinting
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }

    // 宿主虚拟键盘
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

    Component.onCompleted: startQr()
}
