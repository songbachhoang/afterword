--[[--
Afterword UI kit: the drawing pieces every Afterword screen shares, in the style of television (tv).

Thin panels with a small title on the top border, a `>` prompt, chips with an inverted
cursor, a flowing line of notation, and a hint bar with an inverted badge. Sizes come from
the screen's DPI, so tap targets stay at least 9 mm on any device.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local RenderText = require("ui/rendertext")
local Screen = Device.screen

local Kit = {
    WHITE = Blitbuffer.COLOR_WHITE,
    BLACK = Blitbuffer.COLOR_BLACK,
    DIM = Blitbuffer.COLOR_GRAY_5,
    LIGHT = Blitbuffer.COLOR_GRAY_D,
    MID = Blitbuffer.COLOR_GRAY_B,
    DARK = Blitbuffer.COLOR_GRAY_9,
    MONO = "droid/DroidSansMono.ttf",
    SERIF = "freefont/FreeSerif.ttf",   -- has chess glyphs, card suits and dice faces
    CJK = "noto/NotoSansCJKsc-Regular.otf",
}

-- Font sizes are given in pixels; Font:getFace scales by DPI, so undo that.
function Kit.face(name, px)
    local ratio = Screen:scaleBySize(1000) / 1000
    return Font:getFace(name, math.max(6, math.floor(px / ratio + 0.5)))
end

function Kit.textWidth(f, text)
    -- The limit must be generous: sizeUtf8Text stops measuring at it, so a line wider than
    -- the screen would otherwise report as fitting.
    return RenderText:sizeUtf8Text(0, 100000, f, text, true, false).x
end

function Kit.lineHeight(f)
    return math.ceil((f.ftsize:getHeightAndAscender()))
end

function Kit.drawText(bb, x, top, f, text, color, maxw)
    local _, asc = f.ftsize:getHeightAndAscender()
    RenderText:renderUtf8Text(bb, x, top + math.floor(asc + 0.5), f, text, true, false, color or Kit.BLACK, maxw)
end

function Kit.drawCentered(bb, cx, cy, f, text, color)
    local w, h = Kit.textWidth(f, text), Kit.lineHeight(f)
    Kit.drawText(bb, cx - math.floor(w / 2), cy - math.floor(h / 2), f, text, color)
end

-- UTF-8 for one code point (LuaJIT has no utf8 library).
function Kit.utf8(cp)
    if cp < 0x80 then return string.char(cp) end
    if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40) end
    if cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
    end
    return string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40,
        0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

-- Sizes shared by every screen, derived from the screen size and DPI.
function Kit.metrics()
    local W, H = Screen:getWidth(), Screen:getHeight()
    local dpi = Screen:getDPI()
    local m = { W = W, H = H, dpi = dpi }
    m.mm = function(v) return math.floor(v * dpi / 25.4 + 0.5) end
    local short = math.min(W, H)
    m.short = short
    m.bw = math.max(1, math.floor(short / 600))
    m.margin = math.floor(short * 0.03)
    m.pad = math.floor(short * 0.012)
    m.f_title = Kit.face(Kit.MONO, math.max(m.mm(2.4), short * 0.024))
    m.f_body = Kit.face(Kit.MONO, math.max(m.mm(3.2), short * 0.034))
    m.f_small = Kit.face(Kit.MONO, math.max(m.mm(2.2), short * 0.022))
    m.title_h = Kit.lineHeight(m.f_title)
    m.body_h = Kit.lineHeight(m.f_body)
    m.small_h = Kit.lineHeight(m.f_small)
    m.tap = m.mm(9)          -- smallest comfortable tap target
    m.chip_h = m.tap
    return m
end

-- A bordered panel with its title cut into the top border, and an optional dim label on the right.
function Kit.paintPanel(bb, m, r, title, right)
    bb:paintBorder(r.x, r.y, r.w, r.h, m.bw, Kit.BLACK)
    local th = m.title_h
    local top = r.y - math.floor(th / 2)
    if title then
        local tw = Kit.textWidth(m.f_title, title)
        local tx = r.x + math.floor((r.w - tw) / 2)
        bb:paintRect(tx - m.pad, top, tw + 2 * m.pad, th, Kit.WHITE)
        Kit.drawText(bb, tx, top, m.f_title, title, Kit.BLACK)
    end
    if right then
        local tw = Kit.textWidth(m.f_title, right)
        local tx = r.x + r.w - tw - 3 * m.pad
        bb:paintRect(tx - m.pad, top, tw + 2 * m.pad, th, Kit.WHITE)
        Kit.drawText(bb, tx, top, m.f_title, right, Kit.DIM)
    end
end

-- The area inside a panel, below its title.
function Kit.inner(m, r)
    local top = r.y + math.floor(m.title_h / 2) + m.pad
    return Geom:new{ x = r.x + 2 * m.pad, y = top, w = r.w - 4 * m.pad, h = r.y + r.h - m.pad - top }
end

-- Lays items ({label = ...}) out as chips in rows inside a panel; returns the chips on the
-- cursor's page.
function Kit.layoutChips(m, r, items, cursor)
    return Kit.layoutChipsIn(m, Kit.inner(m, r), items, cursor)
end

-- The same, inside any area.
function Kit.layoutChipsIn(m, area, items, cursor)
    local x0, y0, x1, y1 = area.x, area.y, area.x + area.w, area.y + area.h
    local pages, page = {}, {}
    local x, y = x0, y0
    for i, item in ipairs(items) do
        local w = math.max(m.mm(14), Kit.textWidth(m.f_body, item.label) + 4 * m.pad)
        if x + w > x1 and x > x0 then x, y = x0, y + m.chip_h + m.pad end
        if y + m.chip_h > y1 and #page > 0 then
            table.insert(pages, page)
            page, x, y = {}, x0, y0
        end
        table.insert(page, { index = i, item = item, rect = Geom:new{ x = x, y = y, w = w, h = m.chip_h } })
        x = x + w + m.pad
    end
    if #page > 0 then table.insert(pages, page) end
    for _, pg in ipairs(pages) do
        for _, c in ipairs(pg) do
            if c.index == cursor then return pg end
        end
    end
    return pages[1] or {}
end

function Kit.paintChips(bb, m, chips, cursor)
    for _, c in ipairs(chips) do
        local cr = c.rect
        local on = c.index == cursor
        if on then
            bb:paintRect(cr.x, cr.y, cr.w, cr.h, Kit.BLACK)
        else
            bb:paintBorder(cr.x, cr.y, cr.w, cr.h, m.bw, Kit.BLACK)
        end
        local tw = Kit.textWidth(m.f_body, c.item.label)
        Kit.drawText(bb, cr.x + math.floor((cr.w - tw) / 2), cr.y + math.floor((cr.h - m.body_h) / 2),
            m.f_body, c.item.label, on and Kit.WHITE or Kit.BLACK)
    end
end

-- Tokens ({text, dim, inverted}) flowing like a paragraph, newest line at the bottom.
function Kit.paintFlow(bb, m, r, tokens, empty_text)
    local area = Kit.inner(m, r)
    if #tokens == 0 then
        if empty_text then Kit.drawText(bb, area.x, area.y, m.f_body, empty_text, Kit.DIM, area.w) end
        return
    end
    local space = Kit.textWidth(m.f_body, " ")
    local lines, line, lw = {}, {}, 0
    for _, t in ipairs(tokens) do
        local w = Kit.textWidth(m.f_body, t.text)
        if lw + w > area.w and #line > 0 then
            table.insert(lines, line)
            line, lw = {}, 0
        end
        table.insert(line, { t = t, x = lw, w = w })
        lw = lw + w + space
    end
    if #line > 0 then table.insert(lines, line) end
    local row_h = m.body_h + math.floor(m.pad / 2)
    local fit = math.max(1, math.floor(area.h / row_h))
    local y = area.y
    for li = math.max(1, #lines - fit + 1), #lines do
        for _, c in ipairs(lines[li]) do
            if c.t.inverted then
                bb:paintRect(area.x + c.x - math.floor(m.pad / 2), y, c.w + m.pad, m.body_h, Kit.BLACK)
                Kit.drawText(bb, area.x + c.x, y, m.f_body, c.t.text, Kit.WHITE)
            else
                Kit.drawText(bb, area.x + c.x, y, m.f_body, c.t.text, c.t.dim and Kit.DIM or Kit.BLACK)
            end
        end
        y = y + row_h
    end
end

-- Inverted badge on the left, tappable words on the right. Returns the tap zones.
function Kit.paintHint(bb, m, r, badge, items)
    local f, h = m.f_small, m.small_h
    local y = r.y + math.floor((r.h - h) / 2)
    if badge then
        local bw = Kit.textWidth(f, badge) + 2 * m.pad
        bb:paintRect(r.x, y - math.floor(m.pad / 2), bw, h + m.pad, Kit.BLACK)
        Kit.drawText(bb, r.x + m.pad, y, f, badge, Kit.WHITE)
    end
    local sep = "  •  "
    local sep_w = Kit.textWidth(f, sep)
    local total = 0
    for i, it in ipairs(items) do
        it.w = Kit.textWidth(f, it.text)
        total = total + it.w + ((i < #items) and sep_w or 0)
    end
    local x = r.x + r.w - total
    local zones = {}
    for i, it in ipairs(items) do
        Kit.drawText(bb, x, y, f, it.text, Kit.BLACK)
        -- Zones are wider and taller than the words, to reach 9 mm.
        table.insert(zones, { id = it.id, rect = Geom:new{ x = x - 2 * m.pad, y = r.y, w = it.w + 4 * m.pad, h = r.h } })
        x = x + it.w
        if i < #items then
            Kit.drawText(bb, x, y, f, sep, Kit.DIM)
            x = x + sep_w
        end
    end
    return zones
end

-- Text split into lines no wider than w; "\n" starts a new line. A word wider than w gets a
-- line of its own (drawText cuts it with maxw).
function Kit.wrap(f, text, w)
    local lines = {}
    for para in (text .. "\n"):gmatch("([^\n]*)\n") do
        local line = ""
        for word in para:gmatch("%S+") do
            local try = (line == "") and word or (line .. " " .. word)
            if line == "" or Kit.textWidth(f, try) <= w then
                line = try
            else
                table.insert(lines, line)
                line = word
            end
        end
        table.insert(lines, line)
    end
    return lines
end

-- A QR code for `text`, centred in a square of side `size` at (x, y), with the white margin
-- phone cameras need. Returns false if the text can't be encoded.
function Kit.paintQR(bb, x, y, size, text)
    local ok, _res, matrix, n = pcall(require("ffi/qrencode").qrcode, text)
    if not ok or not matrix then return false end
    local cell = math.floor(size / (n + 8))   -- four cells of margin on each side
    if cell < 1 then return false end
    local side = cell * (n + 8)
    local ox, oy = x + math.floor((size - side) / 2), y + math.floor((size - side) / 2)
    bb:paintRect(ox, oy, side, side, Kit.WHITE)
    for r = 1, n do
        for c = 1, n do
            if matrix[(r - 1) * n + c] >= 0 then   -- as in KOReader's QRWidget: negative is white
                bb:paintRect(ox + (c + 3) * cell, oy + (r + 3) * cell, cell, cell, Kit.BLACK)
            end
        end
    end
    return true
end

-- Lowercase and strip accents, so "cafe" finds "Café" and people can type without
-- accents on the on-screen keyboard.
local FOLD = {}
for base, letters in pairs({
    a = "àáâãäåÀÁÂÃÄÅ", c = "çÇ", e = "èéêëÈÉÊË", i = "ìíîïÌÍÎÏ", n = "ñÑ",
    o = "òóôõöøÒÓÔÕÖØ", u = "ùúûüÙÚÛÜ", y = "ýÿÝ",
}) do
    for ch in letters:gmatch("[%z\1-\127\194-\244][\128-\191]*") do FOLD[ch] = base end
end
function Kit.fold(s)
    return (s:gsub("[\194-\244][\128-\191]*", FOLD):lower())
end

-- Fuzzy subsequence score, as in tv: higher is better, nil when q doesn't match s.
function Kit.fuzzy(q, s)
    if q == "" then return 0 end
    local qi, score, last = 1, 0, -1
    for i = 1, #s do
        if qi <= #q and s:sub(i, i) == q:sub(qi, qi) then
            score = score + ((last == i - 1) and 3 or 1) + ((i == 1) and 2 or 0)
            last, qi = i, qi + 1
        end
    end
    if qi <= #q then return nil end
    return score * 10 - #s
end

return Kit
