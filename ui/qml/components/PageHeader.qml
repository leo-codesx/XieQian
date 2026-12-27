import QtQuick

import ".."

/*!
    页面大标题 · V1.3.0（浅色 iOS 大标题）。
    - 可选金色小标 eyebrow（金色短线 + 大写小字，压暗一档金保证对比度），为空时不占高度
    - 朱砂小印 + 30px 墨色大标题，右侧 actions 插槽与副标题保持原 API
    - 外层留白默认左右 16、上下 24；页面已有自己的边距时可传 0 覆盖
*/
Item {
    id: root

    property string title: ""
    property string subtitle: ""
    // 金色小标（可选，默认空，不影响旧调用方高度）
    property string eyebrow: ""
    // 标题左侧朱砂「签」印（默认显示）
    property bool showSeal: true
    property alias actions: actionSlot.data
    property int horizontalPadding: Theme.space4
    property int topPadding: Theme.space5
    property int bottomPadding: Theme.space5

    implicitHeight: titleColumn.implicitHeight + topPadding + bottomPadding
    height: implicitHeight

    Column {
        id: titleColumn

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: root.horizontalPadding
        anchors.rightMargin: root.horizontalPadding
        anchors.topMargin: root.topPadding
        spacing: 6

        // 金色小标：短线 + eyebrow；未设置时不占高度
        Item {
            width: parent.width
            height: root.eyebrow.length > 0 ? 16 : 0
            visible: height > 0

            Rectangle {
                id: eyebrowLine

                width: 18
                height: 2
                radius: 1
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.gold
            }

            Text {
                anchors.left: eyebrowLine.right
                anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                text: root.eyebrow
                color: Theme.goldText
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontMicro
                font.weight: Theme.weightDemiBold
                font.letterSpacing: 2.4
            }
        }

        // 印章 + 大标题
        Item {
            width: parent.width
            height: 40

            Rectangle {
                id: seal

                visible: root.showSeal
                width: 28
                height: 28
                radius: 9
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: "#C95743" }
                    GradientStop { position: 1.0; color: "#A13A2C" }
                }
                border.width: 1
                border.color: Theme.withAlpha(Theme.goldBright, 0.82)

                // 顶部暖白高光，像一枚压印的签印
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 5
                    anchors.rightMargin: 5
                    anchors.topMargin: 1
                    height: 1
                    color: Theme.withAlpha(Theme.white, 0.35)
                }

                Text {
                    anchors.centerIn: parent
                    text: "签"
                    color: Theme.onHero
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                }
            }

            Text {
                anchors.left: seal.visible ? seal.right : parent.left
                anchors.leftMargin: seal.visible ? 12 : 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.title
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontLargeTitle
                font.weight: Theme.weightBold
                elide: Text.ElideRight
            }
        }

        Text {
            width: parent.width
            visible: root.subtitle.length > 0
            text: root.subtitle
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            elide: Text.ElideRight
        }
    }

    Item {
        id: actionSlot

        anchors.right: parent.right
        anchors.rightMargin: root.horizontalPadding
        anchors.verticalCenter: titleColumn.verticalCenter
    }
}
