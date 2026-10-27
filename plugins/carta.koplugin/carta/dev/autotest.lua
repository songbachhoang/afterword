-- luacheck: no max line length
-- Development only: drives Carta through the hub, the reading planner (with a fake Dropbox
-- from tools/mock_dropbox.py), a short chess game and the board gallery, saving a screenshot
-- after each step. Runs when KOReader starts with CARTA_AUTOTEST=<folder>.
local DataStorage = require("datastorage")
local Device = require("device")
local DocSettings = require("docsettings")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")
local util = require("util")
local Screen = Device.screen

local M = {}

-- A small library: two books in progress (one with reading statistics), an unread book
-- with a messy file name, an unread one, and a finished one.
local BOOKS = {
    { file = "Liu Cixin - The Three-Body Problem.epub", percent = 0.37, pages = 412,
      title = "The Three-Body Problem", authors = "Liu Cixin", read_time = 10800, read_pages = 150 },
    { file = "Do Hard Things.epub", percent = 0.02, pages = 320, title = "Do Hard Things", authors = "Steve Magness" },
    { file = "(Collins Business Essentials) Geoffrey A. Moore - Crossing the Chasm, 3rd Edition_ Marketing and Selling-HarperCollins (2014).pdf" },
    { file = "Atomic Habits.epub" },
    { file = "Finished Novel.epub", percent = 1, pages = 200, title = "Finished Novel" },
}

local function makeLibrary(dir)
    util.makePath(dir)
    local SQ3 = require("lua-ljsqlite3/init")
    local db = SQ3.open(DataStorage:getSettingsDir() .. "/statistics.sqlite3")
    db:exec([[CREATE TABLE IF NOT EXISTS book (id integer PRIMARY KEY autoincrement, title text, authors text,
        notes integer, last_open integer, highlights integer, pages integer, series text, language text,
        md5 text, total_read_time integer, total_read_pages integer);]])
    for _, b in ipairs(BOOKS) do
        local path = dir .. "/" .. b.file
        local fh = io.open(path, "wb")
        fh:write("fake book " .. b.file)
        fh:close()
        if b.percent then
            local ds = DocSettings:open(path)
            ds:saveSetting("percent_finished", b.percent)
            ds:saveSetting("doc_pages", b.pages)
            ds:saveSetting("doc_props", { title = b.title, authors = b.authors })
            ds:saveSetting("summary", { status = (b.percent >= 1) and "complete" or "reading" })
            ds:flush()
        end
        if b.read_time then
            db:exec(string.format("INSERT INTO book (title, md5, pages, total_read_time, total_read_pages) VALUES ('%s', '%s', %d, %d, %d);",
                b.title, util.partialMD5(path), b.pages, b.read_time, b.read_pages))
        end
    end
    db:close()
end

