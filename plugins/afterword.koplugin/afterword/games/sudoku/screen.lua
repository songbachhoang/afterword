--[[--
Sudoku on the shared Afterword screen kit.

Tap a cell, then numbers on the pad below the grid. Each tap toggles that number in the
cell: one number is the answer (big), two or more are pencil marks (small, 1 top-left to
9 bottom-right). Hints explain the next logical step, one part per tap.
--]]

local Geom = require("ui/geometry")
local RenderText = require("ui/rendertext")
local UIManager = require("ui/uimanager")
local bit = require("bit")
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Board = require("afterword/ui/board")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Thinker = require("afterword/ui/thinker")
local Logic = require("afterword/games/sudoku/logic")

local floor, max, min = math.floor, math.max, math.min

-- Hint wording comes from the logic module in English; translate it here.
for k, v in pairs(Logic.TEXT) do Logic.TEXT[k] = _(v) end
for k, v in pairs(Logic.NAMES) do Logic.NAMES[k] = _(v) end
for k, v in ipairs(Logic.BOX_NAMES) do Logic.BOX_NAMES[k] = _(v) end

local SANS = "noto/NotoSans-Regular.ttf"
local SANS_BOLD = "noto/NotoSans-Bold.ttf"
local LEVELS = Logic.LEVELS      -- gentle, easy, medium, hard, expert
local LEVEL_LABEL = {
    gentle = _("gentle"), easy = _("easy"), medium = _("medium"), hard = _("hard"), expert = _("expert"),
}
local UNDO_LIMIT = 300        -- undo entries kept (each is a cell and its previous marks)

local function formatDuration(s)
    s = max(0, floor(s or 0))
    if s < 60 then return string.format(_("%d s"), s) end
    local m = floor(s / 60 + 0.5)
    if m < 60 then return string.format(_("%d min"), m) end
    return string.format(_("%d h %02d min"), floor(m / 60), m % 60)
end

-- Draws a glyph's bitmap centred on (cx, cy): digits sit right in the middle of their cell.
local function paintDigit(bb, face, d, cx, cy, color)
    local g = RenderText:getGlyph(face, 0x30 + d)
    if not (g and g.bb) then return end
    local w, h = g.bb:getWidth(), g.bb:getHeight()
    bb:colorblitFrom(g.bb, cx - floor(w / 2), cy - floor(h / 2), 0, 0, w, h, color or Kit.BLACK)
end

-- Splits text into lines no wider than w; nil when it needs more than max_lines.
local function wrap(face, text, w, max_lines)
    local lines, line = {}, ""
    for word in text:gmatch("%S+") do
        local try = (line == "") and word or (line .. " " .. word)
        if Kit.textWidth(face, try) <= w or line == "" then
            line = try
        else
            table.insert(lines, line)
            line = word
        end
    end
    if line ~= "" then table.insert(lines, line) end
    if #lines > max_lines then return nil end
    return lines
end

local SudokuScreen = BaseScreen:extend{
    name = "afterword_sudoku",
    app_title = "afterword · sudoku",
    main_aspect = 1,
}

function SudokuScreen:setup()
    self.store = Store.open("sudoku")
    self.level = self.store:readSetting("level") or "easy"
    self.board = Board.new{ cols = 9, rows = 9, kind = "squares" }
    self.board:fit(self.main)
    local cell = self.board.cell
    self.f_given = Kit.face(SANS_BOLD, cell * 0.66)
    self.f_answer = Kit.face(SANS, cell * 0.66)
    self.f_pencil = Kit.face(SANS, cell * 0.28)
    self.thinker = Thinker.new(120)
    self.wrong = {}
    self.version = 0
    self:layoutPad()
    self:load()
end

