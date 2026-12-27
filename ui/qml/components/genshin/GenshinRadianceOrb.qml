import QtQuick

import "GenshinStyle.js" as GX

/*!
    捕获明光 · 粉金「环 + 十字」球体（纯 Canvas 静态绘制）。
    - 旋转 / 缩放 / 淡入淡出全部由 Overlay 时间轴通过 rotation / scale / opacity 驱动，
      因此 Canvas 只在尺寸变化时重绘一次，动画零重绘；
    - 粉金球体 + 光环 + 十字星徽 + 轨道环，与普通金色流星明显区分；
    - 作为 RadiancePhase 的核心视觉：0.2 → 1.2（OutBack）→ 收缩回核心。
*/
Item {
    id: root

    Canvas {
        anchors.fill: parent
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
            var unit = Math.min(w, h) / 280
            var i

            ctx.globalCompositeOperation = "lighter"

            // ── 1. 外层粉金光晕 ─────────────────────────────────
            var halo = ctx.createRadialGradient(cx, cy, 0, cx, cy, 132 * unit)
            halo.addColorStop(0.0, "rgba(255,231,240,0.62)")
            halo.addColorStop(0.26, "rgba(246,198,216,0.44)")
            halo.addColorStop(0.54, "rgba(242,200,121,0.20)")
            halo.addColorStop(0.80, "rgba(231,163,192,0.08)")
            halo.addColorStop(1.0, "rgba(231,163,192,0)")
            ctx.fillStyle = halo
            ctx.beginPath()
            ctx.arc(cx, cy, 132 * unit, 0, Math.PI * 2)
            ctx.fill()

            // ── 2. 轨道光环（横向椭圆，随整体旋转）──────────────
            ctx.save()
            ctx.translate(cx, cy)
            ctx.rotate(-0.32)
            ctx.scale(1, 0.40)
            // 外圈
            ctx.strokeStyle = "rgba(255,236,206,0.88)"
            ctx.lineWidth = 2.4 * unit
            ctx.beginPath()
            ctx.arc(0, 0, 108 * unit, 0.30, Math.PI * 2 - 0.30)
            ctx.stroke()
            // 内圈细环
            ctx.strokeStyle = "rgba(246,198,216,0.75)"
            ctx.lineWidth = 1.2 * unit
            ctx.beginPath()
            ctx.arc(0, 0, 94 * unit, Math.PI * 0.78, Math.PI * 1.72)
            ctx.stroke()
            ctx.restore()

            // 轨道上的三颗亮珠
            var beads = [[-0.32, 0.30], [0.62, 0.16], [0.10, -0.44]]
            for (i = 0; i < beads.length; ++i) {
                var bx = cx + Math.cos(beads[i][0] * Math.PI) * 108 * unit * Math.cos(beads[i][1])
                var by = cy + Math.sin(beads[i][1] * Math.PI) * 44 * unit - 18 * unit
                var bg = ctx.createRadialGradient(bx, by, 0, bx, by, 12 * unit)
                bg.addColorStop(0.0, "rgba(255,255,250,0.95)")
                bg.addColorStop(0.4, "rgba(255,238,214,0.70)")
                bg.addColorStop(1.0, "rgba(246,198,216,0)")
                ctx.fillStyle = bg
                ctx.beginPath()
                ctx.arc(bx, by, 12 * unit, 0, Math.PI * 2)
                ctx.fill()
            }

            // ── 3. 球体：粉金渐变 + 边缘高光 + 底部暖金反光 ───────
            var bodyR = 78 * unit
            var body = ctx.createRadialGradient(cx - 24 * unit, cy - 28 * unit, 6 * unit,
                                                cx, cy, bodyR)
            body.addColorStop(0.0, "rgba(255,248,251,1)")
            body.addColorStop(0.22, "rgba(255,224,236,1)")
            body.addColorStop(0.48, "rgba(246,198,216,1)")
            body.addColorStop(0.76, "rgba(231,163,192,1)")
            body.addColorStop(0.94, "rgba(206,128,160,1)")
            body.addColorStop(1.0, "rgba(180,104,138,0.0)")
            ctx.globalCompositeOperation = "source-over"
            ctx.fillStyle = body
            ctx.beginPath()
            ctx.arc(cx, cy, bodyR, 0, Math.PI * 2)
            ctx.fill()

            // 球体下半部暖金反光
            ctx.globalCompositeOperation = "lighter"
            var rim = ctx.createRadialGradient(cx, cy + 40 * unit, 4 * unit, cx, cy + 30 * unit, 74 * unit)
            rim.addColorStop(0.0, "rgba(255,226,170,0.55)")
            rim.addColorStop(0.55, "rgba(255,214,150,0.22)")
            rim.addColorStop(1.0, "rgba(255,214,150,0)")
            ctx.fillStyle = rim
            ctx.beginPath()
            ctx.arc(cx, cy, bodyR * 0.96, 0, Math.PI * 2)
            ctx.fill()

            // 球体左上高光
            var hi = ctx.createRadialGradient(cx - 30 * unit, cy - 34 * unit, 0,
                                              cx - 30 * unit, cy - 34 * unit, 46 * unit)
            hi.addColorStop(0.0, "rgba(255,255,255,0.85)")
            hi.addColorStop(0.42, "rgba(255,246,250,0.34)")
            hi.addColorStop(1.0, "rgba(255,246,250,0)")
            ctx.fillStyle = hi
            ctx.beginPath()
            ctx.arc(cx, cy, bodyR, 0, Math.PI * 2)
            ctx.fill()

            // ── 4. 环上内圈：细金环 + 四个小节点 ─────────────────
            ctx.strokeStyle = "rgba(255,247,228,0.90)"
            ctx.lineWidth = 2.0 * unit
            ctx.beginPath()
            ctx.arc(cx, cy, 62 * unit, 0, Math.PI * 2)
            ctx.stroke()
            ctx.strokeStyle = "rgba(242,200,121,0.62)"
            ctx.lineWidth = 1.0 * unit
            ctx.beginPath()
            ctx.arc(cx, cy, 55 * unit, 0, Math.PI * 2)
            ctx.stroke()

            // ── 5. 十字星徽：纵向长芒 + 横向短芒（四角内凹星）────
            // 竖向
            ctx.save()
            ctx.translate(cx, cy)
            var vGrad = ctx.createLinearGradient(0, -98 * unit, 0, 98 * unit)
            vGrad.addColorStop(0.0, "rgba(255,246,224,0)")
            vGrad.addColorStop(0.28, "rgba(255,248,232,0.88)")
            vGrad.addColorStop(0.5, "rgba(255,255,250,1)")
            vGrad.addColorStop(0.72, "rgba(255,248,232,0.88)")
            vGrad.addColorStop(1.0, "rgba(255,246,224,0)")
            ctx.fillStyle = vGrad
            ctx.beginPath()
            ctx.moveTo(0, -98 * unit)
            ctx.quadraticCurveTo(11 * unit, -18 * unit, 15 * unit, 0)
            ctx.quadraticCurveTo(11 * unit, 18 * unit, 0, 98 * unit)
            ctx.quadraticCurveTo(-11 * unit, 18 * unit, -15 * unit, 0)
            ctx.quadraticCurveTo(-11 * unit, -18 * unit, 0, -98 * unit)
            ctx.closePath()
            ctx.fill()

            // 横向
            var hGrad = ctx.createLinearGradient(-80 * unit, 0, 80 * unit, 0)
            hGrad.addColorStop(0.0, "rgba(255,246,224,0)")
            hGrad.addColorStop(0.3, "rgba(255,248,232,0.85)")
            hGrad.addColorStop(0.5, "rgba(255,255,250,1)")
            hGrad.addColorStop(0.7, "rgba(255,248,232,0.85)")
            hGrad.addColorStop(1.0, "rgba(255,246,224,0)")
            ctx.fillStyle = hGrad
            ctx.beginPath()
            ctx.moveTo(-80 * unit, 0)
            ctx.quadraticCurveTo(-16 * unit, -10 * unit, 0, -13 * unit)
            ctx.quadraticCurveTo(16 * unit, -10 * unit, 80 * unit, 0)
            ctx.quadraticCurveTo(16 * unit, 10 * unit, 0, 13 * unit)
            ctx.quadraticCurveTo(-16 * unit, 10 * unit, -80 * unit, 0)
            ctx.closePath()
            ctx.fill()
            ctx.restore()

            // 十字中心白热核
            var core = ctx.createRadialGradient(cx, cy, 0, cx, cy, 22 * unit)
            core.addColorStop(0.0, "rgba(255,255,255,1)")
            core.addColorStop(0.42, "rgba(255,244,232,0.88)")
            core.addColorStop(1.0, "rgba(246,198,216,0)")
            ctx.fillStyle = core
            ctx.beginPath()
            ctx.arc(cx, cy, 22 * unit, 0, Math.PI * 2)
            ctx.fill()

            // ── 6. 环绕星屑（固定位置，随整体旋转）────────────────
            var sparkles = [0.8, 2.2, 3.6, 4.9, 5.7]
            for (i = 0; i < sparkles.length; ++i) {
                var sa = sparkles[i]
                var sr = (104 + 12 * (i % 2)) * unit
                var sx = cx + Math.cos(sa) * sr
                var sy = cy + Math.sin(sa) * sr * 0.86
                var sg = ctx.createRadialGradient(sx, sy, 0, sx, sy, 9 * unit)
                sg.addColorStop(0.0, "rgba(255,255,250,0.92)")
                sg.addColorStop(0.36, "rgba(255,230,214,0.52)")
                sg.addColorStop(1.0, "rgba(255,230,214,0)")
                ctx.fillStyle = sg
                ctx.beginPath()
                ctx.arc(sx, sy, 9 * unit, 0, Math.PI * 2)
                ctx.fill()
                ctx.beginPath()
                ctx.arc(sx, sy, 1.6 * unit, 0, Math.PI * 2)
                ctx.fillStyle = "rgba(255,252,244,0.98)"
                ctx.fill()
            }

            ctx.globalCompositeOperation = "source-over"
        }
    }
}
