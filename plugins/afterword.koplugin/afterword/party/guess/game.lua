--[[--
Guess the link: turns, clues and scoring. Pure Lua, so tests can run it without KOReader.

The team whose turn it is holds the Kobo and reveals clues one at a time, hardest first.
When someone guesses (or nobody can), the answer is revealed and the holder marks which
team got it: 5 points on the first clue down to 1 on the fifth, 0 if nobody did. Any team
may get it, so a wrong guess can be stolen. Then the Kobo passes to the next team.

A game is a plain table (it is saved as is) with this module as its metatable:
  teams = { { name, score } }, cards = { { answer, clues } }, card = index in cards,
  clue = clues shown (1..5), phase = "clue" | "answer" | "scores" | "over",
  last = { team = index or nil, points = n } after a card is scored.
--]]

local Game = {}
Game.__index = Game

Game.CLUES = 5
Game.MIN_TEAMS, Game.MAX_TEAMS = 2, 4

-- Points for a card guessed after `clue` clues: 5, 4, 3, 2, 1.
function Game.pointsFor(clue)
    return math.max(0, Game.CLUES + 1 - clue)
end

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "Dragons, Tigers; Zoë's team" -> { "Dragons", "Tigers", "Zoë's team" }. Names are trimmed; blanks dropped.
function Game.parseTeams(text)
    local names = {}
    for part in tostring(text or ""):gmatch("[^,;\n]+") do
        local name = trim(part)
        if name ~= "" then table.insert(names, name) end
    end
    return names
end

function Game.validCard(c)
    if type(c) ~= "table" or type(c.answer) ~= "string" or trim(c.answer) == "" then return false end
    if type(c.clues) ~= "table" or #c.clues ~= Game.CLUES then return false end
    for i = 1, Game.CLUES do
        if type(c.clues[i]) ~= "string" or trim(c.clues[i]) == "" then return false end
    end
    return true
end

-- o = { teams = { names }, cards = { cards }, random = function(n) -> 1..n, optional }
-- Cards are shuffled, and cut to a multiple of the team count so every team gets the
-- same number of turns. Returns nil and a reason when the game can't start.
function Game.new(o)
    local names = o.teams or {}
    if #names < Game.MIN_TEAMS then return nil, "too_few_teams" end
    if #names > Game.MAX_TEAMS then return nil, "too_many_teams" end
    local cards = {}
    for _i, c in ipairs(o.cards or {}) do
        if Game.validCard(c) then table.insert(cards, { answer = c.answer, clues = { unpack(c.clues) } }) end
    end
    local random = o.random or math.random
    for i = #cards, 2, -1 do
        local j = random(i)
        cards[i], cards[j] = cards[j], cards[i]
    end
    local fair = #cards - #cards % #names
    for i = #cards, fair + 1, -1 do cards[i] = nil end
    if #cards == 0 then return nil, "too_few_cards" end
    local teams = {}
    for i, name in ipairs(names) do teams[i] = { name = name, score = 0 } end
    local g = setmetatable({ teams = teams, cards = cards, card = 1, clue = 1, phase = "clue",
                             deck_id = o.deck_id, deck_title = o.deck_title }, Game)
    return g
end

-- A saved game back from storage, or nil if it doesn't look like one.
function Game.restore(t)
    if type(t) ~= "table" or type(t.teams) ~= "table" or type(t.cards) ~= "table" then return nil end
    if #t.teams < Game.MIN_TEAMS or #t.cards == 0 then return nil end
    if not (t.card and t.card >= 1 and t.card <= #t.cards) then return nil end
    local phases = { clue = true, answer = true, scores = true, over = true }
    if not phases[t.phase] then return nil end
    t.clue = math.max(1, math.min(Game.CLUES, tonumber(t.clue) or 1))
    return setmetatable(t, Game)
end

function Game:current()
    return self.cards[self.card]
end

-- The team holding the Kobo for the current card.
function Game:turn()
    return (self.card - 1) % #self.teams + 1
end

function Game:turnTeam()
    return self.teams[self:turn()]
end

-- Points the current card is still worth.
function Game:points()
    return Game.pointsFor(self.clue)
end

-- Shows one more clue. Returns false when every clue is already showing.
function Game:nextClue()
    if self.phase ~= "clue" or self.clue >= Game.CLUES then return false end
    self.clue = self.clue + 1
    return true
end

function Game:reveal()
    if self.phase ~= "clue" then return false end
    self.phase = "answer"
    return true
end

-- Back from the answer to the clues (revealed by mistake).
function Game:hide()
    if self.phase ~= "answer" then return false end
    self.phase = "clue"
    return true
end

-- team: index of the team that got it, or nil for nobody. Returns the points given.
function Game:award(team)
    if self.phase ~= "answer" then return nil end
    local points = 0
    if team and self.teams[team] then
        points = self:points()
        self.teams[team].score = self.teams[team].score + points
    else
        team = nil
    end
    self.last = { team = team, points = points }
    self.phase = "scores"
    return points
end

-- Takes back the last award (the wrong team was tapped).
function Game:undoAward()
    if self.phase ~= "scores" or not self.last then return false end
    local t = self.last.team and self.teams[self.last.team]
    if t then t.score = t.score - self.last.points end
    self.last = nil
    self.phase = "answer"
    return true
end

-- The next card, passing the Kobo to the next team; "over" after the last card.
function Game:nextCard()
    if self.phase ~= "scores" then return false end
    self.last = nil
    if self.card >= #self.cards then
        self.phase = "over"
    else
        self.card = self.card + 1
        self.clue = 1
        self.phase = "clue"
    end
    return true
end

function Game:isOver()
    return self.phase == "over"
end

-- Teams by score, highest first (ties keep team order): { { index, name, score } }.
function Game:standings()
    local out = {}
    for i, t in ipairs(self.teams) do out[i] = { index = i, name = t.name, score = t.score } end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.index < b.index
    end)
    return out
end

-- Every team on the top score (more than one on a tie).
function Game:winners()
    local s = self:standings()
    local out = {}
    for _i, t in ipairs(s) do
        if t.score == s[1].score then table.insert(out, t) end
    end
    return out
end

return Game
