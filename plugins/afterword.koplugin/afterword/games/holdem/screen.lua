--[[--
Texas Hold'em for play chips: you against three computer players (tight Mai, Long who
calls everything, Vy who bluffs). The table fills the main panel; your actions are chips
in the results panel; what the others did is a short log under the board. Saves after
every action, so leaving and coming back resumes the same hand.
--]]

local RenderText = require("ui/rendertext")
local UIManager = require("ui/uimanager")
local time = require("ui/time")
local _ = require("gettext")
local T = require("ffi/util").template
local BaseScreen = require("afterword/ui/screen")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Thinker = require("afterword/ui/thinker")
local Cards = require("afterword/games/holdem/cards")
local Eval = require("afterword/games/holdem/evaluator")
local Game = require("afterword/games/holdem/game")
local Bots = require("afterword/games/holdem/bots")

local floor, max, min = math.floor, math.max, math.min

local BOLD = "noto/NotoSans-Bold.ttf"
local HUMAN = 1
local PLAYERS = {
    { name = _("You"), kind = "human" },
    { name = "Mai", kind = "tag" },
    { name = "Long", kind = "station" },
    { name = "Vy", kind = "bluffer" },
}
local STYLE = { tag = _("tight"), station = _("calls"), bluffer = _("bluffs") }
local STREET = { preflop = _("pre-flop"), flop = _("flop"), turn = _("turn"), river = _("river"), done = _("hand over") }
-- Bots: at most this many Monte Carlo samples, and at most this long per decision.
local BOT_SAMPLES, BOT_MIN_SAMPLES, BOT_BUDGET_S = 3000, 300, 0.6

local function now() return time.to_s(time.now()) end

