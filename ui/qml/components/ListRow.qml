import QtQuick

import ".."

/*!
    分组卡片内的一行（墨玉金签）。
    - 顶部发丝分割线左缩 Theme.separatorInset、右贴边，首行不画
    - pressable 时提供整行点击与按压底色；hoverable 只给悬停反馈
    - V1.2.8 新增可选 selected：淡青玉底 + 左侧金线指示（默认 false，不影响旧调用）
*/
Item {
    id: root

    property bool first: false
    property bool showSeparator: true
    property bool pressable: false
    // 整行不可点击、但需要在悬停时给一点背景反馈时置 true（如名单页行）
    property bool hoverable: false
    // V1.2.8 新增：选中态（淡青玉底 + 左侧金线）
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

    // 悬停 / 按压 / 选中底色：暖白纸面、按下再深一档、选中为淡青玉
    Rectangle {
        anchors.fill: parent
        color: root.selected
               ? Theme.withAlpha(Theme.primarySoft, 0.72)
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
        height: Math.max(12, parent.height - 18)
        radius: 1.5
        anchors.left: parent.left
        anchors.leftMargin: 7
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.gold
        opacity: root.selected ? 1.0 : 0.0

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
