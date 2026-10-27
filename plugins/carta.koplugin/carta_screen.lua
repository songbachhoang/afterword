--[[--
Carta chess screen, laid out like television (tv): thin panels with small titles,
a "> prompt" line, a results list with a cursor, and one quiet hint bar.

Everything is painted by hand in paintTo(). Each update tells the e-ink screen to
refresh only the rectangle that changed, and the computer thinks in short time
slices so taps are never blocked.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local RenderText = require("ui/rendertext")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")
local _ = require("gettext")
local Engine = require("carta_engine")
local Screen = Device.screen

Engine.now = function() return time.to_s(time.now()) end

local WHITE, BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
local LIGHT_SQ, DARK_SQ = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_GRAY_B
local LIGHT_LAST, DARK_LAST = Blitbuffer.COLOR_GRAY_D, Blitbuffer.COLOR_GRAY_9
local DIM = Blitbuffer.COLOR_GRAY_5

local LEVELS = {
    { id = "easy",   label = _("easy"),   depth = 2, movetime = 1000 },
    { id = "medium", label = _("medium"), depth = 5, movetime = 2000 },
    { id = "hard",   label = _("hard"),   movetime = 3000 },
    { id = "max",    label = _("max"),    movetime = 10000 },
}
local SLICE = time.ms(120)        -- longest stretch the engine runs before handing back to the UI
local FLASH_EVERY = 10            -- plies between full refreshes, to clear e-ink ghosting
local GLYPH = { K = 0x2654, Q = 0x2655, R = 0x2656, B = 0x2657, N = 0x2658, P = 0x2659 }
local PIECE_NAME = { K = _("king"), Q = _("queen"), R = _("rook"), B = _("bishop"), N = _("knight"), P = _("pawn") }

local SETTINGS_FILE = DataStorage:getSettingsDir() .. "/carta.lua"

-- Font sizes are given in pixels; Font:getFace scales by DPI, so undo that.
local function face(name, px)
    local ratio = Screen:scaleBySize(1000) / 1000
    return Font:getFace(name, math.max(6, math.floor(px / ratio + 0.5)))
end

local function textWidth(f, text)
    return RenderText:sizeUtf8Text(0, Screen:getWidth(), f, text, true, false).x
end

local function drawText(bb, x, top, f, text, color, maxw)
    local _, asc = f.ftsize:getHeightAndAscender()
    RenderText:renderUtf8Text(bb, x, top + math.floor(asc + 0.5), f, text, true, false, color or BLACK, maxw)
end

local function lineHeight(f)
    local h = f.ftsize:getHeightAndAscender()
    return math.ceil(h)
end

-- Fuzzy subsequence match, as in tv: "nf3" matches "Nf3", "oo" matches "O-O".
local function normalise(s) return (s:lower():gsub("[x%+#=%-]", "")) end
local function fuzzyScore(q, s)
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

local CartaScreen = InputContainer:extend{
    name = "carta_screen",
    covers_fullscreen = true,
}

function CartaScreen:init()
    self.settings = LuaSettings:open(SETTINGS_FILE)
    self.level = self.settings:readSetting("level") or 3
    self.human = self.settings:readSetting("human") or "w"   -- "w", "b" or "both"
    self.moves, self.sans = {}, {}
    self.mode = "history"     -- "history" | "piece" | "search"
    self.results, self.cursor = {}, 1
    self.plies_since_flash = 0
    self:layout()

    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
    }
    if Device:hasKeys() then
        self.key_events = {
            Close = { { Device.input.group.Back } },
            PageFwd = { { Device.input.group.PgFwd } },
            PageBack = { { Device.input.group.PgBack } },
        }
    end

    Engine.new_game()
    for _, uci in ipairs(self.settings:readSetting("moves") or {}) do
        local san = Engine.to_san(uci)
        if not Engine.play(uci) then break end
        table.insert(self.moves, uci)
        table.insert(self.sans, san)
    end
    self:updateStatus()
end

---------------------------------------------------------------------------
-- Layout: prompt panel, board panel, results panel, hint bar
---------------------------------------------------------------------------
function CartaScreen:layout()
    local W, H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    local dpi = Screen:getDPI()
    local mm = function(v) return math.floor(v * dpi / 25.4 + 0.5) end
    self.mm = mm
    local short = math.min(W, H)
    self.bw = math.max(1, math.floor(short / 600))           -- panel border
    self.margin = math.floor(short * 0.03)
    self.pad = math.floor(short * 0.012)

    self.f_title = face("droid/DroidSansMono.ttf", math.max(mm(2.4), short * 0.024))
    self.f_body = face("droid/DroidSansMono.ttf", math.max(mm(3.2), short * 0.034))
    self.f_small = face("droid/DroidSansMono.ttf", math.max(mm(2.2), short * 0.022))
    self.title_h = lineHeight(self.f_title)
    local body_h = lineHeight(self.f_body)
    self.body_h = body_h

    local m, pad = self.margin, self.pad
    local x, w = m, W - 2 * m
    -- Prompt panel (tap target, so at least 9 mm tall).
    local prompt_h = math.max(mm(9), body_h + 2 * pad + self.title_h / 2)
    self.prompt = Geom:new{ x = x, y = m, w = w, h = prompt_h }
    -- Hint bar along the bottom.
    local hint_h = math.max(mm(9), lineHeight(self.f_small) + 2 * pad)
    self.hint = Geom:new{ x = x, y = H - m - hint_h, w = w, h = hint_h }
    -- Results panel needs room for at least two rows of 9 mm chips.
    self.chip_h = mm(9)
    local results_min = 2 * self.chip_h + 3 * pad + self.title_h
    -- Board panel takes what is left, up to the full width.
    local top = self.prompt.y + self.prompt.h + pad
    local avail_h = self.hint.y - pad - results_min - pad - top
    local inner = math.min(w - 2 * pad, avail_h - 2 * pad - self.title_h / 2)
    self.sq = math.floor(inner / 8)
    local board_px = self.sq * 8
    local panel_w = board_px + 2 * pad
    local panel_h = board_px + 2 * pad + math.floor(self.title_h / 2)
    self.board_panel = Geom:new{ x = math.floor((W - panel_w) / 2), y = top, w = panel_w, h = panel_h }
    self.board = Geom:new{
        x = self.board_panel.x + pad,
        y = self.board_panel.y + math.floor(self.title_h / 2) + pad,
        w = board_px, h = board_px,
    }
    local ry = self.board_panel.y + panel_h + pad
    self.results_panel = Geom:new{ x = x, y = ry, w = w, h = self.hint.y - pad - ry }

    self.f_piece = face("freefont/FreeSerif.ttf", self.sq * 0.92)
    self.f_coord = face("droid/DroidSansMono.ttf", math.max(mm(1.8), self.sq * 0.16))
end

---------------------------------------------------------------------------
-- Game state helpers
---------------------------------------------------------------------------
function CartaScreen:humanToMove()
    return self.human == "both" or Engine.side_to_move() == self.human
end

function CartaScreen:flipped()
    return self.human == "b"
end

function CartaScreen:updateStatus()
    local st = Engine.status()
    self.game_over = st
    local stm = Engine.side_to_move()
    if st == "checkmate" then
        local winner = (stm == "w") and "b" or "w"
        if self.human == "both" then
            self.status = (winner == "w") and _("checkmate · white wins") or _("checkmate · black wins")
        else
            self.status = (winner == self.human) and _("checkmate · you win") or _("checkmate · carta wins")
        end
    elseif st then
        local names = { stalemate = _("stalemate"), repetition = _("draw by repetition"),
                        ["fifty-move"] = _("draw · fifty moves"), insufficient = _("draw · no mating material") }
        self.status = names[st] or st
    elseif self.thinking then
        self.status = _("thinking…")
    elseif self.human == "both" then
        self.status = (stm == "w") and _("white to move") or _("black to move")
    else
        self.status = Engine.in_check() and _("your move · check") or _("your move")
    end
end

function CartaScreen:save()
    self.settings:saveSetting("moves", self.moves)
    self.settings:saveSetting("level", self.level)
    self.settings:saveSetting("human", self.human)
    self.settings:flush()
end

-- Results for the selected piece, or for a search query.
function CartaScreen:movesFrom(sqname)
    local out = {}
    for _, uci in ipairs(Engine.legal_moves()) do
        if uci:sub(1, 2) == sqname then
            table.insert(out, { uci = uci, san = Engine.to_san(uci) })
        end
    end
    table.sort(out, function(a, b) return a.san < b.san end)
    return out
end

function CartaScreen:searchMoves(query)
    local q = normalise(query)
    local out = {}
    for _, uci in ipairs(Engine.legal_moves()) do
        local san = Engine.to_san(uci)
        local s1, s2 = fuzzyScore(q, normalise(san)), fuzzyScore(q, uci)
        local s = (s1 and s2) and math.max(s1, s2) or s1 or s2
        if s then table.insert(out, { uci = uci, san = san, score = s }) end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.san < b.san
    end)
    return out
