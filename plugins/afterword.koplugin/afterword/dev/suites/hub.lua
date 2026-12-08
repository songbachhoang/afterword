-- luacheck: no max line length
-- Self-test: the launcher (your shelf, search, cursor), the store (get in one tap, app pages,
-- taking an app off the shelf), request an app, and phone setup end to end: a real request to
-- the setup page served by KOReader, as a phone would send it.
local socket = require("socket")
local Apps = require("afterword/apps")
local Shelf = require("afterword/shelf")
local Store = require("afterword/store")

local function rowFor(screen, id)
    for _, hit in ipairs(screen.row_hits or {}) do
        if hit.row.app and hit.row.app.id == id then return hit end
    end
end

local function center(r) return r.x + math.floor(r.w / 2), r.y + math.floor(r.h / 2) end

-- Sends one request to the phone-setup server and returns the reply, driving the server by hand.
local function ask(server, method, path, body)
    local c = socket.tcp()
    c:settimeout(2)
    assert(c:connect(server.ip, server.port))
    body = body or ""
    c:send(string.format("%s %s HTTP/1.1\r\nHost: kobo\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: %d\r\n\r\n%s",
        method, path, #body, body))
    server:step()
    local reply = c:receive("*a") or ""
    c:close()
    return tonumber(reply:match("^HTTP/1%.1 (%d+)")), reply
end

return function(T)
    local hub = T.hub
    local store_screen, page
    return {
        function()
            hub:rebuild()
            hub:refresh("all")
        end,
        function()
            T:check("every app on the shelf", Shelf.count(hub.shelf, Apps.apps) == #Apps.apps, Shelf.count(hub.shelf, Apps.apps))
            T:shot("hub")
        end,
        function()
            hub.filter = "board"
            hub:rebuild()
            hub:refresh("status")
        end,
        function()
            local found = 0
            for _, row in ipairs(hub.items) do if row.app.section == "puzzles" then found = found + 1 end end
            T:check("search 'board' finds the board-game section", found >= 5, found)
            T:shot("hub-search-board")
        end,
        function()
            hub.filter = ""
            hub:rebuild()
            hub:onPageIdle(1)
            hub:refresh("status")
        end,
        function() T:shot("hub-cursor") end,
        -- Take two apps off the shelf: the launcher offers the store.
        function()
            Shelf.remove(hub.shop, hub.shelf, "chess")
            Shelf.remove(hub.shop, hub.shelf, "holdem")
            hub.filter = "chess"
            hub:rebuild()
            hub:refresh("all")
        end,
        function()
            local hit = rowFor(hub, "chess")
            T:check("search finds chess in the store, with get", hit and hit.row.button ~= nil)
            T:shot("hub-search-in-store")
            hub.filter = ""
            hub:rebuild()
            hub:refresh("all")
        end,
        function()
            local more = false
            for _, row in ipairs(hub.items) do if row.app.id == "store" then more = true end end
            T:check("shelf of ten offers + get more apps", more and Shelf.count(hub.shelf, Apps.apps) == #Apps.apps - 2)
            T:shot("hub-shelf")
        end,
        -- The store: get chess with one tap on its button.
        function()
            store_screen = hub:openStore()
            T.current = store_screen
        end,
        function()
            T:shot("store")
            local hit = rowFor(store_screen, "chess")
            T:check("store: chess shows get", hit and hit.row.button ~= nil)
            if hit and hit.button_rect then T:tap(center(hit.button_rect)) end
        end,
        function()
            T:check("one tap on get puts chess on the shelf", Shelf.has(hub.shelf, "chess"))
            T:shot("store-got-chess")
        end,
        -- An app's page, not yet on the shelf, then got from the page.
        function()
            page = store_screen:openPage(T:app("holdem"))
            T.current = page
        end,
        function()
            T:check("page offers get", page.results[1] and page.results[1].id == "get")
            T:shot("store-app-holdem")
            page:onChoose(1)
        end,
        function()
            T:check("got from its page", Shelf.has(hub.shelf, "holdem") and page.results[1].id == "open")
            T:shot("store-app-holdem-got")
            page:onClose()
            page = store_screen:openPage(T:app("calendar"))
            T.current = page
        end,
        function()
            local labels = {}
            for _, r in ipairs(page.results) do table.insert(labels, r.label) end
            T:check("calendar page offers phone setup", table.concat(labels, "|"):find("set up on your phone", 1, true) ~= nil, table.concat(labels, "|"))
            T:shot("store-app-calendar")
            page:onClose()
            T.current = store_screen
        end,
        -- Request an app, with the most-wanted list from a stand-in for GitHub.
        function()
            local RequestScreen = require("afterword/shop/request_screen")
            RequestScreen.transport = function(req)
                T:check("asks GitHub's search for app requests", req.url:find("label%3Aapp-request", 1, true) ~= nil)
                return 200, [[{"items":[
                    {"title":"App: Go","html_url":"https://github.com/songbachhoang/afterword/issues/7","reactions":{"+1":42}},
                    {"title":"App: Solitaire","html_url":"https://github.com/songbachhoang/afterword/issues/3","reactions":{"+1":31}},
                    {"title":"Vocabulary flashcards","html_url":"https://github.com/songbachhoang/afterword/issues/9","reactions":{"+1":1}},
                    {"title":"evil","html_url":"https://evil.example/x","reactions":{"+1":99}}]}]]
            end
            store_screen:onClose()
            T.current = hub:openRequest()
            T.current:fetch()
            RequestScreen.transport = nil
        end,
        function()
            local list = T.current:list()
            T:check("most-wanted list: three GitHub links, titles cleaned", #list == 3 and list[1].title == "Go" and list[1].votes == 42, #list)
            T:shot("request")
            local hit = T.current.hits and T.current.hits[2]
            if hit then T:tap(center(hit.rect)) end
        end,
        function()
            T:check("tap a request to vote", T.current.chosen and T.current.chosen.title == "Solitaire")
            T:shot("request-vote")
            T.current:onClose()
        end,
        -- Phone setup: a real request to the page KOReader serves, as from a phone.
        function()
            local guess = Store.open("guess")
            guess:delSetting("api_key")
            local PhoneScreen = require("afterword/phone/screen")
            T.current = PhoneScreen:new{ form = require("afterword/phone/forms").claude }
            require("ui/uimanager"):show(T.current)
        end,
        function()
            if T.current.state ~= "waiting" then T.current:startServer() end
            if T.current.state ~= "waiting" then
                T:note("phone setup: no network address on this machine, end-to-end check skipped (" .. tostring(T.current.state) .. ")")
                return
            end
            T:shot("phone-setup")
            local server = T.current.server
            local token = server.session.token
            local code = ask(server, "GET", "/" .. string.rep("a", #token))
            T:check("wrong address: 404, counted", code == 404 and server.session.wrong == 1, code)
            -- A sender that never finishes its headers can't hold up the screen.
            local slow = socket.tcp()
            slow:settimeout(2)
            assert(slow:connect(server.ip, server.port))
            slow:send("GET /" .. token .. " HTTP/1.1\r\nX-Slow: " .. string.rep("a", 9000))
            local t0 = socket.gettime()
            server:step()
            local took = socket.gettime() - t0
            slow:close()
            T:check("an endless header is dropped within 2 s", took < 2, string.format("%.2fs", took))
            local code2, page2 = ask(server, "GET", "/" .. token)
            T:check("the setup page", code2 == 200 and page2:find("Claude API key", 1, true) ~= nil
                and page2:find("Content-Security-Policy: default-src 'none'", 1, true) ~= nil, code2)
            local code3, page3 = ask(server, "POST", "/" .. token .. "/save", "key=not-a-key")
            T:check("a bad key is refused, page shown again", code3 == 400 and page3:find("start with sk-ant-", 1, true) ~= nil, code3)
            local key = "sk-ant-api03-" .. string.rep("x", 40)
            local code4, page4 = ask(server, "POST", "/" .. token .. "/save", "key=" .. key)
            T:check("a good key is saved on the Kobo", code4 == 200 and page4:find("Sent to your Kobo", 1, true) ~= nil
                and Store.open("guess"):readSetting("api_key") == key, code4)
        end,
        function()
            if T.current.state == "saved" then
                T:check("server stopped after saving", T.current.server.stopped == true)
                T:shot("phone-setup-saved")
            end
            Store.open("guess"):delSetting("api_key")
            Store.open("guess"):flush()
            T.current:onClose()
            T.current = hub
            -- Back to every app on the shelf for the suites that follow.
            for _, a in ipairs(Apps.apps) do Shelf.add(hub.shop, hub.shelf, a.id) end
            hub:rebuild()
        end,
    }
end
