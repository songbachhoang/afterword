--[[--
Computer players for Texas Hold'em. Pure Lua, no KOReader modules.

Each decision has two parts:
  1. Hand strength: Monte Carlo equity, the share of the pot this hand wins against the
     players still in it holding random cards, from random boards (ties count as a share).
     Sampling stops at `samples`, or earlier when `deadline` passes (by `now()`); it calls
     `yield()` every few samples so the screen can run it in slices (afterword/ui/thinker.lua).
  2. Personality: equity against the pot odds, with each personality's own thresholds,
     bet sizes and appetite for bluffing.

Personalities:
  tag      tight-aggressive: plays few hands, bets and raises its good ones, folds the rest
  station  loose-passive "calling station": calls nearly anything, rarely bets or raises
  bluffer  bets and raises often, with or without a hand, and big

Randomness (sampling and mixed decisions) comes from the game's own `bot_rng`, so a seeded
game plays the same way every time when `samples` is fixed and there is no deadline.
--]]

local Cards = require("afterword/games/holdem/cards")
local Eval = require("afterword/games/holdem/evaluator")

local evaluate = Eval.evaluate
local floor, max, min = math.floor, math.max, math.min

local Bots = {}

Bots.PERSONALITIES = {
    -- open: relative strength needed to put chips in; value: to bet or raise for value;
    -- bluff: chance to bet with nothing when checked to; call: how much of the pot odds
    -- equity must cover to call; size: bet size as a fraction of the pot.
    tag = { label = "tight", open = 1.2, value = 1.55, bluff = 0.06, call = 1.05, size = 0.7, raise_freq = 0.8 },
    station = { label = "calls", open = 0.45, value = 2.1, bluff = 0.0, call = 0.55, size = 0.5, raise_freq = 0.35 },
    bluffer = { label = "bluffs", open = 0.8, value = 1.3, bluff = 0.4, call = 0.9, size = 1.0, raise_freq = 0.9 },
}

-- Equity of `hole` (2 cards) with `board` (0..5 cards) against `opponents` random hands.
-- o: samples (max, default 1000), min_samples (50), deadline + now (stop early), yield,
-- rng (a Cards.rng). Returns equity (0..1) and the number of samples taken.
function Bots.equity(hole, board, opponents, o)
    o = o or {}
    local rng = o.rng or Cards.rng(1)
    local max_samples = o.samples or 1000
    local min_samples = min(o.min_samples or 50, max_samples)
    local deadline, now, yield = o.deadline, o.now, o.yield
    if opponents < 1 then return 1, 0 end
    local used = {}
    for _i, c in ipairs(hole) do used[c] = true end
    for _i, c in ipairs(board) do used[c] = true end
    local rest = {}
    for c = 0, 51 do if not used[c] then rest[#rest + 1] = c end end
    local nrest = #rest
    local nb = #board
    local need_board = 5 - nb
    local need = need_board + 2 * opponents
    local mine = { hole[1], hole[2] }
    for k = 1, nb do mine[2 + k] = board[k] end
    local theirs = {}
    for k = 1, nb do theirs[2 + k] = board[k] end
    local total, n = 0, 0
    while n < max_samples do
        -- Partial Fisher-Yates: the first `need` cards of `rest` become a random draw.
        for k = 1, need do
            local j = k + floor(rng:next() * (nrest - k + 1))
            rest[k], rest[j] = rest[j], rest[k]
        end
        for k = 1, need_board do
            mine[2 + nb + k] = rest[k]
            theirs[2 + nb + k] = rest[k]
        end
        local my = evaluate(mine, 7)
        local best_opp, ties = -1, 0
        local pos = need_board
        for _p = 1, opponents do
            theirs[1], theirs[2] = rest[pos + 1], rest[pos + 2]
            pos = pos + 2
            local s = evaluate(theirs, 7)
            if s > best_opp then best_opp, ties = s, (s == my) and 1 or 0
            elseif s == best_opp and s == my then ties = ties + 1 end
            if best_opp > my then break end
        end
        if my > best_opp then total = total + 1
        elseif my == best_opp then total = total + 1 / (ties + 1) end
        n = n + 1
        if n % 16 == 0 then
            if yield then yield() end
            if deadline and n >= min_samples and now() >= deadline then break end
        end
    end
    return total / n, n
end

-- The action for seat i given its equity. Returns kind, amount (raise-to), why (a short
-- reason, for tests and logs).
function Bots.decide(game, i, eq, rng)
    local p = game.seats[i]
    local pers = Bots.PERSONALITIES[p.kind] or Bots.PERSONALITIES.tag
    local o = game:options(i)
    local live = game:counts()
    local opponents = max(1, live - 1)
    local rel = eq * (opponents + 1)              -- 1 = an average hand at this table
    local r = rng:next()
    local function raiseTo(fraction)
        local to = game:raiseTo(i, fraction)
        -- Little left behind after this raise: put it all in.
        if o.max_to - to < 0.25 * (o.pot + to - o.bet) then to = o.max_to end
        return to
    end
    if o.to_call == 0 then
        if o.can_raise and rel >= pers.value and r < pers.raise_freq then
            return "raise", raiseTo(pers.size), "value"
        end
        if o.can_raise and rel >= pers.open and r < 0.3 * pers.raise_freq then
            return "raise", raiseTo(pers.size * 0.6), "thin"
        end
        if o.can_raise and r > 1 - pers.bluff then
            return "raise", raiseTo(pers.size), "bluff"
        end
        return "check", nil, "check"
    end
    local pot_odds = o.to_call / (o.pot + o.to_call)
    -- A call that risks much of the stack needs more than bare pot odds.
    local risk = o.call / max(1, o.stack + o.bet)
    local need = pot_odds * pers.call + ((risk > 0.4) and 0.08 or 0)
    if o.can_raise and rel >= pers.value * 1.15 and r < pers.raise_freq then
        return "raise", raiseTo(pers.size), "value raise"
    end
    if o.can_raise and r > 1 - pers.bluff * 0.35 and risk < 0.5 then
        return "raise", raiseTo(pers.size), "bluff raise"
    end
    if eq >= need and (rel >= pers.open or eq >= pot_odds * 1.5) then
        return "call", nil, "odds"
    end
    -- The calling station's habit: small bets get called with almost anything.
    if p.kind == "station" and pot_odds < 0.3 and risk < 0.3 then
        return "call", nil, "habit"
    end
    return "fold", nil, "fold"
end

-- Equity plus decision for the seat to act. o: samples, min_samples, deadline, now,
-- yield (see Bots.equity). Returns kind, amount, info {eq, samples, why}.
function Bots.think(game, i, o)
    o = o or {}
    local p = game.seats[i]
    local rng = Cards.rngFrom(game.bot_rng)
    local live = game:counts()
    local eq, n = Bots.equity(p.hole, game.board, live - 1, {
        rng = rng, samples = o.samples or 800, min_samples = o.min_samples,
        deadline = o.deadline, now = o.now, yield = o.yield,
    })
    local kind, amount, why = Bots.decide(game, i, eq, rng)
    game.bot_rng = rng.state
    return kind, amount, { eq = eq, samples = n, why = why }
end

return Bots
