-- RUIN Muster: an event's War Room plan
-- RUIN Warfront's War Room splits an event's sign-ups into squads, each with
-- a leader and an objective, and keeps the after-action report. The plan
-- travels with the event (ev.squads, ev.aar), so Muster keeps it tidy, and
-- its reminder names your squad and leader, with or without Warfront.
local ADDON, ns = ...
local R = RUIN_API
if not R or (R.apiLevel or 1) < 8 then return end

local Squads = {}
ns.Squads = Squads
local WarRoom = Squads       -- the functions below came from the War Room

local MAX_SQUADS, MAX_MEMBERS = 25, 40
Squads.MAX_SQUADS, Squads.MAX_MEMBERS = MAX_SQUADS, MAX_MEMBERS

local function now() return GetServerTime() end
local function squads(ev) return type(ev.squads) == "table" and ev.squads or {} end

-- The squad a player (guid) is in, or nil.
function WarRoom.SquadOf(ev, guid)
    for i, sq in ipairs(squads(ev)) do
        for _, g in ipairs(sq.m or {}) do if g == guid then return i, sq end end
    end
    return nil
end

-- What a player sees: their squad, leader and objective.
function WarRoom.MyOrders(ev)
    local me = R:GetPlayerGUID()
    local i, sq = WarRoom.SquadOf(ev, me or "")
    if not sq then return nil end
    local lead = sq.lead and ev.signups[sq.lead]
    return { squad = sq.n, index = i, lead = lead and lead.n, objective = sq.obj }
end

-- A squad leader named in the reminder (Muster's tick calls this).
function WarRoom.ReminderText(ev)
    local o = WarRoom.MyOrders(ev)
    if not o then return "" end
    return (" Squad %s%s."):format(o.squad, o.lead and (", leader " .. R.Util.ShortName(o.lead)) or "")
end

-- Squads and the report from the network: keep only what makes sense.
function WarRoom.Clean(ev)
    if type(ev.squads) == "table" then
        local list = {}
        for i, sq in ipairs(ev.squads) do
            if i > MAX_SQUADS then break end
            if type(sq) == "table" then
                local m = {}
                for j, g in ipairs(type(sq.m) == "table" and sq.m or {}) do
                    if j > MAX_MEMBERS then break end
                    if type(g) == "string" then m[#m + 1] = g end
                end
                list[#list + 1] = { n = tostring(sq.n or ("Squad " .. i)):gsub("|", "/"):sub(1, 24), obj = tostring(sq.obj or ""):gsub("|", "/"):sub(1, 120),
                                    m = m, lead = type(sq.lead) == "string" and sq.lead or nil }
            end
        end
        ev.squads = list
    else
        ev.squads = nil
    end
    if type(ev.aar) == "table" and type(ev.aar.text) == "string" then
        ev.aar = { text = ev.aar.text:gsub("|", "/"):sub(1, 600), by = tostring(ev.aar.by or "?"), t = tonumber(ev.aar.t) or now() }
    else
        ev.aar = nil
    end
end
