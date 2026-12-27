import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

import ".."
import "../components"

/*!
    全局设置页 · V1.3.0「iOS 现代艺术 · Liquid Glass」。
    - 偏好概览：浅色玻璃卡 + 声音 / 动效 / 祈愿 / 存储四项状态
    - 外观与体验：主题展示、音效、动效
    - 祈愿设置（仅当新版后端提供 genshinModeEnabled 时显示）：启用祈愿模式、捕获明光、
      祈愿动画质量（自动/高/中/低）、十连完整演出、演示明光、保底状态与重置保底
    - 数据管理：备份 / 恢复 / 抹除（只清名单、历史与防连抽状态）
    - 数据与存储：数据文件路径、存储模式、Schema 版本与自动保存提示
    - 隐藏入口：密码验证后进入抽签控制台（高级设置，页面 7）
    - 弹窗统一为暖白玻璃面板 + 鎏金细线；确认 / 危险操作使用 Theme.cinnabar
    - 旧后端 / 桩环境：V1.3.0 祈愿属性与方法全部用 typeof 保护，
      缺失时整组隐藏，页面其余功能照常显示与操作
*/
Item {
    id: page

    objectName: "settingsPage"
    anchors.fill: parent

    // ── 既有状态（保留全部旧属性名） ──
    property string pendingRestorePath: ""
    property string restoreError: ""
    property string developerError: ""
    readonly property string developerPassword: "LuvXcm080511"

    // ── 后端能力探测（旧后端 / 桩环境容错） ──
    readonly property bool backendReady: typeof backendBridge !== "undefined" && backendBridge !== null
    readonly property bool genshinAvailable: page.backendReady
                                             && typeof backendBridge.genshinModeEnabled !== "undefined"
    readonly property bool genshinSettingsSignal: page.backendReady
                                                   && typeof backendBridge.genshinSettingsChanged !== "undefined"
    readonly property bool genshinStateSignal: page.backendReady
                                                && typeof backendBridge.genshinStateChanged !== "undefined"
    readonly property bool radianceSettingSupported: page.genshinAvailable
                                                     && typeof backendBridge.capturingRadianceEnabled !== "undefined"
    readonly property bool qualitySettingSupported: page.genshinAvailable
                                                    && typeof backendBridge.genshinQuality !== "undefined"
    readonly property bool fullTenSettingSupported: page.genshinAvailable
                                                    && typeof backendBridge.genshinFullTenPull !== "undefined"
    readonly property bool demoSettingSupported: page.genshinAvailable
                                                 && typeof backendBridge.genshinDemoRadiance !== "undefined"
    readonly property bool genshinResetSupported: page.genshinAvailable
                                                  && typeof backendBridge.resetGenshinPity === "function"

    // ── 祈愿设置 / 保底状态：由 syncGenshin* 从后端读取，旧后端下保持安全默认值 ──
    property bool genshinModeOn: false
    property bool capturingRadianceOn: false
    property int genshinQualityIndex: 0
    property bool genshinFullTenPullOn: false
    property bool genshinDemoRadianceOn: false
    property int pity5Count: 0
    property int pity4Count: 0
    property bool genshinGuaranteed: false
    property int radianceCount: 0
    property int genshinPullCount: 0

    readonly property string appVersion: (Qt.application.version && String(Qt.application.version).length > 0)
                                         ? String(Qt.application.version) : "1.3.0"

    // ─────────────────────────────────────────────────────────────
    // 既有行为（签名与语义保持不变）
    // ─────────────────────────────────────────────────────────────
    function showToast(message) {
        toast.show(message)
    }

    function openDeveloperConsole() {
        developerError = ""
        passwordField.text = ""
        developerDialog.open()
        Qt.callLater(function() {
            passwordField.forceActiveFocus()
        })
    }

    function confirmDeveloperPassword() {
        if (passwordField.text !== developerPassword) {
            developerError = "密码不对，再想想"
            passwordField.text = ""
            passwordField.forceActiveFocus()
            return
        }

        developerError = ""
        developerDialog.close()
        if (Window.window && typeof Window.window.navigate === "function")
            Window.window.navigate(7)
    }

    function copyDatabasePath() {
        var path = backendBridge.databasePath
        if (!path || path.length === 0) {
            showToast("数据文件路径尚未确定")
            return
        }
        pathClipboard.selectAll()
        pathClipboard.copy()
        pathClipboard.deselect()
        showToast("数据文件路径已复制")
    }

    // ─────────────────────────────────────────────────────────────
    // 祈愿设置：同步 / 写入 / 重置
    // 说明：所有新增后端属性与方法都先判断存在性，旧后端下这些函数直接走安全分支。
    // ─────────────────────────────────────────────────────────────
    function syncGenshinSettings() {
        if (!page.genshinAvailable) {
            page.genshinModeOn = false
            page.capturingRadianceOn = false
            page.genshinQualityIndex = 0
            page.genshinFullTenPullOn = false
            page.genshinDemoRadianceOn = false
            return
        }

        page.genshinModeOn = backendBridge.genshinModeEnabled === true
        page.capturingRadianceOn = page.radianceSettingSupported
                ? backendBridge.capturingRadianceEnabled === true : false
        page.genshinQualityIndex = page.qualitySettingSupported
                ? Math.max(0, Math.min(3, Math.round(Number(backendBridge.genshinQuality) || 0))) : 0
        page.genshinFullTenPullOn = page.fullTenSettingSupported
                ? backendBridge.genshinFullTenPull === true : false
        page.genshinDemoRadianceOn = page.demoSettingSupported
                ? backendBridge.genshinDemoRadiance === true : false
    }

    function syncGenshinState() {
        if (!page.genshinAvailable) {
            page.pity5Count = 0
            page.pity4Count = 0
            page.genshinGuaranteed = false
            page.radianceCount = 0
            page.genshinPullCount = 0
            return
        }

        page.pity5Count = typeof backendBridge.pity5 !== "undefined"
                ? Math.max(0, Math.min(90, Math.round(Number(backendBridge.pity5) || 0))) : 0
        page.pity4Count = typeof backendBridge.pity4 !== "undefined"
                ? Math.max(0, Math.min(10, Math.round(Number(backendBridge.pity4) || 0))) : 0
        page.genshinGuaranteed = typeof backendBridge.guaranteedUP !== "undefined"
                && backendBridge.guaranteedUP === true
        page.radianceCount = typeof backendBridge.radianceCounter !== "undefined"
                ? Math.max(0, Math.min(3, Math.round(Number(backendBridge.radianceCounter) || 0))) : 0
        page.genshinPullCount = typeof backendBridge.genshinPulls !== "undefined"
                ? Math.max(0, Math.round(Number(backendBridge.genshinPulls) || 0)) : 0
    }

    function setGenshinMode(value) {
        if (!page.genshinAvailable)
            return
        backendBridge.genshinModeEnabled = value === true
        page.syncGenshinSettings()
    }

    function setCapturingRadiance(value) {
        if (!page.radianceSettingSupported)
            return
        backendBridge.capturingRadianceEnabled = value === true
        page.syncGenshinSettings()
    }

    function setGenshinQuality(index) {
        if (!page.qualitySettingSupported)
            return
        var value = Math.max(0, Math.min(3, Math.round(Number(index) || 0)))
        backendBridge.genshinQuality = value
        page.syncGenshinSettings()
        // 后端可能夹紧或拒绝写入：把分段控件拉回真实值（本函数只由分段控件 onSelected 调用）
        if (page.genshinQualityIndex !== value
                && typeof qualitySeg !== "undefined" && qualitySeg) {
            qualitySeg.currentIndex = page.genshinQualityIndex
        }
    }

    function setGenshinFullTenPull(value) {
        if (!page.fullTenSettingSupported)
            return
        backendBridge.genshinFullTenPull = value === true
        page.syncGenshinSettings()
    }

    function setGenshinDemoRadiance(value) {
        if (!page.demoSettingSupported)
            return
        backendBridge.genshinDemoRadiance = value === true
        page.syncGenshinSettings()
    }

    function genshinQualityLabel(index) {
        if (index === 1)
            return "高"
        if (index === 2)
            return "中"
        if (index === 3)
            return "低"
        return "自动"
    }

    function genshinPityStateKey() {
        return page.pity5Count + ":" + page.pity4Count + ":"
                + (page.genshinGuaranteed ? "1" : "0") + ":" + page.radianceCount
    }

    function openResetPityDialog() {
        if (!page.genshinAvailable)
            return
        page.syncGenshinState()
        resetPityDialog.open()
    }

    function confirmResetGenshinPity() {
        resetPityDialog.close()
        if (!page.genshinResetSupported) {
            page.showToast("当前后端不支持重置保底")
            return
        }

        // 后端重置是同步写库：对比前后状态即可判断成功 / 回滚 / 本就清零
        var before = page.genshinPityStateKey()
        var reason = ""
        backendBridge.resetGenshinPity()
        page.syncGenshinState()
        page.syncGenshinSettings()
        var after = page.genshinPityStateKey()

        if (after !== before) {
            page.showToast("祈愿保底计数已重置")
            return
        }

        if (before !== "0:0:0:0") {
            if (page.backendReady && typeof backendBridge.storageError === "string")
                reason = String(backendBridge.storageError)
            page.showToast(reason.length > 0 ? "重置失败：" + reason : "重置失败，请稍后再试")
            return
        }

        page.showToast("保底计数已是清零状态")
    }

    Component.onCompleted: {
        page.syncGenshinSettings()
        page.syncGenshinState()
    }

    // 每次进入页面重新同步一次，避免在祈愿页改过设置 / 演示自动清除后看到旧值
    onVisibleChanged: {
        if (visible) {
            page.syncGenshinSettings()
            page.syncGenshinState()
        }
    }

    // 只有后端确实提供对应信号时才连接；旧后端下 target 为 null，不会产生“无此信号”警告
    Connections {
        target: (page.genshinAvailable && page.genshinSettingsSignal) ? backendBridge : null

        function onGenshinSettingsChanged() {
            page.syncGenshinSettings()
        }
    }

    Connections {
        target: (page.genshinAvailable && page.genshinStateSignal) ? backendBridge : null

        function onGenshinStateChanged() {
            page.syncGenshinState()
        }
    }

    // 分段控件点击后其 currentIndex 绑定会被内部赋值打断，外部变更由这里回写
    Connections {
        target: page

        function onGenshinQualityIndexChanged() {
            if (typeof qualitySeg !== "undefined" && qualitySeg)
                qualitySeg.currentIndex = page.genshinQualityIndex
        }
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
                title: "设置"
                subtitle: "让撷签更贴合你的课堂习惯"
            }
        }

        Flickable {
            id: flick

            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true
            contentWidth: width
            contentHeight: settingsColumn.height + 12
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600

            ScrollBar.vertical: AppScrollBar {
                policy: ScrollBar.AsNeeded
            }

            Column {
                id: settingsColumn

                width: flick.width
                spacing: 0

                // ─────────────────────────────────────────────────
                // 偏好概览：浅色玻璃卡 + 实时状态
                // ─────────────────────────────────────────────────
                GlassPanel {
                    id: overview

                    width: parent.width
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
                                text: "设"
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
                                    text: "偏好概览"
                                    color: Theme.goldText
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontMicro
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 1.8
                                }
                            }

                            Row {
                                height: 30
                                spacing: 8

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "撷签设置"
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 24
                                    font.weight: Font.Bold
                                }

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 22
                                    width: versionLabel.implicitWidth + 18
                                    radius: 11
                                    color: Theme.goldSoft
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.gold, 0.35)

                                    Text {
                                        id: versionLabel
                                        anchors.centerIn: parent
                                        text: "v" + page.appVersion
                                        color: Theme.goldText
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 0.4
                                    }
                                }
                            }

                            Text {
                                width: parent.width
                                text: "离线 · 本机 · 所有改动即时保存"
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
                                cellWidth: 58
                                value: backendBridge.soundEnabled ? "开" : "关"
                                valueColor: backendBridge.soundEnabled ? Theme.primary : Theme.textTertiary
                                label: "声音"
                            }

                            StatDivider {}

                            StatCell {
                                cellWidth: 58
                                value: backendBridge.motionEnabled ? "开" : "关"
                                valueColor: backendBridge.motionEnabled ? Theme.primary : Theme.textTertiary
                                label: "动效"
                            }

                            StatDivider {}

                            StatCell {
                                cellWidth: 62
                                value: page.genshinAvailable ? (page.genshinModeOn ? "开" : "关") : "—"
                                valueColor: !page.genshinAvailable
                                            ? Theme.textTertiary
                                            : (page.genshinModeOn ? Theme.primary : Theme.textTertiary)
                                label: "祈愿"
                            }

                            StatDivider {}

                            StatCell {
                                cellWidth: 66
                                value: backendBridge.storageReady ? "就绪" : "只读"
                                valueColor: backendBridge.storageReady ? Theme.success : Theme.warning
                                label: "存储"
                            }
                        }
                    }
                }

                // ─────────────────────────────────────────────────
                // 外观与体验
                // ─────────────────────────────────────────────────
                SectionLabel {
                    label: "外观与体验"
                    topPadding: 22
                }

                GroupedList {
                    ListRow {
                        first: true
                        height: 64

                        Item {
                            anchors.fill: parent

                            Row {
                                id: themeBadgeRow
                                anchors.left: parent.left
                                anchors.leftMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12

                                GlyphBadge {
                                    glyph: "色"
                                    tone: "gold"
                                }
                            }

                            Column {
                                anchors.left: themeBadgeRow.right
                                anchors.leftMargin: 12
                                anchors.right: swatchRow.left
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3

                                Text {
                                    text: "主题"
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                }

                                Text {
                                    width: parent.width
                                    text: "浅色 iOS 玻璃 · 青玉 / 鎏金 / 朱砂 / 暖白"
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                    elide: Text.ElideRight
                                }
                            }

                            Row {
                                id: swatchRow
                                anchors.right: parent.right
                                anchors.rightMargin: 18
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6

                                Repeater {
                                    model: [
                                        { "tone": Theme.primary, "edge": Theme.withAlpha(Theme.primaryPressed, 0.30) },
                                        { "tone": Theme.gold, "edge": Theme.withAlpha(Theme.goldText, 0.30) },
                                        { "tone": Theme.cinnabar, "edge": Theme.withAlpha(Theme.cinnabarHover, 0.30) },
                                        { "tone": Theme.surface, "edge": Theme.withAlpha(Theme.ink, 0.18) }
                                    ]

                                    Rectangle {
                                        width: 14
                                        height: 14
                                        radius: 7
                                        color: modelData.tone
                                        border.width: 1
                                        border.color: modelData.edge
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }
                        }
                    }

                    ListRow {
                        height: 64

                        ToggleRow {
                            glyph: "音"
                            title: "音效"
                            subtitle: "抽取与揭晓时播放提示音"
                            checked: backendBridge.soundEnabled
                            onToggled: function(value) {
                                backendBridge.soundEnabled = value
                            }
                        }
                    }

                    ListRow {
                        height: 64

                        ToggleRow {
                            glyph: "动"
                            title: "动效"
                            subtitle: "转盘旋转与揭晓的完整动画"
                            checked: backendBridge.motionEnabled
                            onToggled: function(value) {
                                backendBridge.motionEnabled = value
                            }
                        }
                    }
                }

                // ─────────────────────────────────────────────────
                // 祈愿设置（仅新版后端提供 genshinModeEnabled 时显示；关闭模式后分组仍保留）
                // ─────────────────────────────────────────────────
                Column {
                    id: genshinSection
                    objectName: "genshinSection"

                    visible: page.genshinAvailable
                    width: parent.width
                    spacing: 0

                    SectionLabel {
                        label: "祈愿设置"
                        topPadding: 22
                    }

                    GroupedList {
                        // 保底 / 大保底 / 明光 / 累计次数概览
                        ListRow {
                            first: true
                            height: 108

                            Item {
                                anchors.fill: parent

                                GlyphBadge {
                                    id: genshinStatusBadge
                                    glyph: "祈"
                                    tone: "gold"
                                    anchors.left: parent.left
                                    anchors.leftMargin: 16
                                    anchors.top: parent.top
                                    anchors.topMargin: 18
                                }

                                Column {
                                    anchors.left: genshinStatusBadge.right
                                    anchors.leftMargin: 12
                                    anchors.right: parent.right
                                    anchors.rightMargin: 18
                                    anchors.top: parent.top
                                    anchors.topMargin: 16
                                    spacing: 10

                                    Row {
                                        height: 22
                                        spacing: 8

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "保底与明光"
                                            color: Theme.textPrimary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontBody
                                            font.weight: Font.DemiBold
                                        }

                                        StatusPill {
                                            anchors.verticalCenter: parent.verticalCenter
                                            label: page.genshinGuaranteed
                                                   ? "大保底 · 下次 5★ 必为 UP" : "小保底"
                                            bg: page.genshinGuaranteed ? Theme.goldSoft : Theme.surfaceMuted
                                            fg: page.genshinGuaranteed ? Theme.goldText : Theme.textSecondary
                                        }

                                        StatusPill {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: page.capturingRadianceOn
                                            label: "明光 " + page.radianceCount + "/3"
                                            bg: page.radianceCount > 0 ? Theme.cinnabarSoft : Theme.surfaceMuted
                                            fg: page.radianceCount > 0 ? Theme.cinnabar : Theme.textSecondary
                                        }

                                        StatusPill {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: !page.capturingRadianceOn
                                            label: "明光已关闭"
                                            bg: Theme.surfaceMuted
                                            fg: Theme.textTertiary
                                        }

                                        StatusPill {
                                            anchors.verticalCenter: parent.verticalCenter
                                            label: "累计 " + page.genshinPullCount + " 抽"
                                            bg: Theme.surfaceMuted
                                            fg: Theme.textSecondary
                                        }

                                        StatusPill {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: page.genshinDemoRadianceOn
                                            label: "下一抽演示明光"
                                            bg: Theme.cinnabarSoft
                                            fg: Theme.cinnabar
                                        }

                                        StatusPill {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: !page.genshinModeOn
                                            label: "祈愿模式已关闭"
                                            bg: Theme.surfaceMuted
                                            fg: Theme.textSecondary
                                        }
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: 20

                                        PityBar {
                                            width: (parent.width - 20) / 2
                                            title: "5★ 已垫 " + page.pity5Count + " 抽"
                                            hint: page.pity5Count >= 90
                                                  ? "已达 90 抽保底"
                                                  : "距保底 " + (90 - page.pity5Count) + " 抽"
                                            value: page.pity5Count
                                            maxValue: 90
                                            barColor: Theme.gold
                                        }

                                        PityBar {
                                            width: (parent.width - 20) / 2
                                            title: "4★ 已垫 " + page.pity4Count + " 抽"
                                            hint: page.pity4Count >= 10
                                                  ? "已达 10 抽保底"
                                                  : "距保底 " + (10 - page.pity4Count) + " 抽"
                                            value: page.pity4Count
                                            maxValue: 10
                                            barColor: Theme.primary
                                        }
                                    }
                                }
                            }
                        }

                        ListRow {
                            height: 64

                            ToggleRow {
                                glyph: "愿"
                                title: "启用祈愿模式"
                                subtitle: "侧栏显示「祈愿」页；关闭后仍保留祈愿记录、保底与明光计数"
                                checked: page.genshinModeOn
                                onToggled: function(value) {
                                    page.setGenshinMode(value)
                                }
                            }
                        }

                        ListRow {
                            height: 64

                            ToggleRow {
                                glyph: "明"
                                tone: "gold"
                                title: "捕获明光"
                                subtitle: "连歪两次后有机会、三次必定触发；触发后本次 5★ 必为 UP"
                                checked: page.capturingRadianceOn
                                onToggled: function(value) {
                                    page.setCapturingRadiance(value)
                                }
                            }
                        }

                        ListRow {
                            height: 68

                            Item {
                                anchors.fill: parent

                                GlyphBadge {
                                    id: qualityBadge
                                    glyph: "质"
                                    tone: "gold"
                                    anchors.left: parent.left
                                    anchors.leftMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Column {
                                    anchors.left: qualityBadge.right
                                    anchors.leftMargin: 12
                                    anchors.right: qualitySeg.left
                                    anchors.rightMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3

                                    Text {
                                        text: "祈愿动画质量"
                                        color: Theme.textPrimary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                    }

                                    Text {
                                        width: parent.width
                                        text: "自动按设备性能选择档位；高 / 中 / 低为固定档位"
                                        color: Theme.textSecondary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        elide: Text.ElideRight
                                    }
                                }

                                // iOS 分段控件：点击写回后端；外部变更由 Connections 回写
                                SegmentedControl {
                                    id: qualitySeg
                                    anchors.right: parent.right
                                    anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 216
                                    compact: true
                                    options: ["自动", "高", "中", "低"]
                                    currentIndex: page.genshinQualityIndex
                                    enabled: page.qualitySettingSupported
                                    onSelected: function(index) {
                                        page.setGenshinQuality(index)
                                    }
                                }
                            }
                        }

                        ListRow {
                            height: 64

                            ToggleRow {
                                glyph: "十"
                                title: "十连完整演出"
                                subtitle: "关闭为快速预览（默认）；开启后十连逐抽播放完整演出"
                                checked: page.genshinFullTenPullOn
                                onToggled: function(value) {
                                    page.setGenshinFullTenPull(value)
                                }
                            }
                        }

                        ListRow {
                            height: 64

                            ToggleRow {
                                glyph: "演"
                                tone: "gold"
                                title: "演示：下一抽触发捕获明光"
                                subtitle: "仅用于查看明光演出：下一抽强制明光 5★，成功后自动关闭"
                                checked: page.genshinDemoRadianceOn
                                onToggled: function(value) {
                                    page.setGenshinDemoRadiance(value)
                                }
                            }
                        }

                        ListRow {
                            height: 66

                            ActionRow {
                                objectName: "resetPityRow"
                                glyph: "清"
                                tone: "danger"
                                title: "重置保底计数"
                                subtitle: "当前 5★ 已垫 " + page.pity5Count + " 抽 · 4★ 已垫 "
                                          + page.pity4Count + " 抽 · 累计 " + page.genshinPullCount
                                          + " 抽；仅清空保底、大保底与明光计数"
                                actionLabel: "重置"
                                destructive: true
                                onTriggered: page.openResetPityDialog()
                            }
                        }
                    }
                }

                // ─────────────────────────────────────────────────
                // 数据管理
                // ─────────────────────────────────────────────────
                SectionLabel {
                    label: "数据管理"
                    topPadding: 22
                }

                GroupedList {
                    ListRow {
                        first: true
                        height: 66

                        ActionRow {
                            glyph: "备"
                            title: "备份数据"
                            subtitle: "导出名单、历史、祈愿记录与全部设置"
                            actionLabel: "备份"
                            onTriggered: {
                                var path = backendBridge.chooseBackupPath()
                                if (!path || path.length === 0)
                                    return

                                if (backendBridge.exportData(path))
                                    page.showToast("备份已导出")
                                else
                                    page.showToast("备份失败：" + backendBridge.lastError())
                            }
                        }
                    }

                    ListRow {
                        height: 66

                        ActionRow {
                            glyph: "复"
                            title: "恢复数据"
                            subtitle: "从 JSON 备份还原全部，或从 data.db 还原业务数据"
                            actionLabel: "恢复"
                            onTriggered: {
                                var path = backendBridge.chooseRestorePath()
                                if (path && path.length > 0) {
                                    page.pendingRestorePath = path
                                    restoreDialog.open()
                                }
                            }
                        }
                    }

                    ListRow {
                        height: 66

                        ActionRow {
                            objectName: "clearDataRow"
                            glyph: "抹"
                            tone: "danger"
                            title: "抹除全部记录"
                            subtitle: "清除名单、历史与防连抽状态；自定义转盘、祈愿记录与设置保留"
                            actionLabel: "抹除"
                            destructive: true
                            onTriggered: clearDialog.open()
                        }
                    }
                }

                // ─────────────────────────────────────────────────
                // 数据与存储
                // ─────────────────────────────────────────────────
                SectionLabel {
                    label: "数据与存储"
                    topPadding: 22
                }

                GroupedList {
                    ListRow {
                        first: true
                        height: 84

                        Item {
                            anchors.fill: parent

                            Row {
                                id: databaseBadgeRow
                                anchors.left: parent.left
                                anchors.leftMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12

                                GlyphBadge {
                                    glyph: "存"
                                    tone: "gold"
                                }
                            }

                            Column {
                                anchors.left: databaseBadgeRow.right
                                anchors.leftMargin: 12
                                anchors.right: copyPathButton.left
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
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
                                    }

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 20
                                        width: sqliteTag.implicitWidth + 14
                                        radius: 10
                                        color: Theme.surfaceMuted

                                        Text {
                                            id: sqliteTag
                                            anchors.centerIn: parent
                                            text: "SQLite"
                                            color: Theme.textSecondary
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
                            }

                            CopyButton {
                                id: copyPathButton
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                onClicked: page.copyDatabasePath()
                            }
                        }
                    }

                    ListRow {
                        height: 68

                        Item {
                            anchors.fill: parent

                            Row {
                                id: storageBadgeRow
                                anchors.left: parent.left
                                anchors.leftMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12

                                GlyphBadge {
                                    glyph: "模"
                                }
                            }

                            Column {
                                anchors.left: storageBadgeRow.right
                                anchors.leftMargin: 12
                                anchors.right: storageStateRow.left
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3

                                Text {
                                    text: "存储模式"
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                }

                                Text {
                                    width: parent.width
                                    text: backendBridge.storageReady
                                          ? "本地 SQLite 数据库，改动即时写入"
                                          : (backendBridge.storageError.length > 0
                                             ? backendBridge.storageError
                                             : "当前处于只读 / 内存模式")
                                    color: backendBridge.storageReady
                                           ? Theme.textSecondary
                                           : Theme.danger
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                    elide: Text.ElideRight
                                }
                            }

                            Row {
                                id: storageStateRow
                                anchors.right: parent.right
                                anchors.rightMargin: 18
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6

                                Rectangle {
                                    width: 7
                                    height: 7
                                    radius: 3.5
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: backendBridge.storageReady ? Theme.success : Theme.warning
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: backendBridge.storageReady ? "可读写" : "只读 / 内存"
                                    color: backendBridge.storageReady ? Theme.success : Theme.warning
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }

                    ListRow {
                        height: 68

                        Item {
                            anchors.fill: parent

                            Row {
                                id: schemaBadgeRow
                                anchors.left: parent.left
                                anchors.leftMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12

                                GlyphBadge {
                                    glyph: "版"
                                    tone: "gold"
                                }
                            }

                            Column {
                                anchors.left: schemaBadgeRow.right
                                anchors.leftMargin: 12
                                anchors.right: schemaStateRow.left
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3

                                Text {
                                    text: "存储结构"
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                }

                                Text {
                                    width: parent.width
                                    text: backendBridge.schemaVersion() > 0
                                          ? "SQLite Schema v" + backendBridge.schemaVersion()
                                            + " · 偏好设置写入 config.json"
                                          : "存储未就绪 · 偏好设置写入 config.json"
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                    elide: Text.ElideRight
                                }
                            }

                            Row {
                                id: schemaStateRow
                                anchors.right: parent.right
                                anchors.rightMargin: 18
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6

                                Rectangle {
                                    width: 6
                                    height: 6
                                    radius: 3
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Theme.gold
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "自动保存"
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                }

                // 隐藏入口：不显眼的小字，点开后需要输入密码（逻辑保持不变）
                Item {
                    width: parent.width
                    height: 46

                    Text {
                        objectName: "developerEntry"
                        anchors.right: parent.right
                        anchors.rightMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        text: "高级设置"
                        color: Theme.withAlpha(Theme.textTertiary,
                                              devMouse.containsMouse ? 0.95 : 0.55)
                        font.family: Theme.fontFamily
                        font.pixelSize: 10

                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durationFast
                                easing.type: Easing.OutCubic
                            }
                        }

                        MouseArea {
                            id: devMouse
                            anchors.fill: parent
                            anchors.margins: -10
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.openDeveloperConsole()
                        }
                    }
                }

                Item {
                    width: parent.width
                    height: 12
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

    // ─────────────────────────────────────────────────────────────
    // 抽签控制台（高级设置）验证：玻璃弹层 + 密码校验（口令与进入页面 7 逻辑不变）
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: developerDialog
        objectName: "developerDialog"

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
                    color: Theme.primarySoft
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.primary, 0.26)

                    Text {
                        anchors.centerIn: parent
                        text: "签"
                        color: Theme.primary
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                        font.weight: Font.Bold
                    }
                }
            }

            Item { width: 1; height: 10 }

            Text {
                x: 24
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: "进入抽签控制台"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            Item { width: 1; height: 6 }

            Text {
                x: 24
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: "输入密码后进入高级设置"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
            }

            Item { width: 1; height: 14 }

            Text {
                x: 24
                width: parent.width - 48
                text: "访问密码"
                color: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: 10
            }

            Item { width: 1; height: 5 }

            TextField {
                id: passwordField
                objectName: "settingsPasswordField"

                x: 24
                width: parent.width - 48
                height: 46
                leftPadding: 14
                rightPadding: 14
                horizontalAlignment: TextInput.AlignHCenter
                placeholderText: "密码"
                placeholderTextColor: Theme.textTertiary
                echoMode: TextInput.Password
                passwordCharacter: "●"
                selectByMouse: true
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 20
                font.letterSpacing: 6
                maximumLength: 64

                background: Rectangle {
                    radius: Theme.radiusControl
                    color: Theme.fill
                    border.width: passwordField.activeFocus ? 1.5 : 1
                    border.color: passwordField.activeFocus ? Theme.primary : Theme.border
                }

                onAccepted: page.confirmDeveloperPassword()
                onTextEdited: {
                    if (page.developerError.length > 0)
                        page.developerError = ""
                }
            }

            Item { width: 1; height: 6 }

            Item {
                width: parent.width
                height: 18

                Text {
                    anchors.centerIn: parent
                    width: parent.width - 48
                    horizontalAlignment: Text.AlignHCenter
                    visible: page.developerError.length > 0
                    text: page.developerError
                    color: Theme.cinnabar
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontCaption
                    elide: Text.ElideRight
                }
            }

            Item { width: 1; height: 8 }

            Rectangle {
                width: parent.width
                height: 1
                color: Theme.separator
            }

            Row {
                width: parent.width
                height: 52

                AlertButton {
                    width: parent.width / 2
                    height: parent.height
                    label: "取消"
                    onClicked: developerDialog.close()
                }

                Rectangle {
                    width: 1
                    height: 28
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.separator
                }

                AlertButton {
                    width: parent.width / 2 - 1
                    height: parent.height
                    label: "进入"
                    strong: true
                    onClicked: page.confirmDeveloperPassword()
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 恢复确认
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: restoreDialog
        objectName: "restoreDialog"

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
                    color: Theme.primarySoft
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.primary, 0.26)

                    Text {
                        anchors.centerIn: parent
                        text: "复"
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
                text: "恢复这份备份？"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            Item { width: 1; height: 8 }

            Text {
                x: 24
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: "当前的名单、历史、祈愿记录与设置会被覆盖；data.db 仅还原业务数据。"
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

                AlertButton {
                    width: parent.width / 2
                    height: parent.height
                    label: "取消"
                    onClicked: restoreDialog.close()
                }

                Rectangle {
                    width: 1
                    height: 28
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.separator
                }

                AlertButton {
                    width: parent.width / 2 - 1
                    height: parent.height
                    label: "恢复"
                    destructive: true
                    onClicked: {
                        var restored = backendBridge.importData(page.pendingRestorePath)
                        restoreDialog.close()
                        if (restored) {
                            page.showToast("已恢复备份")
                        } else {
                            page.restoreError = String(backendBridge.lastError())
                            restoreErrorDialog.open()
                        }
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 恢复失败原因
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: restoreErrorDialog
        objectName: "restoreErrorDialog"

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 388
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
            width: 388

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
                        text: "!"
                        color: Theme.cinnabar
                        font.family: Theme.fontFamily
                        font.pixelSize: 18
                        font.weight: Font.Bold
                    }
                }
            }

            Item { width: 1; height: 10 }

            Text {
                x: 24
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: "恢复失败"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            Item { width: 1; height: 8 }

            Text {
                x: 24
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: page.restoreError
                color: Theme.cinnabar
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                wrapMode: Text.WordWrap
                lineHeight: 1.45
            }

            Item { width: 1; height: 18 }

            Rectangle {
                width: parent.width
                height: 1
                color: Theme.separator
            }

            AlertButton {
                width: parent.width
                height: 52
                label: "知道了"
                strong: true
                onClicked: restoreErrorDialog.close()
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 抹除确认
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: clearDialog
        objectName: "clearDialog"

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
                text: "抹除名单与历史？"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            Item { width: 1; height: 8 }

            Text {
                x: 24
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: "只清除名单、历史与防连抽状态；自定义转盘、祈愿记录与偏好设置会保留。"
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

                AlertButton {
                    width: parent.width / 2
                    height: parent.height
                    label: "取消"
                    onClicked: clearDialog.close()
                }

                Rectangle {
                    width: 1
                    height: 28
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.separator
                }

                AlertButton {
                    width: parent.width / 2 - 1
                    height: parent.height
                    label: "抹除"
                    destructive: true
                    onClicked: {
                        backendBridge.clearAllData()
                        clearDialog.close()
                        page.showToast("名单、历史与防连抽状态已清除")
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 重置祈愿保底确认（展示当前 5★/4★ 垫抽、大保底与累计次数）
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: resetPityDialog
        objectName: "resetPityDialog"

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 404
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
            width: 404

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
                        text: "重"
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
                text: "重置保底计数？"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            Item { width: 1; height: 8 }

            Text {
                x: 24
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: "5★ 垫抽、4★ 垫抽、大保底与捕获明光计数会清零；累计祈愿次数与祈愿记录保留。"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                wrapMode: Text.WordWrap
                lineHeight: 1.4
            }

            Item { width: 1; height: 14 }

            Rectangle {
                x: 24
                width: parent.width - 48
                height: 66
                radius: Theme.radiusControl
                color: Theme.surfaceAlt
                border.width: 1
                border.color: Theme.withAlpha(Theme.border, 0.9)

                Row {
                    anchors.centerIn: parent
                    height: 44
                    spacing: 0

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 80
                        spacing: 3

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: page.pity5Count + " / 90"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "5★ 垫抽"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }
                    }

                    Rectangle {
                        width: 1
                        height: 26
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.divider
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 80
                        spacing: 3

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: page.pity4Count + " / 10"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "4★ 垫抽"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }
                    }

                    Rectangle {
                        width: 1
                        height: 26
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.divider
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 96
                        spacing: 3

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: page.genshinPullCount + " 次"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "累计祈愿"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }
                    }

                    Rectangle {
                        width: 1
                        height: 26
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.divider
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 82
                        spacing: 3

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: page.genshinGuaranteed ? "大保底" : "小保底"
                            color: page.genshinGuaranteed ? Theme.goldText : Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "当前状态"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }
                    }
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

                AlertButton {
                    width: parent.width / 2
                    height: parent.height
                    label: "取消"
                    onClicked: resetPityDialog.close()
                }

                Rectangle {
                    width: 1
                    height: 28
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.separator
                }

                AlertButton {
                    width: parent.width / 2 - 1
                    height: parent.height
                    label: "重置"
                    destructive: true
                    onClicked: page.confirmResetGenshinPity()
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 轻量 Toast
    // ─────────────────────────────────────────────────────────────
    Rectangle {
        id: toast

        property string message: ""

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 28
        width: Math.min(page.width - 48, toastText.implicitWidth + 44)
        height: 40
        radius: 20
        color: Theme.ink
        border.width: 1
        border.color: Theme.withAlpha(Theme.gold, 0.55)
        opacity: 0.0
        visible: opacity > 0
        z: 100

        Text {
            id: toastText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, page.width - 96)
            text: toast.message
            color: Theme.onHero
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold
        }

        function show(text) {
            message = text
            toastAnimation.restart()
        }

        SequentialAnimation {
            id: toastAnimation

            NumberAnimation {
                target: toast
                property: "opacity"
                to: 1.0
                duration: 160
                easing.type: Easing.OutCubic
            }

            PauseAnimation { duration: 1700 }

            NumberAnimation {
                target: toast
                property: "opacity"
                to: 0.0
                duration: 260
                easing.type: Easing.OutCubic
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 局部组件
    // ─────────────────────────────────────────────────────────────
    component SectionLabel: Item {
        id: section

        property string label: ""
        property int topPadding: 0

        width: parent ? parent.width : 0
        height: section.topPadding + 28

        Rectangle {
            x: 4
            y: section.topPadding + 10
            width: 3
            height: 12
            radius: 1.5
            color: Theme.gold
        }

        // 注意：Text 自 Qt 6.8 起自带 topPadding，必须经 section 限定，否则会被影子属性吃掉
        Text {
            x: 14
            y: section.topPadding + 6
            text: section.label
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold
            font.letterSpacing: 0.6
        }
    }

    component GlyphBadge: Rectangle {
        id: badge

        property string glyph: ""
        property string tone: "primary"

        width: 32
        height: 32
        radius: 10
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
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }
    }

    component ToggleRow: Item {
        id: row

        property string glyph: ""
        property string tone: "primary"
        property string title: ""
        property string subtitle: ""
        property bool checked: false
        signal toggled(bool value)

        width: parent ? parent.width : 0
        height: parent ? parent.height : 64

        GlyphBadge {
            id: badge
            glyph: row.glyph
            tone: row.tone
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.left: badge.right
            anchors.leftMargin: 12
            anchors.right: switchControl.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3

            Text {
                width: parent.width
                text: row.title
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                text: row.subtitle
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                elide: Text.ElideRight
            }
        }

        IosSwitch {
            id: switchControl
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            checked: row.checked
            onToggled: function(value) {
                row.toggled(value)
            }
        }
    }

    // 操作行：图标 + 标题/说明 + 右侧文字按钮；保留原有 title/subtitle/actionLabel/destructive/triggered
    component ActionRow: Item {
        id: row

        property string glyph: ""
        property string tone: "primary"
        property string title: ""
        property string subtitle: ""
        property string actionLabel: ""
        property bool destructive: false
        signal triggered()

        width: parent ? parent.width : 0
        height: parent ? parent.height : 66

        GlyphBadge {
            id: badge
            glyph: row.glyph
            tone: row.tone
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.left: badge.right
            anchors.leftMargin: 12
            anchors.right: actionText.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3

            Text {
                width: parent.width
                text: row.title
                color: row.destructive ? Theme.cinnabar : Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                text: row.subtitle
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                elide: Text.ElideRight
            }
        }

        Text {
            id: actionText

            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            text: row.actionLabel
            color: row.destructive ? Theme.cinnabar : Theme.primary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.weight: Font.DemiBold
            opacity: rowMouse.pressed ? 0.55 : 1.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }

            Behavior on color {
                ColorAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        MouseArea {
            id: rowMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.triggered()
        }
    }

    // 概览统计格（数值在上、小标签在下）
    component StatCell: Column {
        id: cell

        property string value: ""
        property string label: ""
        property color valueColor: Theme.textPrimary
        property int cellWidth: 64

        width: cellWidth
        spacing: 3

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

    // 小胶囊标签（保底 / 明光 / 累计 / 关闭提示）
    component StatusPill: Rectangle {
        id: pill

        property string label: ""
        property color bg: Theme.surfaceMuted
        property color fg: Theme.textSecondary

        height: 22
        width: pillLabel.implicitWidth + 18
        radius: 11
        color: pill.bg
        border.width: 1
        border.color: Theme.withAlpha(pill.fg, 0.18)

        Text {
            id: pillLabel
            anchors.centerIn: parent
            text: pill.label
            color: pill.fg
            font.family: Theme.fontFamily
            font.pixelSize: 10
            font.weight: Font.DemiBold
        }
    }

    // 保底进度：标题 + 距离提示 + 细圆角进度条
    component PityBar: Item {
        id: bar

        property string title: ""
        property string hint: ""
        property int value: 0
        property int maxValue: 90
        property color barColor: Theme.gold

        width: 300
        height: 32

        Text {
            anchors.left: parent.left
            anchors.top: parent.top
            text: bar.title
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontMicro
            font.weight: Font.DemiBold
        }

        Text {
            anchors.right: parent.right
            anchors.top: parent.top
            text: bar.hint
            color: Theme.textTertiary
            font.family: Theme.fontFamily
            font.pixelSize: 10
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 7
            radius: 3.5
            color: Theme.surfaceMuted
            border.width: 1
            border.color: Theme.withAlpha(Theme.border, 0.65)

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: 1
                width: bar.value <= 0
                       ? 0
                       : Math.max(4, (parent.width - 2) * Math.min(1, bar.value / bar.maxValue))
                radius: 2.5
                color: bar.barColor
                opacity: 0.92

                Behavior on width {
                    NumberAnimation {
                        duration: Theme.durationNormal
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }
    }

    component CopyButton: Item {
        id: button

        signal clicked()

        width: 88
        height: 32
        scale: mouse.pressed ? 0.96 : 1.0

        Behavior on scale {
            ScaleAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusSmall
            color: mouse.containsMouse ? Theme.primarySoft : Theme.surfaceAlt
            border.width: 1
            border.color: mouse.containsMouse
                          ? Theme.withAlpha(Theme.primary, 0.30)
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
            text: "复制路径"
            color: Theme.primary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontMicro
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

    // 弹窗按钮：左右并排文字按钮（保留原有 label/strong/destructive/clicked；危险操作使用 cinnabar）
    component AlertButton: Item {
        id: button

        property string label: ""
        property bool strong: false
        property bool destructive: false
        signal clicked()

        scale: (button.strong || button.destructive) && mouse.pressed ? 0.96 : 1.0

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
            color: button.destructive
                   ? Theme.cinnabar
                   : (button.strong ? Theme.primary : Theme.textPrimary)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.weight: button.strong || button.destructive ? Font.DemiBold : Font.Normal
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
