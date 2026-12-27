import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import ".."
import "../components"

/*!
    历史记录页 · V1.2.8「墨玉金签」。
    - 顶部历史概览：总记录数、今日记录、覆盖人数、最近一次时间全部由记录实时计算
    - 时间轴式行卡片：左侧日期轨道 + 渐变头像 + 姓名 + 已选中徽标 + 完整时间
    - 保留清空历史确认、刷新与空状态；空状态给出「去抽一次」入口
    - delegate 只读刷新时算好的字段，滚动 / 重建行不调用重型 JS
*/
Item {
    id: page

    anchors.fill: parent

    property var records: []
    property int todayCount: 0
    property int uniqueCount: 0
    property string latestLabel: "—"

    readonly property int recordCount: records.length

    function refresh() {
        var source = backendBridge.getHistory()
        var decorated = []
        var today = todayString()
        var yesterday = yesterdayString()
        var uniqueMap = {}
        var unique = 0
        var todayCounter = 0

        // 头像首字、时间拆分、日期标签与配色在刷数据时算好一次，delegate 只读字段
        for (var i = 0; i < source.length; ++i) {
            var item = source[i]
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
    }

    function pad2(value) {
        return value < 10 ? "0" + value : String(value)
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

                Rectangle {
                    id: clearButton

                    width: clearLabel.implicitWidth + 28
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
        // 历史概览：深墨 hero + 今日 / 覆盖 / 最近一次
        // ─────────────────────────────────────────────────────────
        Rectangle {
            id: overview
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 104
            radius: 20
            gradient: Theme.heroGradient
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.42)
            clip: true

            Canvas {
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
                        ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.14)"
                                                     : "rgba(231,189,121,0.06)"
                        ctx.stroke()
                    }
                    ctx.restore()

                    ctx.save()
                    ctx.translate(0, height)
                    for (var arc = 0; arc < 2; ++arc) {
                        ctx.beginPath()
                        ctx.arc(0, 0, 64 + arc * 30, Math.PI * 1.25, Math.PI * 1.85)
                        ctx.lineWidth = 1
                        ctx.strokeStyle = "rgba(47,145,124,0.16)"
                        ctx.stroke()
                    }
                    ctx.restore()
                }
            }

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12

                Rectangle {
                    width: 46
                    height: 46
                    radius: 14
                    color: Theme.withAlpha(Theme.goldBright, 0.14)
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.goldBright, 0.55)

                    Text {
                        anchors.centerIn: parent
                        text: "史"
                        color: Theme.goldBright
                        font.family: Theme.fontFamily
                        font.pixelSize: 20
                        font.weight: Font.Bold
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3

                    Text {
                        text: "历史足迹"
                        color: Theme.goldBright
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontMicro
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.6
                    }

                    Text {
                        text: "共 " + page.recordCount + " 条记录"
                        color: Theme.onHero
                        font.family: Theme.fontFamily
                        font.pixelSize: 25
                        font.weight: Font.Bold
                    }

                    Text {
                        text: "保留最近 10000 条记录 · 只存在本机"
                        color: Theme.onHeroFaint
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontMicro
                    }
                }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                height: 46
                spacing: 0

                HistoryStat {
                    cellWidth: 76
                    value: String(page.todayCount)
                    label: "今日记录"
                }

                Rectangle {
                    width: 1
                    height: 28
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.withAlpha(Theme.onHero, 0.14)
                }

                HistoryStat {
                    cellWidth: 76
                    value: String(page.uniqueCount)
                    label: "覆盖人数"
                }

                Rectangle {
                    width: 1
                    height: 28
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.withAlpha(Theme.onHero, 0.14)
                }

                HistoryStat {
                    cellWidth: 116
                    value: page.latestLabel
                    label: "最近一次"
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 时间轴列表 / 空状态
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
                cacheBuffer: 2000
                boundsBehavior: Flickable.StopAtBounds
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
                                      ? Theme.borderStrong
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

                                Text {
                                    width: parent.width
                                    text: "中签记录"
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                    elide: Text.ElideRight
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

            // 空状态：时钟线稿 + 引导去抽一次
            Item {
                id: emptyState
                anchors.centerIn: parent
                width: Math.min(420, listArea.width - 40)
                height: emptyColumn.implicitHeight
                visible: page.recordCount === 0

                Column {
                    id: emptyColumn
                    width: parent.width
                    spacing: 0

                    Canvas {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 124
                        height: 124
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        Component.onCompleted: requestPaint()

                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)

                            var cx = width / 2
                            var cy = height / 2
                            var radius = 42
                            var pi2 = Math.PI * 2

                            var halo = ctx.createRadialGradient(cx, cy, 4, cx, cy, 62)
                            halo.addColorStop(0, "rgba(231,189,121,0.20)")
                            halo.addColorStop(0.62, "rgba(30,110,99,0.10)")
                            halo.addColorStop(1, "rgba(30,110,99,0)")
                            ctx.fillStyle = halo
                            ctx.beginPath()
                            ctx.arc(cx, cy, 62, 0, pi2)
                            ctx.fill()

                            ctx.strokeStyle = "rgba(192,143,75,0.65)"
                            ctx.lineWidth = 1.8
                            ctx.lineCap = "round"
                            ctx.beginPath()
                            ctx.arc(cx, cy, radius, 0, pi2)
                            ctx.stroke()

                            for (var i = 0; i < 12; ++i) {
                                var a = i * Math.PI / 6
                                var inner = (i % 3 === 0) ? radius - 8 : radius - 4
                                ctx.strokeStyle = (i % 3 === 0)
                                                 ? "rgba(192,143,75,0.70)"
                                                 : "rgba(192,143,75,0.30)"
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
                            ctx.lineTo(cx, cy - 22)
                            ctx.moveTo(cx, cy)
                            ctx.lineTo(cx + 15, cy + 8)
                            ctx.stroke()

                            ctx.beginPath()
                            ctx.arc(cx, cy, 3.4, 0, pi2)
                            ctx.fillStyle = String(Theme.cinnabar)
                            ctx.fill()
                        }
                    }

                    Item { width: 1; height: 12 }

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
    // 清空历史确认
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: clearDialog

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 380
        padding: 0

        background: Rectangle {
            radius: Theme.radiusDialog
            color: Theme.surface
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.38)
        }

        contentItem: Column {
            width: 380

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

        width: cellWidth
        height: 46

        Text {
            anchors.top: parent.top
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cell.value
            color: Theme.onHero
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
            color: Theme.onHeroMuted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontMicro
        }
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

        scale: mouse.pressed ? 0.96 : 1.0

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
