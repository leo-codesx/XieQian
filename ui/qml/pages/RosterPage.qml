import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import ".."
import "../components"

/*!
    名单管理页 · V1.3.0「iOS 现代艺术 / Liquid Glass」。
    - 浅色玻璃概览卡：总人数、启用 / 停用、分组数、平均权重全部由参与者实时派生
    - 搜索 + 分段筛选（全部 / 启用 / 停用）；列表只读过滤后的 modelData，可安全复用行对象
    - 每行：渐变描边头像（悬停微弹簧）、姓名、班级 chip、学号、权重 chip + 权重条、启用开关、删除
    - 保留导入名单、删除确认、空状态、导入 toast / watchdog 与 requestId 防串台
    - 性能：ListView 动态 cacheBuffer（默认 500，滚动 / flick 中提升到 2000），
      reuseItems: true；delegate 全部字段来自 modelData，无 index 残留状态
*/
Item {
    id: page

    anchors.fill: parent

    property var participants: []
    property var filteredParticipants: []
    property string removeTargetId: ""
    property string removeTargetName: ""
    property string statusMessage: ""
    property bool statusFailed: false
    // 文件解析在后台线程进行，期间禁止重复发起
    property bool importBusy: false
    // 与 AddPage 的 "addPage" 区分开：两个页面常驻，requestId 是防止完成信号串台的唯一依据
    readonly property string importRequestId: "roster"

    // 概览派生数据（在 refresh 中一次算好，避免绑定里反复遍历）
    property int totalCount: 0
    property int enabledCount: 0
    property int disabledCount: 0
    property int drawnCount: 0
    property int groupCount: 0
    property string avgWeightText: "0.00"

    // 搜索与筛选：0 全部 / 1 启用 / 2 停用
    property string searchQuery: ""
    property int filterMode: 0

    readonly property bool hasAny: totalCount > 0

    readonly property string noResultHint: {
        var query = searchQuery.trim()
        if (query.length > 0)
            return "没有找到包含「" + query + "」的成员，换个关键词试试"
        if (filterMode === 1)
            return "当前筛选只看启用成员，可以切到「全部」或「停用」看看"
        if (filterMode === 2)
            return "当前筛选只看停用成员，可以切到「全部」或「启用」看看"
        return "当前筛选下没有成员"
    }

    // 列表字段在刷数据时算好一次，delegate 只读现成字段；
    // 滚动 / 复用行时不再做字符串拼接，也不用 index 表达业务状态。
    function refresh() {
        var source = backendBridge.getParticipantsWithStatus()
        var decorated = []
        var enabledLocal = 0
        var drawnLocal = 0
        var maxWeight = 0.1
        var weightSum = 0
        var groupSeen = {}
        var groupTotal = 0

        for (var i = 0; i < source.length; ++i) {
            var item = source[i]
            var name = String(item.name || "")
            var studentId = item.studentId ? String(item.studentId).trim() : ""
            var group = item.group ? String(item.group).trim() : ""
            var weight = Number(item.weight)
            if (!isFinite(weight) || weight <= 0)
                weight = 1.0

            if (weight > maxWeight)
                maxWeight = weight
            weightSum += weight
            if (item.enabled === true)
                enabledLocal += 1
            if (item.isDrawn === true)
                drawnLocal += 1
            if (group.length > 0 && !groupSeen["g:" + group]) {
                groupSeen["g:" + group] = true
                groupTotal += 1
            }

            var displayStudent = studentId.length > 18
                                ? studentId.substring(0, 18) + "…" : studentId
            var displayGroup = group.length > 10
                             ? group.substring(0, 10) + "…" : group

            decorated.push({
                "index": item.index,
                "id": item.id,
                "name": name,
                "studentId": displayStudent,
                "group": group,
                "groupLabel": displayGroup,
                "enabled": item.enabled === true,
                "isDrawn": item.isDrawn === true,
                "weight": weight,
                "weightText": weight.toFixed(2),
                "initial": initialOf(name),
                "displayName": displayName(name),
                "avatarTone": avatarToneOf(name),
                "searchText": (name + " " + studentId + " " + group).toLowerCase()
            })
        }

        // 权重条相对当前最大权重归一化；maxWeight 自带 0.1 下限，不会除零
        for (var j = 0; j < decorated.length; ++j) {
            var ratio = decorated[j].weight / maxWeight
            if (ratio < 0.08)
                ratio = 0.08
            if (ratio > 1.0)
                ratio = 1.0
            decorated[j]["weightRatio"] = ratio
        }

        participants = decorated
        totalCount = decorated.length
        enabledCount = enabledLocal
        disabledCount = decorated.length - enabledLocal
        drawnCount = drawnLocal
        groupCount = groupTotal
        avgWeightText = decorated.length > 0 ? (weightSum / decorated.length).toFixed(2) : "0.00"
        applyFilters()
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

    // 头像配色按姓名首字散列，只做观感区分；行复用时随 modelData 更新
    function avatarToneOf(name) {
        if (!name || name.length === 0)
            return 0
        return Math.abs(name.charCodeAt(0)) % 4
    }

    function applyFilters() {
        var query = page.searchQuery.trim().toLowerCase()
        var mode = page.filterMode
        var source = page.participants
        var result = []

        for (var i = 0; i < source.length; ++i) {
            var item = source[i]
            if (mode === 1 && !item.enabled)
                continue
            if (mode === 2 && item.enabled)
                continue
            if (query.length > 0 && item.searchText.indexOf(query) < 0)
                continue
            result.push(item)
        }

        filteredParticipants = result
    }

    function setFilter(mode) {
        if (filterMode === mode)
            return
        filterMode = mode
        applyFilters()
    }

    function clearSearch() {
        searchField.text = ""
        searchQuery = ""
        applyFilters()
        searchField.forceActiveFocus()
    }

    function resetFilters() {
        searchField.text = ""
        searchQuery = ""
        filterMode = 0
        applyFilters()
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
        // 新成员进来后回到全部视图，避免停在「停用」筛选里看不到导入结果
        if (added > 0)
            resetFilters()
        statusTimer.restart()
    }

    function goAdd() {
        if (Window.window && typeof Window.window.navigate === "function")
            Window.window.navigate(1)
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

    // 筛选分段控件与 filterMode 双向同步：点击由 onSelected 写回 filterMode；
    // 外部调用 setFilter / resetFilters 时通过 filterModeChanged 回写分段控件。
    Connections {
        target: page

        function onFilterModeChanged() {
            filterSeg.currentIndex = page.filterMode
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

    // 搜索输入防抖：避免每敲一个字都重建过滤列表
    Timer {
        id: filterDebounce
        interval: 90
        repeat: false
        onTriggered: page.applyFilters()
    }

    // 每次进入页面重新取一次，避免后台改动后看到旧数据
    onVisibleChanged: {
        if (visible)
            refresh()
    }

    // Ctrl+F 聚焦搜索；Esc 清空由输入框自己处理
    Shortcut {
        enabled: page.visible
        sequence: "Ctrl+F"
        onActivated: {
            searchField.forceActiveFocus()
            searchField.selectAll()
        }
    }

    Item {
        id: pageContent
        anchors.fill: parent
        anchors.margins: Theme.pagePadding

        // ─────────────────────────────────────────────────────────
        // 标题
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
                subtitle: "开关决定谁参与这一轮 · 权重可在抽签控制台微调"
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                RosterButton {
                    width: 108
                    height: 36
                    text: page.importBusy ? "读取中…" : "导入名单"
                    primary: true
                    enabled: !page.importBusy
                    onClicked: page.importRoster()
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 名单概览：浅色玻璃卡 + 青玉徽记 + 实时统计
        // ─────────────────────────────────────────────────────────
        GlassPanel {
            id: overview
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            padding: 18
            radius: Theme.radiusCard

            // 局部装饰：右侧同心金线 + 左下青玉弧，只画一次；浅色底上保持极低透明度
            backgroundData: Canvas {
                id: overviewDecor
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
                    ctx.translate(width - 26, height * 0.5)
                    for (var ring = 0; ring < 3; ++ring) {
                        ctx.beginPath()
                        ctx.arc(0, 0, 82 + ring * 34, 0, Math.PI * 2)
                        ctx.lineWidth = 1
                        ctx.strokeStyle = ring === 0 ? "rgba(184,148,63,0.20)"
                                                     : "rgba(184,148,63,0.09)"
                        ctx.stroke()
                    }
                    ctx.restore()

                    ctx.save()
                    ctx.translate(0, height)
                    for (var arc = 0; arc < 2; ++arc) {
                        ctx.beginPath()
                        ctx.arc(0, 0, 64 + arc * 30, Math.PI * 1.25, Math.PI * 1.85)
                        ctx.lineWidth = 1
                        ctx.strokeStyle = "rgba(45,125,110,0.18)"
                        ctx.stroke()
                    }
                    ctx.restore()
                }
            }

            RowLayout {
                width: parent.width
                height: 64
                implicitHeight: 64
                spacing: 12

                // 青玉徽记
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    width: 48
                    height: 48
                    radius: 15
                    gradient: Theme.primaryGradient
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.goldBright, 0.55)

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 7
                        anchors.rightMargin: 7
                        anchors.topMargin: 3
                        height: 10
                        radius: 5
                        color: Theme.white
                        opacity: 0.16
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "名"
                        color: Theme.onHero
                        font.family: Theme.fontFamily
                        font.pixelSize: 20
                        font.weight: Font.Bold
                    }
                }

                Column {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 3

                    Row {
                        spacing: 6

                        Rectangle {
                            width: 6
                            height: 6
                            radius: 3
                            color: Theme.gold
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "名单概览"
                            color: Theme.goldText
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontMicro
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.8
                        }
                    }

                    Text {
                        width: parent.width
                        text: "共 " + page.totalCount + " 人"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 25
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: page.drawnCount > 0
                              ? "本轮已抽中 " + page.drawnCount + " 人 · 所有改动即时保存到本机"
                              : "所有改动即时保存到本机"
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontMicro
                        elide: Text.ElideRight
                    }
                }

                Row {
                    Layout.alignment: Qt.AlignVCenter
                    height: 46
                    spacing: 0

                    StatCell {
                        cellWidth: 72
                        value: String(page.enabledCount)
                        label: "启用"
                        valueColor: Theme.primary
                    }

                    StatDivider {}

                    StatCell {
                        cellWidth: 72
                        value: String(page.disabledCount)
                        label: "停用"
                    }

                    StatDivider {}

                    StatCell {
                        cellWidth: 72
                        value: String(page.groupCount)
                        label: "分组"
                    }

                    StatDivider {}

                    StatCell {
                        cellWidth: 92
                        value: page.avgWeightText
                        label: "平均权重"
                        valueColor: Theme.goldText
                    }
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 搜索与筛选
        // ─────────────────────────────────────────────────────────
        RowLayout {
            id: toolbar
            visible: page.hasAny
            anchors.top: overview.bottom
            anchors.topMargin: 14
            anchors.left: parent.left
            anchors.right: parent.right
            height: 44
            spacing: 12

            Rectangle {
                id: searchBox
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                radius: 14
                color: Theme.surface
                border.width: 1
                border.color: searchField.activeFocus
                              ? Theme.withAlpha(Theme.primary, 0.55)
                              : Theme.hairline

                Behavior on border.color {
                    ColorAnimation {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }

                // 搜索框顶部柔光，和玻璃卡保持同一材质语言
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    height: 1
                    color: Theme.withAlpha(Theme.white, 0.9)
                }

                Canvas {
                    id: searchIcon
                    width: 16
                    height: 16
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    Component.onCompleted: requestPaint()

                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = String(Theme.textTertiary)
                        ctx.lineWidth = 1.5
                        ctx.lineCap = "round"
                        ctx.beginPath()
                        ctx.arc(7, 7, 4.5, 0, Math.PI * 2)
                        ctx.moveTo(10.4, 10.4)
                        ctx.lineTo(14, 14)
                        ctx.stroke()
                    }
                }

                TextField {
                    id: searchField
                    anchors.left: searchIcon.right
                    anchors.leftMargin: 8
                    anchors.right: searchClear.left
                    anchors.rightMargin: 2
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    placeholderText: "搜索姓名、学号或班级"
                    placeholderTextColor: Theme.textTertiary
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    leftPadding: 0
                    rightPadding: 0
                    verticalAlignment: TextInput.AlignVCenter
                    selectByMouse: true
                    background: Item {}

                    onTextChanged: {
                        page.searchQuery = text
                        filterDebounce.restart()
                    }

                    Keys.onEscapePressed: function(event) {
                        page.clearSearch()
                        event.accepted = true
                    }
                }

                Item {
                    id: searchClear
                    width: 32
                    height: 44
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchField.text.length > 0

                    Rectangle {
                        anchors.centerIn: parent
                        width: 22
                        height: 22
                        radius: 11
                        color: clearMouse.containsMouse
                               ? Theme.surfacePressed
                               : Theme.surfaceAlt

                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durationFast
                                easing.type: Easing.OutCubic
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: "×"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: clearMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: page.clearSearch()
                    }
                }
            }

            // iOS 分段筛选：点击写回 filterMode，外部变更由上方 Connections 回写
            SegmentedControl {
                id: filterSeg
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: 288
                Layout.preferredHeight: 36
                options: ["全部 " + page.totalCount, "启用 " + page.enabledCount, "停用 " + page.disabledCount]
                currentIndex: page.filterMode
                onSelected: function(index) {
                    page.setFilter(index)
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 名单列表 / 空状态 / 无筛选结果
        // ─────────────────────────────────────────────────────────
        Item {
            id: listArea
            anchors.top: page.hasAny ? toolbar.bottom : overview.bottom
            anchors.topMargin: 14
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            ListView {
                id: listView
                anchors.fill: parent
                visible: page.filteredParticipants.length > 0
                clip: true
                spacing: 10
                // 动态缓存：静止时 500 控制内存，滚动 / flick 时提升到 2000 保证预取；
                // 结束回到 500（不保留高缓存占用）。reuseItems 保持开启。
                cacheBuffer: 500
                onFlickStarted: cacheBuffer = 2000
                onFlickEnded: cacheBuffer = 500
                onMovementStarted: cacheBuffer = 2000
                onMovementEnded: cacheBuffer = 500
                boundsBehavior: Flickable.StopAtBounds
                // delegate 全部字段都来自 modelData，无 index 残留状态，可安全复用行对象
                reuseItems: true
                model: page.filteredParticipants

                ScrollBar.vertical: AppScrollBar {
                    policy: ScrollBar.AsNeeded
                }

                delegate: Rectangle {
                    id: rowCard

                    width: ListView.view ? ListView.view.width : 0
                    height: 88
                    radius: Theme.radiusListCard
                    color: rowHover.hovered ? Theme.surfaceHover : Theme.surface
                    border.width: 1
                    border.color: rowHover.hovered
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
                        id: rowHover
                    }

                    // 悬停时左侧浮出青玉细条：不改变行高、不触发重排，千行滚动无额外开销
                    Rectangle {
                        width: 3
                        height: 34
                        radius: 1.5
                        anchors.left: parent.left
                        anchors.leftMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.primary
                        opacity: rowHover.hovered ? 1.0 : 0.0

                        Behavior on opacity {
                            OpacityAnimator {
                                duration: Theme.durationFast
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                    // 头像悬停微弹簧（1.0 ↔ 1.06）：只在悬停行运行，静止零开销
                    SpringValue {
                        id: avatarSpring
                        target: rowHover.hovered ? 1.06 : 1.0
                        response: Theme.springResponseList
                        dampingFraction: Theme.springDampingList
                        reduceMotion: backendBridge.motionEnabled === false
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 12

                        InitialAvatar {
                            Layout.alignment: Qt.AlignVCenter
                            size: 44
                            initial: modelData.initial
                            tone: modelData.avatarTone
                            scale: avatarSpring.value
                        }

                        Column {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 6

                            Item {
                                width: parent.width
                                height: 22

                                Text {
                                    anchors.left: parent.left
                                    anchors.right: badges.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.displayName
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }

                                Row {
                                    id: badges
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    Rectangle {
                                        visible: !modelData.enabled
                                        height: 20
                                        width: disabledLabel.implicitWidth + 14
                                        radius: 10
                                        color: Theme.cinnabarSoft
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.cinnabar, 0.25)

                                        Text {
                                            id: disabledLabel
                                            anchors.centerIn: parent
                                            text: "已停用"
                                            color: Theme.cinnabar
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    Rectangle {
                                        visible: modelData.isDrawn
                                        height: 20
                                        width: drawnLabel.implicitWidth + 14
                                        radius: 10
                                        color: Theme.goldSoft
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.gold, 0.35)

                                        Text {
                                            id: drawnLabel
                                            anchors.centerIn: parent
                                            text: "本轮已抽中"
                                            color: Theme.textPrimary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                }
                            }

                            Row {
                                width: parent.width
                                spacing: 6
                                clip: true

                                Rectangle {
                                    visible: modelData.groupLabel.length > 0
                                    height: 20
                                    width: modelData.groupLabel.length > 0
                                           ? groupLabelText.implicitWidth + 16 : 0
                                    radius: 10
                                    color: Theme.primarySoft
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.primary, 0.14)

                                    Text {
                                        id: groupLabelText
                                        anchors.centerIn: parent
                                        text: "班级 " + modelData.groupLabel
                                        color: Theme.primary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }

                                Text {
                                    visible: modelData.studentId.length > 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "学号 " + modelData.studentId
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                }

                                Text {
                                    visible: modelData.groupLabel.length === 0
                                             && modelData.studentId.length === 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "未填写学号与班级"
                                    color: Theme.textTertiary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                }
                            }
                        }

                        // 权重 chip + 权重条（相对当前最大权重线性归一）
                        Column {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 96
                            spacing: 5

                            Rectangle {
                                height: 22
                                width: Math.min(96, weightLabel.implicitWidth + 16)
                                radius: 11
                                color: Theme.goldSoft
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.gold, 0.38)

                                Text {
                                    id: weightLabel
                                    anchors.centerIn: parent
                                    text: "权重 " + modelData.weightText
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }

                            Rectangle {
                                width: 96
                                height: 5
                                radius: 2.5
                                color: Theme.withAlpha(Theme.ink, 0.08)

                                Rectangle {
                                    width: Math.max(4, parent.width * modelData.weightRatio)
                                    height: 5
                                    radius: 2.5
                                    gradient: Theme.goldGradient
                                }
                            }
                        }

                        // 原生 51×31 尺寸：不再用 46×28 的布局坑位裁切开关
                        IosSwitch {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 51
                            Layout.preferredHeight: 31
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
                                                     ? String(Theme.cinnabar)
                                                     : String(Theme.textTertiary)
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
            }

            // 空状态：名单本身为空（玻璃浮卡）
            GlassPanel {
                id: emptyState
                anchors.centerIn: parent
                width: Math.min(440, listArea.width - 40)
                padding: 28
                visible: page.totalCount === 0

                Column {
                    width: parent.width
                    spacing: 0

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 76
                        height: 76
                        radius: 26
                        color: Theme.surface
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.gold, 0.5)

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 8
                            radius: 18
                            gradient: Theme.primaryGradient

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                anchors.topMargin: 4
                                height: 10
                                radius: 5
                                color: Theme.white
                                opacity: 0.18
                            }

                            Text {
                                anchors.centerIn: parent
                                text: "名"
                                color: Theme.onHero
                                font.family: Theme.fontFamily
                                font.pixelSize: 26
                                font.weight: Font.Bold
                            }
                        }
                    }

                    Item { width: 1; height: 16 }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "名单还是空的"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 18
                        font.weight: Font.DemiBold
                    }

                    Item { width: 1; height: 6 }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "导入一份 CSV / TXT 名单，或先去添加页做一只转盘"
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        wrapMode: Text.WordWrap
                        lineHeight: 1.45
                    }

                    Item { width: 1; height: 8 }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "支持姓名、学号、班级多列 · 自动识别编码"
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontMicro
                    }

                    Item { width: 1; height: 18 }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 10

                        RosterButton {
                            width: 118
                            height: 40
                            text: page.importBusy ? "读取中…" : "导入名单"
                            primary: true
                            enabled: !page.importBusy
                            onClicked: page.importRoster()
                        }

                        RosterButton {
                            width: 108
                            height: 40
                            text: "去添加页"
                            onClicked: page.goAdd()
                        }
                    }
                }
            }

            // 无筛选结果：名单有数据，但当前搜索 / 筛选为空
            Item {
                id: noResultState
                anchors.centerIn: parent
                width: Math.min(420, listArea.width - 40)
                height: noResultColumn.implicitHeight
                visible: page.hasAny && page.filteredParticipants.length === 0

                Column {
                    id: noResultColumn
                    width: parent.width
                    spacing: 0

                    Canvas {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 64
                        height: 64
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        Component.onCompleted: requestPaint()

                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            ctx.fillStyle = String(Theme.primarySoft)
                            ctx.beginPath()
                            ctx.arc(32, 32, 30, 0, Math.PI * 2)
                            ctx.fill()
                            ctx.strokeStyle = String(Theme.withAlpha(Theme.gold, 0.5))
                            ctx.lineWidth = 1
                            ctx.beginPath()
                            ctx.arc(32, 32, 30, 0, Math.PI * 2)
                            ctx.stroke()
                            ctx.strokeStyle = String(Theme.primary)
                            ctx.lineWidth = 2
                            ctx.lineCap = "round"
                            ctx.beginPath()
                            ctx.arc(28, 28, 9, 0, Math.PI * 2)
                            ctx.moveTo(34.6, 34.6)
                            ctx.lineTo(42, 42)
                            ctx.stroke()
                        }
                    }

                    Item { width: 1; height: 14 }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "没有匹配的成员"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }

                    Item { width: 1; height: 6 }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: page.noResultHint
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        wrapMode: Text.WordWrap
                        lineHeight: 1.45
                    }

                    Item { width: 1; height: 16 }

                    RosterButton {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 156
                        height: 40
                        text: "清除搜索与筛选"
                        primary: true
                        onClicked: page.resetFilters()
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 移除成员确认（玻璃弹窗）
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: removeDialog

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 400
        padding: 0

        enter: Transition {
            NumberAnimation {
                property: "opacity"
                from: 0.0
                to: 1.0
                duration: Theme.durationNormal
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                property: "scale"
                from: 0.94
                to: 1.0
                duration: Theme.durationNormal
                easing.type: Easing.OutCubic
            }
        }

        exit: Transition {
            NumberAnimation {
                property: "opacity"
                from: 1.0
                to: 0.0
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        background: Item {
            GlassPanel {
                anchors.fill: parent
                radius: Theme.radiusDialog
                strong: true
                shadowStrength: 1.35
            }
        }

        contentItem: Column {
            width: 400

            Item {
                width: parent.width
                height: 22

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
                height: 46

                Rectangle {
                    anchors.centerIn: parent
                    width: 44
                    height: 44
                    radius: 22
                    color: Theme.dangerSoft
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.cinnabar, 0.25)

                    Text {
                        anchors.centerIn: parent
                        text: "移"
                        color: Theme.cinnabar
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
                text: "把「" + page.removeTargetName + "」移出名单？"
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
                text: "移出后不再参与抽签，已抽中的记录与历史仍会保留。"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                wrapMode: Text.WordWrap
                lineHeight: 1.4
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
                    label: "取消"
                    onClicked: removeDialog.reject()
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
                    label: "移出名单"
                    destructive: true
                    onClicked: removeDialog.accept()
                }
            }
        }

        onAccepted: backendBridge.removeParticipant(page.removeTargetId)
    }

    // 导入结果提示（成功/失败都由真实返回值决定）；深墨胶囊浮在浅色画布上更醒目
    Rectangle {
        id: toast

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 26
        width: Math.min(page.width - 48, statusLabel.implicitWidth + 44)
        height: 40
        radius: 20
        color: page.statusFailed ? Theme.cinnabar : Theme.ink
        border.width: 1
        border.color: page.statusFailed ? Theme.withAlpha(Theme.white, 0.18)
                                       : Theme.withAlpha(Theme.gold, 0.55)
        visible: page.statusMessage.length > 0
        z: 80

        Text {
            id: statusLabel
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

    Timer {
        id: statusTimer
        interval: 2800
        repeat: false
        onTriggered: page.statusMessage = ""
    }

    // ─────────────────────────────────────────────────────────────
    // 局部组件
    // ─────────────────────────────────────────────────────────────
    component StatCell: Column {
        id: cell
        property int cellWidth: 76
        property string value: ""
        property string label: ""
        property color valueColor: Theme.textPrimary

        width: cellWidth
        spacing: 4

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cell.value
            color: cell.valueColor
            font.family: Theme.fontFamily
            font.pixelSize: 20
            font.weight: Font.Bold
            elide: Text.ElideRight
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cell.label
            color: Theme.textTertiary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontMicro
        }
    }

    component StatDivider: Rectangle {
        width: 1
        height: 28
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        color: Theme.divider
    }

    component InitialAvatar: Item {
        id: avatar

        property string initial: "?"
        property int tone: 0
        property int size: 42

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

        SpringValue {
            id: pressSpring
            target: mouse.pressed && button.enabled
                    ? 0.96
                    : (mouse.containsMouse && button.enabled ? 1.015 : 1.0)
            response: Theme.springResponseButton
            dampingFraction: Theme.springDampingButton
            reduceMotion: backendBridge.motionEnabled === false
        }

        scale: pressSpring.value

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        // 主按钮青玉柔影：轻浮在浅色画布上
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 3
            anchors.bottomMargin: -3
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            radius: Theme.radiusButton + 1
            color: Theme.withAlpha(Theme.primaryPressed, 0.22)
            visible: button.primary && button.enabled
            z: -1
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

        // 顶部玻璃高光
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
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: button.text
            color: button.primary ? Theme.onHero : Theme.primary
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

    component DialogActionButton: Item {
        id: button

        property string label: ""
        property bool destructive: false
        signal clicked()

        SpringValue {
            id: pressSpring
            target: mouse.pressed ? 0.96 : 1.0
            response: Theme.springResponseButton
            dampingFraction: Theme.springDampingButton
            reduceMotion: backendBridge.motionEnabled === false
        }

        scale: pressSpring.value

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
            color: button.destructive ? Theme.danger : Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.weight: button.destructive ? Font.DemiBold : Font.Normal
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }
}
