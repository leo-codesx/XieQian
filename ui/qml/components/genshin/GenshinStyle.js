.pragma library

/*!
    祈愿演出 · 共用视觉工具（V1.3.0）。
    - 稀有度配色严格对齐契约：3★ 蓝 / 4★ 紫 / 5★ 金 / 捕获明光粉金；
    - 时间轴与 Canvas 共用纯函数：clamp / 缓动 / 颜色混合 / 名称拆分；
    - 本文件不访问 Theme / backendBridge，便于离屏测试与复用。
*/

// ── 数学与缓动 ────────────────────────────────────────────────
function clamp(v, lo, hi) {
    if (v < lo)
        return lo
    if (v > hi)
        return hi
    return v
}

function easeOutCubic(p) {
    var x = clamp(p, 0, 1)
    return 1 - Math.pow(1 - x, 3)
}

function easeInCubic(p) {
    var x = clamp(p, 0, 1)
    return x * x * x
}

function easeInOutCubic(p) {
    var x = clamp(p, 0, 1)
    return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2
}

function easeOutQuart(p) {
    var x = clamp(p, 0, 1)
    return 1 - Math.pow(1 - x, 4)
}

function easeOutBack(p) {
    var x = clamp(p, 0, 1)
    var c1 = 1.70158
    var c3 = c1 + 1
    return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2)
}

// 确定性伪随机：同一 index 永远得到同一 [0,1) 值（星点/火花位置稳定）
function hash(n) {
    var x = Math.sin(n * 12.9898 + 78.233) * 43758.5453
    return x - Math.floor(x)
}

// ── 颜色工具（Canvas 用 hex / rgba 字符串）──────────────────────
function hexToRgb(hex) {
    var h = String(hex || "#FFFFFF").replace("#", "")
    if (h.length === 3)
        h = h.charAt(0) + h.charAt(0) + h.charAt(1) + h.charAt(1) + h.charAt(2) + h.charAt(2)
    var num = parseInt(h.substring(0, 6), 16)
    if (isNaN(num))
        num = 0xFFFFFF
    return { r: (num >> 16) & 255, g: (num >> 8) & 255, b: num & 255 }
}

function rgba(hex, alpha) {
    var c = hexToRgb(hex)
    var a = clamp(alpha, 0, 1)
    return "rgba(" + c.r + "," + c.g + "," + c.b + "," + a.toFixed(3) + ")"
}

function rgbToHex(r, g, b) {
    function two(v) {
        var s = Math.round(clamp(v, 0, 255)).toString(16)
        return s.length < 2 ? "0" + s : s
    }
    return "#" + two(r) + two(g) + two(b)
}

function mixHex(a, b, t) {
    var ca = hexToRgb(a)
    var cb = hexToRgb(b)
    var k = clamp(t, 0, 1)
    return rgbToHex(ca.r + (cb.r - ca.r) * k,
                    ca.g + (cb.g - ca.g) * k,
                    ca.b + (cb.b - ca.b) * k)
}

function lighten(hex, amount) {
    return mixHex(hex, "#FFFFFF", amount)
}

// ── 稀有度配色 ────────────────────────────────────────────────
function rarityInfo(rarity, radiance) {
    var r = Number(rarity)
    if (r >= 5 && r < 6) {
        if (radiance === true) {
            return {
                rarity: 5,
                radiance: true,
                key: "radiance",
                label: "捕获明光",
                base: "#F6C6D8",
                deep: "#E7A3C0",
                bright: "#FFE8F0",
                glow: "#F6C6D8",
                accent: "#F2C879",
                paperTop: "#FFFCF7",
                paperBottom: "#F9E2E4",
                paperDeep: "#F5D4D8",
                ink: "#4E2436",
                star: "#E39BBA",
                borderA: "#F6C6D8",
                borderB: "#EFC183",
                sealTop: "#F6C6D8",
                sealBottom: "#E7A3C0",
                sealInk: "#5A2A3A",
                pillTop: "#F8C9DA",
                pillBottom: "#F0C27A",
                pillInk: "#5A2A3A"
            }
        }
        return {
            rarity: 5,
            radiance: false,
            key: "five",
            label: "五星签",
            base: "#F2C879",
            deep: "#C08F4B",
            bright: "#FFE7B8",
            glow: "#F2C879",
            accent: "#D9A441",
            paperTop: "#FFFCF2",
            paperBottom: "#F6E5BF",
            paperDeep: "#EFD6A2",
            ink: "#4A3316",
            star: "#D9A441",
            borderA: "#FFE2AC",
            borderB: "#BB883F",
            sealTop: "#C95743",
            sealBottom: "#9C3A2B",
            sealInk: "#FFF4E2",
            pillTop: "#E9C27E",
            pillBottom: "#BE8C3F",
            pillInk: "#33240F"
        }
    }
    if (r >= 4 && r < 5) {
        return {
            rarity: 4,
            radiance: false,
            key: "four",
            label: "四星签",
            base: "#B58BE0",
            deep: "#7C4FB8",
            bright: "#DCC4F5",
            glow: "#B58BE0",
            accent: "#9A6FD0",
            paperTop: "#FCF9FF",
            paperBottom: "#EADFF9",
            paperDeep: "#DFCDF4",
            ink: "#3A2860",
            star: "#9A6FD0",
            borderA: "#D8BCF6",
            borderB: "#8456BF",
            sealTop: "#C95743",
            sealBottom: "#9C3A2B",
            sealInk: "#FFF4E2",
            pillTop: "#C9A9EC",
            pillBottom: "#9A6FD0",
            pillInk: "#2C1C4C"
        }
    }
    return {
        rarity: 3,
        radiance: false,
        key: "three",
        label: "三星签",
        base: "#6FA8DC",
        deep: "#3F6FA8",
        bright: "#A9D2F4",
        glow: "#6FA8DC",
        accent: "#5C93CC",
        paperTop: "#F5FAFF",
        paperBottom: "#DFECFA",
        paperDeep: "#CFE1F5",
        ink: "#213D5C",
        star: "#5C93CC",
        borderA: "#A6CFF2",
        borderB: "#4A7CB5",
        sealTop: "#C95743",
        sealBottom: "#9C3A2B",
        sealInk: "#FFF4E2",
        pillTop: "#8FBFEB",
        pillBottom: "#5C93CC",
        pillInk: "#122C44"
    }
}

