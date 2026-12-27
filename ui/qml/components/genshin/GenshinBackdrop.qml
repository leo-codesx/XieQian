import QtQuick

import "GenshinStyle.js" as GX

/*!
    祈愿星空背景 · V1.3.0。
    - variant "stage"：页面深色祈愿舞台（青玉/靛蓝星夜 + 星点 + 金环 + 流光）；
    - variant "overlay"：全屏抽卡演出底（更深的午夜星海 + 中心星环，让流星/光柱跳出来）；
    - 纯 Canvas 静态绘制（尺寸变化才重绘），无 ShaderEffect、无逐帧重绘；
    - 星点/星环位置由确定性哈希生成，窗口缩放时构图稳定。
*/
Item {
    id: root

    property string variant: "stage"
    // 圆角裁剪（0 = 直角）：舞台卡片用它把星夜背景裁进圆角，避免方形背景盖住圆角。
    property real cornerRadius: 0
    // 星环/光晕中心（父级可传舞台视觉中心）
    property real centerX: width * 0.5
    property real centerY: height * 0.48

    Canvas {
        id: canvas

        anchors.fill: parent
        antialiasing: true

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        onPaint: root.paint(canvas)

        Connections {
            target: root
            function onVariantChanged() { canvas.requestPaint() }
            function onCenterXChanged() { canvas.requestPaint() }
            function onCenterYChanged() { canvas.requestPaint() }
            function onCornerRadiusChanged() { canvas.requestPaint() }
        }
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
        ctx.save()
        if (root.cornerRadius > 0.5) {
            roundRect(ctx, 0, 0, w, h, root.cornerRadius)
            ctx.clip()
        }

        var overlay = root.variant === "overlay"
        var cx = root.centerX
        var cy = root.centerY
        var maxSide = Math.max(w, h)
        var i

        // ── 底色：午夜 / 星夜渐变 ──────────────────────────────
        var base = ctx.createLinearGradient(0, 0, w * 0.85, h)
        if (overlay) {
            base.addColorStop(0.0, "#061319")
            base.addColorStop(0.42, "#0A1E2A")
            base.addColorStop(0.72, "#111B36")
            base.addColorStop(1.0, "#050B12")
        } else {
            base.addColorStop(0.0, "#08211F")
            base.addColorStop(0.42, "#0D2A33")
            base.addColorStop(0.74, "#12223F")
            base.addColorStop(1.0, "#081522")
        }
        ctx.fillStyle = base
        ctx.fillRect(0, 0, w, h)

        // ── 星云：青玉 / 靛蓝 / 鎏金 ────────────────────────────
        var jade = ctx.createRadialGradient(w * 0.16, h * 0.10, 0,
                                            w * 0.16, h * 0.10, maxSide * (overlay ? 0.62 : 0.56))
        jade.addColorStop(0.0, "rgba(46,148,128,0.36)")
        jade.addColorStop(0.45, "rgba(30,110,99,0.14)")
        jade.addColorStop(1.0, "rgba(8,30,28,0)")
        ctx.fillStyle = jade
        ctx.fillRect(0, 0, w, h)

        var indigo = ctx.createRadialGradient(w * 0.92, h * 0.34, 0,
                                              w * 0.92, h * 0.34, maxSide * 0.58)
        indigo.addColorStop(0.0, "rgba(62,84,190,0.34)")
        indigo.addColorStop(0.5, "rgba(42,58,140,0.14)")
        indigo.addColorStop(1.0, "rgba(10,14,44,0)")
        ctx.fillStyle = indigo
        ctx.fillRect(0, 0, w, h)

        var gold = ctx.createRadialGradient(cx, cy - h * 0.04, 0,
                                            cx, cy - h * 0.04, maxSide * (overlay ? 0.40 : 0.46))
        gold.addColorStop(0.0, overlay ? "rgba(242,200,121,0.13)" : "rgba(242,200,121,0.20)")
        gold.addColorStop(0.52, "rgba(242,200,121,0.06)")
        gold.addColorStop(1.0, "rgba(242,200,121,0)")
        ctx.fillStyle = gold
        ctx.fillRect(0, 0, w, h)

        if (!overlay) {
            var rose = ctx.createRadialGradient(w * 0.06, h * 0.96, 0,
                                                w * 0.06, h * 0.96, maxSide * 0.42)
            rose.addColorStop(0.0, "rgba(201,87,67,0.20)")
            rose.addColorStop(0.55, "rgba(201,87,67,0.05)")
            rose.addColorStop(1.0, "rgba(201,87,67,0)")
            ctx.fillStyle = rose
            ctx.fillRect(0, 0, w, h)
        }

        // ── 星环：金线弧 + 刻度点（环绕视觉中心）───────────────
        var ringR = Math.min(w, h) * (overlay ? 0.44 : 0.40)
        var ringScaleY = overlay ? 0.78 : 0.82
        ctx.save()
        ctx.translate(cx, cy - h * 0.01)
        ctx.scale(1, ringScaleY)

        // 外环两段弧，留缺口做出「星轨」感
        ctx.lineWidth = 1.2
        ctx.strokeStyle = "rgba(242,200,121,0.30)"
        ctx.beginPath()
        ctx.arc(0, 0, ringR, -2.72, -1.16)
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(0, 0, ringR, -0.62, 1.18)
        ctx.stroke()

        ctx.lineWidth = 1
        ctx.strokeStyle = "rgba(255,244,220,0.13)"
        ctx.beginPath()
        ctx.arc(0, 0, ringR * 0.86, -2.2, -0.5)
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(0, 0, ringR * 0.86, 0.1, 1.9)
        ctx.stroke()

        // 刻度点：每 15° 一枚，越靠近主弧越亮
        for (i = 0; i < 36; ++i) {
            var a = (i / 36) * Math.PI * 2
            var rr = ringR * 1.045
            var px = Math.cos(a) * rr
            var py = Math.sin(a) * rr
            var bright = (i % 6 === 0) ? 0.62 : ((i % 3 === 0) ? 0.32 : 0.14)
            ctx.beginPath()
            ctx.arc(px, py, i % 6 === 0 ? 1.7 : 0.9, 0, Math.PI * 2)
            ctx.fillStyle = "rgba(242,200,121," + bright + ")"
            ctx.fill()
        }

        // 环上四颗菱形星徽（0° / 90° / 180° / 270°，略转 15° 避免呆板）
        for (i = 0; i < 4; ++i) {
            var ang = i * Math.PI / 2 + 0.26
            var dx = Math.cos(ang) * ringR
            var dy = Math.sin(ang) * ringR
            ctx.save()
            ctx.translate(dx, dy)
            ctx.rotate(Math.PI / 4)
            ctx.fillStyle = "rgba(255,241,208,0.72)"
            ctx.fillRect(-2.6, -2.6, 5.2, 5.2)
            ctx.restore()
        }
        ctx.restore()

        // ── 星座连线：几组若隐若现的星图 ────────────────────────
        var constellations = overlay
                ? [[[0.12, 0.22], [0.20, 0.30], [0.28, 0.26], [0.33, 0.36]],
                   [[0.72, 0.14], [0.80, 0.20], [0.86, 0.15], [0.90, 0.27]],
                   [[0.10, 0.72], [0.17, 0.78], [0.24, 0.72]]]
                : [[[0.60, 0.12], [0.68, 0.18], [0.76, 0.12], [0.83, 0.20]],
                   [[0.08, 0.66], [0.15, 0.74], [0.22, 0.68]],
                   [[0.78, 0.74], [0.86, 0.80], [0.92, 0.72]]]
        for (var c = 0; c < constellations.length; ++c) {
            var pts = constellations[c]
            ctx.beginPath()
            for (i = 0; i < pts.length; ++i) {
                var lx = pts[i][0] * w
                var ly = pts[i][1] * h
                if (i === 0)
                    ctx.moveTo(lx, ly)
                else
                    ctx.lineTo(lx, ly)
            }
            ctx.strokeStyle = "rgba(214,236,255,0.12)"
            ctx.lineWidth = 1
            ctx.stroke()
            for (i = 0; i < pts.length; ++i) {
                var sx = pts[i][0] * w
                var sy = pts[i][1] * h
                var st = ctx.createRadialGradient(sx, sy, 0, sx, sy, 8)
                st.addColorStop(0.0, "rgba(255,246,224,0.55)")
                st.addColorStop(0.35, "rgba(255,236,190,0.22)")
                st.addColorStop(1.0, "rgba(255,236,190,0)")
                ctx.fillStyle = st
                ctx.beginPath()
                ctx.arc(sx, sy, 8, 0, Math.PI * 2)
                ctx.fill()
                ctx.beginPath()
                ctx.arc(sx, sy, 1.5, 0, Math.PI * 2)
                ctx.fillStyle = "rgba(255,250,236,0.92)"
                ctx.fill()
            }
        }

        // ── 星点：大小/明暗交错，少量十字星芒 ───────────────────
        var starCount = overlay ? 150 : 76
        for (i = 0; i < starCount; ++i) {
            var hx = GX.hash(i * 1.37 + 11.2)
            var hy = GX.hash(i * 2.71 + 3.8)
            var hz = GX.hash(i * 4.13 + 7.4)
            var sx2 = hx * w
            var sy2 = hy * h
            var sr = 0.55 + hz * (overlay ? 1.5 : 1.35)
            var sa = 0.16 + hz * 0.55
            // 避开中心卡片区域过密
            var distCenter = Math.sqrt(Math.pow((sx2 - cx) / (w * 0.28), 2) + Math.pow((sy2 - cy) / (h * 0.30), 2))
            if (distCenter < 1.0)
                sa *= 0.45
            ctx.beginPath()
            ctx.arc(sx2, sy2, sr, 0, Math.PI * 2)
            ctx.fillStyle = i % 9 === 0
                    ? "rgba(255,232,184," + (sa * 0.95).toFixed(3) + ")"
                    : "rgba(226,242,255," + (sa * 0.72).toFixed(3) + ")"
            ctx.fill()
            if (i % 13 === 0) {
                // 十字星芒
                var gl = sr * 5.2
                var grad = ctx.createLinearGradient(sx2 - gl, sy2, sx2 + gl, sy2)
                grad.addColorStop(0.0, "rgba(255,246,224,0)")
                grad.addColorStop(0.5, "rgba(255,246,224," + (sa * 0.8).toFixed(3) + ")")
                grad.addColorStop(1.0, "rgba(255,246,224,0)")
                ctx.strokeStyle = grad
                ctx.lineWidth = 1
                ctx.beginPath()
                ctx.moveTo(sx2 - gl, sy2)
                ctx.lineTo(sx2 + gl, sy2)
                ctx.stroke()
                var grad2 = ctx.createLinearGradient(sx2, sy2 - gl, sx2, sy2 + gl)
                grad2.addColorStop(0.0, "rgba(255,246,224,0)")
                grad2.addColorStop(0.5, "rgba(255,246,224," + (sa * 0.8).toFixed(3) + ")")
                grad2.addColorStop(1.0, "rgba(255,246,224,0)")
                ctx.strokeStyle = grad2
                ctx.beginPath()
                ctx.moveTo(sx2, sy2 - gl)
                ctx.lineTo(sx2, sy2 + gl)
                ctx.stroke()
            }
        }

        // ── 流光：两条金/玉色缎带曲线 ────────────────────────────
        ctx.save()
        ctx.lineCap = "round"
        var ribbon = ctx.createLinearGradient(0, h * 0.2, w, h * 0.8)
        ribbon.addColorStop(0.0, "rgba(242,200,121,0)")
        ribbon.addColorStop(0.35, "rgba(242,200,121,0.26)")
        ribbon.addColorStop(0.65, "rgba(255,238,206,0.18)")
        ribbon.addColorStop(1.0, "rgba(242,200,121,0)")
        ctx.strokeStyle = ribbon
        ctx.lineWidth = 1.4
        ctx.beginPath()
        if (overlay) {
            ctx.moveTo(-w * 0.04, h * 1.02)
            ctx.bezierCurveTo(w * 0.20, h * 0.74, w * 0.34, h * 0.92, w * 0.52, h * 0.68)
            ctx.bezierCurveTo(w * 0.72, h * 0.42, w * 0.82, h * 0.58, w * 1.04, h * 0.24)
        } else {
            ctx.moveTo(-w * 0.04, h * 0.88)
            ctx.bezierCurveTo(w * 0.24, h * 0.62, w * 0.42, h * 0.94, w * 0.62, h * 0.72)
            ctx.bezierCurveTo(w * 0.80, h * 0.52, w * 0.90, h * 0.66, w * 1.04, h * 0.40)
        }
        ctx.stroke()

        var ribbon2 = ctx.createLinearGradient(w * 0.1, 0, w * 0.9, h)
        ribbon2.addColorStop(0.0, "rgba(120,230,206,0)")
        ribbon2.addColorStop(0.42, "rgba(120,230,206,0.18)")
        ribbon2.addColorStop(0.72, "rgba(160,210,255,0.12)")
        ribbon2.addColorStop(1.0, "rgba(160,210,255,0)")
        ctx.strokeStyle = ribbon2
        ctx.lineWidth = 1.1
        ctx.beginPath()
        ctx.moveTo(w * 0.02, h * 0.34)
        ctx.bezierCurveTo(w * 0.22, h * 0.52, w * 0.30, h * 0.22, w * 0.56, h * 0.34)
        ctx.bezierCurveTo(w * 0.76, h * 0.44, w * 0.86, h * 0.26, w * 0.99, h * 0.42)
        ctx.stroke()
        ctx.restore()

        // ── 暗角：让中心更聚焦 ──────────────────────────────────
        var vignette = ctx.createRadialGradient(w * 0.5, h * 0.48, Math.min(w, h) * 0.30,
                                                w * 0.5, h * 0.48, maxSide * 0.78)
        vignette.addColorStop(0.0, "rgba(0,0,0,0)")
        vignette.addColorStop(0.72, "rgba(2,8,12,0.16)")
        vignette.addColorStop(1.0, overlay ? "rgba(2,6,10,0.62)" : "rgba(2,8,12,0.42)")
        ctx.fillStyle = vignette
        ctx.fillRect(0, 0, w, h)
        ctx.restore()
    }
}
