import QtQuick

import ".."

/*!
    首次启动欢迎弹窗（墨玉金签）。
    - 全屏墨色遮罩 + 径向金/青光晕，与 ResultCard 同一套语言
    - 暖白宣纸卡片 + 双层金线 + 朱砂角饰 + 顶部「签」印
    - 文案只讲离线功能：名单抽签 · 自定义转盘 · 教学工具
    - 唯一动作是「开始使用」，关闭时由使用方写入首次启动标记
*/
Item {
    id: dialog

    property bool opened: false

    readonly property bool motionEnabled: {
        if (typeof backendBridge !== "undefined" && backendBridge)
            return backendBridge.motionEnabled !== false
        return true
    }

    opacity: opened ? 1.0 : 0.0
    visible: opacity > 0.001

    Behavior on opacity {
        enabled: dialog.motionEnabled
        NumberAnimation {
            duration: Theme.durationNormal
            easing.type: Easing.OutCubic
        }
    }

    function open() {
        opened = true
    }

    function close() {
        opened = false
    }

    // 墨色遮罩
    Rectangle {
        anchors.fill: parent
        color: Theme.overlay

        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }
    }

    // 径向金/青光晕 + 细金环 + 星点
    Canvas {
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

            var glow = ctx.createRadialGradient(cx, cy, 0, cx, cy, Math.max(width, height) * 0.58)
            glow.addColorStop(0.0, "rgba(231,189,121,0.30)")
            glow.addColorStop(0.36, "rgba(30,110,99,0.18)")
            glow.addColorStop(0.72, "rgba(11,33,31,0.06)")
            glow.addColorStop(1.0, "rgba(11,33,31,0)")
            ctx.fillStyle = glow
            ctx.fillRect(0, 0, width, height)

            // 细金环
            for (var ring = 0; ring < 3; ++ring) {
                ctx.beginPath()
                ctx.arc(cx, cy, Math.min(width, height) * (0.30 + ring * 0.075), 0, Math.PI * 2)
                ctx.lineWidth = ring === 0 ? 1.4 : 1.0
                ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.24)"
                                             : "rgba(231,189,121,0.10)"
                ctx.stroke()
            }

            // 稀疏星点
            var seeds = 26
            for (var i = 0; i < seeds; ++i) {
                var sx = ((i * 7919 + 31) % 9973) / 9973 * width
                var sy = ((i * 104729 + 17) % 9967) / 9967 * height
                var r = 1.0 + (i % 3) * 0.6
                ctx.beginPath()
                ctx.arc(sx, sy, r, 0, Math.PI * 2)
                ctx.fillStyle = i % 4 === 0 ? "rgba(231,189,121,0.45)"
                                            : "rgba(255,248,232,0.22)"
                ctx.fill()
            }
        }
    }

    // 欢迎卡：暖白宣纸 + 双层金线
    Rectangle {
        id: card

        anchors.centerIn: parent
        width: Math.min(480, dialog.width - 80)
        height: content.implicitHeight + 32
        radius: Theme.radiusDialog
        gradient: Theme.paperGradient
        border.width: 1
        border.color: Theme.withAlpha(Theme.gold, 0.66)
        scale: dialog.motionEnabled && !dialog.opened ? 0.95 : 1.0

        Behavior on scale {
            enabled: dialog.motionEnabled
            NumberAnimation {
                duration: Theme.durationNormal
                easing.type: Easing.OutCubic
            }
        }

        // 内层金线
        Rectangle {
            anchors.fill: parent
            anchors.margins: 8
            radius: Theme.radiusDialog - 8
            color: Theme.transparent
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.28)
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
                GradientStop { position: 0.0; color: "#C95743" }
                GradientStop { position: 1.0; color: "#A13A2C" }
            }
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.8)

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

        Column {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 34
            anchors.rightMargin: 34
            anchors.topMargin: 32
            spacing: 0

            // 顶部「签」印
            Item {
                width: parent.width
                height: 78

                // 外圈金环
                Rectangle {
                    anchors.centerIn: parent
                    width: 72
                    height: 72
                    radius: 36
                    color: Theme.transparent
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.gold, 0.42)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 58
                    height: 58
                    radius: 29
                    gradient: Theme.goldGradient
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.goldBright, 0.9)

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

            Item { width: 1; height: 2 }

            // 小标
            Item {
                width: parent.width
                height: 16

                Text {
                    id: eyebrowText

                    anchors.centerIn: parent
                    text: "XIE QIAN · 墨玉金签"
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
                            color: Theme.withAlpha(Theme.goldSoft, 0.78)
                            border.width: 1
                            border.color: Theme.withAlpha(Theme.gold, 0.38)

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
                    color: Theme.withAlpha(Theme.primarySoft, 0.9)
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

            Item { width: 1; height: 24 }

            // 主按钮：青玉渐变 + 鎏金细边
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
                    scale: startMouse.pressed ? 0.96 : (startMouse.containsMouse ? 1.02 : 1.0)

                    // 按压缩放：跨度 4%，交给渲染线程
                    Behavior on scale {
                        ScaleAnimator {
                            duration: Theme.durationFast
                            easing.type: Easing.OutCubic
                        }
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
                        opacity: startMouse.containsMouse ? 0.10 : 0.0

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

            Item { width: 1; height: 30 }
        }
    }
}