function rarityOf(item) {
    if (!item)
        return 3
    var r = Number(item.rarity)
    if (isNaN(r) || r < 3)
        return 3
    if (r > 5)
        return 5
    return Math.round(r)
}

function isRadianceItem(item) {
    return !!(item && item.isCapturingRadiance === true)
}

function isFeaturedItem(item) {
    return !!(item && item.isFeatured === true)
}

// 结果/记录元素容错归一化：字段缺失时给出安全默认值
function normalizeItem(raw) {
    var name = "素笺·平安签"
    var r = 3
    var featured = false
    var radiance = false
    if (raw && typeof raw === "object") {
        if (raw.name !== undefined && raw.name !== null && String(raw.name).length > 0)
            name = String(raw.name)
        r = rarityOf(raw)
        featured = raw.isFeatured === true
        radiance = raw.isCapturingRadiance === true
    }
    return {
        name: name,
        rarity: r,
        isFeatured: featured,
        isCapturingRadiance: radiance
    }
}

function normalizeHistory(raw) {
    var item = normalizeItem(raw)
    item.time = (raw && raw.time !== undefined && raw.time !== null) ? String(raw.time) : ""
    return item
}

// 名称拆分："鎏金·上上签" → prefix "鎏金" / main "上上签"；无间隔号时整名为主名
function splitName(name) {
    var text = String(name || "")
    var idx = text.indexOf("·")
    if (idx > 0 && idx < text.length - 1) {
        return {
            prefix: text.substring(0, idx),
            main: text.substring(idx + 1),
            hasPrefix: true
        }
    }
    return { prefix: "", main: text, hasPrefix: false }
}

function spaced(text, gap) {
    var t = String(text || "")
    if (t.length <= 1)
        return t
    var out = ""
    var spacer = gap === undefined ? " " : gap
    for (var i = 0; i < t.length; ++i) {
        if (i > 0)
            out += spacer
        out += t.charAt(i)
    }
    return out
}

// "yyyy-MM-dd HH:mm:ss" → "MM-dd HH:mm"（记录列表紧凑展示）
function shortTime(time) {
    var t = String(time || "")
    if (t.length >= 16)
        return t.substring(5, 16)
    return t
}

// 记录里展示用的时间：优先完整，无则占位
function recordTime(time) {
    var t = String(time || "")
    return t.length > 0 ? t : "刚刚"
}

// 根据祈愿结果统计十连摘要
function summarize(items) {
    var count5 = 0
    var count4 = 0
    var count3 = 0
    var featured = false
    var radiance = false
    var topIndex = 0
    var maxRarity = 3
    if (!items || items.length === undefined)
        return { count5: 0, count4: 0, count3: 0, featured: false, radiance: false, topIndex: 0, maxRarity: 3 }
    for (var i = 0; i < items.length; ++i) {
        var r = rarityOf(items[i])
        if (r >= 5)
            count5++
        else if (r === 4)
            count4++
        else
            count3++
        if (r > maxRarity) {
            maxRarity = r
        }
        if (isFeaturedItem(items[i]))
            featured = true
        if (isRadianceItem(items[i]))
            radiance = true
    }
    // 最高稀有度中的第一张（同稀有取第一个）
    for (var k = 0; k < items.length; ++k) {
        if (rarityOf(items[k]) === maxRarity) {
            topIndex = k
            break
        }
    }
    return {
        count5: count5,
        count4: count4,
        count3: count3,
        featured: featured,
        radiance: radiance,
        topIndex: topIndex,
        maxRarity: maxRarity
    }
}
