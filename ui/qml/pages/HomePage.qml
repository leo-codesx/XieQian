import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import ".."
import "../components"

/*!
    抽奖主页面 · 墨玉金签。
    - 深墨绿「签运舞台」：极光/星点/同心金环/转盘光晕与轨道；规则 chip 做玻璃金边
    - 转盘保留同级功能：转盘切换、规则、空状态占位扇区、Space 快捷键、防连抽置灰、
      自定义转盘右键/长按删除、抽奖结果锁
    - 自定义转盘由 backendBridge.drawCustomOption() 用后端系统随机源抽取并写入历史/审计
    - 底部状态与「开启好签」主 CTA 保持原有功能
*/
Item {
    id: page

    anchors.fill: parent

    // 空字符串表示默认名单转盘，其余为持久化的自定义转盘名
    property string wheelKey: ""
    property var rosterOptions: []
    property var rosterWeights: []
    // 与 rosterOptions 一一对应的参与者 ID，WheelItem 用它向后端查询实时权重
    property var rosterIds: []
    // 与 rosterOptions 一一对应的“已中签”标记，用于置灰扇区
    property var rosterDrawn: []
    property int pendingIndex: -1
    property string deleteTargetName: ""

    // 第 0 项固定为名单转盘，其余为持久化的自定义转盘
    readonly property var wheelChoices: {
        var list = [{ "name": "默认转盘", "options": [], "custom": false }]
        var wheels = backendBridge.customWheels
        for (var i = 0; i < wheels.length; ++i) {
            list.push({ "name": wheels[i].name,
                        "options": wheels[i].options,
                        "custom": true })
        }
        return list
    }

    // 选择以名称而不是下标记录：转盘列表增删后下标会错位，名字始终能对上
    readonly property int selectedWheel: {
        if (wheelKey.length === 0)
            return 0
        for (var i = 1; i < wheelChoices.length; ++i) {
            if (wheelChoices[i].name === wheelKey)
                return i
        }
        return 0
    }

    readonly property bool customWheel: selectedWheel > 0
    readonly property string wheelName: customWheel
                                        ? wheelChoices[selectedWheel].name
                                        : "默认转盘"
    readonly property var wheelOptions: customWheel
                                        ? wheelChoices[selectedWheel].options
                                        : rosterOptions
    // 默认转盘按后端给出的“有效权重”分配扇区；自定义转盘的选项没有权重，均分
    readonly property var wheelWeights: customWheel ? [] : rosterWeights
    readonly property var wheelIds: customWheel ? [] : rosterIds
    // 只有“防连抽”策略才把已中签者置灰，其它策略下不显示这一状态
    readonly property var wheelDimmed: (customWheel || backendBridge.drawStrategy !== 1)
                                       ? [] : rosterDrawn
    // 名单/选项为空时喂给转盘一组占位扇区，保持“签运”预览观感。
    // 这只是数据，不是绘制兜底：WheelItem.onPaint 对“真的没有标签”仍会提前 return。
    readonly property var wheelPlaceholderOptions: [
        "上上签", "好运", "如愿", "惊喜", "欢喜", "顺遂", "圆满", "相逢"
    ]

    readonly property string strategyName: {
        var names = ["等概率", "防连抽", "加权"]
        var index = Math.max(0, Math.min(2, backendBridge.drawStrategy))
        return names[index]
    }
    readonly property string rulesSummary: backendBridge.drawCount + " 人 · " + strategyName

    property bool busy: false
    // 抽奖期间名单刷新要延后：开奖后的权重变化会改写扇区宽度，
    // 旋转中重绘盘面会让指针落点与中奖者错位
    property bool rosterRefreshPending: false
    // 抽奖全程锁：点击开始到结果弹窗关闭之间为 true，供 Main 禁用导航与重复点击
    property bool drawLock: false
    readonly property bool isDrawing: drawLock
    // 抽取结果由 startDraw() 同步获取，期间忽略后端信号，避免动画未开始就弹出结果
    property bool capturingWinners: false
    property var lastWinners: []
    property var pendingWinners: []

    readonly property bool isEmpty: customWheel ? wheelOptions.length === 0
                                                : rosterOptions.length === 0
    readonly property string wheelHint: {
        var base = customWheel ? "把选项交给运气" : "把名字交给运气"
        if (isEmpty)
            return base + (customWheel ? " · 先给转盘添几个选项" : " · 先导入一份名单")
        return base + " · "
                + (customWheel
                   ? "选项 " + wheelOptions.length + " 个"
                   : "名单 " + rosterOptions.length + " 人")
                + (customWheel ? " · 右键或长按标签可删除" : "")
    }
    readonly property bool animationEnabled: backendBridge.motionEnabled
    // 供 Shortcut 等非 Item 对象使用：直接写 Window.window 会解析到 Shortcut 自身，
    // 运行时报 “Window.window only supports types derived from Item”
    readonly property var hostWindow: Window.window

    signal importRosterRequested()

    function refreshRosterOptions() {
        var list = []
        var weights = []
        var ids = []
        var drawn = []
        var participants = backendBridge.getParticipantsWithStatus()
        for (var i = 0; i < participants.length; ++i) {
            if (participants[i].enabled) {
                list.push(String(participants[i].name))
                ids.push(String(participants[i].id))
                // 直接向后端查询有效权重：等概率恒为 1，防连抽给已中签者 0，
                // 加权策略下取静态权重，保证扇区宽度就是真实中奖概率
                var weight = Number(backendBridge.getEffectiveWeight(String(participants[i].id)))
                weights.push(isFinite(weight) && weight >= 0 ? weight : 0)
                drawn.push(participants[i].isDrawn === true)
            }
        }
        rosterOptions = list
        rosterWeights = weights
        rosterIds = ids
        rosterDrawn = drawn
    }

    function selectWheel(index) {
        if (index <= 0 || index >= wheelChoices.length) {
            wheelKey = ""
            backendBridge.setLastSelectedWheel("")
            return
        }
        wheelKey = wheelChoices[index].name
        backendBridge.setLastSelectedWheel(wheelKey)
    }

    function activateWheel(name) {
        // 名字先记下，列表刷新后 selectedWheel 会自动命中；已删除的名字则回落到默认转盘
        wheelKey = String(name)
        backendBridge.setLastSelectedWheel(wheelKey)
    }

    function optionIndexOf(name) {
        for (var i = 0; i < wheelOptions.length; ++i) {
            if (String(wheelOptions[i]) === name)
                return i
        }
        return -1
    }

    function requestDeleteWheel(name) {
        if (!name || String(name).length === 0)
            return
        deleteTargetName = String(name)
        deleteWheelDialog.open()
    }

    function confirmDeleteWheel() {
        var name = deleteTargetName
        deleteTargetName = ""
        if (name.length === 0)
            return

        if (backendBridge.removeCustomWheel(name) && wheelKey === name) {
            wheelKey = ""
            backendBridge.setLastSelectedWheel("")
        }
    }

    function startDraw() {
        if (busy || isEmpty)
            return

        busy = true
        drawLock = true
        lastWinners = []
        pendingWinners = []
        pendingIndex = -1

        if (animationEnabled && Window.window && typeof Window.window.playSpin === "function")
            Window.window.playSpin()

        if (customWheel) {
            if (wheelOptions.length === 0) {
                busy = false
                drawLock = false
                return
            }

            // 自定义转盘：后端用系统随机源抽出一个选项，并写入历史/审计；
            // 前端只负责把指针停到对应扇区，中奖选项完全由后端系统随机源决定
            var picked = String(backendBridge.drawCustomOption(wheelOptions))
            if (picked.length === 0) {
                busy = false
                drawLock = false
                return
            }
            pendingWinners = [picked]
            pendingIndex = optionIndexOf(picked)
            // 结果已由后端落盘；选项名一定来自 wheelOptions，这里只兜底落点下标
            if (pendingIndex < 0)
                pendingIndex = 0
        } else {
            // 名单转盘：先取中奖者，再按中奖者在当前选项中的位置计算落点
            capturingWinners = true
            var winners
            if (backendBridge.drawCount > 1)
                winners = normalizeWinners(backendBridge.drawMultipleWinners())
            else
                winners = normalizeWinners(backendBridge.drawWinner())
            capturingWinners = false

            if (winners.length === 0) {
                busy = false
                drawLock = false
                return
            }

            pendingWinners = winners
            pendingIndex = optionIndexOf(winners[0])
            // 落点兜底：中奖结果仍以后端返回为准，这里只保证指针有一个合法目标
            if (pendingIndex < 0)
                pendingIndex = 0
        }

        wheelItem.startSpin(pendingIndex)
        if (!animationEnabled) {
            page.finishDraw()
            return
        }
        safetyTimer.restart()
    }

    function normalizeWinners(names) {
        var list = []
        if (names !== undefined && names !== null) {
            if (typeof names === "string") {
                if (names.length > 0)
                    list.push(names)
            } else {
                for (var i = 0; i < names.length; ++i) {
                    var name = String(names[i])
                    if (name.length > 0)
                        list.push(name)
                }
            }
        }
        return list
    }

    function handleWinners(names) {
        if (capturingWinners)
            return

        var list = normalizeWinners(names)
        pendingWinners = list

        if (!busy) {
            lastWinners = list
            return
        }

        finishDraw()
    }

    function finishDraw() {
        if (!busy)
            return

        busy = false
        lastWinners = pendingWinners
        pendingWinners = []
        pendingIndex = -1
        safetyTimer.stop()

        if (rosterRefreshPending) {
            rosterRefreshPending = false
            refreshRosterOptions()
        }

        // 中奖后有效权重已更新：用最新快照重绘扇区，扇区变窄必须肉眼可见
        if (!customWheel)
            wheelItem.requestWeightsRefresh()

        // 自定义转盘的结果与历史/审计已由后端 drawCustomOption 落盘，这里不再重复写历史
        if (lastWinners.length > 0 && Window.window
                && typeof Window.window.showResult === "function") {
            Window.window.showResult(lastWinners)
        } else {
            drawLock = false
        }
    }

    function endDrawLock() {
        drawLock = false
    }

    function goToImport() {
        importRosterRequested()
        if (Window.window && typeof Window.window.navigate === "function")
            Window.window.navigate(1)
    }

    onIsEmptyChanged: {
        if (isEmpty) {
            busy = false
            drawLock = false
            lastWinners = []
            pendingWinners = []
            if (safetyTimer)
                safetyTimer.stop()
            if (Window.window && typeof Window.window.closeResult === "function")
                Window.window.closeResult()
        }
    }

    Component.onCompleted: {
        refreshRosterOptions()

        var saved = backendBridge.lastSelectedWheel()
        if (saved !== undefined && saved !== null && String(saved).length > 0)
            activateWheel(String(saved))
    }

    // ─────────────────────────────────────────────────────────────
    // 页面布局
    // ─────────────────────────────────────────────────────────────
    Item {
        id: pageContent
        anchors.fill: parent
        anchors.margins: Theme.pagePadding

        // 底部操作区
        Column {
            id: footer
            width: parent.width
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            spacing: 12

            Item {
                width: parent.width
                height: 24

                RowLayout {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Rectangle {
                        id: statusDot
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 7
                        Layout.preferredHeight: 7
                        radius: 3.5
                        color: page.busy
                               ? Theme.gold
                               : (page.isEmpty ? Theme.textTertiary : Theme.primary)

                        // 两个子动画都是 Animator：按 Qt 文档整组会走渲染线程。
                        // 显式写 from/to，避免“运行中不更新属性值”造成下一段起点歧义。
                        SequentialAnimation {
                            running: page.busy
                            loops: Animation.Infinite
                            onStopped: statusDot.opacity = 1.0

                            OpacityAnimator {
                                target: statusDot
                                from: 1.0
                                to: 0.25
                                duration: 480
                                easing.type: Easing.InOutSine
                            }

                            OpacityAnimator {
                                target: statusDot
                                from: 0.25
                                to: 1.0
                                duration: 480
                                easing.type: Easing.InOutSine
                            }
                        }
                    }

                    Rectangle {
                        visible: !page.busy && !page.isEmpty
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 52
                        Layout.preferredHeight: 22
                        radius: 7
                        color: Theme.surface
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.gold, 0.42)

                        Text {
                            anchors.centerIn: parent
                            text: "Space"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 9
                            font.letterSpacing: 1
                        }
                    }

                    Text {
                        Layout.alignment: Qt.AlignVCenter
                        text: page.busy
                              ? "正在为你启封…"
                              : (page.isEmpty
                                 ? (page.customWheel ? "先给转盘添几个选项" : "先导入一份名单吧")
                                 : "一切就绪 · 静候好签")
                        color: Theme.textSecondary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody

                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durationFast
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                    Text {
                        id: importLink
                        visible: page.isEmpty && !page.customWheel
                        Layout.alignment: Qt.AlignVCenter
                        text: "去添加 →"
                        color: Theme.primary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        font.weight: Font.DemiBold
                        scale: importLinkMouse.pressed
                               ? 0.95
                               : (importLinkMouse.containsMouse ? 1.02 : 1.0)

                        // 缩放只影响观感，没有其它绑定读中间值 → 改用渲染线程 Animator
                        Behavior on scale {
                            ScaleAnimator {
                                duration: Theme.durationFast
                                easing.type: Easing.OutCubic
                            }
                        }

                        MouseArea {
                            id: importLinkMouse
                            anchors.fill: parent
                            anchors.margins: -4
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.goToImport()
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: 52

                PrimaryDrawButton {
                    width: 280
                    height: 52
                    anchors.centerIn: parent
                    active: !page.isEmpty && !page.busy
                    pulse: page.animationEnabled
                    label: page.busy ? "正在为你启封…" : "开启好签"
                    onClicked: page.startDraw()
                }
            }
        }

        // ── 签运舞台：深墨绿渐变 + 极光/星点 + 金线角饰 ──
        Rectangle {
            id: stageCard

            readonly property real headerMaxWidth: Math.max(220, Math.min(width * 0.78, width - 420))

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: footer.top
            anchors.bottomMargin: 18
            radius: Theme.radiusCard + 2
            gradient: Theme.heroGradient
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.42)
            clip: true

            // 舞台背景：极光、星点、金线角饰、淡金「签」水印
            Canvas {
                id: stageBackdrop

                anchors.fill: parent
                z: 0

                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                Component.onCompleted: requestPaint()

                onPaint: {
                    if (width <= 0 || height <= 0)
                        return

                    var ctx = getContext("2d")
                    ctx.setTransform(1, 0, 0, 1, 0, 0)
                    ctx.clearRect(0, 0, width, height)

                    var w = width
                    var h = height
                    var maxSide = Math.max(w, h)

                    // 中心青玉极光
                    var jade = ctx.createRadialGradient(w * 0.5, h * 0.60, 0,
                                                        w * 0.5, h * 0.60, maxSide * 0.68)
                    jade.addColorStop(0.0, "rgba(47,145,124,0.26)")
                    jade.addColorStop(0.40, "rgba(30,110,99,0.10)")
                    jade.addColorStop(1.0, "rgba(11,33,31,0)")
                    ctx.fillStyle = jade
                    ctx.fillRect(0, 0, w, h)

                    // 右上鎏金光晕
                    var goldGlow = ctx.createRadialGradient(w * 0.90, h * 0.04, 0,
                                                           w * 0.90, h * 0.04, maxSide * 0.55)
                    goldGlow.addColorStop(0.0, "rgba(231,189,121,0.24)")
                    goldGlow.addColorStop(0.42, "rgba(231,189,121,0.07)")
                    goldGlow.addColorStop(1.0, "rgba(231,189,121,0)")
                    ctx.fillStyle = goldGlow
                    ctx.fillRect(0, 0, w, h)

                    // 左下朱砂微光
                    var cinnabar = ctx.createRadialGradient(w * 0.04, h * 0.98, 0,
                                                            w * 0.04, h * 0.98, maxSide * 0.46)
                    cinnabar.addColorStop(0.0, "rgba(189,71,54,0.16)")
                    cinnabar.addColorStop(0.55, "rgba(189,71,54,0.04)")
                    cinnabar.addColorStop(1.0, "rgba(189,71,54,0)")
                    ctx.fillStyle = cinnabar
                    ctx.fillRect(0, 0, w, h)

                    // 星点：大小与明暗交错，避免深色舞台发死
                    for (var i = 0; i < 52; ++i) {
                        var sx = ((i * 7919 + 61) % 9973) / 9973 * w
                        var sy = ((i * 104729 + 37) % 9967) / 9967 * h
                        var sr = 0.8 + (i % 4) * 0.45
                        ctx.beginPath()
                        ctx.arc(sx, sy, sr, 0, Math.PI * 2)
                        ctx.fillStyle = i % 5 === 0 ? "rgba(231,189,121,0.46)"
                                                    : "rgba(255,248,232,0.20)"
                        ctx.fill()
                    }

                    // 右上同心金线（签筒口沿）
                    ctx.save()
                    ctx.translate(w - 34, 10)
                    for (var ring = 0; ring < 4; ++ring) {
                        ctx.beginPath()
                        ctx.arc(0, 0, 120 + ring * 42, 0, Math.PI * 2)
                        ctx.lineWidth = ring === 0 ? 1.3 : 1.0
                        ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.20)"
                                                     : "rgba(231,189,121,0.08)"
                        ctx.stroke()
                    }
                    ctx.restore()

                    // 左下淡墨弧线
                    ctx.save()
                    ctx.translate(16, h - 10)
                    for (var arc = 0; arc < 3; ++arc) {
                        ctx.beginPath()
                        ctx.arc(0, 0, 110 + arc * 46, Math.PI * 1.04, Math.PI * 1.74)
                        ctx.lineWidth = 1.1
                        ctx.strokeStyle = "rgba(231,189,121,0.10)"
                        ctx.stroke()
                    }
                    ctx.restore()

                    // 右下淡金「签」字水印：克制尺寸，只做纸面暗纹，不抢转盘主体
                    ctx.save()
                    ctx.globalAlpha = 0.045
                    ctx.fillStyle = "#E7BD79"
                    ctx.font = "bold " + Math.round(Math.min(w, h) * 0.34) + "px '" + Theme.fontFamily + "', 'Noto Sans CJK SC', 'WenQuanYi Micro Hei', sans-serif"
                    ctx.textAlign = "right"
                    ctx.textBaseline = "bottom"
                    ctx.fillText("签", w - 42, h - 20)
                    ctx.restore()

                    // 四角金线角饰
                    var inset = 16
                    var len = 24
                    ctx.strokeStyle = "rgba(231,189,121,0.42)"
                    ctx.lineWidth = 1.2
                    ctx.lineCap = "round"
                    var corners = [
                        [inset, inset, 1, 1],
                        [w - inset, inset, -1, 1],
                        [inset, h - inset, 1, -1],
                        [w - inset, h - inset, -1, -1]
                    ]
                    for (var c = 0; c < corners.length; ++c) {
                        var cx0 = corners[c][0]
                        var cy0 = corners[c][1]
                        var dx = corners[c][2]
                        var dy = corners[c][3]
                        ctx.beginPath()
                        ctx.moveTo(cx0 + dx * len, cy0)
                        ctx.lineTo(cx0, cy0)
                        ctx.lineTo(cx0, cy0 + dy * len)
                        ctx.stroke()
                    }
                }
            }

            // 标题、标签组与盘面由 ColumnLayout 排布
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 2
                z: 1

                ColumnLayout {
                    id: stageHeaderColumn

                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    Layout.maximumWidth: stageCard.headerMaxWidth
                    Layout.topMargin: 6
                    spacing: 4

                    // 金色小标：签运舞台
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 16

                        Text {
                            id: stageEyebrow

                            anchors.centerIn: parent
                            text: "签 运 舞 台"
                            color: Theme.goldBright
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontMicro
                            font.weight: Theme.weightDemiBold
                            font.letterSpacing: 3.4
                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: stageEyebrow.left
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            height: 1
                            color: Theme.withAlpha(Theme.goldBright, 0.40)
                        }

                        Rectangle {
                            anchors.left: stageEyebrow.right
                            anchors.leftMargin: 12
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 1
                            color: Theme.withAlpha(Theme.goldBright, 0.40)
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: page.wheelName
                        color: Theme.onHero
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontDisplay
                        font.weight: Font.Bold
                        font.letterSpacing: 2
                        elide: Text.ElideRight
                    }

                    // 横向滚动标签：内容少时整体居中，内容多时在本区域内滑动
                    Flickable {
                        id: wheelTabs

                        visible: page.wheelChoices.length > 1
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: Math.min(wheelTabRow.implicitWidth, stageCard.headerMaxWidth)
                        Layout.preferredHeight: 30
                        contentWidth: wheelTabRow.implicitWidth
                        contentHeight: height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        flickDeceleration: 2600

                        Row {
                            id: wheelTabRow

                            y: 1
                            height: 28
                            spacing: 8

                            Repeater {
                                model: page.wheelChoices

                                delegate: Rectangle {
                                    id: wheelChip

                                    readonly property bool isSelected: index === page.selectedWheel
                                    property bool holdHandled: false

                                    width: Math.min(wheelChipText.implicitWidth + 30, 196)
                                    height: 28
                                    radius: 14
                                    color: Theme.transparent

                                    // 未选中：玻璃金边胶囊
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: parent.radius
                                        color: Theme.withAlpha(Theme.onHero, 0.07)
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.gold, 0.24)
                                        opacity: !wheelChip.isSelected && wheelChipMouse.containsMouse ? 1.0 : 0.0

                                        Behavior on opacity {
                                            OpacityAnimator {
                                                duration: Theme.durationFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }
                                    }

                                    // 选中：鎏金渐变胶囊
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: parent.radius
                                        gradient: Theme.goldGradient
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.goldBright, 0.95)
                                        opacity: wheelChip.isSelected ? 1.0 : 0.0

                                        Behavior on opacity {
                                            OpacityAnimator {
                                                duration: Theme.durationFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            height: 1
                                            color: Theme.withAlpha(Theme.white, 0.55)
                                        }
                                    }

                                    Text {
                                        id: wheelChipText
                                        width: Math.min(implicitWidth, 170)
                                        anchors.centerIn: parent
                                        text: modelData.name
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        color: wheelChip.isSelected
                                               ? Theme.ink
                                               : (wheelChipMouse.containsMouse
                                                  ? Theme.onHero
                                                  : Theme.onHeroMuted)
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 0.3
                                    }

                                    MouseArea {
                                        id: wheelChipMouse
                                        anchors.fill: parent
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor

                                        onPressed: wheelChip.holdHandled = false

                                        onPressAndHold: {
                                            wheelChip.holdHandled = true
                                            if (modelData.custom)
                                                page.requestDeleteWheel(modelData.name)
                                        }

                                        onClicked: function(mouse) {
                                            if (wheelChip.holdHandled)
                                                return

                                            if (mouse.button === Qt.RightButton) {
                                                if (modelData.custom)
                                                    page.requestDeleteWheel(modelData.name)
                                            } else {
                                                page.selectWheel(index)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: page.wheelHint
                        color: Theme.onHeroMuted
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        elide: Text.ElideRight
                    }
                }

                Item {
                    id: stageBody
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // 单一来源：盘面边长只由舞台尺寸决定，width/height 平级派生。
                    // 0.92 留出光晕与轨道空间；WheelItem 只居中锚定，不参与布局计算。
                    readonly property real wheelSide: Math.max(0, Math.min(width, height) * 0.92)

                    // 转盘后方光晕 + 金环轨道 + 刻度
                    Canvas {
                        id: wheelHalo

                        anchors.fill: parent
                        z: 0

                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        Component.onCompleted: requestPaint()

                        onPaint: {
                            if (width <= 0 || height <= 0)
                                return

                            var ctx = getContext("2d")
                            ctx.setTransform(1, 0, 0, 1, 0, 0)
                            ctx.clearRect(0, 0, width, height)

                            var side = stageBody.wheelSide
                            if (side <= 0)
                                return

                            var cx = width / 2
                            var cy = height / 2
                            var r = side / 2
                            var pi2 = Math.PI * 2

                            // 光晕：青玉托底 + 鎏金外晕
                            var glow = ctx.createRadialGradient(cx, cy, r * 0.62, cx, cy, r * 1.42)
                            glow.addColorStop(0.0, "rgba(231,189,121,0.24)")
                            glow.addColorStop(0.42, "rgba(47,145,124,0.13)")
                            glow.addColorStop(0.78, "rgba(30,110,99,0.05)")
                            glow.addColorStop(1.0, "rgba(11,33,31,0)")
                            ctx.fillStyle = glow
                            ctx.fillRect(0, 0, width, height)

                            // 内轨道细金环
                            ctx.beginPath()
                            ctx.arc(cx, cy, r * 1.005, 0, pi2)
                            ctx.lineWidth = 1.2
                            ctx.strokeStyle = "rgba(231,189,121,0.34)"
                            ctx.stroke()

                            // 外轨道虚金环：36 段短弧，像签筒口沿的刻度
                            var dashR = r * 1.052
                            for (var i = 0; i < 36; ++i) {
                                var a0 = i * pi2 / 36
                                var a1 = a0 + pi2 / 36 * 0.42
                                ctx.beginPath()
                                ctx.arc(cx, cy, dashR, a0, a1)
                                ctx.lineWidth = i % 3 === 0 ? 1.8 : 1.2
                                ctx.strokeStyle = i % 3 === 0 ? "rgba(231,189,121,0.48)"
                                                              : "rgba(231,189,121,0.22)"
                                ctx.stroke()
                            }

                            // 轨道上的 8 颗金珠
                            for (var k = 0; k < 8; ++k) {
                                var ka = k * pi2 / 8 - Math.PI / 2
                                var kx = cx + Math.cos(ka) * r * 1.005
                                var ky = cy + Math.sin(ka) * r * 1.005
                                ctx.beginPath()
                                ctx.arc(kx, ky, 2.6, 0, pi2)
                                ctx.fillStyle = "rgba(231,189,121,0.82)"
                                ctx.fill()
                                ctx.beginPath()
                                ctx.arc(kx, ky, 4.6, 0, pi2)
                                ctx.lineWidth = 1
                                ctx.strokeStyle = "rgba(231,189,121,0.26)"
                                ctx.stroke()
                            }

                            // 舞台星屑（盘外）
                            for (var s = 0; s < 26; ++s) {
                                var sa = s * pi2 / 26 + 0.19
                                var sdist = r * (1.10 + (s % 5) * 0.035)
                                var sx = cx + Math.cos(sa) * sdist
                                var sy = cy + Math.sin(sa) * sdist
                                if (sx < 4 || sx > width - 4 || sy < 4 || sy > height - 4)
                                    continue
                                ctx.beginPath()
                                ctx.arc(sx, sy, 1 + (s % 3) * 0.5, 0, pi2)
                                ctx.fillStyle = s % 4 === 0 ? "rgba(231,189,121,0.42)"
                                                            : "rgba(255,248,232,0.22)"
                                ctx.fill()
                            }
                        }
                    }

                    WheelItem {
                        id: wheelItem
                        anchors.centerIn: parent
                        width: stageBody.wheelSide
                        height: stageBody.wheelSide
                        z: 1
                        options: page.isEmpty ? page.wheelPlaceholderOptions : page.wheelOptions
                        weights: page.wheelWeights
                        itemIds: page.wheelIds
                        dimmed: page.wheelDimmed
                        showPointer: true
                        motionEnabled: page.animationEnabled
                        onFinished: page.finishDraw()
                    }
                }
            }

            // 右上角抽奖规则入口：玻璃金边 chip，人数与策略对用户始终可见、可改
            Rectangle {
                id: rulesChip

                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 14
                anchors.rightMargin: 14
                width: rulesLabel.implicitWidth + 56
                height: 32
                radius: 16
                color: rulesMouse.containsMouse
                       ? Theme.withAlpha(Theme.goldBright, 0.20)
                       : Theme.withAlpha(Theme.onHero, 0.07)
                border.width: 1
                border.color: rulesMouse.containsMouse
                              ? Theme.withAlpha(Theme.goldBright, 0.80)
                              : Theme.withAlpha(Theme.goldBright, 0.46)
                z: 5

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }

                Rectangle {
                    id: rulesDiamond

                    width: 6
                    height: 6
                    radius: 1
                    rotation: 45
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.goldBright
                }

                Text {
                    id: rulesLabel
                    anchors.left: rulesDiamond.right
                    anchors.leftMargin: 9
                    anchors.verticalCenter: parent.verticalCenter
                    text: "抽奖规则 · " + page.rulesSummary
                    color: Theme.goldBright
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontMicro
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.3
                }

                MouseArea {
                    id: rulesMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (page.busy)
                            return
                        drawSettings.open()
                    }
                }
            }
        }
    }

    // 抽奖规则：抽取人数（1–10）与策略选择
    DrawSettingsDialog {
        id: drawSettings
        anchors.fill: parent
    }

    // 右键 / 长按自定义标签触发的删除确认
    Dialog {
        id: deleteWheelDialog

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 404
        padding: 26

        background: Rectangle {
            radius: Theme.radiusDialog
            gradient: Theme.paperGradient
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.62)

            Rectangle {
                anchors.fill: parent
                anchors.margins: 7
                radius: Theme.radiusDialog - 7
                color: Theme.transparent
                border.width: 1
                border.color: Theme.withAlpha(Theme.gold, 0.26)
            }
        }

        contentItem: Column {
            width: 404 - 52
            spacing: 14

            Item {
                width: parent.width
                height: 34

                Rectangle {
                    id: deleteSeal

                    width: 28
                    height: 28
                    radius: 8
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: "#C95743" }
                        GradientStop { position: 1.0; color: "#A13A2C" }
                    }
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.goldBright, 0.78)

                    Text {
                        anchors.centerIn: parent
                        text: "签"
                        color: Theme.onHero
                        font.family: Theme.fontFamily
                        font.pixelSize: 15
                        font.weight: Font.Bold
                    }
                }

                Text {
                    anchors.left: deleteSeal.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: "删掉「" + page.deleteTargetName + "」这个转盘？"
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontH2
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
            }

            Text {
                width: parent.width
                text: "删掉就找不回来了，抽过的记录还在。"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                wrapMode: Text.WordWrap
            }

            Item {
                width: parent.width
                height: 42

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    DialogButton {
                        width: 96
                        height: 42
                        label: "再想想"
                        onClicked: deleteWheelDialog.reject()
                    }

                    DialogButton {
                        width: 96
                        height: 42
                        label: "删掉"
                        danger: true
                        onClicked: deleteWheelDialog.accept()
                    }
                }
            }
        }

        onAccepted: page.confirmDeleteWheel()
        onRejected: page.deleteTargetName = ""
    }

    Timer {
        id: safetyTimer
        interval: 7000
        repeat: false
        // 动画异常中断时也要把已经抽出的结果交给用户
        onTriggered: page.finishDraw()
    }

    Shortcut {
        sequence: "Space"
        context: Qt.WindowShortcut
        enabled: page.visible && !page.isDrawing && !page.isEmpty
                 && !drawSettings.opened
                 && !(page.hostWindow && page.hostWindow.resultOpen)
        onActivated: page.startDraw()
    }

    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        enabled: page.visible && page.hostWindow && page.hostWindow.resultOpen
        onActivated: {
            if (page.hostWindow)
                page.hostWindow.closeResult()
        }
    }

    Connections {
        target: backendBridge

        function onWinnerDrawn(name) {
            page.handleWinners([name])
        }

        function onWinnersDrawn(names) {
            page.handleWinners(names)
        }

        function onRosterUpdated() {
            if (page.busy) {
                page.rosterRefreshPending = true
                return
            }
            page.refreshRosterOptions()
        }

        // 策略或有效权重变化会改变扇区宽度，必须立即重绘
        function onDrawSettingsChanged() {
            page.refreshRosterOptions()
        }

        function onCustomWheelsChanged() {
            // 直接按名字校验：转盘列表刚变化时 selectedWheel 可能还是旧值，
            // 用下标判断会把刚切过去的新转盘误判为已删除
            if (page.wheelKey.length === 0)
                return

            var wheels = backendBridge.customWheels
            for (var i = 0; i < wheels.length; ++i) {
                if (wheels[i].name === page.wheelKey)
                    return
            }

            page.wheelKey = ""
            backendBridge.setLastSelectedWheel("")
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 对话框按钮：暖白描金 / 朱砂确认
    // ─────────────────────────────────────────────────────────────
    component DialogButton: Item {
        id: button

        property string label: ""
        property bool danger: false
        signal clicked()

        width: 96
        height: 42
        scale: mouse.pressed ? 0.96 : (mouse.containsMouse ? 1.015 : 1.0)

        Behavior on scale {
            ScaleAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0.0
                    color: button.danger ? "#B43E30" : Theme.surface
                }
                GradientStop {
                    position: 1.0
                    color: button.danger ? "#C9763F" : Theme.surface
                }
            }
            border.width: 1
            border.color: button.danger
                          ? Theme.withAlpha(Theme.goldBright, 0.66)
                          : Theme.withAlpha(Theme.gold, 0.42)
        }

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: button.danger ? Theme.white : Theme.goldSoft
            opacity: mouse.containsMouse ? (button.danger ? 0.14 : 0.65) : 0.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: button.label
            color: button.danger ? Theme.onHero : Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.weight: Font.DemiBold
            font.letterSpacing: 0.8
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 主操作按钮：朱砂→暖金渐变 + 鎏金描边 + 柔光脉冲
    // ─────────────────────────────────────────────────────────────
    component PrimaryDrawButton: Item {
        id: button

        implicitWidth: 280
        implicitHeight: 52
        width: 280
        height: 52

        property string label: "开启好签"
        property bool active: true
        property bool pulse: false
        signal clicked()

        enabled: active
        opacity: active ? 1.0 : 0.42
        scale: mouse.pressed && active ? 0.96 : (mouse.containsMouse && active ? 1.018 : 1.0)

        // 可用性/按压反馈只改观感，中间值没有别的绑定读取 → 渲染线程 Animator
        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationNormal
                easing.type: Easing.OutCubic
            }
        }

        Behavior on scale {
            ScaleAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        // 呼吸光环：独立一层，只由动画驱动透明度；关闭动效时隐藏
        Rectangle {
            id: pulseGlow

            visible: button.pulse && button.active
            anchors.fill: parent
            anchors.margins: -8
            radius: height / 2 + 8
            color: Theme.transparent
            border.width: 2
            border.color: Theme.withAlpha(Theme.goldBright, 0.34)

            SequentialAnimation on opacity {
                running: pulseGlow.visible
                loops: Animation.Infinite
                NumberAnimation {
                    from: 0.0
                    to: 0.75
                    duration: 1600
                    easing.type: Easing.InOutSine
                }
                NumberAnimation {
                    from: 0.75
                    to: 0.10
                    duration: 1600
                    easing.type: Easing.InOutSine
                }
            }
        }

        // 外圈金晕：悬停时更亮
        Rectangle {
            id: outerGlow

            anchors.fill: parent
            anchors.margins: -5
            radius: height / 2 + 5
            color: Theme.transparent
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.55)
            opacity: button.active ? (mouse.containsMouse ? 1.0 : 0.5) : 0.16

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        // 本体：朱砂 → 暖金
        Rectangle {
            id: buttonBody

            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "#B43E30" }
                GradientStop { position: 0.55; color: "#C9763F" }
                GradientStop { position: 1.0; color: "#D08A45" }
            }
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.74)
        }

        // 顶部玻璃高光 + 底部轻暗
        Rectangle {
            anchors.fill: buttonBody
            radius: buttonBody.radius
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.26) }
                GradientStop { position: 0.44; color: Qt.rgba(1, 1, 1, 0.03) }
                GradientStop { position: 0.56; color: Qt.rgba(1, 1, 1, 0.0) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.12) }
            }
        }

        // 悬停提亮
        Rectangle {
            anchors.fill: buttonBody
            radius: buttonBody.radius
            color: Theme.white
            opacity: mouse.containsMouse && button.active ? 0.12 : 0.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        // 按压加深
        Rectangle {
            anchors.fill: buttonBody
            radius: buttonBody.radius
            color: Theme.black
            opacity: mouse.pressed && button.active ? 0.08 : 0.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        // 金菱 + 文案
        Item {
            id: drawLabelRow

            anchors.centerIn: parent
            width: drawLabelText.implicitWidth + 22
            height: drawLabelText.implicitHeight

            Rectangle {
                id: drawDiamond

                width: 8
                height: 8
                radius: 1.5
                rotation: 45
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.onHero
                opacity: 0.92
            }

            Text {
                id: drawLabelText

                anchors.left: drawDiamond.right
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: button.label
                color: Theme.onHero
                font.family: Theme.fontFamily
                font.pixelSize: 17
                font.weight: Font.Bold
                font.letterSpacing: 3.2
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: button.active ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
                if (button.active)
                    button.clicked()
            }
        }
    }
}
