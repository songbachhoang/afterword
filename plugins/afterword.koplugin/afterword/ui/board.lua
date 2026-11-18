--[[--
Board kit: draws game boards and hit-tests taps on them.

Two kinds:
  "squares"  pieces sit in cells (chess, checkers, Othello)
  "points"   pieces sit on line intersections (Xiangqi, Go, Gomoku)

Coordinates are (c, r) from the bottom-left: c = column from the left, r = row from the
bottom, both starting at 0. `flipped` turns the board around for the other player.

Pieces are tables:
  { kind = "glyph", face = f, code = cp, fill = cp?, color = c? }  a font glyph; `fill` is
      painted white underneath first, so outline glyphs read as solid white on gray
  { kind = "disc", light = bool, text = "帥", face = f, hidden = bool? }  a round piece with
      a label: light = white disc with a thick black ring, dark = solid black, white text;
      hidden = face down (Jieqi, hidden-piece xiangqi)
  { kind = "stone", white = bool }  Go/caro stones
Marks: "selected", "target", "cursor", "check", "last" (points boards; squares use tint()).
--]]

local Geom = require("ui/geometry")
local RenderText = require("ui/rendertext")
local Kit = require("afterword/ui/kit")

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local Board = {}
Board.__index = Board

-- o: cols, rows, kind, checker (squares: alternate shading), drawGrid(board, bb) (points:
-- replaces the plain grid), decorate(board, bb) (points: extra lines and labels).
function Board.new(o)
    o = o or {}
    o.cols, o.rows = o.cols or 8, o.rows or 8
    o.kind = o.kind or "squares"
    o.flipped = o.flipped or false
    o.tints = {}
    return setmetatable(o, Board)
end

function Board:aspect()
    return self.cols / self.rows
end

-- Sizes the board to fit inside rect r, centred.
function Board:fit(r)
    local cell = floor(min(r.w / self.cols, r.h / self.rows))
    self.cell = cell
    self.w, self.h = cell * self.cols, cell * self.rows
    self.x0 = r.x + floor((r.w - self.w) / 2)
    self.y0 = r.y + floor((r.h - self.h) / 2)
    self.rect = Geom:new{ x = self.x0, y = self.y0, w = self.w, h = self.h }
    self.lw = max(1, floor(cell / 40))
end

function Board:view(c, r)
    if self.flipped then return self.cols - 1 - c, r end
    return c, self.rows - 1 - r
end

function Board:topLeft(c, r)
    local vc, vr = self:view(c, r)
    return self.x0 + vc * self.cell, self.y0 + vr * self.cell
end

function Board:center(c, r)
    local x, y = self:topLeft(c, r)
    local h = floor(self.cell / 2)
    return x + h, y + h
end

-- The (c, r) under a tap, or nil. On points boards each point owns the cell around it.
function Board:hit(px, py)
    if px < self.x0 or py < self.y0 or px >= self.x0 + self.w or py >= self.y0 + self.h then return nil end
    local vc, vr = floor((px - self.x0) / self.cell), floor((py - self.y0) / self.cell)
    if self.flipped then return self.cols - 1 - vc, vr end
    return vc, self.rows - 1 - vr
end

-- Squares boards: shade a cell (for example the last move).
function Board:tint(c, r)
    self.tints[c * 100 + r] = true
end

function Board:clearTints()
    self.tints = {}
end

---------------------------------------------------------------------------
-- Lines and labels (points boards)
---------------------------------------------------------------------------
function Board:line(bb, c1, r1, c2, r2, w)
    w = w or self.lw
    local x1, y1 = self:center(c1, r1)
    local x2, y2 = self:center(c2, r2)
    local half = floor(w / 2)
    if x1 == x2 then
        bb:paintRect(x1 - half, min(y1, y2) - half, w, abs(y2 - y1) + w, Kit.BLACK)
    elseif y1 == y2 then
        bb:paintRect(min(x1, x2) - half, y1 - half, abs(x2 - x1) + w, w, Kit.BLACK)
    else
        local n = max(abs(x2 - x1), abs(y2 - y1))
        for i = 0, n do
            bb:paintRect(floor(x1 + (x2 - x1) * i / n) - half, floor(y1 + (y2 - y1) * i / n) - half, w, w, Kit.BLACK)
        end
    end
end

function Board:grid(bb)
    for r = 0, self.rows - 1 do self:line(bb, 0, r, self.cols - 1, r) end
    for c = 0, self.cols - 1 do self:line(bb, c, 0, c, self.rows - 1) end
end

function Board:star(bb, c, r)
    local cx, cy = self:center(c, r)
    bb:paintCircle(cx, cy, max(2, floor(self.cell * 0.09)), Kit.BLACK)
end

-- Text centred halfway between two points (for example the river in Xiangqi).
function Board:label(bb, c1, r1, c2, r2, face, text, color)
    local x1, y1 = self:center(c1, r1)
    local x2, y2 = self:center(c2, r2)
    Kit.drawCentered(bb, floor((x1 + x2) / 2), floor((y1 + y2) / 2), face, text, color or Kit.DIM)
end

