-- Self-test: the board kit drawing the planned boards (afterword/dev/gallery.lua).
local UIManager = require("ui/uimanager")

return function(T)
    local steps = {}
    for _, demo in ipairs({ "xiangqi", "go", "ganh", "caro" }) do
        table.insert(steps, function()
            T.current = require("afterword/dev/gallery"):new{ demo = demo }
            UIManager:show(T.current)
        end)
        table.insert(steps, function() T:shot("gallery-" .. demo) end)
        table.insert(steps, function() T.current:onClose(); T.current = T.hub end)
    end
    return steps
end
