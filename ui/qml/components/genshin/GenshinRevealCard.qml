import QtQuick

import "GenshinStyle.js" as GX

/*!
    祈愿大卡 · V1.3.0（Y 轴翻转 + 正反面切换）。
    - 0° → 180° 绕 Y 轴翻转：背面在 0..90° 可见，正面在 90..180° 可见；
      正面内部再绕 Y 轴预旋转 180°，因此父级转到 180° 时正面正好正对观众；
    - 翻转中段由 Overlay 叠一层轻微 scale / 位移（透视感），并在正面出现瞬间给 flash 柔光；
    - 不启用多层 layer / MultiEffect；翻转本身是 2D 投影矩阵变换，软件渲染可用。
*/
Item {
    id: root

    property var item: ({})
    property real flip: 0        // 0 背面 → 1 正面（内部按 0..180° 映射）
    property real flash: 0       // 翻面瞬光 0..1

    readonly property bool frontVisible: flip >= 0.5

    // 阴影/厚度：底部略深的一层薄影（静态）
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 10
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        radius: 22
        color: "#000000"
        opacity: 0.26
        z: -1
    }

    Item {
        id: cardRoot

        anchors.fill: parent
        transformOrigin: Item.Center
        transform: Rotation {
            origin.x: root.width / 2
            origin.y: root.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: GX.clamp(root.flip, 0, 1) * 180
        }

        GenshinCardBack {
            anchors.fill: parent
            visible: !root.frontVisible
        }

        Item {
            id: frontWrap

            anchors.fill: parent
            visible: root.frontVisible
            transformOrigin: Item.Center
            // 预旋转 180°：父级 180° 时净旋转 360°（正对观众）
            transform: Rotation {
                origin.x: root.width / 2
                origin.y: root.height / 2
                axis { x: 0; y: 1; z: 0 }
                angle: 180
            }

            GenshinCardFace {
                anchors.fill: parent
                item: root.item
                flash: root.flash
            }
        }
    }
}
