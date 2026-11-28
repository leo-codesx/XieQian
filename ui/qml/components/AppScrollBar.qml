import QtQuick
import QtQuick.Controls

import ".."

/*!
    全局滚动条样式（悬浮细条）。
    - 视觉宽度 4px、圆角、浅灰半透明；
    - 鼠标悬停 / 拖动时加深并保持可见；
    - 停止滚动后自动淡出，不遮挡内容。

    用法（Flickable / ListView / ScrollView）：
        ScrollBar.vertical: AppScrollBar {}
*/
ScrollBar {
    id: control

    readonly property bool vertical: orientation === Qt.Vertical

    implicitWidth: vertical ? 4 : 40
    implicitHeight: vertical ? 40 : 4
    padding: 0
    policy: ScrollBar.AsNeeded
    minimumSize: 0.06

    contentItem: Rectangle {
        implicitWidth: control.vertical ? 4 : 40
        implicitHeight: control.vertical ? 40 : 4
        radius: Math.min(width, height) / 2
        color: Theme.withAlpha(Theme.textTertiary,
                              control.pressed ? 0.85 : (control.hovered ? 0.65 : 0.45))
        opacity: control.pressed || control.hovered || control.active ? 1.0 : 0.0
        visible: control.size < 1.0

        Behavior on opacity {
            NumberAnimation {
                duration: 220
                easing.type: Easing.OutCubic
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: 140
                easing.type: Easing.OutCubic
            }
        }
    }

    background: Item {}
}
