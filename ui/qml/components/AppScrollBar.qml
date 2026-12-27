import QtQuick
import QtQuick.Controls

import ".."

/*!
    全局滚动条样式 · V1.3.0（悬浮细条 · 浅色 iOS）。
    - 视觉宽度 5px、圆角；默认青玉半透明，悬停/拖动时加深并转鎏金；
    - 停止滚动后自动淡出，不遮挡内容；行为与旧版完全一致。

    用法（Flickable / ListView / ScrollView）：
        ScrollBar.vertical: AppScrollBar {}
*/
ScrollBar {
    id: control

    // 注意：Qt 6.8 的 ScrollBar 已自带 FINAL 只读属性 vertical，
    // 不能再声明同名属性，否则会报 “Cannot override FINAL property”。
    // 这里直接使用内置的 vertical（orientation === Qt.Vertical 时为 true）。
    implicitWidth: vertical ? 5 : 40
    implicitHeight: vertical ? 40 : 5
    padding: 0
    policy: ScrollBar.AsNeeded
    minimumSize: 0.06

    contentItem: Rectangle {
        implicitWidth: control.vertical ? 5 : 40
        implicitHeight: control.vertical ? 40 : 5
        radius: Math.min(width, height) / 2
        color: control.pressed
               ? Theme.withAlpha(Theme.gold, 0.95)
               : (control.hovered
                  ? Theme.withAlpha(Theme.primary, 0.82)
                  : Theme.withAlpha(Theme.primary, 0.50))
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
