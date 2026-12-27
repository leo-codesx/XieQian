import QtQuick

import ".."

/*!
    物理阻尼弹簧 · V1.3.0（SwiftUI response / dampingFraction 语义）。
    - target 中途改变时保留当前 value / velocity，直接重定向（可中断、不从头开始）；
    - FrameAnimation 只在未稳定时运行，稳定后自动停表，空闲零开销；
    - 半隐式欧拉 + 子步积分：60fps 与低帧率（离屏/卡顿）下都稳定，不会像显式欧拉那样发散；
    - reduceMotion / enabled=false 或 target 变更时直接 snap 到目标，无动画。

    用法（只给关键交互动效挂，不要每个绑定都挂）：
        SpringValue { id: press; target: mouse.pressed ? 0.96 : 1.0 }
        scale: press.value
*/
QtObject {
    id: root

    // 当前值（外部只读；运行中由 step 写入）
    property real value: 0
    // 目标值；修改即重定向
    property real target: 0
    // 响应时长（秒）与阻尼比（1.0 为临界阻尼）
    property real response: Theme.springResponseDefault
    property real dampingFraction: Theme.springDampingDefault
    property bool enabled: true
    property bool reduceMotion: false
    // 当前速度（观感/调试用，初始 0）
    property real velocity: 0

    readonly property bool settled: Math.abs(value - target) < 0.001
                                    && Math.abs(velocity) < 0.005

    onTargetChanged: {
        if (reduceMotion || !enabled)
            snap()
    }

    onEnabledChanged: {
        if (!enabled)
            snap()
    }

    onReduceMotionChanged: {
        if (reduceMotion)
            snap()
    }

    // 立即落到目标并清零动量
    function snap() {
        velocity = 0
        value = target
    }

    // 推进一步；dt 为秒（FrameAnimation.frameTime），单帧最多按 50ms 积分
    function step(dt) {
        if (reduceMotion || !enabled) {
            snap()
            return
        }
        var frame = Math.min(0.05, Math.max(0, dt))
        if (frame <= 0)
            return

        var omega = 2 * Math.PI / Math.max(0.08, response)
        var stiffness = omega * omega
        var damping = 2 * dampingFraction * omega

        // 子步上限：保证 omega * h ≤ 0.35，低帧率下仍稳定
        var maxSub = Math.min(1 / 120, 0.35 / omega)
        var steps = Math.max(1, Math.min(16, Math.ceil(frame / maxSub)))
        var h = frame / steps

        for (var i = 0; i < steps; ++i) {
            var force = -stiffness * (value - target) - damping * velocity
            velocity += force * h
            value += velocity * h
        }

        if (Math.abs(value - target) < 0.0008 && Math.abs(velocity) < 0.004) {
            value = target
            velocity = 0
        }
    }

    property FrameAnimation ticker: FrameAnimation {
        running: root.enabled && !root.reduceMotion && !root.settled
        onTriggered: root.step(Math.min(0.05, frameTime))
    }
}
