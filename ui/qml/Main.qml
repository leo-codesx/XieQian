import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtMultimedia

import "."
import "components"

/*!
    撷签 XieQian 主壳 · V1.3.0「iOS 现代艺术 · Liquid Glass」。
    - 全窗浅色画布 + AuroraBackground 柔光；标题栏 / 侧栏为悬浮浅色玻璃层（不逐帧模糊）
    - 侧栏青玉导航胶囊由 SpringValue 弹簧驱动（可中断保速）；新增「祈愿」导航项（页面 8）
    - 页面转场为 iOS 推入/景深：旧页轻推 + 微缩淡出，新页从反方向推入（reduceMotion 立即切换）
    - 9 个页面 Loader（含隐藏的开发者控制台与祈愿页）、单实例、无边框窗口、启动页、欢迎弹窗、存储提示
    - 保留 captionHeight / captionInset 与 Win32 命中测试约定，拖拽/双击最大化/单实例逻辑不变
*/
ApplicationWindow {
    id: window

    width: 1200
    height: 800
    minimumWidth: 1000
    minimumHeight: 680
    visible: true
    title: qsTr("撷签 · 课堂抽签")
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowSystemMenuHint
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontBody

    // 原生命中测试读取这两个值：标题栏可拖动高度、右侧窗口按钮预留宽度。
    // 拖拽、吸附、还原、双击最大化全部由系统完成，QML 不再写窗口几何。
    property int captionHeight: Theme.titleBarHeight
    property int captionInset: 152

    readonly property int sidebarWidth: Theme.sidebarWidth
    readonly property int titleBarHeight: Theme.titleBarHeight

    readonly property bool maximized: visibility === Window.Maximized

    // 首次启动欢迎弹窗：启动页淡出后再弹出
    property bool welcomeRequested: false

    // ─── 存储提示（写失败 / 只读模式）───
    property string storageNotice: ""
    property double storageNoticeAt: 0

    Component.onCompleted: welcomeRequested = backendBridge.isFirstRun()

    readonly property bool reducedMotion: {
        if (typeof backendBridge !== "undefined" && backendBridge)
            return backendBridge.motionEnabled === false
        return false
    }

    // 祈愿模式：后端属性缺失（桩环境）时默认显示，便于旧后端/测试桩加载
    readonly property bool genshinEnabled: {
        if (typeof backendBridge !== "undefined" && backendBridge
                && typeof backendBridge.genshinModeEnabled !== "undefined")
            return backendBridge.genshinModeEnabled !== false
        return true
    }

    property int currentPage: 0
    // 真正显示在屏幕上的页面：转场中段切换（等新页 Loader 就绪后再切，避免空白闪烁）
    property int visiblePage: 0
    property bool resultOpen: false

    // 抽奖进行中（含结果弹窗未关闭）：左侧导航、顶栏按钮与整页点击均被锁住
    readonly property bool uiLocked: homeLoader.item ? homeLoader.item.isDrawing === true : false

    // ─── 页面转场状态 ───
    property bool pageTransitioning: false
    property int pageDirection: 1
    property int pageWaitTicks: 0

    readonly property var pageTitles: ["主页", "添加", "名单", "历史", "工具", "关于", "设置", "开发者", "祈愿"]

    // 音效：只保留转盘开始旋转与中奖结果两处，开关由后端持久化
    SoundEffect {
        id: spinSound
        source: "qrc:/ui/audio/spin.wav"
    }

    SoundEffect {
        id: winSound
        source: "qrc:/ui/audio/win.wav"
    }

    function playSpin() {
        if (backendBridge.soundEnabled)
            spinSound.play()
    }

    function playWin() {
        if (backendBridge.soundEnabled)
            winSound.play()
    }

    function showResult(names) {
        resultCard.open(names)
    }

    function closeResult() {
        if (resultCard.opened)
            resultCard.close()
    }

    // 页面首次访问时才激活对应的 Loader（异步实例化，之后常驻保留状态）
    function activatePage(index) {
        switch (index) {
        case 0: homeLoader.active = true; break
        case 1: addLoader.active = true; break
        case 2: rosterLoader.active = true; break
        case 3: historyLoader.active = true; break
        case 4: toolsLoader.active = true; break
        case 5: aboutLoader.active = true; break
        case 6: settingsLoader.active = true; break
        case 7: developerLoader.active = true; break
        case 8: genshinLoader.active = true; break
        }
    }

    function pageLoaderFor(index) {
        switch (index) {
        case 0: return homeLoader
        case 1: return addLoader
        case 2: return rosterLoader
        case 3: return historyLoader
        case 4: return toolsLoader
        case 5: return aboutLoader
        case 6: return settingsLoader
        case 7: return developerLoader
        case 8: return genshinLoader
        }
        return null
    }

    // 清空页面位移/缩放/透明度的过渡状态（不改变可见页）
    function resetPageMotion() {
        pageSlide.target = 0
        pageSlide.value = 0
        pageSlide.velocity = 0
        pageFade.target = 1
        pageFade.value = 1
        pageFade.velocity = 0
        pageZoom.target = 1
        pageZoom.value = 1
        pageZoom.velocity = 0
        pageTransitioning = false
    }

    // 立即结束转场：直接显示 currentPage（reduceMotion / 连续快速导航时用）
    function finishPageTransition() {
        pagePhaseTimer.stop()
        pageSettleTimer.stop()
        visiblePage = currentPage
        resetPageMotion()
    }

    // 转场后半段：切到新页并从反方向推入（保留速度，可被下一次导航重定向）
    function beginIncomingPage() {
        visiblePage = currentPage
        var direction = pageDirection
        pageSlide.target = 0
        pageSlide.value = 34 * direction
        pageSlide.velocity = 0
        pageFade.target = 1.0
        pageFade.value = 0.02
        pageFade.velocity = 0
        pageZoom.target = 1.0
        pageZoom.value = 0.992
        pageZoom.velocity = 0
        pageSettleTimer.restart()
    }

    // 转场中段：等新页 Loader 就绪（最多等 ~1.2s，出错也不阻塞），再切换可见页
    function handlePagePhase() {
        var loader = pageLoaderFor(currentPage)
        if (loader && loader.active
                && loader.status !== Loader.Ready && loader.status !== Loader.Error
                && pageWaitTicks < 8) {
            pageWaitTicks += 1
            pagePhaseTimer.restart()
            return
        }
        beginIncomingPage()
    }

    function navigate(page) {
        var target = Math.max(0, Math.min(8, page))
        if (target === 8 && !genshinEnabled)
            target = 0
        if (target === currentPage && !pageTransitioning)
            return

        if (pageTransitioning)
            finishPageTransition()

        var direction = target >= visiblePage ? 1 : -1
        currentPage = target
        activatePage(target)

        if (reducedMotion || target === visiblePage) {
            pagePhaseTimer.stop()
            pageSettleTimer.stop()
            visiblePage = target
            resetPageMotion()
            return
        }

        pageDirection = direction
        pageTransitioning = true
        pageWaitTicks = 0
        // 旧页向反方向轻推、轻微缩小并淡出
        pageSlide.target = -26 * direction
        pageFade.target = 0.0
        pageZoom.target = 0.986
        pagePhaseTimer.restart()
    }

    // 祈愿模式被关闭时：若当前在祈愿页则回到主页
    function ensureGenshinRoute() {
        if (!genshinEnabled && (currentPage === 8 || visiblePage === 8))
            navigate(0)
    }

    function toggleMaximize() {
        if (window.maximized)
            window.showNormal()
        else
            window.showMaximized()
    }

    // 首次启动欢迎弹窗：弹出时写入标记文件，之后不再出现
    function openWelcome() {
        welcomeDialog.open()
        backendBridge.markFirstRunSeen()
    }

    onReducedMotionChanged: {
        if (reducedMotion && pageTransitioning)
            finishPageTransition()
    }

    onGenshinEnabledChanged: {
        if (!genshinEnabled)
            ensureGenshinRoute()
    }

    Rectangle {
        id: windowPanel

        // 窗口内容层：最大化时铺满屏幕，窗口态时留 1px 边距与圆角
        anchors.fill: parent
        anchors.margins: window.maximized ? 0 : 1
        radius: window.maximized ? 0 : Theme.radiusWindow
        color: Theme.canvas
        border.width: 0
        clip: true

        // 最大化时立即变直角，不要有过渡动画，避免四角瞬间露出桌面
        Behavior on radius {
            enabled: !window.maximized

            NumberAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        // ─────────────────────────────────────────────────────────
        // 全窗底：浅色画布 + 青玉/鎏金/淡粉柔光（为悬浮玻璃提供可折射底色）
        // ─────────────────────────────────────────────────────────
        AuroraBackground {
            anchors.fill: parent
            animated: !window.reducedMotion
        }

        // ─────────────────────────────────────────────────────────
        // 悬浮浅色玻璃标题栏：高 60（含上下留白），玻璃体 48px 悬浮
        // 拖动与双击由 Win32 的 HTCAPTION 接管（captionHeight/captionInset），这里保留兜底
        // ─────────────────────────────────────────────────────────
        Item {
            id: titleBar

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: window.titleBarHeight
            z: 20

            MouseArea {
                id: titleDrag

                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onPressed: window.startSystemMove()
                onDoubleClicked: window.toggleMaximize()
            }

            GlassPanel {
                id: titleGlass

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.topMargin: 6
                height: 48
                radius: 18
                strong: true
                shadowStrength: 0.8
            }

            // 底部细金线，保留品牌金线但收得很轻
            Rectangle {
                anchors.left: titleGlass.left
                anchors.right: titleGlass.right
                anchors.bottom: titleGlass.bottom
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                height: 1
                z: 3
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Qt.rgba(184, 148, 63, 0.0) }
                    GradientStop { position: 0.5; color: Qt.rgba(184, 148, 63, 0.40) }
                    GradientStop { position: 1.0; color: Qt.rgba(184, 148, 63, 0.0) }
                }
            }

            Item {
                id: titleContent

                anchors.fill: titleGlass
                z: 2

                // 品牌区：图标 + 撷签 / XIE QIAN + 分隔 + 课堂抽签
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    Item {
                        width: 34
                        height: 34

                        // 图标柔影
                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 3
                            anchors.leftMargin: 1
                            anchors.rightMargin: 1
                            radius: 11
                            color: Theme.withAlpha(Theme.black, 0.16)
                        }

                        Image {
                            anchors.fill: parent
                            source: "qrc:/ui/assets/app-icon-512.png"
                            sourceSize.width: 128
                            sourceSize.height: 128
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                        }
                    }

                    Item {
                        width: brandTitleColumn.implicitWidth
                        height: 36

                        Column {
                            id: brandTitleColumn
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: -1

                            Text {
                                text: "撷签"
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: 18
                                font.weight: Font.Bold
                                font.letterSpacing: 2
                            }

                            Text {
                                text: "XIE QIAN"
                                color: Theme.goldText
                                font.family: Theme.fontFamily
                                font.pixelSize: 8
                                font.weight: Font.DemiBold
                                font.letterSpacing: 2.4
                            }
                        }
                    }

                    Item {
                        width: 1
                        height: 34

                        Rectangle {
                            anchors.centerIn: parent
                            width: 1
                            height: 22
                            color: Theme.withAlpha(Theme.borderStrong, 0.75)
                        }
                    }

                    Item {
                        width: classText.implicitWidth + 13
                        height: 24

                        Rectangle {
                            width: 5
                            height: 5
                            radius: 2.5
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.primary
                        }

                        Text {
                            id: classText
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: "课堂抽签"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.letterSpacing: 1.6
                        }
                    }
                }

                // 当前页名：轻量居中指示，帮助定位（不抢内容）
                Item {
                    anchors.centerIn: parent
                    width: pageTitleText.implicitWidth + 15
                    height: 16

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 0.8
                        rotation: 45
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.gold
                        opacity: 0.9
                    }

                    Text {
                        id: pageTitleText
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: window.pageTitles[window.currentPage] !== undefined
                              ? window.pageTitles[window.currentPage] : ""
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.letterSpacing: 2
                    }
                }

                // 窗口控制按钮：浅色适配（悬停暖灰底，关闭悬停朱砂）
                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    TitleButton {
                        iconKind: 0
                        enabled: !window.uiLocked
                        onTriggered: window.showMinimized()
                    }

                    TitleButton {
                        iconKind: 1
                        restore: window.maximized
                        enabled: !window.uiLocked
                        onTriggered: window.toggleMaximize()
                    }

                    Item {
                        width: 10
                        height: 32

                        Rectangle {
                            anchors.centerIn: parent
                            width: 1
                            height: 16
                            color: Theme.withAlpha(Theme.borderStrong, 0.65)
                        }
                    }

                    TitleButton {
                        iconKind: 2
                        danger: true
                        enabled: !window.uiLocked
                        onTriggered: window.close()
                    }
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 悬浮浅色玻璃侧栏：宽 100 的预留区内留 5px 边距，玻璃圆角 22
        // ─────────────────────────────────────────────────────────
        Item {
            id: sidebar
            anchors.top: titleBar.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: window.sidebarWidth
            z: 10

            Item {
                id: sidebarContent

                anchors.fill: parent
                anchors.leftMargin: 5
                anchors.rightMargin: 5
                anchors.topMargin: 4
                anchors.bottomMargin: 8

                GlassPanel {
                    id: sidebarGlass
                    anchors.fill: parent
                    radius: 22
                    strong: true
                    shadowStrength: 0.85
                }

                // 顶部淡青玉 / 底部淡鎏金：让玻璃带里有一点品牌色温
                Rectangle {
                    anchors.fill: parent
                    radius: 22
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: Qt.rgba(45, 125, 110, 0.10) }
                        GradientStop { position: 0.32; color: Qt.rgba(45, 125, 110, 0.0) }
                        GradientStop { position: 0.80; color: Qt.rgba(216, 178, 106, 0.0) }
                        GradientStop { position: 1.0; color: Qt.rgba(216, 178, 106, 0.12) }
                    }
                }

                // 顶部小金饰
                Item {
                    id: sidebarOrnament

                    anchors.top: parent.top
                    anchors.topMargin: 14
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 54
                    height: 12
                    z: 2

                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18
                        height: 1
                        color: Theme.withAlpha(Theme.gold, 0.52)
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 5
                        height: 5
                        radius: 1
                        rotation: 45
                        color: Theme.gold
                        opacity: 0.92
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18
                        height: 1
                        color: Theme.withAlpha(Theme.gold, 0.52)
                    }
                }

                Column {
                    id: navTopColumn

                    anchors.top: sidebarOrnament.bottom
                    anchors.topMargin: 10
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 4
                    z: 2

                    NavItem {
                        id: homeNav
                        iconKind: 6
                        label: "主页"
                        selected: window.currentPage === 0
                        enabled: !window.uiLocked
                        onTriggered: window.navigate(0)
                    }

                    NavItem {
                        id: addNav
                        iconKind: 5
                        label: "添加"
                        selected: window.currentPage === 1
                        enabled: !window.uiLocked
                        onTriggered: window.navigate(1)
                    }

                    NavItem {
                        id: rosterNav
                        iconKind: 1
                        label: "名单"
                        selected: window.currentPage === 2
                        enabled: !window.uiLocked
                        onTriggered: window.navigate(2)
                    }

                    NavItem {
                        id: historyNav
                        iconKind: 2
                        label: "历史"
                        selected: window.currentPage === 3
                        enabled: !window.uiLocked
                        onTriggered: window.navigate(3)
                    }

                    NavItem {
                        id: toolsNav
                        iconKind: 3
                        label: "工具"
                        selected: window.currentPage === 4
                        enabled: !window.uiLocked
                        onTriggered: window.navigate(4)
                    }

                    // 祈愿（页面 8）：位于工具与设置之间；后端关闭祈愿模式时隐藏
                    NavItem {
                        id: genshinNav
                        iconKind: 8
                        label: "祈愿"
                        visible: window.genshinEnabled
                        selected: window.currentPage === 8
                        enabled: !window.uiLocked
                        onTriggered: window.navigate(8)
                    }
                }

                Column {
                    id: navBottomColumn

                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 12
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 4
                    z: 2

                    NavItem {
                        id: settingsNav
                        iconKind: 4
                        label: "设置"
                        selected: window.currentPage === 6
                        enabled: !window.uiLocked
                        onTriggered: window.navigate(6)
                    }

                    NavItem {
                        id: aboutNav
                        iconKind: 7
                        label: "关于"
                        selected: window.currentPage === 5
                        enabled: !window.uiLocked
                        onTriggered: window.navigate(5)
                    }

                    // 离线签名：小玉点 + 「离线 · 本机」
                    Item {
                        id: offlineBadge
                        width: Theme.sidebarWidth - 10
                        height: 22

                        Rectangle {
                            id: offlineDot

                            width: 5
                            height: 5
                            radius: 2.5
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.success
                        }

                        Text {
                            anchors.left: offlineDot.right
                            anchors.leftMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            text: "离线 · 本机"
                            color: Theme.textTertiary
                            font.family: Theme.fontFamily
                            font.pixelSize: 9
                            font.letterSpacing: 1.2
                        }
                    }
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 内容区：页面栈（AuroraBackground 已在底层铺满整个 windowPanel）
        // ─────────────────────────────────────────────────────────
        Item {
            id: contentArea
            anchors.top: titleBar.bottom
            anchors.left: sidebar.right
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true

            Item {
                id: pageViewport
                anchors.fill: parent
                clip: true

                Item {
                    id: pageContainer
                    width: parent.width
                    height: parent.height
                    transformOrigin: Item.Center
                    x: pageSlide.value
                    scale: pageZoom.value
                    opacity: pageFade.value

                    // 9 个页面各挂一个 Loader：首次导航时才 active，
                    // asynchronous 把实例化移出首帧，之后常驻保留页面状态。
                    Loader {
                        id: homeLoader
                        anchors.fill: parent
                        asynchronous: true
                        active: true
                        visible: window.visiblePage === 0
                        source: "pages/HomePage.qml"
                    }

                    Loader {
                        id: addLoader
                        anchors.fill: parent
                        asynchronous: true
                        active: false
                        visible: window.visiblePage === 1
                        source: "pages/AddPage.qml"
                    }

                    Loader {
                        id: rosterLoader
                        anchors.fill: parent
                        asynchronous: true
                        active: false
                        visible: window.visiblePage === 2
                        source: "pages/RosterPage.qml"
                    }

                    Loader {
                        id: historyLoader
                        anchors.fill: parent
                        asynchronous: true
                        active: false
                        visible: window.visiblePage === 3
                        source: "pages/HistoryPage.qml"
                    }

                    Loader {
                        id: toolsLoader
                        anchors.fill: parent
                        asynchronous: true
                        active: false
                        visible: window.visiblePage === 4
                        source: "pages/ToolsPage.qml"
                    }

                    Loader {
                        id: aboutLoader
                        anchors.fill: parent
                        asynchronous: true
                        active: false
                        visible: window.visiblePage === 5
                        source: "pages/AboutPage.qml"
                    }

                    Loader {
                        id: settingsLoader
                        anchors.fill: parent
                        asynchronous: true
                        active: false
                        visible: window.visiblePage === 6
                        source: "pages/SettingsPage.qml"
                    }

                    // 开发者控制台：只从设置页的隐藏入口进入，不占导航位
                    Loader {
                        id: developerLoader
                        anchors.fill: parent
                        asynchronous: true
                        active: false
                        visible: window.visiblePage === 7
                        source: "pages/DeveloperPage.qml"
                    }

                    // 祈愿页（页面 8）：深色祈愿舞台 + 全屏 Overlay 由页面自托管
                    Loader {
                        id: genshinLoader
                        anchors.fill: parent
                        asynchronous: true
                        active: false
                        visible: window.visiblePage === 8
                        source: "pages/GenshinPage.qml"
                    }
                }
            }

            // 新建转盘成功后同步选中到主页转盘
            Connections {
                target: addLoader.item
                enabled: target !== null
                ignoreUnknownSignals: true

                function onWheelCreated(name, options) {
                    if (backendBridge.saveCustomWheel(name, options) && homeLoader.item)
                        homeLoader.item.activateWheel(name)
                }
            }

            // 抽奖期间整页拦截点击，避免连点穿帮
            Item {
                anchors.fill: parent
                z: 60
                visible: window.uiLocked

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    hoverEnabled: true
                    onWheel: function(wheel) { wheel.accepted = true }
                }
            }
        }

        // ── 页面转场弹簧：推入位移 / 淡入淡出 / 景深微缩 ──
        SpringValue {
            id: pageSlide
            target: 0
            response: Theme.springResponseDrawer
            dampingFraction: Theme.springDampingDrawer
            reduceMotion: window.reducedMotion
        }

        SpringValue {
            id: pageFade
            target: 1
            response: Theme.springResponseButton
            dampingFraction: Theme.springDampingButton
            reduceMotion: window.reducedMotion
        }

        SpringValue {
            id: pageZoom
            target: 1
            response: Theme.springResponseDrawer
            dampingFraction: Theme.springDampingDrawer
            reduceMotion: window.reducedMotion
        }

        Timer {
            id: pagePhaseTimer
            interval: 150
            repeat: false
            onTriggered: window.handlePagePhase()
        }

        Timer {
            id: pageSettleTimer
            interval: 520
            repeat: false
            onTriggered: window.pageTransitioning = false
        }
    }

    // 窗口外框细金线：盖在页面与弹窗之上，保持窗口圆角与鎏金描边始终完整
    Rectangle {
        id: windowFrame

        anchors.fill: windowPanel
        radius: window.maximized ? 0 : Theme.radiusWindow
        color: Theme.transparent
        border.width: window.maximized ? 0 : 1
        border.color: Theme.withAlpha(Theme.gold, 0.42)
        z: 99500
    }

    // ═════════════════════════════════════════════════════════════
    // 中奖贺卡：挂载在窗口顶层，遮罩覆盖侧边栏与标题栏
    // ═════════════════════════════════════════════════════════════
    ResultCard {
        id: resultCard

        anchors.fill: windowPanel
        z: 95000

        onOpenedChanged: window.resultOpen = opened

        onCloseRequested: {
            if (homeLoader.item) {
                homeLoader.item.lastWinners = []
                homeLoader.item.endDrawLock()
            }
        }

        onContinueRequested: {
            if (homeLoader.item) {
                homeLoader.item.lastWinners = []
                homeLoader.item.endDrawLock()
                homeLoader.item.startDraw()
            }
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 启动页：浅色 iOS 现代启动页（暖白画布 + 青玉/鎏金光环 + 玻璃图标底座），1.4 秒后淡出
    // ═════════════════════════════════════════════════════════════
    Item {
        id: splashScreen

        anchors.fill: windowPanel
        z: 100000
        visible: true
        opacity: 1.0

        Rectangle {
            id: splashBackground
            anchors.fill: parent
            radius: window.maximized ? 0 : Theme.radiusWindow
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: "#FDFCFA" }
                GradientStop { position: 0.55; color: "#F7F4EE" }
                GradientStop { position: 1.0; color: "#F1EDE5" }
            }
            border.width: window.maximized ? 0 : 1
            border.color: Theme.withAlpha(Theme.gold, 0.40)
            clip: true

            Canvas {
                id: splashBackdrop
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
                    var cx = w / 2
                    var cy = h * 0.40
                    var span = Math.max(w, h)

                    // 中心青玉柔光
                    var jade = ctx.createRadialGradient(cx, cy, 0, cx, cy, span * 0.58)
                    jade.addColorStop(0.0, "rgba(45,125,110,0.20)")
                    jade.addColorStop(0.42, "rgba(45,125,110,0.07)")
                    jade.addColorStop(1.0, "rgba(45,125,110,0)")
                    ctx.fillStyle = jade
                    ctx.fillRect(0, 0, w, h)

                    // 右上鎏金光
                    var gold = ctx.createRadialGradient(w * 0.88, h * 0.08, 0,
                                                        w * 0.88, h * 0.08, span * 0.54)
                    gold.addColorStop(0.0, "rgba(216,178,106,0.34)")
                    gold.addColorStop(0.45, "rgba(216,178,106,0.10)")
                    gold.addColorStop(1.0, "rgba(216,178,106,0)")
                    ctx.fillStyle = gold
                    ctx.fillRect(0, 0, w, h)

                    // 左下朱砂/淡粉微光
                    var rose = ctx.createRadialGradient(w * 0.06, h * 0.96, 0,
                                                        w * 0.06, h * 0.96, span * 0.46)
                    rose.addColorStop(0.0, "rgba(192,80,60,0.12)")
                    rose.addColorStop(0.55, "rgba(230,168,178,0.05)")
                    rose.addColorStop(1.0, "rgba(230,168,178,0)")
                    ctx.fillStyle = rose
                    ctx.fillRect(0, 0, w, h)

                    // 品牌周围的同心金环
                    for (var ring = 0; ring < 4; ++ring) {
                        ctx.beginPath()
                        ctx.arc(cx, cy, 150 + ring * 62, 0, Math.PI * 2)
                        ctx.lineWidth = ring === 0 ? 1.4 : 1.0
                        ctx.strokeStyle = ring === 0 ? "rgba(184,148,63,0.26)"
                                                     : "rgba(184,148,63,0.09)"
                        ctx.stroke()
                    }

                    // 星点
                    var stars = 72
                    for (var i = 0; i < stars; ++i) {
                        var sx = ((i * 7919 + 31) % 9973) / 9973 * w
                        var sy = ((i * 104729 + 17) % 9967) / 9967 * h
                        var sr = 0.8 + (i % 4) * 0.55
                        ctx.beginPath()
                        ctx.arc(sx, sy, sr, 0, Math.PI * 2)
                        ctx.fillStyle = i % 5 === 0 ? "rgba(184,148,63,0.42)"
                                                    : "rgba(28,28,30,0.14)"
                        ctx.fill()
                    }

                    // 右下淡青「签」水印
                    ctx.save()
                    ctx.globalAlpha = 0.05
                    ctx.fillStyle = "#2D7D6E"
                    ctx.font = "bold " + Math.round(Math.min(w, h) * 0.36) + "px '" + Theme.fontFamily + "', 'Noto Sans CJK SC', 'WenQuanYi Micro Hei', sans-serif"
                    ctx.textAlign = "right"
                    ctx.textBaseline = "bottom"
                    ctx.fillText("签", w - 46, h - 26)
                    ctx.restore()

                    // 左上淡金弧线
                    ctx.save()
                    ctx.translate(20, 12)
                    for (var arc = 0; arc < 3; ++arc) {
                        ctx.beginPath()
                        ctx.arc(0, 0, 120 + arc * 48, 0, Math.PI * 2)
                        ctx.lineWidth = 1.0
                        ctx.strokeStyle = "rgba(184,148,63,0.11)"
                        ctx.stroke()
                    }
                    ctx.restore()

                    // 纸纹颗粒
                    var grains = Math.min(220, Math.round(w * h / 5200))
                    for (var g = 0; g < grains; ++g) {
                        var gx = ((g * 7919 + 53) % 9973) / 9973 * w
                        var gy = ((g * 104729 + 29) % 9967) / 9967 * h
                        ctx.fillStyle = g % 5 === 0 ? "rgba(184,148,63,0.06)"
                                                    : "rgba(28,28,30,0.025)"
                        ctx.fillRect(gx, gy, 1 + (g % 3) * 0.4, 1 + (g % 3) * 0.4)
                    }
                }
            }

            // 轻量光点：纯 Rectangle + 动画，不依赖 QtQuick.Particles
            Repeater {
                model: 14

                delegate: Rectangle {
                    id: splashDot

                    readonly property real startY: splashBackground.height
                                                      * (0.60 + 0.34 * ((index * 37) % 100) / 100)

                    x: splashBackground.width * ((index * 61) % 100) / 100
                    width: 2 + index % 4
                    height: width
                    radius: width / 2
                    color: index % 3 === 0 ? Theme.goldBright : Theme.primaryEnd
                    z: 1

                    NumberAnimation on y {
                        running: splashScreen.visible && !window.reducedMotion
                        loops: Animation.Infinite
                        from: splashDot.startY
                        to: splashDot.startY - splashBackground.height * 0.42
                        duration: 7000 + (index % 6) * 1100
                        easing.type: Easing.Linear
                    }

                    SequentialAnimation on opacity {
                        running: splashScreen.visible && !window.reducedMotion
                        loops: Animation.Infinite

                        NumberAnimation {
                            from: 0.0
                            to: 0.30 + (index % 3) * 0.08
                            duration: 1800 + (index % 4) * 320
                            easing.type: Easing.InOutSine
                        }

                        NumberAnimation {
                            from: 0.30
                            to: 0.0
                            duration: 2600 + (index % 3) * 420
                            easing.type: Easing.InOutSine
                        }
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                width: 440
                spacing: 0
                z: 2

                // 图标 + 缓转光环
                Item {
                    width: parent.width
                    height: 196

                    Item {
                        id: splashRing
                        anchors.centerIn: parent
                        width: 202
                        height: 202

                        Canvas {
                            anchors.fill: parent

                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            Component.onCompleted: requestPaint()

                            onPaint: {
                                if (width <= 0 || height <= 0)
                                    return

                                var ctx = getContext("2d")
                                ctx.setTransform(1, 0, 0, 1, 0, 0)
                                ctx.clearRect(0, 0, width, height)

                                var cx = width / 2
                                var cy = height / 2
                                var r = width / 2 - 8
                                var pi2 = Math.PI * 2

                                // 图标背后的柔光
                                var glow = ctx.createRadialGradient(cx, cy, r * 0.35, cx, cy, r)
                                glow.addColorStop(0.0, "rgba(216,178,106,0.26)")
                                glow.addColorStop(0.5, "rgba(45,125,110,0.12)")
                                glow.addColorStop(1.0, "rgba(245,243,239,0)")
                                ctx.fillStyle = glow
                                ctx.fillRect(0, 0, width, height)

                                // 细金环
                                ctx.beginPath()
                                ctx.arc(cx, cy, r, 0, pi2)
                                ctx.lineWidth = 1.2
                                ctx.strokeStyle = "rgba(184,148,63,0.34)"
                                ctx.stroke()

                                // 三段金/玉弧，旋转时形成缓慢流转
                                ctx.lineCap = "round"
                                ctx.beginPath()
                                ctx.arc(cx, cy, r, -Math.PI * 0.94, -Math.PI * 0.34)
                                ctx.lineWidth = 2.2
                                ctx.strokeStyle = "rgba(184,148,63,0.90)"
                                ctx.stroke()

                                ctx.beginPath()
                                ctx.arc(cx, cy, r, Math.PI * 0.10, Math.PI * 0.46)
                                ctx.lineWidth = 2
                                ctx.strokeStyle = "rgba(45,125,110,0.72)"
                                ctx.stroke()

                                ctx.beginPath()
                                ctx.arc(cx, cy, r, Math.PI * 0.62, Math.PI * 0.80)
                                ctx.lineWidth = 1.6
                                ctx.strokeStyle = "rgba(184,148,63,0.46)"
                                ctx.stroke()

                                // 12 颗金珠
                                for (var k = 0; k < 12; ++k) {
                                    var a = k * pi2 / 12 - Math.PI / 2
                                    ctx.beginPath()
                                    ctx.arc(cx + Math.cos(a) * r, cy + Math.sin(a) * r,
                                            k % 3 === 0 ? 2.4 : 1.5, 0, pi2)
                                    ctx.fillStyle = k % 3 === 0 ? "rgba(255,252,244,0.95)"
                                                                : "rgba(184,148,63,0.62)"
                                    ctx.fill()
                                }
                            }
                        }

                        RotationAnimator on rotation {
                            from: 0
                            to: 360
                            duration: 42000
                            loops: Animation.Infinite
                            running: splashScreen.visible && !window.reducedMotion
                        }
                    }

                    // 玻璃图标底座：白色圆角 + 柔影 + 金边
                    Item {
                        anchors.centerIn: parent
                        width: 146
                        height: 146

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 10
                            anchors.bottomMargin: -12
                            anchors.leftMargin: 5
                            anchors.rightMargin: 5
                            radius: 44
                            color: Theme.withAlpha(Theme.black, 0.10)
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 5
                            anchors.bottomMargin: -6
                            radius: 40
                            color: Theme.withAlpha(Theme.black, 0.07)
                        }

                        Rectangle {
                            id: splashTile

                            anchors.fill: parent
                            radius: 40
                            gradient: Gradient {
                                orientation: Gradient.Vertical
                                GradientStop { position: 0.0; color: "#FFFFFF" }
                                GradientStop { position: 0.60; color: "#FBF9F5" }
                                GradientStop { position: 1.0; color: "#F4F0E9" }
                            }
                            border.width: 1
                            border.color: Theme.withAlpha(Theme.gold, 0.42)

                            // 顶部高光
                            Rectangle {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 22
                                anchors.rightMargin: 22
                                anchors.topMargin: 1
                                height: 1
                                color: Theme.withAlpha(Theme.white, 0.92)
                            }
                        }

                        Image {
                            id: splashLogo
                            anchors.centerIn: parent
                            width: 118
                            height: 118
                            source: "qrc:/ui/assets/app-icon-512.png"
                            sourceSize.width: 512
                            sourceSize.height: 512
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                            scale: 1.0

                            // 只跑一次的入场缩放：顶层独立 Animator，插值在渲染线程完成，结束时回写 scale
                            ScaleAnimator {
                                target: splashLogo
                                from: 0.90
                                to: 1.0
                                duration: 760
                                easing.type: Easing.OutCubic
                                running: !window.reducedMotion
                            }
                        }
                    }
                }

                Item { width: 1; height: 8 }

                Text {
                    id: splashTitle
                    width: parent.width
                    text: "撷签"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: 40
                    font.weight: Font.Bold
                    font.letterSpacing: 10
                }

                Item { width: 1; height: 10 }

                // 金色分隔：线 + 菱 + 线
                Item {
                    width: parent.width
                    height: 12

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: splashDividerDiamond.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        height: 1
                        color: Theme.withAlpha(Theme.gold, 0.46)
                    }

                    Rectangle {
                        id: splashDividerDiamond

                        anchors.centerIn: parent
                        width: 6
                        height: 6
                        radius: 1
                        rotation: 45
                        color: Theme.gold
                    }

                    Rectangle {
                        anchors.left: splashDividerDiamond.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 1
                        color: Theme.withAlpha(Theme.gold, 0.46)
                    }
                }

                Item { width: 1; height: 10 }

                Text {
                    id: splashSubtitle
                    width: parent.width
                    text: "XIE QIAN"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.goldText
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.letterSpacing: 6
                }

                Item { width: 1; height: 16 }

                Text {
                    id: splashTagline
                    width: parent.width
                    text: "让每一次选择，都值得期待"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.letterSpacing: 1.4
                }

                Item { width: 1; height: 36 }

                Item {
                    width: parent.width
                    height: 10

                    Rectangle {
                        id: progressTrack
                        width: 272
                        height: 4
                        radius: 2
                        anchors.centerIn: parent
                        color: Theme.withAlpha(Theme.textPrimary, 0.08)
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.gold, 0.30)

                        Rectangle {
                            id: progressFill
                            width: 0
                            height: parent.height
                            radius: parent.radius
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: "#2D7D6E" }
                                GradientStop { position: 0.62; color: "#6FA98A" }
                                GradientStop { position: 1.0; color: "#D8B26A" }
                            }
                        }

                        Rectangle {
                            id: progressHead
                            width: 9
                            height: 9
                            radius: 4.5
                            anchors.right: progressFill.right
                            anchors.rightMargin: -4.5
                            anchors.verticalCenter: parent.verticalCenter
                            color: "#FFF9EC"
                            border.width: 1
                            border.color: Theme.gold

                            SequentialAnimation on opacity {
                                running: splashScreen.visible && !window.reducedMotion
                                loops: Animation.Infinite
                                NumberAnimation {
                                    from: 0.55
                                    to: 1.0
                                    duration: 900
                                    easing.type: Easing.InOutSine
                                }
                                NumberAnimation {
                                    from: 1.0
                                    to: 0.55
                                    duration: 900
                                    easing.type: Easing.InOutSine
                                }
                            }
                        }
                    }
                }

                Item { width: 1; height: 14 }

                Text {
                    id: splashStatus
                    width: parent.width
                    text: "正在启封签筒…"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.textTertiary
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.letterSpacing: 1.8
                }

                Item { width: 1; height: 14 }

                Text {
                    width: parent.width
                    text: "离线 · 本机 · 完全离线使用"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.withAlpha(Theme.textTertiary, 0.75)
                    font.family: Theme.fontFamily
                    font.pixelSize: 9
                    font.letterSpacing: 1.4
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: false
            onWheel: function(wheel) {
                wheel.accepted = true
            }
        }

        NumberAnimation {
            id: progressAnimation
            target: progressFill
            property: "width"
            from: 0
            to: progressTrack.width
            duration: window.reducedMotion ? 12 : 1200
            easing.type: Easing.InOutCubic
            running: true
        }

        Timer {
            interval: 1400
            running: true
            repeat: false
            onTriggered: splashFadeOut.start()
        }

        // 启动页淡出：顶层、独立触发（Timer 里 start()），结束值淡出完成后才回写；
        // 期间没有别的绑定读 splashScreen.opacity（visible 是常量 true），可安全走渲染线程。
        OpacityAnimator {
            id: splashFadeOut
            target: splashScreen
            from: 1.0
            to: 0.0
            duration: window.reducedMotion ? 120 : 420
            easing.type: Easing.OutCubic

            onFinished: {
                splashScreen.visible = false
                if (window.welcomeRequested)
                    window.openWelcome()
            }
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 首次启动欢迎弹窗：显示后写入 first_run.flag，此后不再出现
    // ═════════════════════════════════════════════════════════════
    WelcomeDialog {
        id: welcomeDialog

        anchors.fill: windowPanel
        z: 99000
    }

    // ═════════════════════════════════════════════════════════════
    // 存储提示：浅色玻璃 Toast，写失败与只读模式各提示一次，5 秒内不重复
    // ═════════════════════════════════════════════════════════════
    Item {
        id: storageNoticeBar

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        width: Math.min(600, parent.width - 48)
        height: storageNoticeText.implicitHeight + 28
        visible: window.storageNotice.length > 0
        z: 98900

        GlassPanel {
            anchors.fill: parent
            radius: 16
            strong: true
            shadowStrength: 0.9
        }

        Rectangle {
            width: 4
            height: Math.max(10, parent.height - 18)
            radius: 2
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.cinnabar
        }

        Text {
            id: storageNoticeText
            anchors.left: parent.left
            anchors.leftMargin: 28
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            text: window.storageNotice
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
        }
    }

    Timer {
        id: storageNoticeTimer
        interval: 6000
        onTriggered: window.storageNotice = ""
    }

    Connections {
        target: backendBridge

        function onStorageWriteFailed(reason) {
            var now = Date.now()
            if (now - window.storageNoticeAt < 5000)
                return
            window.storageNoticeAt = now
            window.storageNotice = "数据保存失败，本次改动可能没有写入磁盘"
            storageNoticeTimer.restart()
        }

        function onStorageReadyChanged() {
            if (!backendBridge.storageReady && backendBridge.storageError.length > 0) {
                window.storageNoticeAt = Date.now()
                window.storageNotice = "当前处于只读/内存模式：" + backendBridge.storageError
                storageNoticeTimer.restart()
            }
        }
    }

    // 祈愿设置变化：关闭祈愿模式时离开祈愿页；旧后端无这些信号时静默忽略
    Connections {
        target: backendBridge
        ignoreUnknownSignals: true

        function onGenshinSettingsChanged() {
            window.ensureGenshinRoute()
        }

        function onGenshinModeEnabledChanged() {
            window.ensureGenshinRoute()
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 侧栏图标（线稿 Canvas · 浅色适配）
    // ═════════════════════════════════════════════════════════════
    component NavIcon: Canvas {
        id: icon

        width: 24
        height: 24

        property int kind: 0
        property color strokeColor: Theme.textSecondary
        property real strokeWidth: 1.6

        onKindChanged: requestPaint()
        onStrokeColorChanged: requestPaint()
        onStrokeWidthChanged: requestPaint()
        Component.onCompleted: requestPaint()

        onPaint: {
            var ctx = getContext("2d")
            // Canvas 上下文在多次 paint 间复用，先重置变换，避免 scale 累积
            ctx.setTransform(1, 0, 0, 1, 0, 0)
            ctx.clearRect(0, 0, width, height)
            ctx.scale(width / 22, height / 22)
            ctx.strokeStyle = strokeColor
            ctx.fillStyle = strokeColor
            ctx.lineWidth = strokeWidth
            ctx.lineCap = "round"
            ctx.lineJoin = "round"

            var cx = 11
            var cy = 11
            var i
            var angle

            if (kind === 0) {
                ctx.beginPath()
                ctx.arc(cx, cy, 7.8, 0, Math.PI * 2)
                ctx.stroke()

                for (i = 0; i < 6; ++i) {
                    angle = -Math.PI / 2 + i * Math.PI / 3
                    ctx.beginPath()
                    ctx.moveTo(cx, cy)
                    ctx.lineTo(cx + Math.cos(angle) * 7.8,
                               cy + Math.sin(angle) * 7.8)
                    ctx.stroke()
                }

                ctx.beginPath()
                ctx.arc(cx, cy, 1.7, 0, Math.PI * 2)
                ctx.fill()

                ctx.beginPath()
                ctx.moveTo(cx, cy - 10.4)
                ctx.lineTo(cx - 2.7, cy - 7.2)
                ctx.lineTo(cx + 2.7, cy - 7.2)
                ctx.closePath()
                ctx.fill()
            } else if (kind === 1) {
                var rows = [6, 11, 16]
                for (i = 0; i < 3; ++i) {
                    ctx.beginPath()
                    ctx.arc(5.2, rows[i], 1.5, 0, Math.PI * 2)
                    ctx.fill()

                    ctx.beginPath()
                    ctx.moveTo(9.6, rows[i])
                    ctx.lineTo(i === 2 ? 14.5 : 18.2, rows[i])
                    ctx.stroke()
                }
            } else if (kind === 2) {
                ctx.beginPath()
                ctx.arc(cx, cy, 8.1, 0, Math.PI * 2)
                ctx.stroke()

                ctx.beginPath()
                ctx.moveTo(cx, cy)
                ctx.lineTo(cx, cy - 4.6)
                ctx.stroke()

                ctx.beginPath()
                ctx.moveTo(cx, cy)
                ctx.lineTo(cx + 3.3, cy + 2.1)
                ctx.stroke()

                ctx.beginPath()
                ctx.arc(cx, cy, 1.4, 0, Math.PI * 2)
                ctx.fill()
            } else if (kind === 3) {
                var ys = [5.8, 11, 16.2]
                var knobs = [8.4, 14.3, 10.4]
                for (i = 0; i < 3; ++i) {
                    ctx.beginPath()
                    ctx.moveTo(3.8, ys[i])
                    ctx.lineTo(knobs[i] - 3.2, ys[i])
                    ctx.moveTo(knobs[i] + 3.2, ys[i])
                    ctx.lineTo(18.2, ys[i])
                    ctx.stroke()

                    ctx.beginPath()
                    ctx.arc(knobs[i], ys[i], 2.4, 0, Math.PI * 2)
                    ctx.stroke()
                }
            } else if (kind === 4) {
                ctx.beginPath()
                ctx.arc(cx, cy, 6.3, 0, Math.PI * 2)
                ctx.stroke()

                for (i = 0; i < 8; ++i) {
                    angle = i * Math.PI / 4
                    ctx.beginPath()
                    ctx.moveTo(cx + Math.cos(angle) * 6.3,
                               cy + Math.sin(angle) * 6.3)
                    ctx.lineTo(cx + Math.cos(angle) * 8.4,
                               cy + Math.sin(angle) * 8.4)
                    ctx.stroke()
                }

                ctx.beginPath()
                ctx.arc(cx, cy, 2.6, 0, Math.PI * 2)
                ctx.stroke()
            } else if (kind === 5) {
                // 极简 “+”，用于「添加」导航项
                ctx.lineWidth = 1.9
                ctx.beginPath()
                ctx.moveTo(cx, 4.6)
                ctx.lineTo(cx, 17.4)
                ctx.moveTo(4.6, cy)
                ctx.lineTo(17.4, cy)
                ctx.stroke()
            } else if (kind === 6) {
                // 房子，用于「主页」导航项
                ctx.beginPath()
                ctx.moveTo(3.6, 10.8)
                ctx.lineTo(11, 4.2)
                ctx.lineTo(18.4, 10.8)
                ctx.stroke()

                ctx.beginPath()
                ctx.moveTo(5.9, 9.8)
                ctx.lineTo(5.9, 17.6)
                ctx.lineTo(16.1, 17.6)
                ctx.lineTo(16.1, 9.8)
                ctx.stroke()
            } else if (kind === 7) {
                // 圆圈 + 圆点 + 竖线，用于「关于」导航项
                ctx.beginPath()
                ctx.arc(cx, cy, 8.1, 0, Math.PI * 2)
                ctx.stroke()

                ctx.beginPath()
                ctx.arc(cx, cy - 4.3, 1.25, 0, Math.PI * 2)
                ctx.fill()

                ctx.beginPath()
                ctx.moveTo(cx, cy - 1.2)
                ctx.lineTo(cx, cy + 4.7)
                ctx.stroke()
            } else if (kind === 8) {
                // 四角星 + 小星芒，用于「祈愿」导航项
                var starCx = 10.6
                var starCy = 11.6
                ctx.beginPath()
                for (i = 0; i < 8; ++i) {
                    angle = -Math.PI / 2 + i * Math.PI / 4
                    var radius = i % 2 === 0 ? 8.4 : 2.5
                    if (i === 0)
                        ctx.moveTo(starCx + Math.cos(angle) * radius,
                                   starCy + Math.sin(angle) * radius)
                    else
                        ctx.lineTo(starCx + Math.cos(angle) * radius,
                                   starCy + Math.sin(angle) * radius)
                }
                ctx.closePath()
                ctx.fill()

                // 右上小星芒
                ctx.beginPath()
                ctx.arc(17.8, 4.4, 1.55, 0, Math.PI * 2)
                ctx.fill()

                ctx.beginPath()
                ctx.moveTo(17.8, 1.9)
                ctx.lineTo(17.8, 6.9)
                ctx.moveTo(15.3, 4.4)
                ctx.lineTo(20.3, 4.4)
                ctx.lineWidth = 1.2
                ctx.stroke()
            }
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 侧栏导航项：选中青玉胶囊由 SpringValue 弹簧驱动（可中断保速）
    // ═════════════════════════════════════════════════════════════
    component NavItem: Item {
        id: nav

        width: Theme.sidebarWidth - 10
        height: 58

        property bool selected: false
        property int iconKind: 0
        property string label: ""
        signal triggered()

        readonly property bool motionReduced: (typeof backendBridge !== "undefined" && backendBridge)
                                             ? backendBridge.motionEnabled === false : false
        readonly property color idleColor: navMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary
        readonly property real selection: Math.max(0, Math.min(1, selSpring.value))

        opacity: enabled ? 1.0 : 0.42

        // 锁定/解锁导航时的变暗只改观感，中间值没有别的绑定读取 → 渲染线程 Animator
        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        // 选中胶囊弹簧：target 随 selected 变化，中途切换保留速度
        SpringValue {
            id: selSpring
            target: nav.selected ? 1.0 : 0.0
            response: Theme.springResponseDrawer
            dampingFraction: Theme.springDampingDrawer
            reduceMotion: nav.motionReduced
        }

        // 悬停底
        Rectangle {
            id: navHoverBg

            anchors.centerIn: parent
            width: 74
            height: 46
            radius: 16
            color: Theme.withAlpha(Theme.primary, 0.09)
            opacity: !nav.selected && navMouse.containsMouse ? 1.0 : 0.0
            z: -2

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        // 选中态柔光晕（青玉）
        Rectangle {
            id: navHalo

            anchors.centerIn: parent
            width: 86
            height: 56
            radius: 26
            color: Theme.withAlpha(Theme.primary, 0.12)
            opacity: nav.selection * 0.85
            scale: 0.90 + 0.10 * nav.selection
            z: -3
        }

        // 选中胶囊：青玉渐变 + 鎏金细边 + 顶部高光 + 轻影
        Rectangle {
            id: navSelectedShadow

            anchors.centerIn: parent
            anchors.verticalCenterOffset: 4
            width: 72
            height: 44
            radius: 16
            color: Theme.withAlpha(Theme.primaryPressed, 0.40)
            opacity: nav.selection
            z: -2
        }

        Rectangle {
            id: navSelectedBg

            anchors.centerIn: parent
            width: 76
            height: 48
            radius: 17
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: "#2F8576" }
                GradientStop { position: 1.0; color: "#1F5C51" }
            }
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.62)
            opacity: nav.selection
            scale: 0.88 + 0.12 * nav.selection
            z: -1

            // 顶部高光
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 13
                anchors.rightMargin: 13
                anchors.topMargin: 1
                height: 1
                color: Theme.withAlpha(Theme.onHero, 0.34)
            }
        }

        // 左侧金色指示条（随选中弹簧出现）
        Rectangle {
            id: navIndicator

            width: 3
            height: 18
            radius: 1.5
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.goldBright
            opacity: nav.selection
            z: 1
        }

        Column {
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            z: 2

            Item {
                width: parent.width
                height: 24

                NavIcon {
                    anchors.centerIn: parent
                    width: 23
                    height: 23
                    kind: nav.iconKind
                    strokeWidth: 1.65 + 0.25 * nav.selection
                    strokeColor: Theme.mix(nav.idleColor, Theme.onHero, nav.selection)
                }
            }

            Text {
                width: parent.width
                text: nav.label
                horizontalAlignment: Text.AlignHCenter
                color: Theme.mix(nav.idleColor, Theme.onHero, nav.selection)
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: nav.selection > 0.5 ? Font.DemiBold : Font.Normal
                font.letterSpacing: 0.5 + nav.selection * 0.4
            }
        }

        // 首帧直接落位：初始选中项（主页）胶囊立即可见，不播放入场滑动
        Component.onCompleted: selSpring.snap()

        MouseArea {
            id: navMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: nav.triggered()
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 标题栏窗口控制按钮（浅色适配）
    // ═════════════════════════════════════════════════════════════
    component TitleButton: Item {
        id: control

        width: 40
        height: 32

        property int iconKind: 0
        property bool restore: false
        property bool danger: false
        signal triggered()

        readonly property bool motionReduced: (typeof backendBridge !== "undefined" && backendBridge)
                                             ? backendBridge.motionEnabled === false : false

        opacity: enabled ? 1.0 : 0.4

        // 抽奖锁定/解锁标题栏按钮时的变暗 → 渲染线程 Animator
        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        SpringValue {
            id: pressSpring

            target: mouse.pressed && control.enabled ? 0.90 : 1.0
            response: Theme.springResponseButton
            dampingFraction: Theme.springDampingButton
            reduceMotion: control.motionReduced
        }

        Rectangle {
            id: controlBackground
            anchors.fill: parent
            radius: 10
            color: (control.danger && mouse.containsMouse)
                   ? Theme.cinnabar
                   : (mouse.containsMouse
                      ? Theme.withAlpha(Theme.textPrimary, 0.08)
                      : Theme.transparent)

            Behavior on color {
                ColorAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }

            Canvas {
                id: glyph
                width: 18
                height: 18
                anchors.centerIn: parent
                scale: pressSpring.value

                property int kind: control.iconKind
                property bool showRestore: control.restore
                property color iconColor: (control.danger && mouse.containsMouse)
                                          ? Theme.onHero
                                          : (mouse.containsMouse
                                             ? Theme.textPrimary
                                             : Theme.textSecondary)

                onKindChanged: requestPaint()
                onShowRestoreChanged: requestPaint()
                onIconColorChanged: requestPaint()
                Component.onCompleted: requestPaint()

                onPaint: {
                    var ctx = getContext("2d")
                    ctx.setTransform(1, 0, 0, 1, 0, 0)
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = iconColor
                    ctx.lineWidth = 1.35
                    ctx.lineCap = "round"
                    ctx.lineJoin = "round"

                    if (kind === 0) {
                        ctx.beginPath()
                        ctx.moveTo(4, 9)
                        ctx.lineTo(14, 9)
                        ctx.stroke()
                    } else if (kind === 1) {
                        if (!showRestore) {
                            ctx.strokeRect(4.5, 4.5, 9, 9)
                        } else {
                            ctx.beginPath()
                            ctx.moveTo(6.5, 3.5)
                            ctx.lineTo(14, 3.5)
                            ctx.lineTo(14, 11)
                            ctx.stroke()

                            ctx.beginPath()
                            ctx.moveTo(3.5, 6.5)
                            ctx.lineTo(3.5, 14)
                            ctx.lineTo(11, 14)
                            ctx.lineTo(11, 6.5)
                            ctx.closePath()
                            ctx.stroke()
                        }
                    } else {
                        ctx.beginPath()
                        ctx.moveTo(4.5, 4.5)
                        ctx.lineTo(13.5, 13.5)
                        ctx.moveTo(13.5, 4.5)
                        ctx.lineTo(4.5, 13.5)
                        ctx.stroke()
                    }
                }
            }
        }

        Component.onCompleted: pressSpring.snap()

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: control.triggered()
        }
    }
}
