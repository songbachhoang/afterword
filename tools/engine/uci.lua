-- UCI front end for desktop testing: luajit uci.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../../plugins/afterword.koplugin/?.lua;" .. package.path
local E = require("afterword/games/chess/engine")
io.stdout:setvbuf("line")

local function words(s)
    local t = {}
    for w in s:gmatch("%S+") do t[#t + 1] = w end
    return t
end

for line in io.lines() do
    local w = words(line)
    local cmd = w[1]
    if cmd == "uci" then
        print("id name Afterword")
        print("id author Claude")
        print("option name Hash type spin default 16 min 1 max 512")
        print("uciok")
    elseif cmd == "isready" then
        print("readyok")
    elseif cmd == "ucinewgame" then
        E.new_game()
    elseif cmd == "setoption" then
        local name, value = line:match("name%s+(.-)%s+value%s+(%S+)")
        if name and name:lower() == "hash" then E.set_hash_mb(tonumber(value)) end
    elseif cmd == "position" then
        local i = 2
        if w[2] == "startpos" then
            E.set_fen(E.STARTPOS)
            i = 3
        elseif w[2] == "fen" then
            E.set_fen(table.concat(w, " ", 3, 8))
            i = 9
        end
        if w[i] == "moves" then
            for j = i + 1, #w do E.play(w[j]) end
        end
    elseif cmd == "go" then
        local opts = {}
        for j = 2, #w - 1 do
            local v = tonumber(w[j + 1])
            if v then opts[w[j]] = v end
        end
        opts.on_info = function(info)
            local score = info.mate and ("mate " .. info.mate) or ("cp " .. info.score)
            print(string.format("info depth %d score %s nodes %d nps %d time %d pv %s",
                info.depth, score, info.nodes, info.nps, info.time, table.concat(info.pv, " ")))
        end
        local move = E.think(opts)
        print("bestmove " .. (move or "0000"))
    elseif cmd == "quit" then
        break
    end
end
