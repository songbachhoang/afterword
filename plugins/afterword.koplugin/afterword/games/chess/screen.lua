--[[--
Chess against the Afterword engine, on the shared Afterword screen and board kits.
--]]

local UIManager = require("ui/uimanager")
local time = require("ui/time")
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Board = require("afterword/ui/board")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Thinker = require("afterword/ui/thinker")
local Engine = require("afterword/games/chess/engine")

Engine.now = function() return time.to_s(time.now()) end

local LEVELS = {
    { label = _("easy"),   depth = 2, movetime = 1000 },
    { label = _("medium"), depth = 5, movetime = 2000 },
    { label = _("hard"),   movetime = 3000 },
    { label = _("max"),    movetime = 10000 },
}
local GLYPH = { K = 0x2654, Q = 0x2655, R = 0x2656, B = 0x2657, N = 0x2658, P = 0x2659 }
local PIECE_NAME = { K = _("king"), Q = _("queen"), R = _("rook"), B = _("bishop"), N = _("knight"), P = _("pawn") }

local function sqName(c, r) return string.char(97 + c) .. tostring(r + 1) end
local function sqCoords(name) return name:byte(1) - 97, tonumber(name:sub(2, 2)) - 1 end
-- Normalised notation for search: "Nxf3+" -> "nf3", "O-O" -> "oo".
local function normalise(s) return (s:lower():gsub("[x%+#=%-]", "")) end

local ChessScreen = BaseScreen:extend{
    name = "afterword_chess",
    app_title = "afterword · chess",
    main_aspect = 1,
}

function ChessScreen:setup()
    self.store = Store.open("chess")
    self.level = self.store:readSetting("level") or 3
    self.human = self.store:readSetting("human") or "w"     -- "w", "b" or "both"
    self.board = Board.new{ cols = 8, rows = 8, kind = "squares", checker = true }
    self.board:fit(self.main)
    self.f_piece = Kit.face(Kit.SERIF, self.board.cell * 0.92)
    self.f_coord = Kit.face(Kit.MONO, math.max(self.m.mm(1.8), self.board.cell * 0.16))
    self.thinker = Thinker.new(120)
    self.mode = "history"            -- "history" | "piece" | "search"
    self.moves, self.sans = {}, {}
    Engine.new_game()
    for _i, uci in ipairs(self.store:readSetting("moves") or {}) do
        local san = Engine.to_san(uci)
        if not Engine.play(uci) then break end
        table.insert(self.moves, uci)
        table.insert(self.sans, san)
    end
    self:updateStatus()
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
function ChessScreen:humanToMove()
    return self.human == "both" or Engine.side_to_move() == self.human
end

function ChessScreen:updateStatus()
    local st = Engine.status()
    self.game_over = st
    local stm = Engine.side_to_move()
    if st == "checkmate" then
        local winner = (stm == "w") and "b" or "w"
        if self.human == "both" then
            self.status = (winner == "w") and _("checkmate · white wins") or _("checkmate · black wins")
        else
            self.status = (winner == self.human) and _("checkmate · you win") or _("checkmate · afterword wins")
        end
    elseif st then
        local names = { stalemate = _("stalemate"), repetition = _("draw by repetition"),
                        ["fifty-move"] = _("draw · fifty moves"), insufficient = _("draw · no mating material") }
        self.status = names[st] or st
    elseif self.thinker:busy() then
        self.status = _("thinking…")
    elseif self.human == "both" then
        self.status = (stm == "w") and _("white to move") or _("black to move")
    else
        self.status = Engine.in_check() and _("your move · check") or _("your move")
    end
end

function ChessScreen:save()
    self.store:saveSetting("moves", self.moves)
    self.store:saveSetting("level", self.level)
    self.store:saveSetting("human", self.human)
    self.store:flush()
end

function ChessScreen:clearSelection()
    self.selected, self.mode, self.results, self.cursor, self.query, self.results_label = nil, "history", {}, 1, nil, nil
end

function ChessScreen:movesFrom(name)
    local out = {}
    for _i, uci in ipairs(Engine.legal_moves()) do
        if uci:sub(1, 2) == name then table.insert(out, { uci = uci, label = Engine.to_san(uci) }) end
    end
    table.sort(out, function(a, b) return a.label < b.label end)
    return out
end

function ChessScreen:searchMoves(query)
    local q = normalise(query)
    local out = {}
    for _i, uci in ipairs(Engine.legal_moves()) do
        local san = Engine.to_san(uci)
        local s1, s2 = Kit.fuzzy(q, normalise(san)), Kit.fuzzy(q, uci)
        local s = (s1 and s2) and math.max(s1, s2) or s1 or s2
        if s then table.insert(out, { uci = uci, label = san, score = s }) end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.label < b.label
    end)
    return out
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
function ChessScreen:promptText()
    if self.mode == "search" and self.query and self.query ~= "" then return self.query end
    return self.status
