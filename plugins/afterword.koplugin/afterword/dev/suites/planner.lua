-- luacheck: no max line length
-- Self-test: the reading planner with a small fake library, and the Dropbox inbox against
-- tools/mock_dropbox.py (scripts/screenshots.sh starts it and sets AFTERWORD_DROPBOX_MOCK).
local DataStorage = require("datastorage")
local DocSettings = require("docsettings")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")

-- Two books in progress (one with reading statistics), an unread book with a messy file
-- name, an unread one, and a finished one.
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

return function(T)
    local library = DataStorage:getDataDir() .. "/books"
    local function entry(title)
        for _, e in ipairs(T.current.entries) do if e.title == title then return e end end
    end
    local function chooseAction(id, shelf)
        for i, a in ipairs(T.current.results) do
            if a.id == id and (shelf == nil or a.shelf == shelf) then T.current:onChoose(i) return end
        end
    end
    return {
        function()
            makeLibrary(library)
            G_reader_settings:saveSetting("home_dir", library)
            T:open("planner")
        end,
        function()
            T:check("half-read books start on next", entry("The Three-Body Problem").shelf == "next")
            T:check("unread book starts on someday", entry("Atomic Habits").shelf == "someday")
            T:check("finished book is done", entry("Finished Novel").shelf == "done")
            T:check("title from a messy file name", entry("Crossing the Chasm, 3rd Edition") ~= nil)
            local spp = entry("The Three-Body Problem").spp
            T:check("pace from KOReader statistics", spp == 72, spp)
            T.current:selectShelf("next")
        end,
        function() T:shot("planner-next") end,
        function()
            for i, e in ipairs(T.current:rows()) do if e.title == "The Three-Body Problem" then T.current.row_cursor = i end end
            T.current:updateActions()
            chooseAction("move", "now")
            entry("The Three-Body Problem").target = require("afterword/planner/model").targetPresets(os.time())[3].time
            T.current:saveBooks()
            T.current:selectShelf("now")
        end,
        function() T:shot("planner-now") end,
        -- The wake-up nudge, as KOReader's Resume event would trigger it.
        function()
            local Nudge = require("afterword/planner/nudge")
            local text = Nudge.text(T.current.store, os.time())
            T:check("wake-up nudge names the book", text and text:find("Three%-Body") ~= nil, text)
            T.current.store:saveSetting("nudge_last", 0)
            Nudge.onWake()
        end,
        function() T:shot("planner-nudge", true) end,
        function()
            local Nudge = require("afterword/planner/nudge")
            local before = T.current.store:readSetting("nudge_last")
            Nudge.onWake()
            T:check("nudge waits 4 hours before showing again", T.current.store:readSetting("nudge_last") == before)
            T:closeNotices()
        end,
        -- Dropbox: link through the fake server (it stands in for approving on the phone), then sync.
        function()
            local Inbox = require("afterword/planner/inbox")
            local cfg = Inbox.config(T.current.store)
            cfg.app_key = "test-app-key"
            Inbox.saveConfig(T.current.store, cfg)
            local url, verifier = Inbox.client(T.current.store):startLink()
            local status, body = require("afterword/net/http"){ method = "GET", url = url }
            local code = status == 200 and require("json").decode(body).code
            T:check("approval returns a code", code == "CODE123", status)
            T:check("dropbox linked (PKCE accepted)", T.current:finishLink(code, verifier) == true)
            T:closeNotices()
            local new = T.current:doSync()
            T:check("two books downloaded, the .md skipped", new and #new == 2, new and #new)
            local inbox = Inbox.dir(T.current.store)
            local fh = io.open(inbox .. "/Ba người lính ngự lâm.epub", "rb")
            local content = fh and fh:read("*a")
            if fh then fh:close() end
            T:check("Vietnamese file name downloads intact", content == "PK fake epub two")
            T:check("no .part files left", lfs.attributes(inbox .. "/Project Hail Mary.epub.part", "mode") == nil)
            T:check("new books land on next", entry("Project Hail Mary") and entry("Project Hail Mary").shelf == "next")
        end,
        function() T:shot("planner-inbox") end,
        function()
            local new = T.current:doSync()
            T:check("second sync finds nothing new", new and #new == 0, new and #new)
            local _, body = require("afterword/net/http"){ method = "GET", url = os.getenv("AFTERWORD_DROPBOX_MOCK") .. "/state" }
            T:note("dropbox calls: " .. tostring(body))
        end,
        function() T.current:linkDropbox() end,
        function() T:shot("planner-link-qr") end,
        function() T:closeTop() end,
    }
end
