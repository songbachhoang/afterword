--[[--
The store's saved state: which apps are on your shelf (afterword/shelf.lua), kept in
settings/afterword/shop.lua.
--]]

local Apps = require("afterword/apps")
local Shelf = require("afterword/shelf")
local Store = require("afterword/store")

local Shop = {}

-- Returns the store's settings and the shelf.
function Shop.open()
    local had_saves = Shelf.hadSaves(Store.names())
    local store = Store.open("shop")
    return store, Shelf.load(store, Apps.apps, had_saves)
end

function Shop.app(id)
    for _i, app in ipairs(Apps.apps) do
        if app.id == id then return app end
    end
end

function Shop.sectionTitle(id)
    for _i, sec in ipairs(Apps.sections) do
        if sec.id == id then return sec.title end
    end
end

-- The app's screenshot shipped with the plugin, or nil.
function Shop.shotPath(id)
    local here = debug.getinfo(1, "S").source:match("^@(.*)/shop/shop%.lua$")
    if not here then return nil end
    local path = here .. "/shots/" .. id .. ".png"
    local fh = io.open(path, "rb")
    if not fh then return nil end
    fh:close()
    return path
end

return Shop