-- 12345 -> "12,345"
local function fmt(n)
    local s = tostring(floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local HoldemScreen = BaseScreen:extend{
    name = "afterword_holdem",
    app_title = "afterword · hold'em",
    results_count = false,
}

function HoldemScreen:setup()
    self.store = Store.open("holdem")
    self.thinker = Thinker.new(100)
    self.faces = {}
    self.bot_stats = { decisions = 0, ms = 0, max_ms = 0, samples = 0 }
    self:layoutTable()
    local saved = self.store:readSetting("game")
    if type(saved) == "table" and type(saved.seats) == "table" and #saved.seats == #PLAYERS then
        self.game = Game.restore(saved)
        -- Names follow the language of today, not of the day the game started.
        self.game.seats[HUMAN].name = PLAYERS[HUMAN].name
    else
        self:startGame()
    end
    self:updateStatus()
end

function HoldemScreen:face(name, px)
    px = max(6, floor(px))
    local key = name .. px
    if not self.faces[key] then self.faces[key] = Kit.face(name, px) end
    return self.faces[key]
end

---------------------------------------------------------------------------
-- Layout of the table inside the main panel
---------------------------------------------------------------------------
function HoldemScreen:layoutTable()
    local m, r = self.m, self.main
    local gap = m.pad
    local L = {}
    -- Bottom up: your seat, the log, the board; the three others take the top.
    local line = m.small_h
    L.log_lines = 3
    -- Cards are 5:7. Your cards are the biggest thing on the screen.
    L.you_cw = min(floor(r.w * 0.2), floor(r.h * 0.205))
    L.you_ch = floor(L.you_cw * 1.4)
    L.you = { x = r.x, y = r.y + r.h - L.you_ch, w = r.w, h = L.you_ch }
    L.log = { x = r.x, y = L.you.y - gap - L.log_lines * line, w = r.w, h = L.log_lines * line }
    L.bot_h = floor(r.h * 0.285)
    L.bots_y = r.y
    local mid_top = r.y + L.bot_h + gap
    local mid_bottom = L.log.y - gap
    L.pot_h = m.body_h
    local board_h = mid_bottom - mid_top - L.pot_h - gap
    L.bcw = min(floor((r.w - 4 * gap) / 5), floor(board_h / 1.4))
    L.bch = floor(L.bcw * 1.4)
    L.board_y = mid_bottom - L.bch
    L.pot_y = L.board_y - gap - L.pot_h
    L.board_x = r.x + floor((r.w - (5 * L.bcw + 4 * gap)) / 2)
    -- Bot boxes: three across.
    L.box_w = floor((r.w - 2 * gap) / 3)
    local name_h = m.body_h + floor(gap / 2)
    local below = Kit.lineHeight(Kit.face(Kit.MONO, m.body_h * 0.8)) + m.small_h
    L.mini_cw = floor(min(L.box_w * 0.26, (L.bot_h - name_h - below - 2 * gap) / 1.4))
    L.mini_ch = floor(L.mini_cw * 1.4)
    self.L = L
    self.f_name = self:face(BOLD, m.body_h * 0.78)
    self.f_stack = self:face(Kit.MONO, m.body_h * 0.8)
    self.f_big = self:face(BOLD, m.body_h * 1.25)
    self.f_pot = self:face(BOLD, m.body_h * 0.82)
end

---------------------------------------------------------------------------
-- Game flow
---------------------------------------------------------------------------
function HoldemScreen:startGame(seed)
    self.game = Game.new{ players = PLAYERS, seed = seed or os.time(), stack = 1000 }
    self.game:startHand()
end

function HoldemScreen:save()
    self.store:saveSetting("game", self.game)
    self.store:flush()
end

function HoldemScreen:isBotTurn()
    local g = self.game
    return g.turn ~= nil and g.seats[g.turn].kind ~= "human"
end

-- After any change: save, then either let the bots play or wait for you.
function HoldemScreen:afterChange(what)
    self:save()
    if self:isBotTurn() then
        self:runBots()
    else
        self:updateStatus()
        self:refresh(what or "move")
    end
end

-- The bots act one after another until it is your turn or the hand is over. Equity
-- sampling runs in Thinker slices, so KOReader stays responsive; one refresh at the end.
function HoldemScreen:runBots()
    if self.thinker:busy() then return end
    self.stop_bots = false
    local clock = function() return self.stop_bots and math.huge or now() end
    self.thinker:start(function(yield)
        local g = self.game
        while self:isBotTurn() and not self.stop_bots do
            local seat = g.turn
            local t0 = now()
            local kind, amount, info = Bots.think(g, seat, { samples = BOT_SAMPLES, min_samples = BOT_MIN_SAMPLES,
                deadline = t0 + BOT_BUDGET_S, now = clock, yield = yield })
            if self.stop_bots then break end
            local ms = (now() - t0) * 1000
            local st = self.bot_stats
            st.decisions, st.ms, st.samples = st.decisions + 1, st.ms + ms, st.samples + info.samples
            st.max_ms = max(st.max_ms, ms)
            g:act(seat, kind, amount)
            yield()
        end
    end, function(ok, err)
        if not ok then require("logger").err("afterword holdem: bots failed:", err) end
        self:save()
        self:updateStatus()
        self:refresh("move")
    end)
    self:updateStatus()
    self:refresh("status")
end

function HoldemScreen:stopBots()
    self.stop_bots = true
    self.thinker:cancel()
end

function HoldemScreen:humanAct(item)
    local g = self.game
    if self.thinker:busy() or g.turn ~= HUMAN then return end
    if g:act(HUMAN, item.kind, item.amount) then self:afterChange() end
end

function HoldemScreen:nextHand()
    if self.thinker:busy() or self.game.street ~= "done" then return end
    if not self.game:startHand() then return end
    self:afterChange()
end

function HoldemScreen:newGame(seed)
    self:stopBots()
    self:startGame(seed)
    self.since_flash = 0
    self:save()
    self:updateStatus()
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    if self:isBotTurn() then self:runBots() end
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
function HoldemScreen:nameOf(i)
    return self.game.seats[i].name
end

-- "Mai calls 20", "You raise to 60".
function HoldemScreen:actionText(e)
    local you = e.seat == HUMAN
    local who = self:nameOf(e.seat)
    local s
    if e.a == "fold" then s = you and _("You fold") or T(_("%1 folds"), who)
    elseif e.a == "check" then s = you and _("You check") or T(_("%1 checks"), who)
    elseif e.a == "call" then s = you and T(_("You call %1"), fmt(e.amount)) or T(_("%1 calls %2"), who, fmt(e.amount))
    elseif e.a == "bet" then s = you and T(_("You bet %1"), fmt(e.to)) or T(_("%1 bets %2"), who, fmt(e.to))
    else s = you and T(_("You raise to %1"), fmt(e.to)) or T(_("%1 raises to %2"), who, fmt(e.to)) end
    if e.allin then s = s .. " · " .. _("all-in") end
    return s
end

-- Short form for a seat's box: "raises to 60".
function HoldemScreen:lastText(p)
    if p.folded then return _("folded") end
    local l = p.last
    if not l then return p.allin and _("all-in") or "" end
    local s
    if l.a == "check" then s = _("checks")
    elseif l.a == "call" then s = T(_("calls %1"), fmt(l.to))
    elseif l.a == "bet" then s = T(_("bets %1"), fmt(l.to))
    elseif l.a == "raise" then s = T(_("raises to %1"), fmt(l.to))
    else s = l.a end
    if l.allin then s = (l.a == "call") and _("calls · all-in") or _("all-in") .. " " .. fmt(l.to) end
    return s
end

function HoldemScreen:joinNames(list)
    local names = {}
    for _i, s in ipairs(list) do table.insert(names, self:nameOf(s)) end
    if #names == 1 then return names[1] end
    return table.concat(names, ", ", 1, #names - 1) .. " " .. _("and") .. " " .. names[#names]
end

-- One sentence per pot: "Mai wins 240 with two pair, kings and sevens".
function HoldemScreen:resultLines()
    local g = self.game
    local res = g.result
    if not res then return {} end
    local out = {}
    for k, pot in ipairs(res.pots) do
        local w = pot.winners
        local who = self:joinNames(w)
        local s
        if res.uncontested then
            s = (w[1] == HUMAN) and T(_("You win %1 · everyone else folded"), fmt(pot.amount))
                or T(_("%1 wins %2 · everyone else folded"), who, fmt(pot.amount))
        elseif #w > 1 then
            s = T(_("%1 split %2 with %3"), who, fmt(pot.amount), pot.desc)
        elseif #pot.eligible == 1 then
            s = (w[1] == HUMAN) and T(_("You get back %1 nobody else could win"), fmt(pot.amount))
                or T(_("%1 gets back %2 nobody else could win"), who, fmt(pot.amount))
        else
            s = (w[1] == HUMAN) and T(_("You win %1 with %2"), fmt(pot.amount), pot.desc)
                or T(_("%1 wins %2 with %3"), who, fmt(pot.amount), pot.desc)
        end
        if #res.pots > 1 then
            s = ((k == 1) and _("Main pot") or _("Side pot")) .. ": " .. s
        end
        table.insert(out, s)
    end
    for _i, e in ipairs(g.events) do
        if e.t == "bust" then
            table.insert(out, (e.seat == HUMAN) and _("You are out of chips.")
                or T(_("%1 is out of chips."), self:nameOf(e.seat)))
        end
    end
    local over = g:over()
    if over == "won" then table.insert(out, _("You won every chip at the table!")) end
    return out
end

-- The log: what happened this hand, newest last.
function HoldemScreen:logLines()
    local out = {}
    for _i, e in ipairs(self.game.events) do
        if e.t == "act" then
            table.insert(out, self:actionText(e))
        elseif e.t == "street" then
            table.insert(out, "· " .. STREET[e.name] .. " ·")
        elseif e.t == "blind" then
            local who = (e.seat == HUMAN) and _("You post") or T(_("%1 posts"), self:nameOf(e.seat))
            local blind = (e.kind == "small") and _("the small blind") or _("the big blind")
            table.insert(out, who .. " " .. blind .. " " .. fmt(e.amount))
        end
    end
    return out
end

-- A hand in a few words, for a seat's box: "pair of nines", "flush".
local SHORT_MANY = { "twos", "threes", "fours", "fives", "sixes", "sevens", "eights", "nines", "tens", "jacks",
    "queens", "kings", "aces" }
function HoldemScreen:shortHand(score)
    local cat, r = Eval.category(score), Eval.ranks(score)
    local many = SHORT_MANY[r[1] + 1]
    if cat == 1 then return T(_("pair of %1"), many)
    elseif cat == 3 then return T(_("three %1"), many)
    elseif cat == 7 then return T(_("four %1"), many)
    elseif cat == 0 then return _("high card")
    end
    return Eval.CATEGORY_NAMES[cat]
end

-- Your best hand so far, in words.
function HoldemScreen:yourHand()
    local g = self.game
    local p = g.seats[HUMAN]
    if #p.hole < 2 then return nil end
    if #g.board == 0 then
        local a, b = p.hole[1], p.hole[2]
        if Cards.rank(a) == Cards.rank(b) then return Eval.describe(Eval.evaluate({ a, b }, 2)) end
        return nil
    end
    local cards = { p.hole[1], p.hole[2] }
    for _i, c in ipairs(g.board) do table.insert(cards, c) end
    return Eval.describe(Eval.evaluate(cards))
end

function HoldemScreen:updateStatus()
    local g = self.game
    local over = g:over()
    if self.thinker:busy() and g.turn then
        self.status = T(_("%1 is thinking…"), self:nameOf(g.turn))
    elseif g.street == "done" then
        if over == "lost" then self.status = _("you are out · start a new game")
        elseif over == "won" then self.status = _("you won the table!")
        else
            local res, s = g.result, nil
            local w = res and res.pots[1].winners or {}
            if #w > 1 then s = _("split pot")
            elseif w[1] == HUMAN then s = T(_("you win %1"), fmt(res.pots[1].amount))
            elseif w[1] then s = T(_("%1 wins %2"), self:nameOf(w[1]), fmt(res.pots[1].amount)) end
            self.status = (s or _("hand over")) .. " · " .. _("tap next hand")
        end
    elseif g.turn == HUMAN then
        local o = g:options(HUMAN)
        if o.to_call > 0 then
            self.status = T(_("your turn · %1 to call"), fmt(o.call))
        else
            self.status = _("your turn · check or bet")
        end
    else
        self.status = ""
    end
    self:updateChips()
end

-- Your choices as chips: fold, check/call, ½ pot, pot, all-in. No typing amounts.
function HoldemScreen:updateChips()
    local g = self.game
    local items = {}
    if g.street == "done" then
        if g:over() then
            table.insert(items, { id = "new", label = _("new game") })
        else
            table.insert(items, { id = "next", label = _("next hand") })
        end
    elseif g.turn == HUMAN and not self.thinker:busy() then
        local o = g:options(HUMAN)
        if not o.can_check then table.insert(items, { id = "fold", kind = "fold", label = _("fold") }) end
        if o.can_check then
            table.insert(items, { id = "call", kind = "check", label = _("check") })
        elseif o.call >= o.stack then
            table.insert(items, { id = "call", kind = "call", label = T(_("all-in %1"), fmt(o.call)) })
        else
            table.insert(items, { id = "call", kind = "call", label = T(_("call %1"), fmt(o.call)) })
        end
        if o.can_raise then
            local half, pot = g:raiseTo(HUMAN, 0.5), g:raiseTo(HUMAN, 1)
            local word = (o.current == 0) and _("bet") or _("raise")
            if half < o.max_to then
                local label = (half <= o.min_to) and T(_("min %1"), fmt(half)) or T(_("½ pot %1"), fmt(half))
                table.insert(items, { id = "half", kind = "raise", amount = half, label = label, word = word })
            end
            if pot < o.max_to and pot > half then
                table.insert(items, { id = "pot", kind = "raise", amount = pot, label = T(_("pot %1"), fmt(pot)), word = word })
            end
            table.insert(items, { id = "allin", kind = "allin", amount = o.max_to, label = T(_("all-in %1"), fmt(o.stack)) })
        end
    end
    self.results = items
    -- The cursor (for the page buttons) starts on check/call, never on fold.
    self.cursor = 1
    for i, it in ipairs(items) do if it.id == "call" then self.cursor = i end end
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
function HoldemScreen:promptText() return self.status end
function HoldemScreen:promptRight() return T(_("hand %1"), self.game.hand_no) end
function HoldemScreen:mainTitle()
    local sb, bb = self.game:blinds()
    return T(_("blinds %1/%2"), fmt(sb), fmt(bb))
end
function HoldemScreen:mainRight()
    if self.game.street == "done" and self.game.result and not self.game.result.uncontested then return _("showdown") end
    return STREET[self.game.street]
end
function HoldemScreen:resultsTitle() return (self.game.street == "done") and _("hand over") or _("your move") end
function HoldemScreen:idleTitle() return _("your move") end

function HoldemScreen:hint()
    return T(_("HAND %1"), self.game.hand_no), { { id = "new", text = _("new game") }, { id = "menu", text = _("menu") } }
end

function HoldemScreen:paintIdle(bb, rect)
    local text = self.thinker:busy() and _("the others are playing…") or ""
    local area = Kit.inner(self.m, rect)
    Kit.drawText(bb, area.x, area.y, self.m.f_body, text, Kit.DIM, area.w)
end

function HoldemScreen:testSummary()
    local g = self.game
    local seats = {}
    for i, p in ipairs(g.seats) do
        table.insert(seats, string.format("%s %d%s", p.name, p.stack, p.out and " out" or (p.folded and " f" or "")))
    end
    local st = self.bot_stats
    local labels = {}
    for _i, it in ipairs(self.results) do table.insert(labels, it.label) end
    return string.format("hand=%d street=%s turn=%s board=[%s] you=[%s] | %s | chips: %s | "
        .. "bots: %d decisions, avg %.0f ms, max %.0f ms, avg %d samples | %s",
        g.hand_no, g.street, tostring(g.turn), Cards.listName(g.board), Cards.listName(g.seats[HUMAN].hole),
        table.concat(seats, ", "), table.concat(labels, " / "), st.decisions, st.decisions > 0 and st.ms / st.decisions or 0,
        st.max_ms, st.decisions > 0 and floor(st.samples / st.decisions) or 0, tostring(self.status))
end

function HoldemScreen:onShown()
    if self:isBotTurn() then self:runBots() end
end

function HoldemScreen:onClosing()
    self:stopBots()
    self:save()
end

---------------------------------------------------------------------------
-- Painting
---------------------------------------------------------------------------
-- A glyph centred on (cx, cy) by its ink, optionally on top of a filled twin (for the
-- outlined red suits: a light gray inside, a black outline).
function HoldemScreen:glyph(bb, cx, cy, face, code, color, fill_code, fill_color)
    local g = RenderText:getGlyph(face, code)
    if not (g and g.bb) then return end
    local gw, gh = g.bb:getWidth(), g.bb:getHeight()
    local pen_x = cx - floor(gw / 2) - g.l
    local base = cy - floor(gh / 2) + g.t
    if fill_code then
        local f = RenderText:getGlyph(face, fill_code)
        if f and f.bb then
            -- The filled twin is centred the same way, then the outline on top.
            local fw, fh = f.bb:getWidth(), f.bb:getHeight()
            bb:colorblitFrom(f.bb, cx - floor(fw / 2), cy - floor(fh / 2), 0, 0, fw, fh, fill_color)
        end
    end
    bb:colorblitFrom(g.bb, pen_x + g.l, base - g.t, 0, 0, gw, gh, color or Kit.BLACK)
end

-- Text whose capital letters' top sits at `top`.
function HoldemScreen:capText(bb, x, top, face, text, color)
    local k = RenderText:getGlyph(face, 0x4B)    -- "K"
    local cap = (k and k.t) or Kit.lineHeight(face)
    RenderText:renderUtf8Text(bb, x, top + cap, face, text, true, false, color or Kit.BLACK)
    return cap
end

function HoldemScreen:centeredText(bb, cx, y, face, text, color)
    local w = Kit.textWidth(face, text)
    Kit.drawText(bb, cx - floor(w / 2), y, face, text, color)
    return w
end

-- One card. o: hidden (back), win (part of the winning five), dim (folded).
function HoldemScreen:paintCard(bb, x, y, w, h, card, o)
    o = o or {}
    local rad = max(2, floor(w * 0.09))
    local bw = max(2, floor(w / 28))
    if o.win then bw = max(4, floor(w / 11)) end
    if o.hidden then
        bb:paintRoundedRect(x, y, w, h, Kit.WHITE, rad)
        bb:paintBorder(x, y, w, h, bw, Kit.BLACK, rad)
        -- A woven pattern: dark squares on light gray, inside a white frame.
        local inset = max(3, floor(w * 0.12))
        local ix, iy, iw, ih = x + inset, y + inset, w - 2 * inset, h - 2 * inset
        bb:paintRect(ix, iy, iw, ih, Kit.LIGHT)
        local cell = max(2, floor(iw / 7))
        local row = 0
        for yy = iy, iy + ih - 1, cell do
            local col = row % 2
            for xx = ix + col * cell, ix + iw - 1, 2 * cell do
                bb:paintRect(xx, yy, min(cell, ix + iw - xx), min(cell, iy + ih - yy), Kit.DARK)
            end
            row = row + 1
        end
        bb:paintBorder(ix, iy, iw, ih, max(1, floor(bw / 2)), Kit.BLACK)
        return
    end
    bb:paintRoundedRect(x, y, w, h, Kit.WHITE, rad)
    bb:paintBorder(x, y, w, h, bw, o.dim and Kit.DIM or Kit.BLACK, rad)
    local rank = Cards.RANKS[Cards.rank(card) + 1]
    local suit = Cards.suit(card) + 1
    local red = Cards.RED[suit]
    local code, fill = Cards.SUIT_GLYPH[suit], red and Cards.SUIT_FILLED[suit] or nil
    local fill_color = Kit.LIGHT
    local ink = o.dim and Kit.DIM or Kit.BLACK
    if w < self.m.mm(10) then
        -- Small: rank above suit, both centred.
        local fr = self:face(BOLD, (rank == "10") and w * 0.46 or w * 0.56)
        local fs = self:face(Kit.SERIF, w * 0.66)
        local cx = x + floor(w / 2)
        local top = y + floor(h * 0.08) + (o.win and floor(bw / 2) or 0)
        local cap = RenderText:getGlyph(fr, 0x4B)
        cap = (cap and cap.t) or floor(h * 0.3)
        local tw = Kit.textWidth(fr, rank)
        self:capText(bb, cx - floor(tw / 2), top, fr, rank, ink)
        self:glyph(bb, cx, top + cap + floor((y + h - top - cap) / 2) - floor(h * 0.04), fs, code, ink, fill, fill_color)
        return
    end
    -- Large: rank and a suit in the top-left corner, a big suit in the middle-bottom.
    local fr = self:face(BOLD, (rank == "10") and w * 0.36 or w * 0.44)
    local fs = self:face(Kit.SERIF, w * 0.3)
    local fb = self:face(Kit.SERIF, w * 0.66)
    local pad = max(3, floor(w * 0.05)) + max(4, floor(w / 11))   -- room for the thick "winner" border
    local cap = self:capText(bb, x + pad, y + pad, fr, rank, ink)
    local rw = Kit.textWidth(fr, rank)
    local sx = x + pad + max(floor(rw / 2), floor(w * 0.12))
    self:glyph(bb, sx, y + pad + cap + floor(w * 0.17), fs, code, ink, fill, fill_color)
    self:glyph(bb, x + floor(w * 0.62), y + floor(h * 0.72), fb, code, ink, fill, fill_color)
end

function HoldemScreen:paintSlot(bb, x, y, w, h)
    local rad = max(2, floor(w * 0.09))
    bb:paintBorder(x, y, w, h, max(1, floor(w / 40)), Kit.MID, rad)
end

-- The dealer button: a small black disc with a white D.
function HoldemScreen:paintButton(bb, cx, cy, d)
    bb:paintCircle(cx, cy, floor(d / 2), Kit.BLACK)
    local f = self:face(BOLD, d * 0.62)
    self:glyph(bb, cx, cy, f, 0x44, Kit.WHITE)
end

function HoldemScreen:winningSet()
    local g = self.game
    local res = g.result
    if not res or res.uncontested then return {}, {} end
    local winners = {}
    for _i, w in ipairs(res.pots[1].winners) do winners[w] = true end
    -- The main pot's winning five (the first winner's).
    local w = res.pots[1].winners[1]
    local cards = { g.seats[w].hole[1], g.seats[w].hole[2] }
    for _i, c in ipairs(g.board) do table.insert(cards, c) end
    return (Eval.bestFive(cards)), winners
end

function HoldemScreen:paintMain(bb)
    local g, m, L = self.game, self.m, self.L
    local gap = m.pad
    local showdown = g.street == "done" and g.result and not g.result.uncontested
    local best, winners = self:winningSet()
    -- The three others.
    for k = 2, #g.seats do
        local p = g.seats[k]
        local bx = self.main.x + (k - 2) * (L.box_w + gap)
        local by, bw_, bh = L.bots_y, L.box_w, L.bot_h
        local to_act = g.turn == k
        local won = winners[k] or (g.result and g.result.uncontested and g.result.pots[1].winners[1] == k)
        bb:paintBorder(bx, by, bw_, bh, to_act and 3 * m.bw or m.bw, Kit.BLACK)
        -- Name bar, inverted for the winner.
        local name_h = m.body_h + floor(gap / 2)
        if won then bb:paintRect(bx, by, bw_, name_h, Kit.BLACK) end
        local ink = won and Kit.WHITE or ((p.out or p.folded) and Kit.DIM or Kit.BLACK)
        local nx = bx + gap
        Kit.drawText(bb, nx, by + floor((name_h - Kit.lineHeight(self.f_name)) / 2), self.f_name, p.name, ink)
        local style = STYLE[p.kind] or ""
        local sw = Kit.textWidth(m.f_small, style)
        Kit.drawText(bb, bx + bw_ - gap - sw, by + floor((name_h - m.small_h) / 2), m.f_small, style,
            won and Kit.WHITE or Kit.DIM)
        if g.button == k and not p.out then
            local d = floor(m.small_h * 1.1)
            self:paintButton(bb, nx + Kit.textWidth(self.f_name, p.name) + gap + floor(d / 2), by + floor(name_h / 2), d)
        end
        -- Cards.
        local cy = by + name_h + gap
        local cw, ch = L.mini_cw, L.mini_ch
        local cx = bx + floor((bw_ - (2 * cw + gap)) / 2)
        if p.out then
            self:centeredText(bb, bx + floor(bw_ / 2), cy + floor((ch - m.body_h) / 2), m.f_body, _("out"), Kit.DIM)
        elseif not p.folded and #p.hole == 2 then
            local open = showdown
            for j = 1, 2 do
                self:paintCard(bb, cx + (j - 1) * (cw + gap), cy, cw, ch, p.hole[j],
                    { hidden = not open, win = open and winners[k] and best[p.hole[j]] })
            end
        end
        -- Stack and last action.
        local sy = cy + ch + floor(gap / 3)
        self:centeredText(bb, bx + floor(bw_ / 2), sy, self.f_stack, fmt(p.stack), (p.out or p.folded) and Kit.DIM or Kit.BLACK)
        local last = p.out and "" or self:lastText(p)
        if showdown and not p.folded and g.result.scores and g.result.scores[k] then
            last = self:shortHand(g.result.scores[k])
        end
        local lw = Kit.textWidth(m.f_small, last)
        Kit.drawText(bb, bx + max(gap, floor((bw_ - lw) / 2)), sy + Kit.lineHeight(self.f_stack), m.f_small, last,
            p.folded and Kit.DIM or Kit.BLACK, bw_ - 2 * gap)
    end
    -- Pot and board.
    local pot = g:pot()
    local pot_text = T(_("pot %1"), fmt(pot))
    self:centeredText(bb, self.main.x + floor(self.main.w / 2), L.pot_y, self.f_pot, pot_text)
    for j = 1, 5 do
        local x = L.board_x + (j - 1) * (L.bcw + gap)
        if g.board[j] then
            self:paintCard(bb, x, L.board_y, L.bcw, L.bch, g.board[j], { win = best[g.board[j]] })
        else
            self:paintSlot(bb, x, L.board_y, L.bcw, L.bch)
        end
    end
    -- Log: the hand's story, or how it ended.
    self:paintLog(bb)
    -- You.
    self:paintYou(bb, best, winners)
end

local function wrap(face, text, width)
    local lines, line = {}, ""
    for word in text:gmatch("%S+") do
        local try = (line == "") and word or (line .. " " .. word)
        if line ~= "" and Kit.textWidth(face, try) > width then
            table.insert(lines, line)
            line = word
        else
            line = try
        end
    end
    if line ~= "" then table.insert(lines, line) end
    return lines
end

function HoldemScreen:paintLog(bb)
    local m, L = self.m, self.L
    local r = L.log
    local lines, inverted = {}, {}
    local all = self:logLines()
    local result = self.game.street == "done" and self:resultLines() or {}
    for _i, s in ipairs(result) do
        for _j, l in ipairs(wrap(m.f_small, s, r.w - 2 * m.pad)) do
            table.insert(lines, l)
            inverted[#lines] = true
        end
    end
    -- Fill what is left with the newest log lines.
    local room = L.log_lines - #lines
    local start = max(1, #all - room + 1)
    local story = {}
    for i = start, #all do if room > 0 then table.insert(story, all[i]) end end
    local out = {}
    for _i, l in ipairs(story) do table.insert(out, { text = l }) end
    for i, l in ipairs(lines) do table.insert(out, { text = l, inv = inverted[i] }) end
    while #out > L.log_lines do table.remove(out, 1) end
    local y = r.y
    for _i, l in ipairs(out) do
        if l.inv then
            local w = Kit.textWidth(m.f_small, l.text)
            bb:paintRect(r.x, y, w + 2 * m.pad, m.small_h, Kit.BLACK)
            Kit.drawText(bb, r.x + m.pad, y, m.f_small, l.text, Kit.WHITE)
        else
            Kit.drawText(bb, r.x + m.pad, y, m.f_small, l.text, Kit.BLACK, r.w - 2 * m.pad)
        end
        y = y + m.small_h
    end
end

function HoldemScreen:paintYou(bb, best, winners)
    local g, m, L = self.game, self.m, self.L
    local p = g.seats[HUMAN]
    local r = L.you
    local gap = m.pad
    local cw, ch = L.you_cw, L.you_ch
    for j = 1, 2 do
        local x = r.x + (j - 1) * (cw + gap)
        if p.hole[j] then
            self:paintCard(bb, x, r.y, cw, ch, p.hole[j], { dim = p.folded, win = winners[HUMAN] and best[p.hole[j]] })
        else
            self:paintSlot(bb, x, r.y, cw, ch)
        end
    end
    local tx = r.x + 2 * cw + 3 * gap
    local tw = r.x + r.w - tx
    local your_turn = g.turn == HUMAN
    if your_turn then
        bb:paintBorder(tx - gap, r.y, tw + gap, r.h, 3 * m.bw, Kit.BLACK)
    end
    local x = tx + gap
    local y = r.y + gap
    -- Name and stack, big.
    local won = winners[HUMAN] or (g.result and g.result.uncontested and g.result.pots[1].winners[1] == HUMAN)
    local name = p.name
    if won then
        local nw = Kit.textWidth(self.f_name, name)
        bb:paintRect(x - floor(gap / 2), y, nw + gap, Kit.lineHeight(self.f_name), Kit.BLACK)
    end
    Kit.drawText(bb, x, y, self.f_name, name, won and Kit.WHITE or Kit.BLACK)
    if g.button == HUMAN then
        local d = floor(m.small_h * 1.1)
        self:paintButton(bb, x + Kit.textWidth(self.f_name, name) + gap + floor(d / 2),
            y + floor(Kit.lineHeight(self.f_name) / 2), d)
    end
    y = y + Kit.lineHeight(self.f_name)
    Kit.drawText(bb, x, y, self.f_big, fmt(p.stack), p.out and Kit.DIM or Kit.BLACK)
    y = y + Kit.lineHeight(self.f_big)
    local info
    if p.out then info = _("out of chips")
    elseif p.folded then info = _("folded")
    else
        info = self:yourHand() or ""
        if p.bet > 0 and g.street ~= "done" then
            info = (info ~= "" and (info .. " · ") or "") .. T(_("in %1"), fmt(p.bet))
        end
    end
    Kit.drawText(bb, x, y, m.f_small, info, p.folded and Kit.DIM or Kit.BLACK, tw - 2 * gap)
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function HoldemScreen:onChoose(index)
    local item = self.results[index]
    if not item then return end
    if item.id == "next" then self:nextHand()
    elseif item.id == "new" then self:newGame()
    else self:humanAct(item) end
end

function HoldemScreen:findChip(id)
    for i, it in ipairs(self.results) do if it.id == id then return i, it end end
end

function HoldemScreen:onHint(id)
    if id == "new" then self:confirmNewGame()
    elseif id == "menu" then self:openGameMenu() end
end

function HoldemScreen:confirmNewGame()
    self:openMenu(_("Start a new game? Everyone gets 1,000 chips again."), {
        { { text = _("New game"), callback = function() self:newGame() end },
          { text = _("Keep playing"), callback = function() end } },
    })
end

function HoldemScreen:openGameMenu()
    self:openMenu(_("Texas Hold'em · play chips only"), {
        { { text = _("New game"), callback = function() self:confirmNewGame() end } },
        { { text = _("Full refresh"), callback = function() self:refresh("all") end } },
        { { text = _("Back to Afterword"), callback = function() self:onClose() end } },
    })
end

return HoldemScreen
