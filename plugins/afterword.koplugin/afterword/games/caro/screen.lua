--[[--
Gomoku (five in a row) on a 15×15 board, against the Afterword computer or for two players.

Tapping: the full board's points are about 5.6 mm apart on a Libra 2, too close to hit
reliably, so a tap on the full board zooms in: the 7×7 points around the tap fill the
board panel (about 12 mm apart) and a tap there places the stone. The view then stays
zoomed, because a game of gomoku stays in one area: after the computer replies the window
slides to keep both last stones in view, so each move is one tap. The map panel below
always shows the whole board with a frame around the zoomed part; tapping the map moves
the frame there. "board" in the hint bar goes back to the full board.

Page buttons move a cursor over the empty points of the zoomed part (reading order),
and "place" in the hint bar plays it. Arrow keys and Press do the same where present.
--]]

local Device = require("device")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local time = require("ui/time")
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Board = require("afterword/ui/board")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Thinker = require("afterword/ui/thinker")
local AI = require("afterword/games/caro/ai")

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local N = AI.N
local Z = 7                  -- the zoomed view shows Z×Z points
local STARS = { { 3, 3 }, { 11, 3 }, { 7, 7 }, { 3, 11 }, { 11, 11 } }
local LEVELS = { _("easy"), _("medium"), _("hard") }

local function clamp(v, lo, hi) return max(lo, min(hi, v)) end

-- A thick line from (x1, y1) to (x2, y2), in any direction.
local function thickLine(bb, x1, y1, x2, y2, w, color)
    local h = floor(w / 2)
    local n = max(abs(x2 - x1), abs(y2 - y1))
    if n == 0 then
        bb:paintRect(x1 - h, y1 - h, w, w, color)
        return
    end
    for k = 0, n do
        bb:paintRect(floor(x1 + (x2 - x1) * k / n + 0.5) - h, floor(y1 + (y2 - y1) * k / n + 0.5) - h, w, w, color)
    end
end

-- X for the first player, O for the second, centred on a grid point. `clear` blanks the grid
-- under the mark; `inverted` draws it white on black (the winning five).
local function paintMark(bb, cx, cy, size, is_o, opts)
    opts = opts or {}
    local half = floor(size / 2)
    local color = Kit.BLACK
    if opts.inverted then
        bb:paintRect(cx - half, cy - half, size, size, Kit.BLACK)
        color = Kit.WHITE
    elseif opts.clear then
        bb:paintRect(cx - half, cy - half, size, size, Kit.WHITE)
    end
    local w = max(1, floor(size * 0.12 + 0.5))
    local r = floor(size * 0.32)
    if is_o then
        bb:paintCircle(cx, cy, r + floor(w / 2), color, w)
    else
        thickLine(bb, cx - r, cy - r, cx + r, cy + r, w, color)
        thickLine(bb, cx - r, cy + r, cx + r, cy - r, w, color)
    end
end

local function markName(v) return (v == AI.WHITE) and "O" or "X" end

local CaroScreen = BaseScreen:extend{
    name = "afterword_caro",
    app_title = "afterword · gomoku",
    main_aspect = 1,
}

function CaroScreen:setup()
    self.store = Store.open("caro")
    self.level = self.store:readSetting("level") or 2
    self.human = self.store:readSetting("human") or "b"       -- "b", "w" or "both"
    self.rule_block2 = self.store:readSetting("rule_block2") or false
    local block2 = self.store:readSetting("block2")
    if block2 == nil then block2 = self.rule_block2 end
    self.game = AI.newGame{ block2 = block2 }
    for _i, m in ipairs(self.store:readSetting("moves") or {}) do
        if not self.game:play(m) then break end
    end
    local z = self.store:readSetting("zoom")
    if type(z) == "table" and z[1] then self.zoom = { c = clamp(z[1], 0, N - Z), r = clamp(z[2], 0, N - Z) } end

    self.full = Board.new{ cols = N, rows = N, kind = "points" }
    self.full:fit(self.main)
    self.zb = Board.new{ cols = Z, rows = Z, kind = "points" }
    self.zb:fit(self.main)
    self.board = self.zoom and self.zb or self.full
    self.thinker = Thinker.new(120)
    self:layoutMap()

    if Device:hasKeys() and self.key_events then
        self.key_events.CaroUp = { { "Up" } }
        self.key_events.CaroDown = { { "Down" } }
        self.key_events.CaroLeft = { { "Left" } }
        self.key_events.CaroRight = { { "Right" } }
        self.key_events.CaroPress = { { "Press" } }
    end
    self:updateStatus()
