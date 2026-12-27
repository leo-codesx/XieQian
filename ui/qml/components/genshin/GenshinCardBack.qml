import QtQuick

import "GenshinStyle.js" as GX

/*!
    祈愿签卡 · 卡背（V1.3.0）。
    - 深夜星纹底 + 星图 + 金环 + 朱砂「签」印，作为翻转前的剪影；
    - Canvas 绘制纹样/边框/星图，QML Text 负责「签」字与品牌微字（字体更清晰）；
    - 由 GenshinRevealCard 做 Y 轴翻转，本组件只负责静态背面。
*/
Item {
    id: root

    Canvas {
        id: canvas

        anchors.fill: parent
        antialiasing: true

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        onPaint: root.paint(canvas)
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.068
        text: "X I E   Q I A N"
        color: "#F2C879"
        opacity: 0.82
        font.family: "Microsoft YaHei UI"
        font.pixelSize: Math.max(7, Math.round(root.width * 0.032))
        font.letterSpacing: Math.max(1, root.width * 0.008)
        font.weight: Font.DemiBold
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.535
        text: "签"
        color: "#FFF4E2"
        font.family: "Microsoft YaHei UI"
        font.pixelSize: Math.max(14, Math.round(root.width * 0.105))
        font.weight: Font.Bold
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: parent.height * 0.062
        text: "撷 光 祈 愿"
        color: "#F2C879"
        opacity: 0.78
        font.family: "Microsoft YaHei UI"
        font.pixelSize: Math.max(8, Math.round(root.width * 0.036))
        font.letterSpacing: Math.max(1, root.width * 0.008)
    }

    function roundRect(ctx, x, y, w, h, r) {
        var rr = Math.min(r, w / 2, h / 2)
        ctx.beginPath()
        ctx.moveTo(x + rr, y)
        ctx.lineTo(x + w - rr, y)
        ctx.quadraticCurveTo(x + w, y, x + w, y + rr)
        ctx.lineTo(x + w, y + h - rr)
        ctx.quadraticCurveTo(x + w, y + h, x + w - rr, y + h)
        ctx.lineTo(x + rr, y + h)
        ctx.quadraticCurveTo(x, y + h, x, y + h - rr)
        ctx.lineTo(x, y + rr)
        ctx.quadraticCurveTo(x, y, x + rr, y)
        ctx.closePath()
    }

    function paint(canvasItem) {
        var ctx = canvasItem.getContext("2d")
        var w = canvasItem.width
        var h = canvasItem.height
        if (w <= 0 || h <= 0)
            return
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.clearRect(0, 0, w, h)

        var S = w / 280
        var R = Math.min(w, h) * 0.15
        var rad = Math.max(10, 22 * S)
        var cx = w / 2
        var cy = h * 0.54
        var i

        // ── 卡面底色：午夜蓝绿渐变 ──────────────────────────────
        roundRect(ctx, 0, 0, w, h, rad)
        ctx.save()
        ctx.clip()
        var bg = ctx.createLinearGradient(0, 0, w * 0.4, h)
        bg.addColorStop(0.0, "#17303F")
        bg.addColorStop(0.40, "#0E2233")
        bg.addColorStop(0.76, "#0A1928")
        bg.addColorStop(1.0, "#06111B")
        ctx.fillStyle = bg
        ctx.fillRect(0, 0, w, h)

        // 青玉 / 金 / 靛蓝柔光
        var jade = ctx.createRadialGradient(w * 0.12, h * 0.10, 0, w * 0.12, h * 0.10, w * 0.86)
        jade.addColorStop(0.0, "rgba(54,168,146,0.34)")
        jade.addColorStop(0.46, "rgba(34,118,104,0.12)")
        jade.addColorStop(1.0, "rgba(12,44,40,0)")
        ctx.fillStyle = jade
        ctx.fillRect(0, 0, w, h)

        var indigo = ctx.createRadialGradient(w * 0.96, h * 0.82, 0, w * 0.96, h * 0.82, w * 0.82)
        indigo.addColorStop(0.0, "rgba(70,96,206,0.30)")
        indigo.addColorStop(0.52, "rgba(44,64,150,0.10)")
        indigo.addColorStop(1.0, "rgba(14,20,54,0)")
        ctx.fillStyle = indigo
        ctx.fillRect(0, 0, w, h)

        var goldGlow = ctx.createRadialGradient(cx, cy, 0, cx, cy, w * 0.62)
        goldGlow.addColorStop(0.0, "rgba(242,200,121,0.24)")
        goldGlow.addColorStop(0.40, "rgba(242,200,121,0.10)")
        goldGlow.addColorStop(1.0, "rgba(242,200,121,0)")
        ctx.fillStyle = goldGlow
        ctx.fillRect(0, 0, w, h)

        // ── 星点 + 星图 ─────────────────────────────────────────
        for (i = 0; i < 46; ++i) {
            var sx = GX.hash(i * 1.71 + 5.2) * w
            var sy = GX.hash(i * 2.93 + 1.7) * h
            var sr = (0.5 + GX.hash(i * 4.37 + 0.6) * 1.25) * Math.max(0.7, S)
            var sa = 0.18 + GX.hash(i * 6.11 + 2.4) * 0.58
            ctx.beginPath()
            ctx.arc(sx, sy, sr, 0, Math.PI * 2)
            ctx.fillStyle = i % 5 === 0 ? "rgba(255,232,184," + sa.toFixed(3) + ")"
                                        : "rgba(220,240,255," + (sa * 0.7).toFixed(3) + ")"
            ctx.fill()
        }
        // 星座连线（右上 / 左下）
        var lines = [
            [[0.66, 0.16], [0.76, 0.22], [0.85, 0.17], [0.90, 0.28]],
            [[0.10, 0.70], [0.18, 0.78], [0.27, 0.72]],
            [[0.68, 0.80], [0.78, 0.86], [0.88, 0.79]]
        ]
        for (var c = 0; c < lines.length; ++c) {
            var pts = lines[c]
            ctx.beginPath()
            for (i = 0; i < pts.length; ++i) {
                var lx = pts[i][0] * w
                var ly = pts[i][1] * h
                if (i === 0)
                    ctx.moveTo(lx, ly)
                else
                    ctx.lineTo(lx, ly)
            }
            ctx.strokeStyle = "rgba(214,236,255,0.16)"
            ctx.lineWidth = Math.max(0.8, 1 * S)
            ctx.stroke()
            for (i = 0; i < pts.length; ++i) {
                var px = pts[i][0] * w
                var py = pts[i][1] * h
                ctx.beginPath()
                ctx.arc(px, py, 1.6 * Math.max(0.75, S), 0, Math.PI * 2)
                ctx.fillStyle = "rgba(255,248,232,0.86)"
                ctx.fill()
            }
        }

        // 四角星芒
        var starPts = [[0.20, 0.16, 1.0], [0.82, 0.12, 0.8], [0.16, 0.86, 0.85], [0.84, 0.90, 0.75]]
        for (i = 0; i < starPts.length; ++i) {
            var gx = starPts[i][0] * w
            var gy = starPts[i][1] * h
            var gl = 8 * S * starPts[i][2]
            var gg = ctx.createLinearGradient(gx - gl, gy, gx + gl, gy)
            gg.addColorStop(0.0, "rgba(255,244,216,0)")
            gg.addColorStop(0.5, "rgba(255,246,224,0.74)")
            gg.addColorStop(1.0, "rgba(255,244,216,0)")
            ctx.strokeStyle = gg
            ctx.lineWidth = 1
            ctx.beginPath()
            ctx.moveTo(gx - gl, gy)
            ctx.lineTo(gx + gl, gy)
            ctx.stroke()
            var gg2 = ctx.createLinearGradient(gx, gy - gl, gx, gy + gl)
            gg2.addColorStop(0.0, "rgba(255,244,216,0)")
            gg2.addColorStop(0.5, "rgba(255,246,224,0.74)")
            gg2.addColorStop(1.0, "rgba(255,244,216,0)")
            ctx.strokeStyle = gg2
            ctx.beginPath()
            ctx.moveTo(gx, gy - gl)
            ctx.lineTo(gx, gy + gl)
            ctx.stroke()
        }

        // ── 金环：外环断弧 + 刻度 + 内环 ───────────────────────
        ctx.save()
        ctx.translate(cx, cy)
        ctx.strokeStyle = "rgba(242,200,121,0.44)"
        ctx.lineWidth = 1.4 * S
        ctx.beginPath()
        ctx.arc(0, 0, R * 1.72, -2.66, -1.12)
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(0, 0, R * 1.72, -0.56, 1.22)
        ctx.stroke()
        ctx.strokeStyle = "rgba(255,240,208,0.22)"
        ctx.lineWidth = 1 * S
        ctx.beginPath()
        ctx.arc(0, 0, R * 1.44, 0, Math.PI * 2)
        ctx.stroke()
        for (i = 0; i < 24; ++i) {
            var a = (i / 24) * Math.PI * 2
            var rr = R * 1.585
            ctx.beginPath()
            ctx.arc(Math.cos(a) * rr, Math.sin(a) * rr, i % 6 === 0 ? 2.0 * S : 1.1 * S, 0, Math.PI * 2)
            ctx.fillStyle = i % 6 === 0 ? "rgba(255,238,200,0.78)" : "rgba(242,200,121,0.42)"
            ctx.fill()
        }
        // 放射短芒
        for (i = 0; i < 12; ++i) {
            var ra = (i / 12) * Math.PI * 2 + Math.PI / 12
            var r1 = R * 1.18
            var r2 = R * (i % 2 === 0 ? 1.44 : 1.32)
            ctx.strokeStyle = "rgba(242,200,121,0.30)"
            ctx.lineWidth = 1 * S
            ctx.beginPath()
            ctx.moveTo(Math.cos(ra) * r1, Math.sin(ra) * r1)
            ctx.lineTo(Math.cos(ra) * r2, Math.sin(ra) * r2)
            ctx.stroke()
        }
        ctx.restore()

        // ── 朱砂签印：菱形（旋转 45° 圆角方）───────────────────
        ctx.save()
        ctx.translate(cx, cy)
        ctx.rotate(Math.PI / 4)
        var side = R * 1.02
        var sealGrad = ctx.createLinearGradient(-side / 2, -side / 2, side / 2, side / 2)
        sealGrad.addColorStop(0.0, "#D96A55")
        sealGrad.addColorStop(0.52, "#C0503C")
        sealGrad.addColorStop(1.0, "#963526")
        roundRect(ctx, -side / 2, -side / 2, side, side, 7 * S)
        ctx.fillStyle = sealGrad
        ctx.fill()
        ctx.lineWidth = 1.6 * S
        ctx.strokeStyle = "rgba(255,226,170,0.86)"
        ctx.stroke()
        roundRect(ctx, -side / 2 + 4.5 * S, -side / 2 + 4.5 * S, side - 9 * S, side - 9 * S, 4 * S)
        ctx.lineWidth = 1 * S
        ctx.strokeStyle = "rgba(255,226,170,0.42)"
        ctx.stroke()
        ctx.restore()

        // ── 四角回纹角饰 ────────────────────────────────────────
        var m = 12 * S
        var len = 18 * S
        var corners = [[m, m, 1, 1], [w - m, m, -1, 1], [m, h - m, 1, -1], [w - m, h - m, -1, -1]]
        ctx.strokeStyle = "rgba(242,200,121,0.50)"
        ctx.lineWidth = 1.2 * S
        for (i = 0; i < corners.length; ++i) {
            var ox = corners[i][0]
            var oy = corners[i][1]
            var dx = corners[i][2]
            var dy = corners[i][3]
            ctx.beginPath()
            ctx.moveTo(ox + dx * len, oy)
            ctx.lineTo(ox + dx * 5 * S, oy)
            ctx.quadraticCurveTo(ox, oy, ox, oy + dy * 5 * S)
            ctx.lineTo(ox, oy + dy * len)
            ctx.stroke()
            ctx.beginPath()
            ctx.arc(ox + dx * 9 * S, oy + dy * 9 * S, 1.3 * S, 0, Math.PI * 2)
            ctx.fillStyle = "rgba(242,200,121,0.62)"
            ctx.fill()
        }

        // ── 顶部/底部细金线 ─────────────────────────────────────
        ctx.strokeStyle = "rgba(242,200,121,0.20)"
        ctx.lineWidth = 1 * S
        ctx.beginPath()
        ctx.moveTo(w * 0.24, h * 0.115)
        ctx.lineTo(w * 0.76, h * 0.115)
        ctx.stroke()
        ctx.beginPath()
        ctx.moveTo(w * 0.24, h * 0.895)
        ctx.lineTo(w * 0.76, h * 0.895)
        ctx.stroke()

        // 斜向柔光（玻璃质感）
        var sheen = ctx.createLinearGradient(0, 0, w, h * 0.7)
        sheen.addColorStop(0.0, "rgba(255,255,255,0.10)")
        sheen.addColorStop(0.36, "rgba(255,255,255,0.02)")
        sheen.addColorStop(0.62, "rgba(255,255,255,0)")
        sheen.addColorStop(1.0, "rgba(255,255,255,0.05)")
        ctx.fillStyle = sheen
        ctx.fillRect(0, 0, w, h)

        // 顶部受光 / 底部压暗
        var topLight = ctx.createLinearGradient(0, 0, 0, h * 0.30)
        topLight.addColorStop(0.0, "rgba(255,255,255,0.12)")
        topLight.addColorStop(1.0, "rgba(255,255,255,0)")
        ctx.fillStyle = topLight
        ctx.fillRect(0, 0, w, h * 0.30)

        var bottomShade = ctx.createLinearGradient(0, h * 0.70, 0, h)
        bottomShade.addColorStop(0.0, "rgba(0,0,0,0)")
        bottomShade.addColorStop(1.0, "rgba(0,0,0,0.24)")
        ctx.fillStyle = bottomShade
        ctx.fillRect(0, h * 0.70, w, h * 0.30)
        ctx.restore()

        // ── 边框：金渐变 + 内高光细线 ───────────────────────────
        roundRect(ctx, 0.9, 0.9, w - 1.8, h - 1.8, rad)
        var border = ctx.createLinearGradient(0, 0, w, h)
        border.addColorStop(0.0, "#FFE4B0")
        border.addColorStop(0.38, "#D9A441")
        border.addColorStop(0.66, "#8E6A30")
        border.addColorStop(1.0, "#F2C879")
        ctx.strokeStyle = border
        ctx.lineWidth = Math.max(1.4, 2.0 * S)
        ctx.stroke()

        roundRect(ctx, 4.6 * S, 4.6 * S, w - 9.2 * S, h - 9.2 * S, Math.max(6, rad - 4 * S))
        ctx.strokeStyle = "rgba(255,240,208,0.28)"
        ctx.lineWidth = 1
        ctx.stroke()
    }
}
