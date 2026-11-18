--[[--
Dates and time zones without a time-zone database.

KOReader on a Kobo has no zoneinfo files, so the zones a family calendar is likely to use are
listed here with their standard offset and daylight-saving rule. Times are plain numbers:
  day      days since 1970-01-01 (a calendar date, no zone)
  utc      seconds since 1970-01-01 00:00 UTC (an instant)
  civil    seconds since 1970-01-01 00:00 in some zone's wall-clock time
--]]

local floor = math.floor

local Tz = {}

---------------------------------------------------------------------------
-- Calendar arithmetic (proleptic Gregorian; Howard Hinnant's algorithms)
---------------------------------------------------------------------------
function Tz.dayOf(y, m, d)
    y = (m <= 2) and (y - 1) or y
    local era = floor(y / 400)
    local yoe = y - era * 400
    local doy = floor((153 * (m + ((m > 2) and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

function Tz.ymd(day)
    local z = day + 719468
    local era = floor(z / 146097)
    local doe = z - era * 146097
    local yoe = floor((doe - floor(doe / 1460) + floor(doe / 36524) - floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + floor(yoe / 4) - floor(yoe / 100))
    local mp = floor((5 * doy + 2) / 153)
    local d = doy - floor((153 * mp + 2) / 5) + 1
    local m = mp + ((mp < 10) and 3 or -9)
    local y = yoe + era * 400 + ((m <= 2) and 1 or 0)
    return y, m, d
end

-- 0 = Sunday ... 6 = Saturday.
function Tz.weekday(day)
    return (day + 4) % 7
end

function Tz.isLeap(y)
    return (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0
end

function Tz.monthLength(y, m)
    if m == 2 then return Tz.isLeap(y) and 29 or 28 end
    return ({ 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 })[m]
end

-- The n-th weekday `wd` of a month (n = 1..5, or -1 for the last); nil when it doesn't exist.
function Tz.nthWeekday(y, m, wd, n)
    local len = Tz.monthLength(y, m)
    if n > 0 then
        local first = Tz.dayOf(y, m, 1)
        local d = 1 + (wd - Tz.weekday(first)) % 7 + (n - 1) * 7
        return (d <= len) and Tz.dayOf(y, m, d) or nil
    end
    local last = Tz.dayOf(y, m, len)
    local d = len - (Tz.weekday(last) - wd) % 7 + (n + 1) * 7
    return (d >= 1) and Tz.dayOf(y, m, d) or nil
end

function Tz.civil(y, m, d, hh, mm, ss)
    return Tz.dayOf(y, m, d) * 86400 + (hh or 0) * 3600 + (mm or 0) * 60 + (ss or 0)
end

---------------------------------------------------------------------------
-- Zones
---------------------------------------------------------------------------
-- Daylight-saving rules: when it starts and ends in a year, as UTC instants, given the
-- zone's standard offset in seconds. All move clocks forward one hour.
local RULES = {
    -- North America: 2nd Sunday of March 02:00 local → 1st Sunday of November 02:00 local.
    na = function(y, std)
        return Tz.nthWeekday(y, 3, 0, 2) * 86400 + 7200 - std,
               Tz.nthWeekday(y, 11, 0, 1) * 86400 + 7200 - std - 3600
    end,
    -- European Union and UK: last Sunday of March → last Sunday of October, 01:00 UTC.
    eu = function(y)
        return Tz.nthWeekday(y, 3, 0, -1) * 86400 + 3600, Tz.nthWeekday(y, 10, 0, -1) * 86400 + 3600
    end,
    -- South-east Australia: 1st Sunday of October 02:00 → 1st Sunday of April 03:00 (daylight).
    au = function(y, std)
        return Tz.nthWeekday(y, 10, 0, 1) * 86400 + 7200 - std,
               Tz.nthWeekday(y, 4, 0, 1) * 86400 + 10800 - std - 3600
    end,
    -- New Zealand: last Sunday of September 02:00 → 1st Sunday of April 03:00 (daylight).
    nz = function(y, std)
        return Tz.nthWeekday(y, 9, 0, -1) * 86400 + 7200 - std,
               Tz.nthWeekday(y, 4, 0, 1) * 86400 + 10800 - std - 3600
    end,
}

-- name = { standard offset in minutes, rule or nil }
local ZONES = {}
local function add(minutes, rule, names)
    for name in names:gmatch("%S+") do ZONES[name] = { minutes * 60, rule } end
end
add(0, nil, "UTC Etc/UTC GMT Etc/GMT Africa/Abidjan Atlantic/Reykjavik")
add(0, "eu", "Europe/London Europe/Dublin Europe/Lisbon")
add(60, "eu", "Europe/Paris Europe/Berlin Europe/Madrid Europe/Rome Europe/Amsterdam Europe/Brussels "
    .. "Europe/Vienna Europe/Stockholm Europe/Oslo Europe/Copenhagen Europe/Warsaw Europe/Prague Europe/Zurich "
    .. "Europe/Budapest")
add(120, "eu", "Europe/Athens Europe/Helsinki Europe/Kyiv Europe/Kiev Europe/Bucharest Europe/Sofia")
add(180, nil, "Europe/Moscow Europe/Istanbul")
add(-210, "na", "America/St_Johns")
add(-240, "na", "America/Halifax")
add(-300, "na", "America/Toronto America/New_York America/Detroit America/Montreal")
add(-360, "na", "America/Winnipeg America/Chicago")
add(-360, nil, "America/Regina America/Mexico_City")
add(-420, "na", "America/Edmonton America/Denver")
add(-420, nil, "America/Phoenix")
add(-480, "na", "America/Vancouver America/Los_Angeles")
add(-540, "na", "America/Anchorage")
add(-600, nil, "Pacific/Honolulu")
add(240, nil, "Asia/Dubai")
add(330, nil, "Asia/Kolkata Asia/Calcutta")
add(420, nil, "Asia/Ho_Chi_Minh Asia/Saigon Asia/Bangkok Asia/Jakarta")
add(480, nil, "Asia/Singapore Asia/Kuala_Lumpur Asia/Shanghai Asia/Hong_Kong Asia/Manila Asia/Taipei "
    .. "Australia/Perth")
add(540, nil, "Asia/Tokyo Asia/Seoul")
add(570, "au", "Australia/Adelaide")
add(570, nil, "Australia/Darwin")
add(600, "au", "Australia/Sydney Australia/Melbourne Australia/Hobart Australia/Canberra")
add(600, nil, "Australia/Brisbane")
add(720, "nz", "Pacific/Auckland")

-- The zone for a name, or for a fixed offset written "+07:00", "UTC+7" or "-0330".
-- Returns nil for names this table doesn't know.
function Tz.zone(name)
    if not name or name == "" then return nil end
    name = name:gsub('^"(.*)"$', "%1")
    local z = ZONES[name]
    if z then return { std = z[1], rule = z[2], name = name } end
    local sign, h, m = name:match("^[UTCGM]*([+-])(%d%d?):?(%d?%d?)$")
    if sign then
        local secs = (tonumber(h) * 60 + (tonumber(m) or 0)) * 60
        return { std = (sign == "-") and -secs or secs, name = name }
    end
    return nil
end

function Tz.known(name)
    return Tz.zone(name) ~= nil
end

local function inDst(zone, utc)
    local rule = zone.rule and RULES[zone.rule]
    if not rule then return false end
    local y = Tz.ymd(floor((utc + zone.std) / 86400))
    local start, stop = rule(y, zone.std)
    if start < stop then return utc >= start and utc < stop end
    return utc >= start or utc < stop       -- southern hemisphere: summer spans new year
end

-- Offset from UTC, in seconds, at an instant.
function Tz.offset(zone, utc)
    if not zone then return 0 end
    return zone.std + (inDst(zone, utc) and 3600 or 0)
end

function Tz.toCivil(zone, utc)
    return utc + Tz.offset(zone, utc)
end

-- Wall-clock time in a zone → instant. In the spring-forward gap the standard offset is used;
-- in the autumn overlap, the earlier (daylight) instant.
function Tz.toUtc(zone, civil)
    if not zone then return civil end
    local dst = civil - zone.std - 3600
    if zone.rule and inDst(zone, dst) then return dst end
    return civil - zone.std
end

return Tz
