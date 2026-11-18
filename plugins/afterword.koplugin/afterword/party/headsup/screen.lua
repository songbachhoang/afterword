--[[--
Heads up: a party word game. One player holds the Kobo to their forehead, screen to the
room; friends give clues. Page forward = correct, page back = pass (or tap the bottom /
top half). The round runs on an internal clock; nothing ticks on screen.

Phases: "menu" (round length, decks, recent scores) -> "ready" (a few seconds
to lift the device) -> "play" (one huge word) -> "done" (score and the words).
--]]

local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local RenderText = require("ui/rendertext")
local UIManager = require("ui/uimanager")
local time = require("ui/time")
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Decks = require("afterword/party/headsup/decks")
local Game = require("afterword/party/headsup/game")
local Screen = Device.screen

local BOLD = "noto/NotoSans-Bold.ttf"
local REGULAR = "noto/NotoSans-Regular.ttf"
local LENGTHS = { 60, 90, 120 }
local READY_SECONDS = 3
local AGAIN_GUARD = 2      -- seconds after a round when the page buttons do nothing
local HISTORY_CAP = 20
local CHECK, CROSS = Kit.utf8(0x2713), Kit.utf8(0x2717)

-- Font sizes the word can take, about 8 % apart (a fixed set, so few faces get cached).
local LADDER = {}
do
    local px = 600
    while px >= 22 do
        table.insert(LADDER, math.floor(px))
        px = px / 1.08
    end
end

local function now() return time.to_s(time.now()) end

local function measure(face, text)
    return RenderText:sizeUtf8Text(0, nil, face, text, true, false).x
end

