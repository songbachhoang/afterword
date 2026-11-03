-- Development only: draws the boards planned for week 1 with sample positions, to check the
-- board kit before each game is built. Opened by the self-test.
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Board = require("afterword/ui/board")
local Kit = require("afterword/ui/kit")

local Gallery = BaseScreen:extend{ name = "afterword_gallery", app_title = "afterword · gallery" }

-- Xiangqi: river and palaces. Red uses the light discs, black the dark ones.
local XQ_RED = { R = "俥", H = "傌", E = "相", A = "仕", K = "帥", C = "炮", P = "兵" }
local XQ_VI = { R = "X", H = "M", E = "T", A = "S", K = "Tg", C = "P", P = "B" }
local XQ_START = {
    { "R", 0, 0 }, { "H", 1, 0 }, { "E", 2, 0 }, { "A", 3, 0 }, { "K", 4, 0 }, { "A", 5, 0 }, { "E", 6, 0 },
    { "H", 7, 0 }, { "R", 8, 0 }, { "C", 1, 2 }, { "C", 7, 2 },
    { "P", 0, 3 }, { "P", 2, 3 }, { "P", 4, 3 }, { "P", 6, 3 }, { "P", 8, 3 },
}

local DEMOS = {
    xiangqi = {
        title = "cờ tướng · 9×10", cols = 9, rows = 10,
        grid = function(b, bb)
            for r = 0, 9 do b:line(bb, 0, r, 8, r) end
            b:line(bb, 0, 0, 0, 9)
            b:line(bb, 8, 0, 8, 9)
            for c = 1, 7 do b:line(bb, c, 0, c, 4); b:line(bb, c, 5, c, 9) end
        end,
        decorate = function(b, bb, self)
            b:line(bb, 3, 0, 5, 2); b:line(bb, 5, 0, 3, 2)
            b:line(bb, 3, 7, 5, 9); b:line(bb, 5, 7, 3, 9)
            b:label(bb, 1, 4, 3, 5, self.f_label, "楚 河")
            b:label(bb, 5, 4, 7, 5, self.f_label, "漢 界")
        end,
        pieces = function(self, b, bb)
            for _i, p in ipairs(XQ_START) do
                local k, c, r = p[1], p[2], p[3]
                -- Red with Chinese characters, black with Vietnamese letters, to show both label sets.
                b:paintPiece(bb, c, r, { kind = "disc", light = true, text = XQ_RED[k], face = self.f_cjk })
                b:paintPiece(bb, 8 - c, 9 - r, { kind = "disc", light = false, text = XQ_VI[k], face = self.f_letter })
            end
            b:mark(bb, 4, 2, "target", false)
            b:mark(bb, 1, 2, "selected")
            b:mark(bb, 7, 7, "last")
        end,
    },
    go = {
        title = "cờ vây · 9×9", cols = 9, rows = 9,
        decorate = function(b, bb)
            for _i, s in ipairs({ { 2, 2 }, { 6, 2 }, { 4, 4 }, { 2, 6 }, { 6, 6 } }) do b:star(bb, s[1], s[2]) end
        end,
        pieces = function(_, b, bb)
            local stones = { { 2, 2, false }, { 6, 6, true }, { 3, 6, false }, { 6, 2, true }, { 4, 4, false }, { 5, 4, true } }
            for _i, s in ipairs(stones) do b:paintPiece(bb, s[1], s[2], { kind = "stone", white = s[3] }) end
            b:mark(bb, 5, 4, "last")
            b:mark(bb, 4, 5, "cursor", false)
        end,
    },
    ganh = {
        title = "cờ gánh · 5×5", cols = 5, rows = 5,
        decorate = function(b, bb)
            b:line(bb, 0, 0, 4, 4); b:line(bb, 4, 0, 0, 4)
            b:line(bb, 0, 2, 2, 4); b:line(bb, 2, 4, 4, 2); b:line(bb, 4, 2, 2, 0); b:line(bb, 2, 0, 0, 2)
        end,
        pieces = function(_, b, bb)
            -- Starting layout: each side's 8 pieces around its edge.
            local light = { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 4, 0 }, { 0, 1 }, { 4, 1 }, { 4, 2 } }
            for _i, p in ipairs(light) do
                b:paintPiece(bb, p[1], p[2], { kind = "stone", white = true })
                b:paintPiece(bb, 4 - p[1], 4 - p[2], { kind = "stone", white = false })
            end
        end,
    },
    caro = {
        title = "cờ caro · 15×15", cols = 15, rows = 15,
        pieces = function(_, b, bb)
            local stones = { { 7, 7, false }, { 8, 8, true }, { 8, 7, false }, { 6, 7, true }, { 9, 6, false }, { 7, 8, true } }
            for _i, s in ipairs(stones) do b:paintPiece(bb, s[1], s[2], { kind = "stone", white = s[3] }) end
            b:mark(bb, 7, 8, "last")
        end,
    },
}

function Gallery:setup()
    local d = DEMOS[self.demo or "xiangqi"]
    self.d = d
    self.main_aspect = d.cols / d.rows
    self:layout()
    self.board = Board.new{ cols = d.cols, rows = d.rows, kind = "points" }
    if d.grid then self.board.drawGrid = d.grid end
    self.board:fit(self.main)
    local cell = self.board.cell
    self.f_cjk = Kit.face(Kit.CJK, cell * 0.5)
    self.f_letter = Kit.face(Kit.MONO, cell * 0.42)
    self.f_label = Kit.face(Kit.CJK, cell * 0.4)
end

function Gallery:mainTitle() return self.d.title end
function Gallery:promptText() return _("board kit preview") end
function Gallery:idleTitle() return _("notes") end
function Gallery:hint() return "DEV", { { id = "close", text = _("close") } } end
function Gallery:onHint() self:onClose() end

function Gallery:paintMain(bb)
    local b = self.board
    local d = self.d
    b:paintBase(bb)
    if d.decorate then d.decorate(b, bb, self) end
    d.pieces(self, b, bb)
end

function Gallery:paintIdle(bb, rect)
    local text = string.format("%d×%d points · cell %d px (%.1f mm)", self.d.cols, self.d.rows,
        self.board.cell, self.board.cell * 25.4 / self.m.dpi)
    Kit.paintFlow(bb, self.m, rect, { { text = text } })
end

return Gallery
