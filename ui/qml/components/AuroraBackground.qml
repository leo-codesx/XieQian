import QtQuick

import ".."

/*!
    内容区背景 · V1.3.0（浅色 iOS 画布 + Liquid Glass 底色）。
    暖白画布上叠青玉 / 鎏金 / 淡粉柔光 + 极淡纸纹与「签」水印，为上层悬浮玻璃提供可折射的柔和底色。
    静态 Canvas 一次绘制，不参与布局与输入；上层浮尘是轻量矩形动画，关闭「动效」时全部停住。
    页面本身保持透明，由本组件统一铺底。
*/
Item {
    id: root

    property bool animated: true

    anchors.fill: parent
    clip: true

    Canvas {
        id: wash

        anchors.fill: parent

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()

        onPaint: {
            if (width <= 0 || height <= 0)
                return

            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var w = width
            var h = height
            var span = Math.max(w, h)

            // 暖白画布：左上更亮、右下略暖
            var canvas = ctx.createLinearGradient(0, 0, w, h)
            canvas.addColorStop(0.0, "#FBFAF8")
            canvas.addColorStop(0.5, "#F5F3EF")
            canvas.addColorStop(1.0, "#F1EEE7")
            ctx.fillStyle = canvas
            ctx.fillRect(0, 0, w, h)

            // 左上青玉柔光
            var jade = ctx.createRadialGradient(w * 0.06, h * 0.02, 0,
                                                w * 0.06, h * 0.02, span * 0.66)
            jade.addColorStop(0.0, "rgba(45,125,110,0.18)")
            jade.addColorStop(0.40, "rgba(45,125,110,0.07)")
            jade.addColorStop(1.0, "rgba(45,125,110,0)")
            ctx.fillStyle = jade
            ctx.fillRect(0, 0, w, h)

            // 右上鎏金光晕
            var gold = ctx.createRadialGradient(w * 0.93, h * 0.04, 0,
                                                w * 0.93, h * 0.04, span * 0.58)
            gold.addColorStop(0.0, "rgba(216,178,106,0.30)")
            gold.addColorStop(0.42, "rgba(216,178,106,0.10)")
            gold.addColorStop(1.0, "rgba(216,178,106,0)")
            ctx.fillStyle = gold
            ctx.fillRect(0, 0, w, h)

            // 右下淡粉柔光
            var rose = ctx.createRadialGradient(w * 0.84, h * 0.94, 0,
                                                w * 0.84, h * 0.94, span * 0.48)
            rose.addColorStop(0.0, "rgba(230,168,178,0.14)")
            rose.addColorStop(0.55, "rgba(230,168,178,0.04)")
            rose.addColorStop(1.0, "rgba(230,168,178,0)")
            ctx.fillStyle = rose
            ctx.fillRect(0, 0, w, h)

            // 左下淡黛蓝柔光
            var blue = ctx.createRadialGradient(w * 0.04, h * 0.96, 0,
                                                w * 0.04, h * 0.96, span * 0.42)
            blue.addColorStop(0.0, "rgba(70,130,160,0.10)")
            blue.addColorStop(0.6, "rgba(70,130,160,0.025)")
            blue.addColorStop(1.0, "rgba(70,130,160,0)")
            ctx.fillStyle = blue
            ctx.fillRect(0, 0, w, h)

            // 右上角同心金线：像签筒口沿的装饰
            ctx.save()
            ctx.translate(w - 86, 12)
            for (var ring = 0; ring < 4; ++ring) {
                ctx.beginPath()
                ctx.arc(0, 0, 150 + ring * 46, 0, Math.PI * 2)
                ctx.lineWidth = ring === 0 ? 1.4 : 1.0
                ctx.strokeStyle = ring === 0 ? "rgba(184,148,63,0.16)"
                                             : "rgba(184,148,63,0.07)"
                ctx.stroke()
            }
            ctx.restore()

            // 左下角淡青弧线
            ctx.save()
            ctx.translate(26, h - 12)
            for (var arc = 0; arc < 3; ++arc) {
                ctx.beginPath()
                ctx.arc(0, 0, 130 + arc * 54, Math.PI * 1.05, Math.PI * 1.72)
                ctx.lineWidth = 1.2
                ctx.strokeStyle = "rgba(45,125,110,0.09)"
                ctx.stroke()
            }
            ctx.restore()

            // 右下角淡「签」水印
            ctx.save()
            ctx.globalAlpha = 0.035
            ctx.fillStyle = "#2D7D6E"
            ctx.font = "bold " + Math.round(Math.min(w, h) * 0.42)
                       + "px 'Microsoft YaHei UI', 'Noto Sans CJK SC', 'PingFang SC', sans-serif"
            ctx.textAlign = "right"
            ctx.textBaseline = "bottom"
            ctx.fillText("签", w - 34, h - 18)
            ctx.restore()

            // 纸纹：稀疏的细小金/墨颗粒，避免纯色背景发空
            var grains = Math.min(240, Math.round(w * h / 4600))
            for (var i = 0; i < grains; ++i) {
                var gx = ((i * 7919 + 37) % 9973) / 9973 * w
                var gy = ((i * 104729 + 101) % 9967) / 9967 * h
                var size = 1 + (i % 3) * 0.4
                ctx.fillStyle = i % 5 === 0 ? "rgba(184,148,63,0.055)"
                                            : "rgba(28,28,30,0.022)"
                ctx.fillRect(gx, gy, size, size)
            }
        }
    }

    // 缓慢上浮的浮尘：只做观感，不接收输入
    Repeater {
        model: 10

        delegate: Rectangle {
            id: mote

            readonly property real baseX: root.width * ((index * 67 + 11) % 100) / 100
            readonly property real startY: root.height * (0.55 + 0.42 * ((index * 41 + 7) % 100) / 100)

            x: baseX
            y: startY
            width: 2 + index % 3
            height: width
            radius: width / 2
            color: index % 3 === 0 ? Theme.goldBright : Theme.primaryEnd
            visible: root.animated
            enabled: false

            NumberAnimation on y {
                running: root.animated
                loops: Animation.Infinite
                from: mote.startY
                to: mote.startY - root.height * 0.36
                duration: 9000 + (index % 5) * 1300
                easing.type: Easing.Linear
            }

            SequentialAnimation on opacity {
                running: root.animated
                loops: Animation.Infinite

                NumberAnimation {
                    from: 0.0
                    to: 0.12 + (index % 3) * 0.035
                    duration: 2400 + (index % 4) * 360
                    easing.type: Easing.InOutSine
                }

                NumberAnimation {
                    from: 0.12
                    to: 0.0
                    duration: 3000 + (index % 3) * 480
                    easing.type: Easing.InOutSine
                }
            }
        }
    }
}
