import QtQuick

import ".."

/*!
    实心多彩大转盘。
    - 高饱和现代色盘，Canvas ctx.fill() 绘制实心扇形 + 白色分割线
    - 选项文字沿半径向外放射，纯白 14px 加粗 + 深色阴影
    - 纯白中心轴，带微弱内阴影与灰色“签”字
    - 白色立体外圈（带阴影与内倒角）
    - 顶部白色水滴指针
    - startSpin()：3 秒 OutQuart 旋转，结束后发出 finished()
*/
Item {
    id: wheelRoot

    implicitWidth: 420
    implicitHeight: 420

    // 转盘选项；空数组时 onPaint 直接 return 不画（空状态占位文案由调用方 HomePage 传入）
    property var options: []
    // 与 options 一一对应的权重；缺省或非法值按 1 处理，0 表示该扇区概率为 0
    property var weights: []
    // 与 options 一一对应的参与者 ID；提供时直接向后端查询实时有效权重
    property var itemIds: []
    // 绘制与落点共用同一份权重快照；刷新时才重新向后端查询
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

    // ── onPaint 只读缓存（把每帧重复的 JS 计算挪出绘制回调）──
    // 撞色盘、标签字符串、字体串与截断结果都只算一次；调色板提到属性上，避免每次重绘新建数组。
    readonly property var sectorPalette: [
        "#1E6BFF", "#FF2D95", "#FFD400", "#00C2FF", "#FF5A1F",
        "#9B4DFF", "#00E58A", "#FF3B30", "#FF8A00", "#3D5AFE"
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

    Component.onCompleted: {
        ready = true
        rebuildLabelTexts()
        refreshWeights()
    }

    function effectiveCount() {
        if (!options || options.length === 0)
            return 8
        return Math.max(1, options.length)
    }

    // 取单人扇区权重：提供 ID 时向后端查询实时有效权重，否则用传入的权重
    function weightAt(index) {
        if (wheelRoot.itemIds && index < wheelRoot.itemIds.length) {
            var id = String(wheelRoot.itemIds[index])
            if (id.length > 0 && typeof backendBridge !== "undefined" && backendBridge) {
                var live = Number(backendBridge.getEffectiveWeight(id))
                if (isFinite(live) && live >= 0)
                    return live
            }
        }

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
    // options/weights/itemIds 在一次名单刷新里会连续赋值：用 callLater 合并成一次解析，
    // 避免同帧对被抽人重复调用 backendBridge.getEffectiveWeight()。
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

        if (!motionEnabled) {
            angle = targetAngle
            return
        }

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
            wheelRoot.refreshWeights()
            wheelRoot.finished()
        }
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
    // 旋转盘面：实心扇形 + 放射文字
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

                // 高饱和撞色盘（常量提到属性上，不再每次重绘新建数组）
                var palette = wheelRoot.sectorPalette

                // 1. 实心扇形 + 已中签置灰 + 加粗白色分割线
                var separator = Math.max(3, radius * 0.012)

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

                    // 防连抽：已经中签的扇区压暗，提示它本轮概率为 0
                    var isDimmed = wheelRoot.dimmed && i < wheelRoot.dimmed.length
                                   && wheelRoot.dimmed[i] === true
                    if (isDimmed) {
                        ctx.fillStyle = "rgba(12,18,28,0.58)"
                        ctx.fill()
                    }

                    ctx.strokeStyle = "rgba(255,255,255,0.96)"
                    ctx.lineWidth = separator
                    ctx.lineJoin = "round"
                    ctx.stroke()
                }

                // 2. 顶层玻璃高光，保留色彩饱和度
                var sheen = ctx.createLinearGradient(cx - radius, cy - radius,
                                                     cx + radius, cy + radius)
                sheen.addColorStop(0.0, "rgba(255,255,255,0.16)")
                sheen.addColorStop(0.42, "rgba(255,255,255,0.035)")
                sheen.addColorStop(0.72, "rgba(0,0,0,0.025)")
                sheen.addColorStop(1.0, "rgba(0,0,0,0.085)")

                ctx.beginPath()
                ctx.arc(cx, cy, radius, 0, pi2)
                ctx.fillStyle = sheen
                ctx.fill()

                // 3. 盘面边缘的轻微暗角，让外圈更有嵌入感
                var vignette = ctx.createRadialGradient(cx, cy, radius * 0.76,
                                                        cx, cy, radius)
                vignette.addColorStop(0.0, "rgba(0,0,0,0)")
                vignette.addColorStop(1.0, "rgba(0,0,0,0.10)")

                ctx.beginPath()
                ctx.arc(cx, cy, radius, 0, pi2)
                ctx.fillStyle = vignette
                ctx.fill()

                // 4. 放射文字：选项多时整体外移、字号缩小并留出上下间距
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

                    // 深色阴影向右下偏移一层，再叠纯白主体：
                    // 比依赖 shadowBlur 更稳定，浅色/高饱和扇区上都能看清
                    ctx.fillStyle = "rgba(0,0,0,0.55)"
                    ctx.fillText(text, 1, flipped ? -1.6 : 1.6)

                    var textDimmed = wheelRoot.dimmed && j < wheelRoot.dimmed.length
                                     && wheelRoot.dimmed[j] === true
                    ctx.fillStyle = textDimmed ? "rgba(255,255,255,0.55)" : "#FFFFFF"
                    ctx.fillText(text, 0, 0)
                    ctx.restore()
                }
            }
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 白色外圈：立体阴影 + 内倒角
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
            ctx.clearRect(0, 0, width, height)

            var cx = width / 2
            var cy = height / 2
            var radius = wheelRoot.discRadius
            var ring = wheelRoot.ringWidth
            if (radius <= 0 || ring <= 0)
                return

            var ringRadius = radius + ring / 2
            var pi2 = Math.PI * 2

            // 外圈投影：先画一层带阴影的白环
            ctx.save()
            ctx.beginPath()
            ctx.arc(cx, cy, ringRadius, 0, pi2)
            ctx.lineWidth = ring
            ctx.strokeStyle = "#FFFFFF"
            ctx.shadowColor = "rgba(17,24,39,0.22)"
            ctx.shadowBlur = Math.max(10, ring * 1.8)
            ctx.shadowOffsetX = 0
            ctx.shadowOffsetY = Math.max(3, ring * 0.35)
            ctx.stroke()
            ctx.restore()

            // 纯白立体环
            var ringGradient = ctx.createLinearGradient(cx, cy - ringRadius,
                                                        cx, cy + ringRadius)
            ringGradient.addColorStop(0.0, "#FFFFFF")
            ringGradient.addColorStop(0.55, "#FFFFFF")
            ringGradient.addColorStop(1.0, "#F2F5FA")

            ctx.beginPath()
            ctx.arc(cx, cy, ringRadius, 0, pi2)
            ctx.lineWidth = ring
            ctx.strokeStyle = ringGradient
            ctx.stroke()

            // 最外缘细灰边，让白环在白底上也能被看见
            ctx.beginPath()
            ctx.arc(cx, cy, radius + ring + 0.5, 0, pi2)
            ctx.lineWidth = 1.5
            ctx.strokeStyle = "rgba(17,24,39,0.16)"
            ctx.stroke()

            // 内倒角：一圈高光 + 一圈极淡内阴影
            ctx.beginPath()
            ctx.arc(cx, cy, radius - 0.75, 0, pi2)
            ctx.lineWidth = 2
            ctx.strokeStyle = "rgba(255,255,255,0.88)"
            ctx.stroke()

            ctx.beginPath()
            ctx.arc(cx, cy, radius - 3.5, 0, pi2)
            ctx.lineWidth = 3
            ctx.strokeStyle = "rgba(17,24,39,0.08)"
            ctx.stroke()
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 中心轴：纯白圆盘 + 微弱内阴影 + 灰色“签”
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
                ctx.clearRect(0, 0, width, height)

                var cx = width / 2
                var cy = height / 2
                var radius = wheelRoot.hubSize / 2 - 5
                if (radius <= 0)
                    return

                var pi2 = Math.PI * 2

                // 立体投影
                ctx.save()
                ctx.beginPath()
                ctx.arc(cx, cy + 1.5, radius, 0, pi2)
                ctx.fillStyle = "#FFFFFF"
                ctx.shadowColor = "rgba(15,23,42,0.38)"
                ctx.shadowBlur = 13
                ctx.shadowOffsetX = 0
                ctx.shadowOffsetY = 6
                ctx.fill()
                ctx.restore()

                // 盘面渐变
                var body = ctx.createLinearGradient(cx, cy - radius,
                                                    cx, cy + radius)
                body.addColorStop(0.0, "#FFFFFF")
                body.addColorStop(0.55, "#FBFCFE")
                body.addColorStop(1.0, "#E9EEF6")

                ctx.beginPath()
                ctx.arc(cx, cy, radius, 0, pi2)
                ctx.fillStyle = body
                ctx.fill()

                // 顶部高光
                ctx.beginPath()
                ctx.arc(cx, cy, radius - 2,
                        Math.PI * 1.08, Math.PI * 1.92)
                ctx.lineWidth = Math.max(2, radius * 0.09)
                ctx.strokeStyle = "rgba(255,255,255,0.95)"
                ctx.stroke()

                // 底部内阴影
                ctx.beginPath()
                ctx.arc(cx, cy, radius - 2.5,
                        Math.PI * 0.12, Math.PI * 0.88)
                ctx.lineWidth = Math.max(2, radius * 0.08)
                ctx.strokeStyle = "rgba(15,23,42,0.12)"
                ctx.stroke()

                ctx.beginPath()
                ctx.arc(cx, cy, radius, 0, pi2)
                ctx.lineWidth = 1
                ctx.strokeStyle = "rgba(15,23,42,0.12)"
                ctx.stroke()
            }
        }

        Text {
            anchors.centerIn: parent
            text: "签"
            color: "#3D4654"
            font.family: Theme.fontFamily
            font.pixelSize: Math.max(22, Math.round(hub.width * 0.30))
            font.weight: Font.Bold
        }
    }

    // ═════════════════════════════════════════════════════════════
    // 顶部指针：白色水滴形，尖端指向圆心
    // ═════════════════════════════════════════════════════════════
    Item {
        id: pointer

        width: wheelRoot.pointerWidth + wheelRoot.pointerPadding * 2
        height: wheelRoot.pointerHeight + wheelRoot.pointerPadding * 2
        anchors.horizontalCenter: parent.horizontalCenter
        y: wheelRoot.outerMargin - wheelRoot.pointerPadding - 10
        z: 10
        visible: wheelRoot.showPointer

        Canvas {
            anchors.fill: parent

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                if (width <= 0 || height <= 0)
                    return

                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)

                // 四周留出阴影淡出空间，避免 Canvas 边界切出矩形灰边
                var pad = wheelRoot.pointerPadding
                var shapeWidth = width - pad * 2
                var shapeHeight = height - pad * 2
                var cx = width / 2
                var radius = shapeWidth * 0.42
                var topY = pad + radius + 2
                var tipY = height - pad - 3
                var pi2 = Math.PI * 2

                var fill = ctx.createLinearGradient(0, pad, 0, height - pad)
                fill.addColorStop(0.0, "#FFFFFF")
                fill.addColorStop(0.58, "#FBFCFE")
                fill.addColorStop(1.0, "#EEF2F8")

                // 白色水滴 + 立体投影
                ctx.save()
                ctx.shadowColor = "rgba(17,24,39,0.28)"
                ctx.shadowBlur = Math.max(8, shapeWidth * 0.30)
                ctx.shadowOffsetX = 0
                ctx.shadowOffsetY = Math.max(3, shapeWidth * 0.10)
                ctx.fillStyle = fill

                ctx.beginPath()
                ctx.moveTo(cx, tipY)
                ctx.bezierCurveTo(cx - shapeWidth * 0.10, pad + shapeHeight * 0.62,
                                  cx - radius, pad + shapeHeight * 0.48,
                                  cx - radius, topY)
                ctx.arc(cx, topY, radius, Math.PI, 0)
                ctx.bezierCurveTo(cx + radius, pad + shapeHeight * 0.48,
                                  cx + shapeWidth * 0.10, pad + shapeHeight * 0.62,
                                  cx, tipY)
                ctx.closePath()
                ctx.fill()
                ctx.restore()

                // 细灰边，避免白色指针在白色卡片上消失
                ctx.strokeStyle = "rgba(17,24,39,0.14)"
                ctx.lineWidth = 1.2
                ctx.stroke()

                // 顶部高光
                ctx.beginPath()
                ctx.arc(cx - radius * 0.24, topY - radius * 0.18,
                        radius * 0.20, 0, pi2)
                ctx.fillStyle = "rgba(255,255,255,0.95)"
                ctx.fill()
            }
        }
    }
}
