import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import ".."
import "../components"

/*!
    关于页 · V1.3.0「iOS 现代艺术 / Liquid Glass」。
    - 左栏固定宽 280 品牌卡：浅玉白玻璃质感 + 印章 Logo + 版本 + 签名 + 金线装饰
    - 右栏 Flickable 内容列：顶部信息卡（GridLayout 2–3 列元数据）、作者资料、简介、
      设计语言与 V1.3.0 版本亮点
    - 卡片高度全部由内容 implicitHeight 推导，不依赖父子宽高互相绑定，避免溢出与裁切；
      在 1000×680 / 1200×800 / 1500×900 三档窗口下均无重叠与裁切
*/
Item {
    id: page

    anchors.fill: parent

    // 左栏品牌面板固定宽 280；右栏 Flickable 自适应剩余宽度（1000×680 下仍留有 534px）
    readonly property int brandWidth: 280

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
                title: "关于"
                subtitle: "一款为课堂而生的抽签工具"
            }
        }

        RowLayout {
            id: columns
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: 22

            // ── 左栏：品牌卡（固定宽、满高、内容居中） ──
            Item {
                id: brandPanel
                Layout.preferredWidth: page.brandWidth
                Layout.minimumWidth: 280
                Layout.maximumWidth: 280
                Layout.fillHeight: true

                // 双层柔影：静态圆角矩形叠出悬浮感
                Rectangle {
                    anchors.fill: brandBody
                    anchors.topMargin: 4
                    anchors.bottomMargin: -10
                    anchors.leftMargin: -3
                    anchors.rightMargin: -3
                    radius: brandBody.radius + 4
                    color: Theme.withAlpha(Theme.black, 0.055)
                    z: -2
                }

                Rectangle {
                    anchors.fill: brandBody
                    anchors.topMargin: 6
                    anchors.bottomMargin: -5
                    anchors.leftMargin: -1
                    anchors.rightMargin: -1
                    radius: brandBody.radius + 1
                    color: Theme.withAlpha(Theme.black, 0.06)
                    z: -1
                }

                Rectangle {
                    id: brandBody
                    anchors.fill: parent
                    radius: 24
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: Theme.surface }
                        GradientStop { position: 0.58; color: Theme.mix(Theme.surface, Theme.primarySoft, 0.55) }
                        GradientStop { position: 1.0; color: Theme.mix(Theme.surface, Theme.primarySoft, 0.95) }
                    }
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.primary, 0.16)
                    clip: true

                    // 顶部高光与左侧高光（玻璃厚度）
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 18
                        anchors.rightMargin: 18
                        height: 1
                        color: Theme.withAlpha(Theme.white, 0.9)
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.topMargin: 24
                        width: 1
                        height: 120
                        gradient: Gradient {
                            orientation: Gradient.Vertical
                            GradientStop { position: 0.0; color: Theme.withAlpha(Theme.white, 0.85) }
                            GradientStop { position: 1.0; color: Theme.withAlpha(Theme.white, 0.0) }
                        }
                    }

                    Canvas {
                        id: brandDecor
                        anchors.fill: parent
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        Component.onCompleted: requestPaint()

                        onPaint: {
                            if (width <= 0 || height <= 0)
                                return
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)

                            // 右上同心金线
                            ctx.save()
                            ctx.translate(width - 18, 8)
                            for (var ring = 0; ring < 4; ++ring) {
                                ctx.beginPath()
                                ctx.arc(0, 0, 92 + ring * 36, 0, Math.PI * 2)
                                ctx.lineWidth = ring === 0 ? 1.2 : 1
                                ctx.strokeStyle = ring === 0 ? "rgba(184,148,63,0.28)"
                                                             : "rgba(184,148,63,0.10)"
                                ctx.stroke()
                            }
                            ctx.restore()

                            // 左下青玉弧
                            ctx.save()
                            ctx.translate(0, height)
                            for (var arc = 0; arc < 3; ++arc) {
                                ctx.beginPath()
                                ctx.arc(0, 0, 112 + arc * 44, Math.PI * 1.15, Math.PI * 1.75)
                                ctx.lineWidth = 1
                                ctx.strokeStyle = "rgba(45,125,110,0.16)"
                                ctx.stroke()
                            }
                            ctx.restore()

                            // 淡金「签」字水印
                            ctx.save()
                            ctx.globalAlpha = 0.10
                            ctx.fillStyle = "rgba(184,148,63,1)"
                            ctx.font = "bold " + Math.round(Math.min(width, height) * 0.56)
                                       + "px 'Microsoft YaHei UI'"
                            ctx.textAlign = "right"
                            ctx.textBaseline = "bottom"
                            ctx.fillText("签", width - 16, height - 14)
                            ctx.restore()
                        }
                    }

                    // 顶部金线
                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 16
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 40
                        height: 2
                        radius: 1
                        gradient: Theme.goldGradient
                        opacity: 0.95
                    }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 36
                        spacing: 0

                        Item {
                            width: parent.width
                            height: 122

                            // 图标背后的青玉柔光
                            Rectangle {
                                anchors.centerIn: parent
                                width: 124
                                height: 124
                                radius: 62
                                color: Theme.withAlpha(Theme.primary, 0.08)
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 116
                                height: 116
                                radius: 34
                                color: Theme.transparent
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.gold, 0.55)
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 100
                                height: 100
                                radius: 28
                                color: Theme.surface
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.gold, 0.55)

                                // 图标底部柔影
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.topMargin: 4
                                    anchors.bottomMargin: -4
                                    anchors.leftMargin: 2
                                    anchors.rightMargin: 2
                                    radius: parent.radius
                                    color: Theme.withAlpha(Theme.ink, 0.08)
                                    z: -1
                                }

                                Image {
                                    anchors.centerIn: parent
                                    width: 84
                                    height: 84
                                    source: "qrc:/ui/assets/app-icon-512.png"
                                    sourceSize.width: 512
                                    sourceSize.height: 512
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: true
                                }
                            }
                        }

                        Item { width: 1; height: 10 }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "撷签"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 31
                            font.weight: Font.Bold
                            font.letterSpacing: 6
                        }

                        Item { width: 1; height: 3 }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "XIE QIAN"
                            color: Theme.goldText
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            font.letterSpacing: 5
                        }

                        Item { width: 1; height: 14 }

                        Item {
                            width: parent.width
                            height: 8

                            Rectangle {
                                anchors.centerIn: parent
                                width: 52
                                height: 2
                                radius: 1
                                gradient: Theme.goldGradient
                            }
                        }

                        Item { width: 1; height: 14 }

                        Rectangle {
                            x: (parent.width - width) / 2
                            height: 28
                            width: versionLabel.implicitWidth + 30
                            radius: 14
                            color: Theme.surface
                            border.width: 1
                            border.color: Theme.withAlpha(Theme.gold, 0.55)

                            Text {
                                id: versionLabel
                                anchors.centerIn: parent
                                text: "v" + Qt.application.version + " · iOS 现代艺术"
                                color: Theme.goldText
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontMicro
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.8
                            }
                        }

                        Item { width: 1; height: 18 }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "让每一次选择，都值得期待"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            font.letterSpacing: 0.6
                        }

                        Item { width: 1; height: 18 }

                        Row {
                            x: (parent.width - width) / 2
                            spacing: 8

                            Rectangle {
                                height: 24
                                radius: 12
                                color: Theme.primarySoft
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.primary, 0.18)
                                width: offlineLabel.implicitWidth + 20

                                Text {
                                    id: offlineLabel
                                    anchors.centerIn: parent
                                    text: "离线可用"
                                    color: Theme.primary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }

                            Rectangle {
                                height: 24
                                radius: 12
                                color: Theme.goldSoft
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.gold, 0.28)
                                width: localLabel.implicitWidth + 20

                                Text {
                                    id: localLabel
                                    anchors.centerIn: parent
                                    text: "本地存储"
                                    color: Theme.goldText
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }

                    // 底部金线收尾
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 16
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 24
                        height: 2
                        radius: 1
                        gradient: Theme.goldGradient
                        opacity: 0.8
                    }
                }
            }

            // ── 右栏：可滚动内容列，宽度随 RowLayout 自适应 ──
            Flickable {
                id: infoFlick

                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: infoColumn.implicitHeight + 10
                boundsBehavior: Flickable.StopAtBounds
                flickDeceleration: 2600

                ScrollBar.vertical: AppScrollBar {
                    policy: ScrollBar.AsNeeded
                }

                Column {
                    id: infoColumn
                    width: infoFlick.width
                    spacing: 0

                    // ── 顶部信息卡（玻璃卡） ──
                    GlassPanel {
                        width: parent.width
                        padding: 20
                        spacing: 14

                        RowLayout {
                            width: parent.width
                            spacing: 14

                            Rectangle {
                                Layout.preferredWidth: 72
                                Layout.preferredHeight: 72
                                radius: 20
                                color: Theme.surfaceAlt
                                border.width: 1
                                border.color: Theme.withAlpha(Theme.gold, 0.35)

                                Image {
                                    anchors.centerIn: parent
                                    width: 60
                                    height: 60
                                    source: "qrc:/ui/assets/app-icon-512.png"
                                    sourceSize.width: 512
                                    sourceSize.height: 512
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: true
                                }
                            }

                            Column {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 5

                                RowLayout {
                                    width: parent.width
                                    spacing: 8

                                    Text {
                                        text: "撷签"
                                        color: Theme.textPrimary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 23
                                        font.weight: Font.Bold
                                    }

                                    Rectangle {
                                        Layout.preferredHeight: 22
                                        Layout.preferredWidth: versionChipLabel.implicitWidth + 18
                                        radius: 11
                                        color: Theme.goldSoft
                                        border.width: 1
                                        border.color: Theme.withAlpha(Theme.gold, 0.35)

                                        Text {
                                            id: versionChipLabel
                                            anchors.centerIn: parent
                                            text: "v" + Qt.application.version
                                            color: Theme.goldText
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontMicro
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }

                                Text {
                                    width: parent.width
                                    text: "课堂抽签 · 名单权重 · 自定义转盘 · 原神祈愿"
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }

                                Row {
                                    spacing: 6

                                    TagPill {
                                        label: "离线可用"
                                    }

                                    TagPill {
                                        label: "本地数据"
                                        bg: Theme.goldSoft
                                        fg: Theme.goldText
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Theme.divider
                        }

                        GridLayout {
                            width: parent.width
                            columns: 3
                            columnSpacing: 12
                            rowSpacing: 12

                            MetaCell {
                                label: "版本"
                                value: "v" + Qt.application.version
                            }

                            MetaCell {
                                label: "类型"
                                value: "教学工具"
                            }

                            MetaCell {
                                label: "语言"
                                value: "简体中文"
                            }

                            MetaCell {
                                label: "Qt"
                                value: (typeof backendBridge !== "undefined" && backendBridge)
                                       ? backendBridge.qtVersion() : "—"
                            }

                            MetaCell {
                                label: "存储格式"
                                value: {
                                    if (typeof backendBridge === "undefined" || !backendBridge)
                                        return "—"
                                    return backendBridge.schemaVersion() > 0
                                            ? "Schema v" + backendBridge.schemaVersion()
                                            : "未就绪"
                                }
                            }

                            MetaCell {
                                label: "构建"
                                value: (typeof backendBridge !== "undefined" && backendBridge)
                                       ? backendBridge.buildTimestamp() : "—"
                            }
                        }
                    }

                    // ── 作者与资料 ──
                    Item { width: 1; height: 20 }

                    SectionLabel {
                        label: "作者与资料"
                    }

                    Item { width: 1; height: 8 }

                    GlassPanel {
                        width: parent.width
                        padding: 0

                        Column {
                            width: parent.width

                            DetailRow {
                                title: "作者"
                                value: "汐辞梦"
                            }

                            Sep {}

                            DetailRow {
                                title: "QQ"
                                value: "2995723028"
                            }

                            Sep {}

                            DetailRow {
                                title: "语录"
                                value: "「远潮藏诗，魅影托梦」"
                            }

                            Sep {}

                            DetailRow {
                                title: "许可"
                                value: "MIT License · 2026"
                            }
                        }
                    }

                    // ── 简介 ──
                    Item { width: 1; height: 20 }

                    SectionLabel {
                        label: "简介"
                    }

                    Item { width: 1; height: 8 }

                    GlassPanel {
                        width: parent.width
                        padding: 20
                        spacing: 9

                        Text {
                            width: parent.width
                            text: "撷签把「点谁」这件事做得更轻：转盘先定答案再旋转，名单支持静态权重微调与防连抽，自定义转盘随手可建；新增原神风格「祈愿」模式，保底、软保底与捕获明光全部在本机计算。"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            wrapMode: Text.WordWrap
                            lineHeight: 1.55
                        }

                        Text {
                            width: parent.width
                            text: "计算器、函数图像与倒计时也都在同一扇窗里；名单、历史、祈愿记录与设置全部保存在本机，离线也能安心使用。"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            wrapMode: Text.WordWrap
                            lineHeight: 1.55
                        }

                        Row {
                            spacing: 8

                            Rectangle {
                                width: 14
                                height: 1
                                color: Theme.gold
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Text {
                                text: "愿每一次选择，都少一点犹豫。"
                                color: Theme.primary
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                        }
                    }

                    // ── 设计语言 ──
                    Item { width: 1; height: 20 }

                    SectionLabel {
                        label: "设计语言"
                    }

                    Item { width: 1; height: 8 }

                    GlassPanel {
                        width: parent.width
                        padding: 20
                        spacing: 12

                        Text {
                            width: parent.width
                            text: "「iOS 现代艺术 · Liquid Glass」——浅色画布为底，青玉与鎏金为强调，玻璃浮层轻轻托起内容；物理弹簧让每一次操作都有落定感。"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                            lineHeight: 1.5
                        }

                        GridLayout {
                            width: parent.width
                            columns: 4
                            columnSpacing: 10

                            SwatchCell {
                                Layout.fillWidth: true
                                swatch: Theme.primary
                                name: "青玉"
                                role: "主色"
                            }

                            SwatchCell {
                                Layout.fillWidth: true
                                swatch: Theme.gold
                                name: "鎏金"
                                role: "点缀"
                            }

                            SwatchCell {
                                Layout.fillWidth: true
                                swatch: Theme.cinnabar
                                name: "朱砂"
                                role: "强调"
                            }

                            SwatchCell {
                                Layout.fillWidth: true
                                swatch: Theme.canvas
                                name: "暖白"
                                role: "底色"
                            }
                        }
                    }

                    // ── 版本亮点 ──
                    Item { width: 1; height: 20 }

                    SectionLabel {
                        label: "V1.3.0 版本亮点"
                    }

                    Item { width: 1; height: 8 }

                    GlassPanel {
                        width: parent.width
                        padding: 0

                        Column {
                            id: highlightColumn
                            width: parent.width
                            spacing: 0

                            Repeater {
                                model: [
                                    { "number": "01", "title": "原神祈愿", "desc": "独立祈愿模式：保底、软保底、捕获明光与十连完整演出" },
                                    { "number": "02", "title": "弹簧动效", "desc": "物理弹簧驱动按钮、开关、分段与列表交互，可中断并保留动量" },
                                    { "number": "03", "title": "Liquid Glass", "desc": "浅色画布 + 悬浮玻璃层，青玉与鎏金的全新 iOS 观感" },
                                    { "number": "04", "title": "流畅性优化", "desc": "动态列表缓存、历史异步加载、WAL 分级检查点与内存降级" },
                                    { "number": "05", "title": "本地存储", "desc": "SQLite Schema v4 与 JSON 备份，名单、历史、祈愿状态留在本机" }
                                ]

                                delegate: Item {
                                    width: highlightColumn.width
                                    height: 54

                                    Text {
                                        x: 0
                                        y: 5
                                        text: modelData.number
                                        color: Theme.goldText
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1
                                    }

                                    Column {
                                        x: 34
                                        y: 5
                                        width: parent.width - 34
                                        spacing: 2

                                        Text {
                                            width: parent.width
                                            text: modelData.title
                                            color: Theme.textPrimary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontBody
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            width: parent.width
                                            text: modelData.desc
                                            color: Theme.textSecondary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            elide: Text.ElideRight
                                        }
                                    }

                                    Rectangle {
                                        y: parent.height - 1
                                        x: Theme.cardPadding
                                        width: parent.width - Theme.cardPadding
                                        height: 1
                                        color: index < 4 ? Theme.divider : Theme.transparent
                                    }
                                }
                            }
                        }
                    }

                    Item { width: 1; height: 18 }
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 资料行：单行右对齐、左标签固定 58 宽，避免多行错位
    // ─────────────────────────────────────────────────────────────
    component DetailRow: Item {
        id: row

        property string title: ""
        property string value: ""

        width: parent ? parent.width : 0
        implicitHeight: Math.max(48, valueText.implicitHeight + 26)
        height: implicitHeight

        Text {
            x: Theme.cardPadding
            y: (row.height - height) / 2
            text: row.title
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
        }

        Text {
            id: valueText

            x: Theme.cardPadding + 58
            width: Math.max(0, row.width - x - Theme.cardPadding)
            y: (row.height - height) / 2
            text: row.value
            horizontalAlignment: Text.AlignRight
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            lineHeight: 1.35
        }
    }

    // 卡片内极细分割线
    component Sep: Item {
        width: parent ? parent.width : 0
        height: 1

        Rectangle {
            x: Theme.cardPadding
            width: parent.width - Theme.cardPadding
            height: 1
            color: Theme.separator
        }
    }

    // 小节标题：金色短竖线 + 小号标签
    component SectionLabel: Item {
        property string label: ""

        width: parent ? parent.width : 0
        height: 22

        Rectangle {
            x: 2
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: 12
            radius: 1.5
            color: Theme.gold
        }

        Text {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            text: label
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.weight: Font.DemiBold
            font.letterSpacing: 0.6
        }
    }

    // 小胶囊标签
    component TagPill: Rectangle {
        id: pill

        property string label: ""
        property color bg: Theme.primarySoft
        property color fg: Theme.primary

        height: 22
        width: pillLabel.implicitWidth + 18
        radius: 11
        color: bg
        border.width: 1
        border.color: Theme.withAlpha(fg, 0.18)

        Text {
            id: pillLabel
            anchors.centerIn: parent
            text: pill.label
            color: pill.fg
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontMicro
            font.weight: Font.DemiBold
        }
    }

    // 信息卡里的元数据单元：根节点给固定隐式宽高，子项用 anchors 撑满，
    // 避免「子项 width 绑定 parent.width」在 GridLayout 里形成零宽列
    component MetaCell: Item {
        id: cell

        property string label: ""
        property string value: ""

        Layout.fillWidth: true
        Layout.preferredHeight: 34
        implicitWidth: 110

        Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            text: cell.label
            color: Theme.textTertiary
            font.family: Theme.fontFamily
            font.pixelSize: 10
            elide: Text.ElideRight
        }

        Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            text: cell.value
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
    }

    // 设计语言色卡
    component SwatchCell: Item {
        id: cell

        property color swatch: Theme.primary
        property string name: ""
        property string role: ""

        implicitWidth: 96
        height: 42

        RowLayout {
            anchors.fill: parent
            spacing: 8

            Rectangle {
                Layout.preferredWidth: 30
                Layout.preferredHeight: 30
                Layout.alignment: Qt.AlignVCenter
                radius: 10
                color: cell.swatch
                border.width: 1
                border.color: Theme.withAlpha(Theme.ink, 0.14)
            }

            Column {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 1

                Text {
                    width: parent.width
                    text: cell.name
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontCaption
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: cell.role
                    color: Theme.textTertiary
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                }
            }
        }
    }
}
