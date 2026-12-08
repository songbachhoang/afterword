-- luacheck: no max line length
-- The store and phone setup, without KOReader: the shelf, the most-wanted requests, the phone
-- setup page (addresses, wrong guesses, time limit, escaping) and the calendar form's merge.
-- Usage: luajit tests/test_shop.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Shelf = require("afterword/shelf")
local Requests = require("afterword/shop/requests")
local Http = require("afterword/phone/http")
local Forms = require("afterword/phone/forms")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-60s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

local function fakeStore()
    local data, flushes = {}, 0
    return {
        readSetting = function(_, k) return data[k] end,
        saveSetting = function(_, k, v) data[k] = v end,
        flush = function() flushes = flushes + 1 end,
        data = data,
    }
end

local apps = { { id = "chess" }, { id = "sudoku" }, { id = "calendar" } }

-- Shelf
local s = fakeStore()
local shelf = Shelf.load(s, apps, false)
check("new reader: empty shelf", Shelf.count(shelf, apps), 0)
check("new reader: first run", Shelf.firstRun(s, shelf), true)
check("shelf saved at once, so screens share it", s:readSetting("shelf"), shelf)
Shelf.add(s, shelf, "sudoku")
check("get puts it on the shelf", Shelf.has(shelf, "sudoku"), true)
check("no longer a first run", Shelf.firstRun(s, shelf), false)
Shelf.add(s, shelf, "chess")
check("shelf keeps launcher order", Shelf.apps(shelf, apps)[1].id, "chess")
Shelf.remove(s, shelf, "chess")
check("take off the shelf", Shelf.has(shelf, "chess"), false)
local e = fakeStore()
Shelf.markSeen(e)
check("store seen with an empty shelf: not a first run", Shelf.firstRun(e, Shelf.load(e, apps, false)), false)
local old = fakeStore()
check("reader from before the store: every app on the shelf", Shelf.count(Shelf.load(old, apps, true), apps), 3)
check("saves from before the store", Shelf.hadSaves({ "chess.lua", "shop.lua" }), true)
check("only the store's own file isn't a save", Shelf.hadSaves({ "shop.lua", "today.png" }), false)

