import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import ".."
import "../components"
import "../components/ExpressionParser.js" as Parser

/*!
    教学工具页。
    - 高级计算器：递归下降解析表达式，支持括号、乘方、三角与对数，
      精确分数与近似小数分行展示，深墨青玉显示屏
    - 函数图像：直角坐标 / 参数方程 / 隐式方程，固定视图 + 自动适配，
      Canvas 网格 + 生长动画（不拖拽、不缩放、无重置视图）
    - 倒计时：希沃白板式宽幅深墨舞台，见 CountdownTab
*/
Item {
    id: page

    anchors.fill: parent

    readonly property bool reducedMotion: {
        if (typeof backendBridge !== "undefined" && backendBridge)
            return !backendBridge.motionEnabled
        return false
    }
    readonly property int modeCalculator: 0
    readonly property int modePlotter: 1

    property int mode: modeCalculator

    // ─── 计算器状态 ───
    property string calcExpression: ""
    property string calcResult: "0"
    // 精确分数与近似小数分开存，显示时主行分数、副行近似
    property string calcExact: ""
    property string calcApprox: ""
    property bool calcEvaluated: false
    property string calcError: ""
    readonly property string calcHeadline: calcError.length > 0
                                           ? calcError
                                           : (calcExact.length > 0 ? calcExact : calcResult)
    readonly property string calcExpressionHint: "支持括号、乘方、sin/cos、log/ln"

    readonly property var calcKeys: [
        { "label": "AC", "action": "clear", "kind": "clear" },
        { "label": "(", "action": "insert:(" },
        { "label": ")", "action": "insert:)" },
        { "label": "÷", "action": "insert:/", "kind": "op" },
        { "label": "7", "action": "insert:7" },
        { "label": "8", "action": "insert:8" },
        { "label": "9", "action": "insert:9" },
        { "label": "×", "action": "insert:*", "kind": "op" },
        { "label": "4", "action": "insert:4" },
        { "label": "5", "action": "insert:5" },
        { "label": "6", "action": "insert:6" },
        { "label": "−", "action": "insert:-", "kind": "op" },
        { "label": "1", "action": "insert:1" },
        { "label": "2", "action": "insert:2" },
        { "label": "3", "action": "insert:3" },
        { "label": "+", "action": "insert:+", "kind": "op" },
        { "label": "0", "action": "insert:0" },
        { "label": ".", "action": "insert:." },
        { "label": "⌫", "action": "back", "kind": "back" },
        { "label": "=", "action": "equals", "kind": "equals" }
    ]

    readonly property var calcFunctions: [
        { "label": "sin", "action": "insert:sin(" },
        { "label": "cos", "action": "insert:cos(" },
        { "label": "tan", "action": "insert:tan(" },
        { "label": "√", "action": "insert:sqrt(" },
        { "label": "log", "action": "insert:log(" },
        { "label": "ln", "action": "insert:ln(" },
        { "label": "^", "action": "insert:^" },
        { "label": "π", "action": "insert:pi" }
    ]

    // ─── 函数图像状态 ───
    property string plotText: "x = 16sin^3(t), y = 13cos(t) - 5cos(2t) - 2cos(3t) - cos(4t)"
    // 0 直角、1 参数、2 隐式；-1 自动（按文本推断）
    property int plotModePreference: -1
    property string plotDetectedKind: ""

    readonly property var plotVariableKeys: {
        // 显式模式只决定变量键，不参与文本解析
        if (plotModePreference === 1)
            return ["x", "y", "t"]
        if (plotModePreference === 0 || plotModePreference === 2)
            return ["x", "y"]

        // 自动模式：固定给出 x 与 y，t 只在参数方程时追加
        var keys = ["x", "y"]
        var text = String(plotText)
        if (/\bt\b/.test(text) || (/\bx\s*=/.test(text) && /\by\s*=/.test(text)))
            keys.push("t")
        return keys
    }
    // 参数方程的参数 t 扫过几整圈：螺旋线、蝴蝶曲线需要多圈才能画完
    property int plotTurns: 1
    property var plotPaths: []
    // 固定视图：每次绘制自动适配到曲线范围，画布只读，不支持拖拽 / 缩放 / 重置
    property var plotBounds: ({ "xmin": -1.0, "xmax": 1.0, "ymin": -1.0, "ymax": 1.0,
                                "uniform": true })
    property real plotProgress: 0.0
    property bool hasPlot: false
    property string plotError: ""
    // 绘制是同步计算，连点时用 callLater 合并成一次，避免同一帧内重复采样
    property bool drawQueued: false

    function calcClear() {
        calcExpression = ""
        calcResult = "0"
        calcExact = ""
        calcApprox = ""
        calcEvaluated = false
        calcError = ""
    }

    function calcInsert(token) {
        if (calcEvaluated) {
            // 等号之后再输入运算符表示接着算，输入数字或函数则开始新算式
            var continues = token.length === 1 && "+-*/^%".indexOf(token) >= 0
            calcExpression = continues ? calcResult : ""
            calcEvaluated = false
        }

        if (calcExpression.length >= 160)
            return

        calcExpression += token
        calcError = ""
    }

    function calcBackspace() {
        calcEvaluated = false
        calcError = ""
        if (calcExpression.length > 0)
            calcExpression = calcExpression.substring(0, calcExpression.length - 1)
    }

    function calcEquals() {
        if (calcExpression.length === 0)
            return

        var outcome = Parser.evaluate(calcExpression, {})
        calcEvaluated = true

        if (!outcome.ok) {
            calcError = outcome.error
            calcResult = "错误"
            return
        }

        calcError = ""
        var formatted = Parser.formatResult(outcome)
        calcExact = formatted.exact
        calcApprox = formatted.approx
        calcResult = formatted.value
    }

    function pressCalcKey(action) {
        if (action === "clear")
            calcClear()
        else if (action === "back")
            calcBackspace()
        else if (action === "equals")
            calcEquals()
        else if (action.indexOf("insert:") === 0)
            calcInsert(action.substring(7))
    }

    // ─────────────────────────────────────────────────────────────
    // 表达式解析：区分直角坐标、参数方程与隐式方程
    // ─────────────────────────────────────────────────────────────
    function splitTopLevel(text) {
        var parts = []
        var current = ""
        var depth = 0

        for (var i = 0; i < text.length; ++i) {
            var ch = text.charAt(i)
            if (ch === "(" || ch === "（")
                depth += 1
            else if (ch === ")" || ch === "）")
                depth = Math.max(0, depth - 1)

            if (depth === 0 && (ch === "," || ch === ";" || ch === "\n")) {
                parts.push(current)
                current = ""
                continue
            }
            current += ch
        }
        parts.push(current)

        var cleaned = []
        for (var j = 0; j < parts.length; ++j) {
            var part = parts[j].trim()
            if (part.length > 0)
                cleaned.push(part)
        }
        return cleaned
    }

    function parsePlotSpec(text) {
        var parts = splitTopLevel(text)
        if (parts.length === 0) {
            plotError = "先输入一个函数表达式"
            return null
        }

        if (parts.length === 2) {
            var first = /^([xy])\s*=(.*)$/i.exec(parts[0])
            var second = /^([xy])\s*=(.*)$/i.exec(parts[1])
            if (first && second && first[1].toLowerCase() !== second[1].toLowerCase()) {
                var byName = {}
                byName[first[1].toLowerCase()] = first[2].trim()
                byName[second[1].toLowerCase()] = second[2].trim()
                if (byName.x && byName.y)
                    return { "kind": "parametric", "xExpr": byName.x, "yExpr": byName.y }
            }
        }

        if (parts.length > 2) {
            plotError = "表达式太多啦，最多支持两条参数方程"
            return null
        }

        var body = parts[0]
        var equals = body.indexOf("=")

        if (equals >= 0) {
            var left = body.substring(0, equals).trim()
            var right = body.substring(equals + 1).trim()

            if (right.length === 0) {
                plotError = "等号右边不能为空"
                return null
            }
            if (/^y$/i.test(left))
                return { "kind": "explicit", "expr": right }
            if (/^x$/i.test(left)) {
                plotError = "参数方程需要同时给出 x = ... 与 y = ..."
                return null
            }
            return { "kind": "implicit", "lhs": left, "rhs": right }
        }

        return { "kind": "explicit", "expr": body }
    }

    function storePaths(paths, bounds) {
        if (paths.length === 0) {
            plotError = "这个表达式在可见范围内没有曲线"
            return
        }

        plotBounds = bounds
        plotPaths = paths
        hasPlot = true
        plotProgress = reducedMotion ? 1.0 : 0.0
        plotCanvas.requestPaint()
        if (!reducedMotion)
            growthAnimation.restart()
    }

    function padBounds(minimum, maximum) {
        var span = maximum - minimum
        if (!isFinite(span) || span <= 0)
            span = 1.0
        var pad = span * 0.12
        return [minimum - pad, maximum + pad]
    }

    // 固定视图图例：常规范围保留一位小数，极大 / 极小值压成两三位有效数字
    function formatBound(value) {
        if (!isFinite(value))
            return "0"
        var magnitude = Math.abs(value)
        if (magnitude >= 1000 || (magnitude > 0 && magnitude < 0.01))
            return String(Number(value.toPrecision(2)))
        return value.toFixed(1)
    }

    // 统一采样：返回分段点集与 y 范围；jumpLimit<=0 时按数据范围自动取阈值
    function sampleExplicit(compiled, xmin, xmax, samples, jumpLimit) {
        var span = xmax - xmin
        if (!isFinite(span) || span <= 0 || samples < 2)
            return null

        var xs = []
        var ys = []
        var valid = []
        var minimum = Infinity
        var maximum = -Infinity

        for (var i = 0; i < samples; ++i) {
            var x = xmin + span * i / (samples - 1)
            var y = compiled.fn({ "x": x })
            var usable = isFinite(y) && Math.abs(y) <= 1e4
            xs.push(x)
            ys.push(y)
            valid.push(usable)
            if (usable) {
                minimum = Math.min(minimum, y)
                maximum = Math.max(maximum, y)
            }
        }

        if (minimum === Infinity)
            return null

        // 相邻点跳变超过数据跨度一半即视为极点：tan / 1÷x 两侧反号会远超阈值，
        // 而 sin、x^2 这类连续曲线的相邻增量远小于该值
        var limit = jumpLimit > 0 ? jumpLimit : Math.max(1e-9, (maximum - minimum) * 0.5)
        var paths = []
        var current = []

        for (var k = 0; k < samples; ++k) {
            if (!valid[k]) {
                if (current.length > 1)
                    paths.push(current)
                current = []
                continue
            }
            if (current.length > 0) {
                var previous = current[current.length - 1]
                if (Math.abs(ys[k] - previous[1]) > limit) {
                    if (current.length > 1)
                        paths.push(current)
                    current = []
                }
            }
            current.push([xs[k], ys[k]])
        }
        if (current.length > 1)
            paths.push(current)

        if (paths.length === 0)
            return null

        return { "paths": paths, "minY": minimum, "maxY": maximum }
    }

    function computeExplicit(spec) {
        var compiled = Parser.compile(spec.expr)
        if (!compiled.ok) {
            plotError = compiled.error
            return
        }
        for (var v = 0; v < compiled.variables.length; ++v) {
            if (compiled.variables[v] !== "x") {
                plotError = "直角坐标方程只能使用变量 x"
                return
            }
        }

        // 阶跃函数的跳变恒为 1，用固定的 0.75 阈值才能切开；普通曲线仍用数据跨度一半
        var stepLike = /(floor|ceil|round|sign)\s*\(/i.test(String(spec.expr))
        var result = sampleExplicit(compiled, -10.0, 10.0, 600, stepLike ? 0.75 : 0)
        if (!result) {
            plotError = "这个表达式在可见范围内没有曲线"
            return
        }

        var vertical = padBounds(result.minY, result.maxY)
        storePaths(result.paths, { "xmin": -10.0, "xmax": 10.0,
                                   "ymin": vertical[0], "ymax": vertical[1],
                                   "uniform": false })
    }

    function computeParametric(spec) {
        var xCompiled = Parser.compile(spec.xExpr)
        var yCompiled = Parser.compile(spec.yExpr)
        if (!xCompiled.ok) {
            plotError = "x 表达式：" + xCompiled.error
            return
        }
        if (!yCompiled.ok) {
            plotError = "y 表达式：" + yCompiled.error
            return
        }

        var variables = xCompiled.variables.concat(yCompiled.variables)
        for (var v = 0; v < variables.length; ++v) {
            if (variables[v] !== "t") {
                plotError = "参数方程只能使用变量 t"
                return
            }
        }

        var samples = Math.min(3600, 720 * Math.max(1, page.plotTurns))
        var points = []
        var minX = Infinity
        var maxX = -Infinity
        var minY = Infinity
        var maxY = -Infinity

        for (var i = 0; i <= samples; ++i) {
            var t = 2 * Math.PI * Math.max(1, page.plotTurns) * i / samples
            var x = xCompiled.fn({ "t": t })
            var y = yCompiled.fn({ "t": t })

            if (!isFinite(x) || !isFinite(y) || Math.abs(x) > 1e4 || Math.abs(y) > 1e4)
                continue

            points.push([x, y])
            minX = Math.min(minX, x)
            maxX = Math.max(maxX, x)
            minY = Math.min(minY, y)
            maxY = Math.max(maxY, y)
        }

        if (points.length < 2) {
            plotError = "这个参数方程没有可绘制的点"
            return
        }

        // 断点处相邻点距离会突然拉大（如 tan(t) 的极点），按视域尺度切段
        var span = Math.max(maxX - minX, maxY - minY)
        var jump = Math.max(1e-6, span * 0.1)
        var paths = []
        var current = []

        for (var p = 0; p < points.length; ++p) {
            var point = points[p]
            if (current.length > 0) {
                var previous = current[current.length - 1]
                var deltaX = point[0] - previous[0]
                var deltaY = point[1] - previous[1]
                if (Math.sqrt(deltaX * deltaX + deltaY * deltaY) > jump) {
                    if (current.length > 1)
                        paths.push(current)
                    current = []
                }
            }
            current.push(point)
        }
        if (current.length > 1)
            paths.push(current)

        if (paths.length === 0) {
            plotError = "这个参数方程没有可绘制的点"
            return
        }

        var horizontal = padBounds(minX, maxX)
        var vertical = padBounds(minY, maxY)
        storePaths(paths, { "xmin": horizontal[0], "xmax": horizontal[1],
                            "ymin": vertical[0], "ymax": vertical[1],
                            "uniform": true })
    }

    function computeImplicit(spec) {
        var leftCompiled = Parser.compile(spec.lhs)
        var rightCompiled = Parser.compile(spec.rhs)
        if (!leftCompiled.ok) {
            plotError = "等式左边：" + leftCompiled.error
            return
        }
        if (!rightCompiled.ok) {
            plotError = "等式右边：" + rightCompiled.error
            return
        }

        var variables = leftCompiled.variables.concat(rightCompiled.variables)
        for (var v = 0; v < variables.length; ++v) {
            if (variables[v] !== "x" && variables[v] !== "y") {
                plotError = "隐式方程只能使用变量 x 与 y"
                return
            }
        }

        // 等值线（marching squares）：把满足 F(x, y) = 0 的格子边连成线段
        var size = 132
        var xmin = -3.0
        var xmax = 3.0
        var ymin = -3.0
        var ymax = 3.0
        var dx = (xmax - xmin) / size
        var dy = (ymax - ymin) / size

        var field = []
        for (var j = 0; j <= size; ++j) {
            for (var i = 0; i <= size; ++i) {
                var x = xmin + i * dx
                var y = ymin + j * dy
                field.push(leftCompiled.fn({ "x": x, "y": y })
                           - rightCompiled.fn({ "x": x, "y": y }))
            }
        }

        var paths = []
        var rowStride = size + 1
        var minX = Infinity
        var maxX = -Infinity
        var minY = Infinity
        var maxY = -Infinity

        function keep(point) {
            minX = Math.min(minX, point[0])
            maxX = Math.max(maxX, point[0])
            minY = Math.min(minY, point[1])
            maxY = Math.max(maxY, point[1])
            return point
        }

        function edgePoint(a, b, ax, ay, bx, by) {
            if ((a >= 0) === (b >= 0))
                return null
            var t = Math.abs(a - b) < 1e-12 ? 0.5 : a / (a - b)
            return [ax + (bx - ax) * t, ay + (by - ay) * t]
        }

        for (var row = 0; row < size; ++row) {
            for (var column = 0; column < size; ++column) {
                var index = row * rowStride + column
                var v0 = field[index]
                var v1 = field[index + 1]
                var v2 = field[index + rowStride + 1]
                var v3 = field[index + rowStride]

                var x0 = xmin + column * dx
                var y0 = ymin + row * dy
                var x1 = x0 + dx
                var y1 = y0 + dy

                var crossings = []
                var edge

                edge = edgePoint(v0, v1, x0, y0, x1, y0)
                if (edge !== null) crossings.push(edge)
                edge = edgePoint(v1, v2, x1, y0, x1, y1)
                if (edge !== null) crossings.push(edge)
                edge = edgePoint(v2, v3, x1, y1, x0, y1)
                if (edge !== null) crossings.push(edge)
                edge = edgePoint(v3, v0, x0, y1, x0, y0)
                if (edge !== null) crossings.push(edge)

                if (crossings.length === 2) {
                    keep(crossings[0])
                    keep(crossings[1])
                    paths.push([crossings[0], crossings[1]])
                } else if (crossings.length === 4) {
                    for (var c = 0; c < 4; ++c)
                        keep(crossings[c])
                    paths.push([crossings[0], crossings[1]])
                    paths.push([crossings[2], crossings[3]])
                }
            }
        }

        if (paths.length === 0) {
            plotError = "这个方程在可见范围内没有曲线"
            return
        }

        // 视图跟着曲线走：按实际描出的点收拢坐标范围，小图形也能铺满画布
        var horizontal = padBounds(minX, maxX)
        var vertical = padBounds(minY, maxY)
        storePaths(paths, { "xmin": horizontal[0], "xmax": horizontal[1],
                            "ymin": vertical[0], "ymax": vertical[1],
                            "uniform": true })
    }

    // 连点「绘制」合并成一次：整屏采样是同步计算，连点不该叠着跑
    function requestDraw() {
        if (drawQueued)
            return

        drawQueued = true
        Qt.callLater(function() {
            if (!page.drawQueued)
                return
            page.drawQueued = false
            page.drawPlot()
        })
    }

    function drawPlot() {
        drawQueued = false
        growthAnimation.stop()
        plotError = ""
        hasPlot = false
        plotPaths = []
        plotProgress = 0.0

        var text = String(plotText).trim()
        var spec = parsePlotSpec(text)
        if (spec === null)
            return

        plotDetectedKind = spec.kind

        if (spec.kind === "explicit")
            computeExplicit(spec)
        else if (spec.kind === "parametric")
            computeParametric(spec)
        else
            computeImplicit(spec)
    }

    function applyPreset(text, turns) {
        plotText = text
        plotTurns = turns === undefined || turns === null ? 1 : turns
        plotField.text = text
        drawPlot()
    }

    // 清空画布：停止生长动画并把固定视图恢复到默认范围，避免残留图例
    function clearPlot() {
        plotText = ""
        plotDetectedKind = ""
        hasPlot = false
        plotPaths = []
        plotProgress = 0.0
        plotError = ""
        plotBounds = { "xmin": -1.0, "xmax": 1.0, "ymin": -1.0, "ymax": 1.0,
                       "uniform": true }
        growthAnimation.stop()
        plotField.text = ""
        plotCanvas.requestPaint()
    }

    // 启动时工具页不可见，推迟到首次切到函数图像再计算，避免启动阶段白算坐标
    onModeChanged: {
        // 清空后或表达式报错后切回本页不再自动重算：避免凭空弹出「先输入表达式」错误
        if (mode === modePlotter && !hasPlot && plotProgress <= 0
                && String(plotText).trim().length > 0 && plotError.length === 0)
            Qt.callLater(drawPlot)
    }

    // 保留 NumberAnimation 而非 Animator：plotProgress 的中间值要被画布 onPaint
    // 在 GUI 线程逐帧读取来「生长」曲线；Animator 只在结束后写回属性，动画会直接跳到终点。
    NumberAnimation {
        id: growthAnimation
        target: page
        property: "plotProgress"
        from: 0.0
        to: 1.0
        duration: 1600
        easing.type: Easing.InOutSine
    }

    Item {
        id: pageContent
        anchors.fill: parent
        anchors.margins: Theme.pagePadding

        // ─────────────────────────────────────────────────────────
        // 标题与模式切换
        // ─────────────────────────────────────────────────────────
        Item {
            id: header

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 80

            PageHeader {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                horizontalPadding: 0
                topPadding: 0
                bottomPadding: 0
                title: "工具"
                subtitle: "算一算，画一画，随手可用"
            }

            ToolSegment {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 304
                height: 44
                currentIndex: page.mode
                labels: ["计算器", "函数图像", "倒计时"]
                onSelected: function(index) {
                    page.mode = index
                    if (index === page.modePlotter && page.hasPlot
                            && page.plotProgress < 1.0)
                        growthAnimation.restart()
                }
            }
        }

        StackLayout {
            id: toolStack

            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            currentIndex: page.mode

            // ─────────────────────────────────────────────────────
            // 计算器
            // ─────────────────────────────────────────────────────
            Item {
                Flickable {
                    id: calcFlick

                    anchors.fill: parent
                    clip: true
                    contentWidth: width
                    contentHeight: calcSheet.height + 20
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: AppScrollBar {
                        policy: ScrollBar.AsNeeded
                    }

                    // 暖白纸卡 + 金边；内部显示屏为深墨青玉质感
                    Rectangle {
                        id: calcSheet

                        width: Math.min(480, calcFlick.width - 16)
                        x: (calcFlick.width - width) / 2
                        y: 8
                        height: calcColumn.implicitHeight + 36
                        radius: 22
                        gradient: Theme.paperGradient
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.gold, 0.5)

                        Column {
                            id: calcColumn

                            x: 18
                            y: 18
                            width: parent.width - 36
                            spacing: 10

                            // 卡片抬头
                            Item {
                                width: parent.width
                                height: 18

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 3
                                    height: 13
                                    radius: 1.5
                                    color: Theme.gold
                                }

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "标准计算器"
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.4
                                }

                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "精确分数 · 近似 6 位"
                                    color: Theme.textTertiary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                }
                            }

                            // ───── 深墨青玉显示屏 ─────
                            Item {
                                id: calcDisplay

                                width: parent.width
                                height: 120

                                Canvas {
                                    id: calcDisplayCanvas

                                    anchors.fill: parent
                                    enabled: false
                                    onWidthChanged: requestPaint()
                                    onHeightChanged: requestPaint()
                                    Component.onCompleted: requestPaint()

                                    onPaint: {
                                        var ctx = getContext("2d")
                                        ctx.clearRect(0, 0, width, height)
                                        if (width <= 0 || height <= 0)
                                            return

                                        function roundRect(x, y, w, h, r) {
                                            ctx.beginPath()
                                            ctx.moveTo(x + r, y)
                                            ctx.lineTo(x + w - r, y)
                                            ctx.quadraticCurveTo(x + w, y, x + w, y + r)
                                            ctx.lineTo(x + w, y + h - r)
                                            ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h)
                                            ctx.lineTo(x + r, y + h)
                                            ctx.quadraticCurveTo(x, y + h, x, y + h - r)
                                            ctx.lineTo(x, y + r)
                                            ctx.quadraticCurveTo(x, y, x + r, y)
                                            ctx.closePath()
                                        }

                                        var corner = 18
                                        roundRect(0.5, 0.5, width - 1, height - 1, corner)
                                        var background = ctx.createLinearGradient(0, 0, 0, height)
                                        background.addColorStop(0.0, "#0F2E2A")
                                        background.addColorStop(0.55, "#0B211F")
                                        background.addColorStop(1.0, "#091B19")
                                        ctx.fillStyle = background
                                        ctx.fill()

                                        ctx.save()
                                        roundRect(0.5, 0.5, width - 1, height - 1, corner)
                                        ctx.clip()

                                        // 左上青玉微光
                                        var jade = ctx.createRadialGradient(width * 0.1, height * 0.05, 0,
                                                                            width * 0.1, height * 0.05,
                                                                            width * 0.74)
                                        jade.addColorStop(0.0, "rgba(47,145,124,0.44)")
                                        jade.addColorStop(0.45, "rgba(30,110,99,0.16)")
                                        jade.addColorStop(1.0, "rgba(30,110,99,0)")
                                        ctx.fillStyle = jade
                                        ctx.fillRect(0, 0, width, height)

                                        // 右上鎏金微光
                                        var goldGlow = ctx.createRadialGradient(width * 0.94, height * 0.02, 0,
                                                                                width * 0.94, height * 0.02,
                                                                                width * 0.52)
                                        goldGlow.addColorStop(0.0, "rgba(231,189,121,0.28)")
                                        goldGlow.addColorStop(0.5, "rgba(192,143,75,0.08)")
                                        goldGlow.addColorStop(1.0, "rgba(192,143,75,0)")
                                        ctx.fillStyle = goldGlow
                                        ctx.fillRect(0, 0, width, height)

                                        // 右侧同心金线：签筒口沿的意象
                                        ctx.save()
                                        ctx.translate(width - 24, 8)
                                        for (var ring = 0; ring < 3; ++ring) {
                                            ctx.beginPath()
                                            ctx.arc(0, 0, 44 + ring * 17, 0, Math.PI * 2)
                                            ctx.lineWidth = 1
                                            ctx.strokeStyle = ring === 0 ? "rgba(231,189,121,0.18)"
                                                                         : "rgba(231,189,121,0.07)"
                                            ctx.stroke()
                                        }
                                        ctx.restore()

                                        ctx.restore()

                                        // 鎏金描边
                                        roundRect(0.5, 0.5, width - 1, height - 1, corner)
                                        var rim = ctx.createLinearGradient(0, 0, width, height)
                                        rim.addColorStop(0.0, "rgba(231,189,121,0.64)")
                                        rim.addColorStop(0.45, "rgba(192,143,75,0.26)")
                                        rim.addColorStop(1.0, "rgba(231,189,121,0.52)")
                                        ctx.strokeStyle = rim
                                        ctx.lineWidth = 1
                                        ctx.stroke()
                                    }
                                }

                                // 显示内容：表达式 / 主行（分数或结果） / 近似小数
                                Item {
                                    anchors.fill: parent
                                    anchors.margins: 14

                                    Item {
                                        id: calcDisplayTop

                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        height: 18

                                        Item {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: radRow.implicitWidth
                                            height: 14

                                            Row {
                                                id: radRow
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 6

                                                Item {
                                                    width: 6
                                                    height: 14

                                                    Rectangle {
                                                        anchors.centerIn: parent
                                                        width: 6
                                                        height: 6
                                                        radius: 3
                                                        color: Theme.goldBright
                                                    }
                                                }

                                                Text {
                                                    text: "RAD"
                                                    color: Theme.onHeroFaint
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    font.letterSpacing: 1.6
                                                }
                                            }
                                        }

                                        Text {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 58
                                            horizontalAlignment: Text.AlignRight
                                            verticalAlignment: Text.AlignVCenter
                                            text: page.calcExpression.length > 0
                                                  ? page.calcExpression
                                                  : page.calcExpressionHint
                                            color: page.calcExpression.length > 0
                                                   ? Theme.onHeroMuted : Theme.onHeroFaint
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            elide: Text.ElideLeft
                                        }
                                    }

                                    Text {
                                        id: calcMainText

                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: calcDisplayTop.bottom
                                        anchors.topMargin: 4
                                        height: 46
                                        text: page.calcHeadline
                                        horizontalAlignment: Text.AlignRight
                                        verticalAlignment: Text.AlignVCenter
                                        color: page.calcError.length > 0 ? "#F3A58F" : Theme.onHero
                                        font.family: Theme.fontFamily
                                        font.pixelSize: page.calcError.length > 0
                                                        ? (page.calcHeadline.length > 18 ? 17 : 20)
                                                        : (page.calcHeadline.length > 12 ? 22 : 34)
                                        font.weight: Font.Bold
                                        wrapMode: page.calcError.length > 0 ? Text.Wrap : Text.NoWrap
                                        maximumLineCount: page.calcError.length > 0 ? 2 : 1
                                        elide: page.calcError.length > 0 ? Text.ElideRight : Text.ElideLeft
                                        lineHeight: 1.15
                                    }

                                    Text {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: calcMainText.bottom
                                        visible: page.calcError.length === 0
                                                 && page.calcApprox.length > 0
                                        text: page.calcApprox
                                        horizontalAlignment: Text.AlignRight
                                        color: Theme.onHeroMuted
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        elide: Text.ElideLeft
                                    }
                                }
                            }

                            // 函数键
                            GridLayout {
                                width: parent.width
                                columns: 4
                                columnSpacing: 8
                                rowSpacing: 8

                                Repeater {
                                    model: page.calcFunctions

                                    delegate: CalcKey {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 40
                                        label: modelData.label
                                        compact: true
                                        onTriggered: page.pressCalcKey(modelData.action)
                                    }
                                }
                            }

                            // 数字与运算符
                            GridLayout {
                                width: parent.width
                                columns: 4
                                columnSpacing: 8
                                rowSpacing: 8

                                Repeater {
                                    model: page.calcKeys

                                    delegate: CalcKey {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 48
                                        label: modelData.label
                                        kind: modelData.kind ? modelData.kind : "digit"
                                        onTriggered: page.pressCalcKey(modelData.action)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ─────────────────────────────────────────────────────
            // 函数图像：固定画布（不拖拽 / 不缩放 / 无重置视图）
            // ─────────────────────────────────────────────────────
            RowLayout {
                spacing: 16

                // 左侧：表达式 + 预设 + 数学键盘
                Rectangle {
                    Layout.preferredWidth: 340
                    Layout.fillHeight: true
                    radius: 22
                    gradient: Theme.paperGradient
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.gold, 0.5)

                    Flickable {
                        id: plotPanelFlick

                        anchors.fill: parent
                        anchors.margins: 16
                        clip: true
                        contentWidth: width
                        contentHeight: plotPanel.height + 4
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: AppScrollBar {
                            policy: ScrollBar.AsNeeded
                        }

                        Column {
                            id: plotPanel

                            width: plotPanelFlick.width
                            spacing: 10

                            Item {
                                width: parent.width
                                height: 20

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 3
                                    height: 13
                                    radius: 1.5
                                    color: Theme.gold
                                }

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "函数表达式"
                                    color: Theme.textPrimary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.4
                                }
                            }

                            Text {
                                width: parent.width
                                text: "支持 y = f(x)、参数方程 x = ..., y = ... 以及隐式方程 F(x, y) = G(x, y)"
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontMicro
                                wrapMode: Text.WordWrap
                                lineHeight: 1.3
                            }

                            // 固定视图说明
                            Item {
                                width: parent.width
                                height: fixedNote.implicitHeight

                                Rectangle {
                                    x: 1
                                    y: 5
                                    width: 5
                                    height: 5
                                    radius: 2.5
                                    color: Theme.gold
                                }

                                Text {
                                    id: fixedNote
                                    x: 12
                                    width: parent.width - 12
                                    text: "固定视图 · 自动适配坐标范围，画布不拖拽、不缩放"
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontMicro
                                    wrapMode: Text.WordWrap
                                    lineHeight: 1.25
                                }
                            }

                            // 模式选择：只改变量键与提示，不改变文本解析
                            Row {
                                width: parent.width
                                spacing: 6

                                Repeater {
                                    model: [
                                        { "label": "自动", "mode": -1 },
                                        { "label": "直角", "mode": 0 },
                                        { "label": "参数", "mode": 1 },
                                        { "label": "隐式", "mode": 2 }
                                    ]

                                    delegate: Rectangle {
                                        id: modePill

                                        readonly property bool active: page.plotModePreference === modelData.mode

                                        width: (parent.width - 18) / 4
                                        height: 30
                                        radius: 15
                                        color: modePill.active
                                               ? Theme.primary
                                               : (modeMouse.containsMouse ? Theme.goldSoft : "#FFFDF8")
                                        border.width: 1
                                        border.color: modePill.active
                                                      ? Theme.withAlpha(Theme.goldBright, 0.55)
                                                      : (modeMouse.containsMouse ? Theme.gold : Theme.border)

                                        Behavior on color {
                                            ColorAnimation {
                                                duration: Theme.durationFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }

                                        Behavior on border.color {
                                            ColorAnimation {
                                                duration: Theme.durationFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }

                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            color: modePill.active ? Theme.white : Theme.textSecondary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: modePill.active ? Font.DemiBold : Font.Normal
                                        }

                                        MouseArea {
                                            id: modeMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.plotModePreference = modelData.mode
                                        }
                                    }
                                }
                            }

                            Text {
                                width: parent.width
                                visible: page.plotDetectedKind.length > 0
                                text: "当前识别为：" + (page.plotDetectedKind === "parametric"
                                      ? "参数方程" : (page.plotDetectedKind === "implicit"
                                                      ? "隐式方程" : "直角坐标"))
                                color: Theme.primary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontMicro
                            }

                            TextArea {
                                id: plotField

                                width: parent.width
                                height: 100
                                text: page.plotText
                                selectByMouse: true
                                selectionColor: Theme.primary
                                selectedTextColor: Theme.white
                                color: Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                wrapMode: TextArea.WrapAnywhere
                                leftPadding: 12
                                rightPadding: 12
                                topPadding: 10
                                bottomPadding: 10

                                background: Rectangle {
                                    radius: 12
                                    color: plotField.activeFocus ? "#FFFFFF" : "#FFFDF8"
                                    border.width: 1
                                    border.color: plotField.activeFocus
                                                  ? Theme.primary
                                                  : Theme.border
                                }

                                onTextChanged: {
                                    page.plotText = text
                                    // 用户开始修改表达式后立即清除旧错误，画布回到「等待绘制」
                                    if (page.plotError.length > 0)
                                        page.plotError = ""
                                }
                            }

                            // 图形预设
                            Item {
                                width: parent.width
                                height: 16

                                Text {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "图形预设"
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontMicro
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.8
                                }

                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "点选即绘制"
                                    color: Theme.textTertiary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontMicro
                                }
                            }

                            Flow {
                                width: parent.width
                                spacing: 6

                                Repeater {
                                    model: [
                                        { "label": "爱心", "turns": 1,
                                          "text": "x = 16sin^3(t), y = 13cos(t) - 5cos(2t) - 2cos(3t) - cos(4t)" },
                                        { "label": "方程爱心", "turns": 1,
                                          "text": "x^2 + (y - (x^2)^(1/3))^2 = 1" },
                                        { "label": "玫瑰线", "turns": 1,
                                          "text": "x = 10cos(3t)cos(t), y = 10cos(3t)sin(t)" },
                                        { "label": "蝴蝶曲线", "turns": 6,
                                          "text": "x = sin(t)(exp(cos(t)) - 2cos(4t) - sin(t/12)^5), y = cos(t)(exp(cos(t)) - 2cos(4t) - sin(t/12)^5)" },
                                        { "label": "阿基米德螺旋线", "turns": 3,
                                          "text": "x = t cos(t), y = t sin(t)" },
                                        { "label": "莫比乌斯环", "turns": 2,
                                          "text": "x = (1 + 0.6cos(t/2))cos(t), y = (1 + 0.6cos(t/2))sin(t) + 0.6sin(t/2)" },
                                        { "label": "抛物线", "turns": 1,
                                          "text": "y = x^2" },
                                        { "label": "正弦波", "turns": 1,
                                          "text": "y = sin(x)" },
                                        { "label": "圆", "turns": 1,
                                          "text": "x^2 + y^2 = 9" }
                                    ]

                                    delegate: Rectangle {
                                        width: presetLabel.implicitWidth + 22
                                        height: 26
                                        radius: 13
                                        color: presetMouse.containsMouse
                                               ? Theme.goldSoft : Theme.surfaceAlt
                                        border.width: 1
                                        border.color: presetMouse.containsMouse
                                                      ? Theme.gold
                                                      : Theme.withAlpha(Theme.gold, 0.2)

                                        Behavior on color {
                                            ColorAnimation {
                                                duration: Theme.durationFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }

                                        Behavior on border.color {
                                            ColorAnimation {
                                                duration: Theme.durationFast
                                                easing.type: Easing.OutCubic
                                            }
                                        }

                                        Text {
                                            id: presetLabel
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            color: presetMouse.containsMouse
                                                   ? Theme.textPrimary : Theme.primary
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontMicro
                                            font.weight: Font.DemiBold
                                        }

                                        MouseArea {
                                            id: presetMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.applyPreset(modelData.text, modelData.turns)
                                        }
                                    }
                                }
                            }

                            // 绘制 / 清空
                            Row {
                                spacing: 8

                                ToolAction {
                                    width: 108
                                    height: 40
                                    primary: true
                                    text: "绘制"
                                    // 连点合并：同一帧内的重复点击只算一次
                                    onClicked: page.requestDraw()
                                }

                                ToolAction {
                                    width: 80
                                    height: 40
                                    text: "清空"
                                    onClicked: page.clearPlot()
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: Theme.divider
                            }

                            MathKeypad {
                                width: parent.width
                                target: plotField
                                variableKeys: page.plotVariableKeys
                            }

                            Item {
                                width: parent.width
                                height: 2
                            }
                        }
                    }
                }

                // 右侧：深墨固定画布（无任何鼠标交互）
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 22
                    gradient: Theme.heroGradient
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.gold, 0.55)
                    clip: true

                    // 顶部信息条：左侧固定视图徽标、右侧坐标范围图例，避免压住刻度
                    Item {
                        id: canvasTopBar

                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 44

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            height: 1
                            color: Theme.withAlpha(Theme.goldBright, 0.14)
                        }
                    }

                    // 画布区：位于顶部信息条之下，无任何鼠标交互
                    Item {
                        id: canvasArea

                        anchors.top: canvasTopBar.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                    }

                    Canvas {
                        id: plotCanvas

                        anchors.fill: canvasArea
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onVisibleChanged: if (visible) requestPaint()
                        Component.onCompleted: requestPaint()

                        Connections {
                            target: page

                            function onPlotProgressChanged() {
                                plotCanvas.requestPaint()
                            }

                            function onHasPlotChanged() {
                                plotCanvas.requestPaint()
                            }

                            function onPlotPathsChanged() {
                                plotCanvas.requestPaint()
                            }

                            function onPlotBoundsChanged() {
                                plotCanvas.requestPaint()
                            }
                        }

                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.setTransform(1, 0, 0, 1, 0, 0)
                            ctx.clearRect(0, 0, width, height)
                            if (width <= 0 || height <= 0)
                                return

                            // 固定视图：直接使用自动适配后的 plotBounds
                            var bounds = page.plotBounds
                            var spanX = bounds.xmax - bounds.xmin
                            var spanY = bounds.ymax - bounds.ymin
                            if (!isFinite(spanX) || !isFinite(spanY) || spanX <= 0 || spanY <= 0)
                                return

                            // 绘图区留白：左侧给 y 刻度、底部给 x 刻度
                            var padLeft = 38
                            var padRight = 18
                            var padTop = 18
                            var padBottom = 26
                            var plotW = Math.max(1, width - padLeft - padRight)
                            var plotH = Math.max(1, height - padTop - padBottom)

                            var scaleX = plotW / spanX
                            var scaleY = plotH / spanY
                            if (bounds.uniform)
                                scaleX = scaleY = Math.min(scaleX, scaleY)

                            var offsetX = padLeft + (plotW - spanX * scaleX) / 2
                            var offsetY = padTop + (plotH - spanY * scaleY) / 2
                            var plotLeft = offsetX
                            var plotRight = offsetX + spanX * scaleX
                            var plotTop = offsetY
                            var plotBottom = offsetY + spanY * scaleY

                            function mapX(value) {
                                return offsetX + (value - bounds.xmin) * scaleX
                            }

                            function mapY(value) {
                                return offsetY + (bounds.ymax - value) * scaleY
                            }

                            // 网格步长取 1 / 2 / 5 × 10^n，x / y 各自适配，避免极端范围刷出上万条线
                            function niceStep(span, targetCount) {
                                var raw = span / Math.max(1, targetCount)
                                if (!isFinite(raw) || raw <= 0)
                                    return 1
                                var base = Math.pow(10, Math.floor(Math.log(raw) / Math.LN10))
                                var multiple = raw / base
                                if (multiple >= 5)
                                    return base * 10
                                if (multiple >= 2)
                                    return base * 5
                                if (multiple >= 1)
                                    return base * 2
                                return base
                            }

                            function formatTick(value, stepValue) {
                                if (Math.abs(value) < stepValue * 1e-6)
                                    value = 0
                                // 极大数值用科学计数法，避免刻度文字超出左侧留白
                                if (Math.abs(value) >= 10000)
                                    return value.toExponential(1)
                                var decimals = stepValue >= 1
                                               ? 0
                                               : Math.min(3, Math.max(1, Math.ceil(-Math.log(stepValue) / Math.LN10)))
                                return value.toFixed(decimals)
                            }

                            // 背景微光：左上青玉、右上鎏金
                            var jadeGlow = ctx.createRadialGradient(width * 0.14, height * 0.1, 0,
                                                                    width * 0.14, height * 0.1,
                                                                    Math.max(width, height) * 0.78)
                            jadeGlow.addColorStop(0.0, "rgba(47,145,124,0.22)")
                            jadeGlow.addColorStop(0.5, "rgba(30,110,99,0.08)")
                            jadeGlow.addColorStop(1.0, "rgba(30,110,99,0)")
                            ctx.fillStyle = jadeGlow
                            ctx.fillRect(0, 0, width, height)

                            var goldGlow = ctx.createRadialGradient(width * 0.94, height * 0.06, 0,
                                                                    width * 0.94, height * 0.06,
                                                                    Math.max(width, height) * 0.55)
                            goldGlow.addColorStop(0.0, "rgba(231,189,121,0.16)")
                            goldGlow.addColorStop(0.5, "rgba(192,143,75,0.05)")
                            goldGlow.addColorStop(1.0, "rgba(192,143,75,0)")
                            ctx.fillStyle = goldGlow
                            ctx.fillRect(0, 0, width, height)

                            var stepX = niceStep(spanX, 8)
                            var stepY = niceStep(spanY, 6)
                            var firstX = Math.ceil(bounds.xmin / stepX)
                            var lastX = Math.floor(bounds.xmax / stepX)
                            var firstY = Math.ceil(bounds.ymin / stepY)
                            var lastY = Math.floor(bounds.ymax / stepY)
                            var labelEveryX = Math.max(1, Math.ceil((lastX - firstX + 1) / 6))
                            var labelEveryY = Math.max(1, Math.ceil((lastY - firstY + 1) / 5))

                            // 细网格
                            ctx.lineWidth = 1
                            ctx.strokeStyle = "rgba(231,189,121,0.11)"
                            ctx.beginPath()
                            for (var ix = firstX; ix <= lastX; ++ix) {
                                var gridX = mapX(ix * stepX)
                                ctx.moveTo(gridX, plotTop)
                                ctx.lineTo(gridX, plotBottom)
                            }
                            for (var iy = firstY; iy <= lastY; ++iy) {
                                var gridY = mapY(iy * stepY)
                                ctx.moveTo(plotLeft, gridY)
                                ctx.lineTo(plotRight, gridY)
                            }
                            ctx.stroke()

                            // 坐标轴
                            ctx.strokeStyle = "rgba(231,189,121,0.46)"
                            ctx.lineWidth = 1.2
                            ctx.beginPath()
                            if (bounds.xmin <= 0 && bounds.xmax >= 0) {
                                var axisX = mapX(0)
                                ctx.moveTo(axisX, plotTop)
                                ctx.lineTo(axisX, plotBottom)
                            }
                            if (bounds.ymin <= 0 && bounds.ymax >= 0) {
                                var axisY = mapY(0)
                                ctx.moveTo(plotLeft, axisY)
                                ctx.lineTo(plotRight, axisY)
                            }
                            ctx.stroke()

                            // 图框
                            ctx.strokeStyle = "rgba(231,189,121,0.16)"
                            ctx.lineWidth = 1
                            ctx.beginPath()
                            ctx.moveTo(plotLeft, plotTop)
                            ctx.lineTo(plotRight, plotTop)
                            ctx.lineTo(plotRight, plotBottom)
                            ctx.lineTo(plotLeft, plotBottom)
                            ctx.closePath()
                            ctx.stroke()

                            // 刻度文字
                            ctx.font = "10px 'Microsoft YaHei UI'"
                            ctx.fillStyle = "rgba(191,212,204,0.66)"
                            ctx.textAlign = "center"
                            ctx.textBaseline = "top"
                            for (var tx = firstX; tx <= lastX; ++tx) {
                                if ((tx - firstX) % labelEveryX !== 0)
                                    continue
                                var labelX = tx * stepX
                                ctx.fillText(formatTick(labelX, stepX), mapX(labelX), plotBottom + 7)
                            }
                            ctx.textAlign = "right"
                            ctx.textBaseline = "middle"
                            for (var ty = firstY; ty <= lastY; ++ty) {
                                if ((ty - firstY) % labelEveryY !== 0)
                                    continue
                                var labelY = ty * stepY
                                ctx.fillText(formatTick(labelY, stepY), plotLeft - 7, mapY(labelY))
                            }

                            if (!page.hasPlot)
                                return

                            var paths = page.plotPaths
                            var progress = Math.max(0.0, Math.min(1.0, page.plotProgress))
                            var tipX = 0
                            var tipY = 0
                            var hasTip = false

                            function traceCurve() {
                                ctx.beginPath()
                                if (paths.length > 1) {
                                    var limit = Math.max(1, Math.ceil(paths.length * progress))
                                    for (var p = 0; p < paths.length && p < limit; ++p) {
                                        var segment = paths[p]
                                        if (!segment || segment.length < 2)
                                            continue
                                        ctx.moveTo(mapX(segment[0][0]), mapY(segment[0][1]))
                                        for (var s = 1; s < segment.length; ++s) {
                                            ctx.lineTo(mapX(segment[s][0]), mapY(segment[s][1]))
                                            tipX = mapX(segment[s][0])
                                            tipY = mapY(segment[s][1])
                                            hasTip = true
                                        }
                                    }
                                } else if (paths.length === 1) {
                                    var path = paths[0]
                                    var count = Math.max(2, Math.ceil(path.length * progress))
                                    ctx.moveTo(mapX(path[0][0]), mapY(path[0][1]))
                                    for (var k = 1; k < count; ++k)
                                        ctx.lineTo(mapX(path[k][0]), mapY(path[k][1]))
                                    var last = path[count - 1]
                                    tipX = mapX(last[0])
                                    tipY = mapY(last[1])
                                    hasTip = true
                                }
                            }

                            ctx.lineJoin = "round"
                            ctx.lineCap = "round"

                            // 光晕层：让曲线在深墨底上更立体
                            ctx.strokeStyle = "rgba(79,195,169,0.24)"
                            ctx.lineWidth = 7
                            traceCurve()
                            ctx.stroke()

                            // 主线：青玉 → 鎏金渐变
                            var curveGradient = ctx.createLinearGradient(plotLeft, plotBottom,
                                                                         plotRight, plotTop)
                            curveGradient.addColorStop(0.0, "#4FC3A9")
                            curveGradient.addColorStop(0.55, "#8BE0C8")
                            curveGradient.addColorStop(1.0, "#E7BD79")
                            ctx.strokeStyle = curveGradient
                            ctx.lineWidth = 2.4
                            traceCurve()
                            ctx.stroke()

                            // 生长动画端点
                            if (hasTip && progress < 1.0) {
                                ctx.beginPath()
                                ctx.arc(tipX, tipY, 8, 0, Math.PI * 2)
                                ctx.fillStyle = "rgba(231,189,121,0.22)"
                                ctx.fill()
                                ctx.beginPath()
                                ctx.arc(tipX, tipY, 4, 0, Math.PI * 2)
                                ctx.fillStyle = "#E7BD79"
                                ctx.fill()
                                ctx.beginPath()
                                ctx.arc(tipX, tipY, 1.8, 0, Math.PI * 2)
                                ctx.fillStyle = "#FFF8E8"
                                ctx.fill()
                            }
                        }
                    }

                    // 空状态 / 表达式错误提示（放在画布中央，不挤压左侧面板与按钮）
                    Column {
                        anchors.centerIn: canvasArea
                        spacing: 6
                        visible: !page.hasPlot
                        width: Math.min(320, canvasArea.width - 60)

                        Canvas {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 64
                            height: 40

                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.lineWidth = 1
                                ctx.strokeStyle = "rgba(231,189,121,0.2)"
                                for (var i = 1; i < 4; ++i) {
                                    ctx.beginPath()
                                    ctx.moveTo(0, height * i / 4)
                                    ctx.lineTo(width, height * i / 4)
                                    ctx.stroke()
                                }
                                for (var j = 1; j < 5; ++j) {
                                    ctx.beginPath()
                                    ctx.moveTo(width * j / 5, 0)
                                    ctx.lineTo(width * j / 5, height)
                                    ctx.stroke()
                                }
                                ctx.strokeStyle = "rgba(231,189,121,0.46)"
                                ctx.beginPath()
                                ctx.moveTo(0, height / 2)
                                ctx.lineTo(width, height / 2)
                                ctx.stroke()
                                ctx.beginPath()
                                ctx.moveTo(width / 2, 0)
                                ctx.lineTo(width / 2, height)
                                ctx.stroke()

                                ctx.beginPath()
                                for (var k = 0; k <= 40; ++k) {
                                    var x = k / 40 * width
                                    var y = height * 0.52 - Math.sin(k / 40 * Math.PI * 2) * height * 0.28
                                    if (k === 0)
                                        ctx.moveTo(x, y)
                                    else
                                        ctx.lineTo(x, y)
                                }
                                ctx.strokeStyle = "#4FC3A9"
                                ctx.lineWidth = 2
                                ctx.lineJoin = "round"
                                ctx.lineCap = "round"
                                ctx.stroke()
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: page.plotError.length > 0 ? "无法绘制" : "等待绘制"
                            color: page.plotError.length > 0 ? "#F4A58E" : Theme.onHero
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: page.plotError.length > 0
                                  ? page.plotError
                                  : "在左侧输入表达式，或点选一个预设"
                            color: page.plotError.length > 0 ? "#F3C9B8" : Theme.onHeroFaint
                            font.family: Theme.fontFamily
                            font.pixelSize: page.plotError.length > 0
                                            ? Theme.fontCaption : Theme.fontMicro
                            wrapMode: Text.WordWrap
                            lineHeight: 1.25
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: page.plotError.length > 0
                            text: "修改左侧表达式后再点「绘制」"
                            color: Theme.onHeroFaint
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontMicro
                        }
                    }

                    // 固定视图徽标
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.leftMargin: 14
                        anchors.topMargin: 9
                        width: fixedBadgeRow.implicitWidth + 22
                        height: 26
                        radius: 13
                        color: Theme.withAlpha(Theme.ink, 0.62)
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.goldBright, 0.34)

                        Row {
                            id: fixedBadgeRow
                            anchors.centerIn: parent
                            spacing: 6

                            Item {
                                width: 5
                                height: 14

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 5
                                    height: 5
                                    radius: 2.5
                                    color: Theme.goldBright
                                }
                            }

                            Text {
                                text: "固定视图 · 自动适配"
                                color: Theme.goldBright
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.letterSpacing: 0.6
                            }
                        }
                    }

                    // 坐标范围图例：来自 plotBounds
                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.rightMargin: 14
                        anchors.topMargin: 10
                        visible: page.hasPlot
                        width: legendText.implicitWidth + 20
                        height: 24
                        radius: 12
                        color: Theme.withAlpha(Theme.ink, 0.6)
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.goldBright, 0.24)

                        Text {
                            id: legendText
                            anchors.centerIn: parent
                            text: "x ∈ [" + page.formatBound(page.plotBounds.xmin) + ", "
                                  + page.formatBound(page.plotBounds.xmax) + "]  ·  y ∈ ["
                                  + page.formatBound(page.plotBounds.ymin) + ", "
                                  + page.formatBound(page.plotBounds.ymax) + "]"
                            color: Theme.onHeroMuted
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }
                    }
                }
            }

            // ─────────────────────────────────────────────────────
            // 倒计时（希沃白板风）
            // ─────────────────────────────────────────────────────
            CountdownTab {
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 顶部模式切换：墨玉玻璃胶囊 + 鎏金选中块
    // ─────────────────────────────────────────────────────────────
    component ToolSegment: Item {
        id: control

        property int currentIndex: 0
        property var labels: ["计算器", "函数图像"]
        readonly property real segmentWidth: Math.max(0, (width - 8) / control.labels.length)
        signal selected(int index)

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "#0B211F" }
                GradientStop { position: 1.0; color: "#163A34" }
            }
            border.width: 1
            border.color: Theme.withAlpha(Theme.gold, 0.46)
        }

        // 顶部细金高光
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            anchors.topMargin: 1
            height: 1
            color: Theme.withAlpha(Theme.goldBright, 0.3)
        }

        Rectangle {
            id: activePill

            x: 4 + control.currentIndex * control.segmentWidth
            y: 4
            width: control.segmentWidth
            height: control.height - 8
            radius: height / 2
            gradient: Theme.goldGradient
            border.width: 1
            border.color: Theme.withAlpha(Theme.white, 0.42)

            Behavior on x {
                NumberAnimation {
                    duration: Theme.durationNormal
                    easing.type: Easing.OutCubic
                }
            }
        }

        Row {
            x: 4
            width: Math.max(0, control.width - 8)
            height: control.height

            Repeater {
                model: control.labels

                delegate: Item {
                    id: tabRoot

                    property bool hovered: false
                    property bool down: false
                    readonly property bool active: control.currentIndex === index

                    width: control.segmentWidth
                    height: control.height
                    scale: down ? 0.95 : (hovered ? 1.015 : 1.0)

                    Behavior on scale {
                        NumberAnimation {
                            duration: Theme.durationFast
                            easing.type: Easing.OutCubic
                        }
                    }

                    Row {
                        anchors.centerIn: parent
                        spacing: 6

                        Item {
                            width: 5
                            height: 20
                            opacity: tabRoot.active ? 1 : 0

                            Rectangle {
                                anchors.centerIn: parent
                                width: 5
                                height: 5
                                radius: 2.5
                                color: Theme.ink
                            }

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: Theme.durationFast
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }

                        Text {
                            text: modelData
                            color: tabRoot.active
                                   ? Theme.ink
                                   : (tabRoot.hovered ? Theme.onHero : Theme.onHeroMuted)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.weight: tabRoot.active ? Font.Bold : Font.Normal
                            font.letterSpacing: 0.6

                            Behavior on color {
                                ColorAnimation {
                                    duration: Theme.durationFast
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: tabRoot.hovered = true
                        onExited: tabRoot.hovered = false
                        onPressedChanged: tabRoot.down = pressed
                        onClicked: {
                            if (!tabRoot.active)
                                control.selected(index)
                        }
                    }
                }
            }
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 计算器按键：暖白纸键 / 鎏金运算符 / 朱砂 AC / 青玉等号
    // 键帽为完整圆角块，不叠加任何底边线或阴影条。
    // ─────────────────────────────────────────────────────────────
    component CalcKey: Item {
        id: key

        property string label: ""
        // digit / op / clear / equals / back
        property string kind: "digit"
        property bool compact: false
        signal triggered()

        readonly property bool opKey: kind === "op"
        readonly property bool clearKey: kind === "clear"
        readonly property bool equalsKey: kind === "equals"
        readonly property bool backKey: kind === "back"

        implicitWidth: 88
        implicitHeight: 48
        scale: mouse.pressed ? 0.94 : (mouse.containsMouse ? 1.02 : 1.0)

        Behavior on scale {
            NumberAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        transform: Translate {
            y: mouse.pressed ? 1 : 0

            Behavior on y {
                NumberAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: key.compact ? 12 : 15
            color: {
                if (key.equalsKey)
                    return mouse.containsMouse ? "#2F917C" : Theme.primary
                if (key.clearKey)
                    return mouse.containsMouse ? "#F8E2DA" : Theme.cinnabarSoft
                if (key.opKey)
                    return mouse.containsMouse ? "#F3E6CD" : Theme.goldSoft
                if (key.backKey)
                    return mouse.containsMouse ? "#F3E6CD" : "#FBF6EC"
                if (key.compact)
                    return mouse.containsMouse ? "#FFF6E8" : "#FBF6EC"
                return mouse.containsMouse ? "#FFF6E8" : "#FFFFFF"
            }
            border.width: 1
            border.color: {
                if (key.equalsKey)
                    return mouse.containsMouse ? Theme.goldBright : Theme.withAlpha(Theme.gold, 0.7)
                if (key.clearKey)
                    return mouse.containsMouse ? Theme.cinnabar : Theme.withAlpha(Theme.cinnabar, 0.32)
                if (key.opKey)
                    return mouse.containsMouse ? Theme.gold : Theme.withAlpha(Theme.gold, 0.42)
                if (key.backKey)
                    return mouse.containsMouse ? Theme.gold : Theme.withAlpha(Theme.gold, 0.32)
                if (key.compact)
                    return mouse.containsMouse ? Theme.gold : Theme.withAlpha(Theme.gold, 0.24)
                return mouse.containsMouse ? Theme.gold : Theme.border
            }

            Behavior on color {
                ColorAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }

            Behavior on border.color {
                ColorAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }

            // 键帽顶部柔光，增加纸键的微微隆起感（不是底边线）
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: key.compact ? 11 : 14
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop {
                        position: 0.0
                        color: key.equalsKey ? "#45FFFFFF" : "#55FFFFFF"
                    }
                    GradientStop { position: 0.48; color: "#00FFFFFF" }
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: key.compact ? 12 : 15
            color: Theme.black
            opacity: mouse.pressed ? 0.07 : 0.0
            visible: opacity > 0.001

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: key.label
            color: key.equalsKey
                   ? Theme.white
                   : (key.clearKey
                      ? Theme.cinnabar
                      : ((key.opKey || key.backKey || key.compact)
                         ? Theme.primary : Theme.textPrimary))
            font.family: Theme.fontFamily
            font.pixelSize: key.compact
                            ? 14
                            : (key.equalsKey ? 22
                               : (key.clearKey ? 16 : (key.backKey ? 18 : 20)))
            font.weight: (key.equalsKey || key.clearKey) ? Font.Bold : Font.DemiBold
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: key.triggered()
        }
    }

    // ─────────────────────────────────────────────────────────────
    // 操作按钮：主按钮青玉渐变、次按钮暖白纸卡
    // ─────────────────────────────────────────────────────────────
    component ToolAction: Item {
        id: button

        property string text: ""
        property bool primary: false
        signal clicked()

        implicitWidth: 150
        implicitHeight: 44
        width: 150
        height: 44
        enabled: true
        opacity: enabled ? 1.0 : 0.45
        scale: mouse.pressed && enabled
               ? 0.96
               : (mouse.containsMouse && enabled ? 1.02 : 1.0)

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Behavior on scale {
            NumberAnimation {
                duration: Theme.durationFast
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            id: actionBody

            anchors.fill: parent
            radius: height / 2
            color: button.primary
                   ? (mouse.containsMouse ? "#2F917C" : Theme.primary)
                   : (mouse.containsMouse ? Theme.goldSoft : "#FFFDF8")
            border.width: 1
            border.color: button.primary
                          ? (mouse.containsMouse ? Theme.goldBright
                                                 : Theme.withAlpha(Theme.gold, 0.55))
                          : (mouse.containsMouse ? Theme.gold : Theme.border)

            Behavior on color {
                ColorAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }

            Behavior on border.color {
                ColorAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Rectangle {
            anchors.fill: actionBody
            radius: actionBody.radius
            color: button.primary ? Theme.white : Theme.primarySoft
            opacity: mouse.containsMouse && button.enabled
                     ? (button.primary ? 0.12 : 0.55)
                     : 0.0

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.durationFast
                    easing.type: Easing.OutCubic
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: button.text
            color: button.primary ? Theme.white : Theme.primary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.weight: Font.DemiBold
            font.letterSpacing: 0.6
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
                if (button.enabled)
                    button.clicked()
            }
        }
    }
}
