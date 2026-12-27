import QtQuick

import ".."

/*!
    卡片内衬层 · V1.3.0（浅色 iOS 细边 + 顶部高光）。
    放在卡片 Rectangle 内、内容之前，z = -1；与卡片同圆角：
    - 1px 暖灰细边（不再用硬金边，柔和不抢内容）；
    - 顶部 1px 暖白高光，让纸面有受光感；
    - 卡片外投影由 GroupedList / GlassPanel 的柔影层负责，这里不叠滤镜。
    背景保持透明，旧页面里「color: Theme.surface + CardShadow{}」写法照常生效。
*/
Rectangle {
    id: root

    anchors.fill: parent
    radius: parent && parent.radius !== undefined
            ? parent.radius
            : Theme.radiusListCard
    color: Theme.transparent
    border.width: 1
    border.color: Theme.withAlpha(Theme.border, 0.90)
    z: -1

    // 顶部细高光：左右内收，避免圆角处生硬
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.radius * 0.72
        anchors.rightMargin: root.radius * 0.72
        anchors.topMargin: 1
        height: 1
        color: Theme.withAlpha(Theme.white, 0.75)
    }
}