end

---------------------------------------------------------------------------
-- Painting
---------------------------------------------------------------------------
function CartaScreen:paintPanel(bb, r, title, right)
    bb:paintBorder(r.x, r.y, r.w, r.h, self.bw, BLACK)
    local th = self.title_h
    if title then
        local tw = textWidth(self.f_title, title)
        local tx = r.x + math.floor((r.w - tw) / 2)
        bb:paintRect(tx - self.pad, r.y - math.floor(th / 2), tw + 2 * self.pad, th, WHITE)
        drawText(bb, tx, r.y - math.floor(th / 2), self.f_title, title, BLACK)
    end
    if right then
        local tw = textWidth(self.f_title, right)
        local tx = r.x + r.w - tw - 3 * self.pad
        bb:paintRect(tx - self.pad, r.y - math.floor(th / 2), tw + 2 * self.pad, th, WHITE)
        drawText(bb, tx, r.y - math.floor(th / 2), self.f_title, right, DIM)
    end
end

function CartaScreen:squareRect(name)
    local file = name:byte(1) - 97
    local rank = tonumber(name:sub(2, 2)) - 1
    local col, row = file, 7 - rank
    if self:flipped() then col, row = 7 - file, rank end
    return self.board.x + col * self.sq, self.board.y + row * self.sq
