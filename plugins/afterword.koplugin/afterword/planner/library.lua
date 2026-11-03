--[[--
Finds the reader's books on the device and what KOReader knows about each: title, author,
progress, page count, and reading speed from KOReader's statistics.
--]]

local DataStorage = require("datastorage")
local Device = require("device")
local DocSettings = require("docsettings")
local DocumentRegistry = require("document/documentregistry")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local Model = require("afterword/planner/model")

local Library = {}

function Library.homeDir()
    return G_reader_settings:readSetting("home_dir") or Device.home_dir or DataStorage:getDataDir()
end

local function scanDir(dir, depth, out, seen)
    if depth < 0 or seen[dir] then return end
    seen[dir] = true
    local ok, iter, obj = pcall(lfs.dir, dir)
    if not ok then return end
    for name in iter, obj do
        if name ~= "." and name ~= ".." and not name:match("^%._") then
            local path = dir .. "/" .. name
            local mode = lfs.attributes(path, "mode")
            if mode == "directory" then
                -- Skip hidden folders and KOReader's .sdr metadata folders below the roots.
                if not name:match("^%.") and not name:match("%.sdr$") then scanDir(path, depth - 1, out, seen) end
            elseif mode == "file" and not name:match("%.part$") and DocumentRegistry:hasProvider(path)
                and not DocumentRegistry:isImageFile(path) then
                table.insert(out, path)
            end
        end
    end
end

-- Book files under the given folders (four levels deep), without duplicates.
function Library.scan(roots)
    local out, seen = {}, {}
    for _, root in ipairs(roots) do scanDir((root:gsub("/+$", "")), 4, out, seen) end
    return out
end

-- Title, authors, progress (0..1), page count and status ("reading", "complete", "abandoned").
function Library.info(path)
    local info = {}
    if DocSettings:hasSidecarFile(path) then
        local ds = DocSettings:open(path)
        info.percent = ds:readSetting("percent_finished")
        local stats = ds:readSetting("stats")
        info.pages = ds:readSetting("doc_pages") or (stats and stats.pages ~= 0 and stats.pages) or nil
        local summary = ds:readSetting("summary")
        info.status = summary and summary.status
        local props = ds:readSetting("doc_props")
        if props then
            info.title = props.display_title or props.title
            info.authors = props.authors
        end
    end
    if not info.title or info.title == "" then
        -- The cover browser's cache has metadata for books never opened.
        local ok, BookInfoManager = pcall(require, "bookinfomanager")
        if ok and BookInfoManager then
            local bi_ok, bi = pcall(BookInfoManager.getBookInfo, BookInfoManager, path)
            if bi_ok and bi then
                if bi.title and bi.title ~= "" then info.title = bi.title end
                info.authors = info.authors or bi.authors
                info.pages = info.pages or bi.pages
            end
        end
    end
    if not info.title or info.title == "" then
        local title, author = Model.titleFromFilename(path)
        info.title, info.authors = title, info.authors or author
    end
    if info.authors then info.authors = info.authors:gsub("\n", ", ") end
    return info
end

-- Seconds per page for each book (by KOReader's partial MD5), and an overall average,
-- from KOReader's reading statistics. Both may be missing on a fresh install.
function Library.speeds()
    local path = DataStorage:getSettingsDir() .. "/statistics.sqlite3"
    if lfs.attributes(path, "mode") ~= "file" then return {}, nil end
    local ok_sq, SQ3 = pcall(require, "lua-ljsqlite3/init")
    if not ok_sq then return {}, nil end
    local ok, conn = pcall(SQ3.open, path, "ro")
    if not ok or not conn then return {}, nil end
    local speeds, total_time, total_pages = {}, 0, 0
    local ok_q, res = pcall(conn.exec, conn,
        "SELECT md5, total_read_time, total_read_pages FROM book WHERE total_read_pages > 0;")
    if ok_q and res and res[1] then
        for i = 1, #res[1] do
            local md5, t, p = res[1][i], tonumber(res[2][i]), tonumber(res[3][i])
            if t and p and t > 0 then
                total_time, total_pages = total_time + t, total_pages + p
                -- A handful of pages says little about someone's pace.
                if md5 and p >= 5 then speeds[md5] = math.min(600, math.max(10, t / p)) end
            end
        end
    elseif not ok_q then
        logger.warn("afterword: could not read reading statistics:", res)
    end
    conn:close()
    local global = (total_pages >= 20) and math.min(600, math.max(10, total_time / total_pages)) or nil
    return speeds, global
end

return Library
