import QtQuick

import "GenshinStyle.js" as GX

/*!
    揭示光晕 · 卡片背后的柔光 + 彩虹暗示（纯 Canvas 静态绘制，由 Overlay 控制缩放/透明度）。
    - 基础：稀有度色径向柔光；
    - 5★ 高档：额外叠加一圈低透明度彩虹弧（≤0.14，色相克制），模拟光柱边缘的色散；
    - 不换整张图的色调，仅做氛围光，避免与光柱/boom 抢层次。
*/
Item {
    id: root

    property string color: "#F2C879"
    property string accent: "#FFE7B8"
    property bool rainbow: false
    property bool radiance: false

    onColorChanged: canvas.requestPaint()
    onAccentChanged: canvas.requestPaint()
    onRainbowChanged: canvas.requestPaint()
    onRadianceChanged: canvas.requestPaint()

    Canvas {
        id: canvas

        anchors.fill: parent
        antialiasing: true

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        onPaint: root.paint(canvas)
    }

    function paint(canvasItem) {
        var ctx = canvasItem.getContext("2d")
        var w = canvasItem.width
        var h = canvasItem.height
        if (w <= 0 || h <= 0)
            return
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.clearRect(0, 0, w, h)

        var cx = w / 2
        var cy = h / 2
        var r = Math.min(w, h) / 2
        var i

        ctx.globalCompositeOperation = "lighter"

        // 中心柔光：近处亮、远处收
        var glow = ctx.createRadialGradient(cx, cy, 0, cx, cy, r * 0.84)
        glow.addColorStop(0.0, GX.rgba(root.accent, root.radiance ? 0.42 : 0.34))
        glow.addColorStop(0.30, GX.rgba(root.color, root.radiance ? 0.44 : 0.38))
        glow.addColorStop(0.58, GX.rgba(root.color, 0.16))
        glow.addColorStop(0.82, GX.rgba(root.color, 0.05))
        glow.addColorStop(1.0, GX.rgba(root.color, 0))
        ctx.fillStyle = glow
        ctx.beginPath()
        ctx.arc(cx, cy, r * 0.84, 0, Math.PI * 2)
        ctx.fill()

        // 放射光束：16 道宽窄交替的极淡扇面（只给 5★ / 明光）
        if (root.radiance || root.rainbow) {
            for (i = 0; i < 16; ++i) {
                var a = (i / 16) * Math.PI * 2 + 0.12
                var half = (i % 2 === 0) ? 0.055 : 0.032
                var len = r * (i % 2 === 0 ? 0.78 : 0.62)
                var g = ctx.createRadialGradient(cx, cy, r * 0.12, cx, cy, len)
                g.addColorStop(0.0, GX.rgba(root.accent, 0.0))
                g.addColorStop(0.45, GX.rgba(root.accent, 0.07))
                g.addColorStop(1.0, GX.rgba(root.accent, 0.0))
                ctx.fillStyle = g
                ctx.beginPath()
                ctx.moveTo(cx, cy)
                ctx.arc(cx, cy, len, a - half, a + half)
                ctx.closePath()
                ctx.fill()
            }
        }

        // 光环：细金环 + 断口，围住卡片
        ctx.save()
        ctx.translate(cx, cy)
        ctx.strokeStyle = GX.rgba(root.accent, 0.34)
        ctx.lineWidth = 1.4
        ctx.beginPath()
        ctx.arc(0, 0, r * 0.54, -2.7, -1.1)
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(0, 0, r * 0.54, -0.5, 1.3)
        ctx.stroke()

        ctx.strokeStyle = GX.rgba(root.color, 0.22)
        ctx.lineWidth = 1.0
        ctx.beginPath()
        ctx.arc(0, 0, r * 0.66, -2.2, -0.4)
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(0, 0, r * 0.66, 0.3, 1.9)
        ctx.stroke()
        ctx.restore()

        // 彩虹暗示：一圈低透明度弧段（≤0.14）
        if (root.rainbow && !root.radiance) {
            var palette = ["#FFB3C7", "#FFD1A1", "#FFF0A8", "#B8E8C8", "#A8D8FF", "#C9B8FF"]
            var ringR = r * 0.60
            for (i = 0; i < 18; ++i) {
                var a1 = (i / 18) * Math.PI * 2 + 0.08
                var a2 = a1 + (Math.PI * 2 / 18) * 0.78
                ctx.strokeStyle = GX.rgba(palette[i % palette.length], 0.13)
                ctx.lineWidth = 8
                ctx.lineCap = "round"
                ctx.beginPath()
                ctx.arc(cx, cy, ringR, a1, a2)
                ctx.stroke()
            }
            for (i = 0; i < 18; ++i) {
                var b1 = (i / 18) * Math.PI * 2 + 0.2
                var b2 = b1 + (Math.PI * 2 / 18) * 0.6
                ctx.strokeStyle = GX.rgba(palette[(i + 3) % palette.length], 0.07)
                ctx.lineWidth = 3
                ctx.beginPath()
                ctx.arc(cx, cy, ringR * 0.86, b1, b2)
                ctx.stroke()
            }
        } else if (root.radiance) {
            // 明光：粉金双环
            ctx.strokeStyle = GX.rgba("#F6C6D8", 0.16)
            ctx.lineWidth = 7
            ctx.beginPath()
            ctx.arc(cx, cy, r * 0.60, 0.1, Math.PI * 0.92)
            ctx.stroke()
            ctx.strokeStyle = GX.rgba("#F2C879", 0.14)
            ctx.lineWidth = 4
            ctx.beginPath()
            ctx.arc(cx, cy, r * 0.66, Math.PI * 0.55, Math.PI * 1.42)
            ctx.stroke()
        }

        // 星屑：环上 / 环外的小亮点
        var dots = root.rainbow || root.radiance ? 14 : 9
        for (i = 0; i < dots; ++i) {
            var da = i * 2.399 + 0.4
            var dr = r * (0.50 + 0.22 * GX.hash(i * 3.31 + 0.7))
            var dx = cx + Math.cos(da) * dr
            var dy = cy + Math.sin(da) * dr
            var drr = 1.0 + GX.hash(i * 5.17 + 1.1) * 1.8
            var dg = ctx.createRadialGradient(dx, dy, 0, dx, dy, drr * 3.2)
            dg.addColorStop(0.0, GX.rgba("#FFF6E4", 0.6))
            dg.addColorStop(0.4, GX.rgba(root.accent, 0.22))
            dg.addColorStop(1.0, GX.rgba(root.accent, 0))
            ctx.fillStyle = dg
            ctx.beginPath()
            ctx.arc(dx, dy, drr * 3.2, 0, Math.PI * 2)
            ctx.fill()
            ctx.beginPath()
            ctx.arc(dx, dy, drr * 0.7, 0, Math.PI * 2)
            ctx.fillStyle = "rgba(255,250,238,0.75)"
            ctx.fill()
        }

        ctx.globalCompositeOperation = "source-over"
    }
}
