import QtQuick
import QtQuick.Controls
import QtQuick.Window

import ".."
import "../components"

/*!
    全局设置页 · V1.2.8「墨玉金签」。
    - 外观与体验：主题展示、音效、动效
    - 数据管理：备份 / 恢复 / 抹除（只清名单、历史与防连抽状态）
    - 数据与存储：数据文件路径、存储模式、Schema 版本与自动保存提示
    - 隐藏入口：密码验证后进入抽签控制台（高级设置）
    - 所有弹窗采用暖白纸卡 + 鎏金细边 + 深墨图标的统一新主题
*/
Item {
    id: page

    anchors.fill: parent

    property string pendingRestorePath: ""
    property string restoreError: ""
    property string developerError: ""
    readonly property string developerPassword: "LuvXcm080511"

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
                // 外观与体验
                // ─────────────────────────────────────────────────
                SectionLabel {
                    label: "外观与体验"
                    topPadding: 2
                }

                GroupedList {
                    ListRow {
                        first: true
                        height: 64

                        Item {
                            anchors.fill: parent

                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12

                                GlyphBadge {
                                    glyph: "墨"
                                    tone: "gold"
                                }

                                Column {
                                    width: 500
                                    spacing: 3

                                    Text {
                                        text: "主题"
                                        color: Theme.textPrimary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                    }

                                    Text {
                                        width: parent.width
                                        text: "墨玉金签 · 墨玉青 / 鎏金 / 朱砂 / 宣纸"
                                        color: Theme.textSecondary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Row {
                                anchors.right: parent.right
                                anchors.rightMargin: 18
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6

                                Rectangle {
                                    width: 14
                                    height: 14
                                    radius: 7
                                    color: Theme.primary
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.ink, 0.10)
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Rectangle {
                                    width: 14
                                    height: 14
                                    radius: 7
                                    color: Theme.gold
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.ink, 0.10)
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Rectangle {
                                    width: 14
                                    height: 14
                                    radius: 7
                                    color: Theme.cinnabar
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.ink, 0.10)
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Rectangle {
                                    width: 14
                                    height: 14
                                    radius: 7
                                    color: Theme.background
                                    border.width: 1
                                    border.color: Theme.withAlpha(Theme.ink, 0.18)
                                    anchors.verticalCenter: parent.verticalCenter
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
                            subtitle: "导出名单、历史与全部设置"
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
                            glyph: "抹"
                            tone: "danger"
                            title: "抹除全部记录"
                            subtitle: "清除名单、历史与防连抽状态；自定义转盘与设置保留"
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
                        height: 78

                        Item {
                            anchors.fill: parent

                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12

                                GlyphBadge {
                                    glyph: "存"
                                    tone: "gold"
                                }

                                Column {
                                    width: 420
                                    spacing: 3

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
                            }

                            CopyButton {
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                onClicked: page.copyDatabasePath()
                            }
                        }
                    }

                    ListRow {
                        height: 64

                        Item {
                            anchors.fill: parent

                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12

                                GlyphBadge {
                                    glyph: "模"
                                }

                                Column {
                                    width: 420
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
                            }

                            Row {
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
                        height: 64

                        Item {
                            anchors.fill: parent

                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12

                                GlyphBadge {
                                    glyph: "版"
                                    tone: "gold"
                                }

                                Column {
                                    width: 460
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
                            }

                            Row {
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

                // 隐藏入口：不显眼的小字，点开后需要输入密码
                Item {
                    width: parent.width
                    height: 46

                    Text {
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
    // 抽签控制台（高级设置）验证
    // ─────────────────────────────────────────────────────────────
    Dialog {
        id: developerDialog

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 360
        padding: 0

        background: Rectangle {
            radius: Theme.radiusDialog
            color: Theme.surface
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.38)
        }

        contentItem: Column {
            width: 360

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
                    color: Theme.ink
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.goldBright, 0.55)

                    Text {
                        anchors.centerIn: parent
                        text: "签"
                        color: Theme.goldBright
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
                    radius: 12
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
                    color: Theme.danger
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
                height: 50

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

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 360
        padding: 0

        background: Rectangle {
            radius: Theme.radiusDialog
            color: Theme.surface
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.38)
        }

        contentItem: Column {
            width: 360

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
                    color: Theme.primarySoft
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.primary, 0.25)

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
                text: "当前的名单、历史与设置会被覆盖；data.db 仅还原业务数据。"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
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
                height: 50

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
                    strong: true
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
                color: Theme.danger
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
                height: 50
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

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 360
        padding: 0

        background: Rectangle {
            radius: Theme.radiusDialog
            color: Theme.surface
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.38)
        }

        contentItem: Column {
            width: 360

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
                text: "只清除名单、历史与防连抽状态；自定义转盘与偏好设置会保留。"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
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
                height: 50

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
            color: badge.tone === "danger" ? Theme.danger
                 : badge.tone === "gold" ? Theme.textPrimary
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
        height: 64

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
        height: 66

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
                color: row.destructive ? Theme.danger : Theme.textPrimary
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
            color: row.destructive ? Theme.danger : Theme.primary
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
            radius: 10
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

    // 弹窗按钮：左右并排文字按钮（保留原有 label/strong/destructive/clicked）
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
                   ? Theme.danger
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
