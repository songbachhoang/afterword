--[[--
Cards for Texas Hold'em: a 52-card deck and a seedable shuffle.

A card is a number 0..51: rank = card % 13 (0 = two .. 12 = ace), suit = card // 13
(0 = spades, 1 = hearts, 2 = diamonds, 3 = clubs). Pure Lua, no KOReader modules.

The random numbers come from our own generator (Park-Miller "minimal standard", multiplier
48271), not math.random, so a seed gives the same deal on every machine and in the tests.
Its whole state is one number, which saves with the game.
--]]

local floor = math.floor

local Cards = {}

Cards.RANKS = { "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A" }
Cards.SUITS = { "s", "h", "d", "c" }
-- Unicode suits: black suits filled, red suits outlined, so they differ in grayscale.
Cards.SUIT_GLYPH = { 0x2660, 0x2661, 0x2662, 0x2663 }     -- ♠ ♡ ♢ ♣
Cards.SUIT_FILLED = { 0x2660, 0x2665, 0x2666, 0x2663 }    -- ♠ ♥ ♦ ♣
Cards.RED = { false, true, true, false }

function Cards.rank(c) return c % 13 end
function Cards.suit(c) return floor(c / 13) end
function Cards.card(rank, suit) return suit * 13 + rank end

-- "As", "10h", "Td", "2c" <-> card number.
function Cards.name(c)
    return Cards.RANKS[c % 13 + 1] .. Cards.SUITS[floor(c / 13) + 1]
end

local RANK_OF = { T = 8 }
for i, r in ipairs(Cards.RANKS) do RANK_OF[r] = i - 1 end
local SUIT_OF = { s = 0, h = 1, d = 2, c = 3 }

function Cards.parse(s)
    local r, su = s:match("^(%w%w?)([shdc])$")
    if not r or RANK_OF[r:upper()] == nil then return nil end
    return SUIT_OF[su] * 13 + RANK_OF[r:upper()]
end

-- "As Kd 10h" -> { cards }
function Cards.parseList(s)
    local out = {}
    for w in s:gmatch("%S+") do
        local c = Cards.parse(w)
        assert(c, "bad card " .. w)
        out[#out + 1] = c
    end
    return out
end

function Cards.listName(cards)
    local out = {}
    for i, c in ipairs(cards) do out[i] = Cards.name(c) end
    return table.concat(out, " ")
end

---------------------------------------------------------------------------
-- Random numbers
---------------------------------------------------------------------------
local Rng = {}
Rng.__index = Rng
local MOD = 2147483647

-- seed: any number; state is kept in 1 .. MOD-1.
function Cards.rng(seed)
    local s = floor(tonumber(seed) or 1) % MOD
    if s <= 0 then s = s + MOD - 1 end
    local r = setmetatable({ state = s }, Rng)
    -- Small seeds give small first numbers; a few steps mix them in.
    for _i = 1, 8 do r:next() end
    return r
end

-- Rebuilds a generator from a saved state (a plain number).
function Cards.rngFrom(state)
    return setmetatable({ state = state }, Rng)
end

-- A float in [0, 1).
function Rng:next()
    local s = (self.state * 48271) % MOD
    self.state = s
    return (s - 1) / (MOD - 1)
end

-- An integer in 1 .. n.
function Rng:int(n)
    return floor(self:next() * n) + 1
end

---------------------------------------------------------------------------
-- Deck
---------------------------------------------------------------------------
function Cards.deck()
    local d = {}
    for c = 0, 51 do d[c + 1] = c end
    return d
end

-- Fisher-Yates, in place.
function Cards.shuffle(deck, rng)
    for i = #deck, 2, -1 do
        local j = rng:int(i)
        deck[i], deck[j] = deck[j], deck[i]
    end
    return deck
end

return Cards
