--[[--
KOReader's network stack wrapped as a transport for afterword/net clients:
transport{ method, url, headers, body, sink_file } -> status, body.
With sink_file, the response goes straight to that file instead of memory.
--]]

local http = require("socket.http")
local ltn12 = require("ltn12")
local socket = require("socket")
local socketutil = require("socketutil")

local function transport(req)
    local chunks = {}
    local sink
    if req.sink_file then
        local fh = io.open(req.sink_file, "wb")
        if not fh then return nil, "cannot write " .. req.sink_file end
        sink = ltn12.sink.file(fh)
    else
        sink = ltn12.sink.table(chunks)
    end
    local headers = {}
    for k, v in pairs(req.headers or {}) do headers[k] = v end
    headers["Content-Length"] = tostring(req.body and #req.body or 0)
    socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT)
    local code, _, status = socket.skip(1, http.request{
        url = req.url,
        method = req.method or "GET",
        headers = headers,
        source = req.body and ltn12.source.string(req.body) or nil,
        sink = sink,
    })
    socketutil:reset_timeout()
    if type(code) ~= "number" then return nil, tostring(status or code) end
    return code, table.concat(chunks)
end

return transport
