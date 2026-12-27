import QtQuick

import "GenshinStyle.js" as GX

/*!
    5★ 光柱 · V1.3.0（纯 Canvas 体积光，无 ShaderEffect）。
    - 12 层竖向渐变叠加出「宽柔光 → 白芯」的体积感，边缘自然衰减；
    - 底部地面反光 + 光线 + 上升光尘；
    - 彩虹边缘仅在 5★ 高档开启（低透明度色散暗示）；
    - 捕获明光由 bright=true 提亮一档（不换色系）；
    - 生长/收窄/淡出由 Overlay 对 scaleX / scaleY（底部为原点）/ opacity 做时间轴驱动。
*/
Item {
    id: root

    property string color: "#F2C879"
    property string accent: "#FFE7B8"
    property bool bright: false
    property bool rainbow: true
    property bool radiance: false

    onColorChanged: canvas.requestPaint()
    onAccentChanged: canvas.requestPaint()
    onBrightChanged: canvas.requestPaint()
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

        var bx = w / 2
        var baseY = h - 6
        var strength = root.bright ? 1.18 : 1.0
        var i

        ctx.globalCompositeOperation = "lighter"

        // ── 1. 底部地面反光（压扁的径向光）────────────────────
        ctx.save()
        ctx.translate(bx, baseY - h * 0.03)
        ctx.scale(1, 0.26)
        var groundR = w * 0.52
        var ground = ctx.createRadialGradient(0, 0, 0, 0, 0, groundR)
        ground.addColorStop(0.0, GX.rgba("#FFFBF0", 0.92 * strength))
        ground.addColorStop(0.22, GX.rgba(root.accent, 0.76 * strength))
        ground.addColorStop(0.52, GX.rgba(root.color, 0.40 * strength))
        ground.addColorStop(1.0, GX.rgba(root.color, 0))
        ctx.fillStyle = ground
        ctx.beginPath()
        ctx.arc(0, 0, groundR, 0, Math.PI * 2)
        ctx.fill()
        ctx.restore()

        // ── 2. 升腾的柔光：竖向椭圆渐变，从底部向上淡出 ──────────
        ctx.save()
        ctx.translate(bx, baseY)
        ctx.scale(0.72, 1.0)
        var riseR = h * 0.94
        var rise = ctx.createRadialGradient(0, -h * 0.06, 0, 0, -h * 0.06, riseR)
        rise.addColorStop(0.0, GX.rgba(root.color, 0.34 * strength))
        rise.addColorStop(0.32, GX.rgba(root.color, 0.18 * strength))
        rise.addColorStop(0.68, GX.rgba(root.color, 0.06 * strength))
        rise.addColorStop(1.0, GX.rgba(root.color, 0))
        ctx.fillStyle = rise
        ctx.beginPath()
        ctx.arc(0, -h * 0.06, riseR, 0, Math.PI * 2)
        ctx.fill()
        ctx.restore()

        // ── 3. 光柱主体：由外到内逐层收窄增亮（体积光核心）─────
        var widths = [0.98, 0.87, 0.76, 0.66, 0.56, 0.47, 0.385, 0.31, 0.24, 0.175, 0.115, 0.065, 0.032]
        var alphas = [0.040, 0.052, 0.064, 0.078, 0.094, 0.112, 0.134, 0.160, 0.192, 0.232, 0.285, 0.36, 0.46]
        for (i = 0; i < widths.length; ++i) {
            var sw = w * widths[i]
            var k = i / (widths.length - 1)
            var layerColor = GX.mixHex(root.color, root.accent, 0.25 + 0.75 * k)
            var g = ctx.createLinearGradient(0, 0, 0, h)
            var aTop = alphas[i] * 0.0
            var aMid = alphas[i] * 0.78 * strength
            var aLow = alphas[i] * 1.0 * strength
            g.addColorStop(0.0, GX.rgba(layerColor, aTop))
            g.addColorStop(0.16, GX.rgba(layerColor, alphas[i] * 0.30 * strength))
            g.addColorStop(0.48, GX.rgba(layerColor, aMid))
            g.addColorStop(0.80, GX.rgba(layerColor, aLow))
            g.addColorStop(0.965, GX.rgba(layerColor, alphas[i] * 0.95 * strength))
            g.addColorStop(1.0, GX.rgba(layerColor, alphas[i] * 0.30 * strength))
            ctx.fillStyle = g
            ctx.fillRect(bx - sw / 2, 0, sw, h)
        }

        // 3.1 白芯：最亮的一条，靠近底部最炽
        var coreW = w * 0.030
        var coreGrad = ctx.createLinearGradient(0, h * 0.05, 0, h * 0.99)
        coreGrad.addColorStop(0.0, "rgba(255,252,240,0)")
        coreGrad.addColorStop(0.24, GX.rgba("#FFFDF6", 0.28 * strength))
        coreGrad.addColorStop(0.62, GX.rgba("#FFFDF6", 0.68 * strength))
        coreGrad.addColorStop(0.90, GX.rgba("#FFFFFF", 0.95 * strength))
        coreGrad.addColorStop(1.0, GX.rgba("#FFFDF6", 0.55 * strength))
        ctx.fillStyle = coreGrad
        ctx.fillRect(bx - coreW / 2, h * 0.02, coreW, h * 0.98)

        // ── 4. 彩虹边缘（仅 5★ 高档）：左右极淡的色散条 ─────────
        if (root.rainbow) {
            var fringes = [
                [-0.42, "#8FE3D6", 0.10], [-0.33, "#FF9DB8", 0.11], [-0.25, "#FFE9A3", 0.12],
                [0.42, "#8FE3D6", 0.10], [0.33, "#FF9DB8", 0.11], [0.25, "#FFE9A3", 0.12]
            ]
            for (i = 0; i < fringes.length; ++i) {
                var fx = bx + w * fringes[i][0]
                var fw = w * 0.052
                var fg = ctx.createLinearGradient(0, h * 0.10, 0, h * 0.99)
                fg.addColorStop(0.0, GX.rgba(fringes[i][1], 0))
                fg.addColorStop(0.40, GX.rgba(fringes[i][1], fringes[i][2] * 0.55 * strength))
                fg.addColorStop(0.86, GX.rgba(fringes[i][1], fringes[i][2] * strength))
                fg.addColorStop(1.0, GX.rgba(fringes[i][1], 0))
                ctx.fillStyle = fg
                ctx.fillRect(fx - fw / 2, h * 0.08, fw, h * 0.92)
            }
        }

        // ── 5. 放射光线：从底部向上发散的细金线 ────────────────
        var rayCount = root.rainbow ? 9 : 5
        for (i = 0; i < rayCount; ++i) {
            var t = i / (rayCount - 1)
            var rx = bx + (t - 0.5) * w * 0.62
            var rh = h * (0.42 + 0.42 * GX.hash(i * 2.9 + 1.1))
            var rg = ctx.createLinearGradient(rx, baseY, rx, baseY - rh)
            rg.addColorStop(0.0, GX.rgba(root.accent, 0.42 * strength))
            rg.addColorStop(0.55, GX.rgba(root.color, 0.16 * strength))
            rg.addColorStop(1.0, GX.rgba(root.color, 0))
            ctx.strokeStyle = rg
            ctx.lineWidth = i % 2 === 0 ? 1.6 : 1.0
            ctx.lineCap = "round"
            ctx.beginPath()
            ctx.moveTo(rx, baseY - 4)
            ctx.lineTo(rx + (t - 0.5) * w * 0.16, baseY - rh)
            ctx.stroke()
        }

        // ── 6. 上升光尘：小而亮的星屑，越往上越稀 ──────────────
        var motes = root.rainbow ? 26 : 14
        for (i = 0; i < motes; ++i) {
            var mx = bx + (GX.hash(i * 3.7 + 0.9) - 0.5) * w * 0.62
            var my = baseY - h * (0.08 + 0.78 * GX.hash(i * 5.3 + 2.2))
            var mr = (1.0 + GX.hash(i * 7.1 + 4.4) * 2.2) * (root.bright ? 1.15 : 1.0)
            var ma = (0.30 + 0.55 * GX.hash(i * 9.3 + 0.3)) * (1 - GX.clamp((baseY - my) / h, 0, 1) * 0.55)
            var mg = ctx.createRadialGradient(mx, my, 0, mx, my, mr * 4.2)
            mg.addColorStop(0.0, GX.rgba("#FFFBF0", ma * 0.95))
            mg.addColorStop(0.36, GX.rgba(root.accent, ma * 0.38))
            mg.addColorStop(1.0, GX.rgba(root.accent, 0))
            ctx.fillStyle = mg
            ctx.beginPath()
            ctx.arc(mx, my, mr * 4.2, 0, Math.PI * 2)
            ctx.fill()
            ctx.beginPath()
            ctx.arc(mx, my, mr * 0.62, 0, Math.PI * 2)
            ctx.fillStyle = GX.rgba("#FFFFFF", ma * 0.9)
            ctx.fill()
        }

        ctx.globalCompositeOperation = "source-over"
    }
}
