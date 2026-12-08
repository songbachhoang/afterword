--[[--
Phone setup, the network side: serves one afterword/phone/http.lua session on the home
network while the setup screen is open. One request at a time, polled from KOReader's UI
loop, so nothing runs in the background and the server stops with the screen.
--]]

local socket = require("socket")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Http = require("afterword/phone/http")

local Server = {}
Server.__index = Server

Server.PORTS = { 8765, 8766, 8767, 8768, 8769 }
Server.POLL = 0.25   -- seconds between checks for a phone

-- This Kobo's address on the Wi-Fi network. Connecting a UDP socket sends nothing; it only
-- asks the system which interface would be used.
function Server.localAddress()
    local udp = socket.udp()
    if not udp then return nil end
    local ok = udp:setpeername("192.0.2.1", 9)   -- TEST-NET-1: any routable address works
    local ip = ok and udp:getsockname()
    udp:close()
    if ip and ip ~= "0.0.0.0" and not ip:match("^127%.") then return ip end
end

-- Seconds on a clock that never jumps, for the session's time limit.
local function clock()
    local time = require("ui/time")
    return time.to_s(time.monotonic())
end

-- Reads one request with hard limits: the whole request within READ_TIME seconds and headers
-- under MAX_HEAD bytes, so a slow or endless sender can't hold up the Kobo's screen (this runs
-- on the UI thread). Returns the request, or nil and whether the connection sent nothing.
Server.READ_TIME = 1.5
Server.FIRST_BYTE = 0.3
Server.MAX_HEAD = 8 * 1024

local function readRequest(client)
    client:settimeout(0.05)
    local started = socket.gettime()
    local buf = ""
    while true do
        local data, err, partial = client:receive(4096)
        local chunk = data or partial
        if chunk and #chunk > 0 then buf = buf .. chunk end
        local head, rest = Http.splitHead(buf)
        if head then
            local method, path, length = Http.parseHead(head)
            if not method then return nil, false end
            if length > Http.MAX_BODY then return { method = method, path = path, too_big = true } end
            if #rest >= length then return { method = method, path = path, body = rest:sub(1, length) } end
        elseif #buf > Server.MAX_HEAD then
            return nil, false
        end
        local waited = socket.gettime() - started
        if #buf == 0 and (err == "closed" or waited > Server.FIRST_BYTE) then return nil, true end
        if err == "closed" or waited > Server.READ_TIME then return nil, false end
    end
end

local function randomBytes(n)
    local fh = io.open("/dev/urandom", "rb")
    if fh then
        local s = fh:read(n)
        fh:close()
        if s and #s == n then return s end
    end
    error("no /dev/urandom: phone setup needs a random source")
end

-- o: { form, on_done(session) }. Returns the server, or nil and a reason.
function Server.start(o)
    local ip = Server.localAddress()
    if not ip then return nil, "no_wifi" end
    local ok, bytes = pcall(randomBytes, 10)
    if not ok then return nil, "no_random" end
    local listener, port
    for _i, p in ipairs(Server.PORTS) do
        listener = socket.bind(ip, p)
        if listener then
            port = p
            break
        end
    end
    if not listener then return nil, "no_port" end
    listener:settimeout(0)
    local self = setmetatable({
        listener = listener,
        ip = ip,
        port = port,
        session = Http.newSession{ form = o.form, token = Http.token(bytes), now = clock() },
        on_done = o.on_done,
    }, Server)
    self.url = string.format("http://%s:%d/%s", ip, port, self.session.token)
    self.poll = function() self:step() end
    UIManager:scheduleIn(Server.POLL, self.poll)
    return self
end

function Server:step()
    if self.stopped then return end
    local client = self.listener:accept()
    if client then
        local ok, err = pcall(function()
            local req, silent = readRequest(client)
            if req then
                local status, headers, body = Http.handle(self.session, req, clock())
                client:send(Http.response(status, headers, body))
            elseif not silent then
                Http.wrongGuess(self.session)   -- garbled: counts like a wrong address (browsers
                -- also open idle connections ahead of time; those don't count)
            end
        end)
        if not ok then logger.warn("Afterword phone setup:", err) end
        client:close()
    end
    if Http.finished(self.session, clock()) then
        self:stop()
        if self.on_done then self.on_done(self.session) end
        return
    end
    UIManager:scheduleIn(Server.POLL, self.poll)
end

function Server:secondsLeft()
    return math.max(0, Http.LIFETIME - (clock() - self.session.started))
end

function Server:stop()
    if self.stopped then return end
    self.stopped = true
    UIManager:unschedule(self.poll)
    self.listener:close()
end

return Server
