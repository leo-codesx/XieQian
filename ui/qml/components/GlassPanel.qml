import QtQuick

import ".."

/*!
    悬浮玻璃面板 · V1.3.0（浅色 iOS · Liquid Glass）。
    - 半透明白/暖白材质 + 顶部/左侧高光 + 1px glassBorder + 分层柔和投影；
    - 只用静态圆角矩形叠出柔影，不启用 MultiEffect / 模糊，不对动画中的 source 做逐帧模糊；
    - 只用于导航栏、侧栏、弹窗、结果卡、祈愿控制条等"悬浮层"；列表/长文本内容请用实色卡片。

    内容布局（default 属性进入自动布局 Column，撑开 implicitHeight）：
        GlassPanel {
            width: parent.width
            padding: 18
            spacing: 8
            Text { text: "..." }
            ListRow { ... }
        }

    需要绝对定位（anchors.fill / 叠层装饰）时用 overlayData 或 backgroundData：
        GlassPanel {
            anchors.fill: parent
            overlayData: Item { anchors.fill: parent; ... }
        }

    注意：width 默认 implicitWidth（按内容），卡片/弹窗请显式给 width；
          若内容项写 width: parent.width，也请显式给 GlassPanel 宽度，避免隐式宽度回环。
*/
Item {
    id: root

    // 圆角与材质
    property int radius: Theme.radiusCard
    property bool strong: false
    property color tint: strong ? Theme.glassTintStrong : Theme.glassTint
    // 作为可交互表面（悬停提亮 + 青玉描边）时置 true；不拦截鼠标事件
    property bool interactive: false
    // 投影开关与强度（0 关闭，1 默认）
    property bool shadowEnabled: true
    property real shadowStrength: 1.0
    // 顶部玻璃高光（极少数纯色场景可关）
    property bool gloss: true

    // 内容内边距与列间距
    property int padding: 0
    property alias spacing: contentColumn.spacing

    // 内容区：默认进入自动布局 Column；overlayData 为铺满的叠加层；backgroundData 为内容下方装饰层
    property alias contentItem: contentColumn
    default property alias contentData: contentColumn.data
    property alias overlayData: overlayHost.data
    property alias backgroundData: backgroundHost.data

    readonly property bool hovered: hoverHandler.hovered

    width: implicitWidth
    height: implicitHeight
    implicitWidth: contentColumn.implicitWidth + padding * 2
    implicitHeight: contentColumn.implicitHeight + padding * 2

    HoverHandler {
        id: hoverHandler
        enabled: root.interactive
    }

    // ── 分层柔和投影：静态圆角矩形叠出扩散，零 shader、零模糊 ──
    Rectangle {
        visible: root.shadowEnabled
        anchors.fill: parent
        anchors.topMargin: -2
        anchors.bottomMargin: -16
        anchors.leftMargin: -9
        anchors.rightMargin: -9
        radius: root.radius + 9
        color: Theme.withAlpha(Theme.black, 0.045 * root.shadowStrength)
        z: -3
    }

    Rectangle {
        visible: root.shadowEnabled
        anchors.fill: parent
        anchors.topMargin: 2
        anchors.bottomMargin: -11
        anchors.leftMargin: -5
        anchors.rightMargin: -5
        radius: root.radius + 5
        color: Theme.withAlpha(Theme.black, 0.055 * root.shadowStrength)
        z: -2
    }

    Rectangle {
        visible: root.shadowEnabled
        anchors.fill: parent
        anchors.topMargin: 5
        anchors.bottomMargin: -7
        anchors.leftMargin: -2
        anchors.rightMargin: -2
        radius: root.radius + 2
        color: Theme.withAlpha(Theme.black, 0.065 * root.shadowStrength)
        z: -1
    }

    // ── 玻璃主体：半透明暖白 + 1px 细边 ──
    Rectangle {
        id: body

        anchors.fill: parent
        radius: root.radius
        color: root.tint
        border.width: 1
        border.color: root.interactive && root.hovered
                      ? Theme.withAlpha(Theme.primary, 0.30)
                      : Theme.glassBorder

        Behavior on border.color {
            ColorAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }
    }

    // 顶部受光 + 底部微暗：让半透明白有"玻璃厚度"
    Rectangle {
        anchors.fill: body
        radius: body.radius
        visible: root.gloss
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.40) }
            GradientStop { position: 0.34; color: Qt.rgba(1, 1, 1, 0.07) }
            GradientStop { position: 0.62; color: Qt.rgba(1, 1, 1, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(20, 26, 24, 0.05) }
        }
    }

    // 顶部 1px 高光边（左右内收，避免圆角处生硬）
    Rectangle {
        visible: root.gloss
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.radius * 0.72
        anchors.rightMargin: root.radius * 0.72
        height: 1
        color: Theme.glassHighlight
    }

    // 左侧高光：从左上向下淡出
    Rectangle {
        visible: root.gloss
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.topMargin: root.radius * 0.85
        width: 1
        height: Math.max(0, Math.min(root.height * 0.38, 140))
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Theme.withAlpha(Theme.white, 0.62) }
            GradientStop { position: 1.0; color: Theme.withAlpha(Theme.white, 0.0) }
        }
    }

    // 交互悬停提亮
    Rectangle {
        anchors.fill: body
        radius: body.radius
        color: Theme.white
        opacity: root.interactive && root.hovered ? 0.22 : 0.0

        Behavior on opacity {
            OpacityAnimator {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }
    }

    // 内容下方装饰层（铺满，可放光晕/纹样；不参与自动布局）
    Item {
        id: backgroundHost
        anchors.fill: parent
        z: 2
    }

    // 默认内容列：自动高度
    Column {
        id: contentColumn

        x: root.padding
        y: root.padding
        z: 3
        width: Math.max(0, root.width - root.padding * 2)
    }

    // 内容上方叠加层（铺满，绝对定位/浮动控件用）
    Item {
        id: overlayHost
        anchors.fill: parent
        z: 4
    }
}
