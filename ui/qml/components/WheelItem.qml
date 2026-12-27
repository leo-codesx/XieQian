import QtQuick

import ".."

/*!
    签运转盘 · V1.3.0（青玉 / 鎏金 / 朱砂 / 黛蓝 的 iOS 精致版）。
    - 色盘仍是 Canvas 单次绘制实心扇形 + 细金分割线，叠加柔和高光、玉面过渡与边缘暗角
    - 外圈为鎏金立体环 + 24 颗金钉；中心轴为暖白玉盘 + 鎏金外圈 + 青玉内环 + 「签」字
    - 顶部指针为金边玉滴（鎏金外壳 + 青玉内芯 + 金铆钉）
    - startSpin()：3 秒 OutQuart 旋转，结束后发出 finished()；权重/落点几何逻辑保持不变
    - V1.3.0：不再向后端查询权重，只读调用方传入的 weights（与 HomePage 的 effectiveWeight 快照一致）；
      落定后由 SpringValue 驱动指针回弹与落点扇区高亮，不改变落点计算与 finished 契约
*/
Item {
    id: wheelRoot

    implicitWidth: 420
    implicitHeight: 420

    // 转盘选项；空数组时 onPaint 直接 return 不画（空状态占位文案由调用方 HomePage 传入）
    property var options: []
    // 与 options 一一对应的权重；缺省或非法值按 1 处理，0 表示该扇区概率为 0
    property var weights: []
    // 与 options 一一对应的参与者 ID；V1.3.0 起保留兼容但不再查询后端（权重只读 weights）
    property var itemIds: []
    // 绘制与落点共用同一份权重快照；刷新时只读 weights
    property var resolvedWeights: []
    // 归一化后的绘制快照：onPaint 只读这几项，不做后端查询也不改属性
    property var sectorWeights: []
    property real sectorWeightTotal: 0
    // 静止状态的扇区几何（起始角、角宽，单位弧度）：refreshWeights() 里一次算好，onPaint 只读缓存；
    // 只有 300ms 权重过渡的十几帧才在 onPaint 内按旧/新快照现场插值。
    property var sectorStarts: []
    property var sectorAngles: []
    // 扇区宽度过渡：权重刷新时先冻结旧快照，再用 300ms 插值到新快照，
    // 让“抽奖结束后中奖者扇区变窄”是平滑过渡而不是瞬间跳变。
    property var previousSectorWeights: []
    property real previousSectorWeightTotal: 0
    property real sectorMorph: 1.0
    // 与 options 一一对应的“已中签”标记：防连抽模式下置灰显示
    property var dimmed: []
    property real angle: 0
    property bool spinActive: false
    property bool showPointer: true
    // 关闭动效时不播放旋转动画，盘面直接落到目标角度
    property bool motionEnabled: true
    // 落定扇区（-1 表示未落定）：用于落定后的结果高亮
    property int landedSector: -1
    // 弹簧驱动的落点高亮强度：0 未落定，1 落定（带一次克制的回弹）
    readonly property real resultPulse: landedSector >= 0
                                        ? Math.max(0, resultSpring.value)
                                        : 0
    property int pendingSector: -1

    // ── onPaint 只读缓存（把每帧重复的 JS 计算挪出绘制回调）──
    // V1.3.0 色盘：青玉、朱砂、鎏金、黛蓝、紫檀、松绿、琥珀、石板蓝、深青、酒红（iOS 精致版）。
    // 深浅交替，避免相邻扇区糊成一片；第 2、6 位为亮金/琥珀，文字改用墨色。
    // 对比度：白字扇区亮度均压到 L≤0.18（白字对比 ≥4.5:1），亮金扇区用墨字（≥6.5:1）。
    readonly property var sectorPalette: [
        "#2A7F72", "#B8503D", "#D8A84B", "#357295", "#7A4A66",
        "#2B7C5C", "#CDA05A", "#4A6A94", "#26706B", "#9A4E4A"
    ]
    // 与 sectorPalette 一一对应：true 表示该扇区用墨色文字（亮金/琥珀）
    readonly property var sectorInkText: [
        false, false, true, false, false,
        false, true, false, false, false
    ]
    property var labelTexts: []
    property var fontCache: ({})
    property var textFitCache: ({})
    property real textFitWidth: -1
    // 多个来源属性在同一次名单刷新里连续变化：用一次 callLater 合并成一次权重解析
    property bool refreshQueued: false
    // 组件完成初始化前不排队刷新，由 Component.onCompleted 统一解析一次
    property bool ready: false

    // 几何尺寸全部按实际宽高推导，缩放时保持比例
    readonly property real diameter: Math.min(width, height)
    readonly property real outerMargin: Math.max(18, diameter * 0.050)
    readonly property real ringWidth: Math.max(10, diameter * 0.026)
    readonly property real discRadius: Math.max(0, diameter / 2 - outerMargin - ringWidth)
    readonly property real hubSize: Math.max(64, diameter * 0.230)
    readonly property real pointerWidth: Math.max(30, diameter * 0.076)
    readonly property real pointerHeight: pointerWidth * 1.36
    readonly property real pointerPadding: Math.max(16, pointerWidth * 0.55)

    signal finished()

    onLandedSectorChanged: {
        if (sectorCanvas)
            sectorCanvas.requestPaint()
    }

    onResultPulseChanged: {
        if (sectorCanvas)
            sectorCanvas.requestPaint()
    }

    Component.onCompleted: {
        ready = true
        // 指针初始即为落定态（value=target=1）：避免首帧指针尚未被弹簧驱动时缩成 0
        pointerSpring.snap()
        rebuildLabelTexts()
        refreshWeights()
    }

    function effectiveCount() {
        if (!options || options.length === 0)
            return 8
        return Math.max(1, options.length)
    }

    // 取单人扇区权重：V1.3.0 起只读 HomePage 传入的 effectiveWeight 快照，
    // 不再逐人调用 backendBridge.getEffectiveWeight（去掉绑定链上的跨 C++ 查询）
    function weightAt(index) {
        if (wheelRoot.weights && index < wheelRoot.weights.length) {
            var value = Number(wheelRoot.weights[index])
            if (isFinite(value) && value >= 0)
                return value
        }
        return 1
    }

    function resolveWeights() {
        var count = effectiveCount()
        var list = []
        for (var i = 0; i < count; ++i)
            list.push(weightAt(i))
        return list
    }

    // 两个权重快照是否完全一致（用于避免同一次抽奖后多处刷新互相打断动画）
    function weightsEqual(left, right) {
        if (!left || !right || left.length !== right.length)
            return false
        for (var i = 0; i < left.length; ++i) {
            if (Number(left[i]) !== Number(right[i]))
                return false
        }
        return true
    }

    // options 只在名单/转盘切换时变一次：提前转成字符串数组，onPaint 不再做类型转换。
    // 标签变了，按“文字内容”缓存的截断结果整份作废。
    function rebuildLabelTexts() {
        var source = options
        var list = []
        if (source) {
            for (var i = 0; i < source.length; ++i)
                list.push(String(source[i]))
        }
        labelTexts = list
        textFitCache = ({})
    }

    // 字体串缓存：Canvas 只认 "bold 12px sans-serif" 这种拼接结果，避免每个扇区每帧都拼一次
    function fontForSize(size) {
        var key = String(size)
        if (fontCache[key] === undefined)
            fontCache[key] = "bold " + size + "px sans-serif"
        return fontCache[key]
    }

    // 文字截断缓存：标签 + 字号 + 可用宽度相同就复用上一次的 measureText 结果
    function fitLabelText(ctx, text, drawSize, textWidth) {
        var key = (drawSize | 0) + "|" + Math.round(textWidth) + "|" + text
        var cached = textFitCache[key]
        if (cached !== undefined)
            return cached

        var fitted = text
        if (ctx.measureText(fitted).width > textWidth) {
            while (fitted.length > 1
                   && ctx.measureText(fitted + "…").width > textWidth)
                fitted = fitted.substring(0, fitted.length - 1)
            fitted += "…"
        }
        textFitCache[key] = fitted
        return fitted
    }

    // 静止扇区几何：refreshWeights() 末尾调用一次（O(n)），onPaint 只读
    function rebuildSectorGeometry() {
        var count = effectiveCount()
        var weights = sectorWeights
        var total = sectorWeightTotal
        var starts = []
        var angles = []
        if (weights && weights.length === count && total > 0) {
            var pi2 = Math.PI * 2
            // 扇区 0 从 -90°（指针所在的 12 点方向）开始顺时针累加
            var cursor = -Math.PI / 2
            for (var i = 0; i < count; ++i) {
                var sweep = Number(weights[i]) / total * pi2
                starts.push(cursor)
                angles.push(sweep)
                cursor += sweep
            }
        }
        sectorStarts = starts
        sectorAngles = angles
    }

    function refreshWeights() {
        resolvedWeights = resolveWeights()

        var count = effectiveCount()
        var weights = []
        var total = 0
        for (var i = 0; i < count; ++i) {
            var weight = Number(resolvedWeights[i])
            if (!isFinite(weight) || weight < 0)
                weight = 1
            weights.push(weight)
            total += weight
        }
        // 全员权重为 0（例如防连抽时全部抽过）：退回等分，避免除零后画不出扇区
        if (total <= 0) {
            for (var j = 0; j < weights.length; ++j)
                weights[j] = 1
            total = weights.length
        }

        // 目标权重没变（例如 finishDraw 里连续触发两次刷新）：保持正在进行的过渡，
        // 不要重置插值起点，否则扇区会先跳变再重画。
        if (sectorWeights.length === count && sectorWeightTotal > 0
                && weightsEqual(weights, sectorWeights))
            return

        // 只有“同一组选项、已有旧快照、且开启动效”时才做宽度过渡；
        // 首帧或选项数量变化时直接落位，避免插值出错误几何。
        var canAnimate = motionEnabled && wheelRoot.visible
                         && sectorWeights.length === count
                         && sectorWeightTotal > 0
        if (canAnimate) {
            previousSectorWeights = sectorWeights
            previousSectorWeightTotal = sectorWeightTotal
        } else {
            previousSectorWeights = []
            previousSectorWeightTotal = 0
        }

        sectorWeights = weights
        sectorWeightTotal = total
        // 一次 O(n) 预计算静止几何，onPaint 不再每帧累加角度
        rebuildSectorGeometry()

        if (canAnimate) {
            sectorMorphAnimation.stop()
            sectorMorphAnimation.start()
        } else {
            sectorMorphAnimation.stop()
            sectorMorph = 1.0
        }

        if (sectorCanvas)
            sectorCanvas.requestPaint()
    }

    // 旋转中不改盘面：落点与已绘制扇区必须来自同一份快照，否则指针会停错人；
    // 旋转结束后会统一刷新一次，期间的变更不会丢。
    // options/weights/itemIds 在一次名单刷新里会连续赋值：用 callLater 合并成一次解析。
    function requestWeightsRefresh() {
        if (spinActive || spinAnimation.running)
            return
        // 首帧还没完成初始化时交给 Component.onCompleted 统一解析
        if (!ready || refreshQueued)
            return

        refreshQueued = true
        Qt.callLater(function() {
            wheelRoot.refreshQueued = false
            if (wheelRoot.spinActive || spinAnimation.running)
                return
            wheelRoot.refreshWeights()
        })
    }

    // 归一化权重快照（仅供 startSpin/sectorCenterDegrees 等非绘制路径使用）。
    // 快照缺失（组件首帧）时用等分，不在这里调用后端；onPaint 已改为直接读 sectorWeights 属性，
    // 不再经过本函数，避免每帧分配对象。
    function weightList() {
        var count = effectiveCount()
        if (sectorWeights.length === count && sectorWeightTotal > 0)
            return { "weights": sectorWeights, "total": sectorWeightTotal }

        var list = []
        for (var i = 0; i < count; ++i)
            list.push(1)
        return { "weights": list, "total": count }
    }

    // 扇区中心相对 12 点方向的角度（度），权重扇区不再等分
    function sectorCenterDegrees(index) {
        var data = weightList()
        var count = effectiveCount()
        var sector = index
        if (sector === undefined || sector === null || sector < 0 || sector >= count)
            return 0

        var before = 0
        for (var i = 0; i < sector; ++i)
            before += data.weights[i]

        return before / data.total * 360 + data.weights[sector] / data.total * 180
    }

    function startSpin(targetIndex) {
        if (spinAnimation.running)
            return

        // 只有扇区数量变了才重建快照；开奖后权重已变但列表长度不变，
        // 此时必须继续用开奖前的快照，保证指针落点与盘面几何一致
        if (wheelRoot.resolvedWeights.length !== effectiveCount()
                || wheelRoot.sectorWeights.length !== effectiveCount()) {
            refreshWeights()
        }

        // 坐标系约定：扇区 0 从 -90°（指针所在的 12 点方向）开始顺时针绘制，
        // 所以扇区 k 的中心相对 12 点偏移为前面扇区角度之和加半个扇区。
        // 指针固定朝上，盘面需要转过 (360 - 中心角度) 才能让中心对准指针。
        var count = effectiveCount()
        var sector = targetIndex
        if (sector === undefined || sector < 0 || sector >= count)
            sector = Math.floor(Math.random() * count)

        var centerDegrees = sectorCenterDegrees(sector)
        var targetRotation = (360 - centerDegrees) % 360
        var currentRotation = ((angle % 360) + 360) % 360
        // 归一化到 [0, 360)，每次都在当前角度上继续顺时针转，不会倒转
        var delta = ((targetRotation - currentRotation) % 360 + 360) % 360
        var targetAngle = angle + 5 * 360 + delta + 0.001

        // 新一轮旋转先收起上一轮的结果高亮
        wheelRoot.landedSector = -1
        resultSpring.target = 0.0
        resultSpring.snap()
        pointerBounceTimer.stop()
        pointerSpring.target = 1.0

        if (!motionEnabled) {
            angle = targetAngle
            // 关闭动效时直接显示落定高亮，不播放弹簧
            wheelRoot.landedSector = sector
            resultSpring.target = 1.0
            resultSpring.snap()
            return
        }

        wheelRoot.pendingSector = sector
        spinActive = true
        spinAnimation.from = angle
        // 5 整圈 + 精确落点；0.001° 抵消浮点误差，确保停在扇区正中而非分割线
        spinAnimation.to = targetAngle
        spinAnimation.start()
    }

    onOptionsChanged: {
        rebuildLabelTexts()
        requestWeightsRefresh()
    }

    onWeightsChanged: requestWeightsRefresh()

    onItemIdsChanged: requestWeightsRefresh()

    onDimmedChanged: {
        if (sectorCanvas)
            sectorCanvas.requestPaint()
    }

    RotationAnimation {
        id: spinAnimation

        target: wheelRoot
        property: "angle"
        duration: 3000
        direction: RotationAnimation.Numerical
        easing.type: Easing.OutQuart

        onStopped: {
            if (!wheelRoot.spinActive)
                return

            wheelRoot.spinActive = false
            // 落定：先记录落点扇区并触发高亮/指针回弹，再发布 finished() 契约
            wheelRoot.landedSector = wheelRoot.pendingSector
            resultSpring.target = 1.0
            if (wheelRoot.motionEnabled) {
                // 指针先弹到 1.16，再在 170ms 后收回 1.0（定时收回，避免读写 settled 造成绑定环）
                pointerSpring.target = 1.16
                pointerBounceTimer.restart()
            }
            wheelRoot.refreshWeights()
            wheelRoot.finished()
        }
    }

    // 指针落定回弹：先弹到 1.16，稍后由定时器收回 1.0；可中断、保留动量
    SpringValue {
        id: pointerSpring

        target: 1.0
        response: Theme.springResponseCelebrate
        dampingFraction: Theme.springDampingCelebrate
        reduceMotion: !wheelRoot.motionEnabled
    }

    Timer {
        id: pointerBounceTimer

        interval: 170
        repeat: false
        onTriggered: pointerSpring.target = 1.0
    }

    // 落点扇区高亮：0 → 1（带一次轻微回弹），下一次 startSpin 时归零
    SpringValue {
        id: resultSpring

        target: 0.0
        response: Theme.springResponseCelebrate
        dampingFraction: Theme.springDampingCelebrate
        reduceMotion: !wheelRoot.motionEnabled
    }

    // 扇区宽度过渡动画（与 Behavior on width 等价的 Canvas 实现）：
    // 300ms 内把 sectorMorph 从 0 推到 1，onPaint 在旧/新权重快照之间插值。
    NumberAnimation {
        id: sectorMorphAnimation

        target: wheelRoot
        property: "sectorMorph"
        from: 0.0
        to: 1.0
        duration: 300
        easing.type: Easing.OutCubic
    }

    onSectorMorphChanged: {
        if (sectorCanvas)
            sectorCanvas.requestPaint()
    }

    // ═════════════════════════════════════════════════════════════
    // 旋转盘面：墨玉金签色盘 + 细金分割线 + 高光 + 放射文字
    // ═════════════════════════════════════════════════════════════
    Item {
        id: disc

        anchors.fill: parent
        rotation: wheelRoot.angle
        transformOrigin: Item.Center

        Canvas {
            id: sectorCanvas

            anchors.fill: parent

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                if (width <= 0 || height <= 0)
                    return

                // 先清屏：下面任何一条防御性 return 都不会留下上一帧的残影
                var ctx = getContext("2d")
                ctx.setTransform(1, 0, 0, 1, 0, 0)
                ctx.clearRect(0, 0, width, height)

                // 名单为空：没有可画的标签，直接放弃这一帧（不进入任何除法）
                var labels = wheelRoot.labelTexts
                var count = labels ? labels.length : 0
                if (count <= 0)
                    return

                var radius = wheelRoot.discRadius
                if (radius <= 0)
                    return

                // 权重快照长度必须与人数一致；不一致说明快照还没跟上名单，
                // 这一帧不画，避免 weights[i] 越界成 undefined 后角度变 NaN。
                var baseWeights = wheelRoot.sectorWeights
                if (!baseWeights || baseWeights.length !== count)
                    return

                var cx = width / 2
                var cy = height / 2
                var pi2 = Math.PI * 2
                // 扇区 0 的前缘正好在 12 点（-90°），与顶部指针同一坐标系
                var start = -Math.PI / 2

                // 按权重分配扇区宽度：权重越大扇形越宽。
                // sectorMorph < 1 时在“旧快照”和“新快照”之间插值，实现 300ms 平滑变宽/变窄；
                // 单次 Canvas 重绘，不引入任何合成层，不会掉帧。
                var morphWeights = wheelRoot.previousSectorWeights
                var morphTotal = wheelRoot.previousSectorWeightTotal
                var morphProgress = Math.max(0, Math.min(1, wheelRoot.sectorMorph))
                var morphing = morphProgress < 1
                               && morphWeights
                               && morphWeights.length === count
                               && morphTotal > 0

                var sectorStarts
                var sectorAngles
                if (morphing) {
                    // 只有过渡的十几帧才现场算：旧/新快照逐扇区线性插值
                    var drawWeights = []
                    var drawTotal = 0
                    for (var w = 0; w < count; ++w) {
                        var oldValue = Number(morphWeights[w])
                        if (!isFinite(oldValue) || oldValue < 0)
                            oldValue = 0
                        var newValue = Number(baseWeights[w])
                        if (!isFinite(newValue) || newValue < 0)
                            newValue = 0
                        var blended = oldValue * (1 - morphProgress) + newValue * morphProgress
                        drawWeights.push(blended)
                        drawTotal += blended
                    }
                    // 过渡中间可能短暂全 0：退回等分，避免除零画不出扇区
                    if (!isFinite(drawTotal) || drawTotal <= 0) {
                        for (var z = 0; z < count; ++z)
                            drawWeights[z] = 1
                        drawTotal = count
                    }

                    sectorStarts = []
                    sectorAngles = []
                    var cursor = 0
                    for (var s = 0; s < count; ++s) {
                        var sweep = drawWeights[s] / drawTotal * pi2
                        sectorStarts.push(start + cursor)
                        sectorAngles.push(sweep)
                        cursor += sweep
                    }
                } else {
                    // 静止帧：直接复用 refreshWeights() 预先算好的几何，不再每帧累加角度
                    sectorStarts = wheelRoot.sectorStarts
                    sectorAngles = wheelRoot.sectorAngles
                    if (!sectorStarts || sectorStarts.length !== count
                            || !sectorAngles || sectorAngles.length !== count)
                        return
                }

                // 墨玉金签色盘（常量提到属性上，不再每次重绘新建数组）
                var palette = wheelRoot.sectorPalette
                var inkText = wheelRoot.sectorInkText

                // 1. 实心扇形 + 已中签置灰 + 鎏金细分割线
                var separator = Math.max(2.0, radius * 0.008)

                // 扇区内侧柔光：所有扇区共用同一份径向渐变（只建一次，避免循环里反复建对象）
                var innerLight = ctx.createRadialGradient(cx, cy, radius * 0.10,
                                                          cx, cy, radius)
                innerLight.addColorStop(0.0, "rgba(255,248,232,0.16)")
                innerLight.addColorStop(0.45, "rgba(255,248,232,0.03)")
                innerLight.addColorStop(0.78, "rgba(0,0,0,0.0)")
                innerLight.addColorStop(1.0, "rgba(0,0,0,0.16)")

                for (var i = 0; i < count; ++i) {
                    var a0 = sectorStarts[i]
                    var a1 = a0 + sectorAngles[i]
                    if (a1 <= a0)
                        continue

                    ctx.beginPath()
                    ctx.moveTo(cx, cy)
                    ctx.arc(cx, cy, radius, a0, a1)
                    ctx.closePath()
                    ctx.fillStyle = palette[i % palette.length]
                    ctx.fill()

                    // 贴近圆心一侧略亮、外缘略暗，让平涂色块有“玉面”过渡
                    ctx.fillStyle = innerLight
                    ctx.fill()

                    // 防连抽：已经中签的扇区压暗，提示它本轮概率为 0
                    var isDimmed = wheelRoot.dimmed && i < wheelRoot.dimmed.length
                                   && wheelRoot.dimmed[i] === true
                    if (isDimmed) {
                        ctx.fillStyle = "rgba(7,18,16,0.58)"
                        ctx.fill()
                    }

                    // 鎏金细分割线：比旧白色粗线更克制，也更有签筒的仪式感
                    ctx.strokeStyle = "rgba(243,214,160,0.82)"
                    ctx.lineWidth = separator
                    ctx.lineJoin = "round"
                    ctx.stroke()
                }

                // 2. 顶层玻璃高光：左上暖光 + 右下轻暗角，保留色彩饱和度
                ctx.save()
                ctx.beginPath()
                ctx.arc(cx, cy, radius, 0, pi2)
                ctx.clip()

                var sheen = ctx.createLinearGradient(cx - radius, cy - radius,
                                                     cx + radius, cy + radius)
                sheen.addColorStop(0.0, "rgba(255,248,232,0.22)")
                sheen.addColorStop(0.34, "rgba(255,248,232,0.05)")
                sheen.addColorStop(0.56, "rgba(255,248,232,0.0)")
                sheen.addColorStop(0.82, "rgba(0,0,0,0.07)")
                sheen.addColorStop(1.0, "rgba(0,0,0,0.18)")

                ctx.fillStyle = sheen
                ctx.fillRect(cx - radius, cy - radius, radius * 2, radius * 2)

                // 盘面边缘暗角，让外圈更有嵌入感
                var vignette = ctx.createRadialGradient(cx, cy, radius * 0.74,
                                                        cx, cy, radius)
                vignette.addColorStop(0.0, "rgba(0,0,0,0)")
                vignette.addColorStop(1.0, "rgba(0,0,0,0.20)")
                ctx.fillStyle = vignette
                ctx.fillRect(cx - radius, cy - radius, radius * 2, radius * 2)

                // 盘面内缘一圈细金线
                ctx.beginPath()
                ctx.arc(cx, cy, Math.max(0, radius - 1.2), 0, pi2)
                ctx.lineWidth = 2
                ctx.strokeStyle = "rgba(231,189,121,0.42)"
                ctx.stroke()

                ctx.restore()

                // 2.5 落定扇区高亮：弹簧驱动，亮起后柔和回落（只重绘这一层 Canvas，不加合成层）
                var landed = wheelRoot.landedSector
                var pulse = wheelRoot.resultPulse
                if (landed >= 0 && landed < count && pulse > 0.01) {
                    var h0 = sectorStarts[landed]
                    var h1 = h0 + sectorAngles[landed]
                    var glowA = Math.min(1.0, pulse)

                    ctx.save()
                    ctx.beginPath()
                    ctx.moveTo(cx, cy)
                    ctx.arc(cx, cy, radius, h0, h1)
                    ctx.closePath()
                    var highlight = ctx.createRadialGradient(cx, cy, radius * 0.22,
                                                              cx, cy, radius)
                    highlight.addColorStop(0.0, "rgba(255,248,230,0.06)")
                    highlight.addColorStop(0.55, "rgba(255,244,214," + (0.10 + 0.10 * glowA).toFixed(3) + ")")
                    highlight.addColorStop(1.0, "rgba(255,236,190," + (0.26 + 0.22 * glowA).toFixed(3) + ")")
                    ctx.fillStyle = highlight
                    ctx.fill()

                    ctx.strokeStyle = "rgba(255,242,208," + (0.45 + 0.40 * glowA).toFixed(3) + ")"
                    ctx.lineWidth = Math.max(2.4, radius * 0.012)
                    ctx.lineJoin = "round"
                    ctx.stroke()

                    // 外缘一圈更亮的光弧，落定时像被灯光扫过
                    ctx.beginPath()
                    ctx.arc(cx, cy, radius * 0.985, h0 + 0.015, h1 - 0.015)
                    ctx.lineWidth = Math.max(3.0, radius * 0.020)
                    ctx.lineCap = "round"
                    ctx.strokeStyle = "rgba(255,247,224," + (0.50 * glowA).toFixed(3) + ")"
                    ctx.stroke()
                    ctx.restore()
                }

                // 3. 放射文字：选项多时整体外移、字号缩小并留出上下间距
                // 使用通用 sans-serif，避免 Canvas 字体库找不到品牌字体时回退成默认 10px
                var crowded = count > 8
                // 文字中心到圆心的距离：密集时更靠外，远离中心与盘面边缘
                var textRadius = radius * (crowded ? 0.76 : 0.66)
                var outerLimit = radius * (crowded ? 0.92 : 0.90)
                var innerLimit = radius * (crowded ? 0.50 : 0.42)
                // 文字总宽同时受外侧留白、内侧留白与整体宽度限制
                var textWidth = Math.min(radius * 0.44,
                                         2 * (outerLimit - textRadius),
                                         2 * (textRadius - innerLimit))

                var fontSize = 14
                if (count > 24)
                    fontSize = 9
                else if (count > 16)
                    fontSize = 11
                else if (count > 10)
                    fontSize = 12

                var innerTextRadius = textRadius - textWidth / 2

                // 可用宽度变化（窗口缩放）时整份作废文字截断缓存
                var fitWidthKey = Math.round(textWidth)
                if (wheelRoot.textFitWidth !== fitWidthKey) {
                    wheelRoot.textFitWidth = fitWidthKey
                    wheelRoot.textFitCache = ({})
                }

                for (var j = 0; j < count; ++j) {
                    // 扇区宽度不足时直接隐藏文字，避免相邻扇区的字叠在一起
                    var arcAtInner = innerTextRadius * sectorAngles[j]
                    var sectorDegrees = sectorAngles[j] * 180 / Math.PI
                    if (arcAtInner < 9 || sectorDegrees < 5)
                        continue

                    var drawSize = Math.min(fontSize, Math.max(7, Math.round(arcAtInner * 0.72)))
                    // 字体串与截断结果都走缓存，onPaint 内不再拼接字符串 / 跑 measureText 循环
                    ctx.font = wheelRoot.fontForSize(drawSize)

                    var mid = sectorStarts[j] + sectorAngles[j] / 2
                    var flipped = mid > Math.PI / 2 && mid < Math.PI * 1.5

                    ctx.save()
                    ctx.translate(cx, cy)
                    ctx.rotate(mid)
                    ctx.translate(textRadius, 0)

                    // 左半圈翻转 180°，避免文字完全倒置
                    if (flipped)
                        ctx.rotate(Math.PI)

                    ctx.textAlign = "center"
                    ctx.textBaseline = "middle"

                    var text = wheelRoot.fitLabelText(ctx, labels[j], drawSize, textWidth)

                    var slot = j % palette.length
                    var onLight = inkText[slot] === true
                    var textDimmed = wheelRoot.dimmed && j < wheelRoot.dimmed.length
                                     && wheelRoot.dimmed[j] === true

                    // 柔和投影：深色扇区用墨影，亮金扇区用浅影；比依赖 shadowBlur 更稳定
                    ctx.fillStyle = onLight ? "rgba(255,248,232,0.38)"
                                            : "rgba(0,0,0,0.50)"
                    ctx.fillText(text, 1, flipped ? -1.6 : 1.6)

                    if (textDimmed)
                        ctx.fillStyle = onLight ? "rgba(20,35,31,0.48)"
                                                : "rgba(255,248,232,0.42)"
                    else
                        ctx.fillStyle = onLight ? "#14231F" : "#FFF8E8"
                    ctx.fillText(text, 0, 0)
                    ctx.restore()
                }
            }
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 鎏金外圈：立体金环 + 内外倒角 + 高光/暗部弧 + 24 颗金钉
    // ═════════════════════════════════════════════════════════════
    Canvas {
        id: ringCanvas

        anchors.fill: parent
        z: 3

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()

        onPaint: {
            if (width <= 0 || height <= 0)
                return

            var ctx = getContext("2d")
            ctx.setTransform(1, 0, 0, 1, 0, 0)
            ctx.clearRect(0, 0, width, height)

            var cx = width / 2
            var cy = height / 2
            var radius = wheelRoot.discRadius
            var ring = wheelRoot.ringWidth
            if (radius <= 0 || ring <= 0)
                return

            var ringRadius = radius + ring / 2
            var pi2 = Math.PI * 2

            // 外圈轨道：两条极淡的金线，把转盘“托”在舞台里
            ctx.beginPath()
            ctx.arc(cx, cy, radius + ring + 7, 0, pi2)
            ctx.lineWidth = 1.2
            ctx.strokeStyle = "rgba(231,189,121,0.30)"
            ctx.stroke()

            ctx.beginPath()
            ctx.arc(cx, cy, radius + ring + 12, 0, pi2)
            ctx.lineWidth = 1
            ctx.strokeStyle = "rgba(231,189,121,0.12)"
            ctx.stroke()

            // 外圈投影：先画一层带阴影的金环
            ctx.save()
            ctx.beginPath()
            ctx.arc(cx, cy, ringRadius, 0, pi2)
            ctx.lineWidth = ring
            ctx.strokeStyle = "#C08F4B"
            ctx.shadowColor = "rgba(0,0,0,0.55)"
            ctx.shadowBlur = Math.max(12, ring * 2.2)
            ctx.shadowOffsetX = 0
            ctx.shadowOffsetY = Math.max(4, ring * 0.45)
            ctx.stroke()
            ctx.restore()

            // 鎏金立体环：上亮下暗
            var gold = ctx.createLinearGradient(cx, cy - ringRadius, cx, cy + ringRadius)
            gold.addColorStop(0.0, "#F8E7C2")
            gold.addColorStop(0.26, "#E7BD79")
            gold.addColorStop(0.52, "#CB9C54")
            gold.addColorStop(0.76, "#A97A38")
            gold.addColorStop(1.0, "#7E5A25")

            ctx.beginPath()
            ctx.arc(cx, cy, ringRadius, 0, pi2)
            ctx.lineWidth = ring
            ctx.strokeStyle = gold
            ctx.stroke()

            // 内外缘：内缘深金压边、外缘浅金提亮
            ctx.beginPath()
            ctx.arc(cx, cy, radius + 0.9, 0, pi2)
            ctx.lineWidth = 1.6
            ctx.strokeStyle = "rgba(74,48,14,0.72)"
            ctx.stroke()

            ctx.beginPath()
            ctx.arc(cx, cy, radius + ring - 0.9, 0, pi2)
            ctx.lineWidth = 1.4
            ctx.strokeStyle = "rgba(255,242,210,0.55)"
            ctx.stroke()

            // 环面上半圈高光 + 下半圈暗部
            ctx.beginPath()
            ctx.arc(cx, cy, ringRadius - ring * 0.16, Math.PI * 1.10, Math.PI * 1.90)
            ctx.lineWidth = Math.max(1.6, ring * 0.24)
            ctx.lineCap = "round"
            ctx.strokeStyle = "rgba(255,250,235,0.58)"
            ctx.stroke()

            ctx.beginPath()
            ctx.arc(cx, cy, ringRadius + ring * 0.14, Math.PI * 0.12, Math.PI * 0.88)
            ctx.lineWidth = Math.max(1.4, ring * 0.20)
            ctx.lineCap = "round"
            ctx.strokeStyle = "rgba(60,38,10,0.34)"
            ctx.stroke()

            // 24 颗金钉：沿环面均匀分布，像签筒口沿的铆钉
            var studR = Math.max(1.8, ring * 0.17)
            for (var k = 0; k < 24; ++k) {
                var ang = k * pi2 / 24 - Math.PI / 2
                var sx = cx + Math.cos(ang) * ringRadius
                var sy = cy + Math.sin(ang) * ringRadius

                ctx.beginPath()
                ctx.arc(sx, sy, studR * 1.3, 0, pi2)
                ctx.fillStyle = "rgba(70,46,14,0.55)"
                ctx.fill()

                ctx.beginPath()
                ctx.arc(sx, sy - studR * 0.16, studR, 0, pi2)
                ctx.fillStyle = "rgba(255,246,220,0.94)"
                ctx.fill()
            }
        }
    }

    // 落定光环：跟随 resultPulse 轻微放大淡出，不重绘 Canvas（只做一次矩形缩放）
    Rectangle {
        id: resultHalo

        anchors.centerIn: parent
        width: wheelRoot.discRadius * 2 + wheelRoot.ringWidth + 22
        height: width
        radius: width / 2
        color: Theme.transparent
        border.width: 2
        border.color: Theme.goldBright
        opacity: Math.min(1.0, wheelRoot.resultPulse) * 0.42
        scale: 0.97 + Math.min(1.2, wheelRoot.resultPulse) * 0.055
        visible: wheelRoot.landedSector >= 0 && opacity > 0.01
        z: 2

        Rectangle {
            anchors.fill: parent
            anchors.margins: -7
            radius: width / 2
            color: Theme.transparent
            border.width: 1
            border.color: Theme.withAlpha(Theme.goldBright, 0.48)
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 中心轴：暖白宣纸/玉盘 + 鎏金外圈 + 青玉内环 + 墨绿「签」
    // ═════════════════════════════════════════════════════════════
    Item {
        id: hub

        width: wheelRoot.hubSize
        height: width
        anchors.centerIn: parent
        z: 5

        Canvas {
            id: hubSurface

            // 画布略大于中心轴，避免立体阴影被自身边界裁掉
            anchors.fill: parent
            anchors.margins: -14

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                var ctx = getContext("2d")
                ctx.setTransform(1, 0, 0, 1, 0, 0)
                ctx.clearRect(0, 0, width, height)

                var cx = width / 2
                var cy = height / 2
                var radius = wheelRoot.hubSize / 2 - 5
                if (radius <= 0)
                    return

                var pi2 = Math.PI * 2
                var rim = Math.max(3.2, radius * 0.085)
                var bodyR = Math.max(1, radius - rim)

                // 立体投影：暖墨色柔影
                ctx.save()
                ctx.beginPath()
                ctx.arc(cx, cy + 1.5, radius, 0, pi2)
                ctx.fillStyle = "#F7F0E0"
                ctx.shadowColor = "rgba(0,0,0,0.52)"
                ctx.shadowBlur = Math.max(13, radius * 0.55)
                ctx.shadowOffsetX = 0
                ctx.shadowOffsetY = Math.max(5, radius * 0.24)
                ctx.fill()
                ctx.restore()

                // 鎏金外圈
                var rimGradient = ctx.createLinearGradient(cx, cy - radius, cx, cy + radius)
                rimGradient.addColorStop(0.0, "#F8E7C2")
                rimGradient.addColorStop(0.30, "#E7BD79")
                rimGradient.addColorStop(0.58, "#C99A52")
                rimGradient.addColorStop(0.82, "#A97A38")
                rimGradient.addColorStop(1.0, "#7E5A25")

                ctx.beginPath()
                ctx.arc(cx, cy, bodyR + rim / 2, 0, pi2)
                ctx.lineWidth = rim
                ctx.strokeStyle = rimGradient
                ctx.stroke()

                // 玉盘主体：宣纸暖白，左上略亮
                var body = ctx.createRadialGradient(cx - bodyR * 0.28, cy - bodyR * 0.34,
                                                    bodyR * 0.08,
                                                    cx, cy, bodyR)
                body.addColorStop(0.0, "#FFFEF9")
                body.addColorStop(0.42, "#FBF5E7")
                body.addColorStop(0.78, "#F1E6CF")
                body.addColorStop(1.0, "#DECBA8")

                ctx.beginPath()
                ctx.arc(cx, cy, bodyR, 0, pi2)
                ctx.fillStyle = body
                ctx.fill()

                // 青玉内环
                ctx.beginPath()
                ctx.arc(cx, cy, bodyR * 0.78, 0, pi2)
                ctx.lineWidth = Math.max(1.1, bodyR * 0.035)
                ctx.strokeStyle = "rgba(30,110,99,0.40)"
                ctx.stroke()

                // 金环内侧一圈细金点
                var dotR = Math.max(1.0, bodyR * 0.032)
                for (var d = 0; d < 12; ++d) {
                    var da = d * pi2 / 12 - Math.PI / 2
                    ctx.beginPath()
                    ctx.arc(cx + Math.cos(da) * bodyR * 0.89,
                            cy + Math.sin(da) * bodyR * 0.89, dotR, 0, pi2)
                    ctx.fillStyle = "rgba(192,143,75,0.78)"
                    ctx.fill()
                }

                // 顶部高光弧 + 底部内阴影弧
                ctx.beginPath()
                ctx.arc(cx, cy, bodyR * 0.84, Math.PI * 1.06, Math.PI * 1.82)
                ctx.lineWidth = Math.max(2, bodyR * 0.12)
                ctx.lineCap = "round"
                ctx.strokeStyle = "rgba(255,255,255,0.62)"
                ctx.stroke()

                ctx.beginPath()
                ctx.arc(cx, cy, bodyR * 0.84, Math.PI * 0.14, Math.PI * 0.86)
                ctx.lineWidth = Math.max(1.8, bodyR * 0.10)
                ctx.lineCap = "round"
                ctx.strokeStyle = "rgba(120,90,45,0.16)"
                ctx.stroke()

                // 金圈高光与暗部
                ctx.beginPath()
                ctx.arc(cx, cy, bodyR + rim * 0.5, Math.PI * 1.12, Math.PI * 1.88)
                ctx.lineWidth = Math.max(1.2, rim * 0.30)
                ctx.lineCap = "round"
                ctx.strokeStyle = "rgba(255,248,232,0.58)"
                ctx.stroke()

                ctx.beginPath()
                ctx.arc(cx, cy, bodyR + rim * 0.5, Math.PI * 0.14, Math.PI * 0.86)
                ctx.lineWidth = Math.max(1.2, rim * 0.26)
                ctx.lineCap = "round"
                ctx.strokeStyle = "rgba(60,38,10,0.34)"
                ctx.stroke()

                // 玉盘内缘压边
                ctx.beginPath()
                ctx.arc(cx, cy, bodyR - 0.6, 0, pi2)
                ctx.lineWidth = 1
                ctx.strokeStyle = "rgba(120,90,45,0.28)"
                ctx.stroke()
            }
        }

        Text {
            id: hubLabel

            anchors.centerIn: parent
            text: "签"
            color: Theme.primaryPressed
            font.family: Theme.fontFamily
            font.pixelSize: Math.max(22, Math.round(hub.width * 0.30))
            font.weight: Font.Bold
        }

        // 「签」字下的一小段金线
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: hubLabel.bottom
            anchors.topMargin: 1
            width: Math.max(12, hub.width * 0.17)
            height: 2
            radius: 1
            color: Theme.withAlpha(Theme.gold, 0.85)
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 顶部指针：金边玉滴（鎏金外壳 + 青玉内芯 + 金铆钉），尖端指向圆心
    // ═════════════════════════════════════════════════════════════
    Item {
        id: pointer

        width: wheelRoot.pointerWidth + wheelRoot.pointerPadding * 2
        height: wheelRoot.pointerHeight + wheelRoot.pointerPadding * 2
        anchors.horizontalCenter: parent.horizontalCenter
        y: wheelRoot.outerMargin - wheelRoot.pointerPadding - 10
        z: 10
        visible: wheelRoot.showPointer
        // 落定回弹由 SpringValue 驱动（平移缩放只影响观感，不参与落点计算）
        scale: pointerSpring.value
        transformOrigin: Item.Center

        Canvas {
            anchors.fill: parent

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                if (width <= 0 || height <= 0)
                    return

                var ctx = getContext("2d")
                ctx.setTransform(1, 0, 0, 1, 0, 0)
                ctx.clearRect(0, 0, width, height)

                // 四周留出阴影淡出空间，避免 Canvas 边界切出矩形灰边
                var pad = wheelRoot.pointerPadding
                var shapeWidth = width - pad * 2
                var cx = width / 2
                var r = shapeWidth * 0.42
                var topY = pad + r + 1
                var tipY = height - pad - 2
                var pi2 = Math.PI * 2

                // 水滴轮廓：圆顶 + 收尖，尖端指向圆心
                function dropPath(c, ccx, cTopY, cr, cTipY) {
                    c.beginPath()
                    c.moveTo(ccx, cTipY)
                    c.bezierCurveTo(ccx - cr * 0.44, cTipY - (cTipY - cTopY) * 0.55,
                                    ccx - cr, cTopY + cr * 0.66, ccx - cr, cTopY)
                    c.arc(ccx, cTopY, cr, Math.PI, 0)
                    c.bezierCurveTo(ccx + cr, cTopY + cr * 0.66,
                                    ccx + cr * 0.44, cTipY - (cTipY - cTopY) * 0.55,
                                    ccx, cTipY)
                    c.closePath()
                }

                // 鎏金外壳
                var goldFill = ctx.createLinearGradient(0, topY - r, 0, tipY)
                goldFill.addColorStop(0.0, "#F8E7C2")
                goldFill.addColorStop(0.32, "#E7BD79")
                goldFill.addColorStop(0.66, "#C08F4B")
                goldFill.addColorStop(1.0, "#8A6228")

                ctx.save()
                ctx.shadowColor = "rgba(0,0,0,0.55)"
                ctx.shadowBlur = Math.max(10, shapeWidth * 0.40)
                ctx.shadowOffsetX = 0
                ctx.shadowOffsetY = Math.max(4, shapeWidth * 0.14)
                ctx.fillStyle = goldFill
                dropPath(ctx, cx, topY, r, tipY)
                ctx.fill()
                ctx.restore()

                dropPath(ctx, cx, topY, r, tipY)
                ctx.fillStyle = goldFill
                ctx.fill()
                ctx.strokeStyle = "rgba(255,246,220,0.55)"
                ctx.lineWidth = 1.2
                ctx.stroke()

                // 青玉内芯
                var inset = Math.max(2.6, shapeWidth * 0.085)
                var r2 = Math.max(2, r - inset)
                var topY2 = topY + inset * 0.30
                var tipY2 = tipY - inset * 1.15

                var jadeFill = ctx.createLinearGradient(0, topY2 - r2, 0, tipY2)
                jadeFill.addColorStop(0.0, "#56C4AC")
                jadeFill.addColorStop(0.38, "#389A87")
                jadeFill.addColorStop(0.78, "#2D7D6E")
                jadeFill.addColorStop(1.0, "#1D5F55")

                dropPath(ctx, cx, topY2, r2, tipY2)
                ctx.fillStyle = jadeFill
                ctx.fill()
                ctx.strokeStyle = "rgba(15,48,42,0.55)"
                ctx.lineWidth = 1
                ctx.stroke()

                // 玉芯顶部高光弧
                ctx.beginPath()
                ctx.arc(cx, topY2, r2 * 0.72, Math.PI * 1.08, Math.PI * 1.72)
                ctx.lineWidth = Math.max(1.8, r2 * 0.16)
                ctx.lineCap = "round"
                ctx.strokeStyle = "rgba(255,255,255,0.56)"
                ctx.stroke()

                // 金铆钉：压在玉滴圆心上，像玉佩的镶口
                var gemR = Math.max(2.2, r2 * 0.30)
                var gemY = topY2 + r2 * 0.10
                var gemFill = ctx.createLinearGradient(cx - gemR, gemY - gemR,
                                                       cx + gemR, gemY + gemR)
                gemFill.addColorStop(0.0, "#FBEBC8")
                gemFill.addColorStop(0.5, "#E7BD79")
                gemFill.addColorStop(1.0, "#B4833C")

                ctx.beginPath()
                ctx.arc(cx, gemY, gemR, 0, pi2)
                ctx.fillStyle = gemFill
                ctx.fill()
                ctx.lineWidth = 1.2
                ctx.strokeStyle = "rgba(84,56,18,0.72)"
                ctx.stroke()

                ctx.beginPath()
                ctx.arc(cx - gemR * 0.26, gemY - gemR * 0.28, gemR * 0.36, 0, pi2)
                ctx.fillStyle = "rgba(255,252,240,0.88)"
                ctx.fill()

                // 外轮廓压边
                dropPath(ctx, cx, topY, r, tipY)
                ctx.strokeStyle = "rgba(84,56,18,0.42)"
                ctx.lineWidth = 1
                ctx.stroke()
            }
        }
    }
}
