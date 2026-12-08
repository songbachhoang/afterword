--[[--
Requests for new apps: GitHub issues with the app-request label, opened from a form, voted on
with 👍. Pure Lua, so tests can check the parsing without a network.
--]]

local Requests = {}

Requests.LABEL = "app-request"
Requests.MAX = 5
Requests.MAX_AGE = 6 * 3600   -- seconds before the list is fetched again

function Requests.formUrl(repo)
    return "https://github.com/" .. repo .. "/issues/new?template=app-request.yml"
end

-- The five most-wanted open requests, by 👍 (GitHub's search API; no sign-in needed).
function Requests.searchUrl(repo)
    return "https://api.github.com/search/issues?q=repo%3A" .. repo:gsub("/", "%%2F")
        .. "+label%3A" .. Requests.LABEL .. "+is%3Aissue+is%3Aopen&sort=reactions-%2B1&order=desc&per_page="
        .. Requests.MAX
end

-- Titles from the issue form start with "App: "; that part isn't shown.
local function clean(title)
    title = (title or ""):gsub("^%s*%[?[Aa]pp%]?%s*[:%-]%s*", ""):gsub("%s+", " ")
    return (title:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- data: the decoded search response. Returns { { title, votes, url } }, or nil if it isn't one.
function Requests.parse(data)
    if type(data) ~= "table" or type(data.items) ~= "table" then return nil end
    local out = {}
    for _i, item in ipairs(data.items) do
        if type(item) == "table" and type(item.title) == "string" and type(item.html_url) == "string"
            and item.html_url:match("^https://github%.com/") then
            local votes = type(item.reactions) == "table" and tonumber(item.reactions["+1"]) or 0
            table.insert(out, { title = clean(item.title), votes = votes or 0, url = item.html_url })
            if #out >= Requests.MAX then break end
        end
    end
    return out
end

function Requests.stale(saved, now)
    return not saved or not saved.at or now - saved.at > Requests.MAX_AGE
end

return Requests
