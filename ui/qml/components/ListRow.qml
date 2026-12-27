import QtQuick

import ".."

/*!
    分组卡片内的一行 · V1.3.0（浅色 iOS 列表行）。
    - 顶部发丝分割线左缩 Theme.separatorInset、右贴边，首行不画
    - pressable 时提供整行点击与按压底色；hoverable 只给悬停反馈
    - selected：淡青玉圆角底 + 左侧金线指示（圆角底左右内收，iOS 列表选中观感）
    - 保留 first / showSeparator / pressable / hoverable / selected / clicked() / contentData
*/
Item {
    id: root

    property bool first: false
    property bool showSeparator: true
    property bool pressable: false
    // 整行不可点击、但需要在悬停时给一点背景反馈时置 true（如名单页行）
    property bool hoverable: false
    // 选中态（淡青玉底 + 左侧金线）
    property bool selected: false

    signal clicked()

    width: parent ? parent.width : 0
    implicitHeight: Theme.rowHeight
    default property alias contentData: body.data

    // HoverHandler 只做悬停跟踪，不拦截点击，因此可安全用于带开关/删除按钮的名单行
    HoverHandler {
        id: rowHover

        enabled: root.pressable || root.hoverable || root.selected
    }

    // 悬停 / 按压 / 选中底色：左右内收的圆角底，贴合白卡
    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        anchors.topMargin: 2
        anchors.bottomMargin: 2
        radius: 14
        color: root.selected
               ? Theme.withAlpha(Theme.primarySoft, 0.82)
               : ((root.pressable && pressArea.pressed) ? Theme.surfacePressed : Theme.surfaceHover)
        opacity: root.selected
                 ? 1.0
                 : (((root.pressable || root.hoverable) && (rowHover.hovered || pressArea.pressed)) ? 1.0 : 0.0)

        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }
    }

    // 选中态左侧金线
    Rectangle {
        width: 3
        height: Math.max(12, parent.height - 20)
        radius: 1.5
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.gold
        opacity: root.selected ? 0.95 : 0.0

        Behavior on opacity {
            OpacityAnimator {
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
        color: Theme.divider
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
