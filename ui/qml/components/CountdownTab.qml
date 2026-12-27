import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import ".."

/*!
    高级倒计时 · 希沃白板式宽幅舞台。

    左：状态胶囊 + 青玉→鎏金环形进度（刻度 / 光晕 / 端帽）+ 超大数字；
    右：暖白纸卡控制区（预设 / 自定义 / 大主按钮 / 重置 / +1 分钟）。
    计时仍以单调时钟差值刷新（100ms 只驱动重绘），切页或最小化后不漂移；
    剩余不足 1/4 或结束时环与数字切朱砂 / 金色警示，结束播放提示音并轻量脉冲。
*/
Item {
    id: root

    property int timerDurationMs: 60000
    property real timerRemainingMs: 60000
    property real timerEndMs: 0
    property bool timerRunning: false
    property bool timerFinished: false
    property bool timerCustomSyncing: false
    // 预设时长（分钟）：常量提到属性上，不在 Repeater 的 model 里写字面量数组
    readonly property var presetMinutes: [1, 3, 5, 10, 25]

    readonly property bool reducedMotion: {
        if (typeof backendBridge !== "undefined" && backendBridge)
            return !backendBridge.motionEnabled
        return false
    }

    // 结束脉冲：仅「时间到」且允许动效时循环；环光晕、状态胶囊与主按钮描边读取它
    property real finishPulse: 0.0

    readonly property real timerRatio: timerDurationMs > 0
                                          ? Math.max(0, Math.min(1, timerRemainingMs / timerDurationMs))
                                          : 0
    // 剩余不足 1/4 进入警示；准备状态剩余等于总时长、已结束由 timerFinished 单独表达
    readonly property bool timerWarning: !timerFinished && timerDurationMs > 0
                                         && timerRemainingMs < timerDurationMs * 0.25
    readonly property bool timerPaused: !timerRunning && !timerFinished
                                        && timerRemainingMs < timerDurationMs
    readonly property string timerStatusText: timerFinished ? "时间到"
                                             : (timerRunning ? "计时中"
                                                : (timerPaused ? "已暂停" : "准备开始"))
    readonly property string timerPrimaryLabel: timerRunning ? "暂停"
                                               : (timerFinished ? "再来一次"
                                                  : (timerPaused ? "继续" : "开始"))
    readonly property string timerDigits: timerFormatted(timerRemainingMs)

    function timerFormatted(milliseconds) {
        var total = Math.max(0, Math.ceil(milliseconds / 1000))
        var hours = Math.floor(total / 3600)
        var minutes = Math.floor((total % 3600) / 60)
        var seconds = total % 60
        if (hours > 0)
            return hours + ":" + timerPad(minutes) + ":" + timerPad(seconds)
        return timerPad(minutes) + ":" + timerPad(seconds)
    }

    // 补零提到独立函数：剩下的秒数文字每 100ms 求值一次，避免每次调用新建闭包
    function timerPad(value) {
        return value < 10 ? "0" + value : String(value)
    }

    function timerStart() {
        if (timerRunning)
            return
        if (timerFinished || timerRemainingMs <= 0)
            timerRemainingMs = timerDurationMs
        timerFinished = false
        // 记录绝对结束时刻，后续只做「结束时刻 - 当前单调时刻」
        timerEndMs = backendBridge.monotonicMilliseconds() + timerRemainingMs
        timerRunning = true
    }

    function timerPause() {
        if (!timerRunning)
            return
        timerRemainingMs = Math.max(0, timerEndMs - backendBridge.monotonicMilliseconds())
        timerRunning = false
    }

    function timerReset() {
        timerRunning = false
        timerFinished = false
        timerRemainingMs = timerDurationMs
    }

    function timerToggle() {
        if (timerRunning)
            timerPause()
        else
            timerStart()
    }

    // 用单调时钟差值刷新，不靠 tick 累减；Tab 切走、窗口最小化后恢复都不会漂移
    function timerUpdate() {
        if (!timerRunning)
            return

        var remain = timerEndMs - backendBridge.monotonicMilliseconds()
        if (remain <= 0) {
            timerRemainingMs = 0
            timerRunning = false
            timerFinished = true
            if (Window.window && typeof Window.window.playWin === "function")
                Window.window.playWin()
            return
        }
        timerRemainingMs = remain
    }

    function timerApplyPreset(minutes) {
        timerDurationMs = minutes * 60000
        timerReset()
        timerFillCustom()
    }

    // 辅助操作：+1 分钟。
    // 运行中延长结束时刻；暂停/准备时同时延长剩余与总时长；已结束时直接续 1 分钟并开始。
    function timerAddMinute() {
        var cap = 24 * 3600 * 1000
        if (timerFinished) {
            timerDurationMs = 60000
            timerRemainingMs = 60000
            timerFinished = false
            timerFillCustom()
            timerStart()
            return
        }

        var extra = Math.min(60000, cap - timerDurationMs)
        if (extra <= 0)
            return

        timerDurationMs += extra
        if (timerRunning) {
            timerEndMs += extra
            timerRemainingMs = Math.max(0, timerEndMs - backendBridge.monotonicMilliseconds())
        } else {
            timerRemainingMs = Math.min(timerDurationMs, timerRemainingMs + extra)
        }
        timerFillCustom()
    }

    function timerFillCustom() {
        if (!hourField || !minuteField || !secondField)
            return
        timerCustomSyncing = true
        var total = Math.floor(timerDurationMs / 1000)
        hourField.text = String(Math.floor(total / 3600))
        minuteField.text = String(Math.floor((total % 3600) / 60))
        secondField.text = String(total % 60)
        timerCustomSyncing = false
    }

    function timerSyncCustom() {
        if (timerCustomSyncing)
            return
        if (!hourField || !minuteField || !secondField)
            return

        var hours = Math.max(0, Math.min(24, parseInt(hourField.text) || 0))
        var minutes = Math.max(0, Math.min(59, parseInt(minuteField.text) || 0))
        var seconds = Math.max(0, Math.min(59, parseInt(secondField.text) || 0))
        var total = (hours * 3600 + minutes * 60 + seconds) * 1000
        if (total <= 0)
            return

        timerDurationMs = Math.min(24 * 3600 * 1000, total)
        timerReset()
    }

    // 100ms 只驱动刷新，剩余时间由单调时钟差值算出
    Timer {
        id: timerTick
        interval: 100
        repeat: true
        running: root.timerRunning
        onTriggered: root.timerUpdate()
    }

    // 结束脉冲：0 → 1 → 0；关闭动效时停在 0，仅保留静态警示高亮
    SequentialAnimation {
        id: finishPulseAnimation
        // 切到别的工具页时不必继续跑脉冲；回到本页且仍处于结束态时自动恢复
        running: root.timerFinished && !root.reducedMotion && root.visible
        loops: Animation.Infinite

        NumberAnimation {
            target: root
            property: "finishPulse"
            from: 0.0
            to: 1.0
            duration: 900
            easing.type: Easing.InOutSine
        }

        NumberAnimation {
            target: root
            property: "finishPulse"
            from: 1.0
            to: 0.0
            duration: 900
            easing.type: Easing.InOutSine
        }
    }

    onTimerFinishedChanged: {
        if (!timerFinished)
            finishPulse = 0.0
    }

    Component.onCompleted: timerFillCustom()

    Flickable {
        id: timerFlick

        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: Math.max(height, timerStage.y + timerStage.height + 20)
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: AppScrollBar {
            policy: ScrollBar.AsNeeded
        }

        // ─────────────────────────────────────────────────────────
        // 深墨舞台：宽幅圆角大卡
        // ─────────────────────────────────────────────────────────
        Rectangle {
            id: timerStage

            width: Math.min(880, timerFlick.width - 16)
            x: (timerFlick.width - width) / 2
            y: Math.max(10, (timerFlick.height - height) / 2)
            height: stageRow.implicitHeight + 48
            radius: 26
            gradient: Theme.heroGradient
            border.width: 1
            border.color: root.timerFinished
                          ? Theme.withAlpha(Theme.goldBright, 0.78)
                          : (root.timerWarning
                             ? Theme.withAlpha(Theme.cinnabar, 0.62)
                             : Theme.withAlpha(Theme.gold, 0.5))
            clip: true

            // 舞台顶部细金线，呼应「墨玉金签」的签筒口沿
            Rectangle {
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.topMargin: 1
                width: parent.width * 0.52
                height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#00E7BD79" }
                    GradientStop { position: 0.5; color: "#99E7BD79" }
                    GradientStop { position: 1.0; color: "#00E7BD79" }
                }
            }

            RowLayout {
                id: stageRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 24
                spacing: 22

                // ───── 左：状态胶囊 + 环形进度 + 超大数字 ─────
                Item {
                    id: ringColumn

                    Layout.preferredWidth: 308
                    implicitHeight: 344

                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        // 状态胶囊：准备 / 计时中 / 已暂停 / 时间到
                        Item {
                            id: statusWrap

                            anchors.horizontalCenter: parent.horizontalCenter
                            width: statusRow.implicitWidth + 30
                            height: 30

                            // 结束脉冲 / 警示描边
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -4
                                radius: 19
                                color: "transparent"
                                border.width: 1
                                border.color: root.timerFinished ? Theme.goldBright : Theme.cinnabar
                                opacity: root.timerFinished
                                         ? 0.16 + 0.44 * root.finishPulse
                                         : (root.timerWarning ? 0.22 : 0.0)
                            }

                            Rectangle {
                                id: statusPill

                                anchors.fill: parent
                                radius: 15
                                color: root.timerFinished ? "#BD4736"
                                       : (root.timerRunning ? "#1F6F65"
                                          : (root.timerPaused ? "#1B443D" : "#123A34"))
                                border.width: 1
                                border.color: root.timerFinished
                                              ? Theme.withAlpha(Theme.goldBright, 0.72)
                                              : (root.timerPaused
                                                 ? Theme.withAlpha(Theme.gold, 0.72)
                                                 : Theme.withAlpha(Theme.goldBright, 0.36))

                                Row {
                                    id: statusRow
                                    anchors.centerIn: parent
                                    spacing: 7

                                    Item {
                                        width: 6
                                        height: 17

                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 6
                                            height: 6
                                            radius: 3
                                            color: root.timerFinished ? "#FFE3B8"
                                                   : (root.timerRunning ? Theme.goldBright
                                                      : (root.timerPaused ? Theme.goldBright : "#6FD3BC"))
                                        }
                                    }

                                    Text {
                                        text: root.timerStatusText
                                        color: root.timerFinished ? "#FFF8E8"
                                               : (root.timerPaused ? "#F3DDB4" : Theme.onHero)
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.2
                                    }
                                }
                            }
                        }

                        // 环形进度：青玉 → 鎏金，刻度 / 光晕 / 端帽；警示切朱砂 / 金色
                        Item {
                            id: ringWrap

                            width: 272
                            height: 272

                            Canvas {
                                id: timerRing

                                anchors.fill: parent
                                onWidthChanged: requestPaint()
                                onHeightChanged: requestPaint()
                                onVisibleChanged: if (visible) requestPaint()
                                Component.onCompleted: requestPaint()

                                Connections {
                                    target: root

                                    function onTimerRemainingMsChanged() {
                                        timerRing.requestPaint()
                                    }

                                    function onTimerFinishedChanged() {
                                        timerRing.requestPaint()
                                    }

                                    function onTimerDurationMsChanged() {
                                        timerRing.requestPaint()
                                    }

                                    function onTimerWarningChanged() {
                                        timerRing.requestPaint()
                                    }

                                    function onFinishPulseChanged() {
                                        timerRing.requestPaint()
                                    }
                                }

                                onPaint: {
                                    var ctx = getContext("2d")
                                    ctx.clearRect(0, 0, width, height)
                                    if (width <= 0 || height <= 0)
                                        return

                                    var cx = width / 2
                                    var cy = height / 2
                                    var radius = Math.min(cx, cy) - 28
                                    var thickness = 14
                                    var warning = root.timerFinished || root.timerWarning
                                    var pulse = root.timerFinished ? root.finishPulse : 0.0
                                    // 结束时整环保持满格并切朱砂→金，形成明确「时间到」信号
                                    var displayRatio = root.timerFinished ? 1.0 : root.timerRatio

                                    // 环内柔光：正常青玉、警示朱砂 + 金
                                    var centerGlow = ctx.createRadialGradient(cx, cy, 0, cx, cy, radius - 4)
                                    if (root.timerFinished) {
                                        centerGlow.addColorStop(0.0, "rgba(231,189,121,0.24)")
                                        centerGlow.addColorStop(0.55, "rgba(189,71,54,0.14)")
                                        centerGlow.addColorStop(1.0, "rgba(189,71,54,0)")
                                    } else if (root.timerWarning) {
                                        centerGlow.addColorStop(0.0, "rgba(231,189,121,0.20)")
                                        centerGlow.addColorStop(0.55, "rgba(189,71,54,0.10)")
                                        centerGlow.addColorStop(1.0, "rgba(189,71,54,0)")
                                    } else {
                                        centerGlow.addColorStop(0.0, "rgba(47,145,124,0.28)")
                                        centerGlow.addColorStop(0.55, "rgba(30,110,99,0.12)")
                                        centerGlow.addColorStop(1.0, "rgba(30,110,99,0)")
                                    }
                                    ctx.fillStyle = centerGlow
                                    ctx.beginPath()
                                    ctx.arc(cx, cy, radius - 6, 0, Math.PI * 2)
                                    ctx.fill()

                                    // 外圈刻度：60 格，每 5 格加长加亮
                                    var tickRadius = radius + 12
                                    for (var i = 0; i < 60; ++i) {
                                        var angle = -Math.PI / 2 + i * Math.PI * 2 / 60
                                        var major = i % 5 === 0
                                        var outerTick = tickRadius + (major ? 9 : 5)
                                        ctx.beginPath()
                                        ctx.moveTo(cx + Math.cos(angle) * tickRadius,
                                                   cy + Math.sin(angle) * tickRadius)
                                        ctx.lineTo(cx + Math.cos(angle) * outerTick,
                                                   cy + Math.sin(angle) * outerTick)
                                        ctx.lineWidth = major ? 1.6 : 1
                                        ctx.strokeStyle = major
                                                          ? (warning ? "rgba(231,189,121,0.64)"
                                                                     : "rgba(231,189,121,0.46)")
                                                          : (warning ? "rgba(244,165,142,0.28)"
                                                                     : "rgba(255,248,232,0.16)")
                                        ctx.stroke()
                                    }

                                    // 轨道底环
                                    ctx.beginPath()
                                    ctx.arc(cx, cy, radius, 0, Math.PI * 2)
                                    ctx.lineWidth = thickness
                                    ctx.strokeStyle = "rgba(255,248,232,0.08)"
                                    ctx.stroke()

                                    if (displayRatio > 0) {
                                        var start = -Math.PI / 2
                                        var end = start + Math.PI * 2 * displayRatio
                                        ctx.lineCap = "round"

                                        // 外光晕：结束脉冲时更亮更大
                                        ctx.beginPath()
                                        ctx.arc(cx, cy, radius, start, end)
                                        ctx.lineWidth = thickness + 16 + 6 * pulse
                                        ctx.strokeStyle = root.timerFinished
                                                          ? "rgba(231,189,121," + (0.10 + 0.12 * pulse).toFixed(3) + ")"
                                                          : (root.timerWarning ? "rgba(189,71,54,0.16)"
                                                                               : "rgba(47,145,124,0.16)")
                                        ctx.stroke()

                                        // 内层光晕
                                        ctx.beginPath()
                                        ctx.arc(cx, cy, radius, start, end)
                                        ctx.lineWidth = thickness + 6
                                        ctx.strokeStyle = root.timerFinished
                                                          ? "rgba(231,189,121," + (0.16 + 0.16 * pulse).toFixed(3) + ")"
                                                          : (root.timerWarning ? "rgba(224,106,80,0.26)"
                                                                               : "rgba(79,195,169,0.28)")
                                        ctx.stroke()

                                        // 主弧：正常青玉→金，警示朱砂→金
                                        var arcGradient = ctx.createLinearGradient(cx - radius, cy + radius,
                                                                                    cx + radius, cy - radius)
                                        if (root.timerFinished) {
                                            arcGradient.addColorStop(0.0, "#E06A50")
                                            arcGradient.addColorStop(0.5, "#E7BD79")
                                            arcGradient.addColorStop(1.0, "#FFE1AE")
                                        } else if (root.timerWarning) {
                                            arcGradient.addColorStop(0.0, "#D9614B")
                                            arcGradient.addColorStop(0.55, "#E7BD79")
                                            arcGradient.addColorStop(1.0, "#F2D08F")
                                        } else {
                                            arcGradient.addColorStop(0.0, "#2F917C")
                                            arcGradient.addColorStop(0.45, "#4FC3A9")
                                            arcGradient.addColorStop(0.8, "#9BD9B4")
                                            arcGradient.addColorStop(1.0, "#E7BD79")
                                        }
                                        ctx.beginPath()
                                        ctx.arc(cx, cy, radius, start, end)
                                        ctx.lineWidth = thickness
                                        ctx.strokeStyle = arcGradient
                                        ctx.stroke()

                                        // 内侧高光细线
                                        ctx.beginPath()
                                        ctx.arc(cx, cy, radius - thickness * 0.28, start, end)
                                        ctx.lineWidth = 2
                                        ctx.strokeStyle = root.timerFinished
                                                          ? "rgba(255,248,232,0.40)"
                                                          : "rgba(255,248,232,0.20)"
                                        ctx.stroke()

                                        // 端帽：金色亮点 + 光晕
                                        var capX = cx + Math.cos(end) * radius
                                        var capY = cy + Math.sin(end) * radius
                                        ctx.beginPath()
                                        ctx.arc(capX, capY, thickness * 0.5 + 5 + 3 * pulse, 0, Math.PI * 2)
                                        ctx.fillStyle = root.timerFinished
                                                        ? "rgba(255,225,174," + (0.16 + 0.18 * pulse).toFixed(3) + ")"
                                                        : "rgba(231,189,121,0.20)"
                                        ctx.fill()
                                        ctx.beginPath()
                                        ctx.arc(capX, capY, thickness * 0.28, 0, Math.PI * 2)
                                        ctx.fillStyle = root.timerFinished ? "#FFF3DC" : "#FFE7BC"
                                        ctx.fill()
                                    }
                                }
                            }

                            // 超大等宽感数字：MM:SS 用约 73px，超过一小时自动降到约 52px
                            Column {
                                anchors.centerIn: parent
                                spacing: 0

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.timerDigits
                                    color: root.timerFinished ? "#FFE1AE"
                                           : (root.timerWarning ? "#F4A58E" : Theme.onHero)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: root.timerDigits.length > 5
                                                    ? Math.round(timerRing.width * 0.175)
                                                    : Math.round(timerRing.width * 0.265)
                                    font.weight: Font.Bold
                                    font.letterSpacing: root.timerDigits.length > 5 ? 0 : 0.5
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "剩余"
                                    color: Theme.onHeroFaint
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.letterSpacing: 3
                                }
                            }
                        }

                        // 目标与提示
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.timerFinished
                                  ? "时间到 · 可再来一次或 +1 分钟"
                                  : ("目标 " + root.timerFormatted(root.timerDurationMs) + " · 到点提示音")
                            color: root.timerFinished ? "#F3DDB4" : Theme.onHeroFaint
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.letterSpacing: 0.6
                        }
                    }
                }

                // ───── 右：暖白纸卡控制区 ─────
                Rectangle {
                    id: controlPanel

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 20
                    gradient: Theme.paperGradient
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.gold, 0.36)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 0

                        // 预设时长
                        Text {
                            text: "预设时长"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                        }

                        Item { Layout.preferredHeight: 8 }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: root.presetMinutes

                                delegate: Item {
                                    id: presetCell

                                    readonly property bool selected: root.timerDurationMs === modelData * 60000

                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 36

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 18
                                        color: presetCell.selected
                                               ? Theme.primary
                                               : (presetMouse.containsMouse ? Theme.goldSoft : "#FFFDF8")
                                        border.width: 1
                                        border.color: presetCell.selected
                                                      ? Theme.withAlpha(Theme.goldBright, 0.55)
                                                      : (presetMouse.containsMouse ? Theme.gold : Theme.border)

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
                                        text: modelData + " 分"
                                        color: presetCell.selected ? Theme.white : Theme.textPrimary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                    }

                                    MouseArea {
                                        id: presetMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.timerApplyPreset(modelData)
                                    }
                                }
                            }
                        }

                        Item { Layout.preferredHeight: 12 }

                        // 自定义时长
                        Text {
                            text: "自定义时长"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1.0
                        }

                        Item { Layout.preferredHeight: 8 }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 7

                            TextField {
                                id: hourField

                                Layout.preferredWidth: 64
                                Layout.preferredHeight: 40
                                horizontalAlignment: TextInput.AlignHCenter
                                maximumLength: 2
                                placeholderText: "00"
                                placeholderTextColor: Theme.textTertiary
                                selectByMouse: true
                                selectionColor: Theme.primary
                                selectedTextColor: Theme.white
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                inputMethodHints: Qt.ImhDigitsOnly
                                validator: IntValidator { bottom: 0; top: 24 }
                                background: Rectangle {
                                    radius: 12
                                    color: hourField.activeFocus ? "#FFFFFF" : "#FFFDF8"
                                    border.width: 1
                                    border.color: hourField.activeFocus ? Theme.primary : Theme.border
                                }
                                onTextChanged: root.timerSyncCustom()
                            }

                            Text {
                                text: "时"
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }

                            TextField {
                                id: minuteField

                                Layout.preferredWidth: 64
                                Layout.preferredHeight: 40
                                horizontalAlignment: TextInput.AlignHCenter
                                maximumLength: 2
                                placeholderText: "00"
                                placeholderTextColor: Theme.textTertiary
                                selectByMouse: true
                                selectionColor: Theme.primary
                                selectedTextColor: Theme.white
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                inputMethodHints: Qt.ImhDigitsOnly
                                validator: IntValidator { bottom: 0; top: 59 }
                                background: Rectangle {
                                    radius: 12
                                    color: minuteField.activeFocus ? "#FFFFFF" : "#FFFDF8"
                                    border.width: 1
                                    border.color: minuteField.activeFocus ? Theme.primary : Theme.border
                                }
                                onTextChanged: root.timerSyncCustom()
                            }

                            Text {
                                text: "分"
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }

                            TextField {
                                id: secondField

                                Layout.preferredWidth: 64
                                Layout.preferredHeight: 40
                                horizontalAlignment: TextInput.AlignHCenter
                                maximumLength: 2
                                placeholderText: "00"
                                placeholderTextColor: Theme.textTertiary
                                selectByMouse: true
                                selectionColor: Theme.primary
                                selectedTextColor: Theme.white
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                inputMethodHints: Qt.ImhDigitsOnly
                                validator: IntValidator { bottom: 0; top: 59 }
                                background: Rectangle {
                                    radius: 12
                                    color: secondField.activeFocus ? "#FFFFFF" : "#FFFDF8"
                                    border.width: 1
                                    border.color: secondField.activeFocus ? Theme.primary : Theme.border
                                }
                                onTextChanged: root.timerSyncCustom()
                            }

                            Text {
                                text: "秒"
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: "修改即生效"
                                color: Theme.textTertiary
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                            }
                        }

                        Item {
                            Layout.fillHeight: true
                            Layout.minimumHeight: 10
                        }

                        // 大主按钮：开始 / 暂停 / 继续 / 再来一次
                        Item {
                            id: primaryButton

                            Layout.fillWidth: true
                            Layout.preferredHeight: 56
                            scale: primaryMouse.pressed ? 0.975 : (primaryMouse.containsMouse ? 1.012 : 1.0)

                            Behavior on scale {
                                enabled: !root.reducedMotion
                                NumberAnimation {
                                    duration: Theme.durationFast
                                    easing.type: Easing.OutCubic
                                }
                            }

                            // 结束高亮：金色描边脉冲
                            Rectangle {
                                anchors.fill: primaryBody
                                anchors.margins: -5
                                radius: primaryBody.radius + 5
                                color: "transparent"
                                border.width: 1
                                border.color: Theme.goldBright
                                opacity: root.timerFinished ? 0.12 + 0.42 * root.finishPulse : 0.0
                            }

                            Rectangle {
                                id: primaryBody

                                anchors.fill: parent
                                radius: height / 2
                                gradient: root.timerFinished ? Theme.accentGradient : Theme.primaryGradient
                                border.width: 1
                                border.color: root.timerFinished
                                              ? Theme.withAlpha(Theme.goldBright, 0.72)
                                              : Theme.withAlpha(Theme.goldBright, 0.42)
                            }

                            // 顶部柔光
                            Rectangle {
                                anchors.fill: primaryBody
                                radius: primaryBody.radius
                                gradient: Gradient {
                                    orientation: Gradient.Vertical
                                    GradientStop { position: 0.0; color: "#26FFFFFF" }
                                    GradientStop { position: 0.5; color: "#00FFFFFF" }
                                }
                                opacity: primaryMouse.pressed ? 0.35 : 0.9
                            }

                            Rectangle {
                                anchors.fill: primaryBody
                                radius: primaryBody.radius
                                color: Theme.white
                                opacity: primaryMouse.containsMouse ? 0.10 : 0.0

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Theme.durationFast
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            Rectangle {
                                anchors.fill: primaryBody
                                radius: primaryBody.radius
                                color: Theme.black
                                opacity: primaryMouse.pressed ? 0.08 : 0.0

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Theme.durationFast
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            Row {
                                anchors.centerIn: parent
                                spacing: 9

                                Item {
                                    width: 18
                                    height: 24

                                    Canvas {
                                        id: primaryIcon
                                        anchors.centerIn: parent
                                        width: 18
                                        height: 18
                                        onWidthChanged: requestPaint()
                                        onVisibleChanged: if (visible) requestPaint()
                                        Component.onCompleted: requestPaint()

                                        Connections {
                                            target: root

                                            function onTimerRunningChanged() {
                                                primaryIcon.requestPaint()
                                            }

                                            function onTimerFinishedChanged() {
                                                primaryIcon.requestPaint()
                                            }
                                        }

                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            ctx.fillStyle = "#FFF9EC"
                                            ctx.strokeStyle = "#FFF9EC"
                                            ctx.lineJoin = "round"
                                            ctx.lineCap = "round"

                                            if (root.timerRunning) {
                                                // 暂停：两条竖条
                                                ctx.fillRect(4, 3, 4, 12)
                                                ctx.fillRect(10, 3, 4, 12)
                                            } else {
                                                // 播放：圆角三角
                                                ctx.beginPath()
                                                ctx.moveTo(5.4, 3.2)
                                                ctx.lineTo(14.6, 9.0)
                                                ctx.lineTo(5.4, 14.8)
                                                ctx.closePath()
                                                ctx.fill()
                                                ctx.lineWidth = 1.6
                                                ctx.stroke()
                                            }
                                        }
                                    }
                                }

                                Text {
                                    text: root.timerPrimaryLabel
                                    color: "#FFF9EC"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 18
                                    font.weight: Font.Bold
                                    font.letterSpacing: 2
                                }
                            }

                            MouseArea {
                                id: primaryMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.timerToggle()
                            }
                        }

                        Item { Layout.preferredHeight: 10 }

                        // 辅助按钮：重置 / +1 分钟
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Item {
                                id: resetButton

                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                scale: resetMouse.pressed ? 0.97 : (resetMouse.containsMouse ? 1.01 : 1.0)

                                Behavior on scale {
                                    enabled: !root.reducedMotion
                                    NumberAnimation {
                                        duration: Theme.durationFast
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 20
                                    color: resetMouse.containsMouse ? Theme.goldSoft : "#FFFDF8"
                                    border.width: 1
                                    border.color: resetMouse.containsMouse ? Theme.gold : Theme.border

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
                                    text: "重置"
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 1
                                }

                                MouseArea {
                                    id: resetMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.timerReset()
                                }
                            }

                            Item {
                                id: addMinuteButton

                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                scale: addMouse.pressed ? 0.97 : (addMouse.containsMouse ? 1.01 : 1.0)

                                Behavior on scale {
                                    enabled: !root.reducedMotion
                                    NumberAnimation {
                                        duration: Theme.durationFast
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 20
                                    color: addMouse.containsMouse ? Theme.primarySoftGreen : Theme.primarySoft
                                    border.width: 1
                                    border.color: addMouse.containsMouse
                                                  ? Theme.gold
                                                  : Theme.withAlpha(Theme.primary, 0.28)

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
                                    text: "+1 分钟"
                                    color: Theme.primary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.6
                                }

                                MouseArea {
                                    id: addMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.timerAddMinute()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
