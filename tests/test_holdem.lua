-- luacheck: no max line length
-- Texas Hold'em: evaluator (exhaustive 5-card counts), table rules (min raise, all-in,
-- side pots, split pots, busting, button), bots (equity, personalities, determinism).
-- Usage: luajit tests/test_holdem.lua            (about 2 s)
--        HOLDEM_FULL=1 luajit tests/test_holdem.lua   (also all 133,784,560 seven-card hands, ~25 s more)
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Cards = require("afterword/games/holdem/cards")
local Eval = require("afterword/games/holdem/evaluator")
local Game = require("afterword/games/holdem/game")
local Bots = require("afterword/games/holdem/bots")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-58s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end
local function near(name, got, want, tol)
    local ok = math.abs(got - want) <= tol
    if not ok then failed = failed + 1 end
    print(string.format("%-58s %s", name, ok and string.format("ok (%.3f)", got)
        or string.format("FAIL: got %.4f, want %.4f ± %.4f", got, want, tol)))
end
local function score(s) return Eval.evaluate(Cards.parseList(s)) end
local function desc(s) return Eval.describe(score(s)) end

---------------------------------------------------------------------------
-- Cards
---------------------------------------------------------------------------
check("card names round-trip", Cards.listName(Cards.parseList("As 10h 2c Kd")), "As 10h 2c Kd")
check("T is ten", Cards.parse("Td"), Cards.parse("10d"))
do
    local a, b = Cards.shuffle(Cards.deck(), Cards.rng(99)), Cards.shuffle(Cards.deck(), Cards.rng(99))
    check("same seed, same shuffle", table.concat(a, ","), table.concat(b, ","))
    local c = Cards.shuffle(Cards.deck(), Cards.rng(100))
    check("other seed, other shuffle", table.concat(a, ",") ~= table.concat(c, ","), true)
    local seen, n = {}, 0
    for _i, x in ipairs(a) do if not seen[x] then seen[x], n = true, n + 1 end end
    check("shuffle keeps 52 distinct cards", n, 52)
    -- Every position gets every card about equally often.
    local rng, hits = Cards.rng(5), 0
    for _i = 1, 52000 do if Cards.shuffle(Cards.deck(), rng)[1] == 0 then hits = hits + 1 end end
    near("shuffle is uniform (first card = 2s, of 52000)", hits / 52000, 1 / 52, 0.004)
end

---------------------------------------------------------------------------
-- Evaluator
---------------------------------------------------------------------------
do
    local t0 = os.clock()
    local counts = {}
    for k = 0, 8 do counts[k] = 0 end
    local h, floor, B = {}, math.floor, Eval.CATEGORY_BASE
    for a = 0, 47 do h[1] = a for b = a + 1, 48 do h[2] = b for c = b + 1, 49 do h[3] = c
        for d = c + 1, 50 do h[4] = d for e = d + 1, 51 do h[5] = e
            local k = floor(Eval.evaluate(h, 5) / B)
            counts[k] = counts[k] + 1
        end end end end end
    local dt = os.clock() - t0
    local want = { [8] = 40, [7] = 624, [6] = 3744, [5] = 5108, [4] = 10200, [3] = 54912, [2] = 123552,
                   [1] = 1098240, [0] = 1302540 }
    for k = 8, 0, -1 do check("5-card hands: " .. Eval.CATEGORY_NAMES[k], counts[k], want[k]) end
    print(string.format("  all 2,598,960 five-card hands in %.2f s (%.1f M evaluations/s)", dt, 2.59896 / dt))
end

if os.getenv("HOLDEM_FULL") then
    local t0 = os.clock()
    local counts = {}
    for k = 0, 8 do counts[k] = 0 end
    local h, floor, B = {}, math.floor, Eval.CATEGORY_BASE
    for a = 0, 45 do h[1] = a for b = a + 1, 46 do h[2] = b for c = b + 1, 47 do h[3] = c
        for d = c + 1, 48 do h[4] = d for e = d + 1, 49 do h[5] = e for f = e + 1, 50 do h[6] = f
            for g = f + 1, 51 do h[7] = g
                local k = floor(Eval.evaluate(h, 7) / B)
                counts[k] = counts[k] + 1
            end end end end end end end
    local want = { [8] = 41584, [7] = 224848, [6] = 3473184, [5] = 4047644, [4] = 6180020, [3] = 6461620,
                   [2] = 31433400, [1] = 58627800, [0] = 23294460 }
    for k = 8, 0, -1 do check("7-card hands: " .. Eval.CATEGORY_NAMES[k], counts[k], want[k]) end
    print(string.format("  all 133,784,560 seven-card hands in %.1f s", os.clock() - t0))
