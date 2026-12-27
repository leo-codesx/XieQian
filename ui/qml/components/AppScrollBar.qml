import QtQuick
import QtQuick.Controls

import ".."

/*!
    全局滚动条样式（悬浮细条 · 墨玉金签版）。
    - 视觉宽度 4px、圆角、鎏金半透明；
    - 鼠标悬停 / 拖动时加深并保持可见；
    - 停止滚动后自动淡出，不遮挡内容。

    用法（Flickable / ListView / ScrollView）：
        ScrollBar.vertical: AppScrollBar {}
*/
ScrollBar {
    id: control

    // 注意：Qt 6.8 的 ScrollBar 已自带 FINAL 只读属性 vertical，
    // 不能再声明同名属性，否则会报 “Cannot override FINAL property”。
    // 这里直接使用内置的 vertical（orientation === Qt.Vertical 时为 true）。
    implicitWidth: vertical ? 4 : 40
    implicitHeight: vertical ? 40 : 4
    padding: 0
    policy: ScrollBar.AsNeeded
    minimumSize: 0.06

    contentItem: Rectangle {
        implicitWidth: control.vertical ? 4 : 40
        implicitHeight: control.vertical ? 40 : 4
        radius: Math.min(width, height) / 2
        color: Theme.withAlpha(Theme.gold,
                              control.pressed ? 0.95 : (control.hovered ? 0.80 : 0.52))
        opacity: control.pressed || control.hovered || control.active ? 1.0 : 0.0
        visible: control.size < 1.0

        Behavior on opacity {
            NumberAnimation {
                duration: 200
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
