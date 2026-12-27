import QtQuick
import QtQuick.Window

import ".."

/*!
    中奖贺卡 · V1.3.0（iOS 暖白内容卡 + 柔影 + 金线，叠在墨色遮罩之上）。
    - 全屏墨色半透明遮罩 + 径向金/青光晕 + 开场中心光爆
    - 暖白纸面贺卡：28 圆角、柔影、顶部玻璃高光、双层金线、朱砂「好运」角饰与「签」印
    - 单人中奖超大渐变姓名；多人中奖网格（≤4 人 2 列、5 人以上 3 列，超高可滚动）
    - 三段式庆典飘带：长缎带 / 纸屑 / 金箔粒子（已按性能预算减量），3.4s 后整层卸载；
      motionEnabled=false 时整层不挂载，卡片直接落位
    - 入场/退场用 SpringValue 驱动（打开 0.34 / damping 1.0；关闭更快 0.25 / 0.98），
      卡片 scale 0.94→1 + opacity + 轻微上浮
    - 主按钮「再抽一次」朱砂→暖金渐变，次按钮「收下好运」暖白玻璃描金
    公开接口保持：opened / winnerNames / quote / multi / open(names) / close() /
    continueDrawing() / closeRequested / continueRequested。
*/
Item {
    id: resultCard

    property var winnerNames: []
    property bool opened: false
    property string quote: ""

    readonly property bool motionEnabled: {
        if (typeof backendBridge !== "undefined" && backendBridge)
            return backendBridge.motionEnabled !== false
        return true
    }

    readonly property bool multi: winnerNames.length > 1
    readonly property int columns: winnerNames.length <= 4 ? 2 : 3
    readonly property string firstWinner: winnerNames.length > 0 ? winnerNames[0] : ""

    readonly property string titleLabel: multi
                                        ? "共 " + winnerNames.length + " 位 · 好运签收"
                                        : "这一签，落定是你"
    readonly property string subtitleLabel: "好运已签收 · 掌声送给被选中的你"

    readonly property real cardWidth: multi
                                      ? Math.min(780, resultCard.width - 80)
                                      : Math.min(560, resultCard.width - 80)

    readonly property var quotes: [
        "签上有名，心里有光",
        "这一签，落定是你",
        "好运已签收，欢喜正当时",
        "山河远阔，恰逢好运",
        "一签落地，万事可期",
        "风起时，答案有了落款",
        "你被写进今天的温柔里",
        "请查收这份不期而遇的欢喜",
        "今日签文：宜得意，宜欢喜",
        "星光落款，名字是你",
        "人群之中，光先找到了你",
        "被选中的一秒，值得庆祝一天",
        "好运不讲道理，却偏爱值得的人",
        "这一刻，连风都在为你鼓掌",
        "签筒很诚实，它说就是你",
        "山海有归期，好运有回音",
        "把这一刻，记成小小的纪念日",
        "抬头看，幸运正朝你走来",
        "愿你所求皆如愿，所行皆坦途",
        "云中有信，落款是你",
        "所有伏笔，都在此刻揭晓",
        "你一笑，整间教室都亮了",
        "好运正在派送，请保持好心情",
        "你是今日份的小确幸",
        "这一签，签的是心想事成",
        "被光选中的人，不必低头",
        "好事发生，正在加载 100%",
        "愿你此后所遇，皆是温柔",
        "世界的彩蛋，刚好砸中你",
        "请收下这份不讲道理的偏爱",
        "这一刻，请允许自己得意一下",
        "风把你吹到了答案这一页",
        "灯亮起，主角是你",
        "好运有迹可循，线索是你的名字",
        "你出现的时候，答案就出现了",
        "把平凡的一刻，过成小庆典",
        "选中你，是今天最顺的事",
        "愿这份惊喜，抵得过所有疲惫",
        "这一签，藏着小小的盛大",
        "请保持微笑，你被好运看中了"
    ]

    // 三段式彩带色板：长缎带用渐变（上亮 / 中段 / 尾段），金箔与纸屑用暖色系
    readonly property var ribbonTops: ["#FBF0D6", "#F4B3A4", "#A9E0D2", "#FDFBF4", "#B9D3E4"]
    readonly property var ribbonMids: ["#E7BD79", "#C95743", "#2F917C", "#EFE3C8", "#3D7FA1"]
    readonly property var ribbonBottoms: ["#B4833C", "#8E2F24", "#17584F", "#CDB98F", "#1E4A60"]
    readonly property var confettiColors: [
        "#E7BD79", "#C08F4B", "#BD4736", "#C95743",
        "#2F917C", "#2B6E8F", "#F3E3BE", "#6B3F5E"
    ]

    signal closeRequested()
    signal continueRequested()

    // 弹簧入场/退场：打开 0.34 / 1.0，关闭更快（0.25 / 0.98）；减少动效时直接 snap
    SpringValue {
        id: revealSpring

        target: resultCard.opened ? 1.0 : 0.0
        response: resultCard.opened ? Theme.springResponseDialog : 0.25
        dampingFraction: resultCard.opened ? Theme.springDampingDialog : 0.98
        reduceMotion: !resultCard.motionEnabled
    }

    opacity: revealSpring.value
    // 关闭尾声（透明度 < 1.2%）就隐藏并放行底层点击，避免不可见的遮罩继续拦截操作
    visible: opened || opacity > 0.012
    focus: opened

    function open(names) {
        var list = []
        if (names !== undefined && names !== null) {
            for (var i = 0; i < names.length; ++i) {
                var name = String(names[i])
                if (name.length > 0)
                    list.push(name)
            }
        }

        winnerNames = list
        quote = quotes[Math.floor(Math.random() * quotes.length)]
        opened = true

        if (Window.window && typeof Window.window.playWin === "function")
            Window.window.playWin()

        startCelebration()
    }

    function close() {
        if (!opened)
            return
        opened = false
        stopCelebration()
        closeRequested()
    }

    function continueDrawing() {
        if (!opened)
            return
        opened = false
        stopCelebration()
        continueRequested()
    }

    function startCelebration() {
        celebrationTimer.stop()
        celebrationLoader.active = false
        burstAnimation.stop()
        burst.visible = false

        if (!motionEnabled)
            return

        // 开场中心光爆：一次 Canvas，缩放 + 淡出后隐藏
        burst.opacity = 0.0
        burst.scale = 0.62
        burst.visible = true
        burst.requestPaint()
        burstAnimation.restart()

        // 彩带延后一帧挂载：连续「再抽一次」时也能完整重播
        Qt.callLater(function() {
            if (!resultCard.opened)
                return
            celebrationLoader.active = true
            celebrationTimer.restart()
        })
    }

    function stopCelebration() {
        celebrationTimer.stop()
        celebrationLoader.active = false
        burstAnimation.stop()
        burst.visible = false
    }

    Keys.onEscapePressed: resultCard.close()

    // ─────────────────────────────────────────────────────────────
    // 遮罩 + 径向光晕
    // ─────────────────────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        color: Theme.withAlpha(Theme.ink, 0.86)

        MouseArea {
            anchors.fill: parent
            onClicked: resultCard.close()
        }
    }

    Canvas {
        id: backdrop

        anchors.fill: parent

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()

        onPaint: {
            if (width <= 0 || height <= 0)
                return

            var ctx = getContext("2d")
            ctx.setTransform(1, 0, 0, 1, 0, 0)
            ctx.clearRect(0, 0, width, height)

            var cx = width / 2
            var cy = height / 2

            // 中心暖金 + 外圈青玉的径向光晕
            var glow = ctx.createRadialGradient(cx, cy, 0, cx, cy, Math.max(width, height) * 0.62)
            glow.addColorStop(0.0, "rgba(231,189,121,0.30)")
            glow.addColorStop(0.30, "rgba(30,110,99,0.18)")
            glow.addColorStop(0.62, "rgba(11,33,31,0.08)")
            glow.addColorStop(1.0, "rgba(11,33,31,0)")
            ctx.fillStyle = glow
            ctx.fillRect(0, 0, width, height)

            // 同心金环
            for (var ring = 0; ring < 3; ++ring) {
                ctx.beginPath()
                ctx.arc(cx, cy, Math.min(width, height) * (0.30 + ring * 0.07), 0, Math.PI * 2)
                ctx.lineWidth = ring === 0 ? 1.4 : 1.0
                ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.22)"
                                             : "rgba(231,189,121,0.09)"
                ctx.stroke()
            }

            // 稀疏星点
            for (var i = 0; i < 34; ++i) {
                var sx = ((i * 7919 + 43) % 9973) / 9973 * width
                var sy = ((i * 104729 + 29) % 9967) / 9967 * height
                var r = 1.0 + (i % 3) * 0.6
                ctx.beginPath()
                ctx.arc(sx, sy, r, 0, Math.PI * 2)
                ctx.fillStyle = i % 4 === 0 ? "rgba(231,189,121,0.42)"
                                            : "rgba(255,248,232,0.20)"
                ctx.fill()
            }
        }
    }

    // 开场中心光爆：放射线 + 光核
    Canvas {
        id: burst

        anchors.centerIn: parent
        width: 700
        height: 700
        visible: false
        opacity: 0
        scale: 0.62
        z: 2

        onPaint: {
            if (width <= 0 || height <= 0)
                return

            var ctx = getContext("2d")
            ctx.setTransform(1, 0, 0, 1, 0, 0)
            ctx.clearRect(0, 0, width, height)

            var cx = width / 2
            var cy = height / 2
            var maxR = Math.min(width, height) * 0.46

            var core = ctx.createRadialGradient(cx, cy, 0, cx, cy, maxR * 0.62)
            core.addColorStop(0.0, "rgba(255,244,214,0.75)")
            core.addColorStop(0.32, "rgba(231,189,121,0.30)")
            core.addColorStop(0.68, "rgba(30,110,99,0.12)")
            core.addColorStop(1.0, "rgba(30,110,99,0)")
            ctx.fillStyle = core
            ctx.fillRect(0, 0, width, height)

            // 放射线：长短交错，头粗尾细
            for (var i = 0; i < 36; ++i) {
                var angle = i * Math.PI * 2 / 36
                var inner = maxR * (0.16 + (i % 3) * 0.03)
                var outer = maxR * (0.66 + (i % 5) * 0.07)
                var spread = 0.012 + (i % 3) * 0.006
                var ray = ctx.createLinearGradient(cx + Math.cos(angle) * inner,
                                                   cy + Math.sin(angle) * inner,
                                                   cx + Math.cos(angle) * outer,
                                                   cy + Math.sin(angle) * outer)
                ray.addColorStop(0.0, i % 4 === 0 ? "rgba(255,246,220,0.70)"
                                                  : "rgba(231,189,121,0.46)")
                ray.addColorStop(1.0, "rgba(231,189,121,0)")

                ctx.beginPath()
                ctx.moveTo(cx + Math.cos(angle - spread) * inner,
                           cy + Math.sin(angle - spread) * inner)
                ctx.lineTo(cx + Math.cos(angle) * outer,
                           cy + Math.sin(angle) * outer)
                ctx.lineTo(cx + Math.cos(angle + spread) * inner,
                           cy + Math.sin(angle + spread) * inner)
                ctx.closePath()
                ctx.fillStyle = ray
                ctx.fill()
            }

            // 外圈光环
            ctx.beginPath()
            ctx.arc(cx, cy, maxR * 0.58, 0, Math.PI * 2)
            ctx.lineWidth = 2
            ctx.strokeStyle = "rgba(255,246,220,0.30)"
            ctx.stroke()

            ctx.beginPath()
            ctx.arc(cx, cy, maxR * 0.72, 0, Math.PI * 2)
            ctx.lineWidth = 1
            ctx.strokeStyle = "rgba(231,189,121,0.20)"
            ctx.stroke()
        }
    }

    ParallelAnimation {
        id: burstAnimation

        NumberAnimation {
            target: burst
            property: "scale"
            from: 0.62
            to: 1.36
            duration: 900
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            target: burst
            property: "opacity"
            from: 0.95
            to: 0.0
            duration: 900
            easing.type: Easing.OutCubic
        }

        onFinished: burst.visible = false
    }

    // ─────────────────────────────────────────────────────────────
    // 贺卡：暖白纸面 + 柔影 + 顶部玻璃高光 + 双层金线 + 朱砂角饰
    // ─────────────────────────────────────────────────────────────
    // 卡片柔影：暖墨大低透明度，让暖白卡在墨色遮罩上浮起
    Rectangle {
        anchors.fill: card
        anchors.topMargin: 20
        anchors.bottomMargin: -18
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        radius: card.radius + 6
        color: Theme.withAlpha(Theme.black, 0.44)
        z: 4
    }

    // 外圈暖金光晕（极细）：与金色描边一起构成“金线”细节
    Rectangle {
        anchors.fill: card
        anchors.margins: -5
        radius: card.radius + 5
        color: Theme.transparent
        border.width: 1
        border.color: Theme.withAlpha(Theme.goldBright, 0.32)
        z: 4
    }

    Rectangle {
        id: card

        readonly property real contentWidth: width - 68

        anchors.centerIn: parent
        width: resultCard.cardWidth
        height: Math.min(resultCard.height - 32, Math.max(320, 28 + content.implicitHeight))
        radius: Theme.radiusDialog + 2
        gradient: Theme.paperGradient
        border.width: 1
        border.color: Theme.withAlpha(Theme.gold, 0.68)
        // 入场 0.94→1 + 轻微上浮；值由 revealSpring 驱动，可中断
        scale: 0.94 + 0.06 * Math.min(1.0, revealSpring.value)
        transform: Translate {
            y: (1 - Math.min(1.0, revealSpring.value)) * 12
        }
        z: 5

        // 顶部玻璃高光：暖白纸面上的一层柔亮，避免大卡片发闷
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: parent.radius - 1
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.68) }
                GradientStop { position: 0.18; color: Qt.rgba(1, 1, 1, 0.18) }
                GradientStop { position: 0.42; color: Qt.rgba(1, 1, 1, 0.0) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.03) }
            }
        }

        // 接收卡片区域内的点击，避免穿透到遮罩关闭
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        // 内层金线（与卡片描边组成双层金线）
        Rectangle {
            anchors.fill: parent
            anchors.margins: 8
            radius: 17
            color: Theme.transparent
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.30)
        }

        // 左上朱砂「好运」角饰
        Rectangle {
            width: 36
            height: 36
            radius: 9
            x: 22
            y: 20
            rotation: -7
            z: 2
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Theme.cinnabar }
                GradientStop { position: 1.0; color: Theme.cinnabarHover }
            }
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.85)

            Text {
                anchors.centerIn: parent
                text: "好运"
                color: Theme.onHero
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.Bold
                font.letterSpacing: 0.5
            }
        }

        // 关闭按钮（SpringValue 悬停/按压反馈）
        Item {
            id: closeButton

            width: 32
            height: 32
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 15
            anchors.rightMargin: 15
            z: 3
            scale: closeSpring.value

            SpringValue {
                id: closeSpring
                target: closeMouse.pressed ? 0.92 : (closeMouse.containsMouse ? 1.06 : 1.0)
                response: Theme.springResponseButton
                dampingFraction: Theme.springDampingButton
                reduceMotion: !resultCard.motionEnabled
            }

            Component.onCompleted: closeSpring.snap()

            Rectangle {
                anchors.fill: parent
                radius: 16
                color: closeMouse.containsMouse ? Theme.surfacePressed : Theme.transparent
                border.width: 1
                border.color: closeMouse.containsMouse
                              ? Theme.withAlpha(Theme.gold, 0.55)
                              : Theme.withAlpha(Theme.gold, 0.28)

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                text: "×"
                color: closeMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: 20
            }

            MouseArea {
                id: closeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: resultCard.close()
            }
        }

        Column {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 34
            anchors.rightMargin: 34
            anchors.topMargin: 28
            spacing: 0

            // ── 顶部「签」印 ──
            Item {
                width: parent.width
                height: 72

                Rectangle {
                    anchors.centerIn: parent
                    width: 72
                    height: 72
                    radius: 36
                    color: Theme.transparent
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.gold, 0.34)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 58
                    height: 58
                    radius: 29
                    gradient: Theme.goldGradient
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.goldBright, 0.92)

                    Rectangle {
                        anchors.centerIn: parent
                        width: 50
                        height: 50
                        radius: 25
                        gradient: Gradient {
                            orientation: Gradient.Vertical
                            GradientStop { position: 0.0; color: "#C95743" }
                            GradientStop { position: 1.0; color: "#9F382B" }
                        }
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.goldBright, 0.55)

                        Text {
                            anchors.centerIn: parent
                            text: "签"
                            color: Theme.onHero
                            font.family: Theme.fontFamily
                            font.pixelSize: 24
                            font.weight: Font.Bold
                        }
                    }
                }
            }

            Item { width: 1; height: 6 }

            // ── 小标 ──
            Item {
                width: parent.width
                height: 16

                Text {
                    id: eyebrowText

                    anchors.centerIn: parent
                    text: "XIE QIAN · 好运签"
                    color: Theme.gold
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontMicro
                    font.weight: Theme.weightDemiBold
                    font.letterSpacing: 2.6
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: eyebrowText.left
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: Theme.withAlpha(Theme.gold, 0.40)
                }

                Rectangle {
                    anchors.left: eyebrowText.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: Theme.withAlpha(Theme.gold, 0.40)
                }
            }

            Item { width: 1; height: 8 }

            // ── 标题 ──
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: resultCard.titleLabel
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 27
                font.weight: Font.Bold
                font.letterSpacing: 1.6
            }

            Item { width: 1; height: 6 }

            // ── 副文案 ──
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: resultCard.subtitleLabel
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.letterSpacing: 0.4
            }

            Item { width: 1; height: 18 }

            // ── 单人：超大渐变姓名 + 金线装饰 ──
            Item {
                width: parent.width
                height: resultCard.multi ? 0 : 108
                visible: !resultCard.multi

                GradientName {
                    id: singleName

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 88
                    text: resultCard.firstWinner
                    fontPixelSize: 58
                    startColor: Theme.primary
                    endColor: Theme.gold
                    shadowed: true
                }

                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: singleName.bottom
                    anchors.topMargin: 4
                    width: 132
                    height: 12

                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        height: 1
                        color: Theme.withAlpha(Theme.gold, 0.62)
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 7
                        height: 7
                        radius: 1
                        rotation: 45
                        color: Theme.gold
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        height: 1
                        color: Theme.withAlpha(Theme.gold, 0.62)
                    }
                }
            }

            // ── 多人：暖白姓名卡网格 ──
            Item {
                width: parent.width
                height: resultCard.multi ? Math.min(winnerGrid.implicitHeight, 232) : 0
                visible: resultCard.multi

                Flickable {
                    id: winnerFlick

                    anchors.fill: parent
                    contentWidth: width
                    contentHeight: winnerGrid.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height

                    Grid {
                        id: winnerGrid

                        x: (winnerFlick.width - implicitWidth) / 2
                        y: 0
                        columns: resultCard.columns
                        spacing: 10

                        Repeater {
                            model: resultCard.winnerNames

                            delegate: Rectangle {
                                width: resultCard.columns === 2
                                       ? Math.min(252, (card.contentWidth - 10) / 2)
                                       : (card.contentWidth - 20) / 3
                                height: 48
                                radius: 14
                                color: Theme.surface
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.gold, 0.42)

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    height: 1
                                    color: Theme.withAlpha(Theme.white, 0.9)
                                }

                                GradientName {
                                    anchors.fill: parent
                                    text: modelData
                                    fontPixelSize: 22
                                    startColor: Theme.primary
                                    endColor: Theme.gold
                                }
                            }
                        }
                    }
                }
            }

            Item { width: 1; height: 16 }

            // ── 分隔金线 ──
            Item {
                width: parent.width
                height: 12

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: quoteDiamond.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: Theme.withAlpha(Theme.gold, 0.36)
                }

                Rectangle {
                    id: quoteDiamond

                    anchors.centerIn: parent
                    width: 6
                    height: 6
                    radius: 1
                    rotation: 45
                    color: Theme.withAlpha(Theme.gold, 0.8)
                }

                Rectangle {
                    anchors.left: quoteDiamond.right
                    anchors.leftMargin: 8
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: Theme.withAlpha(Theme.gold, 0.36)
                }
            }

            Item { width: 1; height: 12 }

            // ── 签文语录 ──
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "「" + resultCard.quote + "」"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.letterSpacing: 0.4
                lineHeight: 1.35
            }

            Item { width: 1; height: 20 }

            // ── 底部动作 ──
            Item {
                width: parent.width
                height: 48

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14

                    CardButton {
                        width: 150
                        height: 46
                        text: "收下好运"
                        primary: false
                        onClicked: resultCard.close()
                    }

                    CardButton {
                        width: 184
                        height: 46
                        text: "再抽一次"
                        primary: true
                        onClicked: resultCard.continueDrawing()
                    }
                }
            }

            Item { width: 1; height: 26 }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 庆典飘带：长缎带 / 纸屑 / 金箔粒子，纯 Rectangle + Animator
    // ─────────────────────────────────────────────────────────────
    Loader {
        id: celebrationLoader

        anchors.fill: parent
        z: 12
        active: false
        sourceComponent: celebrationComponent
    }

    Timer {
        id: celebrationTimer
        interval: 3400
        repeat: false
        onTriggered: celebrationLoader.active = false
    }

    Component {
        id: celebrationComponent

        Item {
            id: celebrationField

            anchors.fill: parent

            // ── 第一层：长缎带（渐变 + 缎面高光 + 横向漂移 + 缓慢翻飞）──
            // V1.3.0 性能：粒子总量由 12/28/24 减到 10/20/16，仍保留三层错峰庆典感
            Repeater {
                model: 10

                delegate: Rectangle {
                    id: ribbon

                    readonly property int slot: index % 5
                    readonly property real baseRotation: -34 + (index % 5) * 17
                    readonly property real baseX: ((index * 83 + 17) % 100) / 100 * celebrationField.width
                    readonly property real delay: (index % 6) * 80 + (index * 37) % 140
                    readonly property real fallDuration: 2400 + (index % 5) * 120
                    readonly property real driftTo: (index % 2 === 0 ? 1 : -1) * (40 + (index % 4) * 26)

                    x: baseX
                    y: -260 - (index % 4) * 50
                    width: 10 + (index % 4) * 3
                    height: 96 + (index % 5) * 30
                    radius: width / 2
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: resultCard.ribbonTops[ribbon.slot] }
                        GradientStop { position: 0.45; color: resultCard.ribbonMids[ribbon.slot] }
                        GradientStop { position: 1.0; color: resultCard.ribbonBottoms[ribbon.slot] }
                    }
                    rotation: baseRotation
                    transformOrigin: Item.Center
                    opacity: 0.0

                    // 缎面高光条
                    Rectangle {
                        x: ribbon.width * 0.22
                        y: ribbon.height * 0.12
                        width: Math.max(1.5, ribbon.width * 0.22)
                        height: ribbon.height * 0.72
                        radius: width / 2
                        color: Theme.white
                        opacity: 0.32
                    }

                    Timer {
                        interval: ribbon.delay
                        running: true
                        repeat: false
                        onTriggered: {
                            ribbon.opacity = 1.0
                            ribbonFall.start()
                            ribbonDriftAnim.start()
                            ribbonSpin.start()
                        }
                    }

                    YAnimator {
                        id: ribbonFall
                        target: ribbon
                        running: false
                        from: -260 - (index % 4) * 50
                        to: celebrationField.height + 160
                        duration: ribbon.fallDuration
                        easing.type: Easing.InQuad
                    }

                    XAnimator {
                        id: ribbonDriftAnim
                        target: ribbon
                        running: false
                        from: ribbon.baseX
                        to: ribbon.baseX + ribbon.driftTo
                        duration: ribbon.fallDuration
                        easing.type: Easing.InOutSine
                    }

                    RotationAnimator {
                        id: ribbonSpin
                        target: ribbon
                        running: false
                        from: ribbon.baseRotation
                        to: ribbon.baseRotation + (index % 2 === 0 ? 150 : -150)
                        duration: ribbon.fallDuration
                        easing.type: Easing.InOutSine
                    }
                }
            }

            // ── 第二层：纸屑（暖色小方片，带白边高光）──
            Repeater {
                model: 20

                delegate: Rectangle {
                    id: paper

                    readonly property int colorSlot: index % 8
                    readonly property real baseRotation: (index * 37) % 180
                    readonly property real baseX: ((index * 71 + 23) % 100) / 100 * celebrationField.width
                    readonly property real delay: (index % 7) * 60 + (index * 29) % 170
                    readonly property real fallDuration: 2100 + (index % 5) * 130
                    readonly property real driftTo: (index % 2 === 0 ? 1 : -1) * (26 + (index % 4) * 26)

                    x: baseX
                    y: -40 - (index % 3) * 24
                    width: 6 + (index % 3) * 2.5
                    height: 9 + (index % 4) * 2.5
                    radius: 1.6
                    color: resultCard.confettiColors[paper.colorSlot]
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.white, 0.32)
                    rotation: baseRotation
                    transformOrigin: Item.Center
                    opacity: 0.0

                    Timer {
                        interval: paper.delay
                        running: true
                        repeat: false
                        onTriggered: {
                            paper.opacity = 0.94
                            paperFall.start()
                            paperDriftAnim.start()
                            paperSpin.start()
                        }
                    }

                    YAnimator {
                        id: paperFall
                        target: paper
                        running: false
                        from: -40 - (index % 3) * 24
                        to: celebrationField.height + 60
                        duration: paper.fallDuration
                        easing.type: Easing.InQuad
                    }

                    XAnimator {
                        id: paperDriftAnim
                        target: paper
                        running: false
                        from: paper.baseX
                        to: paper.baseX + paper.driftTo
                        duration: paper.fallDuration
                        easing.type: Easing.InOutSine
                    }

                    RotationAnimator {
                        id: paperSpin
                        target: paper
                        running: false
                        from: paper.baseRotation
                        to: paper.baseRotation + (index % 2 === 0 ? 540 : -540)
                        duration: paper.fallDuration
                        easing.type: Easing.Linear
                    }
                }
            }

            // ── 第三层：金箔粒子（更小更亮，带金边与旋转闪烁）──
            Repeater {
                model: 16

                delegate: Rectangle {
                    id: foil

                    readonly property real baseRotation: (index * 53) % 180
                    readonly property real baseX: ((index * 53 + 7) % 100) / 100 * celebrationField.width
                    readonly property real delay: (index % 6) * 55 + (index * 19) % 130
                    readonly property real fallDuration: 1800 + (index % 5) * 120
                    readonly property real driftTo: (index % 2 === 0 ? 1 : -1) * (24 + (index % 4) * 22)

                    x: baseX
                    y: -40 - (index % 4) * 16
                    width: 4 + (index % 4) * 1.5
                    height: width * (0.7 + (index % 3) * 0.35)
                    radius: 1.2
                    color: index % 3 === 0 ? "#F8E7C2" : (index % 3 === 1 ? "#E7BD79" : "#D2A24A")
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.white, 0.55)
                    rotation: baseRotation
                    transformOrigin: Item.Center
                    opacity: 0.0

                    Timer {
                        interval: foil.delay
                        running: true
                        repeat: false
                        onTriggered: {
                            foil.opacity = 0.96
                            foilFall.start()
                            foilDriftAnim.start()
                            foilSpin.start()
                        }
                    }

                    YAnimator {
                        id: foilFall
                        target: foil
                        running: false
                        from: -40 - (index % 4) * 16
                        to: celebrationField.height + 40
                        duration: foil.fallDuration
                        easing.type: Easing.InQuad
                    }

                    XAnimator {
                        id: foilDriftAnim
                        target: foil
                        running: false
                        from: foil.baseX
                        to: foil.baseX + foil.driftTo
                        duration: foil.fallDuration
                        easing.type: Easing.InOutSine
                    }

                    RotationAnimator {
                        id: foilSpin
                        target: foil
                        running: false
                        from: foil.baseRotation
                        to: foil.baseRotation + (index % 2 === 0 ? 420 : -420)
                        duration: foil.fallDuration
                        easing.type: Easing.Linear
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 渐变文字（姓名）
    // ─────────────────────────────────────────────────────────────
    component GradientName: Canvas {
        id: gradientName

        property string text: ""
        property int fontPixelSize: 40
        property color startColor: Theme.primary
        property color endColor: Theme.gold
        property bool shadowed: false

        onTextChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onFontPixelSizeChanged: requestPaint()
        onStartColorChanged: requestPaint()
        onEndColorChanged: requestPaint()
        onShadowedChanged: requestPaint()
        Component.onCompleted: requestPaint()

        onPaint: {
            if (width <= 0 || height <= 0 || text.length === 0)
                return

            var ctx = getContext("2d")
            ctx.setTransform(1, 0, 0, 1, 0, 0)
            ctx.clearRect(0, 0, width, height)

            var size = fontPixelSize
            // 测量与绘制必须使用同一字体，避免长名字按偏窄的度量判定“放得下”后溢出卡片
            ctx.font = "bold " + size + "px '" + Theme.fontFamily + "', 'Noto Sans CJK SC', 'WenQuanYi Micro Hei', sans-serif"

            while (ctx.measureText(text).width > width - 12 && size > 12) {
                size -= 2
                ctx.font = "bold " + size + "px '" + Theme.fontFamily + "', 'Noto Sans CJK SC', 'WenQuanYi Micro Hei', sans-serif"
            }

            ctx.textAlign = "center"
            ctx.textBaseline = "middle"

            // 暖色浅影，让鎏金姓名在宣纸上有浮雕感
            if (shadowed) {
                ctx.fillStyle = "rgba(92,64,24,0.20)"
                ctx.fillText(text, width / 2 + 1.5, height / 2 + 3)
            }

            var gradient = ctx.createLinearGradient(0, 0, width, 0)
            gradient.addColorStop(0, String(startColor))
            gradient.addColorStop(1, String(endColor))

            ctx.fillStyle = gradient
            ctx.fillText(text, width / 2, height / 2 + 1)
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 贺卡按钮：主按钮朱砂→暖金，次按钮暖白描金
    // ─────────────────────────────────────────────────────────────
    component CardButton: Item {
        id: button

        property string text: ""
        property bool primary: true
        signal clicked()

        implicitWidth: 150
        implicitHeight: 46
        width: 150
        height: 46
        enabled: true
        opacity: enabled ? 1.0 : 0.45
        scale: pressSpring.value

        SpringValue {
            id: pressSpring
            target: (mouse.pressed && button.enabled)
                    ? 0.96
                    : ((mouse.containsMouse && button.enabled) ? 1.015 : 1.0)
            response: Theme.springResponseButton
            dampingFraction: Theme.springDampingButton
            reduceMotion: !resultCard.motionEnabled
        }

        Component.onCompleted: pressSpring.snap()

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        // 主按钮柔影：暖金落在暖白纸面上
        Rectangle {
            visible: button.primary
            anchors.fill: parent
            anchors.topMargin: 8
            anchors.bottomMargin: -7
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            radius: height / 2
            color: Theme.withAlpha(Theme.cinnabar, 0.28)
        }

        // 主按钮外圈金晕
        Rectangle {
            visible: button.primary
            anchors.fill: parent
            anchors.margins: -3
            radius: height / 2 + 3
            color: Theme.transparent
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.42)
            opacity: mouse.containsMouse && button.enabled ? 1.0 : 0.32

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        // 主按钮本体：朱砂 → 暖金（Theme.accentGradient）
        Rectangle {
            visible: button.primary
            anchors.fill: parent
            radius: height / 2
            gradient: Theme.accentGradient
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.68)
        }

        // 次按钮本体：暖白纸面 + 金线
        Rectangle {
            visible: !button.primary
            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Theme.surface }
                GradientStop { position: 1.0; color: Theme.surfaceAlt }
            }
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.55)
        }

        // 顶部高光
        Rectangle {
            visible: button.primary
            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.24) }
                GradientStop { position: 0.48; color: Qt.rgba(1, 1, 1, 0.02) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.10) }
            }
        }

        // 悬停高光
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: button.primary ? Theme.white : Theme.goldSoft
            opacity: mouse.containsMouse && button.enabled
                     ? (button.primary ? 0.12 : 0.55)
                     : 0.0

            // 悬停高光：底色固定，只有 opacity 在动，可交给渲染线程
            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        // 按压缩暗
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Theme.black
            opacity: mouse.pressed && button.enabled ? 0.07 : 0.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Item {
            id: labelRow

            anchors.centerIn: parent
            width: buttonLabel.implicitWidth + 16
            height: buttonLabel.implicitHeight

            Rectangle {
                id: labelDiamond

                width: 6
                height: 6
                radius: 1
                rotation: 45
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                color: button.primary ? Theme.goldBright : Theme.gold
            }

            Text {
                id: buttonLabel

                anchors.left: labelDiamond.right
                anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                text: button.text
                color: button.primary ? Theme.onHero : Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 14
                font.weight: Theme.weightDemiBold
                font.letterSpacing: 1.6
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
                if (button.enabled)
                    button.clicked()
            }
        }
    }
}
