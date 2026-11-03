--[[--
No-limit Texas Hold'em table: seats, blinds, betting rounds, side pots and showdown.
Pure Lua, no KOReader modules. Play money only (chips).

The whole state is plain tables and numbers (no functions, no cycles), so the screen can
save it with LuaSettings after every action and Game.restore() picks it up again.

  local g = Game.new{ players = { {name = "You", kind = "human"}, {name = "Mai", kind = "tag"}, ... },
                      seed = 42 }
  g:startHand()
  while g.turn do
      local o = g:options(g.turn)          -- what the player to act may do
      g:act(g.turn, "call")                -- "fold" | "check" | "call" | "raise", to | "allin"
  end
  -- g.street == "done": g.result has the pots, winners and hand names; g.events the story.

Rules: the button moves one live seat each hand; heads-up the button posts the small blind
and acts first before the flop. A raise must be at least the size of the last full raise
(the big blind to begin with). An all-in for less than a full raise does not reopen the
betting for players who have already acted. Bets nobody called are returned. Side pots are
built from what each player put in; odd chips of a split go to the first winner left of
the button. Blinds go up every `hands_per_level` hands.
--]]

local Cards = require("afterword/games/holdem/cards")
local Eval = require("afterword/games/holdem/evaluator")

local floor, min, max = math.floor, math.min, math.max

local Game = {}
Game.__index = Game

Game.LEVELS = {
    { 5, 10 }, { 10, 20 }, { 15, 30 }, { 25, 50 }, { 50, 100 }, { 75, 150 }, { 100, 200 },
    { 150, 300 }, { 200, 400 }, { 300, 600 }, { 500, 1000 }, { 1000, 2000 },
}
Game.STREETS = { "preflop", "flop", "turn", "river" }

-- o.players: list of { name, kind }; o.stack (1000), o.seed, o.hands_per_level (10, 0 = fixed),
-- o.levels (a blinds table like Game.LEVELS).
function Game.new(o)
    local seed = o.seed or os.time()
    local g = {
        seats = {},
        seed = seed,
        rng = Cards.rng(seed).state,
        bot_rng = Cards.rng(seed * 7 + 13).state,
        hand_no = 0,
        button = 0,
        level = 1,
        levels = o.levels or Game.LEVELS,
        hands_per_level = o.hands_per_level or 10,
        street = "idle",
        board = {},
        events = {},
    }
    for i, p in ipairs(o.players) do
        g.seats[i] = { name = p.name, kind = p.kind or "human", stack = p.stack or o.stack or 1000, hole = {},
                       bet = 0, total = 0, folded = true, allin = false, acted = false, out = false }
    end
    return setmetatable(g, Game)
end

function Game.restore(data)
    return setmetatable(data, Game)
end

---------------------------------------------------------------------------
-- Seats
---------------------------------------------------------------------------
function Game:blinds()
    local lv = self.levels[self.level]
    return lv[1], lv[2]
end

-- Next seat after i that is still in the game (has chips).
function Game:nextAlive(i)
    local n = #self.seats
    for k = 1, n do
        local j = (i + k - 1) % n + 1
        if not self.seats[j].out then return j end
    end
end

function Game:aliveCount()
    local c = 0
    for _i, p in ipairs(self.seats) do if not p.out then c = c + 1 end end
    return c
end

function Game:inHand(i)
    local p = self.seats[i]
    return not p.out and not p.folded
end

-- Players still in the hand, and those of them who can still bet (not all-in).
function Game:counts()
    local live, actors = 0, 0
    for i, p in ipairs(self.seats) do
        if self:inHand(i) then
            live = live + 1
            if not p.allin then actors = actors + 1 end
        end
    end
    return live, actors
end

function Game:pot()
    local s = 0
    for _i, p in ipairs(self.seats) do s = s + p.total end
    return s
end

-- "won" when only the human is left, "lost" when the human is out, else nil.
function Game:over()
    local human
    for _i, p in ipairs(self.seats) do if p.kind == "human" then human = p end end
    if human and human.out then return "lost" end
    if self:aliveCount() <= 1 then return "won" end
    return nil
end

