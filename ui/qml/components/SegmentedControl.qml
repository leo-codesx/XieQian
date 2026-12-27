import QtQuick

import ".."

/*!
    iOS 分段控件 · V1.3.0。
    - options: 字符串数组（也兼容 { text/label: "..." } 对象）；currentIndex；signal selected(int)
    - 浅色玻璃轨道 + 白色选中胶囊（柔影 + 顶部高光），胶囊位置/宽度由 SpringValue 弹簧驱动
    - compact 为紧凑高度（30px），默认 36px；宽度默认按文案估算（implicitWidth），也可显式 width 等分
    - 点击会立即把 currentIndex 设为新值并发出 selected(index)；
      若外部把 currentIndex 绑定到后端属性，请同步数据源（或改用 Connections 回写），避免绑定被内部赋值替换。
*/
Item {
    id: root

    property var options: []
    property int currentIndex: 0
    property bool compact: false
    signal selected(int index)

    readonly property int segmentCount: Math.max(1, options ? options.length : 0)
    readonly property int segmentHeight: compact ? 30 : 36
    readonly property real segmentWidth: width / segmentCount

    // 首次创建时直接落位，不播放入场滑动；之后切换才走弹簧
    property bool ready: false

    function optionText(item) {
        if (item === undefined || item === null)
            return ""
        if (typeof item === "object")
            return String(item.text !== undefined ? item.text : (item.label !== undefined ? item.label : ""))
        return String(item)
    }

    function measure(text) {
        var units = 0
        for (var i = 0; i < text.length; ++i)
            units += text.charCodeAt(i) > 0x2e80 ? 1.0 : 0.62
        return units * (compact ? 12 : 13)
    }

    implicitWidth: {
        var count = segmentCount
        var widest = compact ? 48 : 56
        for (var i = 0; i < count; ++i)
            widest = Math.max(widest, measure(optionText(options ? options[i] : "")) + (compact ? 26 : 34))
        return count * Math.round(widest)
    }
    implicitHeight: segmentHeight
    width: implicitWidth
    height: segmentHeight
    opacity: enabled ? 1.0 : 0.5

    function select(index) {
        if (index < 0 || index >= root.segmentCount)
            return
        if (root.currentIndex === index)
            return
        root.currentIndex = index
        root.selected(index)
    }

    // 轨道：浅暖灰玻璃底 + 细边 + 内凹顶部柔影
    Rectangle {
        id: track

        anchors.fill: parent
        radius: height / 2
        color: Theme.withAlpha(Theme.fill, 0.92)
        border.width: 1
        border.color: Theme.withAlpha(Theme.border, 0.85)

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Qt.rgba(20, 26, 24, 0.075) }
                GradientStop { position: 0.30; color: Qt.rgba(20, 26, 24, 0.015) }
                GradientStop { position: 0.55; color: Qt.rgba(255, 255, 255, 0.0) }
                GradientStop { position: 0.72; color: Qt.rgba(255, 255, 255, 0.35) }
                GradientStop { position: 1.0; color: Qt.rgba(255, 255, 255, 0.0) }
            }
        }
    }

    // 选中胶囊：位置/宽度走弹簧，可中途重定向
    SpringValue {
        id: thumbX

        target: 3 + root.currentIndex * root.segmentWidth
        response: Theme.springResponseDefault
        dampingFraction: Theme.springDampingDefault
        enabled: root.ready
    }

    SpringValue {
        id: thumbWidth

        target: Math.max(0, root.segmentWidth - 6)
        response: Theme.springResponseDefault
        dampingFraction: Theme.springDampingDefault
        enabled: root.ready
    }

    Item {
        id: thumbHost

        x: thumbX.value
        y: 3
        width: thumbWidth.value
        height: root.height - 6

        // 柔影两层
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 2
            anchors.bottomMargin: -3
            anchors.leftMargin: 1
            anchors.rightMargin: 1
            radius: height / 2
            color: Theme.withAlpha(Theme.black, 0.10)
        }

        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 1
            anchors.bottomMargin: -1
            radius: height / 2
            color: Theme.withAlpha(Theme.black, 0.05)
        }

        Rectangle {
            id: thumbBody

            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: "#FFFFFF" }
                GradientStop { position: 0.55; color: "#FDFCFA" }
                GradientStop { position: 1.0; color: "#F7F4EF" }
            }
            border.width: 1
            border.color: Theme.withAlpha(Theme.black, 0.06)

            // 顶部细高光
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                height: 1
                color: Theme.withAlpha(Theme.white, 0.9)
            }
        }
    }

    // 各分段标签与点击区
    Repeater {
        model: root.options

        delegate: Item {
            id: segment

            width: root.segmentWidth
            height: root.height
            x: index * root.segmentWidth

            readonly property bool active: root.currentIndex === index
            readonly property string label: root.optionText(modelData)

            // 悬停淡底
            Rectangle {
                anchors.fill: parent
                anchors.margins: 3
                radius: height / 2
                color: Theme.withAlpha(Theme.primary, 0.07)
                opacity: !segment.active && hoverArea.containsMouse ? 1.0 : 0.0

                Behavior on opacity {
                    OpacityAnimator {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                width: Math.min(parent.width - 8, implicitWidth)
                text: segment.label
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                color: segment.active
                       ? Theme.textPrimary
                       : (hoverArea.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                font.family: Theme.fontFamily
                font.pixelSize: root.compact ? 12 : 13
                font.weight: segment.active ? Theme.weightDemiBold : Theme.weightMedium
                font.letterSpacing: 0.2

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }
            }

            MouseArea {
                id: hoverArea

                anchors.fill: parent
                hoverEnabled: true
                enabled: root.enabled
                cursorShape: Qt.PointingHandCursor
                onClicked: root.select(index)
            }
        }
    }

    Component.onCompleted: ready = true
}
