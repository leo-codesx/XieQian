import QtQuick

import ".."

/*!
    分组卡片 · V1.3.0（浅色 iOS 白卡）。
    暖白纸面卡片 + 细暖灰描边 + 顶部高光 + 双层柔影 + 20 圆角。
    行按声明顺序垂直排列；行内分隔线由 ListRow 负责，卡片本身不画线。
    属性（cornerRadius / padding / spacing / 默认内容）与旧版完全兼容。
*/
Item {
    id: root

    property int cornerRadius: Theme.radiusListCard
    property int padding: 0
    property alias spacing: contentColumn.spacing
    default property alias contentData: contentColumn.data

    width: parent ? parent.width : 0
    implicitHeight: contentColumn.implicitHeight + padding * 2
    height: implicitHeight

    // 双层柔影：静态圆角矩形叠出扩散（不使用模糊/shader）
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 3
        anchors.bottomMargin: -9
        anchors.leftMargin: -4
        anchors.rightMargin: -4
        radius: root.cornerRadius + 4
        color: Theme.withAlpha(Theme.black, 0.045)
        z: -2
    }

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 5
        anchors.bottomMargin: -5
        anchors.leftMargin: -1
        anchors.rightMargin: -1
        radius: root.cornerRadius + 1
        color: Theme.withAlpha(Theme.black, 0.05)
        z: -1
    }

    Rectangle {
        id: body

        anchors.fill: parent
        radius: root.cornerRadius
        gradient: Theme.paperGradient

        // 顶部高光
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: root.cornerRadius
            anchors.rightMargin: root.cornerRadius
            height: 1
            color: Theme.withAlpha(Theme.white, 0.85)
        }

        CardShadow {}
    }

    Column {
        id: contentColumn
        x: root.padding
        y: root.padding
        width: parent.width - root.padding * 2
    }
}
