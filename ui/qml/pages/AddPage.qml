import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import ".."
import "../components"

/*!
    新建转盘页 · V1.3.0（沿用 V1.2.8 功能与「墨玉金签」导入区；随新 Theme token 浅色适配）。
    - 顶部深墨导入区：CSV / TXT 名单导入（后台线程解析 + watchdog + requestId 防串台）
    - 名称与选项配置：2–200 个选项，可增删，重复 / 为空即时校验
    - 「保存并生成」后进入成功预览，可一键前往抽奖；导入的名字可再询问加入名单
*/
Item {
    id: page

    anchors.fill: parent

    property bool generated: false
    property string createdName: ""
    property var createdOptions: []
    property string errorMessage: ""

    // 文件解析在后台线程进行，期间禁止重复发起并给出状态提示
    property bool importBusy: false
    // 本次导入使用的 requestId：与 RosterPage 的 "roster" 区分开，避免完成信号串台
    readonly property string importRequestId: "addPage"
    property string importMessage: ""
    property bool importFailed: false
    // 本次导入得到的完整条目（姓名/学号/班级），保存后可一并写入名单池
    property var importedEntries: []

    readonly property int maxOptions: 200
    readonly property int minOptions: 2

    // 持久化 / 商业化接入点：C++ 侧可连接此信号保存自定义转盘
    signal wheelCreated(string name, var options)

    function optionValue(index) {
        if (index < 0 || index >= optionModel.count)
            return ""
        return String(optionModel.get(index).text)
    }

    // 选项占位示例上提到页面级只读常量：delegate 每次求值不再重新创建数组
    readonly property var sampleOptions: ["奶茶", "火锅", "烧烤", "日料", "麻辣烫", "炸鸡", "沙拉", "面条"]

    function sampleFor(index) {
        return sampleOptions[index % sampleOptions.length]
    }

    function addOption() {
        if (optionModel.count >= page.maxOptions) {
            page.errorMessage = "最多支持 " + page.maxOptions + " 个选项"
            return
        }

        optionModel.append({ "text": "" })
        page.errorMessage = ""

        Qt.callLater(function() {
            var item = optionRepeater.itemAt(optionModel.count - 1)
            if (item && item.field) {
                item.field.forceActiveFocus()
                var pos = item.mapToItem(formFlick.contentItem, 0, 0)
                var maxY = Math.max(0, formFlick.contentHeight - formFlick.height)
                formFlick.contentY = Math.max(0, Math.min(maxY, pos.y + item.height + 24
                                                         - formFlick.height))
            }
        })
    }

    function removeOption(index) {
        if (optionModel.count <= page.minOptions)
            return

        optionModel.remove(index)
        page.errorMessage = ""
    }

    function resetForm() {
        page.generated = false
        page.createdName = ""
        page.createdOptions = []
        page.errorMessage = ""
        page.importedEntries = []
        page.importMessage = ""
        page.importFailed = false
        nameField.text = ""
        optionModel.clear()
        optionModel.append({ "text": "" })
        optionModel.append({ "text": "" })

        Qt.callLater(function() {
            nameField.forceActiveFocus()
        })
    }

    // 把导入的名字填进选项：先补空白行，再追加新行，已存在的名字不重复添加
    function appendNamesToOptions(names) {
        if (names === undefined || names === null)
            return 0

        var known = []
        for (var i = 0; i < optionModel.count; ++i) {
            var value = optionValue(i).trim()
            if (value.length > 0)
                known.push(value)
        }

        var added = 0
        for (var j = 0; j < names.length; ++j) {
            var name = String(names[j]).trim()
            if (name.length === 0 || known.indexOf(name) >= 0)
                continue
            if (optionModel.count >= page.maxOptions)
                break

            // 先填掉空白选项，再追加新行，避免留下一堆空输入框
            var filled = false
            for (var k = 0; k < optionModel.count; ++k) {
                if (optionValue(k).trim().length === 0) {
                    optionModel.setProperty(k, "text", name)
                    filled = true
                    break
                }
            }
            if (!filled)
                optionModel.append({ "text": name })

            known.push(name)
            added += 1
        }

        return added
    }

    function saveWheel() {
        var name = nameField.text.trim()
        if (name.length === 0) {
            page.errorMessage = "先给转盘起个名字吧，例如「今天吃什么」"
            nameShake.restart()
            nameField.forceActiveFocus()
            return
        }

        var options = []
        for (var i = 0; i < optionModel.count; ++i) {
            var value = optionValue(i).trim()
            if (value.length === 0)
                continue

            if (options.indexOf(value) !== -1) {
                page.errorMessage = "「" + value + "」重复了，换一个吧"
                return
            }

            options.push(value)
        }

        if (options.length < page.minOptions) {
            page.errorMessage = "至少添加 " + page.minOptions + " 个选项，转盘才转得起来"
            return
        }

        page.createdName = name
        page.createdOptions = options
        page.errorMessage = ""
        // 先归零再显示，避免二次保存时首帧闪出上一次的 1.0 透明度
        successLayer.opacity = 0.0
        page.generated = true
        page.wheelCreated(name, options)
        successReveal.restart()

        if (page.importedEntries.length > 0)
            rosterDialog.open()
    }

    function goDraw() {
        if (Window.window && typeof Window.window.navigate === "function")
            Window.window.navigate(0)
    }

    function importRosterFile() {
        if (importBusy)
            return

        var path = backendBridge.chooseRosterFilePath()
        if (!path || path.length === 0)
            return

        importBusy = true
        importFailed = false
        importMessage = "正在读取文件…"
        importWatchdog.restart()
        backendBridge.requestRosterImport(path, page.importRequestId)
    }

    function completeRosterImport(entries, errorText) {
        importWatchdog.stop()
        importBusy = false

        // 损坏 / 空文件与解析错误走同一条收尾：提示 + 复位 busy，绝不留在加载态
        if (errorText.length > 0 || !entries || entries.length === 0) {
            importFailed = true
            importMessage = errorText.length > 0
                            ? "导入失败：" + errorText
                            : "文件为空或格式错误，没有读到名字"
            return
        }

        var names = []
        var merged = importedEntries.slice()
        for (var i = 0; i < entries.length; ++i) {
            names.push(String(entries[i].name))

            var duplicate = false
            for (var j = 0; j < merged.length; ++j) {
                if (String(merged[j].name) === String(entries[i].name)
                        && String(merged[j].studentId) === String(entries[i].studentId)) {
                    duplicate = true
                    break
                }
            }
            if (!duplicate)
                merged.push(entries[i])
        }

        var added = appendNamesToOptions(names)
        importedEntries = merged
        importFailed = false
        importMessage = added > 0
                        ? "已导入 " + added + " 个名字到选项，保存后可选择加入名单"
                        : "导入的名字已经在选项里了"
    }

    onVisibleChanged: {
        if (visible && !generated) {
            Qt.callLater(function() {
                nameField.forceActiveFocus()
            })
        }
    }

    Connections {
        target: backendBridge

        function onRosterImportFinished(requestId, entries, errorText) {
            if (requestId === page.importRequestId)
                page.completeRosterImport(entries, String(errorText))
        }
    }

    // 兜底看门狗：正常路径信号必定回来；万一工作线程异常没发信号，也不能一直卡在「正在读取文件…」
    Timer {
        id: importWatchdog
        interval: 15000
        repeat: false
        onTriggered: {
            if (!page.importBusy)
                return
            page.importBusy = false
            page.importFailed = true
            page.importMessage = "读取超时，文件可能损坏或过大，请换一份 CSV / TXT 重试"
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 页面骨架
    // ─────────────────────────────────────────────────────────────
    Item {
        id: pageContent
        anchors.fill: parent
        anchors.margins: Theme.pagePadding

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
                title: "添加"
                subtitle: "给课堂、聚会或选择困难时刻，做一只专属签盘"
            }

            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 30
                width: offlineTagLabel.implicitWidth + 34
                radius: 15
                color: Theme.surface
                border.width: 1
                border.color: Theme.hairline

                Rectangle {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: 6
                    height: 6
                    radius: 3
                    color: Theme.gold
                }

                Text {
                    id: offlineTagLabel
                    anchors.left: parent.left
                    anchors.leftMargin: 24
                    anchors.verticalCenter: parent.verticalCenter
                    text: "离线可用 · 本地保存"
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontMicro
                    font.weight: Font.DemiBold
                }
            }
        }

        Rectangle {
            id: card
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            radius: 22
            color: Theme.surface
            border.width: 1
            border.color: Theme.hairline
            clip: true

            // ── 表单态 ──
            Item {
                id: formLayer
                anchors.fill: parent
                visible: !page.generated

                Flickable {
                    id: formFlick
                    anchors.top: parent.top
                    anchors.topMargin: 20
                    anchors.left: parent.left
                    anchors.leftMargin: 26
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    anchors.bottom: actionBar.top
                    anchors.bottomMargin: 12
                    contentWidth: width
                    contentHeight: formColumn.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: AppScrollBar {
                        policy: ScrollBar.AsNeeded
                    }

                    Column {
                        id: formColumn
                        // 内容列再收窄一点，删除按钮与右侧滚动条之间留出空隙
                        width: Math.max(0, formFlick.width - 10)
                        spacing: 0

                        // ── STEP 01：名单导入（深墨 hero） ──
                        Rectangle {
                            id: importPanel
                            width: parent.width
                            height: importContent.implicitHeight + 30
                            radius: 18
                            gradient: Theme.heroGradient
                            border.width: 1
                            border.color: Theme.withAlpha(Theme.gold, 0.42)
                            clip: true

                            Canvas {
                                id: importDecor
                                anchors.fill: parent
                                onWidthChanged: requestPaint()
                                onHeightChanged: requestPaint()
                                Component.onCompleted: requestPaint()

                                onPaint: {
                                    if (width <= 0 || height <= 0)
                                        return
                                    var ctx = getContext("2d")
                                    ctx.clearRect(0, 0, width, height)

                                    ctx.save()
                                    ctx.translate(width - 22, 6)
                                    for (var ring = 0; ring < 3; ++ring) {
                                        ctx.beginPath()
                                        ctx.arc(0, 0, 84 + ring * 34, 0, Math.PI * 2)
                                        ctx.lineWidth = 1
                                        ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.14)"
                                                                     : "rgba(231,189,121,0.06)"
                                        ctx.stroke()
                                    }
                                    ctx.restore()

                                    ctx.save()
                                    ctx.translate(0, height)
                                    for (var arc = 0; arc < 2; ++arc) {
                                        ctx.beginPath()
                                        ctx.arc(0, 0, 70 + arc * 32, Math.PI * 1.25, Math.PI * 1.82)
                                        ctx.lineWidth = 1
                                        ctx.strokeStyle = "rgba(47,145,124,0.16)"
                                        ctx.stroke()
                                    }
                                    ctx.restore()
                                }
                            }

                            RowLayout {
                                id: importContent
                                x: 18
                                y: 15
                                width: parent.width - 36
                                spacing: 10

                                Row {
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 8

                                    Rectangle {
                                        height: 20
                                        width: stepOneLabel.implicitWidth + 16
                                        radius: 10
                                        color: Theme.withAlpha(Theme.goldBright, 0.14)
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.goldBright, 0.5)
                                        anchors.verticalCenter: parent.verticalCenter

                                        Text {
                                            id: stepOneLabel
                                            anchors.centerIn: parent
                                            text: "STEP 01"
                                            color: Theme.goldBright
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                            font.letterSpacing: 1
                                        }
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "导入名单"
                                        color: Theme.onHero
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                        font.weight: Font.DemiBold
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "可选"
                                        color: Theme.onHeroFaint
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontMicro
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !page.importBusy
                                        text: "CSV / TXT · 自动识别姓名、学号、班级"
                                        color: Theme.onHeroFaint
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontMicro
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: page.importBusy
                                        text: "正在读取文件…"
                                        color: Theme.goldBright
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontMicro
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Rectangle {
                                    visible: !page.importBusy && page.importedEntries.length > 0
                                    Layout.alignment: Qt.AlignVCenter
                                    Layout.preferredHeight: 26
                                    Layout.preferredWidth: importedPillLabel.implicitWidth + 20
                                    radius: 13
                                    color: Theme.withAlpha(Theme.onHero, 0.10)
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.goldBright, 0.35)

                                    Text {
                                        id: importedPillLabel
                                        anchors.centerIn: parent
                                        text: "已导入 " + page.importedEntries.length + " 条"
                                        color: Theme.onHeroMuted
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontMicro
                                        font.weight: Font.DemiBold
                                    }
                                }

                                Item {
                                    id: importButton
                                    Layout.preferredWidth: 148
                                    Layout.preferredHeight: 38

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 12
                                        gradient: Theme.goldGradient
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.white, 0.35)
                                        opacity: page.importBusy ? 0.55 : 1.0
                                        scale: importMouse.pressed && !page.importBusy
                                               ? 0.97
                                               : (importMouse.containsMouse && !page.importBusy
                                                  ? 1.02 : 1.0)

                                        Behavior on scale {
                                            ScaleAnimator {
                                                duration: Theme.durationFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }

                                        Text {
                                            anchors.centerIn: parent
                                            text: page.importBusy ? "读取中…" : "选择名单文件"
                                            color: Theme.ink
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    MouseArea {
                                        id: importMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        enabled: !page.importBusy
                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: page.importRosterFile()
                                    }
                                }
                            }
                        }

                        // 导入结果提示（成功 / 失败都用真实结果）
                        Item {
                            width: parent.width
                            height: page.importMessage.length > 0 && !page.importBusy ? 32 : 0
                            visible: height > 0

                            Rectangle {
                                anchors.fill: parent
                                radius: 10
                                color: page.importFailed ? Theme.dangerSoft : Theme.primarySoft
                            }

                            Rectangle {
                                id: importStatusDot
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: 6
                                height: 6
                                radius: 3
                                color: page.importFailed ? Theme.danger : Theme.primary
                            }

                            Text {
                                anchors.left: importStatusDot.right
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: page.importMessage
                                color: page.importFailed ? Theme.danger : Theme.primary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontCaption
                                elide: Text.ElideRight
                            }
                        }

                        Item { width: 1; height: 14 }

                        // ── STEP 02：转盘名称 ──
                        Row {
                            height: 22
                            spacing: 8

                            StepBadge {
                                label: "02"
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "转盘名称"
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.weight: Font.DemiBold
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: 20
                                width: requiredLabel.implicitWidth + 14
                                radius: 6
                                color: Theme.primarySoft

                                Text {
                                    id: requiredLabel
                                    anchors.centerIn: parent
                                    text: "必填"
                                    color: Theme.primary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        Item { width: 1; height: 8 }

                        TextField {
                            id: nameField
                            width: parent.width
                            height: 48
                            leftPadding: 16
                            rightPadding: 16
                            placeholderText: "例如：今天吃什么"
                            placeholderTextColor: Theme.textTertiary
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            selectByMouse: true
                            maximumLength: 24

                            background: FieldBackground {
                                active: nameField.activeFocus
                            }

                            onTextEdited: page.errorMessage = ""
                        }

                        Item { width: 1; height: 14 }

                        // ── STEP 03：选项 ──
                        RowLayout {
                            width: parent.width
                            spacing: 8

                            StepBadge {
                                label: "03"
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                text: "选项"
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.weight: Font.DemiBold
                            }

                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: optionCountText.implicitWidth + 18
                                Layout.preferredHeight: 22
                                radius: 11
                                color: Theme.primarySoft

                                Text {
                                    id: optionCountText
                                    anchors.centerIn: parent
                                    text: optionModel.count + " / " + page.maxOptions
                                    color: Theme.primary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                text: "至少 " + page.minOptions + " 个，最多 " + page.maxOptions + " 个"
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontCaption
                            }
                        }

                        Item { width: 1; height: 8 }

                        Column {
                            id: optionList
                            width: parent.width
                            spacing: 8

                            Repeater {
                                id: optionRepeater
                                model: optionModel

                                delegate: Item {
                                    id: optionRow

                                    width: optionList.width
                                    height: 48

                                    property alias field: optionField

                                    Rectangle {
                                        id: indexBadge
                                        width: 26
                                        height: 26
                                        radius: 9
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: Theme.goldSoft
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.gold, 0.32)

                                        Text {
                                            anchors.centerIn: parent
                                            text: index + 1
                                            color: Theme.textPrimary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    TextField {
                                        id: optionField
                                        anchors.left: indexBadge.right
                                        anchors.leftMargin: 10
                                        anchors.right: removeButton.left
                                        anchors.rightMargin: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 44
                                        text: model.text
                                        placeholderText: "选项 " + (index + 1) + "，例如：" + page.sampleFor(index)
                                        placeholderTextColor: Theme.textTertiary
                                        color: Theme.textPrimary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                        selectByMouse: true
                                        maximumLength: 16

                                        background: FieldBackground {
                                            active: optionField.activeFocus
                                        }

                                        onTextEdited: {
                                            optionModel.setProperty(index, "text", optionField.text)
                                            page.errorMessage = ""
                                        }
                                    }

                                    Item {
                                        id: removeButton
                                        width: optionModel.count > page.minOptions ? 30 : 0
                                        height: 30
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: optionModel.count > page.minOptions

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 10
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
                                            opacity: removeMouse.containsMouse ? 1.0 : 0.62
                                            onWidthChanged: requestPaint()
                                            onHeightChanged: requestPaint()
                                            Component.onCompleted: requestPaint()

                                            onPaint: {
                                                var ctx = getContext("2d")
                                                ctx.clearRect(0, 0, width, height)
                                                ctx.strokeStyle = removeMouse.containsMouse
                                                                 ? "rgba(189,71,54,1)"
                                                                 : "rgba(92,107,102,1)"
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
                                            onClicked: page.removeOption(index)
                                        }
                                    }
                                }
                            }
                        }

                        Item { width: 1; height: 8 }

                        Rectangle {
                            id: addButton
                            width: parent.width
                            height: 44
                            radius: 12
                            color: addMouse.containsMouse && optionModel.count < page.maxOptions
                                   ? Theme.primarySoft
                                   : Theme.surfaceAlt
                            border.width: 1
                            border.color: addMouse.containsMouse && optionModel.count < page.maxOptions
                                          ? Theme.withAlpha(Theme.primary, 0.30)
                                          : Theme.border
                            opacity: optionModel.count < page.maxOptions ? 1.0 : 0.55
                            scale: addMouse.pressed
                                   ? 0.96
                                   : (addMouse.containsMouse ? 1.01 : 1.0)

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

                            Behavior on scale {
                                ScaleAnimator {
                                    duration: Theme.durationFast
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: optionModel.count < page.maxOptions
                                      ? "+ 添加选项"
                                      : "已达到 " + page.maxOptions + " 个选项上限"
                                color: optionModel.count < page.maxOptions
                                       ? Theme.primary
                                       : Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: addMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: optionModel.count < page.maxOptions
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: page.addOption()
                            }
                        }

                        Item { width: 1; height: 8 }

                    }
                }

                Rectangle {
                    id: actionBar
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 82
                    color: Theme.surface

                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: Theme.separator
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.leftMargin: 28
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3
                        height: 30
                        radius: 1.5
                        gradient: Theme.goldGradient
                    }

                    Column {
                        anchors.left: parent.left
                        anchors.leftMargin: 41
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 41 - 208 - 28 - 16
                        spacing: 3

                        Text {
                            width: parent.width
                            text: page.errorMessage.length > 0 ? "还不能保存" : "保存后马上就能转"
                            color: page.errorMessage.length > 0
                                   ? Theme.danger : Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: page.errorMessage.length > 0
                                  ? page.errorMessage
                                  : "导入的名字保存后可选择加入名单"
                            color: page.errorMessage.length > 0
                                   ? Theme.danger : Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontMicro
                            elide: Text.ElideRight
                        }
                    }

                    PrimaryButton {
                        anchors.right: parent.right
                        anchors.rightMargin: 28
                        anchors.verticalCenter: parent.verticalCenter
                        width: 208
                        height: 48
                        text: "保存并生成"
                        onClicked: page.saveWheel()
                    }
                }
            }

            // ── 生成成功态 ──
            Item {
                id: successLayer
                anchors.fill: parent
                visible: page.generated
                opacity: 0.0

                Flickable {
                    id: successFlick
                    anchors.fill: parent
                    contentWidth: width
                    contentHeight: successColumn.height + 56
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: AppScrollBar {
                        policy: ScrollBar.AsNeeded
                    }

                    Column {
                        id: successColumn
                        width: Math.max(0, Math.min(660, successFlick.width - 56))
                        x: (successFlick.width - width) / 2
                        y: 26
                        spacing: 0

                        Item {
                            width: parent.width
                            height: 62

                            Rectangle {
                                anchors.centerIn: parent
                                width: 62
                                height: 62
                                radius: 31
                                color: Theme.primarySoft
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.gold, 0.5)
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 46
                                height: 46
                                radius: 23
                                gradient: Theme.primaryGradient
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.white, 0.35)

                                Text {
                                    anchors.centerIn: parent
                                    text: "✓"
                                    color: Theme.white
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 22
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        Item { width: 1; height: 10 }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "转盘做好了"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 24
                            font.weight: Font.Bold
                        }

                        Item { width: 1; height: 4 }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "「" + page.createdName + "」可以开转了"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            elide: Text.ElideRight
                        }

                        Item { width: 1; height: 16 }

                        // 左轮盘预览 + 右选项摘要与操作，1000×680 下也能一屏看完
                        Row {
                            x: (parent.width - width) / 2
                            spacing: 26

                            Item {
                                width: 208
                                height: 208

                                WheelPreview {
                                    anchors.centerIn: parent
                                    width: 200
                                    height: 200
                                    labels: page.createdOptions
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 300
                                spacing: 12

                                Rectangle {
                                    width: parent.width
                                    height: summaryColumn.implicitHeight + 28
                                    radius: 16
                                    color: Theme.surfaceAlt
                                    border.width: 1
                                    border.color: Theme.hairline

                                    Column {
                                        id: summaryColumn
                                        x: 16
                                        y: 14
                                        width: parent.width - 32
                                        spacing: 10

                                        Row {
                                            spacing: 8

                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 14
                                                height: 2
                                                radius: 1
                                                color: Theme.gold
                                            }

                                            Text {
                                                text: "包含 " + page.createdOptions.length + " 个选项"
                                                color: Theme.textPrimary
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                            }
                                        }

                                        Flow {
                                            width: parent.width
                                            spacing: 8

                                            Repeater {
                                                model: page.createdOptions

                                                delegate: Rectangle {
                                                    height: 26
                                                    width: optionChipText.implicitWidth + 18
                                                    radius: 13
                                                    color: Theme.surface
                                                    border.width: 1
                                                    border.color: Theme.border

                                                    Text {
                                                        id: optionChipText
                                                        anchors.centerIn: parent
                                                        text: modelData
                                                        color: Theme.textPrimary
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: Theme.fontCaption
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Row {
                                    spacing: 12

                                    GhostButton {
                                        width: 130
                                        height: 44
                                        text: "再建一个"
                                        onClicked: page.resetForm()
                                    }

                                    PrimaryButton {
                                        width: 158
                                        height: 44
                                        text: "去转一次"
                                        onClicked: page.goDraw()
                                    }
                                }
                            }
                        }

                        Item { width: 1; height: 22 }
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 保存后询问：导入的名字是否同时进名单池
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: rosterDialog

        property bool addToRoster: true

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 420
        padding: 0

        background: Rectangle {
            radius: Theme.radiusDialog
            color: Theme.surface
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.38)
        }

        contentItem: Column {
            width: 420

            Item {
                width: parent.width
                height: 20

                Rectangle {
                    anchors.centerIn: parent
                    width: 36
                    height: 4
                    radius: 2
                    gradient: Theme.goldGradient
                }
            }

            Item {
                width: parent.width
                height: 44

                Rectangle {
                    anchors.centerIn: parent
                    width: 42
                    height: 42
                    radius: 21
                    color: Theme.primarySoft
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.gold, 0.45)

                    Text {
                        anchors.centerIn: parent
                        text: "名"
                        color: Theme.primary
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.Bold
                    }
                }
            }

            Item { width: 1; height: 10 }

            Text {
                x: 24
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: "转盘「" + page.createdName + "」已保存"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Item { width: 1; height: 8 }

            Text {
                x: 24
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: "还有 " + page.importedEntries.length + " 个导入的名字，要一起加入名单吗？"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                wrapMode: Text.WordWrap
                lineHeight: 1.4
            }

            Item { width: 1; height: 16 }

            Rectangle {
                x: 24
                width: parent.width - 48
                height: 48
                radius: 12
                color: rosterCheckMouse.containsMouse ? Theme.primarySoft : Theme.surfaceAlt
                border.width: 1
                border.color: rosterDialog.addToRoster
                              ? Theme.withAlpha(Theme.primary, 0.4)
                              : Theme.hairline

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    Rectangle {
                        width: 20
                        height: 20
                        radius: 6
                        color: rosterDialog.addToRoster ? Theme.primary : Theme.surface
                        border.width: 1
                        border.color: rosterDialog.addToRoster
                                      ? Theme.primary
                                      : Theme.borderStrong

                        Text {
                            anchors.centerIn: parent
                            visible: rosterDialog.addToRoster
                            text: "✓"
                            color: Theme.white
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Bold
                        }
                    }

                    Text {
                        text: "同时把这些人加入名单"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                    }
                }

                MouseArea {
                    id: rosterCheckMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: rosterDialog.addToRoster = !rosterDialog.addToRoster
                }
            }

            Item { width: 1; height: 18 }

            Rectangle {
                width: parent.width
                height: 1
                color: Theme.separator
            }

            Row {
                width: parent.width
                height: 52

                DialogActionButton {
                    width: parent.width / 2
                    height: parent.height
                    label: "暂不"
                    onClicked: rosterDialog.reject()
                }

                Rectangle {
                    width: 1
                    height: 28
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.separator
                }

                DialogActionButton {
                    width: parent.width / 2 - 1
                    height: parent.height
                    label: "加入名单"
                    strong: true
                    onClicked: rosterDialog.accept()
                }
            }
        }

        onOpened: addToRoster = true

        onAccepted: {
            // 先摘出再入库：连点「确定」不会把同一批名字重复追加
            var entries = page.importedEntries
            page.importedEntries = []
            if (addToRoster && entries.length > 0)
                backendBridge.appendEntriesToRoster(entries)
        }

        onRejected: page.importedEntries = []
    }

    // ─────────────────────────────────────────────────────────────
    // 数据模型 + 动效
    // ─────────────────────────────────────────────────────────────
    ListModel {
        id: optionModel

        ListElement { text: "" }
        ListElement { text: "" }
    }

    // 抖动：点击「保存并生成」校验失败时启动，只动 nameField.x 一个属性。
    SequentialAnimation {
        id: nameShake

        XAnimator {
            target: nameField
            from: 0
            to: -6
            duration: 50
            easing.type: Easing.OutCubic
        }

        XAnimator {
            target: nameField
            from: -6
            to: 6
            duration: 70
            easing.type: Easing.OutCubic
        }

        XAnimator {
            target: nameField
            from: 6
            to: -4
            duration: 60
            easing.type: Easing.OutCubic
        }

        XAnimator {
            target: nameField
            from: -4
            to: 0
            duration: 60
            easing.type: Easing.OutCubic
        }
    }

    // 成功态揭示：分别只动 successLayer.opacity 与 successColumn.y，没有绑定读中间值
    ParallelAnimation {
        id: successReveal

        OpacityAnimator {
            target: successLayer
            from: 0.0
            to: 1.0
            duration: 260
            easing.type: Easing.OutCubic
        }

        YAnimator {
            target: successColumn
            from: 44
            to: 26
            duration: 300
            easing.type: Easing.OutCubic
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 局部组件
    // ─────────────────────────────────────────────────────────────
    component StepBadge: Rectangle {
        id: badge

        property string label: ""

        width: 28
        height: 20
        radius: 6
        color: Theme.goldSoft
        border.width: 1
        border.color: Theme.withAlpha(Theme.gold, 0.35)

        Text {
            anchors.centerIn: parent
            text: badge.label
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: 10
            font.weight: Font.DemiBold
            font.letterSpacing: 0.5
        }
    }

    component GhostButton: Item {
        id: button

        property string text: ""
        signal clicked()

        width: 118
        height: 48
        scale: mouse.pressed ? 0.96 : (mouse.containsMouse ? 1.02 : 1.0)

        Behavior on scale {
            ScaleAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusButton
            color: mouse.containsMouse ? Theme.surfaceAlt : Theme.surface
            border.width: 1
            border.color: mouse.containsMouse
                          ? Theme.withAlpha(Theme.primary, 0.28)
                          : Theme.border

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
            text: button.text
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }

    component DialogActionButton: Item {
        id: button

        property string label: ""
        property bool strong: false
        signal clicked()

        scale: (button.strong) && mouse.pressed ? 0.96 : 1.0

        Behavior on scale {
            ScaleAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            color: mouse.pressed
                   ? Theme.fill
                   : (mouse.containsMouse ? Theme.surfaceHover : Theme.transparent)

            Behavior on color {
                ColorAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: button.label
            color: button.strong ? Theme.primary : Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.weight: button.strong ? Font.DemiBold : Font.Normal
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }

    // 文本输入框统一样式：聚焦时暖白底 + 主色边框，失焦暖灰底 + 细边框
    component FieldBackground: Rectangle {
        property bool active: false

        radius: Theme.radiusControl
        color: active ? Theme.surface : Theme.surfaceAlt
        border.width: active ? 1.5 : 1
        border.color: active ? Theme.primary : Theme.border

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

    // ─────────────────────────────────────────────────────────────
    // 生成结果里的小转盘预览
    // ─────────────────────────────────────────────────────────────
    component WheelPreview: Item {
        id: preview

        property var labels: []

        onLabelsChanged: previewCanvas.requestPaint()

        Canvas {
            id: previewCanvas
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                if (width <= 0 || height <= 0)
                    return

                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)

                var cx = width / 2
                var cy = height / 2
                var radius = Math.min(width, height) / 2 - 12
                var labels = preview.labels || []
                var count = Math.max(1, labels.length)
                var step = Math.PI * 2 / count
                var start = -Math.PI / 2

                var colors = [
                    String(Theme.wheelSectorA),
                    String(Theme.wheelSectorB),
                    String(Theme.wheelSectorC),
                    String(Theme.wheelSectorD)
                ]

                // 外圈柔光：鎏金 + 青玉
                var halo = ctx.createRadialGradient(cx, cy, Math.max(0, radius - 14),
                                                    cx, cy, radius + 10)
                halo.addColorStop(0, "rgba(231,189,121,0)")
                halo.addColorStop(0.72, "rgba(231,189,121,0.18)")
                halo.addColorStop(1, "rgba(30,110,99,0)")
                ctx.fillStyle = halo
                ctx.beginPath()
                ctx.arc(cx, cy, radius + 10, 0, Math.PI * 2)
                ctx.fill()

                for (var i = 0; i < count; ++i) {
                    ctx.beginPath()
                    ctx.moveTo(cx, cy)
                    ctx.arc(cx, cy, radius,
                            start + i * step,
                            start + (i + 1) * step)
                    ctx.closePath()
                    ctx.fillStyle = colors[i % colors.length]
                    ctx.fill()
                    ctx.strokeStyle = "rgba(255,252,245,0.92)"
                    ctx.lineWidth = 2
                    ctx.stroke()

                    if (labels.length === 0)
                        continue

                    var mid = start + (i + 0.5) * step
                    var labelRadius = radius * 0.64
                    var lx = cx + Math.cos(mid) * labelRadius
                    var ly = cy + Math.sin(mid) * labelRadius
                    var label = String(labels[i])
                    if (label.length > 6)
                        label = label.substring(0, 6) + "…"

                    ctx.font = "600 12px '" + Theme.fontFamily + "'"
                    ctx.fillStyle = String(Theme.onHero)
                    ctx.shadowColor = "rgba(11,33,31,0.55)"
                    ctx.shadowBlur = 3
                    ctx.shadowOffsetY = 1.5
                    ctx.textAlign = "center"
                    ctx.textBaseline = "middle"
                    ctx.fillText(label, lx, ly, radius * 0.52)
                }

                ctx.shadowColor = "transparent"
                ctx.shadowBlur = 0
                ctx.shadowOffsetY = 0
                ctx.strokeStyle = "rgba(255,252,245,0.92)"
                ctx.lineWidth = 5
                ctx.beginPath()
                ctx.arc(cx, cy, radius, 0, Math.PI * 2)
                ctx.stroke()
            }
        }

        // 中心轴
        Rectangle {
            width: 52
            height: 52
            radius: 26
            anchors.centerIn: parent
            color: Theme.surface
            border.width: 1
            border.color: Theme.withAlpha(Theme.ink, 0.10)

            Rectangle {
                anchors.fill: parent
                anchors.margins: 5
                radius: width / 2
                gradient: Theme.primaryGradient
                border.width: 1
                border.color: Theme.withAlpha(Theme.goldBright, 0.55)

                Text {
                    anchors.centerIn: parent
                    text: "签"
                    color: Theme.onHero
                    font.family: Theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.Bold
                }
            }
        }

        // 顶部指针：朱砂 → 鎏金
        Canvas {
            width: 24
            height: 30
            anchors.horizontalCenter: parent.horizontalCenter
            y: 4

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)

                var fill = ctx.createLinearGradient(0, 0, 0, height)
                fill.addColorStop(0, String(Theme.cinnabar))
                fill.addColorStop(1, String(Theme.gold))

                ctx.fillStyle = fill
                ctx.shadowColor = "rgba(11,33,31,0.28)"
                ctx.shadowBlur = 6
                ctx.shadowOffsetY = 3

                ctx.beginPath()
                ctx.moveTo(width / 2, height - 2)
                ctx.lineTo(3, 3)
                ctx.quadraticCurveTo(width / 2, -2, width - 3, 3)
                ctx.closePath()
                ctx.fill()

                ctx.shadowBlur = 0
                ctx.shadowColor = "transparent"

                ctx.strokeStyle = "rgba(255,249,236,0.55)"
                ctx.lineWidth = 1
                ctx.stroke()
            }
        }
    }
}