---------------------------------------------------------------------------
-- Painting
---------------------------------------------------------------------------
function Board:paintBase(bb)
    local cell = self.cell
    if self.kind == "squares" then
        for c = 0, self.cols - 1 do
            for r = 0, self.rows - 1 do
                local x, y = self:topLeft(c, r)
                local light = (c + r) % 2 == 1          -- a1 is a dark square
                local color = Kit.WHITE
                if self.checker and not light then color = Kit.MID end
                if self.tints[c * 100 + r] then
                    color = (self.checker and not light) and Kit.DARK or Kit.LIGHT
                end
                bb:paintRect(x, y, cell, cell, color)
            end
        end
        bb:paintBorder(self.x0, self.y0, self.w, self.h, self.lw, Kit.BLACK)
    else
        bb:paintRect(self.x0, self.y0, self.w, self.h, Kit.WHITE)
        if self.drawGrid then self:drawGrid(bb) else self:grid(bb) end
        if self.decorate then self:decorate(bb) end
    end
end

function Board:paintPiece(bb, c, r, p)
    local cell = self.cell
    local x, y = self:topLeft(c, r)
    local cx, cy = self:center(c, r)
    if p.kind == "glyph" then
        local main = RenderText:getGlyph(p.face, p.code)
        local fill = p.fill and RenderText:getGlyph(p.face, p.fill)
        local ref = (fill and fill.bb) and fill or main
        if not (ref and ref.bb) then return end
        local fw, fh = ref.bb:getWidth(), ref.bb:getHeight()
        -- One pen origin for both glyphs, so an outline sits exactly on its fill.
        local pen_x = x + floor((cell - fw) / 2) - ref.l
        local base = y + floor((cell - fh) / 2) + ref.t
        if fill and fill.bb then
            bb:colorblitFrom(fill.bb, pen_x + fill.l, base - fill.t, 0, 0, fw, fh, Kit.WHITE)
        end
        bb:colorblitFrom(main.bb, pen_x + main.l, base - main.t, 0, 0,
            main.bb:getWidth(), main.bb:getHeight(), p.color or Kit.BLACK)
    elseif p.kind == "disc" then
        local rad = floor(cell * (p.size or 0.44))
        if p.hidden then
            bb:paintCircle(cx, cy, rad, Kit.DARK)
            bb:paintCircle(cx, cy, rad, Kit.BLACK, max(2, floor(cell * 0.05)))
            bb:paintCircle(cx, cy, floor(rad * 0.55), Kit.MID, max(1, floor(cell * 0.03)))
        elseif p.light then
            bb:paintCircle(cx, cy, rad, Kit.WHITE)
            bb:paintCircle(cx, cy, rad, Kit.BLACK, max(2, floor(cell * 0.07)))
        else
            bb:paintCircle(cx, cy, rad, Kit.BLACK)
        end
        if p.text and not p.hidden then
            Kit.drawCentered(bb, cx, cy, p.face, p.text, p.light and Kit.BLACK or Kit.WHITE)
        end
    elseif p.kind == "stone" then
        local rad = floor(cell * 0.46)
        if p.white then
            bb:paintCircle(cx, cy, rad, Kit.WHITE)
            bb:paintCircle(cx, cy, rad, Kit.BLACK, max(1, floor(cell * 0.05)))
        else
            bb:paintCircle(cx, cy, rad, Kit.BLACK)
        end
    end
end

function Board:mark(bb, c, r, kind, occupied)
    local cell = self.cell
    local x, y = self:topLeft(c, r)
    local cx, cy = self:center(c, r)
    local thick = max(3, floor(cell * 0.06))
    local function frame()
        if self.kind == "squares" then
            bb:paintBorder(x, y, cell, cell, thick, Kit.BLACK)
        else
            bb:paintCircle(cx, cy, floor(cell * 0.5), Kit.BLACK, thick)
        end
    end
    if kind == "selected" then
        frame()
    elseif kind == "target" or kind == "cursor" then
        if occupied then
            bb:paintCircle(cx, cy, floor(cell * 0.49), Kit.BLACK, max(2, floor(cell * 0.05)))
        else
            bb:paintCircle(cx, cy, floor(cell * ((kind == "cursor") and 0.2 or 0.13)), Kit.BLACK)
        end
        if kind == "cursor" then frame() end
    elseif kind == "check" then
        bb:paintCircle(cx, cy, floor(cell * 0.48), Kit.BLACK, max(2, floor(cell * 0.07)))
    elseif kind == "last" then
        -- Four corner brackets around the point.
        local s, len, w = floor(cell * 0.48), floor(cell * 0.16), max(2, floor(cell * 0.035))
        for _, sx in ipairs({ -1, 1 }) do
            for _, sy in ipairs({ -1, 1 }) do
                local ex, ey = cx + sx * s, cy + sy * s
                bb:paintRect(min(ex, ex - sx * len), ey - floor(w / 2), len, w, Kit.BLACK)
                bb:paintRect(ex - floor(w / 2), min(ey, ey - sy * len), w, len, Kit.BLACK)
            end
        end
    end
end

-- Squares boards: small labels in the edge cells. file_label(c) and rank_label(r) give text.
function Board:paintCoords(bb, face, file_label, rank_label)
    local cell = self.cell
    local h = Kit.lineHeight(face)
    for c = 0, self.cols - 1 do
        local x, y = self:topLeft(c, self.flipped and self.rows - 1 or 0)
        local text = file_label(c)
        Kit.drawText(bb, x + cell - Kit.textWidth(face, text) - floor(cell * 0.05), y + cell - h - floor(cell * 0.02),
            face, text, Kit.DIM)
    end
    for r = 0, self.rows - 1 do
        local x, y = self:topLeft(self.flipped and self.cols - 1 or 0, r)
        Kit.drawText(bb, x + floor(cell * 0.05), y + floor(cell * 0.03), face, rank_label(r), Kit.DIM)
    end
end

return Board
