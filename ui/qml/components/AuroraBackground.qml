import QtQuick

import ".."

/*!
    内容区背景 · 宣纸底 + 青玉/鎏金光晕 + 淡墨签纹。
    静态 Canvas 一次绘制，不参与布局与输入；上层的浮尘使用轻量矩形动画，
    在关闭「动效」时全部停住。页面本身保持透明，由本组件统一铺底。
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

            // 宣纸底色：由暖白向浅米色轻微过渡
            var paper = ctx.createLinearGradient(0, 0, width, height)
            paper.addColorStop(0.0, "#F6F1E7")
            paper.addColorStop(0.55, "#F3EEE3")
            paper.addColorStop(1.0, "#EFE7D9")
            ctx.fillStyle = paper
            ctx.fillRect(0, 0, width, height)

            // 左上青玉光晕
            var jade = ctx.createRadialGradient(width * 0.08, height * 0.02, 0,
                                                width * 0.08, height * 0.02,
                                                Math.max(width, height) * 0.62)
            jade.addColorStop(0.0, "rgba(30,110,99,0.20)")
            jade.addColorStop(0.42, "rgba(30,110,99,0.07)")
            jade.addColorStop(1.0, "rgba(30,110,99,0)")
            ctx.fillStyle = jade
            ctx.fillRect(0, 0, width, height)

            // 右上鎏金光晕
            var gold = ctx.createRadialGradient(width * 0.92, height * 0.06, 0,
                                                width * 0.92, height * 0.06,
                                                Math.max(width, height) * 0.55)
            gold.addColorStop(0.0, "rgba(231,189,121,0.34)")
            gold.addColorStop(0.44, "rgba(231,189,121,0.10)")
            gold.addColorStop(1.0, "rgba(231,189,121,0)")
            ctx.fillStyle = gold
            ctx.fillRect(0, 0, width, height)

            // 右下朱砂微光
            var cinnabar = ctx.createRadialGradient(width * 0.96, height * 0.94, 0,
                                                    width * 0.96, height * 0.94,
                                                    Math.max(width, height) * 0.46)
            cinnabar.addColorStop(0.0, "rgba(189,71,54,0.10)")
            cinnabar.addColorStop(0.55, "rgba(189,71,54,0.03)")
            cinnabar.addColorStop(1.0, "rgba(189,71,54,0)")
            ctx.fillStyle = cinnabar
            ctx.fillRect(0, 0, width, height)

            // 左下黛蓝微光
            var blue = ctx.createRadialGradient(width * 0.04, height * 0.96, 0,
                                                width * 0.04, height * 0.96,
                                                Math.max(width, height) * 0.42)
            blue.addColorStop(0.0, "rgba(43,111,142,0.09)")
            blue.addColorStop(0.6, "rgba(43,111,142,0.02)")
            blue.addColorStop(1.0, "rgba(43,111,142,0)")
            ctx.fillStyle = blue
            ctx.fillRect(0, 0, width, height)

            // 右上角同心金线：像签筒口沿的装饰
            ctx.save()
            ctx.translate(width - 86, 12)
            for (var ring = 0; ring < 4; ++ring) {
                ctx.beginPath()
                ctx.arc(0, 0, 150 + ring * 46, 0, Math.PI * 2)
                ctx.lineWidth = ring === 0 ? 1.4 : 1.0
                ctx.strokeStyle = ring === 0 ? "rgba(192,143,75,0.16)"
                                             : "rgba(192,143,75,0.07)"
                ctx.stroke()
            }
            ctx.restore()

            // 左下角淡墨弧线
            ctx.save()
            ctx.translate(26, height - 12)
            for (var arc = 0; arc < 3; ++arc) {
                ctx.beginPath()
                ctx.arc(0, 0, 130 + arc * 54, Math.PI * 1.05, Math.PI * 1.72)
                ctx.lineWidth = 1.2
                ctx.strokeStyle = "rgba(30,110,99,0.08)"
                ctx.stroke()
            }
            ctx.restore()

            // 右下角淡墨「签」字水印
            ctx.save()
            ctx.globalAlpha = 0.045
            ctx.fillStyle = "#1E6E63"
            ctx.font = "bold " + Math.round(Math.min(width, height) * 0.42)
                       + "px 'Microsoft YaHei UI', 'Noto Sans CJK SC', 'PingFang SC', sans-serif"
            ctx.textAlign = "right"
            ctx.textBaseline = "bottom"
            ctx.fillText("签", width - 34, height - 18)
            ctx.restore()

            // 纸纹：稀疏的细小金/墨颗粒，避免纯色背景发空
            var grains = Math.min(260, Math.round(width * height / 4200))
            for (var i = 0; i < grains; ++i) {
                var gx = ((i * 7919 + 37) % 9973) / 9973 * width
                var gy = ((i * 104729 + 101) % 9967) / 9967 * height
                var size = 1 + (i % 3) * 0.4
                ctx.fillStyle = i % 5 === 0 ? "rgba(192,143,75,0.055)"
                                            : "rgba(27,42,39,0.032)"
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
                    to: 0.16 + (index % 3) * 0.04
                    duration: 2400 + (index % 4) * 360
                    easing.type: Easing.InOutSine
                }

                NumberAnimation {
                    from: 0.16
                    to: 0.0
                    duration: 3000 + (index % 3) * 480
                    easing.type: Easing.InOutSine
                }
            }
        }
    }
}
