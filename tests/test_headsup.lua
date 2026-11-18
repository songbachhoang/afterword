-- luacheck: no max line length
-- Heads up rules: decks, dealing without repeats, scoring, the time limit, recent words.
-- Usage: luajit tests/test_headsup.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Decks = require("afterword/party/headsup/decks")
local Game = require("afterword/party/headsup/game")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-52s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

-- A fixed random sequence, so every run deals the same way.
local function lcg(seed)
    local s = seed
    return function(n)
        s = (s * 1103515245 + 12345) % 2147483648
        return s % n + 1
    end
end

-- Strict UTF-8: no overlongs, no surrogates, nothing past U+10FFFF.
local function validUtf8(s)
    local i, n = 1, #s
    while i <= n do
        local c = s:byte(i)
        local len, min
        if c < 0x80 then len, min = 1, 0
        elseif c >= 0xC2 and c <= 0xDF then len, min = 2, 0x80
        elseif c >= 0xE0 and c <= 0xEF then len, min = 3, 0x800
        elseif c >= 0xF0 and c <= 0xF4 then len, min = 4, 0x10000
        else return false end
        if i + len - 1 > n then return false end
        local cp = (len == 1) and c or (c % (2 ^ (7 - len)))
        for k = 1, len - 1 do
            local b = s:byte(i + k)
            if b < 0x80 or b > 0xBF then return false end
            cp = cp * 64 + (b - 0x80)
        end
        if cp < min or cp > 0x10FFFF or (cp >= 0xD800 and cp <= 0xDFFF) then return false end
        i = i + len
    end
    return true
end

-- Combining accents (U+0300..U+036F) mean decomposed text, which fonts stack badly.
local function hasCombining(s)
    return s:find("\204[\128-\191]") ~= nil or s:find("\205[\128-\175]") ~= nil
end

---------------------------------------------------------------------------
-- Decks
---------------------------------------------------------------------------
local ids, langs, total = {}, {}, 0
local short_decks, bad_utf8, combining, blank, dup_in_deck = {}, {}, {}, {}, {}
local seen_in = {}
local cross = {}
for _i, d in ipairs(Decks) do
    if ids[d.id] then table.insert(dup_in_deck, "deck id " .. d.id) end
    ids[d.id] = true
    langs[d.lang] = (langs[d.lang] or 0) + 1
    local uniq, n = {}, 0
    for _j, w in ipairs(d.words) do
        if not validUtf8(w) then table.insert(bad_utf8, w) end
        if hasCombining(w) then table.insert(combining, w) end
        if w:match("^%s*$") or w ~= w:gsub("^%s+", ""):gsub("%s+$", "") then table.insert(blank, d.id .. ":" .. w) end
        if uniq[w] then table.insert(dup_in_deck, d.id .. ":" .. w) else n = n + 1 end
        uniq[w] = true
        local other = seen_in[w]
        if other and other ~= d.id then table.insert(cross, w .. " in " .. other .. " and " .. d.id) end
        seen_in[w] = d.id
    end
    if n < 40 then table.insert(short_decks, d.id .. "=" .. n) end
    if not validUtf8(d.title) then table.insert(bad_utf8, d.title) end
    total = total + n
    print(string.format("  deck %-10s %-2s %3d  %s", d.id, d.lang, n, d.title))
