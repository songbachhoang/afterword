--[[--
Development only: runs self-test suites in KOReader and saves screenshots. Starts when
KOReader runs with AFTERWORD_AUTOTEST=<folder>. AFTERWORD_AUTOTEST_SUITES picks the suites
(comma-separated names from afterword/dev/suites/); by default every suite in ALL runs.
--]]

local UIManager = require("ui/uimanager")
local Harness = require("afterword/dev/harness")

local M = {}

-- Every suite, in the order a full run uses. Add new apps' suites here.
M.ALL = { "hub", "planner", "chess", "sudoku", "xiangqi", "caro", "othello", "holdem", "headsup", "guess",
          "calendar", "top3", "today", "gallery" }

function M.run(outdir)
    require("afterword/store").deleteAll()
    -- Every app on the shelf, so each suite can open its app; the hub suite tests the store.
    local Shelf = require("afterword/shelf")
    local store, shelf = require("afterword/shop/shop").open()
    for _, a in ipairs(require("afterword/apps").apps) do Shelf.add(store, shelf, a.id) end
    Shelf.markSeen(store)
    local T = Harness.new(outdir)
    T.hub = require("afterword/hub"):new{}
    UIManager:show(T.hub)
    T.current = T.hub

    local names = {}
    local wanted = os.getenv("AFTERWORD_AUTOTEST_SUITES")
    if wanted and wanted ~= "" then
        for name in wanted:gmatch("[^,%s]+") do table.insert(names, name) end
    else
        names = M.ALL
    end

    local steps = {}
    for _, name in ipairs(names) do
        local ok, suite = pcall(require, "afterword/dev/suites/" .. name)
        if not ok then
            T:note("step 0 failed: cannot load suite " .. name .. ": " .. tostring(suite))
        else
            table.insert(steps, function() T:note("== suite " .. name) end)
            for _, s in ipairs(suite(T)) do table.insert(steps, s) end
            -- Back to the launcher between suites.
            table.insert(steps, function()
                if T.current and T.current ~= T.hub and T.current.onClose then T.current:onClose() end
                T.current = T.hub
            end)
        end
    end
    T:run(steps)
end

return M