end

-- The map: the whole board in miniature on the left of the results panel, notes on the right.
function CaroScreen:layoutMap()
    local m = self.m
    local area = Kit.inner(m, self.results_panel)
    local cell = max(3, floor(min(area.h, area.w * 0.42) / N))
    local size = cell * N
    self.map_cell = cell
    self.map = Geom:new{ x = area.x, y = area.y + floor((area.h - size) / 2), w = size, h = size }
    local tx = self.map.x + size + 3 * m.pad
    self.map_text = Geom:new{ x = tx, y = area.y, w = area.x + area.w - tx, h = area.h }
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
function CaroScreen:humanColor()
    if self.human == "b" then return AI.BLACK elseif self.human == "w" then return AI.WHITE end
end

function CaroScreen:humanToMove()
    return self.human == "both" or self.game:toMove() == self:humanColor()
end

function CaroScreen:updateStatus()
    local g = self.game
    if g.winner == 0 then
        self.status = _("draw · the board is full")
    elseif g.winner then
        if self.human == "both" then
            self.status = (g.winner == AI.BLACK) and _("X wins · five in a row") or _("O wins · five in a row")
        else
            self.status = (g.winner == self:humanColor()) and _("you win · five in a row") or _("afterword wins · five in a row")
        end
    elseif self.thinker:busy() then
        self.status = (g:toMove() == AI.BLACK) and _("X's turn · afterword is thinking…")
            or _("O's turn · afterword is thinking…")
    elseif self.human == "both" then
        self.status = (g:toMove() == AI.BLACK) and _("X's turn") or _("O's turn")
    else
        local turn = (g:toMove() == AI.BLACK) and _("your turn · X") or _("your turn · O")
        self.status = turn .. " · " .. (self.zoom and _("tap a point") or _("tap where to play"))
    end
end

function CaroScreen:save()
    self.store:saveSetting("moves", self.game.moves)
    self.store:saveSetting("level", self.level)
    self.store:saveSetting("human", self.human)
    self.store:saveSetting("block2", self.game.block2)
    self.store:saveSetting("rule_block2", self.rule_block2)
    if self.zoom then
        self.store:saveSetting("zoom", { self.zoom.c, self.zoom.r })
    else
        self.store:delSetting("zoom")
    end
    self.store:flush()
end

