import QtQuick

import "GenshinStyle.js" as GX

/*!
    5★ boom · 单次全屏暖金/白闪光（Canvas 静态绘制，Overlay 只改 opacity）。
    - 视觉：暖白底 + 中心径向强光 + 水平变形镜头光斑；
    - 时间轴（80ms OutQuart 升到 0.85，220ms InCubic 衰减到 0）在 Overlay 中计算，
      本组件不做循环、不做闪烁；
    - 无 ShaderEffect；全屏只绘制一次，闪光是单属性透明度动画。
*/
Item {
    id: root

    property real centerX: width * 0.5
    property real centerY: height * 0.45
    property string tint: "#FFF6E6"
    property string gold: "#F2C879"

    onCenterXChanged: canvas.requestPaint()
    onCenterYChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()

    Canvas {
        id: canvas

        anchors.fill: parent
        antialiasing: true

        Component.onCompleted: requestPaint()
        onPaint: root.paint(canvas)

        Connections {
            target: root
            function onCenterXChanged() { canvas.requestPaint() }
            function onCenterYChanged() { canvas.requestPaint() }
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

        var cx = GX.clamp(root.centerX, 0, w)
        var cy = GX.clamp(root.centerY, 0, h)
        var maxSide = Math.max(w, h)

        // 全屏暖白底：让整幅画面被瞬间"洗亮"
        var wash = ctx.createLinearGradient(0, 0, 0, h)
        wash.addColorStop(0.0, GX.rgba("#FFF8EC", 0.50))
        wash.addColorStop(0.55, GX.rgba(root.tint, 0.62))
        wash.addColorStop(1.0, GX.rgba("#FFE9C4", 0.46))
        ctx.fillStyle = wash
        ctx.fillRect(0, 0, w, h)

        // 中心径向光爆
        var R = maxSide * 0.74
        var rad = ctx.createRadialGradient(cx, cy, 0, cx, cy, R)
        rad.addColorStop(0.0, "rgba(255,255,252,1)")
        rad.addColorStop(0.14, GX.rgba("#FFFDF4", 1.0))
        rad.addColorStop(0.30, GX.rgba(root.tint, 0.94))
        rad.addColorStop(0.48, GX.rgba(root.gold, 0.62))
        rad.addColorStop(0.68, GX.rgba(root.gold, 0.24))
        rad.addColorStop(0.86, GX.rgba("#FFD79A", 0.06))
        rad.addColorStop(1.0, GX.rgba("#FFD79A", 0))
        ctx.fillStyle = rad
        ctx.fillRect(0, 0, w, h)

        // 水平变形光斑（anamorphic streak）
        ctx.globalCompositeOperation = "lighter"
        var bandH = Math.max(18, h * 0.055)
        var hg = ctx.createLinearGradient(0, cy - bandH / 2, 0, cy + bandH / 2)
        hg.addColorStop(0.0, "rgba(255,250,238,0)")
        hg.addColorStop(0.44, "rgba(255,250,238,0.30)")
        hg.addColorStop(0.50, "rgba(255,255,252,0.82)")
        hg.addColorStop(0.56, "rgba(255,250,238,0.30)")
        hg.addColorStop(1.0, "rgba(255,250,238,0)")
        ctx.fillStyle = hg
        ctx.fillRect(0, cy - bandH / 2, w, bandH)

        // 水平长光带（两端淡出）
        var lg = ctx.createLinearGradient(0, 0, w, 0)
        lg.addColorStop(0.0, "rgba(255,246,226,0)")
        lg.addColorStop(0.22, "rgba(255,246,226,0.16)")
        lg.addColorStop(0.5, "rgba(255,255,250,0.52)")
        lg.addColorStop(0.78, "rgba(255,246,226,0.16)")
        lg.addColorStop(1.0, "rgba(255,246,226,0)")
        ctx.fillStyle = lg
        ctx.fillRect(0, cy - bandH * 0.18, w, bandH * 0.36)

        // 竖向短光柱
        var vg = ctx.createLinearGradient(0, cy - h * 0.26, 0, cy + h * 0.26)
        vg.addColorStop(0.0, "rgba(255,250,238,0)")
        vg.addColorStop(0.5, "rgba(255,252,244,0.40)")
        vg.addColorStop(1.0, "rgba(255,250,238,0)")
        ctx.fillStyle = vg
        ctx.fillRect(cx - 5, cy - h * 0.26, 10, h * 0.52)

        // 一圈刚开始扩散的细光环
        ctx.strokeStyle = "rgba(255,250,236,0.34)"
        ctx.lineWidth = 2
        ctx.beginPath()
        ctx.arc(cx, cy, Math.min(w, h) * 0.30, 0, Math.PI * 2)
        ctx.stroke()
        ctx.strokeStyle = "rgba(255,250,236,0.14)"
        ctx.lineWidth = 1.2
        ctx.beginPath()
        ctx.arc(cx, cy, Math.min(w, h) * 0.40, 0, Math.PI * 2)
        ctx.stroke()

        ctx.globalCompositeOperation = "source-over"
    }
}
