--[[--
Poker hand evaluator: the best five-card hand from 5, 6 or 7 cards, as one number where
higher is better. Pure Lua (LuaJIT's built-in `bit` library), no KOReader modules.

score = category * 16^5 + five ranks (0..12) in base 16, most important first, so two
scores compare with < and ties mean a split pot.

Categories: 0 high card, 1 pair, 2 two pair, 3 three of a kind, 4 straight, 5 flush,
6 full house, 7 four of a kind, 8 straight flush (a royal flush is the ace-high one).

How: one pass over the cards builds bit masks of the ranks seen at least once, twice,
three and four times, plus one rank mask per suit; small lookup tables (8,192 entries,
built once) give the highest rank, straight and bit count of any mask. No sorting and no
tables built per call, so it runs millions of times a second on a desktop.
--]]

local bit = require("bit")
local band, bor, bnot, lshift = bit.band, bit.bor, bit.bnot, bit.lshift
local floor = math.floor

local Eval = {}

local B5, B4, B3, B2 = 16 ^ 5, 16 ^ 4, 16 ^ 3, 16 ^ 2
Eval.CATEGORY_BASE = B5

-- Lookup tables over 13-bit rank masks.
local HIGH, POP, STRAIGHT = {}, {}, {}
do
    HIGH[0], POP[0] = -1, 0
    for m = 1, 8191 do
        local h, p = -1, 0
        for r = 0, 12 do
            if band(m, lshift(1, r)) ~= 0 then h, p = r, p + 1 end
        end
        HIGH[m], POP[m] = h, p
        -- Highest straight: five ranks in a row; the wheel (A-2-3-4-5) is five high (rank 3).
        local top = -1
        for t = 12, 4, -1 do
            if band(m, lshift(31, t - 4)) == lshift(31, t - 4) then top = t break end
        end
        if top < 0 and band(m, 0x100F) == 0x100F then top = 3 end
        STRAIGHT[m] = top
    end
    STRAIGHT[0] = -1
end

local RBIT, SUIT = {}, {}
for c = 0, 51 do
    RBIT[c] = lshift(1, c % 13)
    SUIT[c] = floor(c / 13)
end

-- The top k ranks of mask m as base-16 digits, filling `k` slots.
local function top(m, k)
    local v = 0
    for _i = 1, k do
        local h = HIGH[m]
        v = v * 16 + (h >= 0 and h or 0)
        if h >= 0 then m = band(m, bnot(lshift(1, h))) end
    end
    return v
end

-- cards: array of card numbers (0..51); n: how many to use (default #cards, 5..7).
function Eval.evaluate(cards, n)
    n = n or #cards
    local m1, m2, m3, m4 = 0, 0, 0, 0
    local s0, s1, s2, s3 = 0, 0, 0, 0
    for i = 1, n do
        local c = cards[i]
        local b = RBIT[c]
        m4 = bor(m4, band(m3, b))
        m3 = bor(m3, band(m2, b))
        m2 = bor(m2, band(m1, b))
        m1 = bor(m1, b)
        local s = SUIT[c]
        if s == 0 then s0 = bor(s0, b) elseif s == 1 then s1 = bor(s1, b)
        elseif s == 2 then s2 = bor(s2, b) else s3 = bor(s3, b) end
    end
    -- With at most 7 cards, a flush rules out four of a kind and a full house.
    local fm = (POP[s0] >= 5 and s0) or (POP[s1] >= 5 and s1) or (POP[s2] >= 5 and s2) or (POP[s3] >= 5 and s3)
    if fm then
        local st = STRAIGHT[fm]
        if st >= 0 then return 8 * B5 + st * B4 end
        return 5 * B5 + top(fm, 5)
    end
    if m4 ~= 0 then
        local q = HIGH[m4]
        return 7 * B5 + q * B4 + HIGH[band(m1, bnot(lshift(1, q)))] * B3
    end
    if m3 ~= 0 then
        local t = HIGH[m3]
        local rest = band(m2, bnot(lshift(1, t)))
        if rest ~= 0 then return 6 * B5 + t * B4 + HIGH[rest] * B3 end
    end
    local st = STRAIGHT[m1]
    if st >= 0 then return 4 * B5 + st * B4 end
    if m3 ~= 0 then
        local t = HIGH[m3]
        return 3 * B5 + t * B4 + top(band(m1, bnot(lshift(1, t))), 2) * B2
    end
    if m2 ~= 0 then
        local p1 = HIGH[m2]
        local rest = band(m2, bnot(lshift(1, p1)))
        if rest ~= 0 then
            local p2 = HIGH[rest]
            local k = HIGH[band(m1, bnot(bor(lshift(1, p1), lshift(1, p2))))]
            return 2 * B5 + p1 * B4 + p2 * B3 + k * B2
        end
        return 1 * B5 + p1 * B4 + top(band(m1, bnot(lshift(1, p1))), 3) * 16
    end
    return top(m1, 5)
end

function Eval.category(score)
    return floor(score / B5)
end

-- The five rank digits of a score, most important first.
function Eval.ranks(score)
    local out = {}
    local v = score % B5
    for i = 5, 1, -1 do
        out[i] = v % 16
        v = floor(v / 16)
    end
    return out
end

Eval.CATEGORY_NAMES = { [0] = "high card", "pair", "two pair", "three of a kind", "straight", "flush",
    "full house", "four of a kind", "straight flush" }

local ONE = { "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "jack", "queen", "king", "ace" }
local MANY = { "twos", "threes", "fours", "fives", "sixes", "sevens", "eights", "nines", "tens", "jacks", "queens",
    "kings", "aces" }

-- "two pair, kings and sevens", "a flush, ace high", "a royal flush".
function Eval.describe(score)
    local cat, r = Eval.category(score), Eval.ranks(score)
    local one = function(i) return ONE[r[i] + 1] end
    local many = function(i) return MANY[r[i] + 1] end
    if cat == 8 then
        if r[1] == 12 then return "a royal flush" end
        return "a straight flush, " .. one(1) .. " high"
    elseif cat == 7 then return "four " .. many(1)
    elseif cat == 6 then return "a full house, " .. many(1) .. " full of " .. many(2)
    elseif cat == 5 then return "a flush, " .. one(1) .. " high"
    elseif cat == 4 then return "a straight, " .. one(1) .. " high"
    elseif cat == 3 then return "three " .. many(1)
    elseif cat == 2 then return "two pair, " .. many(1) .. " and " .. many(2)
    elseif cat == 1 then return "a pair of " .. many(1)
    end
    return one(1) .. " high"
end

-- Which of `cards` make up the best five (for highlighting), as a set {card = true}.
function Eval.bestFive(cards)
    local n = #cards
    local best, set = -1, nil
    local pick = {}
    -- At most C(7,5) = 21 combinations.
    local function rec(start, k)
        if k > 5 then
            local s = Eval.evaluate(pick, 5)
            if s > best then
                best, set = s, {}
                for i = 1, 5 do set[pick[i]] = true end
            end
            return
        end
        for i = start, n - (5 - k) do
            pick[k] = cards[i]
            rec(i + 1, k + 1)
        end
    end
    rec(1, 1)
    return set or {}, best
end

return Eval
