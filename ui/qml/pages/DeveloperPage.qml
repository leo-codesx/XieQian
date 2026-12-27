import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import ".."
import "../components"

/*!
    抽签控制台（隐藏页，不出现在左侧导航）· V1.3.0「iOS 现代艺术 · Liquid Glass」。
    - 抽取状态：清空本轮已抽中标记（防连抽状态），带冷却与结果提示
    - 数据文件：只读展示路径、存储模式与复制路径
    - 存储与性能：SQLite Schema 版本（期望 v4）、进程 RSS、WAL 大小，
      以及手动 WAL checkpoint（runStorageMaintenance，尊重 storageMaintenanceBusy）
    - 静态权重微调：0.10–1000.00，回车或失焦即写回后端并持久化
    - 旧版后端兼容：缺少 processMemoryMb / walSizeBytes / runStorageMaintenance 等
      新接口时，指标显示占位符、维护按钮给出提示，页面其余功能照常工作
    - 订阅 memoryUpdated / storageMaintenanceChanged / storageReadyChanged 刷新；
      离开页面（visible=false）时暂停性能订阅，组件销毁时 Connections 自动断开
*/
Item {
    id: page

    objectName: "developerPage"
    anchors.fill: parent

    // ── 既有状态（保留全部旧属性名与语义） ──
    property var participants: []
    property string statusMessage: ""
    property bool statusFailed: false
    // 重置状态是写库操作，冷却期内忽略重复点击
    property bool resetCooldown: false

    // 控制台概览
    property int totalCount: 0
    property int enabledCount: 0
    property int drawnCount: 0
    property string avgWeightText: "0.00"

    // ── 存储与性能：后端能力探测（旧后端 / 桩环境容错） ──
    readonly property bool backendReady: typeof backendBridge !== "undefined" && backendBridge !== null
    readonly property bool rssAvailable: page.backendReady
                                        && typeof backendBridge.processMemoryMb !== "undefined"
    readonly property bool walAvailable: page.backendReady
                                        && typeof backendBridge.walSizeBytes === "function"
    readonly property bool maintenanceSupported: page.backendReady
                                                 && typeof backendBridge.runStorageMaintenance === "function"
    readonly property bool maintenanceBusySupported: page.backendReady
                                                     && typeof backendBridge.storageMaintenanceBusy !== "undefined"
    readonly property bool memorySignalAvailable: page.backendReady
                                                  && typeof backendBridge.memoryUpdated !== "undefined"
    readonly property bool maintenanceSignalAvailable: page.backendReady
                                                       && typeof backendBridge.storageMaintenanceChanged !== "undefined"
    readonly property bool storageReadySignalAvailable: page.backendReady
                                                        && typeof backendBridge.storageReadyChanged !== "undefined"

    // 从后端同步来的值；旧后端下保持安全默认值
    property int schemaValue: 0
    property int rssMb: 0
    property int walBytes: 0
    property bool maintenanceBusy: false
    property bool storageReadyValue: false

    readonly property string schemaValueText: page.schemaValue > 0 ? "v" + page.schemaValue : "—"
    readonly property color schemaValueColor: page.schemaValue === 4
                                              ? Theme.success
                                              : (page.schemaValue > 0 ? Theme.warning : Theme.textTertiary)
    readonly property string rssValueText: (page.rssAvailable && page.rssMb > 0)
                                           ? page.rssMb + " MB" : "—"
    readonly property color rssValueColor: page.rssMb > 300
                                           ? Theme.warning
                                           : ((page.rssAvailable && page.rssMb > 0)
                                              ? Theme.textPrimary : Theme.textTertiary)
    readonly property string walValueText: page.walAvailable ? page.formatBytes(page.walBytes) : "—"
    readonly property color walValueColor: !page.walAvailable
                                           ? Theme.textTertiary
                                           : (page.walBytes > 8 * 1024 * 1024
                                              ? Theme.warning : Theme.textPrimary)
    readonly property string maintenanceButtonText: page.maintenanceBusy
                                                    ? "维护中…" : "立即维护（WAL checkpoint）"

    // 列表字段在刷数据时算好一次，delegate 只读现成字段；
    // 权重输入框直接写回 modelData，因此列表不开启 reuseItems。
    function refresh() {
        var source = backendBridge.getParticipantsWithStatus()
        var decorated = []
        var enabledLocal = 0
        var drawnLocal = 0
        var weightSum = 0

        for (var i = 0; i < source.length; ++i) {
            var item = source[i]
            var name = String(item.name || "")
            var weight = Number(item.weight)
            if (!isFinite(weight) || weight <= 0)
                weight = 1.0

            if (item.enabled === true)
                enabledLocal += 1
            if (item.isDrawn === true)
                drawnLocal += 1
            weightSum += weight

            decorated.push({
                "id": item.id,
                "name": name,
                "weight": weight,
                "weightText": weight.toFixed(2),
                "enabled": item.enabled === true,
                "isDrawn": item.isDrawn === true,
                "initial": initialOf(name),
                "tone": toneOf(name)
            })
        }

        participants = decorated
        totalCount = decorated.length
        enabledCount = enabledLocal
        drawnCount = drawnLocal
        avgWeightText = decorated.length > 0 ? (weightSum / decorated.length).toFixed(2) : "0.00"
    }

    function initialOf(name) {
        if (!name || name.length === 0)
            return "?"
        return name.charAt(0)
    }

    function toneOf(name) {
        if (!name || name.length === 0)
            return 0
        return Math.abs(name.charCodeAt(0)) % 4
    }

    function goBack() {
        if (Window.window && typeof Window.window.navigate === "function")
            Window.window.navigate(6)
    }

    function goRoster() {
        if (Window.window && typeof Window.window.navigate === "function")
            Window.window.navigate(2)
    }

    function showStatus(message, failed) {
        page.statusFailed = failed === true
        page.statusMessage = message
        statusTimer.restart()
    }

    function resetDrawState() {
        if (resetCooldown)
            return

        resetCooldown = true
        resetTimer.restart()
        backendBridge.resetDrawStats()
        showStatus("已清空本轮抽中标记，所有人重新可抽", false)
    }

    // 手动改权重：越界值夹到 0.1 ~ 1000，非法输入由调用方还原原值
    function normalizeWeight(rawValue) {
        var value = Number(String(rawValue).replace(",", "."))
        if (!isFinite(value) || value <= 0)
            return NaN
        return Math.max(0.1, Math.min(1000, value))
    }

    function reportWeightSaved() {
        showStatus("权重已保存", false)
    }

    function reportWeightInvalid() {
        showStatus("权重需要是 0.10 – 1000.00 之间的数字", true)
    }

    function copyDatabasePath() {
        var path = backendBridge.databasePath
        if (!path || path.length === 0) {
            showStatus("数据文件路径尚未确定", true)
            return
        }
        pathClipboard.selectAll()
        pathClipboard.copy()
        pathClipboard.deselect()
        showStatus("数据文件路径已复制", false)
    }

    // ─────────────────────────────────────────────────────────────
    // 存储与性能：同步 / 格式化 / 手动维护
    // 说明：所有新增后端属性与方法都先判断存在性；旧后端下显示占位符并可给出提示。
    // ─────────────────────────────────────────────────────────────
    function formatBytes(bytes) {
        var value = Number(bytes)
        if (!isFinite(value) || value <= 0)
            return "0 KB"
        if (value >= 1024 * 1024)
            return (value / (1024 * 1024)).toFixed(2) + " MB"
        if (value >= 1024)
            return (value / 1024).toFixed(1) + " KB"
        return Math.round(value) + " B"
    }

    function syncStorageTelemetry() {
        if (!page.backendReady) {
            page.schemaValue = 0
            page.rssMb = 0
            page.walBytes = 0
            page.maintenanceBusy = false
            page.storageReadyValue = false
            return
        }

        var schema = 0
        if (typeof backendBridge.schemaVersion === "function") {
            var rawSchema = Number(backendBridge.schemaVersion())
            if (isFinite(rawSchema) && rawSchema > 0)
                schema = Math.round(rawSchema)
        }
        page.schemaValue = schema

        page.rssMb = page.rssAvailable
                ? Math.max(0, Math.round(Number(backendBridge.processMemoryMb) || 0)) : 0
        page.walBytes = page.walAvailable
                ? Math.max(0, Math.round(Number(backendBridge.walSizeBytes()) || 0)) : 0
        page.maintenanceBusy = page.maintenanceBusySupported
                ? backendBridge.storageMaintenanceBusy === true : false
        page.storageReadyValue = backendBridge.storageReady === true
    }

    function runMaintenance() {
        if (page.maintenanceBusy)
            return
        if (!page.maintenanceSupported) {
            page.showStatus("当前后端不支持存储维护，请升级后端或稍后重试", true)
            return
        }

        var ok = backendBridge.runStorageMaintenance()
        page.syncStorageTelemetry()

        if (ok === true) {
            page.showStatus("存储维护完成 · WAL " + page.formatBytes(page.walBytes), false)
            return
        }

        if (!page.storageReadyValue)
            page.showStatus("存储未就绪，暂时无法维护", true)
        else if (page.maintenanceBusy)
            page.showStatus("正在执行存储维护…", false)
        else
            page.showStatus("存储维护未执行：动画或事务进行中，请稍后再试", true)
    }

    Component.onCompleted: {
        page.refresh()
        page.syncStorageTelemetry()
    }

    // 每次进入页面重新取一次名单状态与存储信息，避免后台改动后看到旧数据
    onVisibleChanged: {
        if (visible) {
            page.refresh()
            page.syncStorageTelemetry()
        }
    }

    // 既有订阅：名单变化刷新权重列表（沿用旧行为，始终连接）
    Connections {
        target: backendBridge

        function onRosterUpdated() {
            page.refresh()
        }
    }

    // 存储就绪状态变化时刷新指标（旧后端也提供 storageReadyChanged）
    Connections {
        target: page.storageReadySignalAvailable ? backendBridge : null

        function onStorageReadyChanged() {
            page.syncStorageTelemetry()
        }
    }

    // 新性能信号：旧后端下 target 为 null，不产生“无此信号”警告；
    // 页面不可见时暂停；离开 / 销毁时由 Connections 自动断开，无需手动 disconnect。
    Connections {
        target: page.memorySignalAvailable ? backendBridge : null
        enabled: page.visible

        function onMemoryUpdated() {
            page.syncStorageTelemetry()
        }
    }

    Connections {
        target: page.maintenanceSignalAvailable ? backendBridge : null
        enabled: page.visible

        function onStorageMaintenanceChanged() {
            page.syncStorageTelemetry()
        }
    }

    Timer {
        id: resetTimer
        interval: 900
        repeat: false
        onTriggered: page.resetCooldown = false
    }

    Timer {
        id: statusTimer
        interval: 2600
        repeat: false
        onTriggered: page.statusMessage = ""
    }

    Item {
        id: pageContent
        anchors.fill: parent
        anchors.margins: Theme.pagePadding

        // ─────────────────────────────────────────────────────────
        // 标题 + 返回设置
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
                title: "抽签控制台"
                subtitle: "静态权重微调 · 抽取状态重置 · 存储与性能"
            }

            Item {
                id: backLink
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: backRow.implicitWidth + 28
                height: 34

                Rectangle {
                    anchors.fill: parent
                    radius: 17
                    color: backMouse.containsMouse ? Theme.primarySoft : Theme.surface
                    border.width: 1
                    border.color: backMouse.containsMouse
                                  ? Theme.withAlpha(Theme.primary, 0.30)
                                  : Theme.hairline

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

                Row {
                    id: backRow
                    anchors.centerIn: parent
                    spacing: 6

                    Text {
                        text: "←"
                        color: Theme.primary
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }

                    Text {
                        text: "返回设置"
                        color: Theme.primary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        font.weight: Font.DemiBold
                    }
                }

                MouseArea {
                    id: backMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: page.goBack()
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 顶部操作卡：抽取状态 + 数据文件（浅色玻璃卡）
        // 注意：宽度按 controlRow 显式平分，避免 GlassPanel implicitWidth 与
        // 内部 width: parent.width 的绑定回环导致卡片塌缩
        // ─────────────────────────────────────────────────────────
        Row {
            id: controlRow

            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 100
            spacing: 14

            GlassPanel {
                width: (controlRow.width - controlRow.spacing) / 2
                height: 100
                padding: 16
                radius: Theme.radiusCard

                RowLayout {
                    width: parent.width
                    height: 68
                    spacing: 12

                    SealBadge {
                        Layout.alignment: Qt.AlignVCenter
                        glyph: "抽"
                        tone: "primary"
                    }

                    Column {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 4

                        Text {
                            text: "抽取状态"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            text: "清空本轮已抽中标记，所有人重新可抽；名单、历史与权重不变。"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            wrapMode: Text.WordWrap
                            lineHeight: 1.35
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }

                    Item {
                        id: resetButton
                        objectName: "devResetRow"
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 124
                        Layout.preferredHeight: 40
                        signal triggered()
                        onTriggered: page.resetDrawState()

                        DevButton {
                            anchors.fill: parent
                            primary: true
                            enabled: !page.resetCooldown
                            text: page.resetCooldown ? "已重置" : "重置抽签状态"
                            onClicked: page.resetDrawState()
                        }
                    }
                }
            }

            GlassPanel {
                width: (controlRow.width - controlRow.spacing) / 2
                height: 100
                padding: 16
                radius: Theme.radiusCard

                RowLayout {
                    width: parent.width
                    height: 68
                    spacing: 12

                    SealBadge {
                        Layout.alignment: Qt.AlignVCenter
                        glyph: "存"
                        tone: "gold"
                    }

                    Column {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 4

                        Row {
                            height: 20
                            spacing: 8

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "数据文件"
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.weight: Font.DemiBold
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: 20
                                width: storagePillLabel.implicitWidth + 14
                                radius: 10
                                color: backendBridge.storageReady
                                       ? Theme.successSoft : Theme.warningSoft

                                Text {
                                    id: storagePillLabel
                                    anchors.centerIn: parent
                                    text: backendBridge.storageReady ? "可读写" : "只读 / 内存"
                                    color: backendBridge.storageReady
                                           ? Theme.success : Theme.warning
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: backendBridge.databasePath.length > 0
                                  ? backendBridge.databasePath : "（尚未确定）"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontMicro
                            elide: Text.ElideMiddle
                        }

                        Text {
                            width: parent.width
                            text: backendBridge.storageReady
                                  ? "SQLite 单文件 · 改动即时落盘"
                                  : (backendBridge.storageError.length > 0
                                     ? backendBridge.storageError
                                     : "当前处于只读 / 内存模式")
                            color: backendBridge.storageReady
                                   ? Theme.textTertiary : Theme.cinnabar
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    DevButton {
                        Layout.alignment: Qt.AlignVCenter
                        width: 88
                        height: 36
                        text: "复制路径"
                        onClicked: page.copyDatabasePath()
                    }
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 存储与性能：Schema / RSS / WAL + 立即维护（WAL checkpoint）
        // ─────────────────────────────────────────────────────────
        GlassPanel {
            id: storageCard

            anchors.top: controlRow.bottom
            anchors.topMargin: 12
            anchors.left: parent.left
            anchors.right: parent.right
            height: 88
            padding: 16
            radius: Theme.radiusCard

            RowLayout {
                width: parent.width
                height: 56
                spacing: 12

                SealBadge {
                    Layout.alignment: Qt.AlignVCenter
                    glyph: "库"
                    tone: "gold"
                }

                Column {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 3

                    Row {
                        height: 20
                        spacing: 8

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "存储与性能"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.weight: Font.DemiBold
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: 20
                            width: storageTagLabel.implicitWidth + 14
                            radius: 10
                            color: page.maintenanceBusy
                                   ? Theme.goldSoft
                                   : (!page.storageReadyValue ? Theme.dangerSoft
                                                              : Theme.primarySoft)
                            border.width: 1
                            border.color: page.maintenanceBusy
                                          ? Theme.withAlpha(Theme.gold, 0.35)
                                          : (!page.storageReadyValue
                                             ? Theme.withAlpha(Theme.cinnabar, 0.22)
                                             : Theme.withAlpha(Theme.primary, 0.16))

                            Text {
                                id: storageTagLabel
                                anchors.centerIn: parent
                                text: page.maintenanceBusy
                                      ? "维护中…"
                                      : (!page.storageReadyValue ? "存储未就绪" : "SQLite WAL")
                                color: page.maintenanceBusy
                                       ? Theme.goldText
                                       : (!page.storageReadyValue ? Theme.cinnabar : Theme.primary)
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        text: "schema 期望 v4 · 进程 RSS · 预写日志 WAL"
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontMicro
                        elide: Text.ElideRight
                    }
                }

                Row {
                    Layout.alignment: Qt.AlignVCenter
                    height: 46
                    spacing: 0

                    MetricCell {
                        anchors.verticalCenter: parent.verticalCenter
                        cellWidth: 84
                        value: page.schemaValueText
                        valueColor: page.schemaValueColor
                        label: "Schema 版本"
                    }

                    MetricDivider {}

                    MetricCell {
                        anchors.verticalCenter: parent.verticalCenter
                        cellWidth: 78
                        value: page.rssValueText
                        valueColor: page.rssValueColor
                        label: "RSS 内存"
                    }

                    MetricDivider {}

                    MetricCell {
                        anchors.verticalCenter: parent.verticalCenter
                        cellWidth: 88
                        value: page.walValueText
                        valueColor: page.walValueColor
                        label: "WAL 大小"
                    }
                }

                Item {
                    id: maintenanceButton
                    objectName: "devMaintenanceRow"
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 196
                    Layout.preferredHeight: 40
                    signal triggered()
                    onTriggered: page.runMaintenance()

                    DevButton {
                        anchors.fill: parent
                        primary: page.maintenanceSupported && !page.maintenanceBusy
                        muted: !page.maintenanceSupported
                        enabled: !page.maintenanceBusy
                        text: page.maintenanceButtonText
                        onClicked: page.runMaintenance()
                    }
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 权重列表标题
        // ─────────────────────────────────────────────────────────
        RowLayout {
            id: weightHeader

            anchors.top: storageCard.bottom
            anchors.topMargin: 14
            anchors.left: parent.left
            anchors.right: parent.right
            height: 24
            spacing: 8

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                width: 3
                height: 12
                radius: 1.5
                color: Theme.gold
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                text: "静态权重微调"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                font.weight: Font.DemiBold
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                text: page.totalCount + " 人 · 启用 " + page.enabledCount
                      + " 人 · 已抽中 " + page.drawnCount + " 人 · 平均 " + page.avgWeightText
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontMicro
            }

            Item { Layout.fillWidth: true }

            Text {
                Layout.alignment: Qt.AlignVCenter
                text: "0.10 – 1000.00 · 回车或失焦保存"
                color: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: 10
            }
        }

        // ─────────────────────────────────────────────────────────
        // 权重列表 / 空状态
        // ─────────────────────────────────────────────────────────
        Item {
            id: listArea

            anchors.top: weightHeader.bottom
            anchors.topMargin: 10
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            ListView {
                id: listView

                anchors.fill: parent
                visible: page.participants.length > 0
                clip: true
                spacing: 8
                cacheBuffer: 2000
                boundsBehavior: Flickable.StopAtBounds
                // 不开启 reuseItems：权重输入框直接写回 modelData，复用行会让输入内容与绑定串台
                model: page.participants

                ScrollBar.vertical: AppScrollBar {
                    policy: ScrollBar.AsNeeded
                }

                delegate: Rectangle {
                    id: card

                    width: ListView.view ? ListView.view.width : 0
                    height: 68
                    radius: 16
                    color: cardHover.hovered ? Theme.surfaceHover : Theme.surface
                    border.width: 1
                    border.color: cardHover.hovered
                                  ? Theme.withAlpha(Theme.primary, 0.32)
                                  : Theme.hairline
                    opacity: modelData.enabled ? 1.0 : 0.72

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

                    Behavior on opacity {
                        NumberAnimation {
                            duration: Theme.durationNormal
                            easing.type: Easing.OutCubic
                        }
                    }

                    HoverHandler {
                        id: cardHover
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 12

                        InitialAvatar {
                            Layout.alignment: Qt.AlignVCenter
                            size: 40
                            initial: modelData.initial
                            tone: modelData.tone
                        }

                        Column {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 5

                            Text {
                                width: parent.width
                                text: modelData.name
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Row {
                                spacing: 6

                                Rectangle {
                                    height: 20
                                    width: drawnChipLabel.implicitWidth + 16
                                    radius: 10
                                    color: modelData.isDrawn ? Theme.goldSoft : Theme.surfaceMuted
                                    border.width: 1
                                    border.color: modelData.isDrawn
                                                  ? Theme.withAlpha(Theme.gold, 0.35)
                                                  : Theme.hairline

                                    Text {
                                        id: drawnChipLabel
                                        anchors.centerIn: parent
                                        text: modelData.isDrawn ? "本轮已抽中" : "本轮未抽中"
                                        color: modelData.isDrawn
                                               ? Theme.goldText : Theme.textSecondary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }

                                Rectangle {
                                    visible: !modelData.enabled
                                    height: 20
                                    width: disabledChipLabel.implicitWidth + 16
                                    radius: 10
                                    color: Theme.cinnabarSoft
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.cinnabar, 0.25)

                                    Text {
                                        id: disabledChipLabel
                                        anchors.centerIn: parent
                                        text: "已停用"
                                        color: Theme.cinnabar
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }

                        Column {
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2

                            Text {
                                width: 88
                                horizontalAlignment: Text.AlignHCenter
                                text: "静态权重"
                                color: Theme.textTertiary
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                            }

                            TextField {
                                id: weightField

                                width: 88
                                height: 36
                                text: modelData.weightText
                                horizontalAlignment: TextInput.AlignHCenter
                                selectByMouse: true
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                inputMethodHints: Qt.ImhFormattedNumbersOnly
                                leftPadding: 8
                                rightPadding: 8

                                validator: DoubleValidator {
                                    bottom: 0.1
                                    top: 1000
                                    decimals: 2
                                    notation: DoubleValidator.StandardNotation
                                    locale: "C"
                                }

                                background: Rectangle {
                                    radius: 10
                                    color: Theme.fill
                                    border.width: weightField.activeFocus ? 1.5 : 1
                                    border.color: weightField.activeFocus
                                                  ? Theme.primary : Theme.border
                                }

                                onEditingFinished: {
                                    var value = page.normalizeWeight(text)
                                    if (isNaN(value)) {
                                        text = modelData.weightText
                                        page.reportWeightInvalid()
                                        return
                                    }

                                    text = value.toFixed(2)
                                    if (Math.abs(value - Number(modelData.weight)) < 0.0001)
                                        return

                                    // 先把 id 与提示取好：写回权重会同步触发 rosterUpdated → 列表重建，
                                    // 本行 delegate 随即销毁，之后再访问 page / modelData 会失去上下文。
                                    var participantId = modelData.id
                                    page.reportWeightSaved()
                                    backendBridge.updateParticipantWeight(participantId, value)
                                }
                            }
                        }
                    }
                }
            }

            // 空状态
            Item {
                id: emptyState
                anchors.centerIn: parent
                width: Math.min(420, listArea.width - 40)
                height: emptyColumn.implicitHeight
                visible: page.participants.length === 0

                Column {
                    id: emptyColumn
                    width: parent.width
                    spacing: 0

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 70
                        height: 70
                        radius: 24
                        color: Theme.surface
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.gold, 0.5)

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 8
                            radius: 17
                            color: Theme.primarySoft

                            Text {
                                anchors.centerIn: parent
                                text: "权"
                                color: Theme.primary
                                font.family: Theme.fontFamily
                                font.pixelSize: 24
                                font.weight: Font.Bold
                            }
                        }
                    }

                    Item { width: 1; height: 14 }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "名单还是空的"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }

                    Item { width: 1; height: 6 }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "先去名单页导入一份名单，再回来微调权重"
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                    }

                    Item { width: 1; height: 16 }

                    DevButton {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 132
                        height: 40
                        primary: true
                        text: "去名单页"
                        onClicked: page.goRoster()
                    }
                }
            }
        }
    }

    // 复制路径用的隐藏输入框：QML 没有直接写系统剪贴板的接口，沿用 TextEdit 选择复制
    TextEdit {
        id: pathClipboard
        width: 1
        height: 1
        opacity: 0
        text: backendBridge.databasePath
    }

    // 操作 / 校验结果提示（保留深墨胶囊 toast 与失败朱砂色）
    Rectangle {
        id: toast

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 26
        width: Math.min(page.width - 48, toastLabel.implicitWidth + 44)
        height: 40
        radius: 20
        color: page.statusFailed ? Theme.cinnabar : Theme.ink
        border.width: 1
        border.color: page.statusFailed ? Theme.withAlpha(Theme.white, 0.18)
                                       : Theme.withAlpha(Theme.gold, 0.55)
        visible: page.statusMessage.length > 0
        z: 80

        Text {
            id: toastLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, page.width - 88)
            text: page.statusMessage
            color: Theme.onHero
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 局部组件
    // ─────────────────────────────────────────────────────────────
    component SealBadge: Rectangle {
        id: badge

        property string glyph: ""
        property string tone: "primary"

        width: 38
        height: 38
        radius: 12
        color: tone === "gold" ? Theme.goldSoft
             : tone === "danger" ? Theme.dangerSoft
             : Theme.primarySoft
        border.width: 1
        border.color: tone === "gold" ? Theme.withAlpha(Theme.gold, 0.35)
                    : tone === "danger" ? Theme.withAlpha(Theme.cinnabar, 0.22)
                    : Theme.withAlpha(Theme.primary, 0.16)

        Text {
            anchors.centerIn: parent
            text: badge.glyph
            color: badge.tone === "danger" ? Theme.cinnabar
                 : badge.tone === "gold" ? Theme.goldText
                 : Theme.primary
            font.family: Theme.fontFamily
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }
    }

    component InitialAvatar: Item {
        id: avatar

        property string initial: "?"
        property int tone: 0
        property int size: 40

        width: size
        height: size

        Rectangle {
            anchors.centerIn: parent
            width: avatar.width + 4
            height: avatar.height + 4
            radius: width / 2
            color: Theme.transparent
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.55)
        }

        Rectangle {
            anchors.centerIn: parent
            width: avatar.width - 2
            height: avatar.height - 2
            radius: width / 2
            gradient: avatar.tone === 0 ? Theme.primaryGradient
                     : avatar.tone === 1 ? Theme.goldGradient
                     : avatar.tone === 2 ? Theme.accentGradient
                     : Theme.primaryGradientVertical
            border.width: 1.5
            border.color: Theme.withAlpha(Theme.white, 0.45)
        }

        Text {
            anchors.centerIn: parent
            text: avatar.initial
            color: avatar.tone === 1 ? Theme.ink : Theme.white
            font.family: Theme.fontFamily
            font.pixelSize: Math.round(avatar.size * 0.4)
            font.weight: Font.Bold
        }
    }

    // 存储与性能指标格（数值在上、小标签在下）
    component MetricCell: Column {
        id: cell

        property string value: "—"
        property string label: ""
        property color valueColor: Theme.textPrimary
        property int cellWidth: 84

        width: cellWidth
        spacing: 3

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cell.value
            color: cell.valueColor
            font.family: Theme.fontFamily
            font.pixelSize: 17
            font.weight: Font.Bold
            elide: Text.ElideRight
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cell.label
            color: Theme.textTertiary
            font.family: Theme.fontFamily
            font.pixelSize: 10
        }
    }

    component MetricDivider: Rectangle {
        width: 1
        height: 26
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        color: Theme.divider
    }

    component DevButton: Item {
        id: button

        property string text: ""
        property bool primary: false
        property bool muted: false
        signal clicked()

        width: 120
        height: 40
        enabled: true
        opacity: enabled ? (muted ? 0.62 : 1.0) : 0.45
        scale: mouse.pressed && enabled ? 0.96 : 1.0

        Behavior on opacity {
            NumberAnimation {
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
            border.width: 1
            border.color: button.primary
                          ? Theme.withAlpha(Theme.goldBright, 0.55)
                          : Theme.hairline
        }

        // 顶部玻璃高光：与主按钮 / 卡片保持同一材质语言
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusButton
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.22) }
                GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.04) }
                GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.0) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.08) }
            }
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
            width: parent.width - 16
            horizontalAlignment: Text.AlignHCenter
            text: button.text
            color: button.primary ? Theme.onHero : Theme.primary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold
            elide: Text.ElideRight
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