-- The number pad fills the results panel: 1-9 on the first row, erase under 8 and 9, and
-- the message (instructions, hints) beside erase.
function SudokuScreen:layoutPad()
    local m = self.m
    local area = Kit.inner(m, self.results_panel)
    local gap = m.pad
    local kw = floor((area.w - 8 * gap) / 9)
    local kh = max(m.tap, min(floor((area.h - gap) / 2), floor(m.tap * 1.3)))
    local x0 = area.x + floor((area.w - (9 * kw + 8 * gap)) / 2)
    self.keys = {}
    for d = 1, 9 do
        table.insert(self.keys, { id = d, rect = Geom:new{ x = x0 + (d - 1) * (kw + gap), y = area.y, w = kw, h = kh } })
    end
    local y2 = area.y + kh + gap
    local ex = x0 + 7 * (kw + gap)
    table.insert(self.keys, { id = "erase", rect = Geom:new{ x = ex, y = y2, w = 2 * kw + gap, h = kh } })
    self.msg_rect = Geom:new{ x = x0, y = y2, w = ex - x0 - 2 * gap, h = area.y + area.h - y2 }
    self.f_key = Kit.face(SANS_BOLD, kh * 0.6)
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
function SudokuScreen:load()
    local g = self.store:readSetting("game")
    local puzzle = g and g.puzzle and Logic.parse(g.puzzle)
    local solution = g and g.solution and Logic.parse(g.solution)
    if puzzle and solution then
        self.puzzle, self.solution = puzzle, solution
        self.marks = {}
        for i = 1, 81 do self.marks[i] = (g.marks and g.marks[i]) or 0 end
        self.undo_stack = {}
        for k, v in ipairs(g.undo or {}) do self.undo_stack[k] = v end
        self.elapsed = g.elapsed or 0
        self.done, self.done_time = g.done or false, g.done_time
        self.game_level = g.level or self.level
        self.sel = g.sel
        if self.sel and not self:editable(self.sel) then self.sel = nil end
    else
        self.puzzle = nil
    end
    self.session_start = os.time()
    self:updateStatus()
end

function SudokuScreen:save()
    self.store:saveSetting("level", self.level)
    if self.puzzle then
        self.store:saveSetting("game", {
            puzzle = Logic.format(self.puzzle), solution = Logic.format(self.solution),
            marks = self.marks, undo = self.undo_stack, elapsed = self:playTime(),
            done = self.done, done_time = self.done_time, level = self.game_level, sel = self.sel,
        })
    end
    self.store:flush()
end

-- Seconds spent on this puzzle, counting earlier sessions; the clock stops while asleep.
function SudokuScreen:playTime()
    if self.done then return self.done_time or self.elapsed or 0 end
    local now = self.paused and 0 or (os.time() - (self.session_start or os.time()))
    return (self.elapsed or 0) + max(0, now)
end

function SudokuScreen:given(i) return self.puzzle and self.puzzle[i] ~= 0 end
function SudokuScreen:editable(i) return self.puzzle ~= nil and not self.done and i ~= nil and self.puzzle[i] == 0 end

-- The number shown big in cell i (a given, or an answer), or nil.
function SudokuScreen:value(i)
    if not self.puzzle then return nil end
    if self.puzzle[i] ~= 0 then return self.puzzle[i] end
    return Logic.single(self.marks[i])
end

function SudokuScreen:values()
    local out = {}
    for i = 1, 81 do out[i] = self:value(i) or 0 end
    return out
end

function SudokuScreen:left()
    local n = 0
    for i = 1, 81 do if not self:value(i) then n = n + 1 end end
    return n
end

function SudokuScreen:updateStatus()
    if self.thinker:busy() then
        self.status = string.format(_("making a %s puzzle…"), LEVEL_LABEL[self.generating] or "")
    elseif not self.puzzle then
        self.status = _("open the menu for a new puzzle")
    elseif self.done then
        self.status = string.format(_("solved in %s"), formatDuration(self.done_time))
    else
        local left = self:left()
        self.status = (left == 1) and _("1 cell to go") or string.format(_("%d cells to go"), left)
    end
end

-- A message under the status for this one change (check results, hint parts); cleared by
-- the next edit.
function SudokuScreen:say(status, msg)
    self.status, self.msg = status, msg
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
function SudokuScreen:promptText() return self.status end
function SudokuScreen:idleTitle() return self.tip and _("hint") or _("numbers") end

function SudokuScreen:hint()
    local level = self.puzzle and self.game_level or self.level
    return (LEVEL_LABEL[level] or ""):upper(), {
        { id = "undo", text = _("undo") }, { id = "hint", text = _("hint") },
        { id = "check", text = _("check") }, { id = "menu", text = _("menu") },
    }
end

function SudokuScreen:focusDigit()
    if self.sel then return self:value(self.sel) end
    return self.focus
end

function SudokuScreen:hintPart()
    if self.tip and self.tip_version == self.version then return self.tip.parts[self.tip_stage] end
end