-- The ways to break `words` into n lines (n <= 3), as lists of line strings.
local function splits(words, n)
    local out = {}
    local function join(a, b) return table.concat(words, " ", a, b) end
    if n == 1 then
        table.insert(out, { join(1, #words) })
    elseif n == 2 then
        for k = 1, #words - 1 do table.insert(out, { join(1, k), join(k + 1, #words) }) end
    else
        for i = 1, #words - 2 do
            for j = i + 1, #words - 1 do
                table.insert(out, { join(1, i), join(i + 1, j), join(j + 1, #words) })
            end
        end
    end
    return out
end

-- The biggest bold face that fits `text` in w x h, on up to 3 balanced lines.
-- Returns face, lines, line height.
local function fitText(text, w, h, font)
    local words = {}
    for wd in text:gmatch("%S+") do table.insert(words, wd) end
    if #words == 0 then words = { "" } end
    local fallback
    for _i, px in ipairs(LADDER) do
        local face = Kit.face(font or BOLD, px)
        local lh = Kit.lineHeight(face)
        for n = 1, math.min(3, #words) do
            if n * lh <= h then
                local best, best_w
                for _j, lines in ipairs(splits(words, n)) do
                    local mw = 0
                    for _k, l in ipairs(lines) do mw = math.max(mw, measure(face, l)) end
                    if not best_w or mw < best_w then best, best_w = lines, mw end
                end
                if best_w <= w then return face, best, lh end
            end
        end
        fallback = { face, words, lh }
    end
    return fallback[1], fallback[2], fallback[3]
end

local HeadsUp = BaseScreen:extend{
    name = "afterword_headsup",
    app_title = "afterword · heads up",
    no_results = true,
}

function HeadsUp:setup()
    self.store = Store.open("headsup")
    -- Every deck is English now; a "vi" or "both" saved by an older version falls back to it.
    self.lang = Game.language(self.store:readSetting("lang"), Decks)
    self.seconds = self.store:readSetting("seconds") or 60
    self.chosen = Game.chosen(Decks, self.store:readSetting("decks"), self.lang)
    self.history = self.store:readSetting("history") or {}
    self.recent = self.store:readSetting("recent") or {}
    self.phase = "menu"
    self.ges_events.Hold = { GestureRange:new{ ges = "hold", range = self.dimen } }
    self:makeFonts()
end

function HeadsUp:makeFonts()
    local m = self.m
    self.f_chip = Kit.face(REGULAR, math.max(m.mm(3.2), m.short * 0.034))
    self.chip_text_h = Kit.lineHeight(self.f_chip)
    self.f_start = Kit.face(BOLD, math.max(m.mm(4), m.short * 0.045))
end

function HeadsUp:save()
    local ids = {}
    for _i, d in ipairs(Decks) do
        if self.chosen[d.id] then table.insert(ids, d.id) end
    end
    self.store:saveSetting("lang", self.lang)
    self.store:saveSetting("seconds", self.seconds)
    self.store:saveSetting("decks", ids)
    self.store:saveSetting("history", self.history)
    self.store:saveSetting("recent", self.recent)
    self.store:flush()
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
function HeadsUp:shownDecks()
    local out = {}
    for _i, d in ipairs(Decks) do
        if d.lang == self.lang then table.insert(out, d) end
    end
    return out
end

function HeadsUp:pool()
    return Game.pool(Decks, self.chosen, self.lang)
end

-- What the round plays, for the label and the history: deck titles, or "all decks".
function HeadsUp:roundLabel()
    local t, shown = {}, self:shownDecks()
    for _i, d in ipairs(shown) do
        if self.chosen[d.id] then table.insert(t, d.title) end
    end
    if #t == #shown and #t > 2 then return _("all decks") end
    return table.concat(t, " · ")
end

function HeadsUp:cancelTimers()
    if self.ready_task then UIManager:unschedule(self.ready_task) end
    if self.end_task then UIManager:unschedule(self.end_task) end
    self.ready_task, self.end_task = nil, nil
end

-- opts (for the self-test): seconds, ready.
function HeadsUp:startRound(opts)
    opts = opts or {}
    local entries = self:pool()
    if #entries == 0 then
        self.notice = _("pick at least one deck")
        self:refresh("status")
        return
    end
    self:cancelTimers()
    self.notice = nil
    self.round = Game.new{ entries = entries, seconds = opts.seconds or self.seconds, now = now(), recent = self.recent }
    self.round_label = self:roundLabel()
    self.phase = "ready"
    self.ready_task = function() self:beginPlay() end
    UIManager:scheduleIn(opts.ready or READY_SECONDS, self.ready_task)
    self:flash()
end

function HeadsUp:beginPlay()
    if self.phase ~= "ready" then return end
    self:cancelTimers()
    self.round:start(now())
    self.phase = "play"
    self.end_task = function() self:checkTime() end
    UIManager:scheduleIn(self.round.seconds, self.end_task)
    self:refreshStage()
end

function HeadsUp:checkTime()
    if self.phase ~= "play" then return end
    local t = now()
    if self.round:isOver(t) then
        self:endRound()
    else
        UIManager:scheduleIn(self.round:timeLeft(t) + 0.05, self.end_task)
    end
end

function HeadsUp:answer(ok)
    if self.phase ~= "play" then return end
    self.round:answer(ok, now())
    if self.round.over then
        self:endRound()
    else
        self:refreshStage()
    end
end

function HeadsUp:endRound(reason)
    if self.phase == "ready" then
        -- Stopped before any word showed: nothing to score.
        self:cancelTimers()
        self.phase, self.round = "menu", nil
        self:flash()
        return
    end
    if self.phase ~= "play" then return end
    self:cancelTimers()
    local r = self.round
    if reason then r:finish(reason) end
    self.phase, self.done_at = "done", now()
    self.recent = Game.remember(self.recent, r)
    -- A round stopped before any answer isn't worth a line in the history.
    if #r.log > 0 or r.reason ~= "stopped" then
        table.insert(self.history, 1, {
            t = os.time(), score = r:score(), passed = #r.passed, seconds = r.seconds, decks = self.round_label,
        })
        while #self.history > HISTORY_CAP do table.remove(self.history) end
    end
    self:save()
    self:flash()
end

function HeadsUp:toMenu()
    self:cancelTimers()
    self.phase, self.round = "menu", nil
    self:flash()
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
-- Between rounds: one full refresh to clear the last word's ghost.
function HeadsUp:flash()
    self.since_flash = 0
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
end

-- A new word: a plain refresh of the whole stage, no flash.
function HeadsUp:refreshStage()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
end

---------------------------------------------------------------------------
-- Painting: ready and play take the whole screen
---------------------------------------------------------------------------
function HeadsUp:paintTo(bb, x, y)
    if self.phase == "ready" or self.phase == "play" then
        self:paintStage(bb)
    else
        BaseScreen.paintTo(self, bb, x, y)
    end
end

local function drawLines(bb, area, face, lines, lh)
    local top = area.y + math.floor((area.h - #lines * lh) / 2)
    for i, line in ipairs(lines) do
        local w = measure(face, line)
        Kit.drawText(bb, area.x + math.floor((area.w - w) / 2), top + (i - 1) * lh, face, line, Kit.BLACK)
    end
end

function HeadsUp:paintLabel(bb, text)
    local m = self.m
    local w = Kit.textWidth(m.f_small, text)
    -- Kept clear of the stop button on the right.
    local stop_w = self.stop_rect and self.stop_rect.w or 0
    local maxw = m.W - 2 * m.margin - 2 * stop_w
    Kit.drawText(bb, math.max(m.margin + stop_w, math.floor((m.W - math.min(w, maxw)) / 2)), m.margin, m.f_small, text,
        Kit.BLACK, maxw)
end

-- The stop button in the top-right corner of the round screens: a way out without a Back
-- button (the Libra 2 has none).
function HeadsUp:paintStop(bb)
    local m = self.m
    local label = "✕ " .. _("stop")
    local w = math.max(m.tap, Kit.textWidth(m.f_small, label) + 2 * m.pad)
    local h = math.max(m.mm(7), m.small_h + m.pad)
    local r = Geom:new{ x = m.W - m.margin - w, y = math.floor(m.margin / 2), w = w, h = h }
    bb:paintBorder(r.x, r.y, r.w, r.h, m.bw, Kit.BLACK)
    Kit.drawText(bb, r.x + math.floor((w - Kit.textWidth(m.f_small, label)) / 2), r.y + math.floor((h - m.small_h) / 2),
        m.f_small, label, Kit.BLACK)
    -- The tap zone reaches the screen corner and is at least 9 mm square.
    self.stop_rect = Geom:new{ x = r.x - m.pad, y = 0, w = m.W - r.x + m.pad, h = math.max(m.tap, r.y + r.h + m.pad) }
end

function HeadsUp:paintStage(bb)
    local m = self.m
    bb:paintRect(0, 0, m.W, m.H, Kit.WHITE)
    self:paintStop(bb)
    local band = 2 * m.margin + m.small_h      -- the label's band, mirrored at the bottom
    local area = Geom:new{ x = 2 * m.margin, y = band, w = m.W - 4 * m.margin, h = m.H - 2 * band }
    if self.phase == "play" then
        local e = self.round:current()
        if not e then return end
        self:paintLabel(bb, e.title)
        local face, lines, lh = fitText(e.text, area.w, area.h)
        drawLines(bb, area, face, lines, lh)
        return
    end
    -- Get ready
    self:paintLabel(bb, (self.round_label or "") .. " · " .. self.round.seconds .. " s")
    local top = Geom:new{ x = area.x, y = area.y, w = area.w, h = math.floor(area.h * 0.45) }
    local face, lines, lh = fitText(_("Get ready"), top.w, top.h)
    drawLines(bb, top, face, lines, lh)
    local tips = {
        _("forehead · screen to your friends"),
        _("page forward = correct"),
        _("page back = pass"),
        _("or tap: bottom half correct · top half pass"),
        _("✕ stop (top right) or hold anywhere to end"),
    }
    local tf = Kit.face(REGULAR, math.max(m.mm(3.4), m.short * 0.04))
    local th = Kit.lineHeight(tf)
    local y = top.y + top.h + m.margin
    for _i, tip in ipairs(tips) do
        local w = measure(tf, tip)
        if w > area.w then
            tf = Kit.face(REGULAR, math.max(m.mm(2.4), m.short * 0.03))
            th, w = Kit.lineHeight(tf), measure(tf, tip)
        end
        Kit.drawText(bb, area.x + math.floor((area.w - w) / 2), y, tf, tip, Kit.BLACK, area.w)
        y = y + th + m.pad
    end
end

---------------------------------------------------------------------------
-- Painting: menu and results, in the shared Afterword frame
---------------------------------------------------------------------------
function HeadsUp:promptText()
    if self.phase == "done" and self.round then
        local why = { time = _("time's up"), out = _("out of words"), stopped = _("stopped") }
        return string.format("%s · %d %s", why[self.round.reason] or _("round over"), self.round:score(), _("correct"))
    end
    if self.notice then return self.notice end
    return _("pick decks, then start")
end

function HeadsUp:promptRight()
    if self.phase == "done" and self.round then return self.round.seconds .. " s" end
    return string.format("%d %s", #self:pool(), _("words"))
end

function HeadsUp:mainTitle()
    return (self.phase == "done") and _("results") or _("new round")
end

function HeadsUp:hint()
    if self.phase == "done" and self.round then
        return self.round:score() .. " " .. CHECK, {
            { id = "again", text = _("again") }, { id = "menu", text = _("decks") }, { id = "close", text = _("close") } }
    end
    return _("HEADS UP"), { { id = "start", text = _("start") }, { id = "close", text = _("close") } }
end

function HeadsUp:paintMain(bb, rect)
    if self.phase == "done" and self.round then
        self:paintResults(bb, rect)
    else
        self:paintMenu(bb, rect)
    end
end

-- Lays out chips left to right, wrapping; returns them and the y below the last row.
function HeadsUp:flowChips(rect, y, items)
    local m = self.m
    local x, chips = rect.x, {}
    for _i, it in ipairs(items) do
        local w = math.max(m.mm(14), measure(self.f_chip, it.label) + 4 * m.pad)
        if x + w > rect.x + rect.w and x > rect.x then x, y = rect.x, y + m.chip_h + m.pad end
        table.insert(chips, { item = it, rect = Geom:new{ x = x, y = y, w = math.min(w, rect.w), h = m.chip_h } })
        x = x + w + m.pad
    end
    return chips, y + m.chip_h
end

function HeadsUp:paintChip(bb, r, label, on)
    local m = self.m
    if on then
        bb:paintRect(r.x, r.y, r.w, r.h, Kit.BLACK)
    else
        bb:paintBorder(r.x, r.y, r.w, r.h, m.bw, Kit.BLACK)
    end
    local w = measure(self.f_chip, label)
    Kit.drawText(bb, r.x + math.max(m.pad, math.floor((r.w - w) / 2)), r.y + math.floor((r.h - self.chip_text_h) / 2),
        self.f_chip, label, on and Kit.WHITE or Kit.BLACK, r.w - 2 * m.pad)
end

function HeadsUp:paintMenu(bb, rect)
    local m = self.m
    self.hits = {}
    local y = rect.y
    local function section(title, items, on, kind)
        Kit.drawText(bb, rect.x, y, m.f_small, title, Kit.BLACK)
        y = y + m.small_h + math.floor(m.pad / 2)
        local chips
        chips, y = self:flowChips(rect, y, items)
        for _i, c in ipairs(chips) do
            self:paintChip(bb, c.rect, c.item.label, on(c.item))
            table.insert(self.hits, { rect = c.rect, kind = kind, value = c.item.value })
        end
        y = y + 2 * m.pad
    end
    local lens = {}
    for _i, s in ipairs(LENGTHS) do table.insert(lens, { label = s .. " s", value = s }) end
    section(_("round"), lens, function(it) return it.value == self.seconds end, "seconds")
    local decks = {}
    for _i, d in ipairs(self:shownDecks()) do table.insert(decks, { label = d.title, value = d.id }) end
    section(_("decks · tap to choose"), decks, function(it) return self.chosen[it.value] end, "deck")
    -- Start
    local sh = math.floor(m.chip_h * 1.4)
    local start = Geom:new{ x = rect.x, y = y, w = rect.w, h = sh }
    local ready = #self:pool() > 0
    if ready then
        bb:paintRect(start.x, start.y, start.w, start.h, Kit.BLACK)
    else
        bb:paintBorder(start.x, start.y, start.w, start.h, m.bw, Kit.BLACK)
    end
    local label = ready and _("start  ·  page forward") or _("pick a deck")
    local lw = measure(self.f_start, label)
    Kit.drawText(bb, start.x + math.floor((start.w - lw) / 2), start.y + math.floor((sh - Kit.lineHeight(self.f_start)) / 2),
        self.f_start, label, ready and Kit.WHITE or Kit.BLACK, start.w)
    table.insert(self.hits, { rect = start, kind = "start" })
    y = y + sh + 3 * m.pad
    -- Recent rounds, as many as fit
    if y + m.small_h + self.chip_text_h > rect.y + rect.h then return end
    Kit.drawText(bb, rect.x, y, m.f_small, _("recent rounds"), Kit.BLACK)
    y = y + m.small_h + math.floor(m.pad / 2)
    if #self.history == 0 then
        Kit.drawText(bb, rect.x, y, self.f_chip, _("none yet"), Kit.BLACK, rect.w)
        return
    end
    for _i, h in ipairs(self.history) do
        if y + self.chip_text_h > rect.y + rect.h then break end
        local line = string.format("%s   %d %s  %d %s   %s", os.date("%b %d %H:%M", h.t):lower(),
            h.score, CHECK, h.passed, CROSS, h.decks or "")
        Kit.drawText(bb, rect.x, y, self.f_chip, line, Kit.BLACK, rect.w)
        y = y + self.chip_text_h
    end
end

function HeadsUp:paintResults(bb, rect)
    local m = self.m
    local r = self.round
    self.hits = {}
    -- The score, big
    local score_area = Geom:new{ x = rect.x, y = rect.y, w = rect.w, h = math.floor(rect.h * 0.2) }
    local face, lines, lh = fitText(tostring(r:score()), score_area.w, score_area.h)
    drawLines(bb, score_area, face, lines, lh)
    local y = score_area.y + score_area.h
    local sub = string.format("%s · %d %s · %d s", _("correct"), #r.passed, _("passed"), r.seconds)
    local sw = measure(self.f_chip, sub)
    Kit.drawText(bb, rect.x + math.floor((rect.w - sw) / 2), y, self.f_chip, sub, Kit.BLACK, rect.w)
    y = y + self.chip_text_h + 2 * m.pad
    bb:paintRect(rect.x, y, rect.w, m.bw, Kit.BLACK)
    y = y + 2 * m.pad
    -- Two columns: got it, passed. Shrink the font until the longer list fits.
    local col_w = math.floor((rect.w - 2 * m.pad) / 2)
    local cols = {
        { x = rect.x, title = CHECK .. " " .. _("got it"), list = r.got },
        { x = rect.x + col_w + 2 * m.pad, title = CROSS .. " " .. _("passed"), list = r.passed },
    }
    local rows = math.max(#r.got, #r.passed, 1)
    local avail = rect.y + rect.h - y
    local px = math.max(m.mm(4), m.short * 0.045)
    local min_px = math.max(m.mm(2.6), m.short * 0.026)
    local wf, wh
    repeat
        wf = Kit.face(REGULAR, px)
        wh = Kit.lineHeight(wf)
        px = px * 0.9
    until (rows + 1) * wh <= avail or px < min_px
    local fit = math.max(1, math.floor(avail / wh) - 1)
    local tf = Kit.face(BOLD, math.max(m.mm(2.6), m.short * 0.03))
    for _i, c in ipairs(cols) do
        Kit.drawText(bb, c.x, y, tf, c.title .. " (" .. #c.list .. ")", Kit.BLACK, col_w)
        local ly = y + wh
        for i, e in ipairs(c.list) do
            if i == fit and #c.list > fit then
                Kit.drawText(bb, c.x, ly, wf, "+" .. (#c.list - fit + 1) .. " " .. _("more"), Kit.BLACK, col_w)
                break
            end
            Kit.drawText(bb, c.x, ly, wf, e.text, Kit.BLACK, col_w)
            ly = ly + wh
        end
        if #c.list == 0 then Kit.drawText(bb, c.x, ly, wf, "—", Kit.BLACK, col_w) end
    end
end

-- One line for the self-test log.
function HeadsUp:testSummary()
    local r = self.round
    local e = r and r:current()
    return string.format("phase=%s | word=%s | deck=%s | got=%d passed=%d | lang=%s | pool=%d | history=%d",
        self.phase, e and e.text or "-", e and e.deck or "-", r and #r.got or 0, r and #r.passed or 0,
        self.lang, #self:pool(), #self.history)
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function HeadsUp:onTap(arg, ges)
    if (self.phase == "play" or self.phase == "ready") and self.stop_rect and ges.pos:intersectWith(self.stop_rect) then
        return self:onHold()
    end
    if self.phase == "play" then
        self:answer(ges.pos.y >= math.floor(self.m.H / 2))
        return true
    elseif self.phase == "ready" then
        self:beginPlay()
        return true
    end
    return BaseScreen.onTap(self, arg, ges)
end

function HeadsUp:onHold()
    if self.phase == "play" then
        self:endRound("stopped")
    elseif self.phase == "ready" then
        self:endRound()
    end
    return true
end

function HeadsUp:onTapMain(x, y)
    local p = Geom:new{ x = x, y = y, w = 0, h = 0 }
    for _i, hit in ipairs(self.hits or {}) do
        if hit.rect:contains(p) then
            if self.phase == "done" then return end
            self.notice = nil
            if hit.kind == "start" then
                self:startRound()
                return
            elseif hit.kind == "seconds" then
                self.seconds = hit.value
            elseif hit.kind == "deck" then
                self.chosen[hit.value] = not self.chosen[hit.value]
            end
            self:save()
            self:refresh("status")
            return
        end
    end
end

function HeadsUp:onHint(id)
    if id == "start" or id == "again" then self:startRound()
    elseif id == "menu" then self:toMenu()
    elseif id == "close" then self:onClose() end
end

function HeadsUp:onPageFwd()
    if self.phase == "play" then self:answer(true)
    elseif self.phase == "ready" then self:beginPlay()
    elseif self.phase == "menu" then self:startRound()
    elseif self.phase == "done" and now() - (self.done_at or 0) >= AGAIN_GUARD then self:startRound() end
    return true
end

function HeadsUp:onPageBack()
    if self.phase == "play" then self:answer(false)
    elseif self.phase == "ready" then self:beginPlay()
    elseif self.phase == "done" and now() - (self.done_at or 0) >= AGAIN_GUARD then self:toMenu() end
    return true
end

-- Back mid-round stops the round instead of leaving.
function HeadsUp:onClose()
    if self.phase == "play" then
        self:endRound("stopped")
        return true
    elseif self.phase == "ready" then
        self:endRound()
        return true
    end
    return BaseScreen.onClose(self)
end

function HeadsUp:onClosing()
    self:cancelTimers()
    self:save()
    if self.orig_rotation and Screen:getRotationMode() ~= self.orig_rotation then
        Screen:setRotationMode(self.orig_rotation)
    end
end

---------------------------------------------------------------------------
-- Rotation: KOReader sends SetRotationMode to the top widget. Rotate, lay out again for
-- the new size, and put the old rotation back when the game closes.
---------------------------------------------------------------------------
function HeadsUp:onSetRotationMode(mode)
    if mode == nil or mode == Screen:getRotationMode() then return true end
    self.orig_rotation = self.orig_rotation or Screen:getRotationMode()
    Screen:setRotationMode(mode)
    self:relayout()
    self:flash()
    return true
end

function HeadsUp:relayout()
    self.m = Kit.metrics()
    -- Mutate dimen in place: the gesture ranges point at it.
    self.dimen.w, self.dimen.h = self.m.W, self.m.H
    self:layout()
    self:makeFonts()
end

return HeadsUp
