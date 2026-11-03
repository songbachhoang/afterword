--[[--
Cờ lật · Othello against the Afterword engine, or two players on one device, on the shared
Afterword screen and board kits.

Tap a square to play there. Passes happen by themselves and are announced in the prompt.
The board shown is a snapshot taken whenever the game changes, so a repaint while the
engine is searching never shows its half-made moves.
--]]

local UIManager = require("ui/uimanager")
local time = require("ui/time")
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Board = require("afterword/ui/board")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Thinker = require("afterword/ui/thinker")
local Engine = require("afterword/games/othello/engine")

Engine.now = function() return time.to_s(time.now()) end

-- movetime is the limit on the Kobo; the search stops by then and plays its best move.
local LEVELS = {
    { label = _("easy"),   depth = 2, noise = 40, movetime = 1000 },
    { label = _("medium"), depth = 4, solve = 10, movetime = 2000 },
    { label = _("hard"),   depth = 12, solve = 14, movetime = 3000 },
}
local BLACK_DISC, WHITE_DISC = "●", "○"

local OthelloScreen = BaseScreen:extend{
    name = "afterword_othello",
    app_title = "afterword · cờ lật",
    main_aspect = 1,
}

function OthelloScreen:setup()
    self.store = Store.open("othello")
    self.level = self.store:readSetting("level") or 2
    if not LEVELS[self.level] then self.level = 2 end
    self.human = self.store:readSetting("human") or "b"     -- "b", "w" or "both"
    self.hints = self.store:readSetting("hints") ~= false
    self.board = Board.new{ cols = 8, rows = 8, kind = "squares" }
    self.board:fit(self.main)
    self.f_coord = Kit.face(Kit.MONO, math.max(self.m.mm(1.6), self.board.cell * 0.15))
    self.thinker = Thinker.new(120)
    self.moves = {}
    Engine.new_game()
    for _i, name in ipairs(self.store:readSetting("moves") or {}) do
        if not Engine.play(name) then break end
        table.insert(self.moves, name)
    end
    self:autoPass()
    self:snapshot()
    self:updateStatus()
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
function OthelloScreen:humanToMove()
    return self.human == "both" or Engine.side_to_move() == self.human
end

-- Records the passes the rules force: the side to move has no move but the other side does.
function OthelloScreen:autoPass()
    while Engine.must_pass() do
        Engine.play("pass")
        table.insert(self.moves, "pass")
    end
end

-- What the board shows; taken only while no search is running.
function OthelloScreen:snapshot()
    local v = { board = Engine.get_board(), legal = {}, flips = {} }
    for _i, name in ipairs(Engine.legal_moves()) do v.legal[name] = true end
    local last, flips = Engine.last_move()
    v.last = last
    for _i, name in ipairs(flips) do v.flips[name] = true end
    v.black, v.white = Engine.counts()
    v.result = Engine.result()
    v.to_move = Engine.side_to_move()
    self.view = v
end

