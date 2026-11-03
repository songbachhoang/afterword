--[[--
A small Dropbox client for the Afterword inbox: link once, then list one folder and download
new books.

Linking uses OAuth 2 with PKCE and no redirect: the reader opens a link on their phone,
approves, and types the short code Dropbox shows into the Kobo. No app secret is needed,
so nothing secret ships with the plugin. Afterword's Dropbox app should use the "App folder"
permission (Dropbox → Apps → <app name>) and read-only scopes, so a leaked token can only
read that one folder, and can be revoked from Dropbox's settings.

Everything that touches the network or KOReader is passed in, so this file can be tested
against a fake Dropbox:
  transport(req) -> status, body     req = { method, url, headers, body, sink_file }
  json = { encode, decode }, sha256bin(s), random_bytes(n), now() -> seconds
--]]

local Dropbox = {}
Dropbox.__index = Dropbox

Dropbox.URLS = {
    authorize = "https://www.dropbox.com/oauth2/authorize",
    token = "https://api.dropboxapi.com/oauth2/token",
    api = "https://api.dropboxapi.com/2",
    content = "https://content.dropboxapi.com/2",
}

-- Book formats KOReader can open.
local ACCEPT = { epub = true, pdf = true, mobi = true, azw3 = true, azw = true, fb2 = true, djvu = true,
                 cbz = true, docx = true, rtf = true, txt = true, html = true, htm = true }

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function base64(s)
    return ((s:gsub(".", function(c)
        local byte, bits = c:byte(), ""
        for i = 8, 1, -1 do bits = bits .. ((byte % 2 ^ i - byte % 2 ^ (i - 1) > 0) and "1" or "0") end
        return bits
    end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(x)
        if #x < 6 then return "" end
        local n = 0
        for i = 1, 6 do n = n + ((x:sub(i, i) == "1") and 2 ^ (6 - i) or 0) end
        return B64:sub(n + 1, n + 1)
    end) .. ({ "", "==", "=" })[#s % 3 + 1])
end

local function base64url(s)
    return (base64(s):gsub("%+", "-"):gsub("/", "_"):gsub("=", ""))
end
Dropbox.base64url = base64url

local function urlencode(s)
    return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function form(pairs_list)
    local out = {}
    for _, kv in ipairs(pairs_list) do table.insert(out, urlencode(kv[1]) .. "=" .. urlencode(kv[2])) end
    return table.concat(out, "&")
end

function Dropbox.new(o)
    local self = setmetatable(o, Dropbox)
    self.urls = o.urls or Dropbox.URLS
    self.now = o.now or os.time
    return self
end

function Dropbox.accepts(name)
    local ext = name:match("%.([^%.]+)$")
    return ext ~= nil and ACCEPT[ext:lower()] == true
end

-- Characters FAT32 (the Kobo's storage) doesn't allow in file names.
function Dropbox.safeName(name)
    return (name:gsub("[%c/\\:%*%?\"<>|]", "_"))
end

---------------------------------------------------------------------------
-- Linking
---------------------------------------------------------------------------
-- Returns the URL to open on a phone, and the verifier to keep until finishLink.
function Dropbox:startLink()
    local verifier = base64url(self.random_bytes(32))
    local challenge = base64url(self.sha256bin(verifier))
    local url = self.urls.authorize .. "?" .. form{
        { "client_id", self.app_key },
        { "response_type", "code" },
        { "code_challenge", challenge },
        { "code_challenge_method", "S256" },
        { "token_access_type", "offline" },
    }
    return url, verifier
end

function Dropbox:post(url, headers, body)
    return self.transport{ method = "POST", url = url, headers = headers, body = body }
end

local FORM = { ["Content-Type"] = "application/x-www-form-urlencoded" }

-- Exchanges the code the reader typed for a long-lived refresh token.
function Dropbox:finishLink(code, verifier)
    local status, resp = self:post(self.urls.token, FORM, form{
        { "code", code },
        { "grant_type", "authorization_code" },
        { "code_verifier", verifier },
        { "client_id", self.app_key },
    })
    if status ~= 200 then return nil, (status == 400) and "bad_code" or "network", status end
    local ok, t = pcall(self.json.decode, resp)
    if not ok or type(t) ~= "table" or not t.refresh_token then return nil, "bad_response" end
    self.refresh_token = t.refresh_token
    self.access_token = t.access_token
    self.access_expires = self.now() + (t.expires_in or 0)
    return t.refresh_token
end

-- A valid short-lived access token, refreshed when needed.
function Dropbox:token(force)
    if not force and self.access_token and self.now() < (self.access_expires or 0) - 60 then
        return self.access_token
    end
    if not self.refresh_token then return nil, "not_linked" end
    local status, resp = self:post(self.urls.token, FORM, form{
        { "grant_type", "refresh_token" },
        { "refresh_token", self.refresh_token },
        { "client_id", self.app_key },
    })
    if status == 400 or status == 401 then return nil, "link_expired" end
    if status ~= 200 then return nil, "network", status end
    local ok, t = pcall(self.json.decode, resp)
    if not ok or type(t) ~= "table" or not t.access_token then return nil, "bad_response" end
    self.access_token = t.access_token
    self.access_expires = self.now() + (t.expires_in or 0)
    return self.access_token
end

---------------------------------------------------------------------------
-- Files
---------------------------------------------------------------------------
-- A JSON API call, retried once with a fresh token if Dropbox says the token expired.
function Dropbox:rpc(endpoint, args)
    for attempt = 1, 2 do
        local tok, err, code = self:token(attempt == 2)
        if not tok then return nil, err, code end
        local status, resp = self:post(self.urls.api .. endpoint,
            { ["Authorization"] = "Bearer " .. tok, ["Content-Type"] = "application/json" }, self.json.encode(args))
        if status == 200 then
            local ok, t = pcall(self.json.decode, resp)
            if ok and type(t) == "table" then return t end
            return nil, "bad_response"
        end
        if status ~= 401 then return nil, "api", status end
        self.access_token = nil
    end
    return nil, "unauthorized"
end

-- Every entry in a folder ("" is the app folder itself), following Dropbox's paging.
function Dropbox:listFolder(path)
    local out = {}
    local res, err, code = self:rpc("/files/list_folder", { path = path or "", recursive = false })
    while res do
        for _, e in ipairs(res.entries or {}) do table.insert(out, e) end
        if not res.has_more then return out end
        res, err, code = self:rpc("/files/list_folder/continue", { cursor = res.cursor })
    end
    return nil, err, code
end

-- Downloads one file by its Dropbox id. The id is plain ASCII, which the Dropbox-API-Arg
-- header requires; a path with Vietnamese letters would need escaping. Writes to a
-- ".part" file first, so a broken download never looks like a finished book.
function Dropbox:download(id, dest)
    for attempt = 1, 2 do
        local tok, err = self:token(attempt == 2)
        if not tok then return nil, err end
        local part = dest .. ".part"
        local status = self.transport{
            method = "POST",
            url = self.urls.content .. "/files/download",
            headers = { ["Authorization"] = "Bearer " .. tok, ["Dropbox-API-Arg"] = self.json.encode({ path = id }) },
            sink_file = part,
        }
        if status == 200 then
            os.remove(dest)
            os.rename(part, dest)
            return true
        end
        os.remove(part)
        if status ~= 401 then return nil, "download", status end
        self.access_token = nil
    end
    return nil, "unauthorized"
end

-- Downloads books that are new or changed since the last sync into dir.
-- seen maps Dropbox id -> revision and is updated in place. local_size(path) returns a
-- local file's size, or nil if there is none.
-- Returns the new books ({ name, path }) and a list of problems.
function Dropbox:syncInto(dir, seen, local_size)
    local entries, err, code = self:listFolder("")
    if not entries then return nil, err, code end
    local new, problems = {}, {}
    for _, e in ipairs(entries) do
        if e[".tag"] == "file" and Dropbox.accepts(e.name) and seen[e.id] ~= e.rev then
            local dest = dir .. "/" .. Dropbox.safeName(e.name)
            local skip = false
            if not seen[e.id] and local_size(dest) then
                if e.size and local_size(dest) == e.size then
                    -- Same name and size: already here (for example after Afterword's data was reset).
                    seen[e.id], skip = e.rev, true
                else
                    -- Never overwrite a different book that happens to have the same name.
                    local n, base, ext = 2, dest:match("^(.*)(%.[^%.]+)$")
                    while local_size(dest) do
                        dest = string.format("%s (%d)%s", base, n, ext)
                        n = n + 1
                    end
                end
            end
            if not skip then
                local ok, derr, dcode = self:download(e.id, dest)
                if ok then
                    seen[e.id] = e.rev
                    table.insert(new, { name = e.name, path = dest })
                else
                    table.insert(problems, { name = e.name, error = derr, code = dcode })
                end
            end
        end
    end
    return new, problems
end

return Dropbox