function SudokuScreen:paintMain(bb)
    local b = self.board
    local cell = b.cell
    bb:paintRect(b.x0, b.y0, b.w, b.h, Kit.WHITE)
    local part = self:hintPart()
    if self.puzzle then
        local focus = self:focusDigit()
        for i = 1, 81 do
            local r, c = Logic.rowCol(i)
            local x, y = b:topLeft(c - 1, 9 - r)
            local color
            if i == self.sel then
                color = Kit.MID
            elseif (part and part.shade[i]) or (focus and self:value(i) == focus) then
                color = Kit.LIGHT
            end
            if color then bb:paintRect(x, y, cell, cell, color) end
        end
    end
    -- Lines: thin between cells, thick between boxes and around the grid.
    local thin, thick = max(1, floor(cell / 45)), max(3, floor(cell / 14))
    for k = 1, 8 do
        local w = (k % 3 == 0) and thick or thin
        bb:paintRect(b.x0 + k * cell - floor(w / 2), b.y0, w, b.h, Kit.BLACK)
        bb:paintRect(b.x0, b.y0 + k * cell - floor(w / 2), b.w, w, Kit.BLACK)
    end
    bb:paintBorder(b.x0, b.y0, b.w, b.h, thick, Kit.BLACK)
    if not self.puzzle then return end
    local inset = floor(cell * 0.08)
    local sub = (cell - 2 * inset) / 3
    for i = 1, 81 do
        local r, c = Logic.rowCol(i)
        local x, y = b:topLeft(c - 1, 9 - r)
        local cx, cy = x + floor(cell / 2), y + floor(cell / 2)
        if self.puzzle[i] ~= 0 then
            paintDigit(bb, self.f_given, self.puzzle[i], cx, cy)
        else
            local digits = Logic.digits(self.marks[i])
            if #digits == 1 then
                paintDigit(bb, self.f_answer, digits[1], cx, cy)
            else
                for _i, d in ipairs(digits) do
                    local px = x + inset + floor(((d - 1) % 3 + 0.5) * sub)
                    local py = y + inset + floor((floor((d - 1) / 3) + 0.5) * sub)
                    paintDigit(bb, self.f_pencil, d, px, py)
                end
            end
        end
        if self.wrong[i] then b:mark(bb, c - 1, 9 - r, "check") end
    end
    if part then
        local w = max(2, floor(cell / 18))
        for _i, i in ipairs(part.frame or {}) do
            local r, c = Logic.rowCol(i)
            local x, y = b:topLeft(c - 1, 9 - r)
            bb:paintBorder(x + w, y + w, cell - 2 * w, cell - 2 * w, w, Kit.BLACK)
        end
    end
    if self.sel then
        local r, c = Logic.rowCol(self.sel)
        b:mark(bb, c - 1, 9 - r, "selected")
    end
end