function OthelloScreen:updateStatus()
    local v = self.view
    self.game_over = v.result ~= nil
    local text
    if v.result then
        if v.result == "draw" then
            text = _("game over · draw")
        elseif self.human == "both" then
            text = (v.result == "b") and _("game over · black wins") or _("game over · white wins")
        else
            text = (v.result == self.human) and _("game over · you win") or _("game over · afterword wins")
        end
    elseif self.thinker:busy() then
        text = _("afterword is thinking…")
    else
        -- Announce a pass: the last entry is a pass by the side not to move now.
        local passed = self.moves[#self.moves] == "pass"
        if self.human == "both" then
            local turn = (v.to_move == "b") and _("black to move") or _("white to move")
            if passed then
                text = ((v.to_move == "b") and _("white passes") or _("black passes")) .. " · " .. turn
            else
                text = turn
            end
        elseif passed then
            text = _("afterword passes · your move")
        else
            text = _("your move")
        end
    end
    -- A pass by the human (vs the computer) shows while afterword thinks.
    if not v.result and self.human ~= "both" and self.moves[#self.moves] == "pass" and v.to_move ~= self.human then
        text = _("you pass · afterword plays again")
    end
    self.status = text
end

function OthelloScreen:save()
    self.store:saveSetting("moves", self.moves)
    self.store:saveSetting("level", self.level)
    self.store:saveSetting("human", self.human)
    self.store:saveSetting("hints", self.hints)
    self.store:flush()
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
function OthelloScreen:promptText()
    -- At most ~28 characters of status, so the counts still fit on a Libra 2 held upright.
    local v = self.view
    return string.format("%s · %s %d %s %d", self.note or self.status, BLACK_DISC, v.black, WHITE_DISC, v.white)
end

function OthelloScreen:promptRight()
    local placed = 0
    for _i, m in ipairs(self.moves) do if m ~= "pass" then placed = placed + 1 end end
    if placed == 0 then return nil end
    return _("move") .. " " .. placed
end

function OthelloScreen:mainTitle()
    if self.human == "both" then return _("two players") end
    return (self.human == "b") and _("you play black") or _("you play white")
end

function OthelloScreen:idleTitle() return _("moves") end
function OthelloScreen:idleRight()
    if self.hints then return nil end
    return _("dots off")
end

function OthelloScreen:hint()
    local badge = (self.human == "both") and _("2 PLAYERS") or LEVELS[self.level].label:upper()
    return badge, { { id = "undo", text = _("undo") }, { id = "menu", text = _("menu") } }
end

function OthelloScreen:paintMain(bb)
    local b, v = self.board, self.view
    local cell = b.cell
    b:clearTints()
    if v.last then b:tint(Engine.coords(v.last)) end
    b:paintBase(bb)
    -- Grid lines between the cells, and the four small dots of an Othello board.
    local lw = math.max(1, b.lw)
    for i = 1, 7 do
        bb:paintRect(b.x0 + i * cell - math.floor(lw / 2), b.y0, lw, b.h, Kit.BLACK)
        bb:paintRect(b.x0, b.y0 + i * cell - math.floor(lw / 2), b.w, lw, Kit.BLACK)
    end
    for _i, p in ipairs({ { 2, 2 }, { 6, 2 }, { 2, 6 }, { 6, 6 } }) do
        bb:paintCircle(b.x0 + p[1] * cell, b.y0 + p[2] * cell, math.max(2, math.floor(cell * 0.06)), Kit.BLACK)
    end
    local show_dots = self.hints and not v.result and not self.thinker:busy() and self:humanToMove()
    for c = 0, 7 do
        for r = 0, 7 do
            local name = Engine.name_at(c, r)
            local file, rank = c + 1, 8 - r
            local ch = v.board:sub((rank - 1) * 8 + file, (rank - 1) * 8 + file)
            local cx, cy = b:center(c, r)
            if ch == "X" or ch == "O" then
                local white = ch == "O"
                b:paintPiece(bb, c, r, { kind = "stone", white = white })
                -- The last disc placed gets a bigger mark, the discs it flipped a small one,
                -- in the disc's opposite colour.
                local mark = white and Kit.BLACK or Kit.WHITE
                if name == v.last then
                    bb:paintCircle(cx, cy, math.floor(cell * 0.12), mark)
                elseif v.flips[name] then
                    bb:paintCircle(cx, cy, math.floor(cell * 0.12), mark, math.max(2, math.floor(cell * 0.03)))
                end
            elseif show_dots and v.legal[name] then
                bb:paintCircle(cx, cy, math.max(3, math.floor(cell * 0.08)), Kit.DARK)
            end
        end
    end
    b:paintCoords(bb, self.f_coord,
        function(c) return string.char(97 + c) end,
        function(r) return tostring(8 - r) end)
end

function OthelloScreen:paintIdle(bb, rect)
    local tokens = {}
    for i, m in ipairs(self.moves) do
        table.insert(tokens, { text = m, dim = (m == "pass"), inverted = (i == #self.moves) })
    end
    Kit.paintFlow(bb, self.m, rect, tokens, _("tap a square to place a disc"))
end

-- One line for the self-test log.
function OthelloScreen:testSummary()
    local v = self.view
    return string.format("status=%s | black=%d white=%d | to_move=%s | moves=%s", tostring(self.status), v.black,
        v.white, v.to_move, table.concat(self.moves, " "))
end

function OthelloScreen:onShown()
    if not self.game_over and not self:humanToMove() then self:think() end
end

function OthelloScreen:onClosing()
    self.thinker:cancel(Engine.stop)
    self:save()
end

---------------------------------------------------------------------------
-- Moves
---------------------------------------------------------------------------
function OthelloScreen:changed(what)
    self:snapshot()
    self:updateStatus()
    self:save()
    self:refresh(what or "move")
end

function OthelloScreen:applyMove(name)
    if not Engine.play(name) then return false end
    table.insert(self.moves, name)
    self.note = nil
    self:autoPass()
    self:changed("move")
    if not self.game_over and not self:humanToMove() then self:think() end
    return true
end

function OthelloScreen:think()
    local lv = LEVELS[self.level]
    self.thinker:start(function(yield)
        return Engine.think{ depth = lv.depth, solve = lv.solve, noise = lv.noise, movetime = lv.movetime, yield = yield }
    end, function(ok, move)
        if ok and move and self:applyMove(move) then return end
        self:updateStatus()
        self:refresh("status")
    end)
    self:updateStatus()
    self:refresh("status")
end

-- Back to your previous turn: drop entries until the one about to be undone is a disc you
-- placed (any disc with two players). Forced passes go with the move before them.
function OthelloScreen:undo()
    self.thinker:cancel(Engine.stop)
    local n = #self.moves
    local keep = 0
    for i = n - 1, 0, -1 do
        local entry = self.moves[i + 1]
        local mover = (i % 2 == 0) and "b" or "w"
        if entry ~= "pass" and (self.human == "both" or mover == self.human) then
            keep = i
            break
        end
    end
    while #self.moves > keep do
        Engine.undo()
        table.remove(self.moves)
    end
    self.note = nil
    self:changed("move")
    if not self.game_over and not self:humanToMove() then self:think() end
end

function OthelloScreen:newGame(human)
    self.thinker:cancel(Engine.stop)
    if human then self.human = human end
    Engine.new_game()
    self.moves, self.note = {}, nil
    self:snapshot()
    self:updateStatus()
    self:save()
    self.since_flash = 0
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    if not self:humanToMove() then self:think() end
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function OthelloScreen:onTapMain(x, y)
    local c, r = self.board:hit(x, y)
    if not c or self.thinker:busy() or self.game_over or not self:humanToMove() then return end
    local name = Engine.name_at(c, r)
    if Engine.is_legal(name) then
        self:applyMove(name)
    else
        self.note = name .. " " .. _("is not a legal move")
        self:refresh("status")
    end
end

function OthelloScreen:onPrompt()
    self:openGameMenu()
end

function OthelloScreen:onHint(id)
    if id == "undo" then self:undo()
    elseif id == "menu" then self:openGameMenu() end
end

-- Page back undoes.
function OthelloScreen:onPageIdle(dir)
    if dir < 0 then self:undo() end
end

function OthelloScreen:setHints(on)
    self.hints = on
    self:save()
    self:refresh("select")
end

function OthelloScreen:openGameMenu()
    local function level(i)
        return { text = ((i == self.level) and "● " or "○ ") .. LEVELS[i].label, callback = function()
            self.level = i
            self:save()
            self:refresh("status")
        end }
    end
    self:openMenu(_("Cờ lật · Othello"), {
        { { text = _("New game as black"), callback = function() self:newGame("b") end },
          { text = _("New game as white"), callback = function() self:newGame("w") end } },
        { { text = _("New game, two players"), callback = function() self:newGame("both") end } },
        { level(1), level(2), level(3) },
        { { text = self.hints and _("Hide legal moves") or _("Show legal moves"),
            callback = function() self:setHints(not self.hints) end } },
        { { text = _("Back to Afterword"), callback = function() self:onClose() end } },
    })
end

return OthelloScreen
