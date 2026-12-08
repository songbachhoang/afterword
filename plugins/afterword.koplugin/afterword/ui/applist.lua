--[[--
The grouped list the launcher and the store share: section headings, then rows with an
inverted cursor row. Rows are { kind = "section", text } or
{ kind = "item", title, sub, right, button, dim }: `sub` is a smaller second line, `right`
dim text on the right, `button` a boxed word on the right that can be tapped on its own.
--]]

local Geom = require("ui/geometry")
local Kit = require("afterword/ui/kit")

local AppList = {}

function AppList.rowHeight(m, row)
    if row.kind == "section" then return m.small_h + 2 * m.pad end
    if row.sub then return math.max(m.tap, m.body_h + m.small_h + 3 * m.pad) end
    return m.tap
end

-- Numbers the item rows (row.index) and returns them in order, for the cursor.
function AppList.items(rows)
    local items = {}
    for _i, row in ipairs(rows) do
        if row.kind == "item" then
            table.insert(items, row)
            row.index = #items
        end
    end
    return items
end

-- Splits rows into pages of height h; returns the page holding item `cursor`, its number and
-- the page count. A heading never ends a page.
function AppList.page(m, rows, h, cursor)
    local pages, page, used = {}, {}, 0
    for i, row in ipairs(rows) do
        local rh = AppList.rowHeight(m, row)
        local need = rh
        if row.kind == "section" and rows[i + 1] then need = rh + AppList.rowHeight(m, rows[i + 1]) end
        if used + need > h and #page > 0 then
            table.insert(pages, page)
            page, used = {}, 0
        end
        table.insert(page, { row = row, h = rh })
        used = used + rh
    end
    if #page > 0 then table.insert(pages, page) end
    for pi, pg in ipairs(pages) do
        for _i, e in ipairs(pg) do
            if e.row.index == cursor then return pg, pi, #pages end
        end
    end
    return pages[1] or {}, 1, #pages
end

-- Paints one page; returns hit areas { row, rect, button_rect }.
function AppList.paint(bb, m, area, page, cursor)
    local hits = {}
    local y = area.y
    for _i, e in ipairs(page) do
        local row = e.row
        if row.kind == "section" then
            local ty = y + m.pad
            Kit.drawText(bb, area.x, ty, m.f_small, row.text, Kit.DIM)
            local tw = Kit.textWidth(m.f_small, row.text)
            bb:paintRect(area.x + tw + m.pad, ty + math.floor(m.small_h / 2), area.w - tw - m.pad, m.bw, Kit.LIGHT)
        else
            local on = row.index == cursor
            if on then bb:paintRect(area.x - m.pad, y, area.w + 2 * m.pad, e.h, Kit.BLACK) end
            local fg = on and Kit.WHITE or (row.dim and Kit.DIM or Kit.BLACK)
            local dim = on and Kit.WHITE or Kit.DIM
            -- Right side first, so the title knows how much room it has.
            local right_w, button_rect = 0, nil
            if row.button then
                local bw = Kit.textWidth(m.f_small, row.button) + 4 * m.pad
                local bh = m.small_h + 2 * m.pad
                local bx, by = area.x + area.w - bw, y + math.floor((e.h - bh) / 2)
                if on then
                    bb:paintRect(bx, by, bw, bh, Kit.WHITE)
                    Kit.drawText(bb, bx + 2 * m.pad, by + m.pad, m.f_small, row.button, Kit.BLACK)
                else
                    bb:paintBorder(bx, by, bw, bh, m.bw, Kit.BLACK)
                    Kit.drawText(bb, bx + 2 * m.pad, by + m.pad, m.f_small, row.button, Kit.BLACK)
                end
                -- The tap target is taller and wider than the box, for fingers.
                button_rect = Geom:new{ x = bx - 2 * m.pad, y = y, w = area.x + area.w + m.pad - (bx - 2 * m.pad), h = e.h }
                right_w = bw + 2 * m.pad
            elseif row.right and row.right ~= "" then
                local rw = Kit.textWidth(m.f_small, row.right)
                Kit.drawText(bb, area.x + area.w - rw, y + math.floor((e.h - m.small_h) / 2), m.f_small, row.right, dim)
                right_w = rw + 2 * m.pad
            end
            local text_w = area.w - right_w
            local title = (on and "> " or "  ") .. row.title
            if row.sub then
                local block = m.body_h + m.pad + m.small_h
                local ty = y + math.floor((e.h - block) / 2)
                Kit.drawText(bb, area.x, ty, m.f_body, title, fg, text_w)
                Kit.drawText(bb, area.x + Kit.textWidth(m.f_body, "> "), ty + m.body_h + m.pad, m.f_small, row.sub, dim,
                    text_w - Kit.textWidth(m.f_body, "> "))
            else
                Kit.drawText(bb, area.x, y + math.floor((e.h - m.body_h) / 2), m.f_body, title, fg, text_w)
            end
            table.insert(hits, {
                row = row,
                rect = Geom:new{ x = area.x - m.pad, y = y, w = area.w + 2 * m.pad, h = e.h },
                button_rect = button_rect,
            })
        end
        y = y + e.h
    end
    return hits
end

-- The hit under (x, y): returns the hit and whether the tap was on its button.
function AppList.hitAt(hits, x, y)
    local p = Geom:new{ x = x, y = y, w = 0, h = 0 }
    for _i, hit in ipairs(hits or {}) do
        if hit.rect:contains(p) then
            return hit, hit.button_rect ~= nil and hit.button_rect:contains(p)
        end
    end
end

return AppList
