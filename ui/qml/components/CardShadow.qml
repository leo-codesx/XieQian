import QtQuick

import ".."

/*!
    卡片底层的发丝描边层。
    放在卡片 Rectangle 内、内容之前，z = -1；与卡片同色同圆角，
    只勾 1px hairline 边框，不再用投影滤镜（软件渲染下整层合成会掉帧）。
*/
Rectangle {
    anchors.fill: parent
    radius: parent && parent.radius !== undefined
            ? parent.radius
            : Theme.radiusListCard
    color: Theme.surface
    border.width: 1
    border.color: Theme.hairline
    z: -1
}