end

function ChessScreen:promptRight()
    if #self.moves == 0 then return nil end
    return "move " .. (math.floor(#self.moves / 2) + 1)
end

function ChessScreen:mainTitle()
    if self.human == "both" then return _("two players") end
    return (self.human == "w") and _("you play white") or _("you play black")
end

function ChessScreen:resultsTitle() return self.results_label or _("results") end
function ChessScreen:idleTitle() return _("moves") end
function ChessScreen:idleRight() return (#self.moves > 0) and tostring(#self.moves) or nil end

function ChessScreen:hint()
    local badge = (self.human == "both") and _("2 PLAYERS") or LEVELS[self.level].label:upper()
    return badge, { { id = "undo", text = _("undo") }, { id = "search", text = _("search") }, { id = "menu", text = _("menu") } }
end

function ChessScreen:paintMain(bb)
    local b = self.board
    b.flipped = self.human == "b"
    b:clearTints()
    local last = self.moves[#self.moves]
    if last then
        b:tint(sqCoords(last:sub(1, 2)))
        b:tint(sqCoords(last:sub(3, 4)))
    end
    b:paintBase(bb)
    -- While the engine thinks it plays moves on its own board; draw the copy taken before.
    local view = self.thinker:busy() and self.view or nil
    local check_sq
    if view then
        check_sq = view.check
    elseif Engine.in_check() then
        check_sq = (Engine.side_to_move() == "w") and "K" or "k"
    end
    for c = 0, 7 do
        for r = 0, 7 do
            local p
            if view then p = view[sqName(c, r)] else p = Engine.piece_at(sqName(c, r)) end
            if p then
                local up = p:upper()
                if p == up then
                    b:paintPiece(bb, c, r, { kind = "glyph", face = self.f_piece, code = GLYPH[up], fill = GLYPH[up] + 6 })
                else
                    b:paintPiece(bb, c, r, { kind = "glyph", face = self.f_piece, code = GLYPH[up] + 6 })
                end
                if p == check_sq then b:mark(bb, c, r, "check") end
            end
        end
    end
    -- Targets: every move of the selected piece; in search mode only the cursor's move,
    -- like tv's preview pane.
    local current = self.results[self.cursor]
    if self.mode == "piece" then
        for i, res in ipairs(self.results) do
            local c, r = sqCoords(res.uci:sub(3, 4))
            b:mark(bb, c, r, (i == self.cursor) and "cursor" or "target", Engine.piece_at(res.uci:sub(3, 4)) ~= nil)
        end
    elseif self.mode == "search" and current then
        local c, r = sqCoords(current.uci:sub(3, 4))
        b:mark(bb, c, r, "cursor", Engine.piece_at(current.uci:sub(3, 4)) ~= nil)
    end
    local from = self.selected or (self.mode ~= "history" and current and current.uci:sub(1, 2))
    if from then
        local c, r = sqCoords(from)
        b:mark(bb, c, r, "selected")
    end
    b:paintCoords(bb, self.f_coord,
        function(c) return string.char(97 + c) end,
        function(r) return tostring(r + 1) end)
end

function ChessScreen:paintIdle(bb, rect)
    local tokens = {}
    for i, san in ipairs(self.sans) do
        if i % 2 == 1 then table.insert(tokens, { text = tostring((i + 1) / 2) .. ".", dim = true }) end
        table.insert(tokens, { text = san, inverted = (i == #self.sans) })
    end
    Kit.paintFlow(bb, self.m, rect, tokens, _("tap a piece, or tap the prompt to search moves"))
end

-- One line for the self-test log.
function ChessScreen:testSummary()
    return string.format("status=%s | mode=%s | results=%d | moves=%s", tostring(self.status), self.mode,
        #self.results, table.concat(self.sans, " "))
end

function ChessScreen:onShown()
    if not self.game_over and not self:humanToMove() then self:think() end
end

function ChessScreen:onClosing()
    self.thinker:cancel(Engine.stop)
    self:save()
end

---------------------------------------------------------------------------
-- Moves
---------------------------------------------------------------------------
function ChessScreen:applyMove(uci)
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

function ChessScreen:playHuman(uci)
    if self.thinker:busy() or self.game_over or not self:humanToMove() then return end
    if self:applyMove(uci) and not self.game_over and not self:humanToMove() then self:think() end
end

-- Promotion: several moves share the same squares; ask which piece.
function ChessScreen:playTo(from, to)
    local options = {}
    for _i, res in ipairs(self.results) do
        if res.uci:sub(1, 4) == from .. to then table.insert(options, res) end
    end
    if #options == 1 then
        self:playHuman(options[1].uci)
    elseif #options > 1 then
        local row = {}
        for _i, opt in ipairs(options) do
            table.insert(row, { text = PIECE_NAME[opt.uci:sub(5, 5):upper()], callback = function() self:playHuman(opt.uci) end })
        end
        self:openMenu(_("Promote to"), { row })
    end
end

-- The position as it stands, for drawing while the engine searches its own board.
function ChessScreen:snapshot()
    local view = {}
    for c = 0, 7 do
        for r = 0, 7 do view[sqName(c, r)] = Engine.piece_at(sqName(c, r)) end
    end
    if Engine.in_check() then view.check = (Engine.side_to_move() == "w") and "K" or "k" end
    return view
end

function ChessScreen:think()
    local lv = LEVELS[self.level]
    self.view = self:snapshot()
    self.thinker:start(function(yield)
        return Engine.think{ movetime = lv.movetime, depth = lv.depth, yield = yield }
    end, function(ok, move)
        self:updateStatus()
        if ok and move then self:applyMove(move) else self:refresh("status") end
    end)
    self:updateStatus()
    self:refresh("status")
end

function ChessScreen:undo()
    self.thinker:cancel(Engine.stop)
    -- Against the computer, go back to the last position where it was your move.
    repeat
        if #self.moves == 0 then break end
        Engine.undo()
        table.remove(self.moves)
        table.remove(self.sans)
    until self.human == "both" or Engine.side_to_move() == self.human
    self:clearSelection()
    self:updateStatus()
    self:save()
    self:refresh("move")
    if not self.game_over and not self:humanToMove() then self:think() end
end

function ChessScreen:newGame(human)
    self.thinker:cancel(Engine.stop)
    if human then self.human = human end
    Engine.new_game()
    self.moves, self.sans = {}, {}
    self:clearSelection()
    self:updateStatus()
    self:save()
    self.since_flash = 0
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    if not self:humanToMove() then self:think() end
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function ChessScreen:onTapMain(x, y)
    local c, r = self.board:hit(x, y)
    if not c or self.thinker:busy() or self.game_over then return end
    local name = sqName(c, r)
    if self.mode == "piece" then
        for _i, res in ipairs(self.results) do
            if res.uci:sub(3, 4) == name then
                self:playTo(self.selected, name)
                return
            end
        end
    end
    local p = Engine.piece_at(name)
    local mine = p and ((p == p:upper()) == (Engine.side_to_move() == "w"))
    if mine and self:humanToMove() and name ~= self.selected then
        self.selected, self.mode, self.cursor = name, "piece", 1
        self.results = self:movesFrom(name)
        self.results_label = PIECE_NAME[p:upper()] .. " " .. name
    else
        self:clearSelection()
    end
    self:refresh("select")
end

function ChessScreen:onChoose(index)
    self:playHuman(self.results[index].uci)
end

function ChessScreen:onPrompt()
    self:openSearch()
end

function ChessScreen:onHint(id)
    if id == "undo" then self:undo()
    elseif id == "search" then self:openSearch()
    elseif id == "menu" then self:openGameMenu() end
end

-- Page buttons with nothing listed: forward browses every legal move, back undoes.
function ChessScreen:onPageIdle(dir)
    if dir < 0 then
        self:undo()
    elseif not (self.thinker:busy() or self.game_over) and self:humanToMove() then
        self:runSearch("")
    end
end

function ChessScreen:openSearch()
    if self.thinker:busy() or self.game_over or not self:humanToMove() then return end
    self:askText(_("Search moves"), "nf3 · exd5 · o-o · e2e4", _("Search"), function(q) self:runSearch(q) end)
end

function ChessScreen:runSearch(q)
    q = (q or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local results = self:searchMoves(q)
    -- A single exact match plays straight away.
    local nq = normalise(q)
    if nq ~= "" then
        local exact = {}
        for _i, res in ipairs(results) do
            if normalise(res.label) == nq or res.uci == q:lower() then table.insert(exact, res) end
        end
        if #exact == 1 then
            self:playHuman(exact[1].uci)
            return
        end
    end
    self.selected, self.mode, self.query, self.results, self.cursor = nil, "search", q, results, 1
    self.results_label = (q == "") and _("all moves") or ('"' .. q .. '"')
    self:refresh("select")
end

function ChessScreen:openGameMenu()
    local function level(i)
        return { text = ((i == self.level) and "● " or "○ ") .. LEVELS[i].label, callback = function()
            self.level = i
            self:save()
            self:refresh("status")
        end }
    end
    self:openMenu(_("Chess"), {
        { { text = _("New game as white"), callback = function() self:newGame("w") end },
          { text = _("New game as black"), callback = function() self:newGame("b") end } },
        { { text = _("New game, two players"), callback = function() self:newGame("both") end } },
        { level(1), level(2), level(3), level(4) },
        { { text = _("Back to Afterword"), callback = function() self:onClose() end } },
    })
end

return ChessScreen
