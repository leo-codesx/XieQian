import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import ".."
import "../components"
import "../components/genshin"
import "../components/genshin/GenshinStyle.js" as GX

/*!
    祈愿页 · V1.3.0「撷光祈愿」（契约 6.1）。

    - 浅色 iOS 页面（PageHeader 大标题 + 白卡记录区）+ 深色「撷光祈愿」舞台：
      青玉/靛蓝星夜背景、金环、本期 UP 签卡展示、保底进度、双主按钮；
    - 保底：5★ 已垫 / 距硬保底 90、4★ 已垫 / 距 10、大保底/小保底、捕获明光连歪 c/3；
    - 祈愿流程：playSpin → 同步 pull → GenshinWishOverlay.open → closed 恢复 busy /
      setWheelSpinning(false) / 刷新记录；空结果展示 lastError 或兜底文案并恢复写冻结；
    - 再祈愿：Overlay 先安全复位再发 againRequested(count)，本页保持 busy 直接发起下一轮；
    - 页面内快捷设置（玻璃弹层）：画质分段、捕获明光、十连完整逐抽、演示明光、重置保底、清空记录
      （后两者走确认弹窗）；概率规则弹层；记录列表最近 100 条、倒序、空状态；
    - 缺少新后端属性 / 方法的旧桩环境全程 typeof 容错，页面仍可显示、按钮禁用并提示；
    - 响应 1000×680（Main 内容区 900×620）与 1200×800，窄于 860px 时上下堆叠并可滚动。
*/
Item {
    id: page

    anchors.fill: parent

    // ── 页面状态 ──────────────────────────────────────────────
    property bool busy: false
    property string errorMessage: ""
    property string toastMessage: ""
    property bool settingsOpen: false
    property bool rulesOpen: false
    property bool confirmOpen: false
    property string confirmKind: ""        // "resetPity" | "clearHistory"
    property var historyItems: []

    // 设置本地镜像：后端属性缺失（旧桩）时仍可切换；有后端时写入并随信号同步
    property int qualityState: 0
    property bool radianceState: true
    property bool fullTenState: false
    property bool demoState: false

    // 本期 UP 展示（静态签卡数据）
    readonly property var upItem: ({
        "name": "鎏金·上上签",
        "rarity": 5,
        "isFeatured": true,
        "isCapturingRadiance": false
    })

    readonly property var hostWindow: Window.window
    readonly property bool modalVisible: settingsOpen || rulesOpen || confirmOpen
    readonly property bool overlayOpen: {
        try { return wishOverlay ? wishOverlay.opened === true : false } catch (e) { return false }
    }
    readonly property alias overlay: wishOverlay

    // ── 后端读取（全部容错旧桩）───────────────────────────────
    readonly property bool modeEnabled: {
        if (typeof backendBridge !== "undefined" && backendBridge
                && typeof backendBridge.genshinModeEnabled !== "undefined")
            return backendBridge.genshinModeEnabled !== false
        return true
    }
    readonly property bool pullAvailable: {
        if (typeof backendBridge === "undefined" || !backendBridge)
            return false
        return typeof backendBridge.pullGenshinSingle !== "undefined"
                && typeof backendBridge.pullGenshinTen !== "undefined"
    }
    readonly property bool motionSetting: {
        if (typeof backendBridge !== "undefined" && backendBridge
                && typeof backendBridge.motionEnabled !== "undefined")
            return backendBridge.motionEnabled !== false
        return true
    }
    readonly property bool soundSetting: {
        if (typeof backendBridge !== "undefined" && backendBridge
                && typeof backendBridge.soundEnabled !== "undefined")
            return backendBridge.soundEnabled !== false
        return true
    }
    readonly property int pity5Value: {
        if (typeof backendBridge !== "undefined" && backendBridge
                && typeof backendBridge.pity5 !== "undefined") {
            var v = Number(backendBridge.pity5)
            return isNaN(v) ? 0 : Math.max(0, Math.min(89, Math.round(v)))
        }
        return 0
    }
    readonly property int pity4Value: {
        if (typeof backendBridge !== "undefined" && backendBridge
                && typeof backendBridge.pity4 !== "undefined") {
            var v = Number(backendBridge.pity4)
            return isNaN(v) ? 0 : Math.max(0, Math.min(9, Math.round(v)))
        }
        return 0
    }
    readonly property bool guaranteedValue: {
        if (typeof backendBridge !== "undefined" && backendBridge
                && typeof backendBridge.guaranteedUP !== "undefined")
            return backendBridge.guaranteedUP === true
        return false
    }
    readonly property int radianceCounterValue: {
        if (typeof backendBridge !== "undefined" && backendBridge
                && typeof backendBridge.radianceCounter !== "undefined") {
            var v = Number(backendBridge.radianceCounter)
            return isNaN(v) ? 0 : Math.max(0, Math.min(3, Math.round(v)))
        }
        return 0
    }
    readonly property int pullsValue: {
        if (typeof backendBridge !== "undefined" && backendBridge
                && typeof backendBridge.genshinPulls !== "undefined") {
            var v = Number(backendBridge.genshinPulls)
            return isNaN(v) ? 0 : Math.max(0, Math.round(v))
        }
        return 0
    }
    readonly property int pity5Remaining: Math.max(1, 90 - pity5Value)
    readonly property int pity4Remaining: Math.max(1, 10 - pity4Value)
    readonly property bool canPull: modeEnabled && pullAvailable && !busy

    // ── 响应式尺寸 ────────────────────────────────────────────
    readonly property bool stacked: width < 860
    readonly property real pageMargin: Math.round(Math.max(16, Math.min(28, width * 0.024)))
    readonly property real historyWidth: Math.round(Math.min(330, Math.max(280, width * 0.29)))

    // ══════════════════════════════════════════════════════════
    // 后端交互
    // ══════════════════════════════════════════════════════════
    function hasBackend() {
        return typeof backendBridge !== "undefined" && backendBridge !== null
    }

    function setWheelSpinning(on) {
        if (!hasBackend())
            return
        if (typeof backendBridge.setWheelSpinning === "function") {
            try {
                backendBridge.setWheelSpinning(on === true)
            } catch (e) {
                // 旧桩：忽略
            }
        }
    }

    function readLastError() {
        var msg = ""
        if (hasBackend() && typeof backendBridge.lastError === "function") {
            try {
                msg = String(backendBridge.lastError() || "")
            } catch (e) {
                msg = ""
            }
        }
        return msg.length > 0 ? msg : "祈愿失败，请稍后再试"
    }

    function refreshHistory() {
        var list = []
        if (hasBackend() && typeof backendBridge.genshinHistory === "function") {
            try {
                var raw = backendBridge.genshinHistory()
                if (raw && raw.length !== undefined) {
                    for (var i = 0; i < raw.length; ++i)
                        list.push(GX.normalizeHistory(raw[i]))
                }
            } catch (e) {
                list = []
            }
        }
        historyItems = list
    }

    function pull(count) {
        if (busy) {
            // 防连点：Overlay 动画 / 请求进行中直接忽略
            return
        }
        if (!modeEnabled) {
            showToast("祈愿模式已关闭，请先在设置中开启")
            return
        }
        if (!pullAvailable) {
            errorMessage = "当前后端不支持祈愿模式，请更新到 V1.3.0 后端"
            return
        }
        doPull(count)
    }

    // 再祈愿：Overlay 已先停表、清理并复位（不广播 closed），这里保持 busy 直接发起下一轮
    function handleAgain(count) {
        if (!modeEnabled || !pullAvailable) {
            busy = false
            setWheelSpinning(false)
            return
        }
        doPull(count)
    }

    function doPull(count) {
        var n = count === 10 ? 10 : 1
        closeDialogs()
        busy = true
        errorMessage = ""
        // 动画期间冻结写盘 / checkpoint（pull 自身事务完成后，WAL checkpoint 推迟到 closed 恢复）
        setWheelSpinning(true)
        var win = hostWindow
        if (win && typeof win.playSpin === "function")
            win.playSpin()

        var items = null
        try {
            items = n === 10 ? backendBridge.pullGenshinTen() : backendBridge.pullGenshinSingle()
        } catch (e) {
            items = null
        }

        if (!items || items.length === undefined || items.length === 0) {
            // 空结果：恢复写冻结、展示错误、刷新记录（后端已回滚）
            busy = false
            setWheelSpinning(false)
            errorMessage = readLastError()
            refreshHistory()
            return
        }

        var list = []
        for (var i = 0; i < items.length; ++i)
            list.push(items[i])
        wishOverlay.open(list, {
            "pullCount": n,
            "quality": qualityState,
            "motion": motionSetting,
            "fullTenPull": fullTenState,
            "soundEnabled": soundSetting
        })
    }

    function handleOverlayClosed() {
        busy = false
        setWheelSpinning(false)
        errorMessage = ""
        refreshHistory()
        syncSettings()
    }

    function closeOverlayIfOpen() {
        try {
            if (wishOverlay && wishOverlay.opened)
                wishOverlay.close()
        } catch (e) {
            // 页面销毁阶段忽略
        }
    }

    // ── 设置同步 ──────────────────────────────────────────────
    function syncSettings() {
        if (!hasBackend())
            return
        try {
            if (typeof backendBridge.capturingRadianceEnabled !== "undefined")
                radianceState = backendBridge.capturingRadianceEnabled === true
            if (typeof backendBridge.genshinFullTenPull !== "undefined")
                fullTenState = backendBridge.genshinFullTenPull === true
            if (typeof backendBridge.genshinDemoRadiance !== "undefined")
                demoState = backendBridge.genshinDemoRadiance === true
            if (typeof backendBridge.genshinQuality !== "undefined") {
                var q = Number(backendBridge.genshinQuality)
                qualityState = isNaN(q) ? 0 : Math.max(0, Math.min(3, Math.round(q)))
            }
        } catch (e) {
            // 旧桩：保留本地状态
        }
        syncControls()
    }

    // 控件均为受控组件：外部直接写 currentIndex / checked，避免与后端绑定互相打断
    function syncControls() {
        try {
            qualitySeg.currentIndex = qualityState
            radianceSwitch.checked = radianceState
            fullTenSwitch.checked = fullTenState
            demoSwitch.checked = demoState
        } catch (e) {
            // 控件尚未创建（极早信号）
        }
    }

    function setQuality(index) {
        var v = Math.max(0, Math.min(3, Math.round(Number(index) || 0)))
        qualityState = v
        if (hasBackend() && typeof backendBridge.genshinQuality !== "undefined") {
            try {
                backendBridge.genshinQuality = v
            } catch (e) {}
        }
        syncControls()
    }

    function setRadiance(value) {
        radianceState = value === true
        if (hasBackend() && typeof backendBridge.capturingRadianceEnabled !== "undefined") {
            try {
                backendBridge.capturingRadianceEnabled = radianceState
            } catch (e) {}
        }
        syncControls()
    }

    function setFullTen(value) {
        fullTenState = value === true
        if (hasBackend() && typeof backendBridge.genshinFullTenPull !== "undefined") {
            try {
                backendBridge.genshinFullTenPull = fullTenState
            } catch (e) {}
        }
        syncControls()
    }

    function setDemo(value) {
        demoState = value === true
        if (hasBackend() && typeof backendBridge.genshinDemoRadiance !== "undefined") {
            try {
                backendBridge.genshinDemoRadiance = demoState
            } catch (e) {}
        }
        syncControls()
    }

    // ── 弹层 ──────────────────────────────────────────────────
    function openSettings() {
        rulesOpen = false
        confirmOpen = false
        syncSettings()
        settingsOpen = true
    }

    function closeSettings() {
        settingsOpen = false
        confirmOpen = false
    }

    function openRules() {
        settingsOpen = false
        confirmOpen = false
        rulesOpen = true
    }

    function closeRules() {
        rulesOpen = false
        confirmOpen = false
    }

    function closeDialogs() {
        settingsOpen = false
        rulesOpen = false
        confirmOpen = false
    }

    function closeTopModal() {
        if (confirmOpen)
            confirmOpen = false
        else if (rulesOpen)
            closeRules()
        else if (settingsOpen)
            closeSettings()
    }

    function handleScrimClick() {
        if (confirmOpen) {
            confirmOpen = false
            return
        }
        if (rulesOpen)
            closeRules()
        else if (settingsOpen)
            closeSettings()
    }

    function askResetPity() {
        confirmKind = "resetPity"
        confirmOpen = true
    }

    function askClearHistory() {
        confirmKind = "clearHistory"
        confirmOpen = true
    }

    function confirmCancel() {
        confirmOpen = false
    }

    function confirmAccept() {
        var kind = confirmKind
        confirmOpen = false
        if (kind === "resetPity")
            resetPity()
        else if (kind === "clearHistory")
            clearHistory()
    }

    function resetPity() {
        if (hasBackend() && typeof backendBridge.resetGenshinPity === "function") {
            try {
                backendBridge.resetGenshinPity()
                showToast("保底已重置")
                return
            } catch (e) {}
        }
        showToast("当前后端不支持重置保底")
    }

    function clearHistory() {
        if (hasBackend() && typeof backendBridge.clearGenshinHistory === "function") {
            try {
                backendBridge.clearGenshinHistory()
                refreshHistory()
                showToast("祈愿记录已清除")
                return
            } catch (e) {}
        }
        showToast("当前后端不支持清除记录")
    }

    function goSettings() {
        var win = hostWindow
        if (win && typeof win.navigate === "function") {
            win.navigate(6)
            return
        }
        showToast("请前往「设置 → 祈愿」开启祈愿模式")
    }

    function showToast(message) {
        if (!message)
            return
        toastMessage = String(message)
        toastTimer.restart()
    }

    // ── 生命周期 / 监听 ────────────────────────────────────────
    Component.onCompleted: {
        syncSettings()
        refreshHistory()
    }

    Component.onDestruction: {
        closeOverlayIfOpen()
        setWheelSpinning(false)
        toastTimer.stop()
    }

    onVisibleChanged: {
        if (!visible) {
            closeDialogs()
            closeOverlayIfOpen()
        }
    }

    onModeEnabledChanged: {
        if (!modeEnabled) {
            closeDialogs()
            closeOverlayIfOpen()
            errorMessage = ""
        }
    }

    Connections {
        target: (typeof backendBridge !== "undefined" && backendBridge) ? backendBridge : null
        ignoreUnknownSignals: true

        function onGenshinStateChanged() {
            page.syncSettings()
        }

        function onGenshinSettingsChanged() {
            page.syncSettings()
        }

        function onGenshinHistoryChanged() {
            page.refreshHistory()
        }
    }

    // ══════════════════════════════════════════════════════════
    // 页面内容：浅色 iOS 页面 + 深色舞台 + 记录白卡
    // ══════════════════════════════════════════════════════════
    Item {
        id: pageContent

        anchors.fill: parent
        anchors.margins: page.pageMargin

        PageHeader {
            id: header

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            horizontalPadding: 0
            topPadding: 0
            bottomPadding: 0
            eyebrow: "撷光祈愿"
            title: "祈 愿"
            subtitle: page.height >= 720 ? "愿每一次落签，都是心之所向 · 本期 UP 限定开启" : ""
        }

        Row {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 26
            spacing: 8

            PillButton {
                text: "概率规则"
                tone: "glass"
                small: true
                onClicked: page.openRules()
            }

            PillButton {
                text: "快捷设置"
                tone: "glass"
                small: true
                onClicked: page.openSettings()
            }
        }

        Flickable {
            id: contentFlick

            anchors.top: header.bottom
            anchors.topMargin: 8
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true
            contentWidth: width
            contentHeight: page.stacked
                           ? (stageSlot.height + contentGrid.rowSpacing + historySlot.height)
                           : height
            interactive: page.stacked
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600

            ScrollBar.vertical: AppScrollBar {
                policy: page.stacked ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
            }

            Grid {
                id: contentGrid

                width: contentFlick.width
                height: page.stacked
                        ? (stageSlot.height + rowSpacing + historySlot.height)
                        : contentFlick.height
                columns: page.stacked ? 1 : 2
                columnSpacing: 16
                rowSpacing: 16

                // ── 深色祈愿舞台 ────────────────────────────────
                Item {
                    id: stageSlot

                    width: page.stacked ? contentGrid.width : contentGrid.width - page.historyWidth - 16
                    height: page.stacked
                            ? Math.max(440, Math.min(520, contentFlick.height))
                            : contentFlick.height

                    Rectangle {
                        id: stageCard

                        anchors.fill: parent
                        radius: 26
                        color: "#08211F"
                        clip: true

                        GenshinBackdrop {
                            variant: "stage"
                            anchors.fill: parent
                            cornerRadius: 26
                            centerX: stageCard.width * 0.5
                            centerY: stageCard.height * 0.47
                        }

                        // 金边 + 顶部高光（画在背景之上）
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Theme.transparent
                            border.width: 1
                            border.color: Theme.withAlpha(Theme.gold, 0.42)
                            z: 7
                        }

                        Rectangle {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.topMargin: 1
                            anchors.leftMargin: 36
                            anchors.rightMargin: 36
                            height: 1
                            z: 7
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: Theme.transparent }
                                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.42) }
                                GradientStop { position: 1.0; color: Theme.transparent }
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 20
                            anchors.rightMargin: 20
                            anchors.topMargin: 18
                            anchors.bottomMargin: 16
                            spacing: 8
                            z: 3

                            // 顶部：小标 + 累计祈愿
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 24
                                spacing: 8

                                Text {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "✦  本 期 祈 愿  ·  星 夜 限 定"
                                    color: Theme.onHeroMuted
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 1.6
                                }

                                Item { Layout.fillWidth: true }

                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    Layout.preferredWidth: totalLabel.implicitWidth + 20
                                    Layout.preferredHeight: 24
                                    radius: 12
                                    color: Qt.rgba(0, 0, 0, 0.28)
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.goldBright, 0.30)

                                    Text {
                                        id: totalLabel
                                        anchors.centerIn: parent
                                        text: "累计祈愿 " + page.pullsValue + " 抽"
                                        color: Theme.onHero
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 0.4
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true; Layout.minimumHeight: 0 }

                            // 本期 UP 展示：签卡 + 名称 / 徽标
                            Row {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: Math.round(GX.clamp(stageCard.width * 0.028, 12, 22))

                                Item {
                                    id: upCardWrap

                                    readonly property real cardH: Math.round(GX.clamp(stageCard.height * 0.28, 110, 176))

                                    width: Math.round(cardH / 1.38)
                                    height: cardH

                                    GenshinAura {
                                        anchors.centerIn: parent
                                        width: Math.round(upCardWrap.height * 2.2)
                                        height: width
                                        color: "#F2C879"
                                        accent: "#FFE7B8"
                                        rainbow: true
                                        opacity: 0.82
                                    }

                                    GenshinMiniCard {
                                        anchors.fill: parent
                                        item: page.upItem
                                        isTop: true
                                        appear: 1
                                    }
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 5

                                    Rectangle {
                                        width: upTag.implicitWidth + 16
                                        height: 20
                                        radius: 10
                                        gradient: Theme.goldGradient

                                        Text {
                                            id: upTag
                                            anchors.centerIn: parent
                                            text: "本期 UP"
                                            color: "#33240F"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            font.letterSpacing: 1.0
                                        }
                                    }

                                    Text {
                                        text: "鎏金·上上签"
                                        color: Theme.onHero
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 26
                                        font.weight: Font.Bold
                                        font.letterSpacing: 1.4
                                    }

                                    Text {
                                        text: "★★★★★  ·  限定 5★"
                                        color: Theme.goldBright
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 2.0
                                    }

                                    Row {
                                        spacing: 6

                                        Rectangle {
                                            width: upChip1.implicitWidth + 14
                                            height: 20
                                            radius: 10
                                            color: Qt.rgba(0.95, 0.82, 0.55, 0.18)
                                            border.width: 1
                                            border.color: Qt.rgba(0.95, 0.82, 0.55, 0.58)

                                            Text {
                                                id: upChip1
                                                anchors.centerIn: parent
                                                text: "限定 UP"
                                                color: "#FFE7B8"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.DemiBold
                                                font.letterSpacing: 0.4
                                            }
                                        }

                                        Rectangle {
                                            width: upChip2.implicitWidth + 14
                                            height: 20
                                            radius: 10
                                            color: Qt.rgba(0.28, 0.63, 0.57, 0.26)
                                            border.width: 1
                                            border.color: Qt.rgba(0.45, 0.85, 0.77, 0.55)

                                            Text {
                                                id: upChip2
                                                anchors.centerIn: parent
                                                text: "5★ 概率 UP"
                                                color: "#BFE9DF"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.DemiBold
                                                font.letterSpacing: 0.4
                                            }
                                        }
                                    }

                                    Text {
                                        text: "常驻 5★ · 青玉·鸿运签"
                                        color: Theme.onHeroMuted
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.letterSpacing: 0.6
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true; Layout.minimumHeight: 0 }

                            // 保底进度面板
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: pityCol.implicitHeight + 24
                                radius: 18
                                color: Qt.rgba(1, 1, 1, 0.06)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.10)

                                Column {
                                    id: pityCol

                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6

                                    // 5★ 行
                                    RowLayout {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "5★"
                                            color: "#FFE7B8"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                        }

                                        Text {
                                            text: "已垫 " + page.pity5Value + " 抽"
                                            color: Theme.onHero
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignRight
                                            text: "距硬保底 " + page.pity5Remaining + " 抽"
                                            color: Theme.onHeroMuted
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                        }
                                    }

                                    // 5★ 进度条 + 软保底刻度（73/90）
                                    Rectangle {
                                        width: parent.width
                                        height: 7
                                        radius: 3.5
                                        color: Qt.rgba(1, 1, 1, 0.10)

                                        Rectangle {
                                            height: parent.height
                                            radius: parent.radius
                                            width: parent.width * GX.clamp(page.pity5Value / 90, 0, 1)
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: "#FFE7B8" }
                                                GradientStop { position: 1.0; color: "#E2B45E" }
                                            }
                                        }

                                        Rectangle {
                                            x: Math.round(parent.width * (73 / 90))
                                            y: -2
                                            width: 1
                                            height: 11
                                            color: Qt.rgba(1, 0.94, 0.82, 0.62)
                                        }
                                    }

                                    // 4★ 行
                                    RowLayout {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: "4★"
                                            color: "#DCC4F5"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                        }

                                        Text {
                                            text: "已垫 " + page.pity4Value + " 抽"
                                            color: Theme.onHero
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignRight
                                            text: "距 4★ 保底 " + page.pity4Remaining + " 抽"
                                            color: Theme.onHeroMuted
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 7
                                        radius: 3.5
                                        color: Qt.rgba(1, 1, 1, 0.10)

                                        Rectangle {
                                            height: parent.height
                                            radius: parent.radius
                                            width: parent.width * GX.clamp(page.pity4Value / 10, 0, 1)
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: "#DCC4F5" }
                                                GradientStop { position: 1.0; color: "#9A6FD0" }
                                            }
                                        }
                                    }

                                    // 徽标：大/小保底 + 捕获明光连歪计数
                                    Row {
                                        width: parent.width
                                        spacing: 6

                                        Rectangle {
                                            width: guaranteeLabel.implicitWidth + 16
                                            height: 22
                                            radius: 11
                                            color: page.guaranteedValue
                                                   ? Qt.rgba(0.95, 0.82, 0.55, 0.20)
                                                   : Qt.rgba(0.28, 0.63, 0.57, 0.22)
                                            border.width: 1
                                            border.color: page.guaranteedValue
                                                          ? Qt.rgba(0.95, 0.82, 0.55, 0.66)
                                                          : Qt.rgba(0.45, 0.85, 0.77, 0.55)

                                            Text {
                                                id: guaranteeLabel
                                                anchors.centerIn: parent
                                                text: page.guaranteedValue
                                                      ? "大保底 · 下次 5★ 必为 UP"
                                                      : "小保底 · 下次 5★ 50% UP"
                                                color: page.guaranteedValue ? "#FFE7B8" : "#BFE9DF"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                                font.letterSpacing: 0.3
                                            }
                                        }

                                        Rectangle {
                                            visible: page.radianceState
                                            width: radianceLabel.implicitWidth + 16
                                            height: 22
                                            radius: 11
                                            color: Qt.rgba(0.96, 0.78, 0.85, 0.20)
                                            border.width: 1
                                            border.color: Qt.rgba(0.96, 0.78, 0.85, 0.62)

                                            Text {
                                                id: radianceLabel
                                                anchors.centerIn: parent
                                                text: "捕获明光 连歪 " + page.radianceCounterValue + "/3"
                                                color: "#FFE3EC"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                                font.letterSpacing: 0.3
                                            }
                                        }

                                        Rectangle {
                                            visible: !page.radianceState
                                            width: radianceOffLabel.implicitWidth + 16
                                            height: 22
                                            radius: 11
                                            color: Qt.rgba(1, 1, 1, 0.06)
                                            border.width: 1
                                            border.color: Qt.rgba(1, 1, 1, 0.14)

                                            Text {
                                                id: radianceOffLabel
                                                anchors.centerIn: parent
                                                text: "捕获明光 已关闭"
                                                color: Theme.onHeroFaint
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                            }
                                        }
                                    }
                                }
                            }

                            // 模式关闭 / 旧后端提示
                            Rectangle {
                                visible: !page.modeEnabled || !page.pullAvailable
                                Layout.fillWidth: true
                                Layout.preferredHeight: 36
                                radius: 12
                                color: Qt.rgba(0.79, 0.35, 0.29, 0.20)
                                border.width: 1
                                border.color: Qt.rgba(0.94, 0.55, 0.48, 0.45)

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: page.modeEnabled
                                              ? "当前后端不支持祈愿模式"
                                              : "祈愿模式已关闭 · 请前往「设置 → 祈愿」开启"
                                        color: "#FFD9D2"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }

                                    Text {
                                        visible: !page.modeEnabled
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "去设置 ›"
                                        color: "#FFE7B8"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold

                                        MouseArea {
                                            anchors.fill: parent
                                            anchors.margins: -6
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.goSettings()
                                        }
                                    }
                                }
                            }

                            // 主按钮：祈愿 ×1（青玉）/ 祈愿 ×10（鎏金）
                            Row {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 14

                                GenshinWishButton {
                                    id: pullOne

                                    width: Math.round(Math.min(190, (stageCard.width - 54 - 14) / 2))
                                    height: 50
                                    variant: "jade"
                                    iconText: "✦"
                                    text: "祈愿 ×1"
                                    busy: page.busy
                                    interactive: page.modeEnabled && page.pullAvailable
                                    onClicked: page.pull(1)
                                }

                                GenshinWishButton {
                                    id: pullTen

                                    width: Math.round(Math.min(190, (stageCard.width - 54 - 14) / 2))
                                    height: 50
                                    variant: "gold"
                                    iconText: "✧"
                                    text: "祈愿 ×10"
                                    busy: page.busy
                                    interactive: page.modeEnabled && page.pullAvailable
                                    onClicked: page.pull(10)
                                }
                            }

                            // 错误 / 运行提示
                            Text {
                                Layout.fillWidth: true
                                Layout.preferredHeight: page.errorMessage.length > 0 ? 34 : 18
                                text: page.errorMessage.length > 0
                                      ? "⚠  " + page.errorMessage
                                      : (page.busy
                                         ? "星轨流转中 · 请稍候"
                                         : "本地随机 · 概率公开 · 记录保留最近 100 条")
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                color: page.errorMessage.length > 0 ? "#FFC9C0" : Theme.onHeroFaint
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                lineHeight: 1.15
                            }
                        }
                    }
                }

                // ── 祈愿记录白卡 ────────────────────────────────
                Item {
                    id: historySlot

                    width: page.stacked ? contentGrid.width : page.historyWidth
                    height: page.stacked ? 320 : contentFlick.height

                    // 柔和投影（静态叠层）
                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: 3
                        anchors.bottomMargin: -7
                        anchors.leftMargin: -4
                        anchors.rightMargin: -4
                        radius: 26
                        color: Theme.withAlpha(Theme.black, 0.05)
                        z: -2
                    }

                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: 4
                        anchors.bottomMargin: -3
                        anchors.leftMargin: -1
                        anchors.rightMargin: -1
                        radius: 23
                        color: Theme.withAlpha(Theme.black, 0.05)
                        z: -1
                    }

                    Rectangle {
                        id: histBg

                        anchors.fill: parent
                        radius: 22
                        gradient: Theme.paperGradient
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.border, 0.92)

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.leftMargin: 22
                            anchors.rightMargin: 22
                            height: 1
                            color: Theme.withAlpha(Theme.white, 0.9)
                        }
                    }

                    Item {
                        id: histHeader

                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 56

                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "祈愿记录"
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                font.letterSpacing: 0.6
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: countLabel.implicitWidth + 16
                                height: 20
                                radius: 10
                                color: Theme.surfaceMuted
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.border, 0.8)

                                Text {
                                    id: countLabel
                                    anchors.centerIn: parent
                                    text: page.historyItems.length + " / 100"
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 9
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.3
                                }
                            }
                        }

                        PillButton {
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: "清空"
                            tone: "dangerSoft"
                            small: true
                            enabled: page.historyItems.length > 0
                            onClicked: page.askClearHistory()
                        }
                    }

                    Rectangle {
                        id: histDivider

                        anchors.top: histHeader.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        height: 1
                        color: Theme.divider
                    }

                    ListView {
                        id: historyList

                        anchors.top: histDivider.bottom
                        anchors.topMargin: 4
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8
                        clip: true
                        model: page.historyItems
                        spacing: 0
                        boundsBehavior: Flickable.StopAtBounds
                        cacheBuffer: Math.max(0, Math.round(height * 2))

                        ScrollBar.vertical: AppScrollBar {
                            policy: ScrollBar.AsNeeded
                        }

                        delegate: Item {
                            id: historyRow

                            width: historyList.width
                            height: 48

                            readonly property var record: modelData ? modelData : ({})
                            readonly property int rar: GX.rarityOf(record)
                            readonly property bool rad: GX.isRadianceItem(record)
                            readonly property bool feat: GX.isFeaturedItem(record)
                            readonly property var info: GX.rarityInfo(rar, rad)
                            readonly property color tagFg: rad
                                                            ? "#A65475"
                                                            : (rar >= 5 ? "#8A6A24" : info.deep)
                            readonly property string timeText: {
                                var t = record && record.time !== undefined ? String(record.time) : ""
                                var s = GX.shortTime(t)
                                return s.length > 0 ? s : "刚刚"
                            }

                            Rectangle {
                                id: rarityTag

                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: historyRow.rad ? 42 : 38
                                height: 22
                                radius: 8
                                color: GX.rgba(historyRow.info.base, 0.16)
                                border.width: 1
                                border.color: GX.rgba(historyRow.info.base, 0.55)

                                Text {
                                    anchors.centerIn: parent
                                    text: historyRow.rad ? "明光" : (historyRow.rar + "★")
                                    color: historyRow.tagFg
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.2
                                }
                            }

                            Column {
                                anchors.left: rarityTag.right
                                anchors.leftMargin: 10
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2

                                Text {
                                    width: parent.width
                                    text: historyRow.record && historyRow.record.name
                                          ? historyRow.record.name : "素笺·平安签"
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                Row {
                                    spacing: 5

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: historyRow.timeText
                                        color: Theme.textTertiary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.letterSpacing: 0.2
                                    }

                                    Rectangle {
                                        visible: historyRow.feat
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: upBadge.implicitWidth + 10
                                        height: 16
                                        radius: 8
                                        color: Qt.rgba(0.72, 0.58, 0.25, 0.14)
                                        border.width: 1
                                        border.color: Qt.rgba(0.72, 0.58, 0.25, 0.44)

                                        Text {
                                            id: upBadge
                                            anchors.centerIn: parent
                                            text: "UP"
                                            color: "#8A6A24"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            font.letterSpacing: 0.2
                                        }
                                    }

                                    Rectangle {
                                        visible: historyRow.rad
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: radBadge.implicitWidth + 10
                                        height: 16
                                        radius: 8
                                        color: Qt.rgba(0.90, 0.65, 0.75, 0.20)
                                        border.width: 1
                                        border.color: Qt.rgba(0.90, 0.65, 0.75, 0.52)

                                        Text {
                                            id: radBadge
                                            anchors.centerIn: parent
                                            text: "捕获明光"
                                            color: "#A65475"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            font.letterSpacing: 0.2
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                anchors.left: parent.left
                                anchors.leftMargin: 60
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.bottom: parent.bottom
                                height: 1
                                color: Theme.withAlpha(Theme.divider, 0.78)
                                visible: index < page.historyItems.length - 1
                            }
                        }
                    }

                    // 空状态
                    Column {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 14
                        spacing: 7
                        visible: page.historyItems.length === 0
                        opacity: page.historyItems.length === 0 ? 1 : 0

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 46
                            height: 46
                            radius: 15
                            gradient: Gradient {
                                orientation: Gradient.Vertical
                                GradientStop { position: 0.0; color: "#F3E6CF" }
                                GradientStop { position: 1.0; color: "#EAD9BC" }
                            }
                            border.width: 1
                            border.color: Theme.withAlpha(Theme.gold, 0.42)

                            Text {
                                anchors.centerIn: parent
                                text: "签"
                                color: Theme.goldText
                                font.family: Theme.fontFamily
                                font.pixelSize: 20
                                font.weight: Font.Bold
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "还没有祈愿记录"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "愿第一签，如你所愿"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                        }
                    }
                }
            }
        }
    }

    // ══════════════════════════════════════════════════════════
    // 玻璃弹层：规则 / 快捷设置 / 确认
    // ══════════════════════════════════════════════════════════
    Item {
        id: modalLayer

        anchors.fill: parent
        z: 500
        visible: page.modalVisible || modalSpring.value > 0.02
        opacity: modalSpring.value

        SpringValue {
            id: modalSpring

            target: page.modalVisible ? 1.0 : 0.0
            response: page.modalVisible ? Theme.springResponseDialog : 0.25
            dampingFraction: page.modalVisible ? Theme.springDampingDialog : 0.98
            reduceMotion: !page.motionSetting
        }

        // 基础压暗遮罩：点击空白关闭当前弹层
        Rectangle {
            anchors.fill: parent
            color: Theme.withAlpha(Theme.ink, 0.40)

            MouseArea {
                anchors.fill: parent
                onClicked: page.handleScrimClick()
            }
        }

        // Esc 关闭当前弹层
        Shortcut {
            sequence: "Esc"
            context: Qt.WindowShortcut
            enabled: page.modalVisible && !page.overlayOpen
            onActivated: page.closeTopModal()
        }

        // ── 概率规则 ──────────────────────────────────────────
        GlassPanel {
            id: rulesPanel

            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(14, Math.round((page.height - height) / 2))
            visible: page.rulesOpen
            z: 3
            width: Math.min(660, page.width - 72)
            radius: Theme.radiusDialog + 2
            strong: true
            tint: Qt.rgba(0.992, 0.984, 0.968, 0.975)
            shadowEnabled: true
            shadowStrength: 2.2
            padding: 24
            spacing: 0
            scale: 0.97 + 0.03 * Math.min(1, modalSpring.value)

            Column {
                width: parent.width
                spacing: 11

                Row {
                    width: parent.width
                    spacing: 10

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 30
                        height: 30
                        radius: 9
                        gradient: Gradient {
                            orientation: Gradient.Vertical
                            GradientStop { position: 0.0; color: "#C95743" }
                            GradientStop { position: 1.0; color: "#A13A2C" }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: "签"
                            color: Theme.onHero
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                            font.weight: Font.Bold
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Text {
                            text: "祈愿规则与概率"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        }

                        Text {
                            text: "撷光祈愿 · 公开概率 · 本机离线随机"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.letterSpacing: 0.4
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.withAlpha(Theme.divider, 0.9)
                }

                RuleItem {
                    title: "5★ 概率"
                    body: "基础概率 0.6%；第 74 抽起进入软保底，每抽 +6%；第 90 抽必出 5★（硬保底）。"
                }

                RuleItem {
                    title: "4★ 概率"
                    body: "基础概率 5.1%；每 10 抽内必出 4★（硬保底）。"
                }

                RuleItem {
                    title: "大保底 / 小保底"
                    body: "本期 UP「鎏金·上上签」占 5★ 的 50%。若上一次 5★ 为常驻，则下一次 5★ 必为本期 UP（大保底）；180 抽内必得本期 UP。"
                }

                RuleItem {
                    title: "捕获明光"
                    body: "开启后：连续歪两次后概率触发、连续歪三次必触发；触发时本次 5★ 直接成为本期 UP，并播放粉金明光演出（可随时跳过）。"
                }

                RuleItem {
                    title: "十连与记录"
                    body: "默认快速预览：流星只播一次，最高稀有度一张完整揭示，其余 9 张依次落位；开启「十连完整逐抽」后逐张完整揭示。祈愿记录保留最近 100 条。"
                }

                RuleItem {
                    title: "重置与演出"
                    body: "「重置保底」只清空已垫抽数、大保底与明光连歪计数，不删除记录。演出中可按 Esc / 空格或点「跳过」直接查看结果；画质可选自动 / 高 / 中 / 低。"
                }

                Item {
                    width: parent.width
                    height: 38

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "本页所有概率由本机离线随机实现"
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                    }

                    PillButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "知道了"
                        tone: "jade"
                        onClicked: page.closeRules()
                    }
                }
            }
        }

        // ── 快捷设置 ──────────────────────────────────────────
        GlassPanel {
            id: settingsPanel

            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(14, Math.round((page.height - height) / 2))
            visible: page.settingsOpen
            z: 3
            width: Math.min(600, page.width - 64)
            radius: Theme.radiusDialog + 2
            strong: true
            tint: Qt.rgba(0.992, 0.984, 0.968, 0.975)
            shadowEnabled: true
            shadowStrength: 2.2
            padding: 24
            spacing: 0
            scale: 0.97 + 0.03 * Math.min(1, modalSpring.value)

            Column {
                width: parent.width
                spacing: 12

                // 标题
                Item {
                    width: parent.width
                    height: 38

                    Column {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Text {
                            text: "祈愿设置"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        }

                        Text {
                            text: "演出、明光与记录 · 仅影响本机祈愿模式"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.letterSpacing: 0.3
                        }
                    }

                    PillButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "✕"
                        tone: "ghost"
                        small: true
                        onClicked: page.closeSettings()
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.withAlpha(Theme.divider, 0.9)
                }

                // 画质分段
                Item {
                    width: parent.width
                    height: 66

                    Column {
                        anchors.left: parent.left
                        anchors.right: qualitySeg.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3

                        Text {
                            text: "演出画质"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            text: "自动 = 高；中档减粒子 + 窄光柱；低档仅颜色切换与卡片翻转，无拖尾 / 光柱 / boom"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            wrapMode: Text.Wrap
                            lineHeight: 1.2
                        }
                    }

                    SegmentedControl {
                        id: qualitySeg

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 236
                        compact: true
                        options: ["自动", "高", "中", "低"]
                        currentIndex: page.qualityState
                        onSelected: function(index) { page.setQuality(index) }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.withAlpha(Theme.divider, 0.75)
                }

                // 捕获明光
                Item {
                    width: parent.width
                    height: 52

                    Column {
                        anchors.left: parent.left
                        anchors.right: radianceSwitch.left
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Text {
                            text: "捕获明光"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            text: "连歪两次后概率触发、三次必触发，本次 5★ 直接成为 UP（粉金演出）"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    IosSwitch {
                        id: radianceSwitch

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        checked: page.radianceState
                        onToggled: function(value) { page.setRadiance(value) }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.withAlpha(Theme.divider, 0.75)
                }

                // 十连完整逐抽
                Item {
                    width: parent.width
                    height: 52

                    Column {
                        anchors.left: parent.left
                        anchors.right: fullTenSwitch.left
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Text {
                            text: "十连完整逐抽"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            text: "默认关闭 = 快速预览（最高稀有度完整揭示 + 其余 9 张依次落位）；开启后逐张完整揭示"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    IosSwitch {
                        id: fullTenSwitch

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        checked: page.fullTenState
                        onToggled: function(value) { page.setFullTen(value) }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.withAlpha(Theme.divider, 0.75)
                }

                // 演示：下一抽必出明光 5★
                Item {
                    width: parent.width
                    height: 52

                    Column {
                        anchors.left: parent.left
                        anchors.right: demoSwitch.left
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Text {
                            text: "演示：下一抽必出明光 5★"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            text: "仅用于演示捕获明光演出；成功抽取后由后端自动关闭"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    IosSwitch {
                        id: demoSwitch

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        checked: page.demoState
                        onToggled: function(value) { page.setDemo(value) }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.withAlpha(Theme.divider, 0.9)
                }

                // 保底 / 记录操作 + 完成
                Item {
                    width: parent.width
                    height: 38

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        PillButton {
                            text: "重置保底"
                            tone: "dangerSoft"
                            onClicked: page.askResetPity()
                        }

                        PillButton {
                            text: "清空记录"
                            tone: "dangerSoft"
                            enabled: page.historyItems.length > 0
                            onClicked: page.askClearHistory()
                        }
                    }

                    PillButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "完成"
                        tone: "jade"
                        onClicked: page.closeSettings()
                    }
                }
            }
        }

        // ── 确认弹窗（覆盖在设置 / 页面之上）─────────────────
        Rectangle {
            anchors.fill: parent
            z: 4
            visible: page.confirmOpen
            color: Theme.withAlpha(Theme.ink, 0.36)

            MouseArea {
                anchors.fill: parent
                onClicked: page.confirmCancel()
            }
        }

        GlassPanel {
            id: confirmPanel

            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(16, Math.round((page.height - height) / 2))
            visible: page.confirmOpen
            z: 5
            width: Math.min(430, page.width - 80)
            radius: Theme.radiusDialog + 2
            strong: true
            tint: Qt.rgba(0.992, 0.984, 0.968, 0.98)
            shadowEnabled: true
            shadowStrength: 2.4
            padding: 26
            spacing: 0

            Column {
                width: parent.width
                spacing: 14

                Row {
                    spacing: 10

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 30
                        height: 30
                        radius: 9
                        gradient: Gradient {
                            orientation: Gradient.Vertical
                            GradientStop { position: 0.0; color: Theme.cinnabar }
                            GradientStop { position: 1.0; color: Theme.cinnabarHover }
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
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.confirmKind === "resetPity" ? "重置祈愿保底？" : "清空祈愿记录？"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                        font.weight: Font.Bold
                        font.letterSpacing: 0.4
                    }
                }

                Text {
                    width: parent.width
                    text: page.confirmKind === "resetPity"
                          ? "将把 5★ / 4★ 已垫抽数、大保底与捕获明光连歪计数归零；已获得的祈愿记录与累计祈愿次数不受影响。"
                          : "将清除最近 100 条祈愿记录，且无法恢复；已垫保底与累计祈愿次数不受影响。"
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                    lineHeight: 1.35
                }

                Item {
                    width: parent.width
                    height: 38

                    PillButton {
                        id: confirmCancelBtn

                        anchors.right: confirmOkBtn.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: "取消"
                        tone: "ghost"
                        onClicked: page.confirmCancel()
                    }

                    PillButton {
                        id: confirmOkBtn

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.confirmKind === "resetPity" ? "重置保底" : "清空记录"
                        tone: "danger"
                        onClicked: page.confirmAccept()
                    }
                }
            }
        }
    }

    // ── Toast ─────────────────────────────────────────────────
    Rectangle {
        id: toast

        anchors.horizontalCenter: parent.horizontalCenter
        y: page.height - page.pageMargin - 46
        z: 600
        width: toastText.implicitWidth + 30
        height: 36
        radius: 18
        visible: page.toastMessage.length > 0
        color: Theme.withAlpha(Theme.ink, 0.93)
        border.width: 1
        border.color: Theme.withAlpha(Theme.goldBright, 0.42)

        Text {
            id: toastText
            anchors.centerIn: parent
            text: page.toastMessage
            color: Theme.onHero
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.weight: Font.DemiBold
            font.letterSpacing: 0.3
        }
    }

    Timer {
        id: toastTimer

        interval: 2200
        repeat: false
        onTriggered: page.toastMessage = ""
    }

    // ══════════════════════════════════════════════════════════
    // 祈愿演出 Overlay：挂到 Overlay.overlay，覆盖整窗
    // ══════════════════════════════════════════════════════════
    GenshinWishOverlay {
        id: wishOverlay

        parent: Overlay.overlay
        anchors.fill: parent
        z: 200

        onClosed: page.handleOverlayClosed()
        onAgainRequested: function(count) { page.handleAgain(count) }
    }

    // ══════════════════════════════════════════════════════════
    // 内联小组件
    // ══════════════════════════════════════════════════════════

    /*! 轻量胶囊按钮：glass / jade / gold / danger / dangerSoft / ghost */
    component PillButton: Item {
        id: pillRoot

        property string text: ""
        property string iconText: ""
        property string tone: "glass"
        property bool small: false
        signal clicked()

        readonly property bool motionReduced: (typeof backendBridge !== "undefined" && backendBridge)
                                             ? backendBridge.motionEnabled === false : false
        readonly property bool hovered: pillMouse.containsMouse && enabled
        readonly property color bodyTop: {
            if (tone === "jade") return "#2F8778"
            if (tone === "gold") return "#E0BA74"
            if (tone === "danger") return "#CE5C47"
            if (tone === "dangerSoft") return "#FBEDE7"
            if (tone === "ghost") return "transparent"
            return Qt.rgba(1, 1, 1, 0.84)
        }
        readonly property color bodyBottom: {
            if (tone === "jade") return "#1F6359"
            if (tone === "gold") return "#C39A4E"
            if (tone === "danger") return "#B04532"
            if (tone === "dangerSoft") return "#F6E1D9"
            if (tone === "ghost") return "transparent"
            return Qt.rgba(0.97, 0.96, 0.94, 0.88)
        }
        readonly property color labelColor: {
            if (tone === "jade" || tone === "danger") return Theme.onHero
            if (tone === "gold") return "#33240F"
            if (tone === "dangerSoft") return Theme.cinnabar
            if (tone === "ghost") return Theme.textSecondary
            return Theme.textPrimary
        }
        readonly property color borderColor: {
            if (tone === "jade") return Qt.rgba(1, 0.95, 0.85, 0.42)
            if (tone === "gold") return Qt.rgba(1, 0.97, 0.88, 0.62)
            if (tone === "danger") return Qt.rgba(1, 0.90, 0.84, 0.48)
            if (tone === "dangerSoft") return Qt.rgba(0.75, 0.31, 0.24, 0.30)
            if (tone === "ghost") return Theme.withAlpha(Theme.borderStrong, 0.7)
            return Theme.glassBorder
        }

        implicitWidth: pillRow.implicitWidth + (small ? 22 : 30)
        implicitHeight: small ? 30 : 38
        width: implicitWidth
        height: implicitHeight
        opacity: enabled ? 1.0 : 0.42

        SpringValue {
            id: pillPress

            target: pillMouse.pressed && pillRoot.enabled ? 0.955 : 1.0
            response: Theme.springResponseButton
            dampingFraction: Theme.springDampingButton
            reduceMotion: pillRoot.motionReduced
        }

        scale: pillPress.value
        transformOrigin: Item.Center

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: pillRoot.bodyTop }
                GradientStop { position: 1.0; color: pillRoot.bodyBottom }
            }
            border.width: 1
            border.color: pillRoot.borderColor

            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: pillRoot.tone === "ghost" || pillRoot.tone === "dangerSoft"
                       ? Theme.withAlpha(Theme.primary, 0.08) : Theme.white
                opacity: pillRoot.hovered
                         ? (pillRoot.tone === "ghost" || pillRoot.tone === "dangerSoft" ? 1.0 : 0.18)
                         : 0.0
            }
        }

        Row {
            id: pillRow

            anchors.centerIn: parent
            spacing: 5

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: pillRoot.iconText.length > 0
                text: pillRoot.iconText
                color: pillRoot.labelColor
                font.family: Theme.fontFamily
                font.pixelSize: pillRoot.small ? 10 : 12
                opacity: 0.9
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: pillRoot.text
                color: pillRoot.labelColor
                font.family: Theme.fontFamily
                font.pixelSize: pillRoot.small ? 11 : 13
                font.weight: Font.DemiBold
                font.letterSpacing: 0.4
            }
        }

        MouseArea {
            id: pillMouse

            anchors.fill: parent
            hoverEnabled: true
            enabled: pillRoot.enabled
            cursorShape: pillRoot.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: pillRoot.clicked()
        }
    }

    /*! 规则条目：金色圆点 + 标题 + 自动换行说明 */
    component RuleItem: Item {
        id: ruleRoot

        property string title: ""
        property string body: ""

        width: parent ? parent.width : 0
        implicitHeight: ruleCol.implicitHeight
        height: implicitHeight

        Rectangle {
            x: 2
            y: 6
            width: 5
            height: 5
            radius: 2.5
            color: Theme.gold
        }

        Column {
            id: ruleCol

            x: 16
            width: Math.max(0, ruleRoot.width - 16)
            spacing: 2

            Text {
                text: ruleRoot.title
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.letterSpacing: 0.2
            }

            Text {
                width: parent.width
                text: ruleRoot.body
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: 11
                wrapMode: Text.Wrap
                lineHeight: 1.28
            }
        }
    }
}
