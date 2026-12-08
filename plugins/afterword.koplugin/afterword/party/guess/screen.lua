--[[--
Guess the link: a pass-the-Kobo party game. Teams take turns holding the Kobo; clues come
one at a time, hardest first, in big type the whole group can read; page back reveals the
answer, then tap the team that got it. New decks can be written by Claude over Wi-Fi and
are kept on the device.
--]]

local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local Geom = require("ui/geometry")
local _ = require("gettext")
local T = require("ffi/util").template
local BaseScreen = require("afterword/ui/screen")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Claude = require("afterword/party/guess/claude")
local Decks = require("afterword/party/guess/decks")
local Game = require("afterword/party/guess/game")

local SANS = "noto/NotoSans-Regular.ttf"
local SANS_BOLD = "noto/NotoSans-Bold.ttf"
local DEFAULT_TEAMS = { "Dragons", "Tigers" }

local ERRORS = {
    no_key = _("Add your Claude API key first: menu → Claude API key."),
    bad_key = _("Claude didn't accept the API key (401). Check it, or paste a new one: menu → Claude API key."),
    busy = _("Claude is busy right now (429/529). Try again in a minute."),
    network = _("Couldn't reach Claude. Check Wi-Fi and try again."),
    refused = _("Claude declined to write this deck. Try another topic."),
    no_cards = _("Claude's reply had no usable cards. Try again, or try a different topic."),
}
-- The same, short, for the top line once the message is dismissed.
local NOTES = {
    no_key = _("claude: add an API key first"),
    bad_key = _("claude: API key not accepted (401)"),
    busy = _("claude is busy · try again in a minute"),
    network = _("couldn't reach claude · check Wi-Fi"),
    refused = _("claude declined this topic"),
    no_cards = _("claude's reply had no cards · try again"),
}

local function short(s, n)
    if #s <= n then return s end
    return s:sub(1, n):gsub("[\194-\244][\128-\191]*$", "") .. "…"
end

local function chars(s)
    return s:gmatch("[%z\1-\127\194-\244][\128-\191]*")
end

-- Lines of `text` that fit `maxw` in face `f`; a word too long for a line is split.
local function wrap(f, text, maxw)
    local lines, line = {}, ""
    for word in text:gmatch("%S+") do
        local try = (line == "") and word or (line .. " " .. word)
        if Kit.textWidth(f, try) <= maxw then
            line = try
        else
            if line ~= "" then table.insert(lines, line) end
            line = word
            if Kit.textWidth(f, word) > maxw then
                local piece = ""
                for ch in chars(word) do
                    if piece ~= "" and Kit.textWidth(f, piece .. ch) > maxw then
                        table.insert(lines, piece)
                        piece = ch
                    else
                        piece = piece .. ch
                    end
                end
                line = piece
            end
        end
    end
    if line ~= "" then table.insert(lines, line) end
    return lines
end

-- The largest of `sizes` (pixels, biggest first) at which `text` fits in w x h.
local function fit(font, text, w, h, sizes)
    local f, lines, lh
    for _i, px in ipairs(sizes) do
        f = Kit.face(font, px)
        lines = wrap(f, text, w)
        lh = Kit.lineHeight(f)
        if #lines * lh <= h then break end
    end
    return f, lines, lh
end

local function drawLines(bb, f, lines, x, y, w, lh, center, color)
    for i, line in ipairs(lines) do
        local lx = center and (x + math.floor((w - Kit.textWidth(f, line)) / 2)) or x
        Kit.drawText(bb, lx, y + (i - 1) * lh, f, line, color or Kit.BLACK)
    end
    return y + #lines * lh
end

local GuessScreen = BaseScreen:extend{
    name = "afterword_guess",
    app_title = "afterword · guess the link",
    transport = nil,   -- the Claude client's transport; nil uses afterword/net/http (the self-test swaps in a fake)
}

