--[[--
Saved state for every Carta app, one file per app in KOReader's settings folder:
settings/carta/<app>.lua. Deleting that folder removes everything Carta stored.
--]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")

local Store = {}

local function dir()
    return DataStorage:getSettingsDir() .. "/carta"
end

function Store.dir()
    return dir()
end

-- One settings object per app for the whole session, so two parts of Carta (a screen and a
-- background sync) never hold separate copies and overwrite each other's changes.
local open_stores = {}

function Store.open(app_id)
    if open_stores[app_id] then return open_stores[app_id] end
    local d = dir()
    if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
    local path = d .. "/" .. app_id .. ".lua"
    -- Chess used to save to settings/carta.lua; move a game saved there.
    if app_id == "chess" and lfs.attributes(path, "mode") == nil then
        local old = DataStorage:getSettingsDir() .. "/carta.lua"
        if lfs.attributes(old, "mode") == "file" then os.rename(old, path) end
    end
    open_stores[app_id] = LuaSettings:open(path)
    return open_stores[app_id]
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
