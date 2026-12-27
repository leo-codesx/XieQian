pragma Singleton

import QtQuick

/*!
    撷签全局设计系统 · V1.2.8「墨玉金签」。
    墨色框架 + 温润宣纸底 + 青玉主色 + 鎏金点缀，卡片保留 iOS 式圆角与留白，
    视觉层次由深色舞台、鎏金描边与柔和光晕承担。所有页面与组件只从这里取色、
    字号、圆角与动效时长。

    约定：v1.2.7 及以前的 token 名全部保留，只更新取值；旧值在注释中留档。
*/
QtObject {
    id: theme

    // ─────────────────────────────────────────────────────────────
    // 品牌色：青玉 + 鎏金 + 朱砂
    // ─────────────────────────────────────────────────────────────
    readonly property color primary: "#1E6E63"
    readonly property color primaryEnd: "#2F917C"
    readonly property color primaryPressed: "#17584F"
    readonly property color primarySoft: "#E4F1EC"
    readonly property color primarySoftGreen: "#E9F4EA"
    readonly property color gold: "#C08F4B"
    readonly property color goldBright: "#E7BD79"
    readonly property color goldSoft: "#F8EFDD"
    readonly property color cinnabar: "#BD4736"
    readonly property color cinnabarHover: "#9F382B"
    readonly property color cinnabarSoft: "#FAEAE4"

    readonly property Gradient primaryGradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "#1E6E63" }
        GradientStop { position: 1.0; color: "#2F917C" }
    }

    readonly property Gradient primaryGradientVertical: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: "#2A8676" }
        GradientStop { position: 1.0; color: "#17584F" }
    }

    // 庆典主按钮：朱砂 → 暖金
    readonly property Gradient accentGradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "#B43E30" }
        GradientStop { position: 1.0; color: "#D08A45" }
    }

    readonly property Gradient goldGradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "#E7BD79" }
        GradientStop { position: 1.0; color: "#C08F4B" }
    }

    // 首页转盘舞台：深墨绿渐变
    readonly property Gradient heroGradient: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: "#0B211F" }
        GradientStop { position: 0.52; color: "#123A34" }
        GradientStop { position: 1.0; color: "#0D2926" }
    }

    readonly property Gradient sidebarGradient: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: "#0A211F" }
        GradientStop { position: 1.0; color: "#123A34" }
    }

    readonly property Gradient paperGradient: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: "#FFFCF5" }
        GradientStop { position: 1.0; color: "#FBF6EA" }
    }

    // ─────────────────────────────────────────────────────────────
    // 中性色
    // ─────────────────────────────────────────────────────────────
    // 页面底：温润宣纸 // v1.2.7: #F2F2F7
    readonly property color background: "#F3EEE3"
    readonly property color groupedBackground: "#F3EEE3"
    // 卡片与输入框 // v1.2.7: #FFFFFF
    readonly property color surface: "#FFFCF5"
    readonly property color surfaceAlt: "#F7F1E5"
    readonly property color surfaceMuted: "#F1EADD"
    readonly property color surfaceHover: "#FBF6EC"
    readonly property color surfacePressed: "#EEE5D4"
    readonly property color fill: "#F4EEE2"

    // 墨色框架（标题栏 / 侧栏 / 舞台）
    readonly property color ink: "#0B211F"
    readonly property color inkElevated: "#12322E"
    readonly property color inkSoft: "#1B443D"
    readonly property color inkLine: "#284C45"
    readonly property color inkLineSoft: "#1B3B36"
    readonly property color onHero: "#FFF8E8"
    readonly property color onHeroMuted: "#BFD4CC"
    readonly property color onHeroFaint: "#8FA9A0"

    // 遮罩/阴影/半透明底色与文本色分开：maskBase 用墨色，textPrimary 用柔和墨黑
    readonly property color maskBase: "#0B211F"
    readonly property color textPrimary: "#1B2A27" // v1.2.3: #000000
    readonly property color textSecondary: "#5C6B66"
    readonly property color textTertiary: "#8C9791"
    readonly property color textInverse: "#FFF9EC"

    // 极细分割线：卡片内项与项之间用它，左侧留白不顶格
    readonly property color divider: "#E9DFCD"
    readonly property color hairline: "#E9DFCD"
    readonly property color separator: "#E9DFCD"
    readonly property color border: "#E4D8C3"
    readonly property color borderStrong: "#CFC0A5"

    readonly property color success: "#2E8664"
    readonly property color warning: "#BE882E"
    readonly property color danger: "#BD4736"
    readonly property color dangerHover: "#9F382B"
    readonly property color info: "#2B6F8E"

    readonly property color successSoft: "#E6F3EC"
    readonly property color warningSoft: "#FBF2DF"
    readonly property color dangerSoft: "#FAEAE4"

    readonly property color white: "#FFFFFF"
    readonly property color black: "#000000"
    readonly property color transparent: "#00000000"
    readonly property color overlay: "#C20B1B19"
    readonly property color scrim: "#33000000"
    // 开关：开青玉、关暖灰
    readonly property color switchOn: "#228873"
    readonly property color switchOff: "#D8D1C2"

    // 大转盘扇区（墨玉 / 朱砂 / 鎏金 / 黛蓝）
    readonly property color wheelSectorA: "#1F6F65"
    readonly property color wheelSectorB: "#C44736"
    readonly property color wheelSectorC: "#D9A441"
    readonly property color wheelSectorD: "#2B6E8F"
    readonly property color wheelText: "#FFFFFF"

    // ─────────────────────────────────────────────────────────────
    // 阴影：暖调低透明度投影
    // ─────────────────────────────────────────────────────────────
    readonly property color shadowColor: "#160B211F"
    readonly property color shadowColorStrong: "#260B211F"
    readonly property int shadowRadius: 16
    readonly property int shadowSamples: 17
    readonly property int shadowOffsetY: 4
    readonly property int shadowRadiusLarge: 30
    readonly property int shadowOffsetYLarge: 10

    // ─────────────────────────────────────────────────────────────
    // 圆角
    // ─────────────────────────────────────────────────────────────
    readonly property int radiusWindow: 14 // v1.2.7: 12
    readonly property int radiusCard: 18 // v1.2.3: 18 / v1.2.7: 16
    readonly property int radiusListCard: 18
    readonly property int radiusDialog: 22 // v1.2.7: 20
    readonly property int radiusControl: 12 // v1.2.7: 10
    readonly property int radiusButton: 14
    readonly property int radiusSmall: 10 // v1.2.7: 8
    readonly property int radiusPill: 999

    // ─────────────────────────────────────────────────────────────
    // 字体与字号
    // ─────────────────────────────────────────────────────────────
    readonly property string fontFamily: "Microsoft YaHei UI"
    readonly property string fontDisplayFamily: "Microsoft YaHei UI"

    readonly property int fontLargeTitle: 30 // v1.2.3: 34 / v1.2.7: 32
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
    readonly property int sidebarWidth: 100 // v1.2.7: 96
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
    // 动效
    // ─────────────────────────────────────────────────────────────
    readonly property int durationFast: 140
    readonly property int durationNormal: 220
    readonly property int durationSlow: 360

    readonly property int easingOutCubic: Easing.OutCubic
    readonly property int easingInOutCubic: Easing.InOutCubic
    readonly property int easingOutBack: Easing.OutBack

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