end

function CartaScreen:squareAt(px, py)
    local b = self.board
    if px < b.x or py < b.y or px >= b.x + b.w or py >= b.y + b.h then return nil end
    local col, row = math.floor((px - b.x) / self.sq), math.floor((py - b.y) / self.sq)
    local file, rank = col, 7 - row
    if self:flipped() then file, rank = 7 - col, row end
    return string.char(97 + file) .. tostring(rank + 1)
end

function CartaScreen:paintPiece(bb, x, y, letter)
    local up = letter:upper()
    local filled = RenderText:getGlyph(self.f_piece, GLYPH[up] + 6)
    if not filled or not filled.bb then return end
    local fw, fh = filled.bb:getWidth(), filled.bb:getHeight()
    -- One pen origin for both glyphs, so the outline sits exactly on the fill.
    local pen_x = x + math.floor((self.sq - fw) / 2) - filled.l
    local base = y + math.floor((self.sq - fh) / 2) + filled.t
    if letter == up then
        local outline = RenderText:getGlyph(self.f_piece, GLYPH[up])
        bb:colorblitFrom(filled.bb, pen_x + filled.l, base - filled.t, 0, 0, fw, fh, WHITE)
        bb:colorblitFrom(outline.bb, pen_x + outline.l, base - outline.t, 0, 0,
            outline.bb:getWidth(), outline.bb:getHeight(), BLACK)
    else
        bb:colorblitFrom(filled.bb, pen_x + filled.l, base - filled.t, 0, 0, fw, fh, BLACK)
    end
