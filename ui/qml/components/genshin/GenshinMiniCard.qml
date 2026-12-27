import QtQuick

import "GenshinStyle.js" as GX

/*!
    十连小卡 · V1.3.0。
    - 复用 GenshinCardFace（compact）绘制正面；
    - appear 0→1 控制 opacity 与 scale 0.92→1.0（stagger 由 TenGrid 用时间轴计算）；
    - 最高稀有度那张带一圈稀有度光环（isTop），其余保持克制；
    - 外发光用轻量 Canvas 径向渐变静态绘制，不依赖 MultiEffect。
*/
Item {
    id: root

    property var item: ({})
    property real appear: 1
    property bool isTop: false

    readonly property int rarity: GX.rarityOf(item)
    readonly property bool radiance: GX.isRadianceItem(item)
    readonly property var info: GX.rarityInfo(rarity, radiance)

    onRarityChanged: glow.requestPaint()
    onRadianceChanged: glow.requestPaint()
    onIsTopChanged: glow.requestPaint()

    Canvas {
        id: glow

        anchors.fill: parent
        anchors.margins: -22
        antialiasing: true

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            var w = width
            var h = height
            if (w <= 0 || h <= 0)
                return
            ctx.setTransform(1, 0, 0, 1, 0, 0)
            ctx.clearRect(0, 0, w, h)
            var cx = w / 2
            var cy = h / 2
            var R = Math.max(w, h) * 0.56
            var a = root.isTop ? 0.62 : 0.34
            var g = ctx.createRadialGradient(cx, cy, R * 0.24, cx, cy, R)
            g.addColorStop(0.0, GX.rgba(root.info.base, a * 0.72))
            g.addColorStop(0.42, GX.rgba(root.info.base, a * 0.42))
            g.addColorStop(0.78, GX.rgba(root.info.base, a * 0.12))
            g.addColorStop(1.0, GX.rgba(root.info.base, 0))
            ctx.fillStyle = g
            ctx.beginPath()
            ctx.arc(cx, cy, R, 0, Math.PI * 2)
            ctx.fill()
        }
    }

    Item {
        id: cardWrap

        anchors.fill: parent
        opacity: GX.clamp(root.appear, 0, 1)
        transformOrigin: Item.Center
        scale: 0.92 + 0.08 * GX.easeOutCubic(root.appear)

        GenshinCardFace {
            anchors.fill: parent
            item: root.item
            compact: true
        }

        // 最高稀有度光环 + 四角小星
        Rectangle {
            anchors.fill: parent
            radius: 14
            color: "transparent"
            visible: root.isTop
            border.width: 1.6
            border.color: GX.rgba(root.info.bright, 0.88)
            opacity: 0.92
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: -4
            radius: 18
            color: "transparent"
            visible: root.isTop
            border.width: 1
            border.color: GX.rgba(root.info.base, 0.42)
            opacity: 0.9
        }
    }
}
