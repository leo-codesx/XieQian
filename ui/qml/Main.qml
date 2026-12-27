import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtMultimedia

import "."
import "components"

/*!
    撷签 XieQian 主壳 · V1.2.8「墨玉金签」。
    - 深墨绿标题栏 + 侧栏：品牌字象牙白 + 鎏金，导航选中态为青玉/鎏金胶囊 + 左侧金条 + 柔光
    - 内容区由 AuroraBackground 统一铺宣纸暖底，页面 Loader 叠在其上（页面保持透明）
    - 8 个页面 Loader（含隐藏的开发者控制台）、单实例、无边框窗口、启动页、欢迎弹窗、存储提示
    - V1.2.8 移除旧版顶部警示横幅与请求诊断弹窗，主壳保持纯离线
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
            return !backendBridge.motionEnabled
        return false
    }

    property int currentPage: 0
    // 真正显示在屏幕上的页面：转场动画过半时才切换，避免新页面在淡出阶段闪现
    property int visiblePage: 0
    property bool resultOpen: false

    // 抽奖进行中（含结果弹窗未关闭）：左侧导航、顶栏按钮与整页点击均被锁住
    readonly property bool uiLocked: homeLoader.item ? homeLoader.item.isDrawing === true : false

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
        }
    }

    function navigate(page) {
        var target = Math.max(0, Math.min(7, page))
        if (target === currentPage && !pageSwitch.running)
            return

        currentPage = target
        activatePage(target)

        if (reducedMotion) {
            pageSwitch.stop()
            visiblePage = target
            pageContainer.y = 0
            pageViewport.opacity = 1.0
            return
        }

        pageSwitch.restart()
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

    Rectangle {
        id: windowPanel

        // 窗口内容层：最大化时铺满屏幕，窗口态时留 1px 边距与圆角
        anchors.fill: parent
        // 非最大化时留 1px 边距：圆角边缘的裁切不会咬掉内容
        anchors.margins: window.maximized ? 0 : 1
        radius: window.maximized ? 0 : Theme.radiusWindow
        color: Theme.ink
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
        // 深墨绿标题栏：象牙白品牌 + 鎏金细节 + 金色发丝底边
        // 拖动与双击由 Win32 的 HTCAPTION 接管，这里只保留兜底
        // ─────────────────────────────────────────────────────────
        Rectangle {
            id: titleBar

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: window.titleBarHeight
            radius: window.maximized ? 0 : Theme.radiusWindow
            z: 20
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "#0A211F" }
                GradientStop { position: 0.48; color: "#123A34" }
                GradientStop { position: 1.0; color: "#0C2724" }
            }

            // 顶部 1px 暖光
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                height: 1
                color: Theme.withAlpha(Theme.onHero, 0.07)
            }

            // 右端淡金弧线，呼应宣纸与签筒口沿
            Canvas {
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

                    ctx.save()
                    ctx.translate(width - 36, -22)
                    for (var ring = 0; ring < 4; ++ring) {
                        ctx.beginPath()
                        ctx.arc(0, 0, 110 + ring * 40, 0, Math.PI * 2)
                        ctx.lineWidth = ring === 0 ? 1.2 : 1.0
                        ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.16)"
                                                     : "rgba(231,189,121,0.07)"
                        ctx.stroke()
                    }
                    ctx.restore()

                    // 稀疏金屑
                    for (var i = 0; i < 18; ++i) {
                        var sx = ((i * 7919 + 17) % 9973) / 9973 * width
                        var sy = ((i * 104729 + 11) % 9967) / 9967 * height
                        ctx.beginPath()
                        ctx.arc(sx, sy, 1 + (i % 3) * 0.4, 0, Math.PI * 2)
                        ctx.fillStyle = i % 4 === 0 ? "rgba(231,189,121,0.30)"
                                                    : "rgba(255,248,232,0.12)"
                        ctx.fill()
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onPressed: window.startSystemMove()
                onDoubleClicked: window.toggleMaximize()
            }

            // 底部鎏金发丝线
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#2EE7BD79" }
                    GradientStop { position: 0.5; color: "#8CE7BD79" }
                    GradientStop { position: 1.0; color: "#38E7BD79" }
                }
            }

            // 品牌区：图标 + 撷签 / XIE QIAN + 分隔 + 签名文案
            // Row 的子项不设 anchors（positioner 内部用显式高度与垂直对齐）
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                spacing: 11

                Rectangle {
                    width: 36
                    height: 36
                    radius: 11
                    color: Theme.withAlpha(Theme.onHero, 0.07)
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.goldBright, 0.45)

                    Image {
                        anchors.centerIn: parent
                        width: 30
                        height: 30
                        source: "qrc:/ui/assets/app-icon-512.png"
                        sourceSize.width: 96
                        sourceSize.height: 96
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
                            color: Theme.onHero
                            font.family: Theme.fontFamily
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            font.letterSpacing: 2
                        }

                        Text {
                            text: "XIE QIAN"
                            color: Theme.goldBright
                            font.family: Theme.fontFamily
                            font.pixelSize: 8
                            font.letterSpacing: 2.4
                        }
                    }
                }

                Item {
                    width: 1
                    height: 36

                    Rectangle {
                        anchors.centerIn: parent
                        width: 1
                        height: 22
                        color: Theme.withAlpha(Theme.gold, 0.32)
                    }
                }

                Text {
                    height: 36
                    verticalAlignment: Text.AlignVCenter
                    text: "课堂抽签 · 墨玉金签"
                    color: Theme.onHeroFaint
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.letterSpacing: 1.6
                }
            }

            // 窗口控制按钮：深色适配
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
                        color: Theme.withAlpha(Theme.gold, 0.28)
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

        // ─────────────────────────────────────────────────────────
        // 深墨绿侧边栏：青玉/鎏金光晕 + 金线 + 导航胶囊
        // ─────────────────────────────────────────────────────────
        Rectangle {
            id: sidebar
            anchors.top: titleBar.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: window.sidebarWidth
            radius: window.maximized ? 0 : Theme.radiusWindow
            gradient: Theme.sidebarGradient
            z: 10

            // 侧栏背景：顶部青玉光、底部鎏金光、淡金「签」水印
            Canvas {
                id: sidebarGlow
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

                    // 顶部青玉光
                    var topGlow = ctx.createRadialGradient(width / 2, 46, 0,
                                                           width / 2, 46, 210)
                    topGlow.addColorStop(0.0, "rgba(47,145,124,0.26)")
                    topGlow.addColorStop(0.45, "rgba(30,110,99,0.10)")
                    topGlow.addColorStop(1.0, "rgba(30,110,99,0)")
                    ctx.fillStyle = topGlow
                    ctx.fillRect(0, 0, width, height)

                    // 底部鎏金光
                    var bottomGlow = ctx.createRadialGradient(width / 2, height - 40, 0,
                                                              width / 2, height - 40, 190)
                    bottomGlow.addColorStop(0.0, "rgba(231,189,121,0.18)")
                    bottomGlow.addColorStop(0.5, "rgba(192,143,75,0.06)")
                    bottomGlow.addColorStop(1.0, "rgba(192,143,75,0)")
                    ctx.fillStyle = bottomGlow
                    ctx.fillRect(0, 0, width, height)

                    // 淡金「签」水印
                    ctx.save()
                    ctx.globalAlpha = 0.045
                    ctx.fillStyle = "#E7BD79"
                    ctx.font = "bold 118px '" + Theme.fontFamily + "', 'Noto Sans CJK SC', 'WenQuanYi Micro Hei', sans-serif"
                    ctx.textAlign = "center"
                    ctx.textBaseline = "middle"
                    ctx.fillText("签", width / 2, height - 96)
                    ctx.restore()

                    // 金屑
                    for (var i = 0; i < 18; ++i) {
                        var sx = ((i * 53 + 11) % 100) / 100 * width
                        var sy = ((i * 71 + 7) % 100) / 100 * height
                        ctx.beginPath()
                        ctx.arc(sx, sy, 0.8 + (i % 3) * 0.4, 0, Math.PI * 2)
                        ctx.fillStyle = i % 4 === 0 ? "rgba(231,189,121,0.32)"
                                                    : "rgba(255,248,232,0.14)"
                        ctx.fill()
                    }
                }
            }

            // 右侧鎏金发丝边 + 内侧微光
            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                width: 1
                color: Theme.withAlpha(Theme.gold, 0.32)
            }

            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.rightMargin: 1
                width: 1
                color: Theme.withAlpha(Theme.onHero, 0.05)
            }

            // 顶部小金饰
            Item {
                id: sidebarOrnament

                anchors.top: parent.top
                anchors.topMargin: 14
                anchors.horizontalCenter: parent.horizontalCenter
                width: 62
                height: 12

                Rectangle {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20
                    height: 1
                    color: Theme.withAlpha(Theme.goldBright, 0.42)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 5
                    height: 5
                    radius: 1
                    rotation: 45
                    color: Theme.goldBright
                    opacity: 0.85
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20
                    height: 1
                    color: Theme.withAlpha(Theme.goldBright, 0.42)
                }
            }

            Column {
                id: navTopColumn

                anchors.top: sidebarOrnament.bottom
                anchors.topMargin: 12
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 4

                NavItem {
                    iconKind: 6
                    label: "主页"
                    selected: window.currentPage === 0
                    enabled: !window.uiLocked
                    onTriggered: window.navigate(0)
                }

                NavItem {
                    iconKind: 5
                    label: "添加"
                    selected: window.currentPage === 1
                    enabled: !window.uiLocked
                    onTriggered: window.navigate(1)
                }

                NavItem {
                    iconKind: 1
                    label: "名单"
                    selected: window.currentPage === 2
                    enabled: !window.uiLocked
                    onTriggered: window.navigate(2)
                }

                NavItem {
                    iconKind: 2
                    label: "历史"
                    selected: window.currentPage === 3
                    enabled: !window.uiLocked
                    onTriggered: window.navigate(3)
                }

                NavItem {
                    iconKind: 3
                    label: "工具"
                    selected: window.currentPage === 4
                    enabled: !window.uiLocked
                    onTriggered: window.navigate(4)
                }
            }

            Column {
                id: navBottomColumn

                anchors.bottom: parent.bottom
                anchors.bottomMargin: 14
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 4

                NavItem {
                    iconKind: 4
                    label: "设置"
                    selected: window.currentPage === 6
                    enabled: !window.uiLocked
                    onTriggered: window.navigate(6)
                }

                NavItem {
                    iconKind: 7
                    label: "关于"
                    selected: window.currentPage === 5
                    enabled: !window.uiLocked
                    onTriggered: window.navigate(5)
                }

                // 离线签名：小玉点 + 「离线 · 本机」
                Item {
                    width: Theme.sidebarWidth
                    height: 22

                    Rectangle {
                        id: offlineDot

                        width: 5
                        height: 5
                        radius: 2.5
                        anchors.left: parent.left
                        anchors.leftMargin: 25
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.primaryEnd
                    }

                    Text {
                        anchors.left: offlineDot.right
                        anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        text: "离线 · 本机"
                        color: Theme.onHeroFaint
                        font.family: Theme.fontFamily
                        font.pixelSize: 9
                        font.letterSpacing: 1.2
                    }
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 内容区：AuroraBackground 统一铺底 + 页面栈
        // ─────────────────────────────────────────────────────────
        Item {
            id: contentArea
            anchors.top: titleBar.bottom
            anchors.left: sidebar.right
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true

            AuroraBackground {
                anchors.fill: parent
                animated: backendBridge.motionEnabled
            }

            Item {
                id: pageViewport
                anchors.fill: parent

                Item {
                    id: pageContainer
                    width: parent.width
                    height: parent.height

                    // 8 个页面各挂一个 Loader：首次导航时才 active，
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

        SequentialAnimation {
            id: pageSwitch

            PropertyAnimation {
                target: pageViewport
                property: "opacity"
                to: 0.0
                duration: 90
                easing.type: Easing.OutCubic
            }

            ScriptAction {
                script: {
                    window.visiblePage = window.currentPage
                    pageContainer.y = 8
                }
            }

            ParallelAnimation {
                PropertyAnimation {
                    target: pageViewport
                    property: "opacity"
                    to: 1.0
                    duration: 180
                    easing.type: Easing.OutCubic
                }

                PropertyAnimation {
                    target: pageContainer
                    property: "y"
                    to: 0
                    duration: 240
                    easing.type: Easing.OutCubic
                }
            }
        }
    }

    // 窗口外框金线：盖在页面与弹窗之上，保持窗口圆角与鎏金描边始终完整
    Rectangle {
        id: windowFrame

        anchors.fill: windowPanel
        radius: window.maximized ? 0 : Theme.radiusWindow
        color: Theme.transparent
        border.width: window.maximized ? 0 : 1
        border.color: Theme.withAlpha(Theme.gold, 0.48)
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
    // 启动页：深墨绿 + 青玉/鎏金极光 + 图标光环 + 金色进度条，1.4 秒后淡出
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
            gradient: Theme.heroGradient
            border.width: window.maximized ? 0 : 1
            border.color: Theme.withAlpha(Theme.gold, 0.48)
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
                    var cy = h * 0.42

                    // 中心青玉光
                    var jade = ctx.createRadialGradient(cx, cy, 0, cx, cy, Math.max(w, h) * 0.56)
                    jade.addColorStop(0.0, "rgba(47,145,124,0.30)")
                    jade.addColorStop(0.40, "rgba(30,110,99,0.12)")
                    jade.addColorStop(1.0, "rgba(11,33,31,0)")
                    ctx.fillStyle = jade
                    ctx.fillRect(0, 0, w, h)

                    // 右上鎏金光
                    var gold = ctx.createRadialGradient(w * 0.88, h * 0.08, 0,
                                                        w * 0.88, h * 0.08, Math.max(w, h) * 0.52)
                    gold.addColorStop(0.0, "rgba(231,189,121,0.26)")
                    gold.addColorStop(0.45, "rgba(231,189,121,0.07)")
                    gold.addColorStop(1.0, "rgba(231,189,121,0)")
                    ctx.fillStyle = gold
                    ctx.fillRect(0, 0, w, h)

                    // 左下朱砂微光
                    var cinnabar = ctx.createRadialGradient(w * 0.06, h * 0.96, 0,
                                                            w * 0.06, h * 0.96, Math.max(w, h) * 0.44)
                    cinnabar.addColorStop(0.0, "rgba(189,71,54,0.18)")
                    cinnabar.addColorStop(0.55, "rgba(189,71,54,0.05)")
                    cinnabar.addColorStop(1.0, "rgba(189,71,54,0)")
                    ctx.fillStyle = cinnabar
                    ctx.fillRect(0, 0, w, h)

                    // 品牌周围的同心金环
                    for (var ring = 0; ring < 4; ++ring) {
                        ctx.beginPath()
                        ctx.arc(cx, cy, 150 + ring * 62, 0, Math.PI * 2)
                        ctx.lineWidth = ring === 0 ? 1.4 : 1.0
                        ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.20)"
                                                     : "rgba(231,189,121,0.075)"
                        ctx.stroke()
                    }

                    // 星点
                    var stars = 86
                    for (var i = 0; i < stars; ++i) {
                        var sx = ((i * 7919 + 31) % 9973) / 9973 * w
                        var sy = ((i * 104729 + 17) % 9967) / 9967 * h
                        var sr = 0.8 + (i % 4) * 0.55
                        ctx.beginPath()
                        ctx.arc(sx, sy, sr, 0, Math.PI * 2)
                        ctx.fillStyle = i % 5 === 0 ? "rgba(231,189,121,0.50)"
                                                    : "rgba(255,248,232,0.24)"
                        ctx.fill()
                    }

                    // 右下淡金「签」水印：克制尺寸，只做纸面暗纹
                    ctx.save()
                    ctx.globalAlpha = 0.05
                    ctx.fillStyle = "#E7BD79"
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
                        ctx.strokeStyle = "rgba(231,189,121,0.09)"
                        ctx.stroke()
                    }
                    ctx.restore()
                }
            }

            // 轻量光点：纯 Rectangle + 动画，不依赖 QtQuick.Particles
            Repeater {
                model: 16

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
                        to: splashDot.startY - splashBackground.height * 0.44
                        duration: 7000 + (index % 6) * 1100
                        easing.type: Easing.Linear
                    }

                    SequentialAnimation on opacity {
                        running: splashScreen.visible && !window.reducedMotion
                        loops: Animation.Infinite

                        NumberAnimation {
                            from: 0.0
                            to: 0.42 + (index % 3) * 0.06
                            duration: 1800 + (index % 4) * 320
                            easing.type: Easing.InOutSine
                        }

                        NumberAnimation {
                            from: 0.42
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

                // 图标 + 旋转金环
                Item {
                    width: parent.width
                    height: 196

                    Item {
                        id: splashRing
                        anchors.centerIn: parent
                        width: 196
                        height: 196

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
                                glow.addColorStop(0.0, "rgba(231,189,121,0.26)")
                                glow.addColorStop(0.5, "rgba(47,145,124,0.14)")
                                glow.addColorStop(1.0, "rgba(11,33,31,0)")
                                ctx.fillStyle = glow
                                ctx.fillRect(0, 0, width, height)

                                // 细金环
                                ctx.beginPath()
                                ctx.arc(cx, cy, r, 0, pi2)
                                ctx.lineWidth = 1.2
                                ctx.strokeStyle = "rgba(231,189,121,0.32)"
                                ctx.stroke()

                                // 三段金/玉弧，旋转时形成缓慢流转
                                ctx.lineCap = "round"
                                ctx.beginPath()
                                ctx.arc(cx, cy, r, -Math.PI * 0.94, -Math.PI * 0.34)
                                ctx.lineWidth = 2.2
                                ctx.strokeStyle = "rgba(231,189,121,0.85)"
                                ctx.stroke()

                                ctx.beginPath()
                                ctx.arc(cx, cy, r, Math.PI * 0.10, Math.PI * 0.46)
                                ctx.lineWidth = 2
                                ctx.strokeStyle = "rgba(47,145,124,0.72)"
                                ctx.stroke()

                                ctx.beginPath()
                                ctx.arc(cx, cy, r, Math.PI * 0.62, Math.PI * 0.80)
                                ctx.lineWidth = 1.6
                                ctx.strokeStyle = "rgba(231,189,121,0.45)"
                                ctx.stroke()

                                // 12 颗金珠
                                for (var k = 0; k < 12; ++k) {
                                    var a = k * pi2 / 12 - Math.PI / 2
                                    ctx.beginPath()
                                    ctx.arc(cx + Math.cos(a) * r, cy + Math.sin(a) * r,
                                            k % 3 === 0 ? 2.4 : 1.5, 0, pi2)
                                    ctx.fillStyle = k % 3 === 0 ? "rgba(255,246,220,0.9)"
                                                                : "rgba(231,189,121,0.55)"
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

                    Image {
                        id: splashLogo
                        anchors.centerIn: parent
                        width: 140
                        height: 140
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
                            running: true
                        }
                    }
                }

                Item { width: 1; height: 8 }

                Text {
                    id: splashTitle
                    width: parent.width
                    text: "撷签"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.onHero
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
                        color: Theme.withAlpha(Theme.goldBright, 0.42)
                    }

                    Rectangle {
                        id: splashDividerDiamond

                        anchors.centerIn: parent
                        width: 6
                        height: 6
                        radius: 1
                        rotation: 45
                        color: Theme.goldBright
                    }

                    Rectangle {
                        anchors.left: splashDividerDiamond.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 1
                        color: Theme.withAlpha(Theme.goldBright, 0.42)
                    }
                }

                Item { width: 1; height: 10 }

                Text {
                    id: splashSubtitle
                    width: parent.width
                    text: "XIE QIAN"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.goldBright
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.letterSpacing: 6
                }

                Item { width: 1; height: 16 }

                Text {
                    id: splashTagline
                    width: parent.width
                    text: "让每一次选择，都值得期待"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.onHeroMuted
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
                        color: Theme.withAlpha(Theme.onHero, 0.12)
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.gold, 0.30)

                        Rectangle {
                            id: progressFill
                            width: 0
                            height: parent.height
                            radius: parent.radius
                            gradient: Theme.goldGradient
                        }

                        Rectangle {
                            id: progressHead
                            width: 8
                            height: 8
                            radius: 4
                            anchors.right: progressFill.right
                            anchors.rightMargin: -4
                            anchors.verticalCenter: parent.verticalCenter
                            color: "#FFF3D8"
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
                    color: Theme.onHeroFaint
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.letterSpacing: 1.8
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
            duration: 1200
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
            duration: 420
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
    // 存储提示：写失败与只读模式各提示一次，5 秒内不重复
    // ═════════════════════════════════════════════════════════════
    Rectangle {
        id: storageNoticeBar

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        width: Math.min(600, parent.width - 48)
        height: storageNoticeText.implicitHeight + 24
        radius: 16
        color: Theme.inkElevated
        border.width: 1
        border.color: Theme.withAlpha(Theme.cinnabar, 0.62)
        visible: window.storageNotice.length > 0
        z: 98900

        Rectangle {
            width: 4
            height: Math.max(10, parent.height - 16)
            radius: 2
            anchors.left: parent.left
            anchors.leftMargin: 11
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
            color: Theme.onHero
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

    // ═════════════════════════════════════════════════════════════
    // 侧栏图标
    // ═════════════════════════════════════════════════════════════
    component NavIcon: Canvas {
        id: icon

        width: 24
        height: 24

        property int kind: 0
        property color strokeColor: Theme.onHeroMuted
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
            }
        }
    }

    component NavItem: Item {
        id: nav

        width: Theme.sidebarWidth
        height: 62

        property bool selected: false
        property int iconKind: 0
        property string label: ""
        signal triggered()

        opacity: enabled ? 1.0 : 0.42

        // 锁定/解锁导航时的变暗只改观感，中间值没有别的绑定读取 → 渲染线程 Animator
        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        // 选中柔和光晕
        Rectangle {
            id: navHalo

            anchors.centerIn: parent
            width: 82
            height: 58
            radius: 28
            color: Theme.withAlpha(Theme.goldBright, 0.11)
            opacity: nav.selected ? 1.0 : 0.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationNormal
                    easing.type: Easing.OutCubic
                }
            }
        }

        // 悬停底
        Rectangle {
            id: navHoverBg

            anchors.centerIn: parent
            width: 68
            height: 54
            radius: 18
            color: Theme.withAlpha(Theme.onHero, 0.08)
            opacity: !nav.selected && navMouse.containsMouse ? 1.0 : 0.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        // 选中胶囊：青玉渐变 + 鎏金细边
        Rectangle {
            id: navSelectedBg

            anchors.centerIn: parent
            width: 68
            height: 54
            radius: 18
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: "#2C8A79" }
                GradientStop { position: 1.0; color: "#17584F" }
            }
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.60)
            opacity: nav.selected ? 1.0 : 0.0
            scale: nav.selected ? 1.0 : 0.94

            Behavior on opacity {
                OpacityAnimator {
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

            // 顶部高光
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                height: 1
                color: Theme.withAlpha(Theme.onHero, 0.35)
            }
        }

        // 左侧金色指示条 + 光点
        Rectangle {
            id: navIndicatorGlow

            width: 8
            height: 30
            radius: 4
            anchors.left: parent.left
            anchors.leftMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.withAlpha(Theme.goldBright, 0.20)
            opacity: nav.selected ? 1.0 : 0.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Rectangle {
            id: navIndicator

            width: 3
            height: 24
            radius: 1.5
            anchors.left: parent.left
            anchors.leftMargin: 5
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.goldBright
            opacity: nav.selected ? 1.0 : 0.0

            Behavior on opacity {
                OpacityAnimator {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Column {
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            Item {
                width: parent.width
                height: 24

                NavIcon {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    kind: nav.iconKind
                    strokeWidth: nav.selected ? 1.85 : 1.6
                    strokeColor: nav.selected
                                 ? Theme.goldBright
                                 : (navMouse.containsMouse
                                    ? Theme.onHero
                                    : Theme.onHeroMuted)
                }
            }

            Text {
                width: parent.width
                text: nav.label
                horizontalAlignment: Text.AlignHCenter
                color: nav.selected
                       ? Theme.onHero
                       : (navMouse.containsMouse ? Theme.onHero : Theme.onHeroMuted)
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: nav.selected ? Font.DemiBold : Font.Normal
                font.letterSpacing: nav.selected ? 0.8 : 0.3

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.durationFast
                        easing.type: Easing.OutCubic
                    }
                }
            }
        }

        MouseArea {
            id: navMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: nav.triggered()
        }
    }

    component TitleButton: Item {
        id: control

        width: 40
        height: 32

        property int iconKind: 0
        property bool restore: false
        property bool danger: false
        signal triggered()

        opacity: enabled ? 1.0 : 0.4

        // 抽奖锁定/解锁标题栏按钮时的变暗 → 渲染线程 Animator
        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            id: controlBackground
            anchors.fill: parent
            radius: 9
            color: (control.danger && mouse.containsMouse)
                   ? Theme.cinnabar
                   : (mouse.containsMouse
                      ? Theme.withAlpha(Theme.onHero, 0.10)
                      : Theme.transparent)
            scale: mouse.pressed ? 0.94 : 1.0

            Behavior on color {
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

            Canvas {
                id: glyph
                width: 18
                height: 18
                anchors.centerIn: parent

                property int kind: control.iconKind
                property bool showRestore: control.restore
                property color iconColor: (control.danger && mouse.containsMouse)
                                          ? Theme.onHero
                                          : (mouse.containsMouse
                                             ? Theme.onHero
                                             : Theme.onHeroMuted)

                onKindChanged: requestPaint()
                onShowRestoreChanged: requestPaint()
                onIconColorChanged: requestPaint()
                Component.onCompleted: requestPaint()

                onPaint: {
                    var ctx = getContext("2d")
                    ctx.setTransform(1, 0, 0, 1, 0, 0)
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = iconColor
                    ctx.lineWidth = 1.3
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

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: control.triggered()
        }
    }
}