-- Requests
check("form address", Requests.formUrl("o/r"), "https://github.com/o/r/issues/new?template=app-request.yml")
check("search sorts by votes", Requests.searchUrl("o/r"):find("sort=reactions-%2B1", 1, true) ~= nil, true)
local list = Requests.parse({ items = {
    { title = "App: Go", html_url = "https://github.com/o/r/issues/1", reactions = { ["+1"] = 5 } },
    { title = "[App] - Solitaire", html_url = "https://github.com/o/r/issues/2" },
    { title = "phish", html_url = "http://evil.example/" },
} })
check("requests: only GitHub links", #list, 2)
check("requests: 'App:' dropped from titles", list[1].title, "Go")
check("requests: other title styles too", list[2].title, "Solitaire")
check("requests: no reactions counts as 0", list[2].votes, 0)
check("requests: not a search reply", Requests.parse({ message = "rate limited" }), nil)
check("requests: fetched again after six hours", Requests.stale({ at = 0 }, 6 * 3600 + 1), true)

-- Phone setup page
local saved
local form = {
    title = "Test <form>",
    fields = function() return { { name = "key", label = "Key", type = "password" }, { name = "name", label = "Name" } } end,
    current = function() return { name = 'Mia "<b>"' } end,
    save = function(v)
        if v.key ~= "good" then return false, "bad key <script>" end
        saved = v
        return true, "done"
    end,
}
check("token: 10 readable characters", Http.token("\0\1\2\3\4\5\6\7\8\255"), "abcdefghi9")
local tok = Http.token(string.rep("\31", 10))
check("token uses the whole alphabet", tok, string.rep("9", 10))
local session = Http.newSession{ form = form, token = "tok123", now = 1000 }
local code, headers, body = Http.handle(session, { method = "GET", path = "/tok123" }, 1001)
check("form page", code, 200)
check("strict content policy", headers["Content-Security-Policy"]:find("default-src 'none'", 1, true) ~= nil, true)
check("not cached", headers["Cache-Control"], "no-store")
check("title escaped", body:find("Test &lt;form&gt;", 1, true) ~= nil, true)
check("saved values escaped", body:find('value="Mia &quot;&lt;b&gt;&quot;"', 1, true) ~= nil, true)
check("no script on the page", body:find("<script", 1, true), nil)
check("form posts to the token's save", body:find('action="/tok123/save"', 1, true) ~= nil, true)
code = Http.handle(session, { method = "GET", path = "/tok123?x=1" }, 1001)
check("query string ignored", code, 200)
local reply = { Http.handle(session, { method = "POST", path = "/tok123/save", body = "key=bad&name=Leo+%26+Mia" }, 1002) }
code, body = reply[1], reply[3]
check("refused save: shown again", code, 400)
check("refused save: problem escaped", body:find("bad key &lt;script&gt;", 1, true) ~= nil, true)
check("refused save: typed name kept", body:find('value="Leo &amp; Mia"', 1, true) ~= nil, true)
check("refused save: secret not sent back", body:find('name="key" type="password" value=""', 1, true) ~= nil, true)
code = Http.handle(session, { method = "POST", path = "/tok123/save", too_big = true }, 1002)
check("too big: refused", code, 413)
Http.handle(session, { method = "GET", path = "/favicon.ico" }, 1002)
check("browser icon: not a guess", session.wrong, 0)
code = Http.handle(session, { method = "GET", path = "/tok124" }, 1002)
check("wrong address: 404", code, 404)
check("wrong address: counted", session.wrong, 1)
code = Http.handle(session, { method = "POST", path = "/tok123/save", body = "key=good&name=x" }, 1003)
check("good save", code, 200)
check("form got the values", saved and saved.name, "x")
check("session finished after saving", Http.finished(session, 1003), true)
code = Http.handle(session, { method = "GET", path = "/tok123" }, 1004)
check("after saving, the page is gone", code, 410)

local late = Http.newSession{ form = form, token = "t", now = 0 }
code = Http.handle(late, { method = "GET", path = "/t" }, Http.LIFETIME)
check("closes after five minutes", code, 410)
local guessed = Http.newSession{ form = form, token = "t", now = 0 }
for i = 1, Http.MAX_WRONG do Http.handle(guessed, { method = "GET", path = "/x" .. i }, 1) end
check("locked after too many wrong addresses", guessed.locked, true)
code = Http.handle(guessed, { method = "GET", path = "/t" }, 2)
check("locked: even the right address is refused", code, 403)

check("form decoding", Http.parseForm("a=1+2&b=%C3%A9&c")["b"], "é")
local m, p, n = Http.parseHead("POST /t/save HTTP/1.1\r\nHost: x\r\nContent-Length: 12\r\n")
check("request line and length", m .. " " .. p .. " " .. n, "POST /t/save 12")
local resp = Http.response(200, { ["Content-Type"] = "text/html" }, "hello")
check("response has length and closes", resp:find("Content-Length: 5\r\nConnection: close\r\n\r\nhello", 1, true) ~= nil, true)

-- Calendar form
local savedCfg = { calendars = { { name = "Family", url = "https://a.example/f.ics" } } }
local cals, zone = Forms.mergeCalendars({ name1 = "Family", url1 = "", name2 = " School ", url2 = "webcal://s.example/s.ics", zone = "America/Toronto" }, savedCfg)
check("empty address keeps the saved one", cals[1].url, "https://a.example/f.ics")
check("names trimmed", cals[2].name, "School")
check("zone kept", zone, "America/Toronto")
local none, why = Forms.mergeCalendars({ name1 = "", url1 = "https://x.example/a.ics" }, { calendars = {} })
check("an address needs a name", none == nil and why, "Calendar 1 needs a name, like Family or School.")
why = select(2, Forms.mergeCalendars({ name1 = "Gym" }, { calendars = {} }))
check("a new name needs an address", why, "Gym needs its secret iCal address.")
why = select(2, Forms.mergeCalendars({}, { calendars = {} }))
check("at least one calendar", why, "Add at least one calendar.")
local text = Forms.calendarConfig(cals, zone)
local Agenda = require("afterword/day/agenda")
local parsed = Agenda.parseConfig(text)
check("written file reads back", #parsed.calendars .. " " .. tostring(parsed.zone), "2 America/Toronto")
check("webcal turned into https on reading", parsed.calendars[2].url, "https://s.example/s.ics")
check("written file keeps the notes", text:find("Secret address in iCal format", 1, true) ~= nil, true)
check("Claude key: wrong shape refused", select(2, Forms.checkClaudeKey("hello")), "That doesn't look like a Claude API key. They start with sk-ant-.")
check("Claude key: spaces removed", Forms.checkClaudeKey(" sk-ant-api03-" .. string.rep("x", 30) .. " \n"), "sk-ant-api03-" .. string.rep("x", 30))

-- From the security review
local h, rest = Http.splitHead("POST /t HTTP/1.1\r\nContent-Length: 3\r\n\r\nabc")
check("head split at the blank line", rest, "abc")
check("no blank line yet: keep reading", Http.splitHead("GET / HTTP/1.1\r\nHost: x\r\n"), nil)
check("head keeps the length header", select(3, Http.parseHead(h)), 3)
local sneaky = Http.newSession{ form = form, token = "t", now = 0 }
saved = nil
Http.handle(sneaky, { method = "POST", path = "/t/save", body = "key=good&name=x&refresh_token=evil" }, 1)
check("fields the page doesn't show are dropped", saved and saved.refresh_token, nil)
why = select(2, Forms.mergeCalendars({ name1 = "Family", url1 = "https://a/a.ics\nEvil = https://x/x.ics\nzone = Asia/Tokyo" }, { calendars = {} }))
check("no line breaks in an address", why, "Calendar 1: use one line, no line breaks.")
why = select(2, Forms.mergeCalendars({ name1 = "Family", url1 = "https://a/a.ics", zone = "UTC\nEvil = https://x" }, { calendars = {} }))
check("no line breaks in the zone", why, "Time zone: use one line, like America/Toronto.")
why = select(2, Forms.mergeCalendars({ name1 = "#Family", url1 = "https://a/a.ics" }, { calendars = {} }))
check("a name can't start with #", why, "#Family: a name can't contain = or start with #.")
why = select(2, Forms.mergeCalendars({ name1 = "A", url1 = "https://a/a.ics", name2 = "A", url2 = "https://b/b.ics" }, { calendars = {} }))
check("no name twice", why, "A is listed twice.")
local many = { calendars = {} }
for i = 1, 6 do table.insert(many.calendars, { name = "C" .. i, url = "https://c/" .. i .. ".ics" }) end
cals = Forms.mergeCalendars({ name1 = "C1", name2 = "C2", name3 = "C3", name4 = "C4" }, many)
check("calendars past the four rows are kept", cals and #cals, 6)

if failed > 0 then
    print(failed .. " failed")
    os.exit(1)
end