end

-- Seven cards scored directly agree with the best of their 21 five-card hands.
do
    local rng, deck, bad = Cards.rng(2024), Cards.deck(), 0
    for _i = 1, 20000 do
        Cards.shuffle(deck, rng)
        local seven = { deck[1], deck[2], deck[3], deck[4], deck[5], deck[6], deck[7] }
        local _set, best = Eval.bestFive(seven)
        if best ~= Eval.evaluate(seven) then bad = bad + 1 end
    end
    check("7 cards = best of 21 fives (20,000 random hands)", bad, 0)
    local t0, s = os.clock(), 0
    local hands = {}
    for k = 1, 1000 do
        Cards.shuffle(deck, rng)
        hands[k] = { deck[1], deck[2], deck[3], deck[4], deck[5], deck[6], deck[7] }
    end
    for _r = 1, 1000 do for k = 1, 1000 do s = s + Eval.evaluate(hands[k], 7) end end
    print(string.format("  seven-card speed: %.1f M evaluations/s (Kobo ~15x slower)", 1 / (os.clock() - t0)))
end

check("wheel is a straight", desc("As 2d 3c 4h 5s"), "a straight, five high")
check("wheel loses to six-high straight", score("As 2d 3c 4h 5s") < score("2d 3c 4h 5s 6c"), true)
check("broadway", desc("As Kd Qc Jh 10s"), "a straight, ace high")
check("K-A-2-3-4 is no straight", desc("Kd As 2d 3c 4h"), "ace high")
check("royal flush", desc("As Ks Qs Js 10s 2d 3c"), "a royal flush")
check("steel wheel", desc("Ah 2h 3h 4h 5h Kh Qh"), "a straight flush, five high")
check("four of a kind + best kicker", desc("9s 9h 9d 9c 2s Ks 3d"), "four nines")
check("quads kicker counts", score("9s 9h 9d 9c Ks") > score("9s 9h 9d 9c Qs"), true)
check("two trips make a full house", desc("Ks Kh Kd 7s 7h 7d 2c"), "a full house, kings full of sevens")
check("flush beats straight in 7 cards", desc("2h 5h 9h Jh Kh 10s Qd"), "a flush, king high")
check("two pair", desc("Ks Kh 7d 7s 2c"), "two pair, kings and sevens")
check("three pairs: best two + best kicker", score("Ks Kh 7d 7s 4c 4d 2c") == score("Ks Kh 7d 7s 4c"), true)
check("pair of jacks", desc("Js Jd 3c 8h 9s"), "a pair of jacks")
check("pair kickers compare", score("Js Jd Ac 8h 9s") > score("Js Jd Kc Qh 9s"), true)
check("high card", desc("2s 5d 9c Jh Ks"), "king high")
check("same hand, other suits: tie", score("As Kd Qh 9c 7s") == score("Ah Kc Qs 9d 7c"), true)

---------------------------------------------------------------------------
-- Table rules
---------------------------------------------------------------------------
local function table4(stacks, seed)
    local g = Game.new{ seed = seed or 1, hands_per_level = 0, players = {
        { name = "You", kind = "human" }, { name = "Mai", kind = "tag" },
        { name = "Long", kind = "station" }, { name = "Vy", kind = "bluffer" } } }
    for i, s in ipairs(stacks or {}) do g.seats[i].stack = s end
    return g
