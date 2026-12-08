--[[--
Phone setup, the web side: the one small page a phone opens to send a calendar address or a
key to this Kobo. Pure Lua, so tests can drive it without a network.

A session serves one form at http://<kobo>:<port>/<token>. The token is random, comes only
from the QR code on the Kobo's screen, and every other path counts as a wrong guess: after
MAX_WRONG of those, or after the session's time is up, it stops. Pages carry no script and
a strict Content-Security-Policy, and everything shown is escaped.

  session = Http.newSession{ form = <afterword/phone/forms entry>, token = "...", now = os.time() }
  status, headers, body = Http.handle(session, request, now)
  request = { method = "GET" | "POST", path = "/...", body = "a=1&b=2" }

When a save succeeds, session.saved is true and session.result holds the form's message.
--]]

local Http = {}

Http.LIFETIME = 300        -- seconds a session stays open
Http.MAX_WRONG = 20        -- wrong paths before the session stops
Http.MAX_BODY = 16 * 1024  -- largest form post accepted

local TOKEN_CHARS = "abcdefghijkmnpqrstuvwxyz23456789"   -- no l, o, 0, 1: easy to read out

-- A random token from `bytes` (a string of random bytes, e.g. from /dev/urandom).
function Http.token(bytes)
    local out = {}
    for i = 1, #bytes do
        local b = bytes:byte(i)
        out[i] = TOKEN_CHARS:sub(b % #TOKEN_CHARS + 1, b % #TOKEN_CHARS + 1)
    end
    return table.concat(out)
end

function Http.newSession(o)
    return { form = o.form, token = o.token, started = o.now, wrong = 0, state = {} }
end

function Http.expired(session, now)
    return now - session.started >= Http.LIFETIME
end

-- Whether the server should stop: saved, out of time, or too many wrong guesses.
function Http.finished(session, now)
    return session.saved or session.locked or Http.expired(session, now)
end

function Http.escape(s)
    return (tostring(s or ""):gsub("[&<>\"']", {
        ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&#39;" }))
end

local function urldecode(s)
    s = s:gsub("+", " ")
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function Http.parseForm(body)
    local out = {}
    for pair in (body or ""):gmatch("[^&]+") do
        local k, v = pair:match("^([^=]*)=?(.*)$")
        if k and k ~= "" then out[urldecode(k)] = urldecode(v or "") end
    end
    return out
end

local STYLE = [[
body{font:17px/1.5 -apple-system,system-ui,sans-serif;max-width:34em;margin:0 auto;padding:1.2em;color:#111;background:#fff}
h1{font-size:1.3em;margin:.2em 0 .6em}label{display:block;font-weight:600;margin-top:1em}
input{box-sizing:border-box;width:100%;font-size:17px;padding:.6em;border:1.5px solid #111;border-radius:6px;margin-top:.3em}
button{margin-top:1.4em;width:100%;font-size:18px;padding:.8em;background:#111;color:#fff;border:0;border-radius:6px}
.hint{color:#555;font-size:15px;margin:.2em 0 0}.note{border:1.5px solid #111;padding:.7em;border-radius:6px;margin:1em 0}
.err{border-color:#b00;color:#b00}a{color:#111}footer{color:#777;font-size:14px;margin-top:2em}
]]

local HEADERS = {
    ["Content-Type"] = "text/html; charset=utf-8",
    ["Cache-Control"] = "no-store",
    ["Referrer-Policy"] = "no-referrer",
    ["X-Frame-Options"] = "DENY",
    ["Content-Security-Policy"] = "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'",
}

local function page(title, inner)
    return table.concat{
        '<!doctype html><html lang="en"><head><meta charset="utf-8">',
        '<meta name="viewport" content="width=device-width,initial-scale=1">',
        '<meta name="robots" content="noindex"><title>', Http.escape(title), '</title><style>', STYLE,
        '</style></head><body>', inner,
        '<footer>Afterword on your Kobo · this page closes when the Kobo leaves the setup screen.</footer>',
        '</body></html>' }
end

local function message(status, title, text)
    return status, HEADERS, page(title, "<h1>" .. Http.escape(title) .. "</h1><p>" .. Http.escape(text) .. "</p>")
end

-- The form page. `values` refills what was typed (secrets are never sent back).
function Http.renderForm(session, note, is_error, values)
    local form = session.form
    local parts = { "<h1>", Http.escape(form.title), "</h1>" }
    if form.intro then table.insert(parts, "<p>" .. Http.escape(form.intro) .. "</p>") end
    if note then
        table.insert(parts, '<div class="note' .. (is_error and " err" or "") .. '">' .. Http.escape(note) .. "</div>")
    end
    for _i, link in ipairs(form.links and form.links(session.state) or {}) do
        table.insert(parts, '<p><a href="' .. Http.escape(link.url) .. '" target="_blank" rel="noopener noreferrer">'
            .. Http.escape(link.text) .. "</a></p>")
    end
    table.insert(parts, '<form method="post" action="/' .. Http.escape(session.token) .. '/save" autocomplete="off">')
    local current = form.current and form.current(session.state) or {}
    for _i, f in ipairs(form.fields(session.state)) do
        local value = ""
        if f.type ~= "password" then value = (values and values[f.name]) or current[f.name] or "" end
        table.insert(parts, '<label for="' .. Http.escape(f.name) .. '">' .. Http.escape(f.label) .. "</label>")
        table.insert(parts, '<input id="' .. Http.escape(f.name) .. '" name="' .. Http.escape(f.name)
            .. '" type="' .. ((f.type == "password") and "password" or "text")
            .. '" value="' .. Http.escape(value) .. '" placeholder="' .. Http.escape(f.placeholder or "")
            .. '" autocapitalize="off" autocorrect="off" spellcheck="false">')
        if f.hint then table.insert(parts, '<p class="hint">' .. Http.escape(f.hint) .. "</p>") end
    end
    table.insert(parts, '<button type="submit">' .. Http.escape(form.button or "Send to my Kobo") .. "</button></form>")
    return page(form.title, table.concat(parts))
end

function Http.wrongGuess(session)
    session.wrong = session.wrong + 1
    if session.wrong >= Http.MAX_WRONG then session.locked = true end
end

function Http.handle(session, req, now)
    if session.locked then return message(403, "Setup closed", "Start setup again on the Kobo.") end
    if Http.expired(session, now) then
        return message(410, "Setup closed", "This setup page timed out. Start setup again on the Kobo.")
    end
    if session.saved then
        return message(410, "Already sent", "This Kobo already got it. Start setup again on the Kobo to change it.")
    end
    local base = "/" .. session.token
    local path = (req.path or ""):gsub("%?.*$", "")
    if req.method == "GET" and (path == base or path == base .. "/") then
        return 200, HEADERS, Http.renderForm(session)
    end
    if req.method == "POST" and path == base .. "/save" then
        if req.too_big or #(req.body or "") > Http.MAX_BODY then
            return message(413, "Too long", "That was more than this page accepts.")
        end
        -- Only the fields the page shows count, so nothing else can be set through it.
        local sent, values = Http.parseForm(req.body), {}
        for _i, f in ipairs(session.form.fields(session.state)) do values[f.name] = sent[f.name] end
        local ok, note, again = session.form.save(values, session.state)
        if ok and not again then
            session.saved, session.result = true, note
            return message(200, "Sent to your Kobo", note or "Saved. You can close this page.")
        end
        return (ok and 200 or 400), HEADERS, Http.renderForm(session, note, not ok, values)
    end
    -- Browsers ask for icons on their own; those aren't guesses.
    if req.method == "GET" and (path == "/favicon.ico" or path:match("^/apple%-touch%-icon")) then
        return 404, HEADERS, ""
    end
    -- Anything else is a wrong guess at the address.
    Http.wrongGuess(session)
    return message(404, "Not found", "Scan the code on the Kobo's screen to open setup.")
end

-- Builds the HTTP response text.
function Http.response(status, headers, body)
    local reasons = { [200] = "OK", [400] = "Bad Request", [403] = "Forbidden", [404] = "Not Found",
        [410] = "Gone", [413] = "Payload Too Large" }
    local out = { string.format("HTTP/1.1 %d %s", status, reasons[status] or "OK") }
    local names = {}
    for k in pairs(headers) do table.insert(names, k) end
    table.sort(names)
    for _i, k in ipairs(names) do table.insert(out, k .. ": " .. headers[k]) end
    table.insert(out, "Content-Length: " .. #body)
    table.insert(out, "Connection: close")
    return table.concat(out, "\r\n") .. "\r\n\r\n" .. body
end

-- Splits a request at the blank line after its headers: head, rest. nil until it arrives.
function Http.splitHead(buf)
    local a, b = buf:find("\r?\n\r?\n")
    if not a then return nil end
    return buf:sub(1, a - 1), buf:sub(b + 1)
end

-- Reads "METHOD /path HTTP/1.1" and the headers we care about.
function Http.parseHead(head)
    local method, path = head:match("^(%u+)%s+(%S+)")
    local length = tonumber(head:lower():match("\ncontent%-length:%s*(%d+)") or "0") or 0
    return method, path, length
end

return Http
