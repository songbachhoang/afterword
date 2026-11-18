--[[--
Heads up: the rules of one round, in plain Lua. Nothing here reads a clock; every call that
cares about time takes `now` in seconds, so the tests can drive a round with fake time.

A round shows words one at a time from a shuffled pool. Each answer is correct or pass,
and the round ends when its time is up (or the pool runs out). Words shown in recent
rounds go to the back of the queue, so a new round starts with words nobody has seen.
--]]

local Game = {}
Game.__index = Game

Game.RECENT_CAP = 400   -- how many recently shown words to remember across rounds

-- The key that identifies a word across rounds.
function Game.key(entry)
    return entry.deck .. "|" .. entry.text
end

Game.DEFAULT_LANG = "en"

-- The language to play in, from a saved setting: the saved one if some deck is in it,
-- otherwise English (older versions could save "vi" or "both", which no deck uses now).
function Game.language(saved, decks)
    for _i, d in ipairs(decks) do
        if d.lang == saved then return saved end
    end
    return Game.DEFAULT_LANG
end

-- The set of chosen deck ids from a saved list (nil: never saved, so every deck). A saved
-- list that picks no deck in `lang` (say, only decks an older version had) picks them all.
function Game.chosen(decks, saved, lang)
    local set, any = {}, false
    for _i, id in ipairs(saved or {}) do set[id] = true end
    for _i, d in ipairs(decks) do
        if d.lang == lang and set[d.id] then any = true end
    end
    if saved == nil or not any then
        for _i, d in ipairs(decks) do
            if d.lang == lang then set[d.id] = true end
        end
    end
    return set
end

-- Every word of the chosen decks in `lang`: list of { text, deck, title }.
-- decks: list from afterword/party/headsup/decks; chosen: set of deck ids.
function Game.pool(decks, chosen, lang)
    local out = {}
    for _i, d in ipairs(decks) do
        if chosen[d.id] and d.lang == lang then
            for _j, w in ipairs(d.words) do
                table.insert(out, { text = w, deck = d.id, title = d.title })
            end
        end
    end
    return out
end

local function shuffle(list, rng)
    for i = #list, 2, -1 do
        local j = rng(i)
        list[i], list[j] = list[j], list[i]
    end
    return list
end

-- The order a round deals its words: fresh words shuffled first, then recent ones, the
-- longest-ago first. recent: list of keys, oldest first. rng(n) returns 1..n.
function Game.order(entries, recent, rng)
    rng = rng or math.random
    local age = {}
    for i, k in ipairs(recent or {}) do age[k] = i end
    local fresh, seen = {}, {}
    for _i, e in ipairs(entries) do
        if age[Game.key(e)] then table.insert(seen, e) else table.insert(fresh, e) end
    end
    shuffle(fresh, rng)
    table.sort(seen, function(a, b) return age[Game.key(a)] < age[Game.key(b)] end)
    for _i, e in ipairs(seen) do table.insert(fresh, e) end
    return fresh
end

-- opts: entries, seconds, now, recent (list of keys), rng.
function Game.new(opts)
    local self = setmetatable({}, Game)
    self.order = Game.order(opts.entries or {}, opts.recent, opts.rng)
    self.pos = 1
    self.seconds = opts.seconds or 60
    self.got, self.passed, self.log = {}, {}, {}
    self.over, self.reason = false, nil
    self:start(opts.now or 0)
    if #self.order == 0 then self:finish("empty") end
    return self
end

-- (Re)starts the clock, e.g. when the first word appears after "get ready".
function Game:start(now)
    self.started_at = now
    self.ends_at = now + self.seconds
end

-- The word on screen, or nil once the round is over.
function Game:current()
    if self.over then return nil end
    return self.order[self.pos]
end

function Game:finish(reason)
    if not self.over then
        self.over, self.reason = true, reason
    end
end

-- True once time is up (and marks the round over).
function Game:isOver(now)
    if not self.over and now and now >= self.ends_at then self:finish("time") end
    return self.over
end

function Game:timeLeft(now)
    if self.over then return 0 end
    return math.max(0, self.ends_at - now)
end

-- ok = true for correct, false for pass. Returns true when the answer counted; an answer
-- after the time limit doesn't.
function Game:answer(ok, now)
    if self:isOver(now) then return false end
    local e = self.order[self.pos]
    table.insert(ok and self.got or self.passed, e)
    table.insert(self.log, { entry = e, ok = ok })
    self.pos = self.pos + 1
    if self.pos > #self.order then self:finish("out") end
    return true
end

function Game:score()
    return #self.got
end

-- Every word that was on screen this round, including the one showing when time ran out.
function Game:shown()
    local out = {}
    for i = 1, math.min(self.pos, #self.order) do table.insert(out, self.order[i]) end
    return out
end

-- Adds this round's words to the recent list (oldest first) and trims it to the cap.
function Game.remember(recent, round, cap)
    cap = cap or Game.RECENT_CAP
    local out, at = {}, {}
    local shown = {}
    for _i, e in ipairs(round:shown()) do shown[Game.key(e)] = true end
    for _i, k in ipairs(recent or {}) do
        if not shown[k] and not at[k] then
            table.insert(out, k)
            at[k] = true
        end
    end
    for _i, e in ipairs(round:shown()) do
        local k = Game.key(e)
        if not at[k] then
            table.insert(out, k)
            at[k] = true
        end
    end
    while #out > cap do table.remove(out, 1) end
    return out
end

return Game
