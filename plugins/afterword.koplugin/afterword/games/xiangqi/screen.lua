--[[--
Xiangqi (Chinese chess) against the Afterword engine, two players on one device, and a learn mode
with one lesson per piece. Built on the shared Afterword screen and board kits.

Layout: the board takes as much of the screen as it can (the results panel is replaced by a
compact panel under it for the move list, or a lesson's text), so points are about 9.6 mm
apart on a Libra 2 instead of 8.5 mm.
--]]

local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local time = require("ui/time")
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Board = require("afterword/ui/board")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Thinker = require("afterword/ui/thinker")
local Engine = require("afterword/games/xiangqi/engine")
local Lessons = require("afterword/games/xiangqi/lessons")

Engine.now = function() return time.to_s(time.now()) end

local floor, max, min = math.floor, math.max, math.min

local LEVELS = {
    { label = _("easy"), depth = 3, random = 30 },
    { label = _("medium"), movetime = 1500 },
    { label = _("hard"), movetime = 3000 },
}
-- Labels: Chinese characters (red and black differ), or the international WXF letters
-- (K general, A advisor, E elephant, H horse, R chariot, C cannon, P soldier).
local CHINESE = { K = "帥", A = "仕", B = "相", N = "傌", R = "俥", C = "炮", P = "兵",
                  k = "將", a = "士", b = "象", n = "馬", r = "車", c = "砲", p = "卒" }
local LETTERS = { K = "K", A = "A", B = "E", N = "H", R = "R", C = "C", P = "P" }

local FILES = "abcdefghi"
local function pointName(c, r) return FILES:sub(c + 1, c + 1) .. tostring(r + 1) end
local function pointCoords(name)
    local f, r = name:match("^([a-i])(%d+)$")
    return FILES:find(f, 1, true) - 1, tonumber(r) - 1
end
local function isRed(p) return p == p:upper() end

local XiangqiScreen = BaseScreen:extend{
    name = "afterword_xiangqi",
    app_title = "afterword · xiangqi",
    no_results = true,
}

---------------------------------------------------------------------------
-- Layout: the board panel sized to the board, a compact panel below it
---------------------------------------------------------------------------
function XiangqiScreen:layout()
    BaseScreen.layout(self)           -- prompt, hint bar, and (no_results) a full-height main panel
    local m = self.m
    local half = floor(m.title_h / 2)
    local x, w, top = self.main_panel.x, self.main_panel.w, self.main_panel.y
    local bottom = self.hint_rect.y - m.pad
    -- Room under the board: two lines of moves, or five lines of lesson text.
    local lines = self.lesson and (5 * m.small_h + m.pad) or (2 * m.body_h + m.pad)
    local info_h = half + 2 * m.pad + lines
    local cw = w - 2 * m.pad
    local ch = bottom - top - info_h - m.pad - half - 2 * m.pad
    local cell = floor(min(cw / 9, ch / 10))
    self.main_panel = Geom:new{ x = x, y = top, w = w, h = 10 * cell + 2 * m.pad + half }
    self.main = Geom:new{ x = x + m.pad, y = top + half + m.pad, w = cw, h = 10 * cell }
    local ry = self.main_panel.y + self.main_panel.h + m.pad
    self.results_panel = Geom:new{ x = x, y = ry, w = w, h = bottom - ry }
end

local function drawGrid(b, bb)
    for r = 0, 9 do b:line(bb, 0, r, 8, r, (r == 0 or r == 9) and 2 * b.lw or nil) end
    b:line(bb, 0, 0, 0, 9, 2 * b.lw)
    b:line(bb, 8, 0, 8, 9, 2 * b.lw)
    for c = 1, 7 do
        b:line(bb, c, 0, c, 4)
        b:line(bb, c, 5, c, 9)
    end
end

function XiangqiScreen:fitBoard()
    self.board:fit(self.main)
    local cell = self.board.cell
    self.f_cjk = Kit.face(Kit.CJK, cell * 0.52)
    self.f_letter = Kit.face(Kit.MONO, cell * 0.40)
    self.f_river = Kit.face(Kit.CJK, cell * 0.34)
end

function XiangqiScreen:setup()
    self.store = Store.open("xiangqi")
    self.level = self.store:readSetting("level") or 1
    self.human = self.store:readSetting("human") or "w"        -- "w" (red), "b" or "both"
    self.labels = self.store:readSetting("labels") or "chinese"  -- or "letters"
    self.show_all_setting = self.store:readSetting("show_all")   -- nil: on at easy only
    self.flip = self.store:readSetting("flip") or false
    self.board = Board.new{ cols = 9, rows = 10, kind = "points", drawGrid = drawGrid }
    self.board.decorate = function(b, bb) self:decorate(b, bb) end
    self:fitBoard()
    self.thinker = Thinker.new(120)
    self:loadGame(self.store:readSetting("moves") or {})
end

-- Replays a list of moves from the start; stops at the first illegal one.
function XiangqiScreen:loadGame(moves)
    Engine.new_game()
    self.moves, self.notes = {}, {}
    for _i, mv in ipairs(moves) do
        local note = Engine.notation(mv)
        if not Engine.play(mv) then break end
        table.insert(self.moves, mv)
        table.insert(self.notes, note)
    end
    self:clearSelection()
    self:updateStatus()
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
function XiangqiScreen:showAll()
    if self.show_all_setting ~= nil then return self.show_all_setting end
    return self.level == 1
end

function XiangqiScreen:humanToMove()
    return self.human == "both" or Engine.side_to_move() == self.human
end

local function sideName(s) return (s == "w") and _("red") or _("black") end

function XiangqiScreen:updateStatus()
    local st = Engine.status()
    self.game_over = st
    local stm = Engine.side_to_move()
    if st == "checkmate" or st == "stalemate" then
        local winner = (stm == "w") and "b" or "w"
        local how = (st == "checkmate") and _("checkmate") or _("no moves left")
        if self.human == "both" then
            self.status = how .. " · " .. sideName(winner) .. " " .. _("wins")
        else
            self.status = how .. " · " .. ((winner == self.human) and _("you win") or _("afterword wins"))
        end
    elseif st then
        local names = { repetition = _("draw · position repeated 3 times"),
                        ["sixty-move"] = _("draw · 60 moves without a capture"),
                        insufficient = _("draw · nobody can mate") }
        self.status = names[st] or st
    elseif self.thinker:busy() then
        self.status = _("thinking…")
    else
        local s = (self.human == "both") and (sideName(stm) .. " " .. _("to move")) or _("your move")
        if Engine.in_check() then
            s = s .. " · " .. _("check")
        elseif self.human ~= "both" and #self.notes > 0 then
            s = s .. " · " .. _("afterword played") .. " " .. self.notes[#self.notes]
        end
        self.status = s
    end
end

function XiangqiScreen:save()
    self.store:saveSetting("moves", self.moves)
    self.store:saveSetting("level", self.level)
    self.store:saveSetting("human", self.human)
    self.store:saveSetting("labels", self.labels)
    if self.show_all_setting == nil then self.store:delSetting("show_all")
    else self.store:saveSetting("show_all", self.show_all_setting) end
    self.store:saveSetting("flip", self.flip)
    self.store:flush()
end

function XiangqiScreen:clearSelection()
    self.selected, self.targets = nil, {}
end

-- Legal moves of the piece on point `name`, as { [to] = move }.
local function targetsFrom(name)
    local out, n = {}, #name
    for _i, mv in ipairs(Engine.legal_moves()) do
        if mv:sub(1, n) == name and not mv:sub(n + 1, n + 1):match("%d") then out[mv:sub(n + 1)] = mv end
    end
    return out
end

function XiangqiScreen:select(name)
    self.selected = name
    self.targets = targetsFrom(name)
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
function XiangqiScreen:promptText()
    if self.lesson then
        if self.lesson_state == "done" then return _("well done · tap next") end
        return Lessons[self.lesson].task
    end
    return self.status
end

function XiangqiScreen:promptRight()
    if self.lesson or #self.moves == 0 then return nil end
    return _("move") .. " " .. (floor(#self.moves / 2) + 1)
end

function XiangqiScreen:mainTitle()
    if self.lesson then return Lessons[self.lesson].title end
    if self.human == "both" then return _("two players") end
    return (self.human == "w") and _("you play red") or _("you play black")
end

function XiangqiScreen:mainRight()
    if self.lesson then return self.lesson .. " / " .. #Lessons end
    return nil
end

function XiangqiScreen:idleTitle() return self.lesson and _("lesson") or _("moves") end
function XiangqiScreen:idleRight()
    if self.lesson or #self.moves == 0 then return nil end
    return tostring(#self.moves)
end

function XiangqiScreen:hint()
    if self.lesson then
        return _("LEARN"), { { id = "prev", text = _("prev") }, { id = "again", text = _("again") },
                             { id = "next", text = _("next") }, { id = "exit", text = _("done") } }
    end
    local badge = (self.human == "both") and _("2 PLAYERS") or LEVELS[self.level].label:upper()
    return badge, { { id = "undo", text = _("undo") }, { id = "learn", text = _("learn") }, { id = "menu", text = _("menu") } }
end

function XiangqiScreen:decorate(b, bb)
    b:line(bb, 3, 0, 5, 2); b:line(bb, 5, 0, 3, 2)
    b:line(bb, 3, 7, 5, 9); b:line(bb, 5, 7, 3, 9)
    if self.labels == "letters" then
        b:label(bb, 1, 4, 3, 5, self.f_river, "Chu River")
        b:label(bb, 5, 4, 7, 5, self.f_river, "Han Border")
    else
        b:label(bb, 1, 4, 3, 5, self.f_river, "楚 河")
        b:label(bb, 5, 4, 7, 5, self.f_river, "漢 界")
    end
end

function XiangqiScreen:pieceFor(p)
    if self.labels == "letters" then
        return { kind = "disc", light = isRed(p), text = LETTERS[p:upper()], face = self.f_letter }
    end
    return { kind = "disc", light = isRed(p), text = CHINESE[p], face = self.f_cjk }
end

-- Marks of our own, readable on light and dark discs alike: a piece under attack (a
-- capture target, or a general in check) gets four wedges in the corners of its point; the
-- selected piece a ring with a gap around the disc.
local function markAttacked(b, bb, c, r)
    local cx, cy = b:center(c, r)
    local e, s = floor(b.cell * 0.5), max(4, floor(b.cell * 0.2))
    for _i, sx in ipairs({ -1, 1 }) do
        for _j, sy in ipairs({ -1, 1 }) do
            -- A right triangle with its corner at the corner of the point's cell.
            for k = 0, s - 1 do
                local len = s - k
                local y = cy + sy * (e - 1 - k)
                local x = (sx < 0) and (cx - e) or (cx + e - len)
                bb:paintRect(x, y, len, 1, Kit.BLACK)
            end
        end
    end
end

local function markSelected(b, bb, c, r)
    local cx, cy = b:center(c, r)
    bb:paintCircle(cx, cy, floor(b.cell * 0.54), Kit.BLACK, max(2, floor(b.cell * 0.06)))
end

function XiangqiScreen:paintMain(bb)
    local b = self.board
    -- Lessons are always seen from red's side.
    b.flipped = (not self.lesson) and ((self.human == "b") ~= (self.flip == true))
    b:paintBase(bb)
    local last = (not self.lesson) and self.moves[#self.moves]
    if self.lesson and self.lesson_move then last = self.lesson_move end
    if last then
        local c1, r1, c2, r2 = Engine.parse(last)
        b:mark(bb, c1, r1, "last")
        b:mark(bb, c2, r2, "last")
    end
    -- While the engine thinks it plays moves on its own board; draw the copy taken before.
    local view = self.thinker:busy() and self.view or nil
    for c = 0, 8 do
        for r = 0, 9 do
            local p
            if view then p = view[c * 10 + r] else p = Engine.piece_at(c, r) end
            if p then b:paintPiece(bb, c, r, self:pieceFor(p)) end
        end
    end
    local kc, kr
    if view then kc, kr = view.kc, view.kr else kc, kr = Engine.checked_general() end
    if kc then markAttacked(b, bb, kc, kr) end
    -- Targets of the selected piece; with "show all legal moves", every point any piece can
    -- reach while nothing is selected.
    local targets = self.targets
    if not self.selected and self:canMove() and (self:showAll() or (self.lesson and Lessons[self.lesson].show_all)) then
        targets = {}
        for _i, mv in ipairs(Engine.legal_moves()) do
            local _c1, _r1, c2, r2 = Engine.parse(mv)
            targets[pointName(c2, r2)] = mv
        end
    end
    for to in pairs(targets) do
        local c, r = pointCoords(to)
        if Engine.piece_at(c, r) then markAttacked(b, bb, c, r) else b:mark(bb, c, r, "target", false) end
    end
    if self.selected then markSelected(b, bb, pointCoords(self.selected)) end
end

-- Lines of text wrapped to a width.
local function wrap(face, text, width)
    local lines, line = {}, ""
    for word in text:gmatch("%S+") do
        local try = (line == "") and word or (line .. " " .. word)
        if line ~= "" and Kit.textWidth(face, try) > width then
            table.insert(lines, line)
            line = word
        else
            line = try
        end
    end
    if line ~= "" then table.insert(lines, line) end
    return lines
end

function XiangqiScreen:paintIdle(bb, rect)
    local m = self.m
    if self.lesson then
        local area = Kit.inner(m, rect)
        local lesson = Lessons[self.lesson]
        local y = area.y
        local text = lesson.text
        local feedback
        if self.lesson_state == "done" then feedback = "✓ " .. lesson.done
        elseif self.lesson_state == "wrong" then feedback = _("That move is legal, but not the task. Try again.") end
        for _i, line in ipairs(wrap(m.f_small, text, area.w)) do
            if y + m.small_h > area.y + area.h then break end
            Kit.drawText(bb, area.x, y, m.f_small, line, Kit.BLACK)
            y = y + m.small_h
        end
        if feedback then
            y = y + floor(m.pad / 2)
            for _i, line in ipairs(wrap(m.f_small, feedback, area.w - m.pad)) do
                if y + m.small_h > area.y + area.h then break end
                bb:paintRect(area.x - floor(m.pad / 2), y, Kit.textWidth(m.f_small, line) + m.pad, m.small_h, Kit.BLACK)
                Kit.drawText(bb, area.x, y, m.f_small, line, Kit.WHITE)
                y = y + m.small_h
            end
        end
        return
    end
    local tokens = {}
    for i, note in ipairs(self.notes) do
        if i % 2 == 1 then table.insert(tokens, { text = tostring((i + 1) / 2) .. ".", dim = true }) end
        table.insert(tokens, { text = note, inverted = (i == #self.notes) })
    end
    Kit.paintFlow(bb, m, rect, tokens, _("tap a piece to see where it can go"))
end

-- One line for the self-test log.
function XiangqiScreen:testSummary()
    local n = 0
    for _k in pairs(self.targets) do n = n + 1 end
    local cell = self.board.cell
    return string.format("%s | status=%s | selected=%s | targets=%d | cell=%dpx %.1fmm | moves=%s",
        self.lesson and ("lesson " .. self.lesson .. " " .. tostring(self.lesson_state)) or "play",
        tostring(self.status), tostring(self.selected), n, cell, cell * 25.4 / self.m.dpi,
        table.concat(self.notes, " "))
end

function XiangqiScreen:onShown()
    if not self.game_over and not self:humanToMove() then self:think() end
end

function XiangqiScreen:onClosing()
    self.thinker:cancel(Engine.stop)
    self:save()
end

---------------------------------------------------------------------------
-- Moves
---------------------------------------------------------------------------
function XiangqiScreen:canMove()
    if self.lesson then return self.lesson_state ~= "done" end
    return not (self.thinker:busy() or self.game_over) and self:humanToMove()
end

function XiangqiScreen:applyMove(mv)
    local note = Engine.notation(mv)
    if not Engine.play(mv) then return false end
    table.insert(self.moves, mv)
    table.insert(self.notes, note)
    self:clearSelection()
    self:updateStatus()
    self:save()
    self:refresh("move")
    return true
end

function XiangqiScreen:playHuman(mv)
    if not self:canMove() then return end
    if self:applyMove(mv) and not self.game_over and not self:humanToMove() then self:think() end
end

-- The position as it stands, for drawing while the engine searches its own board.
function XiangqiScreen:snapshot()
    local view = {}
    for c = 0, 8 do
        for r = 0, 9 do view[c * 10 + r] = Engine.piece_at(c, r) end
    end
    view.kc, view.kr = Engine.checked_general()
    return view
end

function XiangqiScreen:think()
    local lv = LEVELS[self.level]
    self.view = self:snapshot()
    self.thinker:start(function(yield)
        return Engine.think{ movetime = lv.movetime, depth = lv.depth, random = lv.random, yield = yield }
    end, function(ok, mv)
        self:updateStatus()
        if ok and mv then self:applyMove(mv) else self:refresh("status") end
    end)
    self:updateStatus()
    self:refresh("status")
end

function XiangqiScreen:undo()
    self.thinker:cancel(Engine.stop)
    -- Against the computer, go back to the last position where it was your move.
    repeat
        if #self.moves == 0 then break end
        Engine.undo()
        table.remove(self.moves)
        table.remove(self.notes)
    until self.human == "both" or Engine.side_to_move() == self.human
    self:clearSelection()
    self:updateStatus()
    self:save()
    self:refresh("move")
    if not self.game_over and not self:humanToMove() then self:think() end
end

function XiangqiScreen:newGame(human)
    self.thinker:cancel(Engine.stop)
    if human then self.human = human end
    self:loadGame({})
    self:save()
    self.since_flash = 0
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    if not self:humanToMove() then self:think() end
end

---------------------------------------------------------------------------
-- Learn mode
---------------------------------------------------------------------------
function XiangqiScreen:relayout()
    self:layout()
    self:fitBoard()
    self.since_flash = 0
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
end

function XiangqiScreen:startLesson(i)
    self.thinker:cancel(Engine.stop)
    local entering = not self.lesson
    self.lesson = max(1, min(#Lessons, i))
    self.lesson_state, self.lesson_move = nil, nil
    local lesson = Lessons[self.lesson]
    Engine.set_fen(lesson.fen)
    self:clearSelection()
    if lesson.focus then self:select(lesson.focus) end
    if entering then self:relayout() else self:refresh("status") end
end

function XiangqiScreen:endLesson()
    self.lesson, self.lesson_state, self.lesson_move = nil, nil, nil
    self:loadGame(self.moves)
    self:relayout()
    if not self.game_over and not self:humanToMove() then self:think() end
end

function XiangqiScreen:tryLessonMove(mv)
    local goal = Lessons[self.lesson].goal
    local ok
    if goal.to then
        local _c1, _r1, c2, r2 = Engine.parse(mv)
        ok = pointName(c2, r2) == goal.to
        if ok then Engine.play(mv) end
    else
        Engine.play(mv)
        ok = goal.any or (goal.mate and Engine.status() == "checkmate")
        if not ok then Engine.undo() end
    end
    self:clearSelection()
    if ok then
        self.lesson_state, self.lesson_move = "done", mv
    else
        self.lesson_state = "wrong"
        local focus = Lessons[self.lesson].focus
        if focus then self:select(focus) end
    end
    self:refresh("status")
end

function XiangqiScreen:openLearnMenu()
    local rows, row = {}, {}
    for i, lesson in ipairs(Lessons) do
        table.insert(row, { text = i .. ". " .. lesson.title, callback = function() self:startLesson(i) end })
        if #row == 2 then table.insert(rows, row); row = {} end
    end
    if #row > 0 then table.insert(rows, row) end
    self:openMenu(_("Learn Xiangqi"), rows)
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function XiangqiScreen:onTapMain(x, y)
    local c, r = self.board:hit(x, y)
    if not c or not self:canMove() then return end
    local name = pointName(c, r)
    local mv = self.targets[name]
    if mv then
        if self.lesson then self:tryLessonMove(mv) else self:playHuman(mv) end
        return
    end
    local p = Engine.piece_at(c, r)
    local mine = p and (isRed(p) == (Engine.side_to_move() == "w"))
    if mine and name ~= self.selected then
        self:select(name)
    else
        self:clearSelection()
    end
    if self.lesson_state == "wrong" then self.lesson_state = nil end
    self:refresh("select")
end

function XiangqiScreen:onHint(id)
    if id == "undo" then self:undo()
    elseif id == "learn" then self:openLearnMenu()
    elseif id == "menu" then self:openGameMenu()
    elseif id == "prev" then self:startLesson(self.lesson - 1)
    elseif id == "next" then self:startLesson(self.lesson + 1)
    elseif id == "again" then self:startLesson(self.lesson)
    elseif id == "exit" then self:endLesson() end
end

function XiangqiScreen:onPrompt()
    if not self.lesson then self:openGameMenu() end
end

-- Page buttons: lessons forward and back; in a game, back undoes.
function XiangqiScreen:onPageIdle(dir)
    if self.lesson then
        self:startLesson(self.lesson + dir)
    elseif dir < 0 then
        self:undo()
    end
end

function XiangqiScreen:openGameMenu()
    local function level(i)
        return { text = ((i == self.level) and "● " or "○ ") .. LEVELS[i].label, callback = function()
            self.level = i
            self:save()
            self:refresh("status")
        end }
    end
    local function labels(id, text)
        return { text = ((self.labels == id) and "● " or "○ ") .. text, callback = function()
            self.labels = id
            self:save()
            self:refresh("select")
        end }
    end
    self:openMenu(_("Xiangqi"), {
        { { text = _("New game as red"), callback = function() self:newGame("w") end },
          { text = _("New game as black"), callback = function() self:newGame("b") end } },
        { { text = _("New game, two players"), callback = function() self:newGame("both") end } },
        { level(1), level(2), level(3) },
        { labels("chinese", "帥 仕 相 傌 俥 炮 兵"), labels("letters", "K A E H R C P") },
        { { text = (self:showAll() and "● " or "○ ") .. _("Show all legal moves"), callback = function()
            self.show_all_setting = not self:showAll()
            self:save()
            self:refresh("select")
        end },
          { text = _("Flip board"), callback = function()
            self.flip = not self.flip
            self:save()
            self:refresh("select")
        end } },
        { { text = _("Learn: lessons"), callback = function() self:openLearnMenu() end },
          { text = _("Back to Afterword"), callback = function() self:onClose() end } },
    })
end

return XiangqiScreen
