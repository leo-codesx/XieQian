import QtQuick

import ".."

/*!
    卡片底层的鎏金发丝描边层。
    放在卡片 Rectangle 内、内容之前，z = -1；与卡片同圆角，只勾 1px 金线边框，
    不再用投影滤镜（软件渲染下整层合成会掉帧）。背景保持透明，由卡片自身决定
    是暖白纸面还是青玉渐变，旧页面里「color: Theme.surface + CardShadow{}」写法照常生效。
*/
Rectangle {
    anchors.fill: parent
    radius: parent && parent.radius !== undefined
            ? parent.radius
            : Theme.radiusListCard
    color: Theme.transparent
    border.width: 1
    border.color: Theme.withAlpha(Theme.gold, 0.34)
    z: -1
}
