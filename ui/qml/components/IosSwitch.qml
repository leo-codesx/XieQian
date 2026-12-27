import QtQuick

import ".."

/*!
    开关 · V1.3.0（浅色 iOS）。
    开启：青玉轨道 + 柔金细边；关闭：暖灰轨道；滑块纯白带暖调轻投影。
    保留 checked / interactive / toggled(bool) 与 51×31 尺寸，旧页面无需改动；
    滑块位置与轨道颜色仍共用唯一数据源 progress，由 SpringValue 弹簧驱动（可中断保速）。
*/
Item {
    id: control

    width: 51
    height: 31

    property bool checked: false
    property bool interactive: true
    signal toggled(bool value)

    readonly property bool motionReduced: (typeof backendBridge !== "undefined" && backendBridge)
                                         ? backendBridge.motionEnabled === false : false

    // 滑块位置与轨道颜色共用这个 0..1 进度，弹簧只挂在进度上
    SpringValue {
        id: progressSpring

        target: control.checked ? 1.0 : 0.0
        response: Theme.springResponseButton
        dampingFraction: Theme.springDampingButton
        reduceMotion: control.motionReduced
    }

    property real progress: progressSpring.value

    SpringValue {
        id: pressSpring

        target: mouse.pressed && control.interactive ? 0.94 : 1.0
        response: Theme.springResponseButton
        dampingFraction: Theme.springDampingButton
        reduceMotion: control.motionReduced
    }

    scale: pressSpring.value
    opacity: enabled ? 1.0 : 0.5

    Rectangle {
        id: track

        anchors.fill: parent
        radius: height / 2
        color: Theme.mix(Theme.switchOff, Theme.switchOn, control.progress)
        border.width: 1
        border.color: control.progress > 0.5
                      ? Theme.withAlpha(Theme.goldBright, 0.58)
                      : Theme.withAlpha(Theme.border, 0.95)

        // 轨道顶部柔光，增加玉质体积感
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 5
            anchors.rightMargin: 5
            anchors.topMargin: 2
            height: 8
            radius: 4
            color: Theme.withAlpha(Theme.white, 0.16)
            opacity: 0.30 + control.progress * 0.42
        }

        // 轨道底部内阴影，避免平涂
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            anchors.bottomMargin: 2
            height: 5
            radius: 2.5
            color: Theme.withAlpha(Theme.black, 0.10)
            opacity: 0.35 - control.progress * 0.18
        }
    }

    // 滑块投影：两层圆角矩形叠出柔影（静态）
    Rectangle {
        x: 2 + control.progress * (control.width - 31)
        y: 3
        width: 27
        height: 27
        radius: 13.5
        color: Theme.withAlpha(Theme.black, 0.16)
        scale: 1.03
    }

    Rectangle {
        id: knob

        y: 2
        x: 2 + control.progress * (control.width - width - 4)
        width: 27
        height: 27
        radius: width / 2
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: "#FFFFFF" }
            GradientStop { position: 0.62; color: "#FCFAF6" }
            GradientStop { position: 1.0; color: "#F4F0E8" }
        }
        border.width: 1
        border.color: control.progress > 0.5
                      ? Theme.withAlpha(Theme.gold, 0.34)
                      : Theme.withAlpha(Theme.border, 0.90)

        // 滑块顶部小高光
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 4
            width: 14
            height: 4
            radius: 2
            color: Theme.white
            opacity: 0.95
        }
    }

    // 首帧直接落位：避免页面首次实例化时所有开启的开关从关到开滑一遍
    Component.onCompleted: {
        progressSpring.snap()
        pressSpring.snap()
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
