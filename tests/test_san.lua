-- Notation check: UCI moves to standard algebraic notation, including the tricky cases.
-- Usage: luajit tests/test_san.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local E = require("afterword/games/chess/engine")

local KIWIPETE = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
local cases = {
    { E.STARTPOS, "g1f3", "Nf3" },
    { E.STARTPOS, "e2e4", "e4" },
    { KIWIPETE, "e1g1", "O-O" },
    { KIWIPETE, "e1c1", "O-O-O" },
    { KIWIPETE, "d5e6", "dxe6" },
    { KIWIPETE, "e5f7", "Nxf7" },
    { "7k/8/8/8/8/8/8/R5RK w - - 0 1", "a1b1", "Rab1" },             -- file disambiguation
    { "7k/8/8/8/8/8/R7/R6K w - - 0 1", "a1b1", "Rb1" },              -- a2 rook can't reach b1
    { "7k/8/8/8/8/8/R7/R6K w - - 0 1", "a2a3", "Ra3" },              -- a1 rook is blocked
    { "7k/8/8/8/R7/8/8/R5K1 w - - 0 1", "a1a2", "R1a2" },            -- rank disambiguation
    { "6k1/5ppp/8/8/8/8/8/3R2K1 w - - 0 1", "d1d8", "Rd8#" },
    { "k7/7P/8/8/8/8/8/K7 w - - 0 1", "h7h8q", "h8=Q+" },
    { "rnbqkbnr/ppp1p1pp/8/3pPp2/8/8/PPPP1PPP/RNBQKBNR w KQkq f6 0 3", "e5f6", "exf6" },  -- en passant
}

local failed = 0
for _, c in ipairs(cases) do
    E.set_fen(c[1])
    local got = E.to_san(c[2])
    local ok = got == c[3]
    if not ok then failed = failed + 1 end
    print(string.format("%-6s -> %-7s %s", c[2], got, ok and "ok" or ("FAIL, want " .. c[3])))
end
print(failed == 0 and "san: ok" or ("san: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