function GuessScreen:setup()
    self.store = Store.open("guess")
    self.team_names = self.store:readSetting("teams") or { unpack(DEFAULT_TEAMS) }
    self.custom = self.store:readSetting("decks") or {}
    self.deck_id = self.store:readSetting("deck_id") or Decks[1].id
    -- A deck saved by an older version may be gone (or deleted): start on the first one.
    self.deck_id = self:deck().id
    self.game = Game.restore(self.store:readSetting("game"))
    local s = self.m.short
    self.big = {}
    for _i, k in ipairs({ 0.085, 0.075, 0.066, 0.058, 0.051, 0.045, 0.04, 0.035 }) do
        table.insert(self.big, math.floor(s * k))
    end
    self.f_text = Kit.face(SANS, math.max(self.m.mm(2.6), s * 0.032))
    self.f_text_b = Kit.face(SANS_BOLD, math.max(self.m.mm(2.6), s * 0.032))
    self.f_row = Kit.face(SANS_BOLD, s * 0.058)
    self:rebuild()
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
function GuessScreen:phase()
    return self.game and self.game.phase or "setup"
end

function GuessScreen:allDecks()
    local out = {}
    for _i, d in ipairs(Decks) do table.insert(out, d) end
    for _i, d in ipairs(self.custom) do table.insert(out, d) end
    return out
end

function GuessScreen:deck()
    for _i, d in ipairs(self:allDecks()) do
        if d.id == self.deck_id then return d end
    end
    return Decks[1]
end

function GuessScreen:save()
    self.store:saveSetting("teams", self.team_names)
    self.store:saveSetting("decks", self.custom)
    self.store:saveSetting("deck_id", self.deck_id)
    self.store:saveSetting("game", self.game)
    self.store:flush()
end

-- Chips for the phase: decks while setting up, teams when marking who got it.
function GuessScreen:rebuild()
    local phase = self:phase()
    self.results, self.cursor = {}, 1
    if phase == "setup" then
        for i, d in ipairs(self:allDecks()) do
            table.insert(self.results, { label = short(d.title, 22), deck = d })
            if d.id == self.deck_id then self.cursor = i end
        end
    elseif phase == "answer" then
        local pts = self.game:points()
        for i, t in ipairs(self.game.teams) do
            table.insert(self.results, { label = T("%1 +%2", t.name, pts), team = i })
        end
        table.insert(self.results, { label = _("nobody"), team = false })
        self.cursor = self.game:turn()
    end
end

