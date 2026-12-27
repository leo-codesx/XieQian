import QtQuick

import ".."

/*!
    抽奖规则对话框 · V1.3.0（iOS 玻璃弹层）：抽取人数（1–10）与三种中签策略。

    由 HomePage 顶部的规则 chip 挂载，写入 backendBridge.updateDrawSettings，
    设置随 Config 持久化，下次启动仍然生效。
    V1.3.0：
    - 浅色玻璃弹层（GlassPanel：柔影 + 顶部高光 + 细边 + 金线 + 朱砂角饰），轻压暗遮罩
    - 弹簧进出（打开 0.34 / damping 1.0；关闭更快 0.25 / 0.98），三档窗口（1000×680 / 1200×800）均适配
    - 保留 opened / count / selected / applying 属性与 open() / close() / apply() 行为；
      防连点 applying、Esc 关闭、策略选择与抽取人数逻辑不变。
*/
Item {
    id: dialogRoot

    property bool opened: false
    property int count: 1
    property int selected: 0
    // 防连点：apply 会写 Config 表，淡出期间遮罩仍可点击，重复点击会重复落盘
    property bool applying: false

    anchors.fill: parent
    visible: opened || opacity > 0.012
    opacity: revealSpring.value
    z: 200
    focus: opened

    // 弹簧入场/退场：打开 0.34 / 1.0，关闭更快（0.25 / 0.98）
    SpringValue {
        id: revealSpring

        target: dialogRoot.opened ? 1.0 : 0.0
        response: dialogRoot.opened ? Theme.springResponseDialog : 0.25
        dampingFraction: dialogRoot.opened ? Theme.springDampingDialog : 0.98
        reduceMotion: !dialogRoot.motionEnabled
    }

    readonly property bool motionEnabled: {
        if (typeof backendBridge !== "undefined" && backendBridge)
            return backendBridge.motionEnabled !== false
        return true
    }

    Keys.onEscapePressed: function(event) {
        dialogRoot.close()
        event.accepted = true
    }

    readonly property var strategies: [
        { "tag": "壹", "label": "等概率抽取", "desc": "每个人机会相同，公平直接" },
        { "tag": "贰", "label": "防连抽", "desc": "优先未中签的人，全部抽过后再回到已中签者" },
        { "tag": "叁", "label": "加权抽取", "desc": "按名单权重分配概率，权重越高越容易被抽中" }
    ]

    function open() {
        count = Math.max(1, Math.min(10, backendBridge.drawCount))
        selected = Math.max(0, Math.min(2, backendBridge.drawStrategy))
        applying = false
        opened = true
    }

    function close() {
        opened = false
    }

    function apply() {
        // 一次打开只允许提交一次
        if (applying)
            return
        applying = true
        backendBridge.updateDrawSettings(count, selected)
        close()
    }

    // 轻度压暗遮罩：轻压暗、保留空间连续感（不再整屏重墨）
    Rectangle {
        anchors.fill: parent
        color: Theme.withAlpha(Theme.ink, 0.26)

        MouseArea {
            anchors.fill: parent
            onClicked: dialogRoot.close()
        }
    }

    // 柔光底：青玉 + 鎏金径向微光，为玻璃弹层提供可折射的暖底
    Canvas {
        anchors.fill: parent
        opacity: 0.9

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
            var maxSide = Math.max(width, height)
            var glow = ctx.createRadialGradient(cx, cy, 0, cx, cy, maxSide * 0.48)
            glow.addColorStop(0.0, "rgba(255,246,225,0.22)")
            glow.addColorStop(0.36, "rgba(216,178,106,0.14)")
            glow.addColorStop(0.64, "rgba(60,154,136,0.12)")
            glow.addColorStop(1.0, "rgba(14,42,38,0)")
            ctx.fillStyle = glow
            ctx.fillRect(0, 0, width, height)

            // 细金环：与欢迎弹窗同一套语言
            for (var ring = 0; ring < 2; ++ring) {
                ctx.beginPath()
                ctx.arc(cx, cy, Math.min(width, height) * (0.38 + ring * 0.09), 0, Math.PI * 2)
                ctx.lineWidth = 1
                ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.22)" : "rgba(231,189,121,0.10)"
                ctx.stroke()
            }
        }
    }

    // 浅色玻璃卡片：柔影 + 顶部高光 + 金线 + 朱砂角饰
    GlassPanel {
        id: card

        anchors.centerIn: parent
        width: Math.min(480, dialogRoot.width - 64)
        radius: Theme.radiusDialog + 2
        strong: true
        // 近暖白玻璃：保留玻璃高光/描边/柔影，同时避免深色舞台透出干扰文字
        tint: Qt.rgba(0.992, 0.984, 0.968, 0.965)
        shadowEnabled: true
        shadowStrength: 2.4
        padding: 28
        spacing: 0
        z: 5

        // 入场 0.94→1 + 轻微上浮（值由 revealSpring 驱动，可中断）
        scale: 0.94 + 0.06 * Math.min(1.0, revealSpring.value)
        transform: Translate {
            y: (1 - Math.min(1.0, revealSpring.value)) * 14
        }

        // 绝对定位装饰：内层金线、左上朱砂小印、右上关闭按钮
        overlayData: Item {
            anchors.fill: parent

            Rectangle {
                anchors.fill: parent
                anchors.margins: 8
                radius: Theme.radiusDialog - 5
                color: Theme.transparent
                border.width: 1
                border.color: Theme.withAlpha(Theme.gold, 0.28)
            }

            // 左上朱砂小印
            Rectangle {
                width: 34
                height: 34
                radius: 9
                x: 20
                y: 20
                rotation: -7
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Theme.cinnabar }
                    GradientStop { position: 1.0; color: Theme.cinnabarHover }
                }
                border.width: 1
                border.color: Theme.withAlpha(Theme.goldBright, 0.82)

                Text {
                    anchors.centerIn: parent
                    text: "规"
                    color: Theme.onHero
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                    font.weight: Font.Bold
                }
            }

            // 关闭（SpringValue 悬停/按压反馈）
            Item {
                id: closeButton

                width: 30
                height: 30
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 16
                anchors.rightMargin: 16
                scale: closeSpring.value

                SpringValue {
                    id: closeSpring
                    target: closeMouse.pressed ? 0.92 : (closeMouse.containsMouse ? 1.06 : 1.0)
                    response: Theme.springResponseButton
                    dampingFraction: Theme.springDampingButton
                    reduceMotion: !dialogRoot.motionEnabled
                }

                Component.onCompleted: closeSpring.snap()

                Rectangle {
                    anchors.fill: parent
                    radius: 15
                    color: closeMouse.containsMouse ? Theme.surfacePressed : Theme.transparent
                    border.width: 1
                    border.color: closeMouse.containsMouse
                                  ? Theme.withAlpha(Theme.gold, 0.45)
                                  : Theme.transparent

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
                    onClicked: dialogRoot.close()
                }
            }
        }

        Column {
            id: body

            width: parent.width
            spacing: 14

            // 标题区
            Item {
                width: parent.width
                height: 44

                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: 46
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    Text {
                        text: "DRAW RULES · 抽签"
                        color: Theme.goldText
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontMicro
                        font.weight: Theme.weightDemiBold
                        font.letterSpacing: 2.2
                    }

                    Text {
                        text: "抽奖规则"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontH1
                        font.weight: Font.Bold
                        font.letterSpacing: 1
                    }
                }
            }

            Text {
                width: parent.width
                text: "选好本次抽取人数与中签策略，应用后立即生效。"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                wrapMode: Text.WordWrap
            }

            // ── 抽取人数 ──
            Rectangle {
                width: parent.width
                height: 68
                radius: Theme.radiusControl + 2
                color: Theme.goldSoft
                border.width: 1
                border.color: Theme.withAlpha(Theme.gold, 0.30)

                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Text {
                        text: "抽取人数"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        font.weight: Font.DemiBold
                    }

                    Text {
                        text: "一次抽 1–10 位"
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontMicro
                    }
                }

                Item {
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 168
                    height: 40

                    StepButton {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "−"
                        enabled: dialogRoot.count > 1
                        onClicked: dialogRoot.count = Math.max(1, dialogRoot.count - 1)
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 48
                        height: 36
                        radius: 10
                        color: Theme.surface
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.gold, 0.32)

                        Text {
                            anchors.centerIn: parent
                            text: dialogRoot.count
                            color: Theme.primary
                            font.family: Theme.fontFamily
                            font.pixelSize: 18
                            font.weight: Font.Bold
                        }
                    }

                    StepButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "+"
                        enabled: dialogRoot.count < 10
                        onClicked: dialogRoot.count = Math.min(10, dialogRoot.count + 1)
                    }
                }
            }

            // ── 策略 ──
            Column {
                width: parent.width
                spacing: 8

                Repeater {
                    model: dialogRoot.strategies

                    delegate: Rectangle {
                        id: strategyRow

                        readonly property bool isSelected: dialogRoot.selected === index

                        width: body.width
                        height: 64
                        radius: Theme.radiusControl + 2
                        color: strategyRow.isSelected
                               ? Theme.primarySoft
                               : (strategyMouse.containsMouse ? Theme.surfaceHover : Theme.surface)
                        border.width: 1
                        border.color: strategyRow.isSelected
                                      ? Theme.withAlpha(Theme.primary, 0.85)
                                      : Theme.border

                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durationFast
                                easing.type: Easing.OutCubic
                            }
                        }

                        // 选中时左侧金线
                        Rectangle {
                            width: 3
                            height: 32
                            radius: 1.5
                            anchors.left: parent.left
                            anchors.leftMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.gold
                            opacity: strategyRow.isSelected ? 1.0 : 0.0

                            Behavior on opacity {
                                OpacityAnimator {
                                    duration: Theme.durationFast
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }

                        // 序号小印
                        Rectangle {
                            id: badge

                            width: 28
                            height: 28
                            radius: 9
                            anchors.left: parent.left
                            anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            color: strategyRow.isSelected ? Theme.primary : Theme.surfaceAlt
                            border.width: 1
                            border.color: strategyRow.isSelected
                                          ? Theme.withAlpha(Theme.goldBright, 0.7)
                                          : Theme.border

                            Text {
                                anchors.centerIn: parent
                                text: modelData.tag
                                color: strategyRow.isSelected ? Theme.onHero : Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                        }

                        Column {
                            anchors.left: badge.right
                            anchors.leftMargin: 12
                            anchors.right: parent.right
                            anchors.rightMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Text {
                                width: parent.width
                                text: modelData.label
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Text {
                                width: parent.width
                                text: modelData.desc
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontMicro
                                elide: Text.ElideRight
                            }
                        }

                        // 右上角选中勾（SpringValue 弹出，克制）
                        Rectangle {
                            width: 18
                            height: 18
                            radius: 9
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: 9
                            anchors.rightMargin: 10
                            color: Theme.primary
                            opacity: strategyRow.isSelected ? 1.0 : 0.0
                            scale: checkSpring.value

                            SpringValue {
                                id: checkSpring
                                target: strategyRow.isSelected ? 1.0 : 0.0
                                response: Theme.springResponseButton
                                dampingFraction: Theme.springDampingButton
                                reduceMotion: !dialogRoot.motionEnabled
                            }

                            Component.onCompleted: checkSpring.snap()

                            Behavior on opacity {
                                OpacityAnimator {
                                    duration: Theme.durationFast
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Canvas {
                                anchors.fill: parent

                                onWidthChanged: requestPaint()
                                onHeightChanged: requestPaint()
                                Component.onCompleted: requestPaint()

                                onPaint: {
                                    var ctx = getContext("2d")
                                    ctx.setTransform(1, 0, 0, 1, 0, 0)
                                    ctx.clearRect(0, 0, width, height)
                                    ctx.strokeStyle = Theme.onHero
                                    ctx.lineWidth = 1.8
                                    ctx.lineCap = "round"
                                    ctx.lineJoin = "round"
                                    ctx.beginPath()
                                    ctx.moveTo(width * 0.28, height * 0.52)
                                    ctx.lineTo(width * 0.44, height * 0.68)
                                    ctx.lineTo(width * 0.74, height * 0.34)
                                    ctx.stroke()
                                }
                            }
                        }

                        MouseArea {
                            id: strategyMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dialogRoot.selected = index
                        }
                    }
                }
            }

            // 底部动作
            Item {
                width: parent.width
                height: 42

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    DialogAction {
                        width: 96
                        height: 42
                        text: "取消"
                        onClicked: dialogRoot.close()
                    }

                    DialogAction {
                        width: 116
                        height: 42
                        text: "应用"
                        primary: true
                        onClicked: dialogRoot.apply()
                    }
                }
            }
        }
    }

    component StepButton: Item {
        id: step

        property string text: "+"
        signal clicked()

        width: 38
        height: 38
        opacity: enabled ? 1.0 : 0.35
        scale: pressSpring.value

        SpringValue {
            id: pressSpring
            target: mouse.pressed ? 0.94 : (mouse.containsMouse ? 1.06 : 1.0)
            response: Theme.springResponseButton
            dampingFraction: Theme.springDampingButton
            reduceMotion: !dialogRoot.motionEnabled
        }

        Component.onCompleted: pressSpring.snap()

        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: 11
            color: mouse.containsMouse && step.enabled ? Theme.surfaceHover : Theme.surface
            border.width: 1
            border.color: mouse.containsMouse && step.enabled
                          ? Theme.withAlpha(Theme.gold, 0.55)
                          : Theme.withAlpha(Theme.gold, 0.30)

            Behavior on color {
                ColorAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: step.text
            color: Theme.primary
            font.family: Theme.fontFamily
            font.pixelSize: 20
            font.weight: Font.DemiBold
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: step.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
                if (step.enabled)
                    step.clicked()
            }
        }
    }

    component DialogAction: Item {
        id: action

        property string text: ""
        property bool primary: false
        signal clicked()

        height: 42
        scale: pressSpring.value

        SpringValue {
            id: pressSpring
            target: mouse.pressed ? 0.96 : (mouse.containsMouse ? 1.015 : 1.0)
            response: Theme.springResponseButton
            dampingFraction: Theme.springDampingButton
            reduceMotion: !dialogRoot.motionEnabled
        }

        Component.onCompleted: pressSpring.snap()

        // 主按钮柔影
        Rectangle {
            visible: action.primary
            anchors.fill: parent
            anchors.topMargin: 7
            anchors.bottomMargin: -6
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            radius: height / 2
            color: Theme.withAlpha(Theme.primaryPressed, 0.30)
        }

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0.0
                    color: action.primary ? Theme.primary : Theme.surface
                }
                GradientStop {
                    position: 1.0
                    color: action.primary ? Theme.primaryEnd : Theme.surfaceAlt
                }
            }
            border.width: 1
            border.color: action.primary
                          ? Theme.withAlpha(Theme.goldBright, 0.62)
                          : Theme.border
        }

        // 顶部高光
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            opacity: action.primary ? 1.0 : 0.55
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.22) }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.0) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.08) }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: action.primary ? Theme.white : Theme.primarySoft
            opacity: mouse.containsMouse ? (action.primary ? 0.12 : 0.8) : 0.0

            // 悬停高光：底色固定、只有 opacity 在动，可交给渲染线程
            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: action.text
            color: action.primary ? Theme.onHero : Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.weight: Font.DemiBold
            font.letterSpacing: 1
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: action.clicked()
        }
    }
}
