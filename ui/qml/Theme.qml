pragma Singleton

import QtQuick

/*!
    撷签全局设计系统 · V1.3.0「iOS 现代艺术 · Liquid Glass」。
    浅色画布 + 悬浮玻璃层 + 保留青玉/鎏金品牌色；深色品牌 token（ink / heroGradient /
    onHero 等）继续服务于转盘舞台、祈愿舞台、启动页与结果卡等内容层。
    物理弹簧预设（response / dampingFraction）与 iOS 材质令牌集中在下方，
    页面与组件只引 token，不硬编码颜色与曲线。

    约定：v1.2.8 及以前的 token 名全部保留，只更新取值；新增 token 只增不改。
*/
QtObject {
    id: theme

    // ─────────────────────────────────────────────────────────────
    // 品牌色：青玉 + 鎏金 + 朱砂（降低饱和度以适配浅色画布）
    // ─────────────────────────────────────────────────────────────
    readonly property color primary: "#2D7D6E"
    readonly property color primaryEnd: "#3C9A88"
    readonly property color primaryPressed: "#236458"
    readonly property color primarySoft: "#E4F2EE"
    readonly property color primarySoftGreen: "#EAF5EC"
    readonly property color gold: "#B8943F"
    readonly property color goldBright: "#D8B26A"
    readonly property color goldSoft: "#F8F0DE"
    // 浅色底上的金色小字需压暗一档才够对比度（eyebrow / 版本号 / 小标）
    readonly property color goldText: "#8A6A24"
    readonly property color cinnabar: "#C0503C"
    readonly property color cinnabarHover: "#A53E2D"
    readonly property color cinnabarSoft: "#FBEDE7"

    // iOS 语义别名：品牌强调色只做强调，不铺满阅读区
    readonly property color accentJade: "#2D7D6E"
    readonly property color accentGold: "#B8943F"

    readonly property Gradient primaryGradient: Gradient {
        orientation: Gradient.Horizontal
        // 比 primary 压暗半档，保证 15px 加粗白字对比度 ≥ 4.5
        GradientStop { position: 0.0; color: "#267064" }
        GradientStop { position: 1.0; color: "#2C8073" }
    }

    readonly property Gradient primaryGradientVertical: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: "#2C8073" }
        GradientStop { position: 1.0; color: "#1F5C51" }
    }

    // 庆典主按钮：朱砂 → 暖金
    readonly property Gradient accentGradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "#C0503C" }
        GradientStop { position: 1.0; color: "#C98E4A" }
    }

    readonly property Gradient goldGradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "#E2BC78" }
        GradientStop { position: 1.0; color: "#B8943F" }
    }

    // 首页 / 祈愿深色内容舞台：墨绿玉石渐变（内容层，不做玻璃模糊）
    readonly property Gradient heroGradient: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: "#0E2A26" }
        GradientStop { position: 0.48; color: "#164840" }
        GradientStop { position: 1.0; color: "#0F302C" }
    }

    // 侧栏保留 token：V1.3.0 主壳改浅色玻璃，旧页面/回退仍可使用
    readonly property Gradient sidebarGradient: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: "#FBFAF7" }
        GradientStop { position: 1.0; color: "#EEF4F1" }
    }

    readonly property Gradient paperGradient: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: "#FFFFFF" }
        GradientStop { position: 1.0; color: "#FBFAF8" }
    }

    // ─────────────────────────────────────────────────────────────
    // 中性色：iOS 风格浅色画布
    // ─────────────────────────────────────────────────────────────
    readonly property color canvas: "#F5F3EF"
    readonly property color canvasElevated: "#FBFAF8"

    // 页面底 // v1.2.8: #F3EEE3
    readonly property color background: "#F5F3EF"
    readonly property color groupedBackground: "#F5F3EF"
    // 卡片与输入框 // v1.2.8: #FFFCF5
    readonly property color surface: "#FFFFFF"
    readonly property color surfaceAlt: "#FAF8F4"
    readonly property color surfaceMuted: "#F1EEE7"
    readonly property color surfaceHover: "#F7F4ED"
    readonly property color surfacePressed: "#EDE8DE"
    readonly property color fill: "#F2EEE6"

    // 墨色框架（标题栏 / 侧栏 / 舞台 / 深色内容层）
    readonly property color ink: "#0E2A26"
    readonly property color inkElevated: "#12322E"
    readonly property color inkSoft: "#1B443D"
    readonly property color inkLine: "#284C45"
    readonly property color inkLineSoft: "#1B3B36"
    readonly property color onHero: "#FFF9EC"
    readonly property color onHeroMuted: "#C7DAD4"
    readonly property color onHeroFaint: "#93AEA6"

    // 遮罩/阴影/半透明底色与文本色分开：maskBase 用墨色，textPrimary 用柔和墨黑
    readonly property color maskBase: "#0E2A26"
    readonly property color textPrimary: "#1C1C1E"
    readonly property color textSecondary: "#6E6E73"
    readonly property color textTertiary: "#8E8E93"
    readonly property color textInverse: "#FFF9EC"

    // 极细分割线：卡片内项与项之间用它，左侧留白不顶格
    readonly property color divider: "#E8E3DA"
    readonly property color hairline: "#E8E3DA"
    readonly property color separator: "#E8E3DA"
    readonly property color border: "#E2DDD4"
    readonly property color borderStrong: "#CFC9BD"

    readonly property color success: "#2E8664"
    readonly property color warning: "#BE882E"
    readonly property color danger: "#C0503C"
    readonly property color dangerHover: "#A53E2D"
    readonly property color info: "#2B6F8E"

    readonly property color successSoft: "#E7F4ED"
    readonly property color warningSoft: "#FBF3E1"
    readonly property color dangerSoft: "#FBEDE7"

    readonly property color white: "#FFFFFF"
    readonly property color black: "#000000"
    readonly property color transparent: "#00000000"
    readonly property color overlay: "#B80E2A26"
    readonly property color scrim: "#33000000"
    // 开关：开青玉、关暖灰
    readonly property color switchOn: "#2F8F7C"
    readonly property color switchOff: "#D9D4C9"

    // 大转盘扇区（墨玉 / 朱砂 / 鎏金 / 黛蓝）
    readonly property color wheelSectorA: "#278675"
    readonly property color wheelSectorB: "#C95743"
    readonly property color wheelSectorC: "#D9A441"
    readonly property color wheelSectorD: "#3B7B9E"
    readonly property color wheelText: "#FFFFFF"

    // ─────────────────────────────────────────────────────────────
    // 悬浮玻璃材质（导航栏 / 侧栏 / 弹窗 / 浮动控件）
    // 内容层不使用玻璃；转盘、祈愿舞台、结果卡保持实色内容层。
    // ─────────────────────────────────────────────────────────────
    readonly property color glassTint: Qt.rgba(1, 1, 1, 0.72)
    readonly property color glassTintStrong: Qt.rgba(1, 1, 1, 0.86)
    readonly property color glassTintSoft: Qt.rgba(1, 1, 1, 0.54)
    readonly property color glassBorder: Qt.rgba(0, 0, 0, 0.08)
    readonly property color glassHighlight: Qt.rgba(1, 1, 1, 0.55)

    // ─────────────────────────────────────────────────────────────
    // 阴影：暖调低透明度柔影 + 玻璃投影
    // ─────────────────────────────────────────────────────────────
    readonly property color shadowColor: "#140E2A26"
    readonly property color shadowColorStrong: "#240E2A26"
    readonly property color shadowSoft: "#1A000000"
    readonly property color shadowAmbient: "#0F000000"
    readonly property color glassShadow: "#1F000000"
    readonly property int shadowRadius: 16
    readonly property int shadowSamples: 17
    readonly property int shadowOffsetY: 6
    readonly property int shadowRadiusLarge: 30
    readonly property int shadowOffsetYLarge: 12

    // ─────────────────────────────────────────────────────────────
    // 圆角：连续曲率观感；统一由 cornerRadius 统筹
    // ─────────────────────────────────────────────────────────────
    readonly property int cornerRadius: 20
    readonly property int radiusWindow: 16
    readonly property int radiusCard: 20
    readonly property int radiusListCard: 20
    readonly property int radiusDialog: 26
    readonly property int radiusControl: 14
    readonly property int radiusButton: 16
    readonly property int radiusSmall: 12
    readonly property int radiusPill: 999

    // ─────────────────────────────────────────────────────────────
    // 字体与字号
    // ─────────────────────────────────────────────────────────────
    readonly property string fontFamily: "Microsoft YaHei UI"
    readonly property string fontDisplayFamily: "Microsoft YaHei UI"

    readonly property int fontLargeTitle: 30
    readonly property int fontDisplay: 32
    readonly property int fontH0: 24
    readonly property int fontH1: 20
    readonly property int fontH2: 16
    readonly property int fontBody: 14
    readonly property int fontCaption: 12
    readonly property int fontMicro: 11

    readonly property int weightRegular: Font.Normal
    readonly property int weightMedium: Font.Medium
    readonly property int weightDemiBold: Font.DemiBold
    readonly property int weightBold: Font.Bold

    // ─────────────────────────────────────────────────────────────
    // 布局
    // ─────────────────────────────────────────────────────────────
    readonly property int titleBarHeight: 60
    readonly property int sidebarWidth: 100
    readonly property int pagePadding: 32
    readonly property int rowHeight: 60
    readonly property int buttonHeight: 48
    readonly property int cardPadding: 18
    readonly property int separatorInset: 18

    readonly property int space1: 4
    readonly property int space2: 8
    readonly property int space3: 12
    readonly property int space4: 16
    readonly property int space5: 24
    readonly property int space6: 32

    // ─────────────────────────────────────────────────────────────
    // 动效：时长/曲线保留兼容；交互动效优先使用弹簧预设
    // ─────────────────────────────────────────────────────────────
    readonly property int durationFast: 150
    readonly property int durationNormal: 240
    readonly property int durationSlow: 380

    readonly property int easingOutCubic: Easing.OutCubic
    readonly property int easingInOutCubic: Easing.InOutCubic
    readonly property int easingOutBack: Easing.OutBack

    // iOS 17+ 弹簧预设（SwiftUI response / dampingFraction 语义）
    readonly property real springResponseDefault: 0.35
    readonly property real springDampingDefault: 0.90
    readonly property real springResponseButton: 0.25
    readonly property real springDampingButton: 0.95
    readonly property real springResponseDialog: 0.34
    readonly property real springDampingDialog: 1.0
    readonly property real springResponseDrawer: 0.35
    readonly property real springDampingDrawer: 0.80
    readonly property real springResponseCelebrate: 0.50
    readonly property real springDampingCelebrate: 0.70
    readonly property real springResponseList: 0.35
    readonly property real springDampingList: 0.85
    readonly property real springResponseWheel: 0.68
    readonly property real springDampingWheel: 0.90

    // ─────────────────────────────────────────────────────────────
    // 工具函数
    // ─────────────────────────────────────────────────────────────
    function withAlpha(sourceColor, alphaValue) {
        return Qt.rgba(sourceColor.r, sourceColor.g, sourceColor.b, alphaValue)
    }

    function mix(firstColor, secondColor, ratio) {
        var t = Math.max(0, Math.min(1, ratio))
        return Qt.rgba(
            firstColor.r + (secondColor.r - firstColor.r) * t,
            firstColor.g + (secondColor.g - firstColor.g) * t,
            firstColor.b + (secondColor.b - firstColor.b) * t,
            1.0
        )
    }
}