end

function CartaScreen:paintBoard(bb)
    local sq = self.sq
    local last = self.moves[#self.moves]
    local last_from, last_to = last and last:sub(1, 2), last and last:sub(3, 4)
    local targets = {}
    if self.mode == "piece" then
        for i, r in ipairs(self.results) do targets[r.uci:sub(3, 4)] = (i == self.cursor) and "cursor" or "target" end
    elseif self.mode == "search" and self.results[self.cursor] then
        -- Like tv's preview pane: show only the move under the cursor.
        targets[self.results[self.cursor].uci:sub(3, 4)] = "cursor"
    end
    local cursor_from = (self.mode ~= "history" and self.results[self.cursor]) and self.results[self.cursor].uci:sub(1, 2)
    local check_sq
    if Engine.in_check() then
        local k = (Engine.side_to_move() == "w") and "K" or "k"
        for f = 0, 7 do for r = 1, 8 do
            local n = string.char(97 + f) .. r
            if Engine.piece_at(n) == k then check_sq = n end
        end end
    end
    for f = 0, 7 do
        for r = 1, 8 do
            local name = string.char(97 + f) .. r
            local x, y = self:squareRect(name)
            local light = (f + r) % 2 == 0
            local color = light and LIGHT_SQ or DARK_SQ
            if name == last_from or name == last_to then color = light and LIGHT_LAST or DARK_LAST end
            bb:paintRect(x, y, sq, sq, color)
            local p = Engine.piece_at(name)
            if p then self:paintPiece(bb, x, y, p) end
            local cx, cy = x + math.floor(sq / 2), y + math.floor(sq / 2)
            if name == check_sq then
                bb:paintCircle(cx, cy, math.floor(sq * 0.47), BLACK, math.max(2, math.floor(sq * 0.07)))
            end
            local t = targets[name]
            if t then
                if p then
                    bb:paintCircle(cx, cy, math.floor(sq * 0.46), BLACK, math.max(2, math.floor(sq * 0.05)))
                else
                    bb:paintCircle(cx, cy, math.floor(sq * ((t == "cursor") and 0.2 or 0.13)), BLACK)
                end
                if t == "cursor" then
                    bb:paintBorder(x, y, sq, sq, math.max(3, math.floor(sq * 0.06)), BLACK)
                end
            end
            if name == self.selected or name == cursor_from then
                bb:paintBorder(x, y, sq, sq, math.max(3, math.floor(sq * 0.06)), BLACK)
            end
        end
    end
    -- Coordinates in the corner squares, small and dim.
    local ch = lineHeight(self.f_coord)
    for i = 0, 7 do
        local file = string.char(97 + (self:flipped() and 7 - i or i))
        local fx = self.board.x + i * sq + sq - textWidth(self.f_coord, file) - math.floor(sq * 0.05)
        drawText(bb, fx, self.board.y + 8 * sq - ch - math.floor(sq * 0.02), self.f_coord, file, DIM)
        local rank = tostring(self:flipped() and i + 1 or 8 - i)
        drawText(bb, self.board.x + math.floor(sq * 0.05), self.board.y + i * sq + math.floor(sq * 0.03),
            self.f_coord, rank, DIM)
    end
    bb:paintBorder(self.board.x, self.board.y, self.board.w, self.board.h, self.bw, BLACK)
end

-- Lays results out as chips in rows; returns the chips on the cursor's page.
function CartaScreen:chipLayout()
    local r = self.results_panel
    local pad = self.pad
    local x0, y0 = r.x + 2 * pad, r.y + math.floor(self.title_h / 2) + pad
    local x1, y1 = r.x + r.w - 2 * pad, r.y + r.h - pad
    local pages, page = {}, {}
    local x, y = x0, y0
    for i, item in ipairs(self.results) do
        local w = math.max(self.mm(14), textWidth(self.f_body, item.san) + 4 * pad)
        if x + w > x1 and x > x0 then x, y = x0, y + self.chip_h + pad end
        if y + self.chip_h > y1 then
            table.insert(pages, page)
            page, x, y = {}, x0, y0
        end
        table.insert(page, { index = i, item = item, rect = Geom:new{ x = x, y = y, w = w, h = self.chip_h } })
        x = x + w + pad
    end
    if #page > 0 then table.insert(pages, page) end
    for _, pg in ipairs(pages) do
        for _, c in ipairs(pg) do
            if c.index == self.cursor then return pg end
        end
    end
    return pages[1] or {}
end

function CartaScreen:paintResults(bb)
    local r = self.results_panel
    if self.mode == "history" then
        self:paintPanel(bb, r, _("moves"), (#self.moves > 0) and tostring(#self.moves) or nil)
        -- The game as one flowing line of notation, newest at the bottom.
        local tokens = {}
        for i, san in ipairs(self.sans) do
            if i % 2 == 1 then table.insert(tokens, { text = tostring((i + 1) / 2) .. ".", dim = true }) end
            table.insert(tokens, { text = san, last = (i == #self.sans) })
        end
        local pad = self.pad
        local x0, x1 = r.x + 2 * pad, r.x + r.w - 2 * pad
        local space = textWidth(self.f_body, " ")
        local lines, line, lw = {}, {}, 0
        for _, t in ipairs(tokens) do
            local w = textWidth(self.f_body, t.text)
            if lw + w > x1 - x0 and #line > 0 then
                table.insert(lines, line)
                line, lw = {}, 0
            end
            table.insert(line, { t = t, x = lw, w = w })
            lw = lw + w + space
        end
        if #line > 0 then table.insert(lines, line) end
        if #lines == 0 then
            drawText(bb, x0, r.y + math.floor(self.title_h / 2) + pad, self.f_body,
                _("tap a piece, or tap the prompt to search moves"), DIM, x1 - x0)
            return
        end
        local row_h = self.body_h + math.floor(pad / 2)
        local fit = math.max(1, math.floor((r.h - self.title_h / 2 - 2 * pad) / row_h))
        local first = math.max(1, #lines - fit + 1)
        local y = r.y + math.floor(self.title_h / 2) + pad
        for li = first, #lines do
            for _, c in ipairs(lines[li]) do
                if c.t.last then
                    bb:paintRect(x0 + c.x - math.floor(pad / 2), y, c.w + pad, self.body_h, BLACK)
                    drawText(bb, x0 + c.x, y, self.f_body, c.t.text, WHITE)
                else
                    drawText(bb, x0 + c.x, y, self.f_body, c.t.text, c.t.dim and DIM or BLACK)
                end
            end
            y = y + row_h
        end
        return
    end
    local title = self.results_title or _("results")
    local count = (#self.results > 0) and (self.cursor .. " / " .. #self.results) or "0 / 0"
    self:paintPanel(bb, r, title, count)
    self.chips = self:chipLayout()
    if #self.results == 0 then
        drawText(bb, r.x + 2 * self.pad, r.y + math.floor(self.title_h / 2) + self.pad, self.f_body,
            _("no legal moves match"), DIM)
    end
    for _, c in ipairs(self.chips) do
        local cr = c.rect
        local selected = c.index == self.cursor
        if selected then
            bb:paintRect(cr.x, cr.y, cr.w, cr.h, BLACK)
        else
            bb:paintBorder(cr.x, cr.y, cr.w, cr.h, self.bw, BLACK)
        end
        local tw = textWidth(self.f_body, c.item.san)
        drawText(bb, cr.x + math.floor((cr.w - tw) / 2), cr.y + math.floor((cr.h - self.body_h) / 2),
            self.f_body, c.item.san, selected and WHITE or BLACK)
    end
end

function CartaScreen:paintPrompt(bb)
    local r = self.prompt
    local right = (#self.moves > 0) and ("move " .. (math.floor(#self.moves / 2) + 1)) or nil
    self:paintPanel(bb, r, "carta", right)
    local y = r.y + math.floor((r.h - self.body_h) / 2) + math.floor(self.title_h / 4)
    local x = r.x + 2 * self.pad
    drawText(bb, x, y, self.f_body, ">", BLACK)
    local text = self.status or ""
    if self.mode == "search" and self.query and self.query ~= "" then text = self.query end
    drawText(bb, x + textWidth(self.f_body, "> "), y, self.f_body, text, BLACK, r.w - 4 * self.pad)
end

function CartaScreen:hintItems()
    return {
        { id = "undo", text = _("undo") },
        { id = "search", text = _("search") },
        { id = "menu", text = _("menu") },
    }
end

function CartaScreen:paintHint(bb)
    local r = self.hint
    local f = self.f_small
    local h = lineHeight(f)
    local y = r.y + math.floor((r.h - h) / 2)
    -- Inverted badge on the left, like tv's mode badge.
    local badge = (self.human == "both") and _("2 PLAYERS") or LEVELS[self.level].label:upper()
    local bw = textWidth(f, badge) + 2 * self.pad
    bb:paintRect(r.x, y - math.floor(self.pad / 2), bw, h + self.pad, BLACK)
    drawText(bb, r.x + self.pad, y, f, badge, WHITE)
    -- Tappable actions, separated by bullets, right-aligned.
    local items = self:hintItems()
    local sep = "  •  "
    local total = 0
    for i, it in ipairs(items) do
        it.w = textWidth(f, it.text)
        total = total + it.w + ((i < #items) and textWidth(f, sep) or 0)
    end
    local x = r.x + r.w - total
    self.hint_zones = {}
    for i, it in ipairs(items) do
        drawText(bb, x, y, f, it.text, BLACK)
        -- Tap zones are taller and wider than the words, to reach 9 mm.
        table.insert(self.hint_zones, { id = it.id, rect = Geom:new{
            x = x - self.pad * 2, y = r.y, w = it.w + self.pad * 4, h = r.h } })
        x = x + it.w
        if i < #items then
            drawText(bb, x, y, f, sep, DIM)
            x = x + textWidth(f, sep)
        end
    end
end

function CartaScreen:paintTo(bb, x, y)
    bb:paintRect(0, 0, self.dimen.w, self.dimen.h, WHITE)
    self:paintPrompt(bb)
    self:paintPanel(bb, self.board_panel, (self.human == "both") and _("two players")
        or ((self.human == "w") and _("you play white") or _("you play black")))
    self:paintBoard(bb)
    self:paintResults(bb)
    self:paintHint(bb)
end

---------------------------------------------------------------------------
-- Refreshing: only what changed, with a flash every FLASH_EVERY plies
---------------------------------------------------------------------------
function CartaScreen:refresh(what)
    local region
    if what == "all" then
        region = self.dimen
    else
        region = self.prompt:combine(self.board_panel):combine(self.results_panel):combine(self.hint)
        if what == "select" then region = self.board:combine(self.results_panel) end
    end
    local mode = "ui"
    if what == "move" then
        self.plies_since_flash = self.plies_since_flash + 1
        if self.plies_since_flash >= FLASH_EVERY then
            self.plies_since_flash = 0
            mode, region = "flashui", self.dimen
        end
    end
    UIManager:setDirty(self, function() return mode, region end)
end

function CartaScreen:onShow()
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    if not self.game_over and not self:humanToMove() then self:think() end
    return true
end

---------------------------------------------------------------------------
-- Moves
---------------------------------------------------------------------------
function CartaScreen:clearSelection()
    self.selected, self.mode, self.results, self.cursor, self.query, self.results_title = nil, "history", {}, 1, nil, nil
end

function CartaScreen:applyMove(uci)
    local san = Engine.to_san(uci)
    if not Engine.play(uci) then return false end
    table.insert(self.moves, uci)
    table.insert(self.sans, san)
    self:clearSelection()
    self:updateStatus()
    self:save()
    self:refresh("move")
    return true
end

function CartaScreen:playHuman(uci)
    if self.thinking or self.game_over or not self:humanToMove() then return end
    if not self:applyMove(uci) then return end
    if not self.game_over and not self:humanToMove() then self:think() end
end

-- Promotion: several moves share from/to; ask which piece.
function CartaScreen:playTo(from, to)
    local options = {}
    for _, r in ipairs(self.results) do
        if r.uci:sub(1, 4) == from .. to then table.insert(options, r) end
    end
    if #options == 1 then
        self:playHuman(options[1].uci)
    elseif #options > 1 then
        local dialog
        local row = {}
        for _, opt in ipairs(options) do
            table.insert(row, { text = PIECE_NAME[opt.uci:sub(5, 5):upper()], callback = function()
                UIManager:close(dialog)
                self:playHuman(opt.uci)
            end })
        end
        dialog = ButtonDialog:new{ title = _("Promote to"), buttons = { row } }
        UIManager:show(dialog)
    end
end

function CartaScreen:think()
    if self.co then return end
    self.thinking = true
    self:updateStatus()
    self:refresh("status")
    local lv = LEVELS[self.level]
    self.co = coroutine.create(function()
        return Engine.think{
            movetime = lv.movetime,
            depth = lv.depth,
            yield = function()
                if time.now() - self.slice_start > SLICE then coroutine.yield() end
            end,
        }
    end)
    local step
    step = function()
        if not self.co then return end
        self.slice_start = time.now()
        local ok, move = coroutine.resume(self.co)
        if not ok then
            logger.err("carta: engine error", move)
            self.co, self.thinking = nil, false
            self:updateStatus()
            self:refresh("status")
            return
        end
        if coroutine.status(self.co) == "dead" then
            self.co, self.thinking = nil, false
            if self.cancelled then
                self.cancelled = false
                return
            end
            if move then self:applyMove(move) end
        else
            UIManager:scheduleIn(0.01, step)
        end
    end
    self.step = step
    -- Let the "thinking…" line reach the screen before the first slice.
    UIManager:scheduleIn(0.15, step)
end

-- Stops the computer mid-search. The search unwinds cleanly before we touch the board.
function CartaScreen:cancelThinking()
    if not self.co then return end
    self.cancelled = true
    Engine.stop()
    if self.step then UIManager:unschedule(self.step) end
    while self.co and coroutine.status(self.co) ~= "dead" do
        self.slice_start = time.now()
        coroutine.resume(self.co)
    end
    self.co, self.thinking, self.cancelled = nil, false, false
end

function CartaScreen:undo()
    self:cancelThinking()
    -- Against the computer, go back to the last position where it was your move.
    local n = 0
    repeat
        if #self.moves == 0 then break end
        Engine.undo()
        table.remove(self.moves)
        table.remove(self.sans)
        n = n + 1
    until self.human == "both" or Engine.side_to_move() == self.human
    self:clearSelection()
    self:updateStatus()
    self:save()
    self:refresh("move")
    if not self.game_over and not self:humanToMove() then self:think() end
end

function CartaScreen:newGame(human)
    self:cancelThinking()
    if human then self.human = human end
    Engine.new_game()
    self.moves, self.sans = {}, {}
    self:clearSelection()
    self:updateStatus()
    self:save()
    self.plies_since_flash = 0
    self:refresh("all")
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    if not self:humanToMove() then self:think() end
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function CartaScreen:tapSquare(name)
    if self.thinking or self.game_over then return end
    if self.mode == "piece" then
        for _, r in ipairs(self.results) do
            if r.uci:sub(3, 4) == name then
                self:playTo(self.selected, name)
                return
            end
        end
    end
    local p = Engine.piece_at(name)
    local mine = p and ((p == p:upper()) == (Engine.side_to_move() == "w"))
    if mine and self:humanToMove() and name ~= self.selected then
        self.selected = name
        self.mode = "piece"
        self.results = self:movesFrom(name)
        self.cursor = 1
        self.results_title = PIECE_NAME[p:upper()] .. " " .. name
    else
        self:clearSelection()
    end
    self:refresh("select")
end

function CartaScreen:onTap(_, ges)
    local pos = ges.pos
    local sqname = self:squareAt(pos.x, pos.y)
    if sqname then
        self:tapSquare(sqname)
        return true
    end
    if self.mode ~= "history" and self.chips and pos:intersectWith(self.results_panel) then
        for _, c in ipairs(self.chips) do
            if pos:intersectWith(c.rect) then
                self:playHuman(c.item.uci)
                return true
            end
        end
        return true
    end
    if pos:intersectWith(self.prompt) then
        self:openSearch()
        return true
    end
    for _, z in ipairs(self.hint_zones or {}) do
        if pos:intersectWith(z.rect) then
            if z.id == "undo" then self:undo()
            elseif z.id == "search" then self:openSearch()
            elseif z.id == "menu" then self:openMenu() end
            return true
        end
    end
    return true
end

-- Page buttons move the cursor through the results; with none, back = undo.
function CartaScreen:onPageFwd()
    if self.mode == "history" then
        if self.thinking or self.game_over or not self:humanToMove() then return true end
        -- Browse every legal move, tv-style.
        self.mode = "search"
        self.query = ""
        self.results = self:searchMoves("")
        self.results_title = _("all moves")
        self.cursor = 1
    elseif #self.results > 0 then
        self.cursor = self.cursor % #self.results + 1
    end
    self:refresh("select")
    return true
end

function CartaScreen:onPageBack()
    if self.mode == "history" then
        self:undo()
        return true
    end
    if #self.results > 0 then
        self.cursor = (self.cursor - 2) % #self.results + 1
    end
    self:refresh("select")
    return true
end

function CartaScreen:openSearch()
    if self.thinking or self.game_over or not self:humanToMove() then return end
    local dialog
    dialog = InputDialog:new{
        title = _("Search moves"),
        input = "",
        input_hint = "nf3 · exd5 · o-o · e2e4",
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Search"), is_enter_default = true, callback = function()
                local q = dialog:getInputText()
                UIManager:close(dialog)
                self:runSearch(q)
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function CartaScreen:runSearch(q)
    q = (q or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local results = self:searchMoves(q)
    -- An exact match plays straight away.
    local nq = normalise(q)
    for _, r in ipairs(results) do
        if nq ~= "" and (normalise(r.san) == nq or r.uci == q:lower()) then
            local exact = 0
            for _, o in ipairs(results) do
                if normalise(o.san) == nq or o.uci == q:lower() then exact = exact + 1 end
            end
            if exact == 1 then
                self:playHuman(r.uci)
                return
            end
        end
    end
    self.selected = nil
    self.mode = "search"
    self.query = q
    self.results = results
    self.results_title = (q == "") and _("all moves") or ('"' .. q .. '"')
    self.cursor = 1
    self:refresh("select")
end

function CartaScreen:openMenu()
    local dialog
    local function level_button(i)
        local lv = LEVELS[i]
        return { text = ((i == self.level) and "● " or "○ ") .. lv.label, callback = function()
            UIManager:close(dialog)
            self.level = i
            self:save()
            self:refresh("status")
        end }
    end
    dialog = ButtonDialog:new{
        title = _("Carta chess"),
        buttons = {
            { { text = _("New game as white"), callback = function() UIManager:close(dialog); self:newGame("w") end },
              { text = _("New game as black"), callback = function() UIManager:close(dialog); self:newGame("b") end } },
            { { text = _("New game, two players"), callback = function() UIManager:close(dialog); self:newGame("both") end } },
            { level_button(1), level_button(2), level_button(3), level_button(4) },
            { { text = _("Close chess"), callback = function() UIManager:close(dialog); self:onClose() end } },
        },
    }
    UIManager:show(dialog)
end

function CartaScreen:onClose()
    self:cancelThinking()
    self:save()
    UIManager:close(self, "flashui")
    return true
end

return CartaScreen
