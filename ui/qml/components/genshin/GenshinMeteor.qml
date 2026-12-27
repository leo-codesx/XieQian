import QtQuick

import "GenshinStyle.js" as GX

/*!
    流星 · V1.3.0（纯 Canvas，不依赖 TrailEmitter / ShaderEffect）。
    - 拖尾用解析路径历史：按当前飞行进度反推 20–36 个采样点，逐点衰减半径与透明度，
      "lighter" 叠加出发光彗尾（软件渲染同样可见、跳过/重定向零残留）；
    - 核心双层：柔光底（大半径低透明）+ 亮核（小半径高透明）+ 十字星芒；
    - 5★ 高档叠加极低透明度彩虹噪点；火花随核心光晕增强；
    - 几何：起点右上 → 二次贝塞尔 → 终点为组件中心（Overlay 把组件中心对准舞台中心）。
*/
Item {
    id: root

    // 飞行进度（0..1，未缓动；内部按 OutCubic 缓动）
    property real progress: 0
    // 注意：不能声明 opacity —— Qt 6.8+ 的 Item.opacity 是 FINAL 属性，覆盖会直接加载失败；
    // 这里用 alpha 作为 Canvas 绘制的不透明度系数（与 Item.opacity 解耦，避免二次衰减）。
    property real alpha: 1
    // 核心缩放（颜色脉冲 / 蓄力 / 明光收缩由时间轴给出）
    property real coreScale: 1.0
    // 蓄力光晕扩张（0..1）
    property real glow: 0
    // 拖尾强度（0 = 不画拖尾；低档为 0）
    property real trail: 1
    property string coreColor: "#FFD98A"
    property string accentColor: "#F2C879"
    property bool rainbow: false
    property int sparkCount: 20
    property int trailSamples: 30
    property real time: 0
    property real jitterX: 0
    property real jitterY: 0

    onProgressChanged: canvas.requestPaint()
    onAlphaChanged: canvas.requestPaint()
    onCoreScaleChanged: canvas.requestPaint()
    onGlowChanged: canvas.requestPaint()
    onTrailChanged: canvas.requestPaint()
    onCoreColorChanged: canvas.requestPaint()
    onAccentColorChanged: canvas.requestPaint()
    onRainbowChanged: canvas.requestPaint()
    onSparkCountChanged: canvas.requestPaint()
    onTrailSamplesChanged: canvas.requestPaint()
    onTimeChanged: canvas.requestPaint()
    onJitterXChanged: canvas.requestPaint()
    onJitterYChanged: canvas.requestPaint()

    Canvas {
        id: canvas

        anchors.fill: parent
        antialiasing: true

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        onPaint: root.paint(canvas)
    }

    // 轨迹：右上 → 中心（右下控制点让末段更"坠落"）
    function startPoint() {
        return { x: width * 0.94, y: height * 0.05 }
    }

    function controlPoint() {
        return { x: width * 0.62, y: height * 0.15 }
    }

    function endPoint() {
        return { x: width * 0.5, y: height * 0.5 }
    }

    function pointAt(rawP) {
        var p = GX.easeOutCubic(rawP)
        var p0 = startPoint()
        var c = controlPoint()
        var p1 = endPoint()
        var u = 1 - p
        return {
            x: u * u * p0.x + 2 * u * p * c.x + p * p * p1.x,
            y: u * u * p0.y + 2 * u * p * c.y + p * p * p1.y
        }
    }

    function paint(canvasItem) {
        var ctx = canvasItem.getContext("2d")
        var w = canvasItem.width
        var h = canvasItem.height
        if (w <= 0 || h <= 0)
            return
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.clearRect(0, 0, w, h)
        if (alpha <= 0.001)
            return

        var a = GX.clamp(alpha, 0, 1)
        var p = GX.clamp(progress, 0, 1)
        var tip = pointAt(p)
        var tx = tip.x + jitterX
        var ty = tip.y + jitterY
        var glowK = GX.clamp(glow, 0, 1.2)
        var coreK = Math.max(0.05, coreScale)
        var trailA = GX.clamp(trail, 0, 1) * a
        var i

        ctx.globalCompositeOperation = "lighter"

        // ── 1. 拖尾：沿解析路径向后采样，逐点收窄变淡 ────────────
        if (trailA > 0.001) {
            var span = 0.54
            var n = Math.max(8, Math.min(48, trailSamples))
            for (i = 0; i < n; ++i) {
                var s = i / (n - 1)
                var ts = p - s * span
                if (ts < 0)
                    continue
                var pt = pointAt(ts)
                var fade = 1 - s
                // 外晕：宽而柔，叠加出彗尾的体积
                ctx.beginPath()
                ctx.arc(pt.x, pt.y, 3 + 25 * fade, 0, Math.PI * 2)
                ctx.fillStyle = GX.rgba(accentColor, 0.050 * fade * fade * trailA)
                ctx.fill()
                // 中层：主色
                ctx.beginPath()
                ctx.arc(pt.x, pt.y, 2 + 10.5 * fade, 0, Math.PI * 2)
                ctx.fillStyle = GX.rgba(coreColor, 0.078 * fade * trailA)
                ctx.fill()
                // 亮芯：接近白色，贴近头部最亮
                ctx.beginPath()
                ctx.arc(pt.x, pt.y, 0.9 + 3.2 * fade, 0, Math.PI * 2)
                ctx.fillStyle = GX.rgba("#FFFDF6", 0.135 * fade * fade * trailA)
                ctx.fill()
            }
        }

        // ── 2. 火花：沿拖尾飞散的碎星 + 蓄力时环绕核心的星屑 ─────
        if (sparkCount > 0 && a > 0.001) {
            var sparkColor = GX.mixHex(coreColor, "#FFFFFF", 0.62)
            var trailSparks = Math.ceil(sparkCount * 0.6)
            for (i = 0; i < trailSparks; ++i) {
                var frac = 0.08 + 0.68 * GX.hash(i * 3.17 + 1.3)
                var ts2 = p - frac * 0.52
                if (ts2 < 0 || trailA < 0.02)
                    continue
                var pt2 = pointAt(ts2)
                var spread = 8 + 30 * frac
                var px = pt2.x + (GX.hash(i * 5.31 + 2.7) - 0.5) * spread
                var py = pt2.y + (GX.hash(i * 7.93 + 4.1) - 0.5) * spread + Math.sin(time * 0.004 + i * 1.7) * 2.2
                var tw = 0.35 + 0.65 * Math.abs(Math.sin(time * 0.0052 + i * 1.31))
                var sa = 0.62 * tw * trailA
                var sr = 1.1 + GX.hash(i * 9.13 + 0.6) * 1.9
                ctx.beginPath()
                ctx.arc(px, py, sr * 2.6, 0, Math.PI * 2)
                ctx.fillStyle = GX.rgba(accentColor, 0.10 * sa)
                ctx.fill()
                ctx.beginPath()
                ctx.arc(px, py, sr, 0, Math.PI * 2)
                ctx.fillStyle = GX.rgba(sparkColor, 0.72 * sa)
                ctx.fill()
            }
            var orbitSparks = sparkCount - trailSparks
            for (i = 0; i < orbitSparks; ++i) {
                var ang = i * 2.399 + time * 0.0011
                var rad = (17 + 20 * GX.hash(i * 4.43 + 1.9)) * coreK * (0.7 + 0.55 * glowK)
                var ox = tx + Math.cos(ang) * rad
                var oy = ty + Math.sin(ang) * rad * 0.82
                var tw2 = 0.3 + 0.7 * Math.abs(Math.sin(time * 0.0061 + i * 2.13))
                var oa = (0.22 + 0.5 * glowK) * tw2 * a
                var or = 1.0 + GX.hash(i * 6.71 + 3.3) * 1.7
                ctx.beginPath()
                ctx.arc(ox, oy, or * 2.4, 0, Math.PI * 2)
                ctx.fillStyle = GX.rgba(accentColor, 0.9 * oa * 0.28)
                ctx.fill()
                ctx.beginPath()
                ctx.arc(ox, oy, or, 0, Math.PI * 2)
                ctx.fillStyle = GX.rgba(sparkColor, 0.9 * oa)
                ctx.fill()
            }
        }

        // ── 3. 5★ 高档：极低透明度彩虹噪点 ────────────────────────
        if (rainbow) {
            var palette = ["#FF9DB8", "#FFC98A", "#FFE9A3", "#9BE7C4", "#93C9FF", "#B7A6FF"]
            for (i = 0; i < 11; ++i) {
                var ra = i * 0.571 + time * 0.0009
                var rr = (25 + 26 * GX.hash(i * 2.23 + 0.4)) * coreK + 12 * glowK
                var rx = tx + Math.cos(ra) * rr
                var ry = ty + Math.sin(ra) * rr * 0.9
                var rtw = 0.35 + 0.65 * Math.abs(Math.sin(time * 0.0047 + i * 1.9))
                ctx.beginPath()
                ctx.arc(rx, ry, 1.1 + GX.hash(i * 8.17) * 1.5, 0, Math.PI * 2)
                ctx.fillStyle = GX.rgba(palette[i % palette.length], 0.22 * rtw * a)
                ctx.fill()
            }
        }

        // ── 4. 核心：柔光底 + 色环 + 亮核 + 星芒 ─────────────────
        // 4.1 大柔光底（蓄力时明显扩张）
        var haloR = (56 + 48 * glowK) * coreK
        var halo = ctx.createRadialGradient(tx, ty, 0, tx, ty, haloR)
        halo.addColorStop(0.0, GX.rgba(coreColor, 0.58 * a))
        halo.addColorStop(0.32, GX.rgba(accentColor, 0.30 * a))
        halo.addColorStop(0.66, GX.rgba(accentColor, 0.09 * a))
        halo.addColorStop(1.0, GX.rgba(accentColor, 0))
        ctx.fillStyle = halo
        ctx.beginPath()
        ctx.arc(tx, ty, haloR, 0, Math.PI * 2)
        ctx.fill()

        // 4.2 主色光球
        var midR = 26 * coreK
        var mid = ctx.createRadialGradient(tx, ty, 0, tx, ty, midR)
        mid.addColorStop(0.0, GX.rgba("#FFFFFF", 0.92 * a))
        mid.addColorStop(0.34, GX.rgba(coreColor, 0.88 * a))
        mid.addColorStop(0.72, GX.rgba(accentColor, 0.36 * a))
        mid.addColorStop(1.0, GX.rgba(accentColor, 0))
        ctx.fillStyle = mid
        ctx.beginPath()
        ctx.arc(tx, ty, midR, 0, Math.PI * 2)
        ctx.fill()

        // 4.3 星芒：横向 / 纵向拉长 + 斜向短芒
        var glintLen = (42 + 30 * glowK) * coreK
        var dirs = [[1, 0, 1.0], [0, 1, 1.0], [0.707, 0.707, 0.42], [0.707, -0.707, 0.42]]
        for (i = 0; i < dirs.length; ++i) {
            var dx = dirs[i][0]
            var dy = dirs[i][1]
            var k = dirs[i][2]
            var len = glintLen * k
            var gx1 = tx - dx * len
            var gy1 = ty - dy * len
            var gx2 = tx + dx * len
            var gy2 = ty + dy * len
            var lg = ctx.createLinearGradient(gx1, gy1, gx2, gy2)
            lg.addColorStop(0.0, GX.rgba("#FFF6E0", 0))
            lg.addColorStop(0.5, GX.rgba("#FFFDF6", (0.82 - 0.28 * (1 - k)) * a))
            lg.addColorStop(1.0, GX.rgba("#FFF6E0", 0))
            ctx.strokeStyle = lg
            ctx.lineWidth = k > 0.9 ? 1.6 : 1.1
            ctx.beginPath()
            ctx.moveTo(gx1, gy1)
            ctx.lineTo(gx2, gy2)
            ctx.stroke()
        }

        // 4.4 亮核：白热中心
        var hotR = Math.max(2, 10 * coreK)
        var hot = ctx.createRadialGradient(tx, ty, 0, tx, ty, hotR)
        hot.addColorStop(0.0, GX.rgba("#FFFFFF", 0.98 * a))
        hot.addColorStop(0.48, GX.rgba("#FFF7E6", 0.82 * a))
        hot.addColorStop(1.0, GX.rgba(coreColor, 0))
        ctx.fillStyle = hot
        ctx.beginPath()
        ctx.arc(tx, ty, hotR, 0, Math.PI * 2)
        ctx.fill()

        ctx.globalCompositeOperation = "source-over"
    }
}
