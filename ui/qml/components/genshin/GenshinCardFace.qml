import QtQuick

import "../.."
import "GenshinStyle.js" as GX

/*!
    祈愿签卡 · 正面（V1.3.0）。
    - 大卡与十连小卡共用：compact=true 时缩排为紧凑版；
    - 正面：稀有度纸色渐变 + 光晕/放射纹 + 星点 + 回纹角饰 + 金环 + 朱砂「签」印；
    - 名称拆为前缀（鎏金/素笺…）与主名（上上签/平安签…），带 ★ 星级、UP / 捕获明光徽标；
    - 配色严格按稀有度：3★ 蓝 / 4★ 紫 / 5★ 金 / 明光粉金；不依赖 ShaderEffect。
*/
Item {
    id: root

    property var item: ({})
    property bool compact: false
    property real flash: 0

    readonly property int rarity: GX.rarityOf(item)
    readonly property bool radiance: GX.isRadianceItem(item)
    readonly property bool featured: GX.isFeaturedItem(item)
    readonly property var info: GX.rarityInfo(rarity, radiance)
    readonly property var nameParts: GX.splitName(item && item.name !== undefined ? item.name : "")
    readonly property string starsText: {
        var n = rarity
        var s = ""
        for (var i = 0; i < n; ++i)
            s += "★"
        return s
    }
    readonly property bool showRarityPill: !featured && !radiance
    readonly property string rarityPillText: rarity >= 5 ? "五星签" : (rarity === 4 ? "四星签" : "三星签")
    readonly property real emblemY: height * 0.68
    readonly property real emblemR: width * (compact ? 0.150 : 0.148)

    // 卡片投影/外光由 Overlay 的 Aura 与 MiniCard 负责；这里只画正面本体。
    Canvas {
        id: canvas

        anchors.fill: parent
        antialiasing: true

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        onPaint: root.paint(canvas)
    }

    // ── 文本层（QML Text 字体更清晰，Canvas 只画纹样）──────────
    Column {
        id: nameBlock

        anchors.horizontalCenter: parent.horizontalCenter
        y: root.compact ? Math.round(root.height * 0.052) : Math.round(root.height * 0.105)
        spacing: 0

        // 星级
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.starsText
            color: root.info.star
            font.family: Theme.fontFamily
            font.pixelSize: root.compact ? 11 : 16
            font.weight: Font.DemiBold
            font.letterSpacing: root.compact ? 1.5 : 3.5
        }

        Item { width: 1; height: root.compact ? 2 : 7 }

        // 前缀（鎏金 / 素笺 …），两侧细线
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.nameParts.hasPrefix
            spacing: root.compact ? 5 : 8
            height: root.compact ? 12 : 16

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: root.compact ? 12 : 22
                height: 1
                color: GX.rgba(root.info.base, 0.65)
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: GX.spaced(root.nameParts.prefix, root.compact ? " " : "  ")
                color: root.info.deep
                font.family: Theme.fontFamily
                font.pixelSize: root.compact ? 9 : 12
                font.weight: Font.DemiBold
                font.letterSpacing: root.compact ? 0.6 : 1.2
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: root.compact ? 12 : 22
                height: 1
                color: GX.rgba(root.info.base, 0.65)
            }
        }

        Item { width: 1; height: root.nameParts.hasPrefix ? (root.compact ? 2 : 4) : (root.compact ? 3 : 8) }

        // 主名
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.nameParts.main
            color: root.info.ink
            font.family: Theme.fontFamily
            font.pixelSize: root.compact ? 19 : 35
            font.weight: Font.Bold
            font.letterSpacing: root.compact ? 1.2 : 2.6
            style: Text.Raised
            styleColor: GX.rgba("#FFFFFF", 0.55)
        }

        Item { width: 1; height: root.compact ? 5 : 11 }

        // 分隔饰：线-菱-线
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: root.compact ? 5 : 8
            height: root.compact ? 5 : 7

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: root.compact ? 16 : 30
                height: 1
                color: GX.rgba(root.info.base, 0.62)
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: root.compact ? 4 : 6
                height: width
                rotation: 45
                color: root.info.base
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: root.compact ? 16 : 30
                height: 1
                color: GX.rgba(root.info.base, 0.62)
            }
        }

        Item { width: 1; height: root.compact ? 5 : 10 }

        // 徽标：UP / 捕获明光 / 稀有度签
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: root.compact ? 4 : 6
            visible: root.featured || root.radiance || root.showRarityPill

            // 限定 UP
            Rectangle {
                visible: root.featured
                width: upLabel.implicitWidth + (root.compact ? 12 : 16)
                height: root.compact ? 17 : 21
                radius: height / 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#F2D08C" }
                    GradientStop { position: 0.55; color: "#D9AE5C" }
                    GradientStop { position: 1.0; color: "#B8943F" }
                }
                border.width: 1
                border.color: Qt.rgba(255 / 255, 244 / 255, 214 / 255, 0.65)

                Text {
                    id: upLabel
                    anchors.centerIn: parent
                    text: "限定 UP"
                    color: "#33240F"
                    font.family: Theme.fontFamily
                    font.pixelSize: root.compact ? 8 : 10
                    font.weight: Font.Bold
                    font.letterSpacing: root.compact ? 0.4 : 0.8
                }
            }

            // 捕获明光
            Rectangle {
                visible: root.radiance
                width: radLabel.implicitWidth + (root.compact ? 12 : 16)
                height: root.compact ? 17 : 21
                radius: height / 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#F8C9DA" }
                    GradientStop { position: 0.55; color: "#F6C6D8" }
                    GradientStop { position: 1.0; color: "#F0C27A" }
                }
                border.width: 1
                border.color: Qt.rgba(255 / 255, 248 / 255, 236 / 255, 0.72)

                Text {
                    id: radLabel
                    anchors.centerIn: parent
                    text: "捕获明光"
                    color: "#5A2A3A"
                    font.family: Theme.fontFamily
                    font.pixelSize: root.compact ? 8 : 10
                    font.weight: Font.Bold
                    font.letterSpacing: root.compact ? 0.3 : 0.6
                }
            }

            // 稀有度签（非 UP / 非明光）
            Rectangle {
                visible: root.showRarityPill
                width: rarLabel.implicitWidth + (root.compact ? 12 : 16)
                height: root.compact ? 17 : 21
                radius: height / 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: root.info.pillTop }
                    GradientStop { position: 1.0; color: root.info.pillBottom }
                }
                border.width: 1
                border.color: Qt.rgba(255 / 255, 250 / 255, 240 / 255, 0.55)

                Text {
                    id: rarLabel
                    anchors.centerIn: parent
                    text: root.rarityPillText
                    color: root.info.pillInk
                    font.family: Theme.fontFamily
                    font.pixelSize: root.compact ? 8 : 10
                    font.weight: Font.Bold
                    font.letterSpacing: root.compact ? 0.4 : 0.8
                }
            }
        }
    }

    // 朱砂「签」印（与 Canvas 的菱形印章同心）
    Item {
        x: root.width / 2
        y: root.emblemY
        width: 1
        height: 1

        Text {
            anchors.centerIn: parent
            text: "签"
            color: root.info.sealInk
            font.family: Theme.fontFamily
            font.pixelSize: root.compact ? 14 : 27
            font.weight: Font.Bold
            style: Text.Raised
            styleColor: root.radiance ? "rgba(90,42,58,0.35)" : "rgba(60,22,16,0.55)"
        }
    }

    // 底部品牌微字（仅大卡）
    Column {
        visible: !root.compact
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.round(root.height * 0.032)
        spacing: 3

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "撷 签 · 撷 光 祈 愿"
            color: root.info.deep
            opacity: 0.80
            font.family: Theme.fontFamily
            font.pixelSize: 10
            font.letterSpacing: 1.4
            font.weight: Font.DemiBold
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "愿 你 所 求 皆 如 愿"
            color: root.info.deep
            opacity: 0.55
            font.family: Theme.fontFamily
            font.pixelSize: 9
            font.letterSpacing: 1.6
        }
    }

    // 翻面瞬间的柔光闪白（由 Overlay 的 cardFlash 驱动）
    Rectangle {
        anchors.fill: parent
        radius: root.compact ? 14 : 22
        color: "#FFFDF6"
        opacity: root.flash * 0.72
        visible: root.flash > 0.004
    }

    // ── Canvas 绘制 ────────────────────────────────────────────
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

        var info = root.info
        var compact = root.compact
        var rad = compact ? 14 : 22
        var R = root.emblemR
        var cx = w / 2
        var cy = root.emblemY
        var S = w / 280
        var i

        ctx.save()
        roundRect(ctx, 0, 0, w, h, rad)
        ctx.clip()

        // ── 1. 纸面底色：稀有度暖色渐变 ─────────────────────────
        var bg = ctx.createLinearGradient(0, 0, w * 0.42, h)
        bg.addColorStop(0.0, info.paperTop)
        bg.addColorStop(0.52, info.paperTop)
        bg.addColorStop(0.82, info.paperBottom)
        bg.addColorStop(1.0, info.paperDeep)
        ctx.fillStyle = bg
        ctx.fillRect(0, 0, w, h)

        // 顶部受光
        var topGlow = ctx.createRadialGradient(w * 0.5, h * 0.04, 0, w * 0.5, h * 0.04, Math.max(w, h) * 0.74)
        topGlow.addColorStop(0.0, GX.rgba("#FFFFFF", 0.62))
        topGlow.addColorStop(0.42, GX.rgba("#FFFFFF", 0.18))
        topGlow.addColorStop(1.0, GX.rgba("#FFFFFF", 0))
        ctx.fillStyle = topGlow
        ctx.fillRect(0, 0, w, h)

        // 底部稀有度色晕
        var bottomGlow = ctx.createRadialGradient(cx, cy + R * 2.2, 0, cx, cy + R * 2.2, w * 0.92)
        bottomGlow.addColorStop(0.0, GX.rgba(info.base, 0.30))
        bottomGlow.addColorStop(0.55, GX.rgba(info.base, 0.10))
        bottomGlow.addColorStop(1.0, GX.rgba(info.base, 0))
        ctx.fillStyle = bottomGlow
        ctx.fillRect(0, 0, w, h)

        // ── 2. 放射光纹：从签印向四周展开（5★/明光更盛）─────────
        var rayCount = root.radiance ? 24 : (root.rarity >= 5 ? 22 : (root.rarity === 4 ? 16 : 12))
        var rayLen = Math.max(w, h) * 0.90
        var rayAlpha = root.radiance ? 0.11 : (root.rarity >= 5 ? 0.11 : (root.rarity === 4 ? 0.075 : 0.06))
        for (i = 0; i < rayCount; ++i) {
            var a = (i / rayCount) * Math.PI * 2 + 0.12
            var half = (i % 2 === 0) ? 0.050 : 0.022
            var rg = ctx.createRadialGradient(cx, cy, R * 1.15, cx, cy, rayLen)
            rg.addColorStop(0.0, GX.rgba(info.base, rayAlpha))
            rg.addColorStop(0.62, GX.rgba(info.base, rayAlpha * 0.42))
            rg.addColorStop(1.0, GX.rgba(info.base, 0))
            ctx.fillStyle = rg
            ctx.beginPath()
            ctx.moveTo(cx, cy)
            ctx.arc(cx, cy, rayLen, a - half, a + half)
            ctx.closePath()
            ctx.fill()
        }

        // ── 3. 星点 / 星芒（避开文字区，主要分布在四角与下半部）──
        var starCount = compact ? 12 : 24
        for (i = 0; i < starCount; ++i) {
            var sx = GX.hash(i * 1.73 + 3.1) * w
            var sy = GX.hash(i * 3.07 + 8.3) * h
            // 中心名称区留白
            if (sy > h * 0.20 && sy < h * 0.44 && sx > w * 0.18 && sx < w * 0.82) {
                sy = (sy + h * 0.30) % h
            }
            var sr = (0.6 + GX.hash(i * 5.21 + 0.9) * 1.5) * (compact ? 0.75 : 1.0)
            var sa = 0.26 + GX.hash(i * 7.7 + 1.4) * 0.5
            ctx.beginPath()
            ctx.arc(sx, sy, sr, 0, Math.PI * 2)
            ctx.fillStyle = GX.rgba(info.deep, sa * 0.55)
            ctx.fill()
        }
        // 四角十字星芒
        var glints = compact
                ? [[0.14, 0.12, 0.7], [0.86, 0.16, 0.6]]
                : [[0.15, 0.13, 1.0], [0.85, 0.17, 0.9], [0.12, 0.78, 0.8], [0.88, 0.80, 0.85]]
        for (i = 0; i < glints.length; ++i) {
            var gx = glints[i][0] * w
            var gy = glints[i][1] * h
            var gl = (compact ? 5 : 9) * glints[i][2] * Math.max(0.7, S)
            drawGlint(ctx, gx, gy, gl, GX.rgba(info.deep, 0.62))
        }

        // ── 4. 底部弧纹：两段同心弧线 + 小点 ────────────────────
        ctx.save()
        ctx.strokeStyle = GX.rgba(info.base, 0.24)
        ctx.lineWidth = 1
        ctx.beginPath()
        ctx.arc(cx, h * 1.16, w * 0.78, Math.PI * 1.10, Math.PI * 1.90)
        ctx.stroke()
        ctx.strokeStyle = GX.rgba(info.base, 0.14)
        ctx.beginPath()
        ctx.arc(cx, h * 1.22, w * 0.92, Math.PI * 1.12, Math.PI * 1.88)
        ctx.stroke()
        ctx.restore()

        // 顶部小三角角饰
        ctx.save()
        var topOrn = compact ? 9 : 16
        ctx.strokeStyle = GX.rgba(info.deep, 0.46)
        ctx.lineWidth = compact ? 1 : 1.3
        ctx.beginPath()
        ctx.moveTo(cx - topOrn, compact ? 8 : 13)
        ctx.lineTo(cx, compact ? 4 : 6)
        ctx.lineTo(cx + topOrn, compact ? 8 : 13)
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(cx, compact ? 9 : 15, compact ? 1.2 : 1.8, 0, Math.PI * 2)
        ctx.fillStyle = GX.rgba(info.deep, 0.66)
        ctx.fill()
        ctx.restore()

        // ── 5. 签印光晕 + 金环 + 菱形朱砂印 ─────────────────────
        var sealGlow = ctx.createRadialGradient(cx, cy, 0, cx, cy, R * 2.6)
        sealGlow.addColorStop(0.0, GX.rgba(info.base, 0.46))
        sealGlow.addColorStop(0.48, GX.rgba(info.base, 0.20))
        sealGlow.addColorStop(1.0, GX.rgba(info.base, 0))
        ctx.fillStyle = sealGlow
        ctx.beginPath()
        ctx.arc(cx, cy, R * 2.6, 0, Math.PI * 2)
        ctx.fill()

        // 外环断弧
        ctx.strokeStyle = GX.rgba(info.deep, 0.58)
        ctx.lineWidth = compact ? 1.2 : 1.7
        ctx.beginPath()
        ctx.arc(cx, cy, R * 1.58, -2.72, -1.12)
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(cx, cy, R * 1.58, -0.58, 1.20)
        ctx.stroke()
        // 内环
        ctx.strokeStyle = GX.rgba(info.base, 0.62)
        ctx.lineWidth = compact ? 0.9 : 1.2
        ctx.beginPath()
        ctx.arc(cx, cy, R * 1.34, 0, Math.PI * 2)
        ctx.stroke()
        // 环形刻度点
        for (i = 0; i < 20; ++i) {
            var ta = (i / 20) * Math.PI * 2
            var tr = R * 1.46
            ctx.beginPath()
            ctx.arc(cx + Math.cos(ta) * tr, cy + Math.sin(ta) * tr,
                    i % 5 === 0 ? (compact ? 1.3 : 2.0) : (compact ? 0.7 : 1.0), 0, Math.PI * 2)
            ctx.fillStyle = i % 5 === 0 ? GX.rgba(info.deep, 0.62) : GX.rgba(info.base, 0.56)
            ctx.fill()
        }
        // 四向小菱形
        for (i = 0; i < 4; ++i) {
            var da = i * Math.PI / 2 + Math.PI / 4
            var dx = cx + Math.cos(da) * R * 1.46
            var dy = cy + Math.sin(da) * R * 1.46
            ctx.save()
            ctx.translate(dx, dy)
            ctx.rotate(Math.PI / 4)
            var ds = compact ? 5.2 : 8
            ctx.fillStyle = GX.rgba(info.deep, 0.72)
            ctx.fillRect(-ds / 2, -ds / 2, ds, ds)
            ctx.restore()
        }

        // 菱形朱砂印
        ctx.save()
        ctx.translate(cx, cy)
        ctx.rotate(Math.PI / 4)
        var side = R * 1.24
        var sealGrad = ctx.createLinearGradient(-side / 2, -side / 2, side / 2, side / 2)
        if (root.radiance) {
            sealGrad.addColorStop(0.0, "#FFE3EC")
            sealGrad.addColorStop(0.50, "#F6C6D8")
            sealGrad.addColorStop(1.0, "#E7A3C0")
        } else {
            sealGrad.addColorStop(0.0, "#DB6E58")
            sealGrad.addColorStop(0.52, "#C0503C")
            sealGrad.addColorStop(1.0, "#963526")
        }
        roundRect(ctx, -side / 2, -side / 2, side, side, compact ? 4 : 6)
        ctx.fillStyle = sealGrad
        ctx.fill()
        ctx.lineWidth = compact ? 1.2 : 1.7
        ctx.strokeStyle = root.radiance ? "rgba(255,250,240,0.88)" : "rgba(255,228,176,0.90)"
        ctx.stroke()
        roundRect(ctx, -side / 2 + (compact ? 2.5 : 4), -side / 2 + (compact ? 2.5 : 4),
                  side - (compact ? 5 : 8), side - (compact ? 5 : 8), compact ? 2 : 3)
        ctx.lineWidth = 1
        ctx.strokeStyle = root.radiance ? "rgba(255,252,246,0.55)" : "rgba(255,228,176,0.42)"
        ctx.stroke()
        ctx.restore()

        // ── 6. 四角回纹角饰 ─────────────────────────────────────
        var m = compact ? 6 : 11
        var len = compact ? 9 : 17
        var corners = [[m, m, 1, 1], [w - m, m, -1, 1], [m, h - m, 1, -1], [w - m, h - m, -1, -1]]
        ctx.strokeStyle = GX.rgba(info.deep, 0.46)
        ctx.lineWidth = compact ? 1 : 1.3
        for (i = 0; i < corners.length; ++i) {
            var ox = corners[i][0]
            var oy = corners[i][1]
            var ddx = corners[i][2]
            var ddy = corners[i][3]
            ctx.beginPath()
            ctx.moveTo(ox + ddx * len, oy)
            ctx.lineTo(ox + ddx * (compact ? 2.5 : 4), oy)
            ctx.quadraticCurveTo(ox, oy, ox, oy + ddy * (compact ? 2.5 : 4))
            ctx.lineTo(ox, oy + ddy * len)
            ctx.stroke()
        }

        // 顶部玻璃高光
        var sheen = ctx.createLinearGradient(0, 0, 0, h * 0.30)
        sheen.addColorStop(0.0, "rgba(255,255,255,0.50)")
        sheen.addColorStop(0.5, "rgba(255,255,255,0.14)")
        sheen.addColorStop(1.0, "rgba(255,255,255,0)")
        ctx.fillStyle = sheen
        ctx.fillRect(0, 0, w, h * 0.30)

        // 底部压暗，增加体积
        var shade = ctx.createLinearGradient(0, h * 0.72, 0, h)
        shade.addColorStop(0.0, "rgba(40,26,12,0)")
        shade.addColorStop(1.0, "rgba(40,26,12,0.10)")
        ctx.fillStyle = shade
        ctx.fillRect(0, h * 0.72, w, h * 0.28)
        ctx.restore()

        // ── 7. 边框：稀有度渐变 + 内高光细线 ─────────────────────
        roundRect(ctx, 0.9, 0.9, w - 1.8, h - 1.8, rad)
        var border = ctx.createLinearGradient(0, 0, w, h)
        border.addColorStop(0.0, info.borderA)
        border.addColorStop(0.36, info.borderB)
        border.addColorStop(0.62, GX.mixHex(info.borderB, "#FFFFFF", 0.22))
        border.addColorStop(1.0, info.borderA)
        ctx.strokeStyle = border
        ctx.lineWidth = compact ? 1.6 : 2.4
        ctx.stroke()

        roundRect(ctx, compact ? 3.2 : 5.2, compact ? 3.2 : 5.2,
                  w - (compact ? 6.4 : 10.4), h - (compact ? 6.4 : 10.4), Math.max(5, rad - (compact ? 3 : 5)))
        ctx.strokeStyle = "rgba(255,255,255,0.66)"
        ctx.lineWidth = 1
        ctx.stroke()
    }

    function drawGlint(ctx, x, y, len, color) {
        var lg = ctx.createLinearGradient(x - len, y, x + len, y)
        lg.addColorStop(0.0, "rgba(255,255,255,0)")
        lg.addColorStop(0.5, color)
        lg.addColorStop(1.0, "rgba(255,255,255,0)")
        ctx.strokeStyle = lg
        ctx.lineWidth = 1
        ctx.beginPath()
        ctx.moveTo(x - len, y)
        ctx.lineTo(x + len, y)
        ctx.stroke()
        var lg2 = ctx.createLinearGradient(x, y - len, x, y + len)
        lg2.addColorStop(0.0, "rgba(255,255,255,0)")
        lg2.addColorStop(0.5, color)
        lg2.addColorStop(1.0, "rgba(255,255,255,0)")
        ctx.strokeStyle = lg2
        ctx.beginPath()
        ctx.moveTo(x, y - len)
        ctx.lineTo(x, y + len)
        ctx.stroke()
    }
}
