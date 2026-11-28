import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import ".."
import "../components"

/*!
    名单管理页。
    - 只保留头像、姓名（附带学号/分组）、启用开关与删除
    - 姓名按字数插入空格，让纵向列表看起来整齐
*/
Item {
    id: page

    anchors.fill: parent

    property var participants: []
    property string removeTargetId: ""
    property string removeTargetName: ""
    property string statusMessage: ""
    property bool statusFailed: false
    // 文件解析在后台线程进行，期间禁止重复发起
    property bool importBusy: false
    // 与 AddPage 的 "addPage" 区分开：两个页面常驻，requestId 是防止完成信号串台的唯一依据
    readonly property string importRequestId: "roster"

    readonly property int totalCount: backendBridge.rosterCount

    // 列表显示的初始字、补空格姓名与副标题在刷数据时算好一次，
    // delegate 只读现成字段，滚动/复用行时不再反复调用 JS 函数
    function refresh() {
        var source = backendBridge.getParticipantsWithStatus()
        var decorated = []

        for (var i = 0; i < source.length; ++i) {
            var item = source[i]
            decorated.push({
                "index": item.index,
                "id": item.id,
                "name": item.name,
                "enabled": item.enabled,
                "initial": initialOf(item.name),
                "displayName": displayName(item.name),
                "subtitle": subtitleFor(item)
            })
        }

        participants = decorated
    }

    function initialOf(name) {
        if (!name || name.length === 0)
            return "?"
        return name.charAt(0)
    }

    // 两字名中间补全角空格，三字名在姓与名之间补半角空格
    function displayName(name) {
        if (!name || name.length === 0)
            return ""
        if (name.length === 2)
            return name.charAt(0) + "\u3000" + name.charAt(1)
        if (name.length === 3)
            return name.charAt(0) + " " + name.substring(1)
        return name
    }

    function requestRemove(item) {
        removeTargetId = item.id
        removeTargetName = item.name
        removeDialog.open()
    }

    // 直接导入到名单池：支持姓名、学号、班级多列，编码由后端自动识别。
    // 解析在工作线程完成，结果通过 rosterImportFinished 回到主线程入库。
    function importRoster() {
        if (importBusy)
            return

        var path = backendBridge.chooseRosterFilePath()
        if (!path || path.length === 0)
            return

        importBusy = true
        statusFailed = false
        statusMessage = "正在读取文件…"
        statusTimer.stop()
        importWatchdog.restart()
        backendBridge.requestRosterImport(path, page.importRequestId)
    }

    function finishRosterImport(entries, errorText) {
        importWatchdog.stop()
        importBusy = false

        // 空文件 / 损坏文件与解析错误走同一条收尾：提示 + 复位 busy，不会停在「正在读取文件…」
        if (errorText.length > 0 || !entries || entries.length === 0) {
            statusFailed = true
            statusMessage = errorText.length > 0
                            ? "导入失败：" + errorText
                            : "文件为空或格式错误，没有读到名单"
            statusTimer.restart()
            return
        }

        var added = backendBridge.appendEntriesToRoster(entries)
        statusFailed = added === 0
        statusMessage = added > 0 ? "已导入 " + added + " 人（含学号与班级）"
                                  : "名单里已经有这些人了"
        statusTimer.restart()
    }

    function subtitleFor(item) {
        var parts = []
        if (item.studentId && item.studentId.length > 0)
            parts.push("学号 " + item.studentId)
        if (item.group && item.group.length > 0)
            parts.push("班级 " + item.group)
        return parts.length > 0 ? parts.join(" · ") : "未填写学号与班级"
    }

    Component.onCompleted: refresh()

    Connections {
        target: backendBridge

        function onRosterUpdated() {
            page.refresh()
        }

        function onHistoryUpdated() {
            page.refresh()
        }

        function onRosterImportFinished(requestId, entries, errorText) {
            if (requestId === page.importRequestId)
                page.finishRosterImport(entries, String(errorText))
        }
    }

    // 兜底看门狗：正常路径后端必定发完成信号；万一工作线程卡住，也不能让按钮永远停在「读取中…」
    Timer {
        id: importWatchdog
        interval: 15000
        repeat: false
        onTriggered: {
            if (!page.importBusy)
                return
            page.importBusy = false
            page.statusFailed = true
            page.statusMessage = "读取超时，文件可能损坏或过大，请重试"
            statusTimer.restart()
        }
    }

    // 每次进入页面重新取一次，避免后台改动后看到旧数据
    onVisibleChanged: {
        if (visible)
            refresh()
    }

    Item {
        id: pageContent
        anchors.fill: parent
        anchors.margins: Theme.pagePadding

        // ─────────────────────────────────────────────────────────
        // iOS 大标题
        // ─────────────────────────────────────────────────────────
        Item {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 76

            PageHeader {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                horizontalPadding: 0
                topPadding: 0
                bottomPadding: 0
                title: "名单"
                subtitle: "左侧开关决定谁参与这一轮"
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                RosterButton {
                    width: 104
                    height: 32
                    text: page.importBusy ? "读取中…" : "导入名单"
                    primary: true
                    enabled: !page.importBusy
                    onClicked: page.importRoster()
                }

                Rectangle {
                    height: 32
                    width: countRow.implicitWidth + 22
                    radius: 16
                    color: Theme.surface
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.maskBase, 0.05)

                    RowLayout {
                        id: countRow
                        anchors.centerIn: parent
                        spacing: 7

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 7
                            Layout.preferredHeight: 7
                            radius: 3.5
                            color: page.totalCount > 0 ? Theme.success : Theme.textTertiary
                        }

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            text: page.totalCount + " 人"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 名单列表
        // ─────────────────────────────────────────────────────────
        GroupedList {
            id: listCard

            x: listView.x
            y: listView.y
            width: listView.width
            height: listView.count === 0 ? 0 : Math.min(listView.height, listView.contentHeight)
        }

        ListView {
            id: listView

            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true
            spacing: 0
            cacheBuffer: 2000
            boundsBehavior: Flickable.StopAtBounds
            // delegate 全部字段都来自 model，无 index 残留状态，可安全复用行对象
            reuseItems: true
            model: page.participants

            ScrollBar.vertical: AppScrollBar {
                policy: ScrollBar.AsNeeded
            }

            delegate: ListRow {
                id: card

                height: 72
                first: index === 0
                // 整行有开关/删除按钮，不整行点击，但悬停给一层浅色反馈
                hoverable: true
                opacity: modelData.enabled ? 1.0 : 0.55

                Behavior on opacity {
                    NumberAnimation {
                        duration: Theme.durationNormal
                        easing.type: Easing.OutCubic
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 14

                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 42
                        Layout.preferredHeight: 42
                        radius: 21
                        color: Theme.primarySoft

                        Text {
                            anchors.centerIn: parent
                            text: modelData.initial
                            color: Theme.primary
                            font.family: Theme.fontFamily
                            font.pixelSize: 17
                            font.weight: Font.Bold
                        }
                    }

                    Column {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 4

                        Text {
                            width: parent.width
                            text: modelData.displayName
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: modelData.subtitle
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            elide: Text.ElideRight
                        }
                    }

                    IosSwitch {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 46
                        Layout.preferredHeight: 28
                        checked: modelData.enabled
                        onToggled: function(value) {
                            if (value !== modelData.enabled)
                                backendBridge.toggleParticipantStatus(modelData.index)
                        }
                    }

                    // 移除该成员：点击后需要确认，避免误触
                    Item {
                        id: removeAction

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32

                        Rectangle {
                            anchors.fill: parent
                            radius: 9
                            color: removeMouse.containsMouse
                                   ? Theme.dangerSoft
                                   : Theme.transparent

                            Behavior on color {
                                ColorAnimation {
                                    duration: Theme.durationFast
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }

                        Canvas {
                            id: removeIcon

                            width: 14
                            height: 14
                            anchors.centerIn: parent
                            opacity: removeMouse.containsMouse ? 1.0 : 0.6

                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            Component.onCompleted: requestPaint()

                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.strokeStyle = removeMouse.containsMouse
                                                 ? String(Theme.danger)
                                                 : String(Theme.textSecondary)
                                ctx.lineWidth = 1.5
                                ctx.lineCap = "round"
                                ctx.beginPath()
                                ctx.moveTo(2.5, 2.5)
                                ctx.lineTo(11.5, 11.5)
                                ctx.moveTo(11.5, 2.5)
                                ctx.lineTo(2.5, 11.5)
                                ctx.stroke()
                            }
                        }

                        MouseArea {
                            id: removeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: removeIcon.requestPaint()
                            onClicked: page.requestRemove(modelData)
                        }
                    }
                }
            }

            // 空状态
            Item {
                anchors.centerIn: parent
                width: Math.min(360, listView.width - 40)
                height: 150
                visible: listView.count === 0

                Column {
                    width: parent.width
                    anchors.centerIn: parent
                    spacing: 12

                    Item {
                        width: parent.width
                        height: 64

                        Rectangle {
                            width: 64
                            height: 64
                            radius: 32
                            anchors.centerIn: parent
                            color: Theme.primarySoft

                            Text {
                                anchors.centerIn: parent
                                text: "名"
                                color: Theme.primary
                                font.family: Theme.fontFamily
                                font.pixelSize: 24
                                font.weight: Font.Bold
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        text: "还没有任何人"
                        horizontalAlignment: Text.AlignHCenter
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }

                    Text {
                        width: parent.width
                        text: "去添加页导入一份数据，就能开始抽了"
                        horizontalAlignment: Text.AlignHCenter
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 移除成员确认
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: removeDialog

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 380
        padding: 24

        background: Rectangle {
            radius: Theme.radiusCard
            color: Theme.surface
            border.width: 1
            border.color: Theme.hairline
        }

        contentItem: Column {
            width: 380 - 48
            spacing: 14

            Text {
                width: parent.width
                text: "把「" + page.removeTargetName + "」移出名单？"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontH2
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                text: "移出后不再参与抽签，抽过的记录还会留着。"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                wrapMode: Text.WordWrap
            }

            Item {
                width: parent.width
                height: 40

                Row {
                    anchors.right: parent.right
                    height: parent.height
                    spacing: 10

                    RosterButton {
                        width: 92
                        height: 40
                        text: "取消"
                        onClicked: removeDialog.reject()
                    }

                    RosterButton {
                        width: 100
                        height: 40
                        text: "移除"
                        primary: true
                        onClicked: removeDialog.accept()
                    }
                }
            }
        }

        onAccepted: backendBridge.removeParticipant(page.removeTargetId)
    }

    // 导入结果提示（成功/失败都由真实返回值决定）
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 26
        width: Math.min(parent.width - 48, statusLabel.implicitWidth + 36)
        height: 38
        radius: 19
        color: page.statusFailed ? Theme.danger : Theme.withAlpha(Theme.maskBase, 0.90)
        visible: page.statusMessage.length > 0
        z: 60

        Text {
            id: statusLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, page.width - 72)
            text: page.statusMessage
            color: Theme.white
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold
        }
    }

    Timer {
        id: statusTimer
        interval: 2800
        repeat: false
        onTriggered: page.statusMessage = ""
    }

    // ─────────────────────────────────────────────────────────────
    // 通用按钮
    // ─────────────────────────────────────────────────────────────
    component RosterButton: Item {
        id: button

        property string text: ""
        property bool primary: false
        signal clicked()

        implicitWidth: 130
        implicitHeight: 44
        width: 130
        height: 44
        enabled: true
        opacity: enabled ? 1.0 : 0.45
        scale: mouse.pressed && enabled ? 0.96 : 1.0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Behavior on scale {
            NumberAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusButton
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0.0
                    color: button.primary ? Theme.primary : Theme.surface
                }
                GradientStop {
                    position: 1.0
                    color: button.primary ? Theme.primaryEnd : Theme.surface
                }
            }
            border.width: button.primary ? 0 : 1
            border.color: Theme.separator
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusButton
            color: button.primary ? Theme.white : Theme.primarySoft
            opacity: mouse.containsMouse && button.enabled
                     ? (button.primary ? 0.10 : 0.55)
                     : 0.0

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: button.text
            color: button.primary ? Theme.white : Theme.primary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold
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
}
