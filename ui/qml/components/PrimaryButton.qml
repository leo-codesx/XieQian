import QtQuick

import ".."

/*!
    主按钮（墨玉金签）：青玉渐变 + 鎏金细边 + 顶部玻璃高光 + 柔和金晕。
    保留 text / loading / clicked 与 208×Theme.buttonHeight 的默认尺寸；
    按下缩放到 0.96，loading 时禁用并显示旋转指示器。
*/
Item {
    id: button

    property string text: "保存并生成"
    property bool loading: false

    signal clicked()

    width: 208
    height: Theme.buttonHeight
    enabled: !loading
    opacity: enabled ? 1.0 : 0.45
    scale: mouse.pressed && enabled ? 0.96 : (mouse.containsMouse && enabled ? 1.015 : 1.0)

    // 禁用/loading 的整体变暗（1.0 ↔ 0.45）保留 NumberAnimation：跨度大，
    // 请求快速失败会让 loading 中断，Animator 只在结束时写属性会造成可见跳变
    Behavior on opacity {
        NumberAnimation {
            duration: Theme.durationNormal
            easing.type: Easing.OutCubic
        }
    }

    // 按压缩放（1.0 ↔ 0.96）：高频交互且跨度仅 4%，中断回弹误差不可见，交给渲染线程
    Behavior on scale {
        ScaleAnimator {
            duration: Theme.durationFast
            easing.type: Easing.OutCubic
        }
    }

    // 外圈金晕：悬停时亮一档，1px 描边即可有微光感
    Rectangle {
        anchors.fill: parent
        anchors.margins: -3
        radius: Theme.radiusButton + 3
        color: Theme.transparent
        border.width: 1
        border.color: Theme.withAlpha(Theme.goldBright, 0.42)
        opacity: mouse.containsMouse && button.enabled ? 1.0 : 0.30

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
        radius: Theme.radiusButton
        gradient: Theme.primaryGradient
        border.width: 1
        border.color: Theme.withAlpha(Theme.goldBright, 0.62)
    }

    // 顶部玻璃高光：一次线性渐变，不新增合成层
    Rectangle {
        anchors.fill: body
        radius: body.radius
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.22) }
            GradientStop { position: 0.42; color: Qt.rgba(1, 1, 1, 0.04) }
            GradientStop { position: 0.55; color: Qt.rgba(1, 1, 1, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.10) }
        }
    }

    Rectangle {
        anchors.fill: body
        radius: body.radius
        color: Theme.white
        opacity: mouse.containsMouse && button.enabled ? 0.10 : 0.0

        // 悬停高光：跨度仅 0.10 alpha，中断跳变不可见
        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }
    }

    Rectangle {
        anchors.fill: body
        radius: body.radius
        color: Theme.black
        opacity: mouse.pressed ? 0.08 : 0.0

        // 按压底色：跨度仅 0.08 alpha，中断跳变不可见
        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }
    }

    Canvas {
        id: spinner

        anchors.centerIn: parent
        width: 18
        height: 18
        visible: button.loading

        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = Theme.onHero
            ctx.lineWidth = 2
            ctx.lineCap = "round"
            ctx.beginPath()
            ctx.arc(width / 2, height / 2, width / 2 - 2, 0, Math.PI * 1.4)
            ctx.stroke()
        }

        RotationAnimator on rotation {
            from: 0
            to: 360
            duration: 800
            loops: Animation.Infinite
            running: button.loading
        }
    }

    // 小型金菱装饰 + 文字；loading 时只留指示器
    Item {
        id: labelRow

        anchors.centerIn: parent
        width: labelText.implicitWidth + 14
        height: labelText.implicitHeight
        visible: !button.loading

        Rectangle {
            id: labelDiamond

            width: 6
            height: 6
            radius: 1
            rotation: 45
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.goldBright
        }

        Text {
            id: labelText

            anchors.left: labelDiamond.right
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: button.text
            color: Theme.onHero
            font.family: Theme.fontFamily
            font.pixelSize: 15
            font.weight: Theme.weightDemiBold
            font.letterSpacing: 1.2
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
