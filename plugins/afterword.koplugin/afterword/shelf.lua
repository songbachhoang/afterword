--[[--
Your shelf: the apps you picked in the store, which the launcher shows. Every app ships in
the plugin, so "get" only puts it on the shelf; taking one off keeps its saved data.

Works on any store with readSetting / saveSetting / flush (LuaSettings, or a table in tests).
Saved as shelf = { <app id> = true }. Before the store existed every app was in the
launcher, so someone with saved data from an app starts with every app on the shelf.
--]]

local Shelf = {}

-- apps: the list from afterword/apps.lua; had_saves: true when Afterword already holds saved
-- data from before the store (see Shelf.hadSaves).
function Shelf.load(store, apps, had_saves)
    local shelf = store:readSetting("shelf")
    if type(shelf) == "table" then return shelf end
    shelf = {}
    if had_saves then
        for _i, app in ipairs(apps) do shelf[app.id] = true end
    end
    -- Saved straight away, so every screen that loads the shelf shares this one table.
    store:saveSetting("shelf", shelf)
    store:flush()
    return shelf
end

-- True the first time Afterword opens: nothing on the shelf and the store never shown.
function Shelf.firstRun(store, shelf)
    return next(shelf) == nil and not store:readSetting("store_seen")
end

function Shelf.markSeen(store)
    store:saveSetting("store_seen", true)
    store:flush()
end

function Shelf.has(shelf, id)
    return shelf[id] == true
end

function Shelf.add(store, shelf, id)
    shelf[id] = true
    store:saveSetting("shelf", shelf)
    store:flush()
end

function Shelf.remove(store, shelf, id)
    shelf[id] = nil
    store:saveSetting("shelf", shelf)
    store:flush()
end

function Shelf.count(shelf, apps)
    local n = 0
    for _i, app in ipairs(apps) do if shelf[app.id] then n = n + 1 end end
    return n
end

-- Apps on the shelf, in launcher order.
function Shelf.apps(shelf, apps)
    local out = {}
    for _i, app in ipairs(apps) do if shelf[app.id] then table.insert(out, app) end end
    return out
end

-- Whether a folder of saves holds anything from an app (anything but the store's own file).
-- names: the file names in settings/afterword/.
function Shelf.hadSaves(names)
    for _i, name in ipairs(names or {}) do
        if name:match("%.lua$") and name ~= "shop.lua" then return true end
    end
    return false
end

return Shelf