function SudokuScreen:paintIdle(bb)
    local m = self.m
    local sel_mask = self:editable(self.sel) and self.marks[self.sel] or 0
    local placed = {}
    if self.puzzle then
        for i = 1, 81 do
            local v = self:value(i)
            if v then placed[v] = (placed[v] or 0) + 1 end
        end
    end
    for _i, k in ipairs(self.keys) do
        local r = k.rect
        if k.id == "erase" then
            bb:paintBorder(r.x, r.y, r.w, r.h, m.bw, Kit.BLACK)
            Kit.drawCentered(bb, r.x + floor(r.w / 2), r.y + floor(r.h / 2), m.f_body, _("erase"), Kit.BLACK)
        else
            local on = bit.band(sel_mask, Logic.BIT[k.id]) ~= 0
            if on then
                bb:paintRect(r.x, r.y, r.w, r.h, Kit.BLACK)
            else
                bb:paintBorder(r.x, r.y, r.w, r.h, m.bw, Kit.BLACK)
            end
            -- A number already in all nine places is dimmed.
            local color = on and Kit.WHITE or (((placed[k.id] or 0) >= 9) and Kit.MID or Kit.BLACK)
            paintDigit(bb, self.f_key, k.id, r.x + floor(r.w / 2), r.y + floor(r.h / 2), color)
        end
    end
    -- The message: the biggest font it fits in.
    local part = self:hintPart()
    local text = (part and part.text) or self.msg or (self.done and _("Well done! Open the menu for a new puzzle."))
        or _("Tap a number to add or remove it. Two or more numbers are pencil marks.")
    local r = self.msg_rect
    for _i, face in ipairs({ m.f_body, m.f_small }) do
        local lh = Kit.lineHeight(face)
        local n = max(1, floor(r.h / lh))
        local lines = wrap(face, text, r.w, n)
        if lines or face == m.f_small then
            lines = lines or wrap(face, text, r.w, 99)
            local top = r.y + max(0, floor((min(r.h, n * lh) - min(#lines, n) * lh) / 2))
            for li = 1, min(#lines, n) do
                Kit.drawText(bb, r.x, top + (li - 1) * lh, face, lines[li], Kit.BLACK, r.w)
            end
            break
        end
    end
end

-- One line for the self-test log.
function SudokuScreen:testSummary()
    local answers, pencil, wrong = 0, 0, 0
    if self.puzzle then
        for i = 1, 81 do
            local n = Logic.count(self.marks[i])
            if n == 1 then answers = answers + 1 elseif n > 1 then pencil = pencil + 1 end
            if self.wrong[i] then wrong = wrong + 1 end
        end
    end
    local part = self:hintPart()
    return string.format("status=%s | level=%s | sel=%s | answers=%d | pencil=%d | wrong=%d | hint=%s | done=%s",
        tostring(self.status), tostring(self.game_level), tostring(self.sel), answers, pencil, wrong,
        part and (self.tip.kind .. " " .. self.tip_stage .. "/" .. #self.tip.parts) or "-", tostring(self.done))
end

function SudokuScreen:onShown()
    if not self.puzzle then self:newGame(self.level) end
end

function SudokuScreen:onClosing()
    self.thinker:cancel(function() self.stop_gen = true end)
    self:save()
end

function SudokuScreen:onSuspend()
    self.elapsed, self.paused = self:playTime(), true
end

function SudokuScreen:onResume()
    self.session_start, self.paused = os.time(), false
end

---------------------------------------------------------------------------
-- Changes
---------------------------------------------------------------------------
-- Sets cell i's marks, remembering the old ones for undo.
function SudokuScreen:setMarks(i, mask)
    if self.marks[i] == mask then return end
    table.insert(self.undo_stack, i)
    table.insert(self.undo_stack, self.marks[i])
    while #self.undo_stack > 2 * UNDO_LIMIT do
        table.remove(self.undo_stack, 1)
        table.remove(self.undo_stack, 1)
    end
    self.marks[i] = mask
    self:changed(i)
end

function SudokuScreen:changed(i)
    self.version = self.version + 1
    self.wrong[i] = nil
    self.tip, self.msg = nil, nil
    if self:left() == 0 then
        local right = true
        for k = 1, 81 do
            if self:value(k) ~= self.solution[k] then right = false break end
        end
        if right then
            self.done_time = self:playTime()
            self.done, self.sel = true, nil
        end
    end
    self:updateStatus()
    if self:left() == 0 and not self.done then
        self:say(_("every cell is filled, but some don't fit"), _("Tap check to circle the wrong ones."))
    end
    self:save()
    self:refresh(self.done and "all" or "move")
end

function SudokuScreen:toggle(d)
    if not self:editable(self.sel) then
        if self.puzzle and not self.done then
            self:say(_("tap an empty cell first"))
            self:refresh("status")
        end
        return
    end
    self:setMarks(self.sel, bit.bxor(self.marks[self.sel], Logic.BIT[d]))
end

function SudokuScreen:erase()
    if self:editable(self.sel) then self:setMarks(self.sel, 0) end
end

function SudokuScreen:undo()
    if self.thinker:busy() or self.done then return end
    local n = #self.undo_stack
    if n < 2 then return end
    local i, mask = self.undo_stack[n - 1], self.undo_stack[n]
    self.undo_stack[n], self.undo_stack[n - 1] = nil, nil
    self.marks[i] = mask
    self.sel = i
    self:changed(i)
end

-- Circles every answer that doesn't match the solution.
function SudokuScreen:check()
    if not self.puzzle or self.done or self.thinker:busy() then return end
    self.wrong = {}
    local n = 0
    for i = 1, 81 do
        local v = self:value(i)
        if v and v ~= self.solution[i] then self.wrong[i], n = true, n + 1 end
    end
    self.tip = nil
    if n == 0 then
        self:say(_("no mistakes so far"), string.format(_("All your answers fit. %d cells to go."), self:left()))
    else
        self:say((n == 1) and _("1 wrong answer, circled") or string.format(_("%d wrong answers, circled"), n),
            _("Tap a circled cell and erase it, or use undo."))
    end
    self:refresh("status")
end

-- Hint: the first tap finds the next step and shows its first part; further taps show the
-- following parts while nothing on the grid changes.
function SudokuScreen:askHint()
    if not self.puzzle or self.done or self.thinker:busy() then return end
    if self.tip and self.tip_version == self.version and self.tip_stage < #self.tip.parts then
        self.tip_stage = self.tip_stage + 1
    else
        self.tip = Logic.hint(self:values(), self.solution)
        if not self.tip then return end
        self.tip_stage, self.tip_version = 1, self.version
    end
    self.sel = self.tip.cell
    local name = Logic.NAMES[self.tip.parts[self.tip_stage].kind or self.tip.kind] or ""
    local status = string.format(_("hint · %s"), name)
    if #self.tip.parts > 1 then
        status = status .. string.format(" · %d/%d", self.tip_stage, #self.tip.parts)
    end
    self.status, self.msg = status, nil
    self:refresh("status")
end

function SudokuScreen:startPuzzle(puzzle, solution, level)
    self.puzzle, self.solution, self.game_level = puzzle, solution, level
    self.marks, self.undo_stack, self.wrong = {}, {}, {}
    for i = 1, 81 do self.marks[i] = 0 end
    self.elapsed, self.session_start, self.paused = 0, os.time(), false
    self.done, self.done_time = false, nil
    self.tip, self.msg, self.focus = nil, nil, nil
    self.version = self.version + 1
    self.sel = nil
    for i = 1, 81 do
        if puzzle[i] == 0 then self.sel = i break end
    end
    self:updateStatus()
    self:save()
end

function SudokuScreen:newGame(level)
    if self.thinker:busy() then return end
    self.level = level or self.level
    self.generating, self.stop_gen = self.level, false
    self.thinker:start(function(yield)
        return { Logic.generate(self.generating, { yield = yield, stopped = function() return self.stop_gen end }) }
    end, function(ok, res)
        if ok and res and res[1] then
            self:startPuzzle(res[1], res[2], self.generating)
        end
        self:updateStatus()
        self.since_flash = 0
        UIManager:setDirty(self, function() return "flashui", self.dimen end)
    end)
    self:updateStatus()
    self:save()
    self:refresh("status")
end

function SudokuScreen:restart()
    if not self.puzzle then return end
    self:startPuzzle(self.puzzle, self.solution, self.game_level)
    self:refresh("all")
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function SudokuScreen:onTap(arg, ges)
    local p = ges.pos
    if self.results_panel and p:intersectWith(self.results_panel) then
        for _i, k in ipairs(self.keys) do
            if p:intersectWith(k.rect) then
                if not self.thinker:busy() then
                    if k.id == "erase" then self:erase() else self:toggle(k.id) end
                end
                return true
            end
        end
        return true
    end
    return BaseScreen.onTap(self, arg, ges)
end

-- Tapping an empty cell selects it; tapping a given only lights up the same numbers.
function SudokuScreen:onTapMain(x, y)
    if not self.puzzle or self.thinker:busy() or self.done then return end
    local c, r = self.board:hit(x, y)
    if not c then return end
    local i = Logic.index(9 - r, c + 1)
    if self:given(i) then
        self.sel, self.focus = nil, self.puzzle[i]
    else
        self.sel, self.focus = i, nil
    end
    self:refresh("select")
end

-- Page buttons: forward to the next empty cell, back to the previous one.
function SudokuScreen:onPageIdle(dir)
    if not self.puzzle or self.done or self.thinker:busy() then return end
    local start = self.sel or ((dir > 0) and 0 or 82)
    for step = 1, 81 do
        local i = (start - 1 + dir * step) % 81 + 1
        if self.puzzle[i] == 0 and not self:value(i) then
            self.sel, self.focus = i, nil
            self:refresh("select")
            return
        end
    end
end

function SudokuScreen:onPrompt()
    self:openGameMenu()
end

function SudokuScreen:onHint(id)
    if id == "undo" then self:undo()
    elseif id == "hint" then self:askHint()
    elseif id == "check" then self:check()
    elseif id == "menu" then self:openGameMenu() end
end

function SudokuScreen:openGameMenu()
    -- One full-width row per difficulty: five squeezed into one row are too small to tap on
    -- e-ink. The current level is marked with a filled dot.
    local rows = {}
    for _i, level in ipairs(LEVELS) do
        table.insert(rows, { { text = ((level == self.level) and "● " or "○ ") .. LEVEL_LABEL[level],
            callback = function() self:newGame(level) end } })
    end
    table.insert(rows, { { text = _("Start this puzzle again"), callback = function() self:restart() end } })
    table.insert(rows, { { text = _("Back to Afterword"), callback = function() self:onClose() end } })
    self:openMenu(_("New sudoku"), rows)
end

return SudokuScreen
