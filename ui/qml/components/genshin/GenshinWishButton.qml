import QtQuick

import ".."
import "../.."
import "GenshinStyle.js" as GX

/*!
    祈愿主按钮 · V1.3.0。
    - variant: "jade"（祈愿 ×1，青玉玻璃）/ "gold"（祈愿 ×10 / 再祈愿，朱砂→鎏金）/
               "ghost"（收下，深色玻璃）/ "light"（浅色页面上的玻璃按钮）；
    - 按压用 SpringValue 弹簧（0.96 ↔ 1.0，可中断）；悬停有柔和高光；
    - 保留标准尺寸 180×52（可被调用方覆盖 width/height），loading/busy 时禁用并降低不透明度。
*/
Item {
    id: root

    property string text: "祈愿"
    property string iconText: "✦"
    property string variant: "jade"
    property bool busy: false
    property bool interactive: true
    property string noteText: ""

    signal clicked()

    implicitWidth: 180
    implicitHeight: 52
    enabled: interactive && !busy
    opacity: enabled ? 1.0 : 0.45

    readonly property bool motionReduced: (typeof backendBridge !== "undefined" && backendBridge)
                                         ? backendBridge.motionEnabled === false : false
    readonly property bool hovered: mouse.containsMouse && enabled
    readonly property color bodyTop: {
        if (variant === "gold")
            return "#D26A50"
        if (variant === "jade")
            return "#2F8778"
        if (variant === "light")
            return "#FFFFFF"
        return Qt.rgba(1, 1, 1, 0.08)
    }
    readonly property color bodyBottom: {
        if (variant === "gold")
            return "#C9964C"
        if (variant === "jade")
            return "#1C5E54"
        if (variant === "light")
            return "#F7F3EC"
        return Qt.rgba(1, 1, 1, 0.03)
    }
    readonly property color labelColor: variant === "light" ? Theme.textPrimary : Theme.onHero
    readonly property color iconColor: variant === "light" ? Theme.primary : "#FFE9B8"

    SpringValue {
        id: pressSpring

        target: mouse.pressed && root.enabled ? 0.96 : 1.0
        response: Theme.springResponseButton
        dampingFraction: Theme.springDampingButton
        reduceMotion: root.motionReduced
    }

    scale: pressSpring.value
    transformOrigin: Item.Center

    // 外圈柔光：悬停/焦点时亮起
    Rectangle {
        anchors.fill: parent
        anchors.margins: -3
        radius: root.height / 2 + 3
        color: "transparent"
        border.width: 1
        border.color: root.variant === "gold"
                      ? Theme.withAlpha(Theme.goldBright, 0.55)
                      : Theme.withAlpha(Theme.primaryEnd, 0.42)
        opacity: root.hovered ? 1.0 : 0.28

        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }
    }

    Rectangle {
        id: body

        anchors.fill: parent
        radius: Math.min(Theme.radiusButton, root.height / 2)
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: root.bodyTop }
            GradientStop { position: 1.0; color: root.bodyBottom }
        }
        border.width: 1
        border.color: root.variant === "light"
                      ? Theme.withAlpha(Theme.border, 0.95)
                      : Theme.withAlpha(root.variant === "gold" ? "#FFE2AC" : Theme.goldBright, 0.62)

        // 顶部玻璃高光
        Rectangle {
            anchors.fill: parent
            radius: body.radius
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, root.variant === "light" ? 0.85 : 0.24) }
                GradientStop { position: 0.38; color: Qt.rgba(1, 1, 1, 0.05) }
                GradientStop { position: 0.58; color: Qt.rgba(1, 1, 1, 0.0) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, root.variant === "light" ? 0.03 : 0.12) }
            }
        }

        // 悬停提亮
        Rectangle {
            anchors.fill: body
            radius: body.radius
            color: root.variant === "light" ? Theme.primary : Theme.white
            opacity: root.hovered ? (root.variant === "light" ? 0.06 : 0.10) : 0.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Row {
            anchors.centerIn: parent
            spacing: 8

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.iconText.length > 0
                text: root.iconText
                color: root.iconColor
                font.family: Theme.fontFamily
                font.pixelSize: root.height >= 48 ? 16 : 13
                opacity: 0.95
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.text
                color: root.labelColor
                font.family: Theme.fontFamily
                font.pixelSize: root.height >= 48 ? 16 : 13
                font.weight: Font.DemiBold
                font.letterSpacing: 1.2
            }
        }
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

        onClicked: root.clicked()
    }
}
