-- luacheck: no max line length
-- Self-test: Today on the sleep screen. Runs after the calendar and Top 3 suites, so their
-- data is there; adds a book on the planner's "now" shelf. Turns the sleep screen on, checks
-- it is redrawn only when something changed (and from KOReader's own sleep-screen setup),
-- saves the morning and evening images, and turns it off again.
local DataStorage = require("datastorage")
local Image = require("afterword/day/today_image")
local Store = require("afterword/store")

return function(T)
    local function copyFile(from, to)
        local fi = io.open(from, "rb")
        if not fi then return false end
        local fo = io.open(to, "wb")
        fo:write(fi:read("*a"))
        fi:close()
        fo:close()
        return true
    end
    local before_type
    return {
        function()
            local book = DataStorage:getDataDir() .. "/The Three-Body Problem.epub"
            local fh = io.open(book, "wb")
            fh:write("fake book")
            fh:close()
            local planner = Store.open("planner")
            local books = planner:readSetting("books") or {}
            books[book] = { shelf = "now", title = "The Three-Body Problem", pages = 412, spp = 60,
                            target = os.time() + 12 * 86400 }
            planner:saveSetting("books", books)
            planner:flush()
            before_type = G_reader_settings:readSetting("screensaver_type")
            T:open("today")
        end,
        function()
            T:check("off at first", not Image.enabled())
            local page = Image.page()
            T:check("page has reading, top 3 and calendar", #page.sections == 3, #page.sections)
            T:shot("today-preview-off")
            T.current:onChoose(1)
        end,
        function()
            T:check("on: KOReader shows our image", Image.enabled(), G_reader_settings:readSetting("screensaver_document_cover"))
            T:check("image written", io.open(Image.path()) ~= nil)
            T:check("nothing changed: no redraw", Image.write(false) == false)
            T:shot("today-preview-on")
            copyFile(Image.path(), T.outdir .. "/today-image-now.png")
            -- Tick a Top 3 item, then let KOReader set up its sleep screen.
            local store = Store.open("top3")
            local s = store:readSetting("state")
            for _i, it in ipairs(s.items) do
                if it.text ~= "" and not it.done then it.done = true break end
            end
            store:saveSetting("state", s)
            store:flush()
            local key = Store.open("today"):readSetting("key")
            require("ui/screensaver"):setup()
            T:check("sleeping redraws after a change", Store.open("today"):readSetting("key") ~= key)
        end,
        function()
            -- The evening page, as it would look at 19:00 today.
            local t = os.date("*t")
            t.hour, t.min = 19, 0
            local w, h = Image.size()
            local page = Image.page(os.time(t))
            T:check("evening looks at tomorrow", page.label:find("tomorrow", 1, true) == 1, page.label)
            local bb = Image.draw(page, w, h)
            bb:writePNG(T.outdir .. "/today-image-evening.png")
            bb:free()
            T.current:onChoose(1)
        end,
        function()
            T:check("off: the earlier sleep screen is back", not Image.enabled()
                and G_reader_settings:readSetting("screensaver_type") == before_type, G_reader_settings:readSetting("screensaver_type"))
            T:shot("today-off-again")
        end,
    }
end
