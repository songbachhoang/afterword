--[[--
The Dropbox inbox: books dropped into Dropbox → Apps → Afterword land in a folder on the
Kobo, and from there on the planner's Next shelf.
--]]

local DataStorage = require("datastorage")
local Device = require("device")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local Config = require("afterword/config")
local Dropbox = require("afterword/net/dropbox")

local Inbox = {}

function Inbox.dir(store)
    local d = store:readSetting("inbox_dir")
    if d then return d end
    local base = Device:isKobo() and "/mnt/onboard" or DataStorage:getDataDir()
    -- Books that arrived before the rename (from Carta) stay where they are.
    if lfs.attributes(base .. "/Carta inbox", "mode") == "directory" then return base .. "/Carta inbox" end
    return base .. "/Afterword inbox"
end

local function randomBytes(n)
    local fh = io.open("/dev/urandom", "rb")
    if fh then
        local s = fh:read(n)
        fh:close()
        if s and #s == n then return s end
    end
    -- A guessable PKCE secret would be worse than no link at all.
    error("no /dev/urandom: can't make a safe Dropbox link")
end

function Inbox.config(store)
    return store:readSetting("dropbox") or {}
end

function Inbox.appKey(store)
    return Inbox.config(store).app_key or Config.DROPBOX_APP_KEY
end

function Inbox.isLinked(store)
    return Inbox.config(store).refresh_token ~= nil
end

function Inbox.client(store)
    local sha2 = require("ffi/sha2")
    local urls = Dropbox.URLS
    -- Development only: point the client at tools/mock_dropbox.py.
    local mock = os.getenv("AFTERWORD_DROPBOX_MOCK")
    if mock then
        urls = { authorize = mock .. "/oauth2/authorize", token = mock .. "/oauth2/token",
                 api = mock .. "/2", content = mock .. "/2" }
    end
    return Dropbox.new{
        app_key = Inbox.appKey(store),
        refresh_token = Inbox.config(store).refresh_token,
        transport = require("afterword/net/http"),
        json = require("json"),
        sha256bin = function(s) return sha2.hex_to_bin(sha2.sha256(s)) end,
        random_bytes = randomBytes,
        urls = urls,
    }
end

function Inbox.saveConfig(store, cfg)
    store:saveSetting("dropbox", cfg)
    store:flush()
end

-- Downloads new books. Returns the list of new books, or nil and an error code
-- ("not_linked", "link_expired", "network", ...). Blocks while it runs.
function Inbox.sync(store)
    local cfg = Inbox.config(store)
    if not cfg.refresh_token then return nil, "not_linked" end
    local dir = Inbox.dir(store)
    util.makePath(dir)
    cfg.seen = cfg.seen or {}
    local client = Inbox.client(store)
    local new, problems = client:syncInto(dir, cfg.seen, function(p) return lfs.attributes(p, "size") end)
    if not new then
        if problems == "link_expired" then cfg.refresh_token = nil end
        Inbox.saveConfig(store, cfg)
        return nil, problems
    end
    cfg.last_sync = os.time()
    Inbox.saveConfig(store, cfg)
    return new, problems
end

return Inbox
