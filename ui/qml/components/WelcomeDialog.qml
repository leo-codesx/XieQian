import QtQuick

import ".."

/*!
    首次启动欢迎弹窗 · V1.3.0（iOS 玻璃弹层）。
    - 轻度压暗遮罩 + 青玉/鎏金柔光，不再用旧的重墨底
    - GlassPanel 浅色玻璃卡片：柔影 + 顶部高光 + 极细描边；内嵌金线、朱砂角饰与「签」印
    - 文案只讲离线功能：名单抽签 · 自定义转盘 · 教学工具
    - 入场/退场用 SpringValue（打开 0.34 / damping 1.0，关闭更快 0.25 / 0.98）：
      scale 0.94→1 + opacity + 轻微上浮；motionEnabled=false 时直接落位
    - 唯一动作是「开始使用」，关闭时由使用方写入首次启动标记
    公开接口保持：opened / motionEnabled / open() / close()。
*/
Item {
    id: dialog

    property bool opened: false

    readonly property bool motionEnabled: {
        if (typeof backendBridge !== "undefined" && backendBridge)
            return backendBridge.motionEnabled !== false
        return true
    }

    signal closed()

    // 弹簧入场/退场：打开 0.34 / 1.0，关闭更快（0.25 / 0.98）
    SpringValue {
        id: revealSpring

        target: dialog.opened ? 1.0 : 0.0
        response: dialog.opened ? Theme.springResponseDialog : 0.25
        dampingFraction: dialog.opened ? Theme.springDampingDialog : 0.98
        reduceMotion: !dialog.motionEnabled
    }

    opacity: revealSpring.value
    // 关闭尾声（透明度 < 1.2%）即隐藏，不再拦截底层点击
    visible: opened || opacity > 0.012
    z: 200

    function open() {
        opened = true
    }

    function close() {
        opened = false
        closed()
    }

    // 轻度遮罩：只压暗、保留空间连续感（不再整屏重墨）
    Rectangle {
        anchors.fill: parent
        color: Theme.withAlpha(Theme.ink, 0.26)

        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }
    }

    // 青玉/鎏金柔光 + 细金环 + 稀疏星点：为玻璃卡片提供可折射的柔和底色
    Canvas {
        id: backdrop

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

            // 中心暖金 + 青玉柔光
            var glow = ctx.createRadialGradient(cx, cy, 0, cx, cy, maxSide * 0.58)
            glow.addColorStop(0.0, "rgba(255,246,225,0.24)")
            glow.addColorStop(0.34, "rgba(216,178,106,0.16)")
            glow.addColorStop(0.62, "rgba(60,154,136,0.13)")
            glow.addColorStop(1.0, "rgba(14,42,38,0)")
            ctx.fillStyle = glow
            ctx.fillRect(0, 0, width, height)

            // 右上角青玉微光
            var jade = ctx.createRadialGradient(width * 0.86, height * 0.12, 0,
                                                width * 0.86, height * 0.12, maxSide * 0.42)
            jade.addColorStop(0.0, "rgba(60,154,136,0.18)")
            jade.addColorStop(1.0, "rgba(60,154,136,0)")
            ctx.fillStyle = jade
            ctx.fillRect(0, 0, width, height)

            // 细金环
            for (var ring = 0; ring < 3; ++ring) {
                ctx.beginPath()
                ctx.arc(cx, cy, Math.min(width, height) * (0.32 + ring * 0.075), 0, Math.PI * 2)
                ctx.lineWidth = ring === 0 ? 1.3 : 1.0
                ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.26)"
                                             : "rgba(231,189,121,0.11)"
                ctx.stroke()
            }

            // 稀疏星点
            var seeds = 24
            for (var i = 0; i < seeds; ++i) {
                var sx = ((i * 7919 + 31) % 9973) / 9973 * width
                var sy = ((i * 104729 + 17) % 9967) / 9967 * height
                var r = 1.0 + (i % 3) * 0.6
                ctx.beginPath()
                ctx.arc(sx, sy, r, 0, Math.PI * 2)
                ctx.fillStyle = i % 4 === 0 ? "rgba(231,189,121,0.42)"
                                            : "rgba(255,248,232,0.20)"
                ctx.fill()
            }
        }
    }

    // 欢迎卡：浅色玻璃 + 柔影 + 金线 + 朱砂角饰
    GlassPanel {
        id: card

        anchors.centerIn: parent
        width: Math.min(500, dialog.width - 80)
        radius: Theme.radiusDialog + 2
        strong: true
        // 近暖白玻璃：保留玻璃高光/描边/柔影，同时避免深色舞台透出干扰文字
        tint: Qt.rgba(0.992, 0.984, 0.968, 0.965)
        shadowEnabled: true
        shadowStrength: 2.4
        padding: 30
        spacing: 0
        z: 5

        // 入场 0.94→1 + 轻微上浮（值由 revealSpring 驱动，可中断）
        scale: 0.94 + 0.06 * Math.min(1.0, revealSpring.value)
        transform: Translate {
            y: (1 - Math.min(1.0, revealSpring.value)) * 14
        }

        // 绝对定位装饰：内层金线、左上朱砂角饰、右下小印
        overlayData: Item {
            anchors.fill: parent

            Rectangle {
                anchors.fill: parent
                anchors.margins: 8
                radius: Theme.radiusDialog - 5
                color: Theme.transparent
                border.width: 1
                border.color: Theme.withAlpha(Theme.gold, 0.30)
            }

            // 左上朱砂角饰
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
                    text: "签"
                    color: Theme.onHero
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                    font.weight: Font.Bold
                }
            }

            // 右下朱砂小印（与左上呼应）
            Rectangle {
                width: 26
                height: 26
                radius: 7
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: 20
                anchors.bottomMargin: 20
                rotation: 6
                color: Theme.transparent
                border.width: 1
                border.color: Theme.withAlpha(Theme.cinnabar, 0.55)

                Text {
                    anchors.centerIn: parent
                    text: "好"
                    color: Theme.withAlpha(Theme.cinnabar, 0.85)
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
            }
        }

        Column {
            id: content

            width: parent.width
            spacing: 0

            // 顶部「签」印
            Item {
                width: parent.width
                height: 70

                // 外圈金环
                Rectangle {
                    anchors.centerIn: parent
                    width: 70
                    height: 70
                    radius: 35
                    color: Theme.transparent
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.gold, 0.42)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 56
                    height: 56
                    radius: 28
                    gradient: Theme.goldGradient
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.goldBright, 0.9)

                    Rectangle {
                        anchors.centerIn: parent
                        width: 48
                        height: 48
                        radius: 24
                        gradient: Gradient {
                            orientation: Gradient.Vertical
                            GradientStop { position: 0.0; color: Theme.cinnabar }
                            GradientStop { position: 1.0; color: Theme.cinnabarHover }
                        }
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.goldBright, 0.55)

                        Text {
                            anchors.centerIn: parent
                            text: "签"
                            color: Theme.onHero
                            font.family: Theme.fontFamily
                            font.pixelSize: 23
                            font.weight: Font.Bold
                        }
                    }
                }
            }

            Item { width: 1; height: 4 }

            // 小标
            Item {
                width: parent.width
                height: 16

                Text {
                    id: eyebrowText

                    anchors.centerIn: parent
                    text: "XIE QIAN · 墨玉金签"
                    color: Theme.goldText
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
                    color: Theme.withAlpha(Theme.gold, 0.42)
                }

                Rectangle {
                    anchors.left: eyebrowText.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: Theme.withAlpha(Theme.gold, 0.42)
                }
            }

            Item { width: 1; height: 12 }

            Text {
                id: titleText

                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "欢迎使用撷签"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontH0
                font.weight: Font.Bold
                font.letterSpacing: 2
            }

            Item { width: 1; height: 8 }

            Text {
                id: taglineText

                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: "把名字交给运气，把从容留给课堂"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                lineHeight: 1.4
            }

            Item { width: 1; height: 18 }

            // 三个功能胶囊：名单抽签 · 自定义转盘 · 教学工具
            Item {
                width: parent.width
                height: 30

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 8

                    Repeater {
                        model: ["名单抽签", "自定义转盘", "教学工具"]

                        delegate: Rectangle {
                            width: chipLabel.implicitWidth + 24
                            height: 28
                            radius: 14
                            color: Theme.goldSoft
                            border.width: 1
                            border.color: Theme.withAlpha(Theme.gold, 0.40)

                            Text {
                                id: chipLabel
                                anchors.centerIn: parent
                                text: modelData
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontCaption
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.5
                            }
                        }
                    }
                }
            }

            Item { width: 1; height: 14 }

            // 离线承诺
            Item {
                width: parent.width
                height: 34

                Rectangle {
                    id: offlinePill

                    anchors.horizontalCenter: parent.horizontalCenter
                    width: offlineLabel.implicitWidth + 50
                    height: 32
                    radius: 16
                    color: Theme.primarySoft
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.primary, 0.26)

                    Rectangle {
                        id: offlineDot

                        width: 6
                        height: 6
                        radius: 3
                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.primary
                    }

                    Text {
                        id: offlineLabel

                        anchors.left: offlineDot.right
                        anchors.leftMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: "完全离线 · 数据只留在本机"
                        color: Theme.primary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        font.weight: Font.DemiBold
                    }
                }
            }

            Item { width: 1; height: 22 }

            // 主按钮：青玉渐变 + 鎏金细边 + SpringValue 按压
            Item {
                width: parent.width
                height: 50

                Rectangle {
                    id: startButton

                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 224
                    height: 50
                    radius: 25
                    gradient: Theme.primaryGradient
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.goldBright, 0.68)
                    scale: startSpring.value

                    SpringValue {
                        id: startSpring
                        target: startMouse.pressed ? 0.96 : (startMouse.containsMouse ? 1.02 : 1.0)
                        response: Theme.springResponseButton
                        dampingFraction: Theme.springDampingButton
                        reduceMotion: !dialog.motionEnabled
                    }

                    Component.onCompleted: startSpring.snap()

                    // 底部柔影：让主按钮浮在玻璃卡上
                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: 8
                        anchors.bottomMargin: -7
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        radius: height / 2
                        color: Theme.withAlpha(Theme.primaryPressed, 0.30)
                    }

                    // 顶部高光
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        gradient: Gradient {
                            orientation: Gradient.Vertical
                            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.22) }
                            GradientStop { position: 0.48; color: Qt.rgba(1, 1, 1, 0.02) }
                            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.10) }
                        }
                    }

                    // 悬停高光
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: Theme.white
                        opacity: startMouse.containsMouse ? 0.12 : 0.0

                        Behavior on opacity {
                            OpacityAnimator {
                                duration: Theme.durationFast
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                    Item {
                        anchors.centerIn: parent
                        width: startLabel.implicitWidth + 16
                        height: startLabel.implicitHeight

                        Rectangle {
                            id: startDiamond

                            width: 6
                            height: 6
                            radius: 1
                            rotation: 45
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.goldBright
                        }

                        Text {
                            id: startLabel

                            anchors.left: startDiamond.right
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: "开始使用"
                            color: Theme.onHero
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontH2
                            font.weight: Theme.weightDemiBold
                            font.letterSpacing: 2.4
                        }
                    }
                }

                MouseArea {
                    id: startMouse
                    anchors.fill: startButton
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dialog.close()
                }
            }
        }
    }
}
