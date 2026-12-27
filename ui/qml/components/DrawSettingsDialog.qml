import QtQuick

import ".."

/*!
    抽奖规则对话框（墨玉金签）：抽取人数（1–10）与三种中签策略。

    由 HomePage 顶部的规则 chip 挂载，写入 backendBridge.updateDrawSettings，
    设置会随 Config 表持久化，下次启动仍然生效。
    V1.2.8：移除旧权重提示；保留 opened / count / selected / applying 属性与
    open() / close() / apply() 行为。
*/
Item {
    id: dialogRoot

    property bool opened: false
    property int count: 1
    property int selected: 0
    // 防连点：apply 会写 Config 表，淡出期间遮罩仍可点击，重复点击会重复落盘
    property bool applying: false

    anchors.fill: parent
    visible: opacity > 0.001
    opacity: opened ? 1.0 : 0.0
    z: 200
    focus: opened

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

    Behavior on opacity {
        NumberAnimation {
            duration: Theme.durationFast
            easing.type: Easing.OutCubic
        }
    }

    // 墨色遮罩 + 中心暖金微光
    Rectangle {
        anchors.fill: parent
        color: Theme.overlay

        MouseArea {
            anchors.fill: parent
            onClicked: dialogRoot.close()
        }
    }

    Canvas {
        anchors.fill: parent
        opacity: 0.85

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
            var glow = ctx.createRadialGradient(cx, cy, 0, cx, cy, Math.max(width, height) * 0.45)
            glow.addColorStop(0.0, "rgba(231,189,121,0.20)")
            glow.addColorStop(0.42, "rgba(30,110,99,0.10)")
            glow.addColorStop(1.0, "rgba(11,33,31,0)")
            ctx.fillStyle = glow
            ctx.fillRect(0, 0, width, height)
        }
    }

    // 暖白宣纸卡片 + 双层金线 + 朱砂角饰
    Rectangle {
        id: card

        anchors.centerIn: parent
        width: Math.min(480, dialogRoot.width - 64)
        height: body.implicitHeight + 56
        radius: Theme.radiusDialog
        gradient: Theme.paperGradient
        border.width: 1
        border.color: Theme.withAlpha(Theme.gold, 0.62)
        scale: dialogRoot.opened ? 1.0 : 0.95

        Behavior on scale {
            NumberAnimation {
                duration: Theme.durationNormal
                easing.type: Easing.OutCubic
            }
        }

        // 吃掉卡片空白处的点击，避免穿透到遮罩把对话框关掉（按钮与选项仍在上层）
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        // 内层金线
        Rectangle {
            anchors.fill: parent
            anchors.margins: 8
            radius: Theme.radiusDialog - 8
            color: Theme.transparent
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.26)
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
                GradientStop { position: 0.0; color: "#C95743" }
                GradientStop { position: 1.0; color: "#A13A2C" }
            }
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.8)

            Text {
                anchors.centerIn: parent
                text: "规"
                color: Theme.onHero
                font.family: Theme.fontFamily
                font.pixelSize: 16
                font.weight: Font.Bold
            }
        }

        // 关闭
        Item {
            width: 30
            height: 30
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 16
            anchors.rightMargin: 16

            Rectangle {
                anchors.fill: parent
                radius: 15
                color: closeMouse.containsMouse ? Theme.surfacePressed : Theme.transparent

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

        Column {
            id: body

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 28
            anchors.rightMargin: 28
            anchors.topMargin: 28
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
                        color: Theme.gold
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
                color: Theme.withAlpha(Theme.goldSoft, 0.62)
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
                                      : Theme.withAlpha(Theme.border, 0.95)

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
                                          : Theme.withAlpha(Theme.border, 0.9)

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

                        // 右上角选中勾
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
        scale: mouse.pressed ? 0.96 : (mouse.containsMouse ? 1.015 : 1.0)

        // 按压缩放：跨度 4%，交给渲染线程
        Behavior on scale {
            ScaleAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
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
                    color: action.primary ? Theme.primaryEnd : Theme.surface
                }
            }
            border.width: 1
            border.color: action.primary
                          ? Theme.withAlpha(Theme.goldBright, 0.62)
                          : Theme.withAlpha(Theme.gold, 0.36)
        }

        // 顶部高光
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            opacity: action.primary ? 1.0 : 0.0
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
            color: action.primary ? Theme.white : Theme.goldSoft
            opacity: mouse.containsMouse ? (action.primary ? 0.12 : 0.55) : 0.0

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