end
-- Rigs the next hand: hole cards per seat and the board, by name.
local function rig(g, holes, board)
    local deck = {}
    local order = {}
    local i = g.button
    for _k = 1, g:aliveCount() do i = g:nextAlive(i); table.insert(order, i) end
    for round = 1, 2 do
        for _k, s in ipairs(order) do table.insert(deck, Cards.parse(holes[s][round])) end
    end
    local b = Cards.parseList(board)
    local burn = { 0 }
    for _k, c in ipairs({ burn[1], b[1], b[2], b[3], burn[1], b[4], burn[1], b[5] }) do table.insert(deck, c) end
    g.deck, g.deck_pos = deck, 0
    for _k, p in ipairs(g.seats) do p.hole = {} end
    for round = 1, 2 do for _k, s in ipairs(order) do g.seats[s].hole[round] = deck[(round - 1) * #order + _k] end end
    g.deck_pos = 2 * #order
end

do
    local g = table4(nil, 7)
    g.button = 4                                 -- next hand: button seat 1, SB 2, BB 3, seat 4 first
    g:startHand()
    check("button moves to seat 1", g.button, 1)
    check("blinds posted: SB 5, BB 10", g.seats[2].bet .. "/" .. g.seats[3].bet, "5/10")
    check("first to act is left of the big blind", g.turn, 4)
    check("each player has 2 cards", #g.seats[1].hole + #g.seats[4].hole, 4)
    local o = g:options(4)
    check("to call 10, min raise to 20", o.to_call .. "/" .. o.min_to, "10/20")
    check("raise below the minimum is lifted to it", (g:act(4, "raise", 15)) and g.seats[4].bet, 20)
    o = g:options(1)
    check("re-raise minimum is +10 again", o.min_to, 30)
    g:act(1, "raise", 70)                         -- a raise of 50
    check("after a 50 raise, the next minimum is 120", g:options(2).min_to, 120)
    g:act(2, "fold")
    g:act(3, "fold")
    g:act(4, "call")
    check("flop dealt after the calls", g.street .. " " .. #g.board, "flop 3")
    check("after the flop the first live seat left of the button acts", g.turn, 4)
    check("pot is 155", g:pot(), 155)
    g:act(4, "check")
    g:act(1, "check")
    check("checked through to the turn", g.street, "turn")
    g:act(4, "raise", 50)
    g:act(1, "fold")
    check("uncontested: seat 4 wins", g.result.pots[1].winners[1], 4)
    check("uncalled bet is returned, pot 155 won", g.seats[4].stack, 1000 - 70 + 155)
    check("chips are conserved", g:chips(), 4000)
end

-- Big blind's option: everyone limps, the big blind may still raise.
do
    local g = table4(nil, 3)
    g.button = 4
    g:startHand()
    g:act(4, "call"); g:act(1, "call"); g:act(2, "call")
    check("big blind gets the option", g.turn, 3)
    check("big blind may check", g:options(3).can_check, true)
    g:act(3, "check")
    check("then the flop", g.street, "flop")
end

-- Heads-up: button posts the small blind and acts first before the flop, last after.
do
    local g = table4({ 1000, 1000, 0, 0 }, 3)
    g.seats[3].out, g.seats[4].out = true, true
    g.button = 2
    g:startHand()
    check("heads-up: button is seat 1 and posts the small blind", g.button .. " " .. g.seats[1].bet, "1 5")
    check("heads-up: button acts first preflop", g.turn, 1)
    g:act(1, "call"); g:act(2, "check")
    check("heads-up: big blind acts first after the flop", g.turn, 2)
end

-- Side pots: three all-ins of different sizes.
do
    local g = table4({ 100, 300, 600, 1000 }, 11)
    g.button = 4
    g:startHand()                                   -- button 1, SB 2, BB 3, seat 4 first
    rig(g, { { "As", "Ad" }, { "Ks", "Kd" }, { "Qs", "Qd" }, { "2c", "7h" } }, "3c 8d 9h Js 4s")
    g:act(4, "call")
    g:act(1, "allin")                               -- 100
    g:act(2, "allin")                               -- 300
    g:act(3, "allin")                               -- 600
    g:act(4, "call")                                -- seat 4 calls 600, folds later? no: all called
    check("all-in: board runs out to the river", #g.board, 5)
    check("showdown reached", g.street, "done")
    local pots = g.result.pots
    check("three pots", #pots, 3)
    check("main pot 4 x 100", pots[1].amount, 400)
    check("side pot 1: 3 x 200", pots[2].amount, 600)
    check("side pot 2: 2 x 300", pots[3].amount, 600)
    check("aces win the main pot", pots[1].winners[1], 1)
    check("kings win side pot 1", pots[2].winners[1], 2)
    check("queens win side pot 2", pots[3].winners[1], 3)
    check("stacks: aces 400", g.seats[1].stack, 400)
    check("stacks: kings 600", g.seats[2].stack, 600)
    check("stacks: queens 600", g.seats[3].stack, 600)
    check("stacks: 7-2 keeps 400", g.seats[4].stack, 400)
    check("nobody busts with chips back", g.seats[1].out, false)
    check("chips are conserved", g:chips(), 2000)
end

-- Side pot where the short all-in has the best hand and a folded player paid in.
do
    local g = table4({ 50, 1000, 1000, 1000 }, 12)
    g.button = 4
    g:startHand()
    rig(g, { { "As", "Ad" }, { "Ks", "Kd" }, { "Qs", "Qd" }, { "2c", "7h" } }, "3c 8d 9h Js 4s")
    g:act(4, "raise", 40)                           -- seat 4 raises, later folds
    g:act(1, "allin")                               -- 50: not a full raise (needs 70)
    check("short all-in doesn't reopen raising for seat 4", (function()
        g:act(2, "call"); g:act(3, "call")
        return g:options(4).can_raise
    end)(), false)
    g:act(4, "fold")
    check("flop after the fold", g.street, "flop")
    g:act(2, "raise", 100); g:act(3, "call")
    g:act(2, "check"); g:act(3, "check")
    g:act(2, "check"); g:act(3, "check")
    check("showdown", g.street, "done")
    local pots = g.result.pots
    check("main pot: 3 x 50 + 40 folded", pots[1].amount, 190)
    check("side pot: kings and queens, 2 x 100", pots[2].amount, 200)
    check("aces win only the main pot", g.seats[1].stack, 190)
    check("kings win the side pot", g.seats[2].stack, 1000 - 150 + 200)
    check("seat 4 lost its 40", g.seats[4].stack, 960)
    check("chips are conserved", g:chips(), 3050)
end

-- Split pot: the board plays; odd chip to the first winner left of the button.
do
    local g = table4(nil, 13)
    g.button = 4
    g:startHand()
    rig(g, { { "2s", "3d" }, { "2h", "3c" }, { "4s", "5d" }, { "6c", "7c" } }, "As Ks Qd Jh 10c")
    g:act(4, "call"); g:act(1, "call"); g:act(2, "call"); g:act(3, "check")
    for _s = 1, 3 do for _k = 1, 4 do g:act(g.turn, "check") end end
    local pot = g.result.pots[1]
    check("split four ways (board straight)", #pot.winners, 4)
    check("each gets back 10", g.seats[1].stack .. " " .. g.seats[4].stack, "1000 1000")
    check("description", pot.desc, "a straight, ace high")
end
do
    local g = table4(nil, 14)
    g.button = 4
    g:startHand()
    rig(g, { { "Ah", "2d" }, { "Ad", "2c" }, { "Kc", "Qd" }, { "Jc", "9c" } }, "As 7s 7d 4h 3c")
    g:act(4, "fold"); g:act(1, "call"); g:act(2, "raise", 25)   -- SB completes to 25: total pot 25+25+10(BB)
    g:act(3, "fold"); g:act(1, "call")
    for _s = 1, 3 do g:act(g.turn, "check"); g:act(g.turn, "check") end
    local pot = g.result.pots[1]
    check("split pot between two aces", #pot.winners, 2)
    check("pot 60 splits 30/30", g.seats[1].stack .. " " .. g.seats[2].stack, "1005 1005")
end
do
    local g = table4({ 1000, 1000, 17, 1000 }, 15)
    g.button = 4
    g:startHand()
    rig(g, { { "Ah", "2d" }, { "Ad", "2c" }, { "Kc", "Qd" }, { "Jc", "9c" } }, "As 7s 7d 4h 3c")
    g:act(4, "call"); g:act(1, "call"); g:act(2, "call")
    g:act(3, "allin")                               -- 17: not a full raise
    g:act(4, "fold"); g:act(1, "call"); g:act(2, "call")
    while g.turn do g:act(g.turn, "check") end
    -- Pot: 3 x 17 + 10 = 61; the aces split 30 + 31, the odd chip to seat 2 (first left of the button).
    check("odd chip goes to the first winner left of the button", g.seats[1].stack .. " " .. g.seats[2].stack,
        (1000 - 17 + 30) .. " " .. (1000 - 17 + 31))
    check("short big blind busts", g.seats[3].out, true)
    check("chips are conserved", g:chips(), 3017)
end

-- Busting and the button skipping empty seats.
do
    local g = table4({ 1000, 20, 1000, 1000 }, 16)
    g.button = 4
    g:startHand()
    rig(g, { { "As", "Ad" }, { "Ks", "Kd" }, { "Qs", "Qd" }, { "2c", "7h" } }, "3c 8d 9h Js 4s")
    g:act(4, "fold"); g:act(1, "raise", 100); g:act(2, "allin"); g:act(3, "fold")
    check("seat 2 busts", g.seats[2].out, true)
    check("game is not over", g:over(), nil)
    g:startHand()
    check("button moves on to seat 3, skipping seat 2", g.button, 3)
    check("busted seat gets no cards", #g.seats[2].hole, 0)
    check("blinds: SB seat 4, BB seat 1", g.sb_seat .. " " .. g.bb_seat, "4 1")
end
do
    local g = table4({ 10, 1000, 1000, 1000 }, 17)
    g.button = 2
    g:startHand()                                     -- SB 4, BB 1 is all-in for 10 posting
    check("short big blind is all-in", g.seats[1].allin, true)
    rig(g, { { "2c", "7h" }, { "As", "Ad" }, { "Ks", "Kd" }, { "Qs", "Qd" } }, "3c 8d 9h Js 4s")
    g:act(2, "call"); g:act(3, "fold"); g:act(4, "call")
    while g.turn do g:act(g.turn, "check") end
    check("human busts: game lost", g:over(), "lost")
    check("no new hand after the game is over", g:startHand(), false)
end

-- Blinds go up.
do
    local g = Game.new{ seed = 1, hands_per_level = 2, players = { { name = "a" }, { name = "b" } } }
    g:startHand(); g.street = "done"
    g:startHand(); g.street = "done"
    check("level 1 for two hands", g.level, 1)
    g:startHand()
    check("then level 2 (10/20)", select(2, g:blinds()), 20)
end

-- Save and restore: plain data only.
do
    local g = table4(nil, 21)
    g:startHand()
    local function plain(t, seen)
        seen = seen or {}
        if seen[t] then return false end
        seen[t] = true
        for k, v in pairs(t) do
            if type(k) == "table" or type(v) == "function" or type(v) == "userdata" then return false end
            if type(v) == "table" and not plain(v, seen) then return false end
        end
        return true
    end
    check("game state is plain data (saveable)", plain(g), true)
    local copy = Game.restore(g)
    check("restored game knows whose turn it is", copy.turn, g.turn)
end

---------------------------------------------------------------------------
-- Bots
---------------------------------------------------------------------------
do
    local rng = Cards.rng(3)
    near("AA vs 1 random hand ~85%", Bots.equity(Cards.parseList("As Ad"), {}, 1, { rng = rng, samples = 20000 }), 0.852, 0.012)
    near("72o vs 1 random hand ~35%", Bots.equity(Cards.parseList("7s 2d"), {}, 1, { rng = rng, samples = 20000 }), 0.346, 0.012)
    near("AA vs 3 random hands ~64%", Bots.equity(Cards.parseList("As Ad"), {}, 3, { rng = rng, samples = 20000 }), 0.64, 0.015)
    near("nut flush on the river vs 1 ~ 100%", Bots.equity(Cards.parseList("As Ks"), Cards.parseList("2s 7s 9s Jd 4c"), 1,
        { rng = rng, samples = 2000 }), 0.99, 0.011)
    local e1 = Bots.equity(Cards.parseList("Qs Jd"), {}, 2, { rng = Cards.rng(9), samples = 500 })
    local e2 = Bots.equity(Cards.parseList("Qs Jd"), {}, 2, { rng = Cards.rng(9), samples = 500 })
    check("equity is reproducible with a seed", e1, e2)
    -- Deadline: stops early once the minimum is in.
    local clock = 0
    local _eq, n = Bots.equity(Cards.parseList("Qs Jd"), {}, 3, { rng = rng, samples = 100000, min_samples = 64,
        deadline = 0.05, now = function() clock = clock + 0.1; return clock end })
    check("deadline stops sampling after the minimum", n, 64)
    local t0 = os.clock()
    local _e, k = Bots.equity(Cards.parseList("Qs Jd"), {}, 3, { rng = rng, samples = 20000 })
    local dt = os.clock() - t0
    print(string.format("  equity vs 3 opponents: %.0f samples/s here, ~%.0f/s on a Kobo", k / dt, k / dt / 15))
end

-- Personalities, measured over many all-bot hands: how often each puts money in before the flop.
do
    local g = Game.new{ seed = 5, hands_per_level = 0, players = {
        { name = "A", kind = "tag" }, { name = "B", kind = "station" }, { name = "C", kind = "bluffer" },
        { name = "D", kind = "station" } } }
    local vpip, seen, raises, acts = {}, {}, {}, {}
    local hands = 0
    local t0 = os.clock()
    local decisions = 0
    while hands < 300 do
        for _i, p in ipairs(g.seats) do p.stack, p.out = 1000, false end
        g:startHand()
        hands = hands + 1
        local put = {}
        while g.turn do
            local i = g.turn
            local kind, amount = Bots.think(g, i, { samples = 150 })
            decisions = decisions + 1
            local k = g.seats[i].kind
            acts[k] = (acts[k] or 0) + 1
            if kind == "raise" then raises[k] = (raises[k] or 0) + 1 end
            if g.street == "preflop" and (kind == "call" or kind == "raise") and i ~= g.bb_seat then put[i] = true end
            assert(g:act(i, kind, amount))
            assert(g:chips() == 4000, "chips conserved")
        end
        for i, p in ipairs(g.seats) do
            if i ~= g.bb_seat then
                seen[p.kind] = (seen[p.kind] or 0) + 1
                if put[i] then vpip[p.kind] = (vpip[p.kind] or 0) + 1 end
            end
        end
    end
    local function pct(t, k, n) return (t[k] or 0) / n[k] end
    print(string.format("  300 hands, %d decisions at 150 samples: %.1f ms per decision here", decisions,
        (os.clock() - t0) * 1000 / decisions))
    print(string.format("  plays before the flop: tight %.0f%%, station %.0f%%, bluffer %.0f%%",
        100 * pct(vpip, "tag", seen), 100 * pct(vpip, "station", seen), 100 * pct(vpip, "bluffer", seen)))
    print(string.format("  share of actions that bet/raise: tight %.0f%%, station %.0f%%, bluffer %.0f%%",
        100 * pct(raises, "tag", acts), 100 * pct(raises, "station", acts), 100 * pct(raises, "bluffer", acts)))
    check("tight plays fewer hands than the station", pct(vpip, "tag", seen) < pct(vpip, "station", seen), true)
    check("station plays most hands (> 50%)", pct(vpip, "station", seen) > 0.5, true)
    check("bluffer raises more than the station", pct(raises, "bluffer", acts) > 2 * pct(raises, "station", acts), true)
end

-- The same seed plays the same game.
do
    local function play(seed)
        local g = Game.new{ seed = seed, players = { { name = "A", kind = "tag" }, { name = "B", kind = "station" },
            { name = "C", kind = "bluffer" } } }
        local out = {}
        for _h = 1, 20 do
            if not g:startHand() then break end
            while g.turn do
                local kind, amount = Bots.think(g, g.turn, { samples = 100 })
                table.insert(out, g.turn .. kind .. (amount or ""))
                g:act(g.turn, kind, amount)
            end
        end
        return table.concat(out, ",")
    end
    check("seeded bot games are reproducible", play(77), play(77))
end

-- Bot facing an all-in with junk folds; with the nuts calls.
do
    local g = table4(nil, 31)
    g.button = 4
    g:startHand()
    rig(g, { { "As", "Ad" }, { "7s", "2d" }, { "Ks", "Kd" }, { "Qs", "Qd" } }, "3c 8d 9h Js 4s")
    g:act(4, "fold"); g:act(1, "allin")
    local kind = Bots.think(g, 2, { samples = 400 })
    check("tight bot folds 7-2 to an all-in", kind, "fold")
    g:act(2, "fold")
    g.seats[3].kind = "tag"
    kind = Bots.think(g, 3, { samples = 400 })
    check("tight bot calls an all-in with kings (pot odds)", kind == "call" or kind == "raise", true)
end

print(failed == 0 and "holdem: ok" or ("holdem: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