local function log(self, e)
    table.insert(self.events, e)
end

---------------------------------------------------------------------------
-- A new hand
---------------------------------------------------------------------------
function Game:draw()
    self.deck_pos = self.deck_pos + 1
    return self.deck[self.deck_pos]
end

function Game:put(i, amount)
    local p = self.seats[i]
    amount = min(amount, p.stack)
    p.stack = p.stack - amount
    p.bet = p.bet + amount
    p.total = p.total + amount
    if p.stack == 0 then p.allin = true end
    return amount
end

-- Deals a new hand; returns false when the game is over.
function Game:startHand()
    if self:over() then return false end
    self.hand_no = self.hand_no + 1
    if self.hands_per_level and self.hands_per_level > 0 then
        self.level = min(#self.levels, floor((self.hand_no - 1) / self.hands_per_level) + 1)
    end
    local rng = Cards.rngFrom(self.rng)
    if self.button == 0 then
        self.button = self:nextAlive(rng:int(#self.seats) - 1) or 1
    else
        self.button = self:nextAlive(self.button)
    end
    self.deck = Cards.shuffle(Cards.deck(), rng)
    self.rng = rng.state
    self.deck_pos = 0
    self.board, self.events, self.result = {}, {}, nil
    for _i, p in ipairs(self.seats) do
        p.hole, p.bet, p.total, p.allin, p.acted, p.last = {}, 0, 0, false, false, nil
        p.folded = p.out
    end
    -- Two cards each, one at a time, starting left of the button.
    for _round = 1, 2 do
        local i = self.button
        for _k = 1, self:aliveCount() do
            i = self:nextAlive(i)
            table.insert(self.seats[i].hole, self:draw())
        end
    end
    local sb, bb = self:blinds()
    local sb_seat, bb_seat
    if self:aliveCount() == 2 then
        sb_seat = self.button
    else
        sb_seat = self:nextAlive(self.button)
    end
    bb_seat = self:nextAlive(sb_seat)
    self.sb_seat, self.bb_seat = sb_seat, bb_seat
    log(self, { t = "hand", n = self.hand_no, button = self.button, sb = sb, bb = bb })
    log(self, { t = "blind", seat = sb_seat, amount = self:put(sb_seat, sb), kind = "small" })
    log(self, { t = "blind", seat = bb_seat, amount = self:put(bb_seat, bb), kind = "big" })
    self.street = "preflop"
    self.current_bet = bb
    self.min_raise = bb
    self.turn = nil
    self:continueFrom(bb_seat)
    return true
end

---------------------------------------------------------------------------
-- Betting
---------------------------------------------------------------------------
-- Who acts next after seat `from`, or nil when the betting round is over.
function Game:nextToAct(from)
    local live, actors = self:counts()
    if live <= 1 then return nil end
    local top = 0
    for i, p in ipairs(self.seats) do if self:inHand(i) then top = max(top, p.bet) end end
    local n = #self.seats
    for k = 1, n do
        local i = (from + k - 1) % n + 1
        local p = self.seats[i]
        if self:inHand(i) and not p.allin and (not p.acted or p.bet < self.current_bet) then
            -- Alone against all-ins and already level with them: nothing to decide.
            if actors == 1 and p.bet >= top then return nil end
            return i
        end
    end
    return nil
end

-- What seat i may do now.
function Game:options(i)
    local p = self.seats[i]
    local to_call = max(0, self.current_bet - p.bet)
    local call = min(to_call, p.stack)
    local _live, actors = self:counts()
    local max_to = p.bet + p.stack
    local min_to = min(self.current_bet + self.min_raise, max_to)
    local others_can_act = actors - ((not p.allin and self:inHand(i)) and 1 or 0) > 0
    -- After an all-in that was less than a full raise, a player who already acted can only call.
    local can_raise = not p.acted and p.stack > to_call and others_can_act
    return {
        to_call = to_call,
        call = call,
        can_check = to_call == 0,
        can_raise = can_raise,
        min_to = min_to,
        max_to = max_to,
        current = self.current_bet,
        pot = self:pot(),
        stack = p.stack,
        bet = p.bet,
        bet_word = (self.current_bet == 0) and "bet" or "raise",
    }
end

-- Raise-to amount for a pot fraction (1 = pot, 0.5 = half pot), clamped to what is legal.
function Game:raiseTo(i, fraction)
    local o = self:options(i)
    local after_call = o.pot + o.to_call
    local to = o.current + floor(after_call * fraction + 0.5)
    local sb = self:blinds()
    to = floor(to / sb + 0.5) * sb
    return max(o.min_to, min(o.max_to, to))
end

-- kind: "fold", "check", "call", "raise" (amount = the total bet this round), "allin".
-- Returns true, or false and a reason when the action is not allowed.
function Game:act(i, kind, amount)
    if self.turn ~= i then return false, "not your turn" end
    local p = self.seats[i]
    local o = self:options(i)
    if kind == "bet" then kind = "raise" end
    if kind == "allin" then
        if o.max_to <= self.current_bet or not o.can_raise then kind = "call" else kind, amount = "raise", o.max_to end
    end
    if kind == "check" and not o.can_check then return false, "cannot check" end
    if kind == "call" and o.to_call == 0 then kind = "check" end
    if kind == "raise" then
        if not o.can_raise then
            if o.to_call > 0 then kind = "call" else kind = "check" end
        else
            amount = floor(tonumber(amount) or o.min_to)
            amount = max(o.min_to, min(o.max_to, amount))
        end
    end
    local e = { t = "act", seat = i, a = kind }
    if kind == "fold" then
        p.folded = true
    elseif kind == "call" then
        e.amount = self:put(i, o.call)
        e.to = p.bet
    elseif kind == "raise" then
        local word = o.bet_word
        self:put(i, amount - p.bet)
        local inc = p.bet - self.current_bet
        if inc >= self.min_raise then
            -- A full raise: everyone else must act again.
            self.min_raise = inc
            for j, q in ipairs(self.seats) do
                if j ~= i and self:inHand(j) and not q.allin then q.acted = false end
            end
        end
        self.current_bet = max(self.current_bet, p.bet)
        e.a, e.to = word, p.bet
    end
    e.allin = p.allin or nil
    p.acted = true
    p.last = { a = e.a, to = e.to, allin = e.allin }
    log(self, e)
    self:continueFrom(i)
    return true
end

-- After an action (or the blinds): next player, next street, or the end of the hand.
function Game:continueFrom(i)
    local live = self:counts()
    if live <= 1 then
        self:finishUncontested()
        return
    end
    local nxt = self:nextToAct(i)
    if nxt then
        self.turn = nxt
        return
    end
    -- The betting round is over.
    self.turn = nil
    self:returnUncalled()
    while true do
        if self.street == "river" then
            self:showdown()
            return
        end
        self:nextStreet()
        local _l, actors = self:counts()
        if actors >= 2 then
            local first = self:nextToAct(self.button)
            if first then
                self.turn = first
                return
            end
        end
        -- Everyone (or all but one) is all-in: deal the rest without betting.
    end
end

-- The part of the biggest bet nobody matched goes back to its owner.
function Game:returnUncalled()
    local top_i, top, second = nil, -1, 0
    for i, p in ipairs(self.seats) do
        if p.total > top then
            second = max(second, top)
            top_i, top = i, p.total
        elseif p.total > second then
            second = p.total
        end
    end
    if top_i and top > second then
        local p = self.seats[top_i]
        local back = top - second
        p.total, p.stack = p.total - back, p.stack + back
        p.bet = max(0, p.bet - back)
        if p.stack > 0 then p.allin = false end
        log(self, { t = "return", seat = top_i, amount = back })
    end
end

function Game:nextStreet()
    local name, n
    if self.street == "preflop" then name, n = "flop", 3
    elseif self.street == "flop" then name, n = "turn", 1
    else name, n = "river", 1 end
    self:draw()     -- burn
    local cards = {}
    for _k = 1, n do
        local c = self:draw()
        table.insert(self.board, c)
        table.insert(cards, c)
    end
    self.street = name
    self.current_bet = 0
    self.min_raise = select(2, self:blinds())
    for j, p in ipairs(self.seats) do
        p.bet = 0
        if self:inHand(j) and not p.allin then p.acted, p.last = false, nil end
    end
    log(self, { t = "street", name = name, cards = cards })
end

---------------------------------------------------------------------------
-- End of the hand
---------------------------------------------------------------------------
function Game:finishUncontested()
    self.turn = nil
    self:returnUncalled()
    local winner
    for i = 1, #self.seats do if self:inHand(i) then winner = i end end
    local amount = self:pot()
    self.seats[winner].stack = self.seats[winner].stack + amount
    self.result = { uncontested = true, pots = { { amount = amount, winners = { winner }, eligible = { winner } } } }
    log(self, { t = "win", winners = { winner }, amount = amount, pot = 1, pots = 1 })
    self:endHand()
end

-- Main pot and side pots from what each player put in. Returns a list of
-- { amount, eligible = {seats} }, main pot first.
function Game:buildPots()
    local levels, seen = {}, {}
    for i, p in ipairs(self.seats) do
        if self:inHand(i) and p.total > 0 and not seen[p.total] then
            seen[p.total] = true
            table.insert(levels, p.total)
        end
    end
    table.sort(levels)
    local pots, prev, assigned = {}, 0, 0
    for _k, lv in ipairs(levels) do
        local amount, eligible = 0, {}
        for i, p in ipairs(self.seats) do
            amount = amount + max(0, min(p.total, lv) - prev)
            if self:inHand(i) and p.total >= lv then table.insert(eligible, i) end
        end
        if amount > 0 then
            -- Same players as the pot before (a folded player's chips made the level): merge.
            local last = pots[#pots]
            if last and #last.eligible == #eligible then
                last.amount = last.amount + amount
            else
                table.insert(pots, { amount = amount, eligible = eligible })
            end
        end
        assigned = assigned + amount
        prev = lv
    end
    -- Chips above every live player's level (folded players' bets) join the last pot.
    local rest = self:pot() - assigned
    if rest > 0 and #pots > 0 then pots[#pots].amount = pots[#pots].amount + rest end
    return pots
end

function Game:score(i)
    local cards = { self.seats[i].hole[1], self.seats[i].hole[2] }
    for _k, c in ipairs(self.board) do table.insert(cards, c) end
    return Eval.evaluate(cards, #cards)
end

-- Seats in order starting left of the button (who gets odd chips first).
function Game:fromButton()
    local out, n = {}, #self.seats
    for k = 1, n do table.insert(out, (self.button + k - 1) % n + 1) end
    return out
end

function Game:showdown()
    self.turn = nil
    local scores = {}
    for i = 1, #self.seats do if self:inHand(i) then scores[i] = self:score(i) end end
    local pots = self:buildPots()
    local order = self:fromButton()
    for k, pot in ipairs(pots) do
        local best = -1
        for _j, i in ipairs(pot.eligible) do best = max(best, scores[i]) end
        local winners = {}
        for _j, i in ipairs(order) do
            if scores[i] == best then
                for _m, e in ipairs(pot.eligible) do
                    if e == i then table.insert(winners, i) end
                end
            end
        end
        local share = floor(pot.amount / #winners)
        local odd = pot.amount - share * #winners
        for w, i in ipairs(winners) do
            self.seats[i].stack = self.seats[i].stack + share + ((w <= odd) and 1 or 0)
        end
        pot.winners, pot.score, pot.desc = winners, best, Eval.describe(best)
        log(self, { t = "win", winners = winners, amount = pot.amount, pot = k, pots = #pots, desc = pot.desc,
                    score = best })
    end
    self.result = { pots = pots, scores = scores }
    self:endHand()
end

function Game:endHand()
    self.street = "done"
    self.turn = nil
    for i, p in ipairs(self.seats) do
        p.bet = 0
        if not p.out and p.stack == 0 then
            p.out = true
            log(self, { t = "bust", seat = i })
        end
    end
end

-- Chips on the table plus in stacks (a test invariant: it never changes).
function Game:chips()
    local s = 0
    for _i, p in ipairs(self.seats) do s = s + p.stack + p.total end
    if self.street == "done" then s = s - self:pot() end
    return s
end

return Game
