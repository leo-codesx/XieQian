import QtQuick

import ".."

/*!
    分组卡片（墨玉金签）：暖白宣纸卡片 + 鎏金发丝描边 + 极浅暖色投影。
    行按声明顺序垂直排列；行内分隔线由 ListRow 负责，卡片本身不画线。
    属性（cornerRadius / padding / spacing / 默认内容）与旧版完全兼容。
*/
Item {
    id: root

    property int cornerRadius: Theme.radiusCard
    property int padding: 0
    property alias spacing: contentColumn.spacing
    default property alias contentData: contentColumn.data

    width: parent ? parent.width : 0
    implicitHeight: contentColumn.implicitHeight + padding * 2
    height: implicitHeight

    // 极浅暖色底影：不用滤镜/合成层，只在卡片下方垫 3px 半透明墨色
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 3
        radius: root.cornerRadius
        color: Theme.withAlpha(Theme.ink, 0.055)
        z: -2
    }

    Rectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        gradient: Theme.paperGradient

        // 顶部 1px 暖白高光，让纸面有受光感
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: root.cornerRadius
            anchors.rightMargin: root.cornerRadius
            height: 1
            color: Theme.withAlpha(Theme.white, 0.75)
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
