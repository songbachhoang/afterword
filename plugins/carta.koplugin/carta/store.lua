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

function Store.open(app_id)
    local d = dir()
    if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
    local path = d .. "/" .. app_id .. ".lua"
    -- Chess used to save to settings/carta.lua; move a game saved there.
    if app_id == "chess" and lfs.attributes(path, "mode") == nil then
        local old = DataStorage:getSettingsDir() .. "/carta.lua"
        if lfs.attributes(old, "mode") == "file" then os.rename(old, path) end
    end
    return LuaSettings:open(path)
end

function Store.deleteAll()
    local d = dir()
    if lfs.attributes(d, "mode") ~= "directory" then return end
    for name in lfs.dir(d) do
        if name ~= "." and name ~= ".." then os.remove(d .. "/" .. name) end
    end
    lfs.rmdir(d)
end

return Store
