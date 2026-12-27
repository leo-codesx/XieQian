import QtQuick

import "../.."
import "GenshinStyle.js" as GX

/*!
    十连结果网格 · V1.3.0。
    - 5 列 × 2 行（10 张），顺序严格等于 results 数组（左→右、上→下）；
    - 最高稀有度那张（topIndex）在网格出现时即已揭示并带光环；
      其余 9 张按 stagger（默认 70ms）依次 opacity + scale(0.92→1.0) 出现；
    - 顶部标题 + 稀有度统计徽标；卡片尺寸随窗口高度自适应（1000×680 / 1200×800 均不裁切）；
    - 完整逐抽模式由 Overlay 传入 stagger=30 / appearDuration=220，全部卡片按顺序快速落位。
*/
Item {
    id: root

    property var items: []
    property int topIndex: 0
    property real gridTime: 0
    property real stagger: 70
    property real appearDuration: 240
    property real gridOpacity: 1
    property int maxRarity: 3
    property bool hasFeatured: false
    property bool hasRadiance: false

    readonly property int count: items ? items.length : 0
    readonly property var summary: GX.summarize(items)
    readonly property real headerH: 50
    readonly property real gap: 12
    readonly property real cardW: {
        var byW = (width - 72 - 4 * 14) / 5
        var byH = (height - headerH - gap - 14) / 2 / 1.38
        return Math.round(Math.max(96, Math.min(166, byW, byH)))
    }
    readonly property real cardH: Math.round(cardW * 1.38)
    readonly property var chips: {
        var s = root.summary
        var out = []
        if (s.count5 > 0)
            out.push({ text: "5★ ×" + s.count5, fg: "#FFE7B8", bg: GX.rgba("#F2C879", 0.16), border: GX.rgba("#F2C879", 0.55) })
        if (s.count4 > 0)
            out.push({ text: "4★ ×" + s.count4, fg: "#E2CCFA", bg: GX.rgba("#B58BE0", 0.16), border: GX.rgba("#B58BE0", 0.52) })
        if (s.count3 > 0)
            out.push({ text: "3★ ×" + s.count3, fg: "#C7E2FA", bg: GX.rgba("#6FA8DC", 0.14), border: GX.rgba("#6FA8DC", 0.45) })
        if (s.featured)
            out.push({ text: "含限定 UP", fg: "#FFE9BE", bg: GX.rgba("#F2C879", 0.24), border: GX.rgba("#FFE2AC", 0.62) })
        if (s.radiance)
            out.push({ text: "含捕获明光", fg: "#FFE3EC", bg: GX.rgba("#F6C6D8", 0.22), border: GX.rgba("#F6C6D8", 0.62) })
        return out
    }

    opacity: gridOpacity

    function appearFor(i) {
        if (root.appearDuration <= 0.5)
            return 1
        if (i === root.topIndex)
            return 1
        var order = i < root.topIndex ? i : i - 1
        var delay = (order + 1) * root.stagger
        return GX.clamp((root.gridTime - delay) / root.appearDuration, 0, 1)
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 4
        spacing: 0

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "祈 愿 结 果"
            color: "#F2C879"
            font.family: Theme.fontFamily
            font.pixelSize: 10
            font.letterSpacing: 4
            font.weight: Font.DemiBold
        }

        Item { width: 1; height: 5 }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "十连祈愿"
                color: Theme.onHero
                font.family: Theme.fontFamily
                font.pixelSize: 21
                font.weight: Font.Bold
                font.letterSpacing: 1.5
            }

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5

                Repeater {
                    model: root.chips

                    delegate: Rectangle {
                        width: chipLabel.implicitWidth + 14
                        height: 21
                        radius: 10.5
                        color: modelData.bg
                        border.width: 1
                        border.color: modelData.border

                        Text {
                            id: chipLabel
                            anchors.centerIn: parent
                            text: modelData.text
                            color: modelData.fg
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.4
                        }
                    }
                }
            }
        }

        Item { width: 1; height: root.gap }

        Grid {
            id: grid
            anchors.horizontalCenter: parent.horizontalCenter
            columns: 5
            columnSpacing: 14
            rowSpacing: 14

            Repeater {
                model: root.items

                delegate: GenshinMiniCard {
                    width: root.cardW
                    height: root.cardH
                    item: modelData
                    isTop: index === root.topIndex
                    appear: root.appearFor(index)
                }
            }
        }
    }

    // 空结果兜底（正常情况下不会出现）
    Text {
        anchors.centerIn: parent
        visible: root.count === 0
        text: "本次祈愿没有结果"
        color: Theme.onHeroMuted
        font.family: Theme.fontFamily
        font.pixelSize: 14
    }
}
