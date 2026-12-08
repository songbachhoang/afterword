--[[--
Saved state for every Afterword app, one file per app in KOReader's settings folder:
settings/afterword/<app>.lua. Deleting that folder removes everything Afterword stored.
--]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")

local Store = {}

local function dir()
    return DataStorage:getSettingsDir() .. "/afterword"
end

function Store.dir()
    return dir()
end

-- One settings object per app for the whole session, so two parts of Afterword (a screen and a
-- background sync) never hold separate copies and overwrite each other's changes.
local open_stores = {}

-- Afterword was called Carta until v1.0.0: its saves in settings/carta/ move over once.
local function moveOldSaves(d)
    local old = DataStorage:getSettingsDir() .. "/carta"
    if lfs.attributes(d, "mode") == nil and lfs.attributes(old, "mode") == "directory" then
        os.rename(old, d)
    end
end

function Store.open(app_id)
    if open_stores[app_id] then return open_stores[app_id] end
    local d = dir()
    moveOldSaves(d)
    if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
    local path = d .. "/" .. app_id .. ".lua"
    -- The first chess version saved to settings/carta.lua; move a game saved there.
    if app_id == "chess" and lfs.attributes(path, "mode") == nil then
        local old = DataStorage:getSettingsDir() .. "/carta.lua"
        if lfs.attributes(old, "mode") == "file" then os.rename(old, path) end
    end
    open_stores[app_id] = LuaSettings:open(path)
    return open_stores[app_id]
end

-- The file names in the saves folder (none if it doesn't exist yet).
function Store.names()
    local names, d = {}, dir()
    if lfs.attributes(d, "mode") ~= "directory" then return names end
    for name in lfs.dir(d) do
        if name ~= "." and name ~= ".." then table.insert(names, name) end
    end
    return names
end

function Store.deleteAll()
    open_stores = {}
    local d = dir()
    if lfs.attributes(d, "mode") ~= "directory" then return end
    for name in lfs.dir(d) do
        if name ~= "." and name ~= ".." then os.remove(d .. "/" .. name) end
    end
    lfs.rmdir(d)
end

return Store