end
check("at least 8 decks", #Decks >= 8, true)
check("every deck is English", langs.en, #Decks)
check("every deck has >= 40 unique words", table.concat(short_decks, ", "), "")
check("no duplicate within a deck", table.concat(dup_in_deck, ", "), "")
check("no word in two decks", table.concat(cross, ", "), "")
check("every word and title is valid UTF-8", table.concat(bad_utf8, ", "), "")
check("accented words are precomposed (NFC)", table.concat(combining, ", "), "")
check("no blank or padded words", table.concat(blank, ", "), "")
local function deckById(id)
    for _i, d in ipairs(Decks) do if d.id == id then return d end end
end
check("accents survive in a word", deckById("movies") ~= nil and table.concat(deckById("movies").words, "|"):find("Pokémon", 1, true) ~= nil, true)
print("  total words: " .. total)

---------------------------------------------------------------------------
-- Saved settings from older versions
---------------------------------------------------------------------------
check("language: nothing saved is English", Game.language(nil, Decks), "en")
check("language: saved English stays English", Game.language("en", Decks), "en")
check("language: a saved \"vi\" falls back to English", Game.language("vi", Decks), "en")
check("language: a saved \"both\" falls back to English", Game.language("both", Decks), "en")
local function count(set)
    local n = 0
    for _k in pairs(set) do n = n + 1 end
    return n
end
check("decks: nothing saved chooses every deck", count(Game.chosen(Decks, nil, "en")), #Decks)
check("decks: a saved choice is kept", count(Game.chosen(Decks, { "animals", "food" }, "en")), 2)
check("decks: an empty choice chooses every deck", count(Game.chosen(Decks, {}, "en")), #Decks)
local old = Game.chosen(Decks, { "vanhoa", "convat" }, "en")
check("decks: only removed decks saved chooses every deck", old.animals and old.sports, true)

---------------------------------------------------------------------------
-- Pool
---------------------------------------------------------------------------
local all = {}
for _i, d in ipairs(Decks) do all[d.id] = true end
local en_pool = Game.pool(Decks, all, "en")
check("pool: every deck's words", #en_pool, total)
check("pool: only chosen decks", #Game.pool(Decks, { animals = true }, "en"), #deckById("animals").words)
check("pool: removed deck ids are ignored", #Game.pool(Decks, { animals = true, convat = true }, "en"), #deckById("animals").words)
check("pool: a language no deck uses is empty", #Game.pool(Decks, all, "vi"), 0)
check("pool entry carries its deck", Game.pool(Decks, { sports = true }, "en")[1].deck, "sports")

---------------------------------------------------------------------------
-- A round
---------------------------------------------------------------------------
local animals = Game.pool(Decks, { animals = true }, "en")
local r = Game.new{ entries = animals, seconds = 60, now = 1000, rng = lcg(7) }
check("round starts with a word", r:current() ~= nil, true)
check("time left at the start", r:timeLeft(1000), 60)
check("correct counts", r:answer(true, 1001), true)
r:answer(false, 1002)
r:answer(true, 1010)
r:answer(true, 1030)
r:answer(false, 1040)
check("score = correct answers", r:score(), 3)
check("passes listed", #r.passed, 2)
check("log keeps the order", r.log[2].ok, false)
check("not over at 59.9 s", r:isOver(1059.9), false)
check("time left at 1050", r:timeLeft(1050), 10)
check("answer at the limit doesn't count", r:answer(true, 1060), false)
check("over at 60 s", r:isOver(1060), true)
check("ended by time", r.reason, "time")
check("score unchanged after the limit", r:score(), 3)
check("no word once over", r:current(), nil)
check("shown includes the word on screen at the end", #r:shown(), 6)

-- The clock restarts when the first word appears (after "get ready").
local late = Game.new{ entries = animals, seconds = 60, now = 0, rng = lcg(5) }
late:start(5)
check("restarted clock: not over at 60 s", late:isOver(60), false)
check("restarted clock: over at 65 s", late:isOver(65), true)

-- No repeats within a round, through the whole pool, and the round ends when it runs out.
local big = Game.new{ entries = en_pool, seconds = 100000, now = 0, rng = lcg(3) }
local seen, repeats, n = {}, 0, 0
while big:current() do
    local k = Game.key(big:current())
    if seen[k] then repeats = repeats + 1 end
    seen[k] = true
    n = n + 1
    big:answer(n % 3 ~= 0, n)
end
check("no repeats within a round", repeats, 0)
check("every word dealt once", n, #en_pool)
check("round ends when words run out", big.reason, "out")
check("empty pool ends at once", Game.new{ entries = {}, now = 0 }.reason, "empty")

-- Shuffled: two seeds give different orders, same seed the same order.
local a1 = Game.new{ entries = animals, now = 0, rng = lcg(1) }:current().text
local a2 = Game.new{ entries = animals, now = 0, rng = lcg(1) }:current().text
check("same seed, same deal", a1, a2)
local diff = 0
for seed = 1, 20 do
    if Game.new{ entries = animals, now = 0, rng = lcg(seed) }:current().text ~= a1 then diff = diff + 1 end
end
check("different seeds, different first words", diff > 10, true)

---------------------------------------------------------------------------
-- Recent words go to the back of the next round
---------------------------------------------------------------------------
local r1 = Game.new{ entries = animals, seconds = 60, now = 0, rng = lcg(11) }
for t = 1, 10 do r1:answer(t % 2 == 0, t) end
r1:isOver(60)
local recent = Game.remember({}, r1)
check("remember: 10 answered + 1 on screen", #recent, 11)
local r2 = Game.new{ entries = animals, seconds = 60, now = 100, recent = recent, rng = lcg(12) }
local first = {}
for i = 1, #animals - #recent do first[Game.key(r2.order[i])] = true end
local overlap = 0
for _i, k in ipairs(recent) do if first[k] then overlap = overlap + 1 end end
check("next round starts with unseen words", overlap, 0)
check("recent words come last, oldest first", Game.key(r2.order[#animals - #recent + 1]), recent[1])
local trimmed = Game.remember(recent, r2, 5)
check("recent list trimmed to the cap", #trimmed, 5)
local again = Game.remember(recent, r1)
check("remembering twice keeps one copy", #again, #recent)

print(failed == 0 and "headsup: ok" or ("headsup: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