function GuessScreen:changed(what)
    self:save()
    self:rebuild()
    self:refresh(what or "move")
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
function GuessScreen:promptText()
    local phase, g = self:phase(), self.game
    if phase == "setup" then
        return self.note or T(_("teams: %1"), table.concat(self.team_names, " · "))
    elseif phase == "clue" then
        return T(_("%1's turn · guess it!"), g:turnTeam().name)
    elseif phase == "answer" then
        return _("who got it?")
    elseif phase == "scores" then
        if g.card >= #g.cards then return _("that was the last card") end
        return T(_("next: %1 · pass the Kobo"), g.teams[g.card % #g.teams + 1].name)
    end
    local w = g:winners()
    if #w > 1 then return _("it's a tie!") end
    return T(_("%1 wins!"), w[1].name)
end

function GuessScreen:promptRight()
    local g = self.game
    if not g or g.phase == "over" then return nil end
    return T(_("card %1 / %2"), g.card, #g.cards)
end

function GuessScreen:mainTitle()
    local phase = self:phase()
    if phase == "setup" then return _("deck") end
    if phase == "clue" then return T(_("clue %1 / %2"), self.game.clue, Game.CLUES) end
    if phase == "answer" then return _("the answer") end
    if phase == "scores" then return _("scores") end
    return _("final scores")
end

function GuessScreen:mainRight()
    local phase = self:phase()
    if phase == "clue" or phase == "answer" then
        return T(_("worth %1"), self.game:points())
    end
end

function GuessScreen:resultsTitle()
    return (self:phase() == "setup") and _("decks") or _("tap who got it")
end

function GuessScreen:idleTitle()
    local phase = self:phase()
    if phase == "clue" then return _("scores") end
    return self.game and self.game.deck_title or nil
end

function GuessScreen:hint()
    local phase = self:phase()
    local menu = { id = "menu", text = _("menu") }
    if phase == "setup" then
        return _("SETUP"), { { id = "teams", text = _("teams") }, { id = "claude", text = _("new deck") }, menu,
                             { id = "start", text = _("start") } }
    elseif phase == "clue" then
        return T(_("%1 PTS"), self.game:points()), { { id = "next", text = _("next clue ▸") },
                                                     { id = "reveal", text = _("◂ answer") }, menu }
    elseif phase == "answer" then
        return _("ANSWER"), { { id = "hide", text = _("back to clues") }, menu }
    elseif phase == "scores" then
        return _("SCORES"), { { id = "undo", text = _("undo") }, { id = "next", text = _("next card ▸") }, menu }
    end
    return _("GAME OVER"), { { id = "again", text = _("play again") }, menu }
end

---------------------------------------------------------------------------
-- Painting
---------------------------------------------------------------------------
function GuessScreen:paintMain(bb, r)
    local phase = self:phase()
    self.start_rect = nil
    if phase == "setup" then self:paintSetup(bb, r)
    elseif phase == "clue" then self:paintClue(bb, r)
    elseif phase == "answer" then self:paintAnswer(bb, r)
    else self:paintScores(bb, r) end
end

function GuessScreen:paintSetup(bb, r)
    local m = self.m
    local d = self:deck()
    local y = r.y + m.pad
    local f_title = Kit.face(SANS_BOLD, m.short * 0.05)
    y = drawLines(bb, f_title, wrap(f_title, d.title, r.w), r.x, y, r.w, Kit.lineHeight(f_title))
    local src = d.source == "claude" and _("written by Claude") or _("built in")
    local each = math.floor(#d.cards / #self.team_names)
    local info = T(_("%1 cards · %2 · %3 each"), #d.cards, src, each)
    local lh = Kit.lineHeight(self.f_text)
    y = drawLines(bb, self.f_text, wrap(self.f_text, info, r.w), r.x, y, r.w, lh) + 2 * m.pad
    bb:paintRect(r.x, y, r.w, m.bw, Kit.BLACK)
    y = y + 2 * m.pad
    Kit.drawText(bb, r.x, y, self.f_text, _("teams · tap the top line to change"), Kit.BLACK)
    y = y + lh
    local f_teams = Kit.face(SANS_BOLD, m.short * 0.045)
    local teams = table.concat(self.team_names, "  ·  ")
    y = drawLines(bb, f_teams, wrap(f_teams, teams, r.w), r.x, y, r.w, Kit.lineHeight(f_teams)) + 2 * m.pad
    bb:paintRect(r.x, y, r.w, m.bw, Kit.BLACK)
    y = y + 2 * m.pad
    local rules = {
        _("Pass the Kobo to the team whose turn it is."),
        _("Page forward: next clue. Page back: the answer."),
        _("5 points on clue 1, down to 1 on clue 5."),
        _("Tap the team that got it; wrong guesses can be stolen."),
    }
    local start_h = m.tap
    local limit = r.y + r.h - start_h - 2 * m.pad
    for _i, rule in ipairs(rules) do
        local lines = wrap(self.f_text, "• " .. rule, r.w)
        if y + #lines * lh > limit then break end
        y = drawLines(bb, self.f_text, lines, r.x, y, r.w, lh)
    end
    -- A big start button at the bottom of the panel.
    local label = _("start ▸")
    local f = self.f_row
    local bw = math.max(m.mm(40), Kit.textWidth(f, label) + 8 * m.pad)
    local rect = Geom:new{ x = r.x + math.floor((r.w - bw) / 2), y = r.y + r.h - start_h - m.pad, w = bw, h = start_h }
    bb:paintRect(rect.x, rect.y, rect.w, rect.h, Kit.BLACK)
    Kit.drawCentered(bb, rect.x + math.floor(rect.w / 2), rect.y + math.floor(rect.h / 2), f, label, Kit.WHITE)
    self.start_rect = rect
end

-- Earlier clues small at the top; the newest one as big as fits, centred below.
function GuessScreen:paintClue(bb, r)
    local m, g = self.m, self.game
    local card = g:current()
    local y = r.y + m.pad
    local f, lh = self.f_text, Kit.lineHeight(self.f_text)
    local num_w = Kit.textWidth(self.f_text_b, "5  ")
    for i = 1, g.clue - 1 do
        Kit.drawText(bb, r.x, y, self.f_text_b, tostring(i), Kit.BLACK)
        y = drawLines(bb, f, wrap(f, card.clues[i], r.w - num_w), r.x + num_w, y, r.w - num_w, lh) + m.pad
    end
    if g.clue > 1 then
        bb:paintRect(r.x, y, r.w, m.bw, Kit.BLACK)
        y = y + 2 * m.pad
    end
    local h = r.y + r.h - y - m.pad
    local bf, lines, blh = fit(SANS_BOLD, card.clues[g.clue], r.w - 2 * m.pad, h, self.big)
    local top = y + math.max(0, math.floor((h - #lines * blh) / 2))
    drawLines(bb, bf, lines, r.x + m.pad, top, r.w - 2 * m.pad, blh, true)
end

-- The answer big, then every clue so the group can see how it fit.
function GuessScreen:paintAnswer(bb, r)
    local m, g = self.m, self.game
    local card = g:current()
    local f, lh = self.f_text, Kit.lineHeight(self.f_text)
    local num_w = Kit.textWidth(self.f_text_b, "5  ")
    -- Measure the clue list first; the answer gets the rest.
    local blocks, list_h = {}, 0
    for i = 1, Game.CLUES do
        blocks[i] = wrap(f, card.clues[i], r.w - num_w)
        list_h = list_h + #blocks[i] * lh + math.floor(m.pad / 2)
    end
    local ans_h = math.max(r.h - list_h - 4 * m.pad, math.floor(r.h * 0.3))
    local af, lines, alh = fit(SANS_BOLD, card.answer, r.w - 2 * m.pad, ans_h, self.big)
    local top = r.y + math.max(0, math.floor((ans_h - #lines * alh) / 2))
    drawLines(bb, af, lines, r.x + m.pad, top, r.w - 2 * m.pad, alh, true)
    local y = r.y + ans_h + m.pad
    bb:paintRect(r.x, y, r.w, m.bw, Kit.BLACK)
    y = y + 2 * m.pad
    for i = 1, Game.CLUES do
        if y + #blocks[i] * lh > r.y + r.h then break end
        local face = (i == g.clue) and self.f_text_b or f
        Kit.drawText(bb, r.x, y, self.f_text_b, tostring(i), Kit.BLACK)
        y = drawLines(bb, face, blocks[i], r.x + num_w, y, r.w - num_w, lh) + math.floor(m.pad / 2)
    end
end

-- Scoreboard between cards, and the final scores.
function GuessScreen:paintScores(bb, r)
    local m, g = self.m, self.game
    local y = r.y + m.pad
    local lh = Kit.lineHeight(self.f_text)
    if g.phase == "over" then
        local w = g:winners()
        local names = {}
        for _i, t in ipairs(w) do table.insert(names, t.name) end
        local text = (#w > 1) and T(_("Tie: %1"), table.concat(names, " & ")) or T(_("%1 wins!"), w[1].name)
        local f, lines, flh = fit(SANS_BOLD, text, r.w - 2 * m.pad, math.floor(r.h * 0.3), self.big)
        y = drawLines(bb, f, lines, r.x + m.pad, y + m.pad, r.w - 2 * m.pad, flh, true) + 2 * m.pad
    else
        local card = g:current()
        local last = g.last
        local got = (last and last.team) and T(_("%1 +%2"), g.teams[last.team].name, last.points) or _("nobody got it")
        y = drawLines(bb, self.f_text_b, wrap(self.f_text_b, got, r.w), r.x, y, r.w, lh)
        y = drawLines(bb, self.f_text, wrap(self.f_text, T(_("answer: %1"), card.answer), r.w), r.x, y, r.w, lh) + 2 * m.pad
    end
    local next_team = (g.phase == "scores" and g.card < #g.cards) and (g.card % #g.teams + 1) or nil
    local row_h = Kit.lineHeight(self.f_row) + 2 * m.pad
    for _i, t in ipairs(g:standings()) do
        local on = t.index == next_team
        if on then bb:paintRect(r.x, y, r.w, row_h, Kit.BLACK) end
        local color = on and Kit.WHITE or Kit.BLACK
        local score = tostring(t.score)
        local sw = Kit.textWidth(self.f_row, score)
        Kit.drawText(bb, r.x + 2 * m.pad, y + m.pad, self.f_row, t.name, color, r.w - sw - 6 * m.pad)
        Kit.drawText(bb, r.x + r.w - sw - 2 * m.pad, y + m.pad, self.f_row, score, color)
        if not on then bb:paintRect(r.x, y + row_h, r.w, m.bw, Kit.BLACK) end
        y = y + row_h + m.pad
    end
    y = y + m.pad
    local foot
    if g.phase == "over" then
        foot = _("Tap “play again” for a new game.")
    elseif next_team then
        foot = T(_("Next card: %1 holds the Kobo. Tap here or page forward."), g.teams[next_team].name)
    else
        foot = _("Tap here or page forward for the final scores.")
    end
    drawLines(bb, self.f_text, wrap(self.f_text, foot, r.w), r.x, y, r.w, lh)
end

function GuessScreen:paintIdle(bb, rect)
    local g = self.game
    if not g then return end
    local tokens = {}
    if g.phase == "clue" then
        local turn = g:turn()
        for i, t in ipairs(g.teams) do
            table.insert(tokens, { text = t.name, inverted = (i == turn) })
            table.insert(tokens, { text = tostring(t.score) })
            if i < #g.teams then table.insert(tokens, { text = "·", dim = true }) end
        end
    else
        local played = (g.phase == "over") and #g.cards or g.card
        table.insert(tokens, { text = T(_("%1 of %2 cards played"), played, #g.cards) })
    end
    Kit.paintFlow(bb, self.m, rect, tokens)
end

-- One line for the self-test log.
function GuessScreen:testSummary()
    local g = self.game
    if not g then
        return string.format("phase=setup | deck=%s | teams=%s", self.deck_id, table.concat(self.team_names, ","))
    end
    local scores = {}
    for _i, t in ipairs(g.teams) do table.insert(scores, t.name .. " " .. t.score) end
    return string.format("phase=%s | card=%d/%d | clue=%d | turn=%s | scores=%s", g.phase, g.card, #g.cards,
        g.clue, g:turnTeam().name, table.concat(scores, ", "))
end

function GuessScreen:onClosing()
    self:save()
end

---------------------------------------------------------------------------
-- Playing
---------------------------------------------------------------------------
function GuessScreen:setTeams(text)
    local names = Game.parseTeams(text)
    if #names < Game.MIN_TEAMS or #names > Game.MAX_TEAMS then
        UIManager:show(InfoMessage:new{ text = _("Use 2 to 4 team names, separated by commas."), timeout = 3 })
        return false
    end
    for i, n in ipairs(names) do names[i] = short(n, 16) end
    self.team_names = names
    self.note = nil
    self:changed("status")
    return true
end

function GuessScreen:selectDeck(id)
    self.deck_id = id
    self.note = nil
    self:changed("select")
end

function GuessScreen:startGame()
    local d = self:deck()
    local g, why = Game.new{ teams = self.team_names, cards = d.cards, deck_id = d.id, deck_title = d.title }
    if not g then
        UIManager:show(InfoMessage:new{ text = (why == "too_few_cards") and _("This deck has too few cards for that many teams.")
            or _("Use 2 to 4 team names, separated by commas."), timeout = 3 })
        return false
    end
    self.game, self.note = g, nil
    self.since_flash = 0
    self:save()
    self:rebuild()
    self:refresh("all")
    return true
end

function GuessScreen:nextClue()
    if self.game:nextClue() then
        self:save()
        self:refresh("select")
    else
        self:reveal()
    end
end

function GuessScreen:reveal()
    if self.game:reveal() then self:changed("move") end
end

function GuessScreen:hideAnswer()
    if self.game:hide() then self:changed("move") end
end

function GuessScreen:award(team)
    if self.game:award(team or nil) then self:changed("move") end
end

function GuessScreen:undoAward()
    if self.game:undoAward() then self:changed("move") end
end

function GuessScreen:nextCard()
    if self.game:nextCard() then self:changed("move") end
end

-- Back to setup, keeping teams and deck.
function GuessScreen:newGame()
    self.game = nil
    self.since_flash = 0
    self:save()
    self:rebuild()
    self:refresh("all")
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function GuessScreen:onTapMain(x, y)
    local phase = self:phase()
    if phase == "setup" then
        if self.start_rect and self.start_rect:contains(Geom:new{ x = x, y = y, w = 0, h = 0 }) then self:startGame() end
    elseif phase == "clue" then
        self:nextClue()
    elseif phase == "scores" then
        self:nextCard()
    end
end

function GuessScreen:onChoose(index)
    local item = self.results[index]
    if not item then return end
    if item.deck then
        self.cursor = index
        self:selectDeck(item.deck.id)
    elseif item.team ~= nil then
        self:award(item.team)
    end
end

-- Page buttons on the deck list move through decks and select them.
function GuessScreen:onCursor()
    local item = self.results[self.cursor]
    if item and item.deck then
        self.deck_id = item.deck.id
        self:save()
    end
end

function GuessScreen:onPageIdle(dir)
    local phase = self:phase()
    if phase == "clue" then
        if dir > 0 then self:nextClue() else self:reveal() end
    elseif phase == "scores" then
        if dir > 0 then self:nextCard() else self:undoAward() end
    end
end

function GuessScreen:onPrompt()
    if self:phase() == "setup" then self:askTeams() end
end

function GuessScreen:onHint(id)
    if id == "menu" then self:openGuessMenu()
    elseif id == "teams" then self:askTeams()
    elseif id == "claude" then self:newDeck()
    elseif id == "start" then self:startGame()
    elseif id == "next" then
        if self:phase() == "clue" then self:nextClue() else self:nextCard() end
    elseif id == "reveal" then self:reveal()
    elseif id == "hide" then self:hideAnswer()
    elseif id == "undo" then self:undoAward()
    elseif id == "again" then self:newGame() end
end

function GuessScreen:askTeams()
    self:askText(_("Team names, separated by commas (2 to 4)"), table.concat(self.team_names, ", "), _("Save"),
        function(text) self:setTeams(text) end)
end

function GuessScreen:openGuessMenu()
    local rows = {}
    if self.game then
        table.insert(rows, { { text = _("End game, back to decks"), callback = function() self:newGame() end } })
    else
        table.insert(rows, { { text = _("New deck from Claude"), callback = function() self:newDeck() end } })
        if self:deck().source == "claude" then
            table.insert(rows, { { text = T(_("Delete deck “%1”"), short(self:deck().title, 24)),
                                   callback = function() self:deleteDeck(self.deck_id) end } })
        end
        table.insert(rows, { { text = self:apiKey() and _("Change Claude API key") or _("Claude API key"),
                               callback = function() self:askKey() end } })
        table.insert(rows, { { text = _("Claude API key from your phone"), callback = function() self:keyFromPhone() end } })
        if self:apiKey() then
            table.insert(rows, { { text = _("Remove Claude API key from this Kobo"), callback = function()
                self.store:delSetting("api_key")
                self.store:flush()
                UIManager:show(InfoMessage:new{ text = _("API key removed from this Kobo."), timeout = 2 })
            end } })
        end
    end
    table.insert(rows, { { text = _("Back to Afterword"), callback = function() self:onClose() end } })
    self:openMenu(_("Guess the link"), rows)
end

---------------------------------------------------------------------------
-- New decks from Claude
---------------------------------------------------------------------------
function GuessScreen:apiKey()
    local k = self.store:readSetting("api_key")
    if type(k) == "string" and k ~= "" then return k end
end

function GuessScreen:saveKey(key)
    key = (key or ""):gsub("%s", "")
    if key == "" then return false end
    self.store:saveSetting("api_key", key)
    self.store:flush()
    return true
end

function GuessScreen:askKey(after)
    local dialog
    dialog = InputDialog:new{
        title = _("Claude API key"),
        description = _("Paste a key from console.anthropic.com. It is stored on this Kobo "
            .. "(settings/afterword/guess.lua) and only ever sent to Anthropic. "
            .. "Use a key with a low monthly spending limit. Easier: menu → Claude API key from your phone."),
        input = "",
        input_hint = "sk-ant-…",
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Save"), is_enter_default = true, callback = function()
                local ok = self:saveKey(dialog:getInputText())
                UIManager:close(dialog)
                if ok and after then after() end
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
    return dialog
end

-- Phone setup (afterword/phone/): paste the key on the phone instead of typing it here.
function GuessScreen:keyFromPhone()
    local screen = require("afterword/phone/screen"):new{
        form = require("afterword/phone/forms").claude,
        on_close = function() self:refresh("all") end,
    }
    UIManager:show(screen)
    return screen
end

function GuessScreen:newDeck()
    if not self:apiKey() then
        self:askKey(function() self:newDeck() end)
        return
    end
    self:askText(_("New deck from Claude: what topic?"), _("90s pop · our family's favourite foods"),
        _("Write deck"), function(topic)
            topic = Claude.cleanTopic(topic)
            if topic == "" then return end
            NetworkMgr:runWhenOnline(function() self:generateDeck(topic) end)
        end)
end

function GuessScreen:claudeClient()
    return Claude.new{
        key = self:apiKey(),
        json = require("json"),
        transport = self.transport or require("afterword/net/http"),
    }
end

-- Asks Claude for a deck, blocking with a message on screen. Returns the new deck, or nil
-- and an error code.
function GuessScreen:generateDeck(topic)
    local busy = InfoMessage:new{ text = T(_("Writing your deck about “%1”…\nThis takes about half a minute."), topic) }
    UIManager:show(busy)
    UIManager:forceRePaint()
    local ok, cards, code, detail = pcall(function() return self:claudeClient():generate(topic) end)
    UIManager:close(busy)
    if not ok then
        cards, code, detail = nil, "rejected", tostring(cards)
    end
    if not cards then
        local text = ERRORS[code] or T(_("Claude returned an error: %1"), short(tostring(detail or code), 200))
        self.last_error = code
        self.note = NOTES[code] or _("claude: the deck failed")
        self:refresh("status")
        UIManager:show(InfoMessage:new{ text = text })
        return nil, code
    end
    local deck = { id = "claude-" .. os.time() .. "-" .. #self.custom, title = short(topic, 60), lang = "en",
                   source = "claude", created = os.time(), cards = cards }
    table.insert(self.custom, deck)
    self.deck_id = deck.id
    self.last_error = nil
    local dropped = code or 0
    self.note = (dropped > 0) and T(_("new deck: %1 cards (%2 dropped)"), #cards, dropped)
        or T(_("new deck: %1 cards · saved for offline play"), #cards)
    self:changed("status")
    return deck
end

function GuessScreen:deleteDeck(id)
    for i, d in ipairs(self.custom) do
        if d.id == id then
            table.remove(self.custom, i)
            break
        end
    end
    if self.deck_id == id then self.deck_id = Decks[1].id end
    self.note = _("deck deleted")
    self:changed("status")
end

return GuessScreen
