import QtQuick

import ".."

/*!
    主按钮 · V1.3.0（浅色 iOS / Liquid Glass）。
    青玉渐变 + 顶部玻璃高光 + 柔金细边 + 青玉柔影；按压/悬停用 SpringValue 弹簧（0.955 ↔ 1.015，可中断保速）。
    保留 text / loading / clicked 与 208×Theme.buttonHeight 默认尺寸；loading 时禁用并显示旋转指示器。
*/
Item {
    id: button

    property string text: "保存并生成"
    property bool loading: false
    // 默认跟随全局「动效」开关；外部也可显式覆盖
    readonly property bool motionReduced: (typeof backendBridge !== "undefined" && backendBridge)
                                         ? backendBridge.motionEnabled === false : false
    property bool reduceMotion: motionReduced

    signal clicked()

    width: 208
    height: Theme.buttonHeight
    enabled: !loading
    opacity: enabled ? 1.0 : 0.45

    // 禁用/loading 的整体变暗（1.0 ↔ 0.45）保留 NumberAnimation：跨度大，
    // 请求快速失败会让 loading 中断，Animator 只在结束时写属性会造成可见跳变
    Behavior on opacity {
        NumberAnimation {
            duration: Theme.durationNormal
            easing.type: Easing.OutCubic
        }
    }

    SpringValue {
        id: pressSpring

        target: mouse.pressed && button.enabled
                ? 0.955
                : (mouse.containsMouse && button.enabled ? 1.015 : 1.0)
        response: Theme.springResponseButton
        dampingFraction: Theme.springDampingButton
        reduceMotion: button.reduceMotion
    }

    scale: pressSpring.value

    // 青玉柔影：让按钮轻浮在浅色画布上（静态层，不做模糊）
    Rectangle {
        anchors.fill: body
        anchors.topMargin: 4
        anchors.bottomMargin: -4
        anchors.leftMargin: 2
        anchors.rightMargin: 2
        radius: body.radius + 1
        color: Theme.withAlpha(Theme.primaryPressed, 0.26)
        visible: button.enabled
        z: -2
    }

    // 外圈金晕：悬停时亮一档，1px 描边即可有微光感
    Rectangle {
        anchors.fill: body
        anchors.margins: -3
        radius: Theme.radiusButton + 3
        color: Theme.transparent
        border.width: 1
        border.color: Theme.withAlpha(Theme.goldBright, 0.50)
        opacity: mouse.containsMouse && button.enabled ? 1.0 : 0.32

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
        border.color: Theme.withAlpha(Theme.goldBright, 0.58)
    }

    // 顶部玻璃高光：一次线性渐变，不新增合成层
    Rectangle {
        anchors.fill: body
        radius: body.radius
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.30) }
            GradientStop { position: 0.40; color: Qt.rgba(1, 1, 1, 0.06) }
            GradientStop { position: 0.56; color: Qt.rgba(1, 1, 1, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.12) }
        }
    }

    // 顶部 1px 高光边
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: body.radius * 0.72
        anchors.rightMargin: body.radius * 0.72
        anchors.topMargin: 1
        height: 1
        color: Theme.withAlpha(Theme.white, 0.38)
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
            running: button.loading && !button.reduceMotion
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

    // 首帧直接落在静止态，避免 Loader 首次实例化时按钮从 scale 0 弹大
    Component.onCompleted: pressSpring.snap()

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
