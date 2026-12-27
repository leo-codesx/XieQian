import QtQuick
import QtQuick.Window

import ".."
import "genshin"
import "genshin/GenshinStyle.js" as GX

/*!
    祈愿演出 Overlay · V1.3.0（契约 6.2）。

    - 公开 API：opened / results / pullCount / quality / motionEnabled / fullTenPull /
      skippable / phase / open(items, options) / close() / skip() / closed() / againRequested(int)；
    - 时间轴由 FrameAnimation 驱动，用墙钟时间（Date.now）计算当前时刻，再交给纯函数
      applyAt(t) 推导全部视觉属性——关键揭示阶段不依赖 Behavior / Animation 的缓存 duration；
      结束或跳过即停表，不残留计时器、动画与可见粒子；
    - 三档质量：0 自动→高 / 1 高（满拖尾粒子 + 宽光柱 + 彩虹 + boom）/
      2 中（减量粒子 + 窄光柱 + boom）/ 3 低（无拖尾、无光柱、无 boom，仅颜色切换 + 卡片翻转）；
    - motionEnabled=false 或后端 motionEnabled=false（减少动效）：不播长动画，直接落最终结果态；
    - 单抽 3★/4★/5★、十连快速预览（默认）、十连完整逐抽（tenFull，逐张完整揭示 + 跳过）、
      捕获明光（GenshinRadianceOrb 插在蓄力与光柱之间，光柱 bright 提亮）；
    - 十连快速预览：流星只播一次，最高稀有度那张（明光 5★ 优先）完整揭示，其余 9 张以
      70ms stagger 进入 5×2 网格；全 3★ ≤ 3s、整体 ≤ 6s；
    - 跳过：右下「跳过」按钮 / Esc / Space，任意时刻（含明光阶段）一次跳到最终结果态；
    - 音效：5★ 在 boom 起点、4★/3★ 在翻牌起点调用 Window.window.playWin()（若存在）；
      playWin 内部已判断 soundEnabled，本组件不重复判断、同一段落只播一次。
*/
Item {
    id: root

    // ── 公开 API（契约 6.2）─────────────────────────────────────
    property bool opened: false
    property var results: []
    property int pullCount: 1
    property int quality: 0            // 0 自动 / 1 高 / 2 中 / 3 低
    property bool motionEnabled: true
    property bool fullTenPull: false
    property bool skippable: true
    property int phase: 0              // 0 idle,1 entrance,2 meteor,3 color,4 charge,5 radiance,6 pillar,7 boom,8 flip,9 settle,10 cards,11 done

    signal closed()
    signal againRequested(int count)

    visible: opened

    // ── 只读派生 / 调试 ────────────────────────────────────────
    readonly property int effectiveQuality: quality === 0 ? 1 : Math.max(1, Math.min(3, quality))
    readonly property int itemCount: results ? results.length : 0
    readonly property bool isTen: itemCount > 1
    readonly property int againCount: (pullCount === 10 || itemCount > 1) ? 10 : 1
    readonly property int heroIndex: plan ? plan.heroIndex : 0
    readonly property int maxRarity: plan ? plan.maxRarity : 3
    readonly property string phaseLabel: {
        var names = ["idle", "entrance", "meteor", "color", "charge", "radiance",
                     "pillar", "boom", "flip", "settle", "cards", "done"]
        return names[Math.max(0, Math.min(11, phase))]
    }
    readonly property bool animating: clockActive
    readonly property var summaryObj: GX.summarize(results)
    readonly property var heroItem: (results && results.length > heroIndex) ? results[heroIndex] : ({})
    readonly property bool heroRadiance: heroItem ? GX.isRadianceItem(heroItem) : false
    readonly property int heroRarity: heroItem ? GX.rarityOf(heroItem) : 3
    readonly property var heroInfo: GX.rarityInfo(heroRarity, heroRadiance)
    readonly property string tenStatsText: {
        var s = summaryObj
        if (!s)
            return ""
        var parts = []
        if (s.count5 > 0)
            parts.push("5★×" + s.count5)
        if (s.count4 > 0)
            parts.push("4★×" + s.count4)
        if (s.count3 > 0)
            parts.push("3★×" + s.count3)
        return parts.join(" · ")
    }
    readonly property var hostWindow: Window.window

    // ── 内部状态 ──────────────────────────────────────────────
    property var plan: null
    property int activeSegIndex: 0
    property real elapsed: 0
    property real startWall: 0
    property bool clockActive: false
    property bool instant: false
    property bool finalReached: false
    property bool winCuePlayed: false
    property int winCueSeg: -1

    // 过程视觉属性（全部由 applyAt 驱动，无 Behavior 缓存）
    property real rootOpacity: 0
    property real uiOpacity: 0
    property bool skipVisible: false
    property bool inGridStage: false

    property bool meteorVisible: false
    property real meteorOpacity: 0
    property real meteorProgress: 0
    property real meteorCoreScale: 1
    property real meteorGlow: 0
    property real meteorTime: 0
    property real meteorJitterX: 0
    property real meteorJitterY: 0
    property real meteorTrail: 1
    property int meteorSparks: 20
    property int meteorTrailSamples: 30
    property bool meteorRainbow: false
    property string meteorCoreColor: "#FFF3D8"
    property string meteorAccentColor: "#F5D79B"

    property bool pillarVisible: false
    property real pillarOpacity: 0
    property real pillarScaleX: 1
    property string pillarColor: "#F2C879"
    property string pillarAccent: "#FFE7B8"
    property bool pillarBright: false
    property bool pillarRainbow: true
    property bool pillarRadiance: false

    property bool boomVisible: false
    property real boomOpacity: 0
    property string boomTint: "#FFF6E6"
    property string boomGold: "#F2C879"

    property bool orbVisible: false
    property real orbOpacity: 0
    property real orbScale: 0.2
    property real orbRotation: 0

    property bool auraVisible: false
    property real auraOpacity: 0
    property real auraScale: 0.8
    property string auraColor: "#F2C879"
    property string auraAccent: "#FFE7B8"
    property bool auraRainbow: false
    property bool auraRadiance: false

    property bool cardVisible: false
    property real cardOpacity: 0
    property real cardFlip: 0
    property real cardFlash: 0
    property real cardScale: 1
    property var cardItem: ({})

    property bool gridVisible: false
    property real gridOpacity: 0
    property real gridTime: 0

    // ── 布局常量（1000×680 与 1200×800 均不裁切）────────────────
    readonly property real bottomMargin: Math.max(18, Math.round(height * 0.034))
    readonly property real buttonsY: height - bottomMargin - 48
    readonly property real bannerY: isTen ? (buttonsY - 44) : Math.min(buttonsY - 44, stageY + cardHeight / 2 + 26)
    readonly property real stageX: width * 0.5
    readonly property real stageY: Math.round(height * 0.455)
    readonly property real cardWidth: Math.round(GX.clamp(height * 0.42, 250, 320))
    readonly property real cardHeight: Math.round(cardWidth * 1.38)
    readonly property real auraSize: Math.round(Math.min(width, height) * 0.78)
    readonly property real orbSize: Math.round(Math.min(width, height) * 0.64)
    readonly property real pillarWidth: effectiveQuality === 2
                                          ? Math.min(230, Math.round(width * 0.24))
                                          : Math.min(460, Math.round(width * 0.46))
    readonly property real meteorW: Math.max(860, Math.round(width * 0.9))
    readonly property real meteorH: Math.max(560, Math.round(height * 0.86))
    readonly property real gridWidth: Math.round(Math.min(width - 96, 940))
    readonly property real gridRegionTop: 36
    readonly property real gridBottomLimit: bannerY - 12
    readonly property real gridHeight: Math.max(320, Math.min(540, gridBottomLimit - gridRegionTop))
    readonly property real gridY: Math.round(gridRegionTop + Math.max(0, (gridBottomLimit - gridRegionTop - gridHeight) / 2))
    readonly property real gridX: Math.round((width - gridWidth) / 2)

    // ── 帧时钟 ────────────────────────────────────────────────
    FrameAnimation {
        running: root.opened && root.clockActive
        onTriggered: root.tick()
    }

    // ── 键盘跳过：Esc / Space（任意时刻，含明光阶段）───────────
    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        enabled: root.opened && root.skippable && !root.finalReached
        onActivated: root.skip()
    }

    Shortcut {
        sequence: "Space"
        context: Qt.WindowShortcut
        enabled: root.opened && root.skippable && !root.finalReached
        onActivated: root.skip()
    }

    // ══════════════════════════════════════════════════════════
    // 公开方法
    // ══════════════════════════════════════════════════════════
    function open(items, options) {
        options = options || {}
        stopClock()

        var src = (items && items.length !== undefined) ? items : []
        var normalized = []
        for (var i = 0; i < src.length; ++i)
            normalized.push(GX.normalizeItem(src[i]))

        results = normalized
        pullCount = options.pullCount !== undefined ? Number(options.pullCount) : normalized.length
        if (isNaN(pullCount) || pullCount < 1)
            pullCount = normalized.length > 1 ? 10 : 1
        quality = options.quality !== undefined ? Number(options.quality) : 0
        if (isNaN(quality))
            quality = 0
        motionEnabled = options.motion !== undefined ? options.motion !== false : true
        fullTenPull = options.fullTenPull === true
        skippable = options.skippable !== undefined ? options.skippable !== false : true

        var useFull = fullTenPull && normalized.length > 1
        plan = buildPlan(normalized, useFull, effectiveQuality === 3)
        resetVisuals()
        elapsed = 0
        startWall = 0
        instant = normalized.length === 0 || !motionEnabled || reducedBySystem()

        // 先置 opened，再落第一帧状态，避免可见瞬间闪出旧画面
        opened = true
        if (instant) {
            applyFinalState()
            if (normalized.length > 0) {
                winCuePlayed = true
                playWinSound()
            }
            return
        }
        startWall = Date.now()
        clockActive = true
        applyAt(0)
    }

    function close() {
        if (!opened)
            return
        stopClock()
        opened = false
        phase = 0
        finalReached = false
        instant = false
        resetVisuals()
        closed()
    }

    // 任意时刻跳到最终结果态：停表、清理特效、显示卡片/网格与按钮
    function skip() {
        if (!opened || !skippable)
            return
        if (phase === 11 && finalReached)
            return
        stopClock()
        applyFinalState()
        if (itemCount > 0 && !winCuePlayed) {
            winCuePlayed = true
            playWinSound()
        }
        elapsed = plan ? plan.finalTime : elapsed
    }

    // 再祈愿：先安全复位（停表、清特效、隐藏、不播 closed），再通知页面发起新一轮 pull
    function again() {
        // 结果按钮在 finalReached 时即淡入，可能早于 phase 11 的最终收束帧；
        // 只要结果已落定就允许再次祈愿，避免「按钮已可见但点击无反应」。
        if (!opened || !finalReached)
            return
        var n = againCount
        stopClock()
        opened = false
        phase = 0
        finalReached = false
        instant = false
        resetVisuals()
        againRequested(n)
    }

    // ══════════════════════════════════════════════════════════
    // 时间轴引擎
    // ══════════════════════════════════════════════════════════
    function reducedBySystem() {
        return typeof backendBridge !== "undefined" && backendBridge
                && backendBridge.motionEnabled === false
    }

    function stopClock() {
        clockActive = false
        startWall = 0
    }

    function playWinSound() {
        var win = hostWindow
        if (win && typeof win.playWin === "function")
            win.playWin()
    }

    function tick() {
        if (!opened || !clockActive)
            return
        var p = plan
        if (!p) {
            clockActive = false
            return
        }
        var t = Date.now() - startWall
        if (t >= p.finalTime) {
            elapsed = p.finalTime
            applyAt(p.finalTime)
            clockActive = false
            return
        }
        elapsed = t
        applyAt(t)
    }

    /*!
        单抽 / 十连主角揭示的分段时长（毫秒）。
        mode:
          "single"   单抽：5★ 严格按契约 0–300/300–1300/1300–1550/1550–2100/2100–2700/2700–3000/3000–3600/3600–4200；
                     3★/4★ 跳过光柱与 boom、蓄力缩短（3★ 360ms / 4★ 650ms），整体 2.3–2.7s；
          "tenQuick" 十连快速预览：最高稀有度那张走完整揭示（5★ 同 single，4★/3★ 略压缩）；
                     全 3★ 压缩到约 1.84s 开始铺网格，保证十连 ≤3s；
          "tenFull"  十连完整逐抽：逐张复用单抽序列并整体压缩，5★ 仍保留光柱 / boom / 明光。
    */
    function singleDurations(rarity, radiance, mode, lowQuality) {
        var r = Number(rarity) || 3
        var rad = radiance === true
        var d = { entrance: 260, meteor: 680, color: 170, charge: 360, radiance: 0, pillar: 0, boom: 0, flip: 480, settle: 230, hold: 150 }
        if (mode === "tenQuick") {
            if (r >= 5) {
                d = { entrance: 300, meteor: 1000, color: 250, charge: 550, radiance: rad ? 700 : 0,
                      pillar: 600, boom: 300, flip: 600, settle: 0, hold: 0 }
            } else if (r === 4) {
                d = { entrance: 300, meteor: 800, color: 200, charge: 700, radiance: 0,
                      pillar: 0, boom: 0, flip: 600, settle: 0, hold: 0 }
            } else {
                // 全 3★ 十连：略微压缩入场 / 流星 / 蓄力，保证从 open 到 done ≤ 3s
                d = { entrance: 260, meteor: 640, color: 160, charge: 340, radiance: 0,
                      pillar: 0, boom: 0, flip: 440, settle: 0, hold: 0 }
            }
        } else if (mode === "tenFull") {
            if (r >= 5) {
                d = { entrance: 220, meteor: 560, color: 190, charge: 380, radiance: rad ? 480 : 0,
                      pillar: 420, boom: 200, flip: 420, settle: 260, hold: 80 }
            } else if (r === 4) {
                d = { entrance: 180, meteor: 440, color: 150, charge: 420, radiance: 0,
                      pillar: 0, boom: 0, flip: 360, settle: 170, hold: 60 }
            } else {
                d = { entrance: 170, meteor: 400, color: 130, charge: 220, radiance: 0,
                      pillar: 0, boom: 0, flip: 320, settle: 140, hold: 40 }
            }
        } else {
            if (r >= 5) {
                d = { entrance: 300, meteor: 1000, color: 250, charge: 550, radiance: rad ? 700 : 0,
                      pillar: 600, boom: 300, flip: 600, settle: 600, hold: 250 }
            } else if (r === 4) {
                d = { entrance: 260, meteor: 700, color: 180, charge: 650, radiance: 0,
                      pillar: 0, boom: 0, flip: 500, settle: 240, hold: 150 }
            } else {
                d = { entrance: 260, meteor: 680, color: 170, charge: 360, radiance: 0,
                      pillar: 0, boom: 0, flip: 480, settle: 230, hold: 150 }
            }
        }

        // 低档（仅颜色切换 + 卡片翻转）：没有光柱 / boom，直接跳过这两段等待
        if (lowQuality === true) {
            d.pillar = 0
            d.boom = 0
        }

        var t = 0
        d.tEntranceStart = 0
        d.tMeteorStart = d.entrance
        t = d.entrance + d.meteor
        d.tMeteorEnd = t
        d.tColorStart = t
        t += d.color
        d.tColorEnd = t
        d.tChargeStart = t
        t += d.charge
        d.tChargeEnd = t
        d.tRadianceStart = t
        t += d.radiance
        d.tRadianceEnd = t
        d.tPillarStart = t
        t += d.pillar
        d.tPillarEnd = t
        d.tBoomStart = t
        t += d.boom
        d.tBoomEnd = t
        d.tFlipStart = t
        t += d.flip
        d.tFlipEnd = t
        d.tSettleStart = t
        t += d.settle
        d.tSettleEnd = t
        d.cardsTime = t
        t += d.hold
        d.doneTime = t
        return d
    }

    /*!
        构建一次祈愿的完整时间轴：
        - single：一个揭示段落 + 大卡；
        - tenQuick：一个主角揭示段落（最高稀有度，明光优先）+ 网格；
        - tenFull：10 个压缩单抽段落（逐张揭示）+ 网格。
        heroIndex 取最高稀有度中的第一张；若十连里存在捕获明光 5★，则优先让它作为完整揭示主角，
        保证明光演出一定可见（否则第一名普通 5★ 可能抢走主角）。
    */
    function buildPlan(items, full, lowQuality) {
        var n = items.length
        var planObj = {
            mode: "single", items: items, segments: [], heroIndex: 0, maxRarity: 3, isTen: n > 1,
            gridStart: -1, gridStagger: 0, gridAppear: 0, gridFullTime: -1,
            cardsAt: 0, finalTime: 0, fadeIn: 230
        }
        if (n <= 0) {
            planObj.cardsAt = 0
            planObj.finalTime = 0
            planObj.fadeIn = 0
            return planObj
        }

        // 最高稀有度（同稀有取第一个；存在明光 5★ 时优先明光）
        var maxR = 3
        var i
        for (i = 0; i < n; ++i) {
            var r = GX.rarityOf(items[i])
            if (r > maxR)
                maxR = r
        }
        var hi = -1
        for (i = 0; i < n; ++i) {
            if (GX.rarityOf(items[i]) === maxR && GX.isRadianceItem(items[i])) {
                hi = i
                break
            }
        }
        if (hi < 0) {
            for (i = 0; i < n; ++i) {
                if (GX.rarityOf(items[i]) === maxR) {
                    hi = i
                    break
                }
            }
        }
        if (hi < 0)
            hi = 0
        planObj.heroIndex = hi
        planObj.maxRarity = maxR

        if (n === 1) {
            var it = items[0]
            var p0 = singleDurations(GX.rarityOf(it), GX.isRadianceItem(it), "single", lowQuality)
            planObj.mode = "single"
            planObj.segments = [{ index: 0, start: 0, end: p0.doneTime, p: p0 }]
            planObj.cardsAt = p0.cardsTime
            planObj.finalTime = p0.doneTime
            return planObj
        }

        if (full) {
            planObj.mode = "tenFull"
            var gap = 90
            var cursor = 0
            for (i = 0; i < n; ++i) {
                var pi = singleDurations(GX.rarityOf(items[i]), GX.isRadianceItem(items[i]), "tenFull", lowQuality)
                planObj.segments.push({ index: i, start: cursor, end: cursor + pi.doneTime, p: pi })
                cursor += pi.doneTime + gap
            }
            var lastSeg = planObj.segments[planObj.segments.length - 1]
            planObj.gridStart = lastSeg.end
            planObj.gridStagger = 40
            planObj.gridAppear = 160
            planObj.gridFullTime = planObj.gridStart + (n - 1) * planObj.gridStagger + planObj.gridAppear
            planObj.cardsAt = planObj.gridFullTime
            planObj.finalTime = planObj.gridFullTime + 120
            return planObj
        }

        // 十连快速预览
        planObj.mode = "tenQuick"
        var hero = items[hi]
        var hp = singleDurations(GX.rarityOf(hero), GX.isRadianceItem(hero), "tenQuick", lowQuality)
        planObj.segments = [{ index: hi, start: 0, end: hp.tFlipEnd, p: hp }]
        planObj.gridStart = hp.tFlipEnd
        planObj.gridStagger = 70
        planObj.gridAppear = 240
        planObj.gridFullTime = planObj.gridStart + (n - 1) * planObj.gridStagger + planObj.gridAppear
        planObj.cardsAt = planObj.gridFullTime
        planObj.finalTime = planObj.gridFullTime + 100
        return planObj
    }

    function phaseAt(sp, t) {
        if (t < sp.tMeteorStart)
            return 1
        if (t < sp.tColorStart)
            return 2
        if (t < sp.tChargeStart)
            return 3
        if (t < sp.tChargeEnd)
            return 4
        if (sp.radiance > 0 && t < sp.tRadianceEnd)
            return 5
        if (sp.pillar > 0 && t < sp.tPillarEnd)
            return 6
        if (sp.boom > 0 && t < sp.tBoomEnd)
            return 7
        if (t < sp.tFlipEnd)
            return 8
        if (t < sp.tSettleEnd)
            return 9
        if (t < sp.doneTime)
            return 10
        return 11
    }

    // 把全部过程视觉属性重置为"未开始"状态
    function resetVisuals() {
        rootOpacity = 0
        uiOpacity = 0
        skipVisible = false
        inGridStage = false
        activeSegIndex = 0
        winCuePlayed = false
        winCueSeg = -1

        meteorVisible = false
        meteorOpacity = 0
        meteorProgress = 0
        meteorCoreScale = 1
        meteorGlow = 0
        meteorTime = 0
        meteorJitterX = 0
        meteorJitterY = 0
        meteorTrail = 1
        meteorSparks = 20
        meteorTrailSamples = 30
        meteorRainbow = false
        meteorCoreColor = "#FFF3D8"
        meteorAccentColor = "#F5D79B"

        pillarVisible = false
        pillarOpacity = 0
        pillarScaleX = 1
        pillarColor = "#F2C879"
        pillarAccent = "#FFE7B8"
        pillarBright = false
        pillarRainbow = true
        pillarRadiance = false

        boomVisible = false
        boomOpacity = 0
        boomTint = "#FFF6E6"
        boomGold = "#F2C879"

        orbVisible = false
        orbOpacity = 0
        orbScale = 0.2
        orbRotation = 0

        auraVisible = false
        auraOpacity = 0
        auraScale = 0.8
        auraColor = "#F2C879"
        auraAccent = "#FFE7B8"
        auraRainbow = false
        auraRadiance = false

        cardVisible = false
        cardOpacity = 0
        cardFlip = 0
        cardFlash = 0
        cardScale = 1
        cardItem = ({})

        gridVisible = false
        gridOpacity = 0
        gridTime = 0
    }

    // 直接落最终结果态（跳过 / 减少动效 / 结果为空）
    function applyFinalState() {
        stopClock()
        var n = itemCount
        finalReached = true
        phase = 11
        rootOpacity = 1
        uiOpacity = 1
        skipVisible = false
        inGridStage = n > 1
        activeSegIndex = (plan && plan.segments.length > 0) ? plan.segments.length - 1 : 0

        // 过程特效全部清零，避免任何残留可见性
        meteorVisible = false
        meteorOpacity = 0
        meteorProgress = 1
        meteorGlow = 0
        meteorJitterX = 0
        meteorJitterY = 0
        pillarVisible = false
        pillarOpacity = 0
        boomVisible = false
        boomOpacity = 0
        orbVisible = false
        orbOpacity = 0
        orbScale = 0.2
        orbRotation = 0

        if (n > 1) {
            cardVisible = false
            cardOpacity = 0
            cardFlip = 1
            cardFlash = 0
            cardScale = 1
            auraVisible = false
            auraOpacity = 0
            gridVisible = true
            gridOpacity = 1
            gridTime = 9999
        } else if (n === 1) {
            var it = results[heroIndex] ? results[heroIndex] : results[0]
            var wasRadiance = GX.isRadianceItem(it)
            var info = GX.rarityInfo(GX.rarityOf(it), wasRadiance)
            var isFive = GX.rarityOf(it) >= 5
            var q = effectiveQuality
            cardItem = it
            cardVisible = true
            cardOpacity = 1
            cardFlip = 1
            cardFlash = 0
            cardScale = 1
            auraVisible = true
            auraOpacity = (isFive ? 0.92 : (GX.rarityOf(it) === 4 ? 0.70 : 0.52)) * (q === 3 ? 0.6 : 1) * 0.94
            auraScale = 0.97
            auraColor = info.base
            auraAccent = info.bright
            auraRainbow = q === 1 && isFive && !wasRadiance
            auraRadiance = wasRadiance && isFive
            gridVisible = false
            gridOpacity = 0
            gridTime = 0
        } else {
            // 空结果兜底：交给 TenGrid 的空状态文案
            cardVisible = false
            cardOpacity = 0
            auraVisible = false
            auraOpacity = 0
            gridVisible = true
            gridOpacity = 1
            gridTime = 9999
        }
    }

    /*!
        纯函数：给定时刻 t（毫秒）推导全部视觉属性。
        不读取任何动画当前值，因此跳过 / 时钟跳跃 / 低帧率都能落到确定状态。
    */
    function applyAt(t) {
        var p = plan
        if (!p)
            return
        var q = effectiveQuality
        var hq = q === 1
        var mq = q === 2
        var lq = q === 3
        var segs = p.segments
        if (!segs || segs.length === 0)
            return

        var inGrid = p.gridStart >= 0 && t >= p.gridStart
        var gridT = inGrid ? (t - p.gridStart) : 0

        // 定位当前揭示段落（间隔期间沿用上一段）
        var seg = segs[0]
        var segIdx = 0
        if (inGrid) {
            seg = segs[segs.length - 1]
            segIdx = segs.length - 1
        } else {
            for (var si = 0; si < segs.length; ++si) {
                if (t >= segs[si].start) {
                    seg = segs[si]
                    segIdx = si
                }
            }
        }
        var sp = seg.p
        var segT = GX.clamp(t - seg.start, 0, sp.doneTime)
        var item = p.items[seg.index] || GX.normalizeItem(null)
        var rarity = GX.rarityOf(item)
        var radiance = GX.isRadianceItem(item)
        var isFive = rarity >= 5
        var info = GX.rarityInfo(rarity, radiance)

        activeSegIndex = segIdx
        inGridStage = inGrid

        // ── 阶段状态机 ────────────────────────────────────────
        var ph
        if (inGrid) {
            ph = t < p.gridFullTime ? 9 : (t < p.finalTime ? 10 : 11)
        } else {
            ph = phaseAt(sp, segT)
            // 完整逐抽：段与段之间的 90ms 间隔保持 cards 态，不提前进入 done
            if (segIdx < segs.length - 1 && t >= seg.start + sp.doneTime)
                ph = 10
        }
        phase = ph
        finalReached = t >= p.cardsAt

        // ── 入场淡入 ──────────────────────────────────────────
        var fade = p.fadeIn > 0 ? GX.clamp(t / p.fadeIn, 0, 1) : 1
        rootOpacity = inGrid ? 1 : fade

        // ── 十连网格 ──────────────────────────────────────────
        gridVisible = inGrid
        if (inGrid) {
            gridTime = Math.min(gridT, p.gridFullTime - p.gridStart)
            gridOpacity = GX.clamp(gridT / 160, 0, 1)
        } else {
            gridTime = 0
            gridOpacity = 0
        }

        // ── 大卡翻转 / 收束 ───────────────────────────────────
        var flipDur = Math.max(1, sp.tFlipEnd - sp.tFlipStart)
        var rawFlip = GX.clamp((segT - sp.tFlipStart) / flipDur, 0, 1)
        var cardVis = false
        var cardOp = 0
        var cardFlipV = 0
        var cardFlashV = 0
        var cardScaleV = 1
        if (inGrid) {
            // 进入网格阶段：大卡在 130ms 内交叉淡出，把位置让给 5×2 网格
            var fadeK = GX.clamp(gridT / 130, 0, 1)
            cardVis = gridT < 130
            cardOp = 1 - fadeK
            cardFlipV = 1
            cardFlashV = 0
            cardScaleV = 1 - 0.05 * fadeK
        } else if (segT >= sp.tFlipStart) {
            cardVis = true
            cardOp = GX.clamp((segT - sp.tFlipStart) / 140, 0, 1)
            cardFlipV = GX.easeInOutCubic(rawFlip)
            cardFlashV = GX.clamp(1 - Math.abs(rawFlip - 0.5) * 7, 0, 1) * (hq ? 0.95 : (mq ? 0.78 : 0.45))
            var enterK = GX.easeOutCubic(GX.clamp((segT - sp.tFlipStart) / 240, 0, 1))
            cardScaleV = 0.93 + 0.07 * enterK + 0.035 * Math.sin(Math.PI * rawFlip)
            if (segT > sp.tFlipEnd && sp.settle > 0) {
                var settleRaw = GX.clamp((segT - sp.tFlipEnd) / sp.settle, 0, 1)
                cardScaleV = 1.0 + 0.018 * Math.sin(Math.PI * settleRaw)
            } else if (segT >= sp.tFlipEnd) {
                cardScaleV = 1.0
            }
        }
        cardVisible = cardVis
        cardOpacity = cardOp
        cardFlip = cardFlipV
        cardFlash = cardFlashV
        cardScale = cardScaleV
        cardItem = item

        // ── 揭示光晕 ──────────────────────────────────────────
        var auraBase = isFive ? 0.92 : (rarity === 4 ? 0.70 : 0.52)
        if (lq)
            auraBase *= 0.6
        var auraOp = 0
        var auraSc = 0.8
        var auraVis = false
        if (segT >= sp.tColorStart) {
            var riseDur = Math.max(1, Math.max(sp.tColorEnd, sp.tChargeEnd) - sp.tColorStart)
            var rise = GX.easeOutCubic(GX.clamp((segT - sp.tColorStart) / riseDur, 0, 1))
            auraOp = auraBase * rise
            auraSc = 0.72 + 0.34 * GX.easeOutCubic(GX.clamp((segT - sp.tColorStart) / Math.max(1, sp.tFlipEnd - sp.tColorStart), 0, 1))
            if (sp.settle > 0 && segT > sp.tFlipEnd) {
                var sRaw = GX.clamp((segT - sp.tFlipEnd) / sp.settle, 0, 1)
                auraSc = 1.06 - 0.09 * GX.easeOutCubic(sRaw)
                auraOp = auraBase * (1 - 0.06 * GX.easeOutCubic(sRaw))
            } else if (segT >= sp.tFlipEnd) {
                auraSc = 1.06
            }
            auraVis = auraOp > 0.002
        }
        if (inGrid) {
            var gFade = 1 - GX.clamp(gridT / 200, 0, 1)
            auraOp *= gFade
            auraVis = auraVis && gridT < 200
        }
        auraVisible = auraVis
        auraOpacity = auraOp
        auraScale = auraSc
        auraColor = info.base
        auraAccent = info.bright
        auraRainbow = hq && isFive && !radiance
        auraRadiance = radiance && isFive

        // ── 流星 / 核心 ───────────────────────────────────────
        var metEnd = sp.tFlipStart
        var metVis = false
        var metOp = 0
        var metProg = 0
        var metCore = 1
        var metGlow = 0
        var metJitX = 0
        var metJitY = 0
        var metCoreColor = "#FFF3D8"
        var metAccentColor = "#F5D79B"
        if (!inGrid && segT >= sp.tMeteorStart && segT < metEnd) {
            metVis = true
            metProg = GX.clamp((segT - sp.tMeteorStart) / Math.max(1, sp.meteor), 0, 1)
            metOp = GX.clamp((segT - sp.tMeteorStart) / 110, 0, 1)
            // 末段淡出（5★ 由 boom 遮住；3★/4★ 让位给翻牌）
            metOp *= GX.clamp((metEnd - segT) / 140, 0, 1)

            var colorP = GX.clamp((segT - sp.tColorStart) / Math.max(1, sp.tColorEnd - sp.tColorStart), 0, 1)
            if (segT < sp.tColorStart) {
                metCore = 0.82 + 0.18 * GX.easeOutCubic(metProg)
                metGlow = 0
            } else if (segT < sp.tChargeStart) {
                metCore = 1.0 + 0.10 * Math.sin(Math.PI * colorP)
                metGlow = 0.14 * colorP
            } else if (segT < sp.tRadianceStart) {
                var chP = GX.clamp((segT - sp.tChargeStart) / Math.max(1, sp.tChargeEnd - sp.tChargeStart), 0, 1)
                metCore = 1.0 + 0.25 * Math.sin(Math.PI * chP)     // 1.0→1.25→1.0 蓄力脉冲
                metGlow = 0.14 + 0.86 * Math.pow(chP, 1.35)
                metJitX = Math.sin(segT * 0.045) * 1.6 * chP
                metJitY = Math.cos(segT * 0.052) * 1.2 * chP
            } else if (sp.radiance > 0 && segT < sp.tRadianceEnd) {
                // 捕获明光：核心收缩 → 让位给粉金球 → 收缩回核心
                var rp = GX.clamp((segT - sp.tRadianceStart) / Math.max(1, sp.radiance), 0, 1)
                if (rp < 0.16) {
                    metCore = 1.0 - 0.6 * (rp / 0.16)
                    metOp *= 1 - 0.85 * (rp / 0.16)
                } else if (rp < 0.80) {
                    metCore = 0.4
                    metOp *= 0.15
                } else {
                    metCore = 0.4 + 0.6 * ((rp - 0.8) / 0.2)
                    metOp *= 0.15 + 0.85 * ((rp - 0.8) / 0.2)
                }
                metGlow = 0.5
                metJitX = Math.sin(segT * 0.05) * 1.2
            } else {
                metCore = 1.0 + 0.06 * Math.sin(segT * 0.02)
                metGlow = 1.0
            }

            // 颜色判定：飞行期暖白 → 判定阶段过渡到稀有度色（明光为粉金）
            var ck = segT < sp.tColorStart ? 0 : GX.easeOutCubic(colorP)
            metCoreColor = GX.mixHex("#FFF3D8", info.bright, ck)
            metAccentColor = GX.mixHex("#F5D79B", info.base, ck)
            if (radiance && segT >= sp.tRadianceStart) {
                metCoreColor = info.bright
                metAccentColor = "#F2C879"
            }
        }
        meteorVisible = metVis
        meteorOpacity = metOp
        meteorProgress = metProg
        meteorCoreScale = metCore
        meteorGlow = metGlow
        meteorJitterX = metJitX
        meteorJitterY = metJitY
        if (metVis) {
            meteorTime = segT
            meteorCoreColor = metCoreColor
            meteorAccentColor = metAccentColor
        }
        meteorTrail = hq ? 1.0 : (mq ? 0.72 : 0.0)
        meteorSparks = hq ? 20 : (mq ? 10 : 0)
        meteorTrailSamples = hq ? 30 : (mq ? 18 : 8)
        meteorRainbow = hq && isFive

        // ── 5★ 光柱（低档关闭；中档窄光柱）─────────────────────
        var pilOp = 0
        var pilSx = 1
        var pilVis = false
        if (sp.pillar > 0 && !lq) {
            if (!inGrid) {
                if (segT >= sp.tPillarStart && segT < sp.tPillarEnd) {
                    pilSx = 0.22 + 0.78 * GX.easeOutCubic(GX.clamp((segT - sp.tPillarStart) / 170, 0, 1))
                    pilOp = segT < sp.tPillarStart + 110
                            ? GX.easeOutCubic((segT - sp.tPillarStart) / 110)
                            : 1.0
                } else if (segT >= sp.tPillarEnd && segT < sp.tFlipEnd) {
                    pilOp = 1.0
                    pilSx = 1.0
                } else if (segT >= sp.tFlipEnd && sp.settle > 0 && segT < sp.tSettleEnd) {
                    var fs = GX.clamp((segT - sp.tFlipEnd) / sp.settle, 0, 1)
                    pilOp = 1.0 - GX.easeOutCubic(fs)
                    pilSx = 1.0 - 0.45 * GX.easeOutCubic(fs)
                }
            } else {
                // 十连进入网格阶段：光柱在 320ms 内收束淡出
                var gf = GX.clamp(gridT / 320, 0, 1)
                pilOp = 1.0 - GX.easeOutCubic(gf)
                pilSx = 1.0 - 0.45 * gf
            }
        }
        pilVis = pilOp > 0.002
        pillarVisible = pilVis
        pillarOpacity = pilOp
        pillarScaleX = pilSx
        pillarColor = info.base
        pillarAccent = info.bright
        pillarBright = radiance && isFive
        pillarRainbow = hq
        pillarRadiance = radiance && isFive

        // ── 5★ boom：单次全屏 flash（0→0.85 约 80ms，220ms 衰减；低档关闭）──
        var boomOp = 0
        if (sp.boom > 0 && !lq && !inGrid && segT >= sp.tBoomStart && segT < sp.tBoomEnd) {
            var since = segT - sp.tBoomStart
            if (since < 80)
                boomOp = 0.85 * GX.easeOutQuart(since / 80)
            else
                boomOp = 0.85 * (1 - GX.easeInCubic(GX.clamp((since - 80) / Math.max(1, sp.boom - 80), 0, 1)))
        }
        boomVisible = boomOp > 0.002
        boomOpacity = boomOp
        boomTint = (radiance && isFive) ? "#FFEFF4" : "#FFF6E6"
        boomGold = (radiance && isFive) ? "#F6C6D8" : "#F2C879"

        // ── 捕获明光：粉金「环 + 十字」球 0.2→1.2(OutBack) 旋转 → 收缩回核心 ──
        var orbVis = false
        var orbOp = 0
        var orbSc = 0.2
        var orbRot = 0
        if (sp.radiance > 0 && isFive && radiance && !inGrid
                && segT >= sp.tRadianceStart && segT < sp.tRadianceEnd) {
            var radP = GX.clamp((segT - sp.tRadianceStart) / Math.max(1, sp.radiance), 0, 1)
            var radK = radP
            orbOp = radK < 0.10 ? radK / 0.10 : (radK < 0.88 ? 1 : (1 - radK) / 0.12)
            if (radK < 0.16)
                orbSc = 0.2
            else if (radK < 0.72)
                orbSc = 0.2 + 1.0 * GX.easeOutBack((radK - 0.16) / 0.56)
            else
                orbSc = 1.2 - 1.0 * GX.easeInCubic((radK - 0.72) / 0.28)
            orbRot = 250 * GX.easeInOutCubic(radK)
            orbVis = orbOp > 0.002
        }
        orbVisible = orbVis
        orbOpacity = orbOp
        orbScale = orbSc
        orbRotation = orbRot

        // ── 音效：每段一次（5★ boom 起点 / 4★·3★ 翻牌起点），避免重复 ──
        if (segIdx !== winCueSeg) {
            winCueSeg = segIdx
            winCuePlayed = false
        }
        if (!winCuePlayed && itemCount > 0) {
            var cue = sp.boom > 0 ? sp.tBoomStart : sp.tFlipStart
            if (segT >= cue) {
                winCuePlayed = true
                playWinSound()
            }
        }

        // ── 底部 UI：结果条与按钮在结果完全落位后淡入 ──────────
        uiOpacity = finalReached ? GX.clamp((t - p.cardsAt) / 100, 0, 1) : 0
        skipVisible = root.skippable && !finalReached
    }

    // ══════════════════════════════════════════════════════════
    // 视觉层（z 从低到高：背景 → 拦截 → 光晕 → 光柱 → 流星 → 明光球 → 大卡 → boom → UI）
    // ══════════════════════════════════════════════════════════
    GenshinBackdrop {
        variant: "overlay"
        anchors.fill: parent
        z: 0
        centerX: root.stageX
        centerY: root.stageY
    }

    // 拦截点击：演出期间不让点击穿透到页面 / 侧栏 / 标题栏
    MouseArea {
        anchors.fill: parent
        z: 1
        acceptedButtons: Qt.AllButtons
        hoverEnabled: false
        onClicked: function(mouse) { mouse.accepted = true }
    }

    // 揭示光晕
    GenshinAura {
        x: Math.round(root.width / 2 - width / 2)
        y: Math.round(root.stageY - height / 2)
        width: root.auraSize
        height: root.auraSize
        z: 2
        visible: root.auraVisible
        opacity: root.auraOpacity
        scale: root.auraScale
        transformOrigin: Item.Center
        color: root.auraColor
        accent: root.auraAccent
        rainbow: root.auraRainbow
        radiance: root.auraRadiance
    }

    // 5★ 光柱（底部为原点做横向生长/收束；Canvas 不逐帧重绘）
    GenshinLightPillar {
        x: Math.round((root.width - width) / 2)
        y: 0
        width: root.pillarWidth
        height: root.height
        z: 3
        visible: root.pillarVisible
        opacity: root.pillarOpacity
        color: root.pillarColor
        accent: root.pillarAccent
        bright: root.pillarBright
        rainbow: root.pillarRainbow
        radiance: root.pillarRadiance

        transform: Scale {
            origin.x: root.pillarWidth / 2
            origin.y: root.height
            xScale: root.pillarScaleX
            yScale: 1.0
        }
    }

    // 流星：组件中心对准舞台中心（终点即舞台中心）
    GenshinMeteor {
        x: Math.round(root.stageX - width / 2)
        y: Math.round(root.stageY - height / 2)
        width: root.meteorW
        height: root.meteorH
        z: 4
        visible: root.meteorVisible
        alpha: root.meteorOpacity
        progress: root.meteorProgress
        coreScale: root.meteorCoreScale
        glow: root.meteorGlow
        trail: root.meteorTrail
        sparkCount: root.meteorSparks
        trailSamples: root.meteorTrailSamples
        rainbow: root.meteorRainbow
        coreColor: root.meteorCoreColor
        accentColor: root.meteorAccentColor
        time: root.meteorTime
        jitterX: root.meteorJitterX
        jitterY: root.meteorJitterY
    }

    // 捕获明光粉金球（旋转 / 缩放 / 淡入淡出由时间轴驱动，Canvas 不重绘）
    GenshinRadianceOrb {
        x: Math.round(root.width / 2 - width / 2)
        y: Math.round(root.stageY - height / 2)
        width: root.orbSize
        height: root.orbSize
        z: 5
        visible: root.orbVisible
        opacity: root.orbOpacity
        scale: root.orbScale
        rotation: root.orbRotation
        transformOrigin: Item.Center
    }

    // 单抽大卡（Y 轴翻转）
    GenshinRevealCard {
        x: Math.round((root.width - root.cardWidth) / 2)
        y: Math.round(root.stageY - root.cardHeight / 2)
        width: root.cardWidth
        height: root.cardHeight
        z: 6
        visible: root.cardVisible
        opacity: root.cardOpacity
        scale: root.cardScale
        flip: root.cardFlip
        flash: root.cardFlash
        item: root.cardItem
        transformOrigin: Item.Center
    }

    // 5★ 全屏 boom（单次）
    GenshinBoomFlash {
        anchors.fill: parent
        z: 7
        visible: root.boomVisible
        opacity: root.boomOpacity
        centerX: root.stageX
        centerY: root.stageY
        tint: root.boomTint
        gold: root.boomGold
    }

    // 十连网格（5×2，顺序严格等于 results）
    GenshinTenGrid {
        x: root.gridX
        y: root.gridY
        width: root.gridWidth
        height: root.gridHeight
        z: 8
        visible: root.gridVisible
        opacity: root.gridOpacity
        items: root.results
        topIndex: root.heroIndex
        gridTime: root.gridTime
        stagger: root.plan ? root.plan.gridStagger : 70
        appearDuration: root.plan ? root.plan.gridAppear : 240
    }

    // ── 顶部品牌 / 单抽结果小标 / 完整逐抽进度 ─────────────────
    Text {
        x: 30
        y: 26
        z: 9
        text: "撷 光 祈 愿"
        color: Theme.goldBright
        opacity: 0.72
        font.family: Theme.fontFamily
        font.pixelSize: 10
        font.weight: Font.DemiBold
        font.letterSpacing: 3.4
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 38
        z: 9
        visible: root.finalReached && !root.isTen && root.itemCount > 0
        opacity: root.uiOpacity
        text: "祈 愿 结 果"
        color: Theme.goldBright
        font.family: Theme.fontFamily
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 5
    }

    // 十连完整逐抽：当前逐抽进度
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 22
        z: 9
        width: fullHint.implicitWidth + 26
        height: 28
        radius: 14
        visible: root.opened && root.plan && root.plan.mode === "tenFull" && !root.finalReached
        color: Qt.rgba(0.02, 0.06, 0.08, 0.55)
        border.width: 1
        border.color: Qt.rgba(0.95, 0.82, 0.55, 0.28)

        Text {
            id: fullHint
            anchors.centerIn: parent
            text: "逐抽揭示 · 第 " + Math.min(root.itemCount, root.activeSegIndex + 1) + " / " + root.itemCount + " 抽"
            color: Theme.onHero
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.weight: Font.DemiBold
            font.letterSpacing: 0.8
        }
    }

    // ── 结果摘要条（最高稀有度 / 名称 / UP / 明光 / 十连统计）──
    Rectangle {
        id: resultBanner

        x: Math.round((root.width - width) / 2)
        y: root.bannerY
        z: 9
        width: bannerRow.implicitWidth + 30
        height: 34
        radius: 17
        visible: root.finalReached && root.itemCount > 0
        opacity: root.uiOpacity
        color: Qt.rgba(0.02, 0.06, 0.08, 0.62)
        border.width: 1
        border.color: Qt.rgba(0.95, 0.82, 0.55, 0.34)

        Row {
            id: bannerRow
            anchors.centerIn: parent
            spacing: 8

            // 稀有度 / 明光主标签
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: heroTag.implicitWidth + 14
                height: 21
                radius: 10.5
                color: GX.rgba(root.heroInfo.base, 0.26)
                border.width: 1
                border.color: GX.rgba(root.heroInfo.base, 0.72)

                Text {
                    id: heroTag
                    anchors.centerIn: parent
                    text: root.heroRadiance ? "捕获明光" : (root.heroRarity + "★")
                    color: root.heroInfo.bright
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.4
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.isTen
                      ? ("最高 " + root.maxRarity + "★ · " + (root.heroItem && root.heroItem.name ? root.heroItem.name : "签"))
                      : ((root.heroItem && root.heroItem.name) ? root.heroItem.name : "签")
                color: Theme.onHero
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.weight: Font.Bold
                font.letterSpacing: 0.6
            }

            // 十连统计
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.isTen
                text: root.isTen && root.summaryObj ? root.tenStatsText : ""
                color: Theme.onHeroMuted
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.Medium
                font.letterSpacing: 0.2
            }

            // UP 徽标
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.summaryObj && root.summaryObj.featured
                width: upTag.implicitWidth + 14
                height: 21
                radius: 10.5
                color: Qt.rgba(0.95, 0.82, 0.55, 0.20)
                border.width: 1
                border.color: Qt.rgba(0.95, 0.82, 0.55, 0.70)

                Text {
                    id: upTag
                    anchors.centerIn: parent
                    text: "限定 UP"
                    color: "#FFE7B8"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.4
                }
            }

            // 十连里"含捕获明光"但主角不是明光时补一个徽标
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.summaryObj && root.summaryObj.radiance && !root.heroRadiance
                width: radTag.implicitWidth + 14
                height: 21
                radius: 10.5
                color: GX.rgba("#F6C6D8", 0.22)
                border.width: 1
                border.color: GX.rgba("#F6C6D8", 0.72)

                Text {
                    id: radTag
                    anchors.centerIn: parent
                    text: "含捕获明光"
                    color: "#FFE3EC"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.4
                }
            }
        }
    }

    // ── 底部操作按钮：收下 / 再祈愿 ─────────────────────────────
    Row {
        id: actionRow

        anchors.horizontalCenter: parent.horizontalCenter
        y: root.buttonsY
        z: 10
        spacing: 14
        visible: root.finalReached
        opacity: root.uiOpacity

        GenshinWishButton {
            width: 160
            height: 48
            variant: "ghost"
            iconText: "✓"
            text: "收下"
            interactive: root.finalReached
            onClicked: root.close()
        }

        GenshinWishButton {
            width: 178
            height: 48
            variant: "gold"
            iconText: "✦"
            text: root.againCount === 10 ? "再祈愿十次" : "再祈愿一次"
            interactive: root.finalReached
            onClicked: root.again()
        }
    }

    // ── 跳过（右下；Esc / 空格 同效）─────────────────────────────
    Row {
        anchors.right: parent.right
        anchors.rightMargin: 24
        y: root.buttonsY + 6
        z: 11
        spacing: 8
        visible: root.skipVisible

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "Esc / 空格"
            color: Theme.onHeroFaint
            font.family: Theme.fontFamily
            font.pixelSize: 10
            font.letterSpacing: 0.6
        }

        Rectangle {
            id: skipPill

            width: 80
            height: 36
            radius: 18
            color: skipMouse.containsMouse ? Qt.rgba(0.16, 0.22, 0.24, 0.88) : Qt.rgba(0.02, 0.06, 0.08, 0.60)
            border.width: 1
            border.color: skipMouse.containsMouse
                          ? Qt.rgba(0.95, 0.82, 0.55, 0.72)
                          : Qt.rgba(0.95, 0.82, 0.55, 0.36)

            Text {
                anchors.centerIn: parent
                text: "跳过 ›"
                color: Theme.onHero
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.letterSpacing: 0.8
            }

            MouseArea {
                id: skipMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.skip()
            }
        }
    }
}
