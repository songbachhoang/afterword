--[[--
The "Today" sleep screen: draws the page from afterword/day/today.lua into a PNG and points
KOReader's "custom image" sleep screen at it. The image is drawn again just before the Kobo
sleeps, and only when something on it changed.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local _ = require("gettext")
local Kit = require("afterword/ui/kit")
local Sources = require("afterword/day/sources")
local Store = require("afterword/store")
local Today = require("afterword/day/today")
local Top3 = require("afterword/day/top3")
local lfs = require("libs/libkoreader-lfs")
local Screen = Device.screen

Today.tr = _

local floor, max, min = math.floor, math.max, math.min

local Image = {}

local BOLD = "noto/NotoSans-Bold.ttf"
local REGULAR = "noto/NotoSans-Regular.ttf"

function Image.path()
    return Store.dir() .. "/today.png"
end

function Image.page(now)
    now = now or os.time()
    local t = os.date("*t", now)
    local today = Top3.localDay(now)
    return Today.build{
        day = today,
        hour = t.hour,
        clock_wrong = t.year < 2025,
        reading = Sources.reading(now),
        top3 = Sources.top3(today),
        today = Sources.events(0),
        tomorrow = Sources.events(1),
    }
end

-- Portrait size of the screen, whatever the current rotation.
function Image.size()
    local w, h = Screen:getWidth(), Screen:getHeight()
    return min(w, h), max(w, h)
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function wrap(face, text, w, max_lines)
    local lines = Kit.wrap(face, text, w)
    if #lines > max_lines then
        lines = { unpack(lines, 1, max_lines) }
        -- Drop words until the line and its "…" fit.
        local last = lines[max_lines]
        while Kit.textWidth(face, last .. "…") > w and last:find(" ") do
            last = last:gsub("%s+%S+$", "")
        end
        lines[max_lines] = last .. "…"
    end
    return lines
end

function Image.draw(page, w, h)
    local bb = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
    bb:fill(Kit.WHITE)
    local margin = floor(w * 0.07)
    local x, cw = margin, w - 2 * margin
    local f_label = Kit.face(Kit.MONO, w * 0.032)
    local f_date = Kit.face(BOLD, w * 0.1)
    local f_title = Kit.face(Kit.MONO, w * 0.029)
    local f_row = Kit.face(REGULAR, w * 0.043)
    local f_sub = Kit.face(Kit.MONO, w * 0.028)
    local f_time = Kit.face(Kit.MONO, w * 0.038)
    local lh_row, lh_sub = Kit.lineHeight(f_row), Kit.lineHeight(f_sub)
    local rule = max(2, floor(w / 400))
    local gap = floor(w * 0.03)
    local bottom = h - margin - Kit.lineHeight(f_sub) - gap

    local y = margin
    Kit.drawText(bb, x, y, f_label, page.label, Kit.DIM, cw)
    y = y + Kit.lineHeight(f_label)
    if page.date ~= "" then
        Kit.drawText(bb, x, y, f_date, page.date, Kit.BLACK, cw)
        y = y + Kit.lineHeight(f_date)
    end
    y = y + floor(gap / 2)
    bb:paintRect(x, y, cw, rule * 2, Kit.BLACK)
    y = y + gap

    if page.empty then
        for _i, line in ipairs(wrap(f_row, page.empty, cw, 4)) do
            Kit.drawText(bb, x, y, f_row, line, Kit.DIM, cw)
            y = y + lh_row
        end
    end

    local time_w = Kit.textWidth(f_time, "until wed ")
    local box = floor(lh_row * 0.62)
    for si, section in ipairs(page.sections) do
        if y + Kit.lineHeight(f_title) + lh_row > bottom then break end
        if si > 1 then
            bb:paintRect(x, y, cw, rule, Kit.LIGHT)
            y = y + gap
        end
        Kit.drawText(bb, x, y, f_title, section.title, Kit.DIM, cw)
        y = y + Kit.lineHeight(f_title) + floor(gap / 3)
        for j, r in ipairs(section.rows) do
            local tx, tw = x, cw
            if r.time then tx, tw = x + time_w, cw - time_w end
            if r.box then tx, tw = x + box + floor(box * 0.8), cw - box - floor(box * 0.8) end
            local lines = wrap(f_row, r.text, tw, 2)
            local need = #lines * lh_row + (r.sub and lh_sub or 0)
            if y + need > bottom then
                -- Out of room: say how many rows didn't fit rather than dropping them silently.
                if y + lh_sub <= bottom + gap then
                    Kit.drawText(bb, x, y, f_sub, "+ " .. (#section.rows - j + 1) .. " " .. _("more"), Kit.DIM, cw)
                    y = y + lh_sub
                end
                break
            end
            if r.time then
                Kit.drawText(bb, x, y + floor((lh_row - Kit.lineHeight(f_time)) / 2), f_time, r.time, Kit.BLACK, time_w)
            end
            if r.box then
                local by = y + floor((lh_row - box) / 2)
                if r.box == "done" then
                    bb:paintRect(x, by, box, box, Kit.BLACK)
                    Kit.drawCentered(bb, x + floor(box / 2), by + floor(box / 2), f_sub, "✓", Kit.WHITE)
                else
                    bb:paintBorder(x, by, box, box, rule, Kit.BLACK)
                end
            end
            for _k, line in ipairs(lines) do
                Kit.drawText(bb, tx, y, f_row, line, (r.box == "done") and Kit.DIM or Kit.BLACK, tw)
                y = y + lh_row
            end
            if r.sub then
                Kit.drawText(bb, tx, y, f_sub, r.sub, Kit.DIM, tw)
                y = y + lh_sub
            end
            y = y + floor(gap / 4)
        end
        y = y + floor(gap / 2)
    end

    local brand = "afterword"
    Kit.drawText(bb, w - margin - Kit.textWidth(f_sub, brand), h - margin - lh_sub, f_sub, brand, Kit.DIM)
    return bb
end

---------------------------------------------------------------------------
-- Writing, and the sleep-screen setting
---------------------------------------------------------------------------
-- Draws the image when the page changed (or when forced). Returns true when it drew.
function Image.write(force)
    local store = Store.open("today")
    local page = Image.page()
    local path = Image.path()
    if not force and store:readSetting("key") == page.key and lfs.attributes(path, "mode") == "file" then
        return false
    end
    local w, h = Image.size()
    local bb = Image.draw(page, w, h)
    bb:writePNG(path)
    bb:free()
    store:saveSetting("key", page.key)
    store:flush()
    return true
end

function Image.enabled()
    return G_reader_settings:readSetting("screensaver_type") == "document_cover"
        and G_reader_settings:readSetting("screensaver_document_cover") == Image.path()
end

-- Turns the Today sleep screen on, remembering the sleep screen it replaces.
function Image.enable()
    local store = Store.open("today")
    if not Image.enabled() then
        store:saveSetting("previous", {
            type = G_reader_settings:readSetting("screensaver_type"),
            cover = G_reader_settings:readSetting("screensaver_document_cover"),
        })
        store:flush()
    end
    Image.write(true)
    G_reader_settings:saveSetting("screensaver_type", "document_cover")
    G_reader_settings:saveSetting("screensaver_document_cover", Image.path())
    G_reader_settings:flush()
end

-- Puts back the sleep screen that was set before.
function Image.disable()
    local prev = Store.open("today"):readSetting("previous") or {}
    G_reader_settings:saveSetting("screensaver_type", prev.type or "disable")
    if prev.cover then
        G_reader_settings:saveSetting("screensaver_document_cover", prev.cover)
    else
        G_reader_settings:delSetting("screensaver_document_cover")
    end
    G_reader_settings:flush()
end

-- Called just before KOReader shows the sleep screen.
function Image.beforeSleep()
    if Image.enabled() then Image.write(false) end
end

return Image
