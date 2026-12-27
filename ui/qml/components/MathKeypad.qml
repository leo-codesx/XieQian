import QtQuick
import QtQuick.Layouts

import ".."

/*!
    函数表达式数学键盘。
    只负责往 target（TextArea/TextField）里插入文本与整体退格，不做表达式校验。
    variableKeys 由页面按当前模式给出：直角坐标 x、参数方程 t、隐式方程 x+y。

    视觉对齐「墨玉金签」：暖白纸键、青玉文字、悬停鎏金描边；
    变量键用青玉浅底、常量键（pi / e）用鎏金浅底，便于一眼区分。
*/
Item {
    id: root

    property var target: null
    property var variableKeys: ["x"]
    property bool collapsed: false

    width: parent ? parent.width : 0
    implicitHeight: collapsed ? header.height : header.height + Theme.space2 + body.implicitHeight
    height: implicitHeight

    readonly property var keys: {
        var list = ["sin(", "cos(", "tan(", "ln(", "log(", "abs(", "sqrt("]
        for (var i = 0; i < variableKeys.length; ++i)
            list.push(String(variableKeys[i]))
        list.push("pi")
        list.push("e")
        list.push("7"); list.push("8"); list.push("9")
        list.push("4"); list.push("5"); list.push("6")
        list.push("1"); list.push("2"); list.push("3")
        list.push("0"); list.push("."); list.push(",")
        list.push("+"); list.push("-"); list.push("*")
        list.push("/"); list.push("^"); list.push("(")
        list.push(")"); list.push("=")
        return list
    }

    function isVariableKey(value) {
        return root.variableKeys.indexOf(value) >= 0
    }

    function isConstantKey(value) {
        return value === "pi" || value === "e"
    }

    function insertText(text) {
        if (!target)
            return

        var position = target.cursorPosition
        if (position < 0 || position > target.length)
            position = target.length

        target.insert(position, text)
        target.cursorPosition = position + text.length
        target.forceActiveFocus()
    }

    // 整体退格的单位表：提到属性上，避免每次退格都新建数组
    readonly property var backspaceUnits: ["sin(", "cos(", "tan(", "ln(", "log(", "abs(", "sqrt(", "pi"]

    // 函数名与常量整体删除，其余字符逐个删除
    function backspace() {
        if (!target)
            return

        var position = target.cursorPosition
        if (position <= 0)
            return

        var content = String(target.text)
        var units = root.backspaceUnits
        var start = position - 1

        for (var i = 0; i < units.length; ++i) {
            var unit = units[i]
            if (position >= unit.length
                    && content.substring(position - unit.length, position) === unit) {
                start = position - unit.length
                break
            }
        }

        // e 作为常量整体删除，但只在它独立出现时（避免切掉变量名或数字的一部分）
        if (start === position - 1 && content.charAt(position - 1) === "e") {
            var previous = position >= 2 ? content.charAt(position - 2) : ""
            if (!/[A-Za-z0-9_.]/.test(previous))
                start = position - 1
        }

        target.remove(start, position)
        target.cursorPosition = start
    }

    function handleKey(key) {
        if (key === "\u232b")
            backspace()
        else
            insertText(key)
    }

    // ─────────────────────────────────────────────────────────────
    // 标题行：鎏金竖签 + 标题 + 收起/展开
    // ─────────────────────────────────────────────────────────────
    Item {
        id: header

        width: root.width
        height: 26

        Rectangle {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: 13
            radius: 1.5
            color: Theme.gold
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: "数学键盘"
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold
            font.letterSpacing: 0.6
        }

        Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.collapsed ? "展开" : "收起"
            color: toggleMouse.containsMouse ? Theme.gold : Theme.primary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold

            Behavior on color {
                ColorAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }

            MouseArea {
                id: toggleMouse
                anchors.fill: parent
                anchors.margins: -6
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.collapsed = !root.collapsed
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 键区：5 列等宽，暖白纸键 + 青玉字；变量/常量/退格分色
    // ─────────────────────────────────────────────────────────────
    GridLayout {
        id: body

        anchors.top: header.bottom
        anchors.topMargin: Theme.space2
        anchors.left: parent.left
        anchors.right: parent.right
        visible: !root.collapsed
        columns: 5
        columnSpacing: 5
        rowSpacing: 5

        Repeater {
            model: root.keys

            delegate: Item {
                id: keyCell

                readonly property bool variable: root.isVariableKey(modelData)
                readonly property bool constant: root.isConstantKey(modelData)
                readonly property bool longLabel: String(modelData).length > 3

                Layout.fillWidth: true
                Layout.preferredHeight: 40
                scale: keyMouse.pressed ? 0.95 : 1.0

                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 11
                    color: keyCell.variable
                           ? (keyMouse.containsMouse ? "#D9ECE5" : Theme.primarySoft)
                           : (keyCell.constant
                              ? (keyMouse.containsMouse ? "#F3E5C9" : Theme.goldSoft)
                              : (keyMouse.containsMouse ? Theme.goldSoft : "#FFFDF8"))
                    border.width: 1
                    border.color: keyMouse.containsMouse
                                  ? Theme.gold
                                  : (keyCell.variable
                                     ? Theme.withAlpha(Theme.primary, 0.28)
                                     : (keyCell.constant
                                        ? Theme.withAlpha(Theme.gold, 0.38)
                                        : Theme.withAlpha(Theme.gold, 0.2)))

                    Behavior on color {
                        ColorAnimation {
                            duration: Theme.durationFast
                            easing.type: Easing.OutCubic
                        }
                    }

                    Behavior on border.color {
                        ColorAnimation {
                            duration: Theme.durationFast
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 11
                    color: Theme.black
                    opacity: keyMouse.pressed ? 0.06 : 0.0
                    visible: opacity > 0.001

                    Behavior on opacity {
                        NumberAnimation {
                            duration: Theme.durationFast
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    text: modelData
                    color: keyMouse.containsMouse ? Theme.primaryPressed : Theme.primary
                    font.family: Theme.fontFamily
                    font.pixelSize: keyCell.longLabel ? 12 : 14
                    font.weight: Font.DemiBold
                }

                MouseArea {
                    id: keyMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.handleKey(modelData)
                }
            }
        }

        Item {
            id: backCell

            Layout.fillWidth: true
            Layout.preferredHeight: 40
            scale: backMouse.pressed ? 0.95 : 1.0

            Behavior on scale {
                NumberAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: 11
                color: backMouse.containsMouse ? Theme.goldSoft : "#FBF6EC"
                border.width: 1
                border.color: backMouse.containsMouse ? Theme.gold : Theme.withAlpha(Theme.gold, 0.3)

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }

                Behavior on border.color {
                    ColorAnimation {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                text: "\u232b"
                color: backMouse.containsMouse ? Theme.primaryPressed : Theme.primary
                font.family: Theme.fontFamily
                font.pixelSize: 15
                font.weight: Font.DemiBold
            }

            MouseArea {
                id: backMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.backspace()
            }
        }
    }
}
