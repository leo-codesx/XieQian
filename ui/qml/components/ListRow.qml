import QtQuick

import ".."

/*!
    分组卡片内的一行。
    顶部发丝分割线左缩 Theme.separatorInset、右贴边，首行不画；pressable 时提供整行点击与按压底色。
*/
Item {
    id: root

    property bool first: false
    property bool showSeparator: true
    property bool pressable: false
    // 整行不可点击、但需要在悬停时给一点背景反馈时置 true（如名单页行）
    property bool hoverable: false

    signal clicked()

    width: parent ? parent.width : 0
    implicitHeight: Theme.rowHeight
    default property alias contentData: body.data

    // HoverHandler 只做悬停跟踪，不拦截点击，因此可安全用于带开关/删除按钮的名单行
    HoverHandler {
        id: rowHover

        enabled: root.pressable || root.hoverable
    }

    // hover / 按压底色：悬停用浅表面色，按下再加深一档
    Rectangle {
        anchors.fill: parent
        color: (root.pressable && pressArea.pressed) ? Theme.surfacePressed : Theme.surfaceHover
        opacity: (root.pressable || root.hoverable) && (rowHover.hovered || pressArea.pressed)
                 ? 1.0 : 0.0

        Behavior on color {
            ColorAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }
    }

    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.separatorInset
        height: root.first || !root.showSeparator ? 0 : 1
        color: Theme.separator
    }

    MouseArea {
        id: pressArea

        anchors.fill: parent
        enabled: root.pressable
        hoverEnabled: root.pressable
        cursorShape: root.pressable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }

    Item {
        id: body

        anchors.fill: parent
    }
}
