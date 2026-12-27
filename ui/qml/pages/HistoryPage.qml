import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import ".."
import "../components"

/*!
    历史记录页 · V1.3.0「iOS 现代艺术 / Liquid Glass」。
    - 异步加载：优先 backendBridge.requestHistory(requestId) + historyReady 信号，
      后端未提供异步接口（旧后端 / 桩环境）或超时未回包时自动回退 getHistory() 同步读取
    - 顶部历史概览：总记录数、今日记录、覆盖人数、最近一次时间全部由记录实时计算
    - 时间轴式行卡片：左侧日期轨道 + 渐变头像 + 姓名 + 序号 + 已选中徽标 + 完整时间
    - 保留清空历史确认、刷新与空状态；空状态给出「去抽一次」入口
    - 性能：ListView 动态 cacheBuffer（默认 500，滚动 / flick 中提升到 2000），
      reuseItems: true；delegate 只读刷新时算好的字段，滚动 / 重建行不调用重型 JS
*/
Item {
    id: page

    anchors.fill: parent

    property var records: []
    property int todayCount: 0
    readonly property bool reducedMotion: (typeof backendBridge !== "undefined" && backendBridge)
                                         ? backendBridge.motionEnabled === false : false
    property int uniqueCount: 0
    property string latestLabel: "—"
    // 异步历史加载态：仅首屏 / 无数据时显示骨架；有旧数据时保留列表并在标题区显示同步提示
    property bool loading: false
    property string activeRequestId: ""
    property int requestSerial: 0

    readonly property int recordCount: records.length

    // 触发一次刷新：有异步接口走异步（带超时回退），否则直接同步读取
    function refresh() {
        if (typeof backendBridge.requestHistory === "function"
                && typeof backendBridge.historyReady !== "undefined") {
            requestSerial += 1
            activeRequestId = "history-" + requestSerial
            loading = true
            fallbackTimer.restart()
            backendBridge.requestHistory(activeRequestId)
            return
        }
        loadSync()
    }

    // 旧后端 / 异步不可用时的同步回退
    function loadSync() {
        fallbackTimer.stop()
        activeRequestId = ""
        loading = false
        applyHistory(backendBridge.getHistory())
    }

    // 把原始历史记录整理成 delegate 直接可读的字段（头像首字、时间拆分、序号、配色）
    function applyHistory(source) {
        var list = source || []
        var decorated = []
        var today = todayString()
        var yesterday = yesterdayString()
        var uniqueMap = {}
        var unique = 0
        var todayCounter = 0
        var total = list.length

        for (var i = 0; i < total; ++i) {
            var item = list[i]
            var name = String(item.name || "")
            var time = String(item.time || "")
            var parts = splitTime(time, today, yesterday)

            if (parts.isToday)
                todayCounter += 1
            if (!uniqueMap["n:" + name]) {
                uniqueMap["n:" + name] = true
                unique += 1
            }

            decorated.push({
                "name": name,
                "time": time,
                "seq": pad4(total - i),
                "initial": initialOf(name),
                "tone": toneOf(name),
                "dayLabel": parts.dayLabel,
                "isToday": parts.isToday
            })
        }

        records = decorated
        todayCount = todayCounter
        uniqueCount = unique
        latestLabel = decorated.length > 0 ? shortTime(decorated[0].time) : "—"
        loading = false
    }

    function pad2(value) {
        return value < 10 ? "0" + value : String(value)
    }

    function pad4(value) {
        var text = String(value)
        while (text.length < 4)
            text = "0" + text
        return text
    }

    function todayString() {
        var now = new Date()
        return now.getFullYear() + "-" + pad2(now.getMonth() + 1) + "-" + pad2(now.getDate())
    }

    function yesterdayString() {
        var day = new Date()
        day.setDate(day.getDate() - 1)
        return day.getFullYear() + "-" + pad2(day.getMonth() + 1) + "-" + pad2(day.getDate())
    }

    // 后端时间格式为 yyyy-MM-dd HH:mm:ss；异常格式回退为原样展示
    function splitTime(raw, today, yesterday) {
        var text = String(raw || "")
        var match = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})/.exec(text)
        if (match) {
            var dateText = match[1] + "-" + match[2] + "-" + match[3]
            var isToday = dateText === today
            var dayLabel = isToday ? "今天"
                         : (dateText === yesterday ? "昨天"
                         : match[2] + "-" + match[3])
            return {
                "dayLabel": dayLabel,
                "isToday": isToday
            }
        }
        return {
            "dayLabel": "记录",
            "isToday": false
        }
    }

    // 最近一次：取 MM-DD HH:mm 短格式，保留完整日期语义
    function shortTime(raw) {
        var text = String(raw || "")
        var match = /^\d{4}-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})/.exec(text)
        if (match)
            return match[1] + "-" + match[2] + " " + match[3] + ":" + match[4]
        return text.length > 0 ? text : "—"
    }

    function initialOf(name) {
        if (!name || name.length === 0)
            return "签"
        return name.charAt(0)
    }

    function toneOf(name) {
        if (!name || name.length === 0)
            return 0
        return Math.abs(name.charCodeAt(0)) % 4
    }

    function goDraw() {
        if (Window.window && typeof Window.window.navigate === "function")
            Window.window.navigate(0)
    }

    Component.onCompleted: refresh()

    Connections {
        target: backendBridge

        function onHistoryUpdated() {
            page.refresh()
        }
    }

    // 仅在后端提供 historyReady 信号时连接，旧后端 / 桩环境不产生运行时告警
    Connections {
        target: (typeof backendBridge !== "undefined" && backendBridge
                 && typeof backendBridge.historyReady !== "undefined") ? backendBridge : null

        function onHistoryReady(requestId, history) {
            if (requestId !== page.activeRequestId)
                return
            fallbackTimer.stop()
            page.activeRequestId = ""
            page.applyHistory(history)
        }
    }

    // 异步请求超时兜底：后端未回包时用 getHistory() 同步读取，避免永远停在骨架屏
    Timer {
        id: fallbackTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (page.loading)
                page.loadSync()
        }
    }

    // 页面重新显示时再取一次：结果弹窗刚关闭就切过来也能看到最新记录
    onVisibleChanged: {
        if (visible)
            refresh()
    }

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
                title: "历史"
                subtitle: "每一次选择，都值得被记住"
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                // 已有旧数据时的轻量同步提示（不打断列表）
                Row {
                    visible: page.loading && page.recordCount > 0
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 6
                        height: 6
                        radius: 3
                        color: Theme.primary

                        SequentialAnimation on opacity {
                            running: parent.visible && !page.reducedMotion
                            loops: Animation.Infinite
                            NumberAnimation { from: 0.35; to: 1.0; duration: 520; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 1.0; to: 0.35; duration: 520; easing.type: Easing.InOutSine }
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "同步中…"
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontMicro
                    }
                }

                Rectangle {
                    id: clearButton

                    width: clearLabel.implicitWidth + 30
                    height: 32
                    radius: 16
                    enabled: page.recordCount > 0
                    opacity: enabled ? 1.0 : 0.45
                    color: clearMouse.containsMouse && enabled ? Theme.dangerSoft : Theme.surface
                    border.width: 1
                    border.color: clearMouse.containsMouse && enabled
                                  ? Theme.withAlpha(Theme.danger, 0.30)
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

                    Text {
                        id: clearLabel
                        anchors.centerIn: parent
                        text: "抹除历史"
                        color: clearMouse.containsMouse && clearButton.enabled
                               ? Theme.danger : Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        font.weight: Font.DemiBold
                    }

                    MouseArea {
                        id: clearMouse
                        objectName: "clearHistoryButton"
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: clearButton.enabled
                                     ? Qt.PointingHandCursor
                                     : Qt.ArrowCursor
                        onClicked: {
                            if (clearButton.enabled)
                                clearDialog.open()
                        }
                    }
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 历史概览：浅色玻璃卡 + 青玉徽记 + 今日 / 覆盖 / 最近一次
        // ─────────────────────────────────────────────────────────
        GlassPanel {
            id: overview
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            padding: 18
            radius: Theme.radiusCard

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
                        text: "史"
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
                            text: "历史足迹"
                            color: Theme.goldText
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontMicro
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.8
                        }
                    }

                    Text {
                        width: parent.width
                        text: "共 " + page.recordCount + " 条记录"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 25
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: "保留最近 10000 条记录 · 只存在本机"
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

                    HistoryStat {
                        cellWidth: 76
                        value: String(page.todayCount)
                        label: "今日记录"
                        valueColor: Theme.primary
                    }

                    StatDivider {}

                    HistoryStat {
                        cellWidth: 76
                        value: String(page.uniqueCount)
                        label: "覆盖人数"
                    }

                    StatDivider {}

                    HistoryStat {
                        cellWidth: 120
                        value: page.latestLabel
                        label: "最近一次"
                        valueColor: Theme.goldText
                    }
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 时间轴列表 / 加载骨架 / 空状态
        // ─────────────────────────────────────────────────────────
        Item {
            id: listArea
            anchors.top: overview.bottom
            anchors.topMargin: 14
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            ListView {
                id: listView
                anchors.fill: parent
                visible: page.recordCount > 0
                clip: true
                spacing: 8
                // 动态缓存：静止 500、滚动 / flick 2000，结束回落；默认开启行复用
                cacheBuffer: 500
                onFlickStarted: cacheBuffer = 2000
                onFlickEnded: cacheBuffer = 500
                onMovementStarted: cacheBuffer = 2000
                onMovementEnded: cacheBuffer = 500
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true
                model: page.records

                ScrollBar.vertical: AppScrollBar {
                    policy: ScrollBar.AsNeeded
                }

                add: Transition {
                    NumberAnimation {
                        property: "opacity"
                        from: 0
                        to: 1
                        duration: Theme.durationNormal
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        property: "y"
                        from: 8
                        to: 0
                        duration: Theme.durationNormal
                        easing.type: Easing.OutCubic
                    }
                }

                delegate: RowLayout {
                    id: row

                    width: ListView.view ? ListView.view.width : 0
                    height: 66
                    spacing: 10

                    // 时间轴轨道：连续细线 + 节点 + 日期标签
                    Item {
                        Layout.preferredWidth: 58
                        Layout.fillHeight: true

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 0
                            width: 1
                            height: parent.height
                            color: Theme.divider
                        }

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 11
                            width: 9
                            height: 9
                            radius: 4.5
                            color: modelData.isToday ? Theme.gold : Theme.primary
                            border.width: 2
                            border.color: Theme.surface
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 27
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData.dayLabel
                            color: modelData.isToday ? Theme.primary : Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }

                    Rectangle {
                        id: card

                        Layout.fillWidth: true
                        Layout.preferredHeight: 66
                        Layout.alignment: Qt.AlignVCenter
                        radius: Theme.radiusListCard
                        color: cardHover.hovered ? Theme.surfaceHover : Theme.surface
                        // 1px 描边替代投影：列表滚动时不再额外开图层
                        border.width: 1
                        border.color: cardHover.hovered
                                      ? Theme.withAlpha(Theme.primary, 0.32)
                                      : Theme.hairline

                        // 悬停跟踪：卡片无点击行为，只用 HoverHandler 做视觉反馈
                        HoverHandler {
                            id: cardHover
                        }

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

                        SpringValue {
                            id: avatarSpring
                            target: cardHover.hovered ? 1.06 : 1.0
                            response: Theme.springResponseList
                            dampingFraction: Theme.springDampingList
                            reduceMotion: page.reducedMotion
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            InitialAvatar {
                                Layout.alignment: Qt.AlignVCenter
                                size: 38
                                initial: modelData.initial
                                tone: modelData.tone
                                scale: avatarSpring.value
                            }

                            Column {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 3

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

                                    Text {
                                        text: "#" + modelData.seq
                                        color: Theme.goldText
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 0.6
                                    }

                                    Text {
                                        text: "中签记录"
                                        color: Theme.textSecondary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                    }
                                }
                            }

                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                height: 22
                                width: selectedLabel.implicitWidth + 16
                                radius: 11
                                color: Theme.primarySoft
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.primary, 0.14)

                                Text {
                                    id: selectedLabel
                                    anchors.centerIn: parent
                                    text: "已选中"
                                    color: Theme.primary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: 132
                                text: modelData.time
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontMicro
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }

            // 加载骨架：首次加载 / 清空后重新加载且当前无数据时显示
            Item {
                id: loadingState
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: loadingColumn.implicitHeight
                visible: page.loading && page.recordCount === 0

                SequentialAnimation on opacity {
                    running: loadingState.visible && !page.reducedMotion
                    loops: Animation.Infinite
                    NumberAnimation { from: 0.58; to: 1.0; duration: 640; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.0; to: 0.58; duration: 640; easing.type: Easing.InOutSine }
                }

                Column {
                    id: loadingColumn
                    width: parent.width
                    spacing: 8

                    Row {
                        height: 24
                        spacing: 8

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6
                            height: 6
                            radius: 3
                            color: Theme.primary
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "正在读取历史记录…"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            font.weight: Font.DemiBold
                        }
                    }

                    Repeater {
                        model: 4

                        delegate: Rectangle {
                            width: loadingColumn.width
                            height: 66
                            radius: Theme.radiusListCard
                            color: Theme.surface
                            border.width: 1
                            border.color: Theme.hairline

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 12

                                Rectangle {
                                    Layout.preferredWidth: 38
                                    Layout.preferredHeight: 38
                                    Layout.alignment: Qt.AlignVCenter
                                    radius: 19
                                    color: Theme.fill
                                }

                                Column {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 7

                                    Rectangle {
                                        width: Math.min(160, parent.width * 0.42)
                                        height: 12
                                        radius: 6
                                        color: Theme.fill
                                    }

                                    Rectangle {
                                        width: Math.min(120, parent.width * 0.32)
                                        height: 10
                                        radius: 5
                                        color: Theme.withAlpha(Theme.fill, 0.72)
                                    }
                                }

                                Rectangle {
                                    Layout.preferredWidth: 58
                                    Layout.preferredHeight: 20
                                    Layout.alignment: Qt.AlignVCenter
                                    radius: 10
                                    color: Theme.fill
                                }

                                Rectangle {
                                    Layout.preferredWidth: 118
                                    Layout.preferredHeight: 10
                                    Layout.alignment: Qt.AlignVCenter
                                    radius: 5
                                    color: Theme.fill
                                }
                            }
                        }
                    }
                }
            }

            // 空状态：时钟线稿 + 引导去抽一次（玻璃浮卡）
            GlassPanel {
                id: emptyState
                anchors.centerIn: parent
                width: Math.min(430, listArea.width - 40)
                padding: 26
                visible: !page.loading && page.recordCount === 0

                Column {
                    width: parent.width
                    spacing: 0

                    Canvas {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 104
                        height: 104
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        Component.onCompleted: requestPaint()

                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)

                            var cx = width / 2
                            var cy = height / 2
                            var radius = 36
                            var pi2 = Math.PI * 2

                            var halo = ctx.createRadialGradient(cx, cy, 4, cx, cy, 52)
                            halo.addColorStop(0, "rgba(184,148,63,0.22)")
                            halo.addColorStop(0.62, "rgba(45,125,110,0.10)")
                            halo.addColorStop(1, "rgba(45,125,110,0)")
                            ctx.fillStyle = halo
                            ctx.beginPath()
                            ctx.arc(cx, cy, 52, 0, pi2)
                            ctx.fill()

                            ctx.strokeStyle = "rgba(184,148,63,0.72)"
                            ctx.lineWidth = 1.8
                            ctx.lineCap = "round"
                            ctx.beginPath()
                            ctx.arc(cx, cy, radius, 0, pi2)
                            ctx.stroke()

                            for (var i = 0; i < 12; ++i) {
                                var a = i * Math.PI / 6
                                var inner = (i % 3 === 0) ? radius - 7 : radius - 4
                                ctx.strokeStyle = (i % 3 === 0)
                                                 ? "rgba(184,148,63,0.78)"
                                                 : "rgba(184,148,63,0.32)"
                                ctx.lineWidth = (i % 3 === 0) ? 1.6 : 1
                                ctx.beginPath()
                                ctx.moveTo(cx + Math.cos(a) * inner,
                                           cy + Math.sin(a) * inner)
                                ctx.lineTo(cx + Math.cos(a) * (radius - 1),
                                           cy + Math.sin(a) * (radius - 1))
                                ctx.stroke()
                            }

                            ctx.strokeStyle = String(Theme.primary)
                            ctx.lineWidth = 3
                            ctx.lineCap = "round"
                            ctx.beginPath()
                            ctx.moveTo(cx, cy)
                            ctx.lineTo(cx, cy - 19)
                            ctx.moveTo(cx, cy)
                            ctx.lineTo(cx + 13, cy + 7)
                            ctx.stroke()

                            ctx.beginPath()
                            ctx.arc(cx, cy, 3.2, 0, pi2)
                            ctx.fillStyle = String(Theme.cinnabar)
                            ctx.fill()
                        }
                    }

                    Item { width: 1; height: 10 }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "还没有抽取记录"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }

                    Item { width: 1; height: 6 }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "抽过一次之后，结果就会留在这里"
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                    }

                    Item { width: 1; height: 16 }

                    PrimaryButton {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 148
                        height: 44
                        text: "去抽一次"
                        onClicked: page.goDraw()
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 清空历史确认（玻璃弹窗）
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: clearDialog

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 380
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
            width: 380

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
                        text: "抹"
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
                text: "抹除这 " + page.recordCount + " 条记录？"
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
                text: "只清除抽取历史；名单、防连抽状态与自定义转盘不受影响，记录删掉就找不回来了。"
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
                    onClicked: clearDialog.reject()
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
                    label: "抹除"
                    destructive: true
                    onClicked: clearDialog.accept()
                }
            }
        }

        onAccepted: backendBridge.clearHistory()
    }

    // ─────────────────────────────────────────────────────────────
    // 局部组件
    // ─────────────────────────────────────────────────────────────
    component HistoryStat: Item {
        id: cell

        property int cellWidth: 76
        property string value: ""
        property string label: ""
        property color valueColor: Theme.textPrimary

        width: cellWidth
        height: 46

        Text {
            anchors.top: parent.top
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cell.value
            color: cell.valueColor
            font.family: Theme.fontFamily
            font.pixelSize: cell.value.length > 6 ? 15 : 20
            font.weight: Font.Bold
            elide: Text.ElideRight
        }

        Text {
            anchors.bottom: parent.bottom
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

        property string initial: "签"
        property int tone: 0
        property int size: 38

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
            reduceMotion: page.reducedMotion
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
