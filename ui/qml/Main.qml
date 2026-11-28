import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtMultimedia

import "."
import "pages"
import "components"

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
        color: Theme.background
        border.width: window.maximized ? 0 : 1
        border.color: Theme.withAlpha(Theme.maskBase, 0.06)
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
        // 48px 自绘标题栏
        // 拖动与双击由 Win32 的 HTCAPTION 接管，这里只保留兜底
        // ─────────────────────────────────────────────────────────
        Rectangle {
            id: titleBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: window.titleBarHeight
            color: Theme.surface
            z: 20

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onPressed: window.startSystemMove()
                onDoubleClicked: window.toggleMaximize()
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: Theme.hairline
            }

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Image {
                    width: 30
                    height: 30
                    source: "qrc:/ui/assets/app-icon-512.png"
                    sourceSize.width: 96
                    sourceSize.height: 96
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    mipmap: true
                }

                Column {
                    spacing: -1

                    Text {
                        text: "撷签"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                        font.weight: Font.Bold
                    }

                    Text {
                        text: "XIE QIAN"
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: 8
                        font.letterSpacing: 1.7
                    }
                }
            }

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

                TitleButton {
                    iconKind: 2
                    danger: true
                    enabled: !window.uiLocked
                    onTriggered: window.close()
                }
            }
        }

        // ─────────────────────────────────────────────────────────
        // 72px 纯白侧边栏
        // ─────────────────────────────────────────────────────────
        Rectangle {
            id: sidebar
            anchors.top: titleBar.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: window.sidebarWidth
            color: Theme.surface
            z: 10

            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                width: 1
                color: Theme.hairline
            }

            Column {
                anchors.top: parent.top
                anchors.topMargin: 16
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8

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
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 16
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8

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
            }
        }

        // ─────────────────────────────────────────────────────────
        // 系统盘警示：数据目录回退到系统盘时提示“还原卡会清空数据”
        // 横幅只在内容区宽度上展开，不覆盖侧边栏与标题栏
        // ─────────────────────────────────────────────────────────
        Rectangle {
            id: restoreGuardBanner

            visible: backendBridge.dataPathWarning
            anchors.top: titleBar.bottom
            anchors.left: sidebar.right
            anchors.right: parent.right
            height: visible ? 48 : 0
            color: Theme.warningSoft
            z: 15
            clip: true

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: Theme.withAlpha(Theme.warning, 0.35)
            }

            Rectangle {
                id: restoreGuardMarker

                width: 18
                height: 18
                radius: width / 2
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.warning

                Text {
                    anchors.centerIn: parent
                    text: "!"
                    color: Theme.textInverse
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontCaption
                    font.weight: Font.Bold
                }
            }

            Text {
                id: restoreGuardText

                anchors.left: restoreGuardMarker.right
                anchors.leftMargin: 10
                anchors.right: parent.right
                anchors.rightMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                text: "当前数据保存于系统盘，可能被还原卡清空。请使用桌面上的“防还原启动”脚本。"
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                wrapMode: Text.WordWrap
            }
        }

        // ─────────────────────────────────────────────────────────
        // 内容区
        // ─────────────────────────────────────────────────────────
        Item {
            id: contentArea
            anchors.top: restoreGuardBanner.visible ? restoreGuardBanner.bottom : titleBar.bottom
            anchors.left: sidebar.right
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true

            Rectangle {
                anchors.fill: parent
                color: Theme.background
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
    // 启动页：全屏浅色品牌页，2.5 秒后淡出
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
            color: "#FAFBFC"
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
                    ctx.clearRect(0, 0, width, height)

                    var cx = width / 2
                    var cy = height * 0.44
                    var glow = ctx.createRadialGradient(cx, cy, 0,
                                                        cx, cy,
                                                        Math.max(width, height) * 0.56)
                    glow.addColorStop(0, "rgba(59,139,246,0.075)")
                    glow.addColorStop(0.52, "rgba(46,212,165,0.028)")
                    glow.addColorStop(1, "rgba(59,139,246,0)")
                    ctx.fillStyle = glow
                    ctx.fillRect(0, 0, width, height)
                }
            }

            // 轻量光点：纯 Rectangle + NumberAnimation，不依赖 QtQuick.Particles
            Repeater {
                model: 14

                delegate: Rectangle {
                    id: splashDot

                    readonly property real startY: splashBackground.height
                                                      * (0.62 + 0.32 * ((index * 37) % 100) / 100)

                    x: splashBackground.width * ((index * 61) % 100) / 100
                    y: startY
                    width: 3 + index % 4
                    height: width
                    radius: width / 2
                    color: index % 3 === 0 ? "#8FC4FF" : "#A9E6D3"
                    opacity: 0.0
                    z: 1

                    NumberAnimation on y {
                        running: splashScreen.visible
                        loops: Animation.Infinite
                        from: splashDot.startY
                        to: splashDot.startY - splashBackground.height * 0.42
                        duration: 7000 + (index % 6) * 1100
                        easing.type: Easing.Linear
                    }

                    SequentialAnimation on opacity {
                        running: splashScreen.visible
                        loops: Animation.Infinite

                        NumberAnimation {
                            from: 0.0
                            to: 0.55
                            duration: 1800 + (index % 4) * 320
                            easing.type: Easing.InOutSine
                        }

                        NumberAnimation {
                            from: 0.55
                            to: 0.0
                            duration: 2600 + (index % 3) * 420
                            easing.type: Easing.InOutSine
                        }
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                width: 400
                spacing: 0
                z: 2

                Item {
                    width: parent.width
                    height: 168

                    Image {
                        id: splashLogo
                        anchors.centerIn: parent
                        width: 152
                        height: 152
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
                            from: 0.94
                            to: 1.0
                            duration: 760
                            easing.type: Easing.OutCubic
                            running: true
                        }
                    }
                }

                Item { width: 1; height: 20 }

                Text {
                    id: splashTitle
                    width: parent.width
                    text: "撷签"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: 36
                    font.weight: Font.Bold
                    font.letterSpacing: 3
                }

                Item { width: 1; height: 6 }

                Text {
                    id: splashSubtitle
                    width: parent.width
                    text: "XIE QIAN"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.letterSpacing: 5
                }

                Item { width: 1; height: 14 }

                Text {
                    id: splashTagline
                    width: parent.width
                    text: "让每一次选择，都值得期待"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                }

                Item { width: 1; height: 34 }

                Item {
                    width: parent.width
                    height: 6

                    Rectangle {
                        id: progressTrack
                        width: 252
                        height: 6
                        radius: 3
                        anchors.centerIn: parent
                        color: "#DDE1E6"

                        Rectangle {
                            id: progressFill
                            width: 0
                            height: parent.height
                            radius: parent.radius
                            gradient: Theme.primaryGradient
                        }
                    }
                }

                Item { width: 1; height: 14 }

                Text {
                    id: splashStatus
                    width: parent.width
                    text: "正在准备签盘"
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.textTertiary
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.letterSpacing: 1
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
        width: Math.min(560, parent.width - 48)
        height: storageNoticeText.implicitHeight + 20
        radius: Theme.radiusControl
        color: Theme.dangerSoft
        visible: window.storageNotice.length > 0
        z: 98900

        Text {
            id: storageNoticeText
            anchors.fill: parent
            anchors.margins: 10
            text: window.storageNotice
            color: Theme.danger
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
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
    // AI 请求诊断弹窗：NET_* / API_* 失败时由 AiManager 通知
    // ═════════════════════════════════════════════════════════════
    DiagnosisDialog {
        id: diagnosisDialog

        anchors.fill: windowPanel
        z: 99500
    }

    Connections {
        target: backendBridge.aiManager

        function onDiagnosisRequested(message) {
            diagnosisDialog.openWith(message)
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 侧栏图标
    // ═════════════════════════════════════════════════════════════
    component NavIcon: Canvas {
        id: icon

        width: 26
        height: 26

        property int kind: 0
        property color strokeColor: Theme.textSecondary
        property real strokeWidth: 1.6

        onKindChanged: requestPaint()
        onStrokeColorChanged: requestPaint()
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
        height: 68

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

        Rectangle {
            id: navHalo
            width: 58
            height: 58
            radius: Theme.radiusCard
            anchors.centerIn: parent
            color: nav.selected
                   ? Theme.primarySoft
                   : (navMouse.containsMouse ? Theme.fill : Theme.transparent)
            scale: navMouse.pressed
                   ? 0.94
                   : (navMouse.containsMouse ? 1.02 : 1.0)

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
        }

        Column {
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            Item {
                width: parent.width
                height: 26

                NavIcon {
                    anchors.centerIn: parent
                    width: 26
                    height: 26
                    kind: nav.iconKind
                    strokeColor: nav.selected
                                 ? Theme.primary
                                 : (navMouse.containsMouse
                                    ? Theme.textPrimary
                                    : Theme.textSecondary)
                }
            }

            Text {
                width: parent.width
                text: nav.label
                horizontalAlignment: Text.AlignHCenter
                color: nav.selected ? Theme.primary : Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.weight: nav.selected ? Font.DemiBold : Font.Normal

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
            radius: 10
            color: mouse.containsMouse
                   ? (control.danger ? Theme.dangerHover : Theme.fill)
                   : Theme.transparent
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
                                          ? Theme.white
                                          : Theme.textPrimary

                onKindChanged: requestPaint()
                onShowRestoreChanged: requestPaint()
                onIconColorChanged: requestPaint()
                Component.onCompleted: requestPaint()

                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = iconColor
                    ctx.lineWidth = 1.25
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