function CaroScreen:lastMove()
    return self.game.moves[#self.game.moves]
end

---------------------------------------------------------------------------
-- Zoom
---------------------------------------------------------------------------
function CaroScreen:setZoom(z)
    self.zoom = z
    self.board = z and self.zb or self.full
    self:updateStatus()
end

-- Zoom in on the window centred on (c, r), kept inside the board.
function CaroScreen:zoomAt(c, r)
    local h = floor(Z / 2)
    self:setZoom({ c = clamp(c - h, 0, N - Z), r = clamp(r - h, 0, N - Z) })
end

function CaroScreen:zoomAround()
    local last = self:lastMove()
    if last then self:zoomAt(AI.coords(last)) else self:zoomAt(7, 7) end
end

function CaroScreen:inWindow(c, r)
    local z = self.zoom
    return z and c >= z.c and c < z.c + Z and r >= z.r and r < z.r + Z
end

-- In the window and not on its edge, unless that edge is the board's edge.
function CaroScreen:comfortable(c, r)
    local z = self.zoom
    if not self:inWindow(c, r) then return false end
    local lo_c, hi_c = z.c + ((z.c > 0) and 1 or 0), z.c + Z - 1 - ((z.c + Z < N) and 1 or 0)
    local lo_r, hi_r = z.r + ((z.r > 0) and 1 or 0), z.r + Z - 1 - ((z.r + Z < N) and 1 or 0)
    return c >= lo_c and c <= hi_c and r >= lo_r and r <= hi_r
end

-- After a move: slide the window so the move (and the one before, when they fit) stay in view.
function CaroScreen:follow(i, prev)
    if not self.zoom then return end
    local c, r = AI.coords(i)
    if self:comfortable(c, r) then return end
    if prev then
        local pc, pr = AI.coords(prev)
        if abs(pc - c) < Z - 1 and abs(pr - r) < Z - 1 then
            self:zoomAt(floor((c + pc) / 2 + 0.5), floor((r + pr) / 2 + 0.5))
            return
        end
    end
    self:zoomAt(c, r)
end

-- Screen position of point (c, r) in the current view, or nil when it is not shown.
function CaroScreen:pointXY(c, r)
    if self.zoom then
        if not self:inWindow(c, r) then return nil end
        return self.zb:center(c - self.zoom.c, r - self.zoom.r)
    end
    return self.full:center(c, r)
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
function CaroScreen:promptText() return self.status end

function CaroScreen:promptRight()
    local n = #self.game.moves
    if n == 0 then return nil end
    return "move " .. n
end

function CaroScreen:mainTitle()
    if self.human == "both" then return _("two players") end
    return (self.human == "b") and _("you play X") or _("you play O")
end

function CaroScreen:mainRight()
    local z = self.zoom
    if not z then return nil end
    return string.format("%s–%s · %d–%d", string.char(97 + z.c), string.char(97 + z.c + Z - 1), z.r + 1, z.r + Z)
end

local function ruleName(block2) return block2 and _("no blocked fives") or _("five or more") end

function CaroScreen:idleTitle() return _("map") end
function CaroScreen:idleRight() return ruleName(self.game.block2) end

function CaroScreen:hint()
    local badge = (self.human == "both") and _("2 PLAYERS") or LEVELS[self.level]:upper()
    local items = {}
    if self.pt and not self.game.winner then table.insert(items, { id = "place", text = _("place") }) end
    if self.game.winner then table.insert(items, { id = "again", text = _("new game") }) end
    table.insert(items, self.zoom and { id = "board", text = _("board") } or { id = "zoom", text = _("zoom") })
    table.insert(items, { id = "undo", text = _("undo") })
    table.insert(items, { id = "menu", text = _("menu") })
    return badge, items
end

---------------------------------------------------------------------------
-- Painting
---------------------------------------------------------------------------
function CaroScreen:paintMain(bb)
    if self.zoom then self:paintZoom(bb) else self:paintFull(bb) end
end

function CaroScreen:paintFull(bb)
    local b = self.full
    b:paintBase(bb)
    for _i, s in ipairs(STARS) do b:star(bb, s[1], s[2]) end
    self:paintStones(bb, b, 0, 0, N)
end

-- The zoomed part: grid lines run on to the panel's edge where the board goes on, and stop
-- at the last point where the board ends, so the edges of the board are easy to see.
function CaroScreen:paintZoom(bb)
    local b, z = self.zb, self.zoom
    bb:paintRect(b.x0, b.y0, b.w, b.h, Kit.WHITE)
    local lw = max(2, floor(b.cell / 40))
    local h = floor(lw / 2)
    for k = 0, Z - 1 do
        local xa, y = b:center(0, k)
        local xb = b:center(Z - 1, k)
        if z.c > 0 then xa = b.x0 end
        if z.c + Z < N then xb = b.x0 + b.w - 1 end
        bb:paintRect(xa, y - h, xb - xa + 1, lw, Kit.BLACK)
        local x, ya = b:center(k, Z - 1)
        local _x, yb = b:center(k, 0)
        if z.r + Z < N then ya = b.y0 end
        if z.r > 0 then yb = b.y0 + b.h - 1 end
        bb:paintRect(x - h, ya, lw, yb - ya + 1, Kit.BLACK)
    end
    for _i, s in ipairs(STARS) do
        if self:inWindow(s[1], s[2]) then b:star(bb, s[1] - z.c, s[2] - z.r) end
    end
    self:paintStones(bb, b, z.c, z.r, Z)
end

-- Stones, the winning line, the last move and the cursor, for the n×n points from (c0, r0).
function CaroScreen:paintStones(bb, b, c0, r0, n)
    local g = self.game
    local function shown(c, r) return c >= c0 and c < c0 + n and r >= r0 and r < r0 + n end
    local win = {}
    for _i, i in ipairs(g.winLine or {}) do win[i] = true end
    local size = floor(b.cell * 0.84)
    for c = c0, c0 + n - 1 do
        for r = r0, r0 + n - 1 do
            local v = g:at(c, r)
            if v ~= 0 then
                local cx, cy = b:center(c - c0, r - r0)
                paintMark(bb, cx, cy, size, v == AI.WHITE, { clear = true, inverted = win[AI.idx(c, r)] })
            end
        end
    end
    local last = self:lastMove()
    if last then
        local c, r = AI.coords(last)
        if shown(c, r) then b:mark(bb, c - c0, r - r0, "last") end
    end
    if self.pt then
        local c, r = AI.coords(self.pt)
        if shown(c, r) then b:mark(bb, c - c0, r - r0, "cursor", g.board[self.pt] ~= 0) end
    end
end

function CaroScreen:paintIdle(bb)
    local m, g = self.m, self.game
    local mp, cell = self.map, self.map_cell
    local half = floor(cell / 2)
    bb:paintRect(mp.x, mp.y, mp.w, mp.h, Kit.WHITE)
    for k = 0, N - 1 do
        bb:paintRect(mp.x + half, mp.y + k * cell + half, (N - 1) * cell + 1, 1, Kit.MID)
        bb:paintRect(mp.x + k * cell + half, mp.y + half, 1, (N - 1) * cell + 1, Kit.MID)
    end
    local win = {}
    for _i, i in ipairs(g.winLine or {}) do win[i] = true end
    for i = 1, N * N do
        local v = g.board[i]
        if v ~= 0 then
            local c, r = AI.coords(i)
            local cx, cy = mp.x + c * cell + half, mp.y + (N - 1 - r) * cell + half
            paintMark(bb, cx, cy, cell, v == AI.WHITE, { clear = true, inverted = win[i] })
        end
    end
    local last = self:lastMove()
    if last then
        local c, r = AI.coords(last)
        bb:paintBorder(mp.x + c * cell - 1, mp.y + (N - 1 - r) * cell - 1, cell + 2, cell + 2, max(1, floor(cell / 5)), Kit.BLACK)
    end
    if self.zoom then
        local z = self.zoom
        local w = max(2, floor(cell / 3))
        bb:paintBorder(mp.x + z.c * cell - w, mp.y + (N - z.r - Z) * cell - w, Z * cell + 2 * w, Z * cell + 2 * w, w, Kit.BLACK)
    else
        bb:paintBorder(mp.x, mp.y, mp.w, mp.h, 1, Kit.MID)
    end

    -- Notes beside the map.
    local t = self.map_text
    local f, lh = m.f_small, m.small_h + m.pad
    local lines = {}
    -- Whose turn, as a big mark: the first thing to see beside the board.
    local big = 2 * m.small_h + m.pad
    local turn_v, turn_text
    if g.winner and g.winner ~= 0 then
        turn_v, turn_text = g.winner, _("wins")
    elseif not g.winner then
        turn_v = g:toMove()
        if self.human == "both" then
            turn_text = _("to play")
        else
            turn_text = (turn_v == self:humanColor()) and _("your turn") or _("afterword's turn")
        end
    end
    if turn_v then
        paintMark(bb, t.x + floor(big / 2), t.y + floor(big / 2), big, turn_v == AI.WHITE, { inverted = true })
        Kit.drawText(bb, t.x + big + m.pad, t.y + floor((big - m.body_h) / 2), m.f_body, turn_text, Kit.BLACK,
            t.w - big - m.pad)
    end
    if self.human == "both" then
        table.insert(lines, _("X starts · two players"))
    elseif self.human == "b" then
        table.insert(lines, _("you: X · afterword: O"))
    else
        table.insert(lines, _("afterword: X · you: O"))
    end
    if last then
        local who
        if self.human == "both" then
            who = markName(g.board[last])
        else
            who = (g.board[last] == self:humanColor()) and _("you") or "afterword"
        end
        table.insert(lines, string.format(_("last: %s · %s"), AI.name(last), who))
    end
    if self.note then table.insert(lines, self.note) end
    if self.rule_block2 ~= g.block2 then
        table.insert(lines, _("next game: ") .. ruleName(self.rule_block2))
    end
    if not g.winner then
        table.insert(lines, self.zoom and _("tap the map to look elsewhere") or _("tap the board to zoom in"))
    end
    local y = t.y + (turn_v and (big + m.pad) or 0)
    for _i, line in ipairs(lines) do
        if y + m.small_h > t.y + t.h then break end
        Kit.drawText(bb, t.x, y, f, line, Kit.BLACK, t.w)
        y = y + lh
    end
end

-- One line for the self-test log.
function CaroScreen:testSummary()
    local z = self.zoom and string.format("%s%d", string.char(97 + self.zoom.c), self.zoom.r + 1) or "full"
    local last = self:lastMove()
    return string.format("status=%s | zoom=%s | moves=%d | last=%s | winner=%s | cursor=%s | think=%s",
        tostring(self.status), z, #self.game.moves, last and AI.name(last) or "-", tostring(self.game.winner),
        self.pt and AI.name(self.pt) or "-", self.think_s and string.format("%dms", floor(self.think_s * 1000 + 0.5)) or "-")
end

function CaroScreen:onShown()
    if not self.game.winner and not self:humanToMove() then self:think() end
end

function CaroScreen:onClosing()
    self.thinker:cancel(AI.stop)
    self:save()
end

---------------------------------------------------------------------------
-- Moves
---------------------------------------------------------------------------
function CaroScreen:applyMove(i, follow)
    local prev = self:lastMove()
    if not self.game:play(i) then return false end
    self.pt = nil
    local g = self.game
    -- Explain a five that does not count under the no-blocked-fives rule.
    self.note = nil
    if g.block2 and not g.winLine and AI.winLine(g.board, i, false) then
        self.note = _("five blocked at both ends · no win")
    end
    if self.zoom then
        if g.winLine then
            -- Show the whole five: it always fits in the window.
            local c, r = AI.coords(g.winLine[3])
            self:zoomAt(c, r)
        elseif follow then
            self:follow(i, prev)
        end
    end
    self:updateStatus()
    self:save()
    self:refresh("move")
    return true
end

function CaroScreen:tryPlay(i)
    if not i or self.thinker:busy() or self.game.winner or not self:humanToMove() then return end
    if self.game.board[i] ~= 0 then return end
    if self:applyMove(i, self.human == "both") and not self.game.winner and not self:humanToMove() then
        self:think()
    end
end

function CaroScreen:think()
    local game, level = self.game, self.level
    -- The AI tries stones on the board it is given; search a copy so a repaint during the
    -- search never shows its trial stones.
    local copy = AI.newGame{ block2 = game.block2 }
    for _i, i in ipairs(game.moves) do copy:play(i) end
    self.thinker:start(function(yield)
        local t0 = time.now()
        local move = AI.think(copy, { level = level, yield = yield, now = function() return time.to_s(time.now()) end })
        self.think_s = time.to_s(time.now() - t0)
        return move
    end, function(ok, move)
        if ok and move and self.game == game then
            self:applyMove(move, true)
        else
            self:updateStatus()
            self:refresh("status")
        end
    end)
    self:updateStatus()
    self:refresh("status")
end

function CaroScreen:undo()
    self.thinker:cancel(AI.stop)
    -- Against the computer, go back to the last position where it was your move.
    repeat
        if #self.game.moves == 0 then break end
        self.game:undo()
    until self:humanToMove()
    self.pt, self.note = nil, nil
    self:updateStatus()
    self:save()
    self:refresh("move")
    if not self.game.winner and not self:humanToMove() then self:think() end
end

function CaroScreen:newGame(human)
    self.thinker:cancel(AI.stop)
    if human then self.human = human end
    self.game = AI.newGame{ block2 = self.rule_block2 }
    self.pt, self.note = nil, nil
    self:setZoom(nil)
    self:updateStatus()
    self:save()
    self.since_flash = 0
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    if not self:humanToMove() then self:think() end
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function CaroScreen:onTap(arg, ges)
    local p = ges.pos
    local mp = self.map
    if mp and self.results_panel and p:intersectWith(self.results_panel)
            and p.x >= mp.x - self.m.pad and p.x < mp.x + mp.w + self.m.pad then
        local cell = self.map_cell
        local c = clamp(floor((p.x - mp.x) / cell), 0, N - 1)
        local r = clamp(N - 1 - floor((p.y - mp.y) / cell), 0, N - 1)
        self:zoomAt(c, r)
        self.pt = nil
        self:save()
        self:refresh("status")
        return true
    end
    return BaseScreen.onTap(self, arg, ges)
end

function CaroScreen:onTapMain(x, y)
    if not self.zoom then
        local c, r = self.full:hit(x, y)
        if not c then return end
        self:zoomAt(c, r)
        self.pt = nil
        self:save()
        self:refresh("status")
        return
    end
    local c, r = self.zb:hit(x, y)
    if not c then return end
    self:tryPlay(AI.idx(c + self.zoom.c, r + self.zoom.r))
end

function CaroScreen:onHint(id)
    if id == "place" then
        self:tryPlay(self.pt)
    elseif id == "board" then
        self.pt = nil
        self:setZoom(nil)
        self:save()
        self:refresh("status")
    elseif id == "zoom" then
        self:zoomAround()
        self:save()
        self:refresh("status")
    elseif id == "again" then
        self:newGame()
    elseif id == "undo" then
        self:undo()
    elseif id == "menu" then
        self:openGameMenu()
    end
end

-- Page buttons: move the cursor over the empty points of the zoomed part, in reading order.
function CaroScreen:onPageIdle(dir)
    if self.thinker:busy() or self.game.winner or not self:humanToMove() then return end
    if not self.zoom then self:zoomAround() end
    local z, board = self.zoom, self.game.board
    local list, at = {}, nil
    for r = z.r + Z - 1, z.r, -1 do
        for c = z.c, z.c + Z - 1 do
            local i = AI.idx(c, r)
            if board[i] == 0 then
                table.insert(list, i)
                if i == self.pt then at = #list end
            end
        end
    end
    if #list == 0 then return end
    if at then
        self.pt = list[(at - 1 + dir) % #list + 1]
    else
        -- Start next to the last move (or the middle of the window).
        local last = self:lastMove()
        local lc, lr
        if last then lc, lr = AI.coords(last) else lc, lr = z.c + floor(Z / 2), z.r + floor(Z / 2) end
        local best, bd = list[1], math.huge
        for _i, i in ipairs(list) do
            local c, r = AI.coords(i)
            local d = max(abs(c - lc), abs(r - lr)) * 10 + abs(c - lc) + abs(r - lr)
            if d < bd then best, bd = i, d end
        end
        self.pt = best
    end
    self:refresh("status")
end

-- Arrow keys move the cursor one point, sliding the window along.
function CaroScreen:moveCursorBy(dc, dr)
    if self.game.winner then return true end
    if not self.zoom then self:zoomAround() end
    local c, r
    if self.pt then c, r = AI.coords(self.pt)
    else
        local last = self:lastMove()
        if last then c, r = AI.coords(last) else c, r = 7, 7 end
        dc, dr = 0, 0
    end
    c, r = clamp(c + dc, 0, N - 1), clamp(r + dr, 0, N - 1)
    self.pt = AI.idx(c, r)
    local z = self.zoom
    if c < z.c then z.c = c elseif c >= z.c + Z then z.c = c - Z + 1 end
    if r < z.r then z.r = r elseif r >= z.r + Z then z.r = r - Z + 1 end
    self:refresh("status")
    return true
end

function CaroScreen:onCaroUp() return self:moveCursorBy(0, 1) end
function CaroScreen:onCaroDown() return self:moveCursorBy(0, -1) end
function CaroScreen:onCaroLeft() return self:moveCursorBy(-1, 0) end
function CaroScreen:onCaroRight() return self:moveCursorBy(1, 0) end
function CaroScreen:onCaroPress()
    if self.pt then self:tryPlay(self.pt) end
    return true
end

function CaroScreen:openGameMenu()
    local function level(i)
        return { text = ((i == self.level) and "● " or "○ ") .. LEVELS[i], callback = function()
            self.level = i
            self:save()
            self:refresh("status")
        end }
    end
    -- The rule applies at once while the board is empty, otherwise from the next game.
    local function rule(block2)
        return { text = ((block2 == self.rule_block2) and "● " or "○ ") .. ruleName(block2), callback = function()
            self.rule_block2 = block2
            if #self.game.moves == 0 then self.game.block2 = block2 end
            self:save()
            self:refresh("status")
        end }
    end
    self:openMenu(_("Gomoku"), {
        { { text = _("New game · you start"), callback = function() self:newGame("b") end },
          { text = _("New game · afterword starts"), callback = function() self:newGame("w") end } },
        { { text = _("New game · two players"), callback = function() self:newGame("both") end } },
        { level(1), level(2), level(3) },
        { rule(false), rule(true) },
        { { text = _("Back to Afterword"), callback = function() self:onClose() end } },
    })
end

return CaroScreen
