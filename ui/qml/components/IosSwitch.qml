import QtQuick

import ".."

/*!
    开关（墨玉金签）。
    开启：青玉轨道 + 鎏金细边；关闭：暖灰轨道；滑块纯白带暖调轻投影。
    保留 checked / interactive / toggled(bool) 与 51×31 尺寸，旧页面无需改动。
*/
Item {
    id: control

    width: 51
    height: 31

    property bool checked: false
    property bool interactive: true
    signal toggled(bool value)

    // 滑块位置与轨道颜色共用这个 0..1 进度，弹簧动效只挂在进度上
    property real progress: checked ? 1.0 : 0.0

    // 保留 SpringAnimation：Animator 家族没有弹簧曲线；且滑块 x 与轨道颜色都派生自 progress，
    // 改用 XAnimator 会破坏这个单一数据源（轨道颜色将无法与滑块同步）。
    Behavior on progress {
        SpringAnimation {
            spring: 2.2
            damping: 0.25
        }
    }

    scale: mouse.pressed && interactive ? 0.94 : 1.0

    Behavior on scale {
        SpringAnimation {
            spring: 2.2
            damping: 0.25
        }
    }

    Rectangle {
        id: track

        anchors.fill: parent
        radius: height / 2
        color: Theme.mix(Theme.switchOff, Theme.switchOn, control.progress)
        border.width: 1
        border.color: control.progress > 0.5
                      ? Theme.withAlpha(Theme.goldBright, 0.62)
                      : Theme.withAlpha(Theme.border, 0.95)

        // 轨道顶部柔光，增加玉质体积感
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 4
            anchors.rightMargin: 4
            anchors.topMargin: 2
            height: 8
            radius: 4
            color: Theme.withAlpha(Theme.white, 0.12)
            opacity: 0.35 + control.progress * 0.45
        }
    }

    Rectangle {
        id: knobShadow

        y: 3
        x: 3 + control.progress * (control.width - width - 6)
        width: 27
        height: 27
        radius: width / 2
        color: Theme.withAlpha(Theme.ink, 0.20)
    }

    Rectangle {
        id: knob

        y: 2
        x: 2 + control.progress * (control.width - width - 4)
        width: 27
        height: 27
        radius: width / 2
        color: Theme.surface
        border.width: 1
        border.color: Theme.withAlpha(Theme.gold, 0.28 + control.progress * 0.34)

        // 滑块顶部小高光
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 4
            width: 14
            height: 5
            radius: 2.5
            color: Theme.white
            opacity: 0.9
        }
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: control.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (control.interactive)
                control.toggled(!control.checked)
        }
    }
}