function M.run(outdir)
    require("carta/store").deleteAll()
    local log = io.open(outdir .. "/log.txt", "w")
    local function note(s)
        log:write(s .. "\n"); log:flush()
        logger.info("carta autotest:", s)
    end
    local function check(name, ok, detail)
        note(string.format("check %s: %s%s", name, ok and "ok" or "FAILED", detail and (" (" .. detail .. ")") or ""))
    end
    local shots = 0
    local current
    -- KOReader's own notices (first-run tips) would sit on top of the screenshots.
    local function closeNotices()
        for i = #UIManager._window_stack, 1, -1 do
            local w = UIManager._window_stack[i].widget
            if w and w.text and w.dismiss_callback == nil and w.name ~= "carta_hub" and not w.board then
                UIManager:close(w)
            end
        end
    end
    local function shot(name)
        closeNotices()
        UIManager:forceRePaint()
        shots = shots + 1
        local path = string.format("%s/%02d-%s.png", outdir, shots, name)
        Screen:shot(path)
        local info = ""
        if current and current.sans then
            info = string.format(" | status=%s | mode=%s | results=%d | moves=%s", tostring(current.status),
                current.mode, #current.results, table.concat(current.sans, " "))
        elseif current and current.entries then
            info = string.format(" | shelf=%s | prompt=%s", current.shelf, tostring(current:promptText()))
        end
        note(string.format("%02d-%s%s", shots, name, info))
    end
    local function tapSquare(name)
        local b = current.board
        local x, y = b:center(name:byte(1) - 97, tonumber(name:sub(2, 2)) - 1)
        current:onTap(nil, { pos = Geom:new{ x = x, y = y, w = 0, h = 0 } })
    end
    local function appById(id)
        for _, a in ipairs(require("carta/apps").apps) do if a.id == id then return a end end
    end
    local function entry(title)
        for _, e in ipairs(current.entries) do if e.title == title then return e end end
    end
    local function chooseAction(id, shelf)
        for i, a in ipairs(current.results) do
            if a.id == id and (shelf == nil or a.shelf == shelf) then current:onChoose(i) return end
        end
    end

    local Hub = require("carta/hub")
    local hub = Hub:new{}
    local library = DataStorage:getDataDir() .. "/books"

    local steps = {
        -- A chess game saved by the first version (settings/carta.lua) must carry over.
        function()
            local old = require("luasettings"):open(DataStorage:getSettingsDir() .. "/carta.lua")
            old:saveSetting("moves", { "e2e4", "e7e5" })
            old:flush()
            local chess = require("carta/games/chess/screen"):new{}
            local got = table.concat(chess.sans, " ")
            check("old chess save migrates", got == "e4 e5", got)
            chess:onClosing()
            require("carta/store").deleteAll()
        end,
        function()
            makeLibrary(library)
            G_reader_settings:saveSetting("home_dir", library)
            UIManager:show(hub)
            current = hub
        end,
        function() shot("hub") end,

        -- Reading planner
        function() current = hub:openApp(appById("planner")) end,
        function()
            check("half-read books start on next", entry("The Three-Body Problem").shelf == "next")
            check("unread book starts on someday", entry("Atomic Habits").shelf == "someday")
            check("finished book is done", entry("Finished Novel").shelf == "done")
            check("title from a messy file name", entry("Crossing the Chasm, 3rd Edition") ~= nil)
            local spp = entry("The Three-Body Problem").spp
            check("pace from KOReader statistics", spp == 72, tostring(spp))
            current:selectShelf("next")
        end,
        function() shot("planner-next") end,
        function()
            for i, e in ipairs(current:rows()) do if e.title == "The Three-Body Problem" then current.row_cursor = i end end
            current:updateActions()
            chooseAction("move", "now")
            local e = entry("The Three-Body Problem")
            e.target = require("carta/planner/model").targetPresets(os.time())[3].time   -- end of month
            current:saveBooks()
            current:selectShelf("now")
        end,
        function() shot("planner-now") end,
        -- Dropbox: link through the fake server (it stands in for approving on the phone), then sync.
        function()
            local Inbox = require("carta/planner/inbox")
            local cfg = Inbox.config(current.store)
            cfg.app_key = "test-app-key"
            Inbox.saveConfig(current.store, cfg)
            local url, verifier = Inbox.client(current.store):startLink()
            local status, body = require("carta/net/http"){ method = "GET", url = url }
            local code = status == 200 and require("json").decode(body).code
            check("approval returns a code", code == "CODE123", tostring(status))
            check("dropbox linked (PKCE accepted)", current:finishLink(code, verifier) == true)
            closeNotices()
            local new = current:doSync()
            check("two books downloaded, the .md skipped", new and #new == 2, new and tostring(#new))
            local inbox = Inbox.dir(current.store)
            local fh = io.open(inbox .. "/Ba người lính ngự lâm.epub", "rb")
            local content = fh and fh:read("*a")
            if fh then fh:close() end
            check("Vietnamese file name downloads intact", content == "PK fake epub two")
            check("no .part files left", lfs.attributes(inbox .. "/Project Hail Mary.epub.part", "mode") == nil)
            check("new books land on next", entry("Project Hail Mary") and entry("Project Hail Mary").shelf == "next")
        end,
        function() shot("planner-inbox") end,
        function()
            local new = current:doSync()
            check("second sync finds nothing new", new and #new == 0, new and tostring(#new))
            local mock = os.getenv("CARTA_DROPBOX_MOCK")
            local _, body = require("carta/net/http"){ method = "GET", url = mock .. "/state" }
            note("dropbox calls: " .. tostring(body))
        end,
        function() current:linkDropbox() end,
        function() shot("planner-link-qr") end,
        function()
            local top = UIManager._window_stack[#UIManager._window_stack].widget
            top.dismiss_callback = nil
            UIManager:close(top)
            current:onClose()
            current = hub
        end,

        -- Chess
        function()
            current = hub:openApp(appById("chess"))
        end,
        function() shot("chess-start") end,
        function() tapSquare("e2") end,
        function() shot("chess-pawn-selected") end,
        function() tapSquare("e4") end,
        "wait",
        function() shot("chess-reply") end,
        function() current:runSearch("b") end,
        function() current:onPageFwd(); current:onPageFwd() end,
        function() shot("chess-search-cursor") end,
        function() current:clearSelection(); current:onHint("undo") end,
        function() current:onClose(); current = hub end,
        function() shot("hub-after") end,
    }
    for _, demo in ipairs({ "xiangqi", "go", "ganh", "caro" }) do
        table.insert(steps, function()
            current = require("carta/dev/gallery"):new{ demo = demo }
            UIManager:show(current)
        end)
        table.insert(steps, function() shot("gallery-" .. demo) end)
        table.insert(steps, function() current:onClose(); current = hub end)
    end

    local i = 0
    local next_step
    next_step = function()
        i = i + 1
        local s = steps[i]
        if not s then
            note("done")
            log:close()
            UIManager:quit()
            return
        end
        if s == "wait" then
            local t0 = time.now()
            local function poll()
                if current.thinker:busy() and time.to_s(time.now() - t0) < 30 then
                    UIManager:scheduleIn(0.2, poll)
                else
                    note(string.format("engine replied after %.1fs", time.to_s(time.now() - t0)))
                    UIManager:scheduleIn(0.3, next_step)
                end
            end
            UIManager:scheduleIn(0.3, poll)
            return
        end
        local ok, err = pcall(s)
        if not ok then note("step " .. i .. " failed: " .. tostring(err)) end
        UIManager:scheduleIn(0.5, next_step)
    end
    UIManager:scheduleIn(0.5, next_step)
end

return M
