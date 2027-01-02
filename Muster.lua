-- RUIN Muster
-- Officers (and the ranks their guild allows) post events (raids, PvP nights, leveling groups) for all of RUIN,
-- with a description, a size and how many tanks, healers and DPS are needed.
-- Members sign up by role and get a reminder 15 minutes before the start.
-- Weekly events post their next week by themselves. Officers arrange the
-- raid into groups and a bench, and raids take one soft reserve per player.
-- Open slots are offered to RUIN Finder when it is installed.
--
-- Events can have a rally point (an event's meeting place, pinned on the map
-- and marked contested when RUIN Warfront hears of enemies nearby), keep loot
-- notes (Loot.lua). Squads planned on an event in older versions stay with it
-- (Squads.lua), and the reminder still names your squad.
-- Since 0.9.15 world PvP (Most Wanted, bounties, enemy sightings, the War
-- Room) lives in RUIN Warfront; Muster keeps world boss, rare and buff sightings.
local ADDON, ns = ...
local R = RUIN_API
if not R or (R.apiLevel or 1) < 8 then
    print("|cff54b7d9[RUIN]|r Muster needs a newer RUIN Core (0.3.15 or later).")
    return
end
local W = R.Widgets
local C = W.COLORS

local M = R:RegisterModule("Muster", { version = "0.9.18" })

local KINDS = { "Raid", "Dungeon", "PvP", "Leveling", "Social" }
local SIZES = { "Open", "5", "10", "20", "40" }
-- Default tanks / healers / DPS for each size; officers can change them.
-- tanks, healers, melee, ranged for each group size (the poster can change them)
local NEED_FOR = { ["5"] = { 1, 1, 1, 2 }, ["10"] = { 2, 3, 2, 3 }, ["20"] = { 3, 5, 6, 6 }, ["40"] = { 5, 10, 12, 13 } }
local REMIND_BEFORE = 15 * 60
local KEEP_AFTER = 6 * 3600
local WEEK = 7 * 86400
local SLOTS_AHEAD = 48 * 3600          -- events this close offer open slots to Finder
local RALLY_BEFORE, RALLY_AFTER = 3 * 3600, 2 * 3600   -- rally pins show this long around the start
local CONTEST_YARDS, CONTEST_SECONDS = 300, 10 * 60     -- an enemy sighting this close contests a rally
local RALLY_ICON = "Interface\\Icons\\Ability_Warrior_BattleShout"
local DEFAULTS = { events = {}, reminded = {}, practice = false, pins = true, calendar = true }

ns.Muster = M

local db
local ui = { kind = "Raid", size = "Open", need = { 0, 0, 0, 0 }, weekly = false, rally = false }
ns.MusterUI = ui      -- for tests

-- Roles: Tank, Healer, Melee, Ranged. "D" (DPS) is how versions before the
-- melee/ranged split sign up; it's still accepted and shown as DPS.
local ROLE_NAMES = { T = "Tank", H = "Healer", M = "Melee", R = "Ranged", D = "DPS" }
local ROLE_ORDER = { "T", "H", "M", "R", "D" }
local VALID_ROLE = { T = true, H = true, M = true, R = true, D = true }
M.VALID_ROLE = VALID_ROLE

-- What an event needs. ev.need stays { tanks, healers, damage } so older
-- versions (and other modules) read it as before; ev.needDps = { melee,
-- ranged } splits the damage, and is left out when the poster didn't.
local function needOf(ev)
    if type(ev.need) ~= "table" then return nil end
    local t, h, d = tonumber(ev.need[1]) or 0, tonumber(ev.need[2]) or 0, tonumber(ev.need[3]) or 0
    local split = type(ev.needDps) == "table" and ev.needDps or nil
    return { T = t, H = h, D = d, M = split and (tonumber(split[1]) or 0) or nil, R = split and (tonumber(split[2]) or 0) or nil }
end

local function newId()
    return tostring(R:GetPlayerGUID() or "x"):sub(-5) .. GetServerTime() % 100000 .. math.random(10, 99)
end

-- "2026-10-24 20:00", or epoch seconds from the form's time picker
local function parseWhen(text)
    if type(text) == "number" then return math.floor(text) end
    local y, mo, d, h, mi = (text or ""):match("(%d+)%-(%d+)%-(%d+)%s+(%d+):(%d+)")
    if not y then return nil end
    return time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi) })
end

-- n.dps: all damage dealers (melee, ranged, and DPS from older versions)
local function counts(ev)
    local n = { T = 0, H = 0, M = 0, R = 0, D = 0 }
    for _, s in pairs(ev.signups or {}) do
        if n[s.role] then n[s.role] = n[s.role] + 1 end
    end
    n.dps = n.M + n.R + n.D
    return n
end

-- How many of each role are still wanted (nil when the event has no limits).
-- open.D is all damage still wanted, so modules that know only T/H/D work.
local function openSlots(ev)
    local need = needOf(ev)
    if not need then return nil end
    local n, any = counts(ev), false
    local open = { T = math.max(0, need.T - n.T), H = math.max(0, need.H - n.H), D = math.max(0, need.D - n.dps) }
    if need.M then
        open.M = math.max(0, need.M - n.M)
        open.R = math.max(0, need.R - n.R)
    end
    for _, v in pairs(open) do if v > 0 then any = true end end
    return open, any
end

local function validEvent(e)
    return type(e) == "table" and type(e.id) == "string" and type(e.title) == "string" and type(e.at) == "number"
end

-- Who sent a message is the one thing the game vouches for. A sender may
-- change an event when they wrote it, or when they're a moderator (the org
-- admin or a verified officer); a name inside the message proves nothing.
local MAX_AHEAD = 90 * 86400           -- events further out than this are refused
local function sameName(a, b) return R.SameName and R:SameName(a, b) or (R.Util.ShortName(a or "") == R.Util.ShortName(b or "")) end
local function moderator(name)
    if R.IsModeratorName then return R:IsModeratorName(name) end
    return R.IsOfficerName and R:IsOfficerName(name) or false
end
local function sane(t) if R.SaneTime then return R:SaneTime(t) end return tonumber(t) end
local function mayChange(ev, sender) return ev ~= nil and (sameName(sender, ev.by) or moderator(sender)) end
M.MayChange = mayChange

local function whenText(at) return W.WhenText(at) end
-- "Wed 8:00 PM" or "Wed 20:00", in the player's clock (RUIN Settings > Display > Clock)
local function dayClock(at) return W.ClockText and (date("%a ", at) .. W.ClockText(at)) or date("%a %H:%M", at) end

local refreshPage = function() end
local changed
local updatePins = function() end

---------------------------------------------------------------------------
-- Rally points: where an event meets, from the officer's position
---------------------------------------------------------------------------
local function here()
    local map, x, y = R.Map:PlayerPos()
    if not map then return nil end
    local zone = (GetZoneText and GetZoneText()) or ""
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return { map = map, x = x, y = y, zone = (info and info.name) or zone }
end

local function cleanRally(r)
    if type(r) ~= "table" or type(r.map) ~= "number" or type(r.x) ~= "number" or type(r.y) ~= "number" then return nil end
    return { map = r.map, x = r.x, y = r.y, zone = type(r.zone) == "string" and r.zone:sub(1, 40) or "" }
end

local function rallyActive(ev, now)
    now = now or GetServerTime()
    return ev.rally and ev.at - RALLY_BEFORE <= now and now <= ev.at + RALLY_AFTER
end

local function rallyText(ev)
    if not ev.rally then return "" end
    local dist = R.Map.DistanceText and R.Map:DistanceText(ev.rally.map, ev.rally.x, ev.rally.y)
    local contested = ev.contested and (GetServerTime() - (ev.contested.t or 0) <= CONTEST_SECONDS)
    return (contested and (C.bad .. "  CONTESTED|r") or "") .. C.dim .. "  @ " .. (ev.rally.zone ~= "" and ev.rally.zone or "rally point")
        .. (dist and (" " .. dist) or "") .. "|r"
end

---------------------------------------------------------------------------
-- Events and sign-ups
---------------------------------------------------------------------------
-- Officers post for the org. In practice mode (page checkbox or /muster
-- practice, and automatically while not connected to RUIN) anyone can post;
-- practice events and their sign-ups stay on your own screen.
local function practicing() return (db and db.practice) or not R:IsConnected() end
-- Who may create events (rallies included): officers, plus the ranks their
-- guild's officers allow under Settings > Org > Guild settings (RUIN Core
-- 0.3.17).
local function canCreate()
    if R.CanCreateEvents then return R:CanCreateEvents() end
    return R:IsOfficer()
end
local function canPost() return canCreate() or practicing() end
-- Officers manage every event; other ranks allowed to create manage their own.
-- Made in Discord (/event create): RUIN Herald's ids are D + 15 hex digits,
-- longer than any id Muster makes. The member's Discord role let them make it,
-- so it's theirs to manage whatever their guild rank.
local function madeInDiscord(ev) return type(ev.id) == "string" and #ev.id == 16 and ev.id:match("^D%x+$") ~= nil end

-- Posted by this character: by its GUID, or by name either way round (an
-- event posted before RUIN knew the full name, "Asterion" for
-- "Asterion Sumarr", is still yours).
local function postedByMe(ev, me)
    if me == nil then return false end
    if type(ev.bg) == "string" and me.guid ~= nil and ev.bg == me.guid then return true end
    return type(ev.by) == "string" and me.name ~= nil and sameName(ev.by, me.name)
end

local function canManage(ev)
    if not ev then return false end
    if R:IsOfficer() or practicing() or ev.practice then return true end
    -- the org admin (and Technical Officer) manage every event, as members' RUIN accepts
    local me = R:GetPlayer()
    if me and me.name and moderator(me.name) then return true end
    return (canCreate() or madeInDiscord(ev)) and postedByMe(ev, me)
end
M.CanManage = canManage

-- Put an event on the in-game Guild Calendar too (needs a guild rank that
-- may add guild events). Times there are realm time.
local CAL_TYPE = { Raid = "Raid", Dungeon = "Dungeon", PvP = "PvP", Leveling = "Dungeon", Social = "Meeting" }
local CAL_NUM = { Raid = 0, Dungeon = 1, PvP = 2, Meeting = 3, Other = 4 }
local function realmTable(at)
    local offset = 0
    local now = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
    if type(now) == "table" and now.year then
        local realmNow = time({ year = now.year, month = now.month, day = now.monthDay, hour = now.hour, min = now.minute })
        offset = realmNow - time()
        offset = math.floor(offset / 900 + 0.5) * 900       -- zones sit on quarter hours
    end
    return date("*t", at + offset)
end

function M.AddToCalendar(ev)
    local Cal = C_Calendar
    if not (ev and Cal and Cal.CreateGuildSignUpEvent and Cal.AddEvent) then return false end
    if IsInGuild and not IsInGuild() then return false end
    if CanEditGuildEvent and not CanEditGuildEvent() then
        M:Print("Not added to the Guild Calendar: your guild rank can't add guild events.")
        return false
    end
    local ok, err = pcall(function()
        if Cal.CloseEvent then Cal.CloseEvent() end
        Cal.CreateGuildSignUpEvent()
        Cal.EventSetTitle(tostring(ev.title):sub(1, 31))
        local desc = ev.desc ~= "" and ev.desc or ""
        desc = (desc ~= "" and (desc .. "\n") or "") .. "Posted with RUIN Muster: sign up in the RUIN app, Muster tab."
        if Cal.EventSetDescription then Cal.EventSetDescription(desc:sub(1, 255)) end
        local t = realmTable(ev.at)
        Cal.EventSetDate(t.month, t.day, t.year)
        Cal.EventSetTime(t.hour, t.min)
        local kind = CAL_TYPE[ev.kind] or "Other"
        if Cal.EventSetType then
            local num = Enum and Enum.CalendarEventType and Enum.CalendarEventType[kind] or CAL_NUM[kind]
            if num then Cal.EventSetType(num) end
        end
        if ev.weekly and Cal.EventSetRepeatOption then
            local wk = Enum and Enum.CalendarEventRepeatOptions and Enum.CalendarEventRepeatOptions.Weekly or 1
            pcall(Cal.EventSetRepeatOption, wk)
        end
        Cal.AddEvent()
    end)
    if not ok then
        M:Print("Couldn't add it to the Guild Calendar" .. (err and (": " .. tostring(err):gsub("^.-:%d+: ", "")) or "") .. ".")
        return false
    end
    M.calendarAt = GetTime()
    M:Print("Also added to the Guild Calendar.")
    return true
end

-- opts: { kind, desc, size, need = { t, h, d }, weekly, calendar }
function M:Create(title, whenText_, opts)
    if type(opts) == "string" then opts = { kind = opts } end
    opts = opts or {}
    if not canPost() then return self:Print("Your guild rank can't create events. Your guild's officers choose who can, under Settings > Org.") end
    title = (title or ""):sub(1, 40)
    local at = parseWhen(whenText_)
    if title == "" or not at then return self:Print("Need a title and a time like 2026-10-24 20:00.") end
    local p = R:GetPlayer()
    local ev = { id = newId(), title = title, kind = opts.kind or "Raid", at = at, by = p.name, bg = p.guid, gu = p.guild,
                 signups = {}, t = GetServerTime(), desc = (opts.desc or ""):sub(1, 120) }
    if opts.size and opts.size ~= "Open" then ev.size = tonumber(opts.size) end
    -- opts.need: { tanks, healers, melee, ranged } from the form, or
    -- { tanks, healers, damage } from other modules
    if type(opts.need) == "table" then
        local t, h = tonumber(opts.need[1]) or 0, tonumber(opts.need[2]) or 0
        local m, r = tonumber(opts.need[3]) or 0, tonumber(opts.need[4])
        if r then
            if t + h + m + r > 0 then ev.need = { t, h, m + r } end
            if m + r > 0 then ev.needDps = { m, r } end
        elseif t + h + m > 0 then
            ev.need = { t, h, m }
        end
    end
    if opts.weekly then ev.weekly, ev.series, ev.week = true, ev.id, 0 end
    if opts.rally then
        ev.rally = cleanRally(type(opts.rally) == "table" and opts.rally or here())
        if not ev.rally then self:Print("Couldn't read your position for the rally point; posted without one.") end
    end
    if practicing() then ev.practice = true end
    db.events[ev.id] = ev
    if ev.practice then
        self:Toast(("Practice event posted: %s, %s (only you can see it)"):format(title, whenText(at)))
    else
        self:Send("EVENT", ev, "ORG")
        self:Toast(("Event posted: %s, %s"):format(title, whenText(at)))
        -- a rally (or anything starting within the hour) is happening now: no calendar entry for it
        if opts.calendar ~= false and db.calendar ~= false and not opts.rally and at > GetServerTime() + 3600 then M.AddToCalendar(ev) end
    end
    changed()
    return ev
end

-- What was deleted, until it would have ended anyway. Every officer shares the
-- events they hold when someone connects, so one who was offline for the
-- deletion used to bring the event back for the whole org.
local function deleted()
    db.deleted = type(db.deleted) == "table" and db.deleted or {}
    for id, d in pairs(db.deleted) do if type(d) ~= "table" or (d.u or 0) < GetServerTime() then db.deleted[id] = nil end end
    return db.deleted
end
-- Is this event (by its id and its author) one that was deleted? The author
-- counts: anyone could post an event under someone else's id and delete it,
-- and the real one mustn't go with it. An officer's word covers any author.
local function wasDeleted(id, by)
    local d = deleted()[id]
    return d ~= nil and (d.by == nil or sameName(d.by, by))
end
local function noteDeleted(id, ev)
    local at = ev and tonumber(ev.at) or 0
    deleted()[id] = { u = math.max(at + KEEP_AFTER, GetServerTime() + 30 * 86400), by = ev and ev.by or nil }
end
M.NoteDeleted = noteDeleted
M.WasDeleted = wasDeleted
local telling = {}            -- events an officer is about to say again are deleted
-- Someone still has a deleted event: one officer tells the org again.
function M.TellDeleted(id)
    local me = R:GetPlayer().name
    if telling[id] or not (R:IsOfficer() or (me and moderator(me))) then return end
    telling[id] = true
    C_Timer.After(2 + math.random() * 8, function()
        if telling[id] then telling[id] = nil; M:Send("DELETE", { id = id }, "ORG") end
    end)
end

-- Withdrawn sign-ups, { [guid] = when } on the event: an older copy of the
-- event from another member doesn't put them back.
local function withdrawn(ev, g, t)
    return type(ev.out) == "table" and (tonumber(ev.out[g]) or 0) > (t or 0)
end
local function mergeOut(ev, out)
    if type(out) ~= "table" then return end
    ev.out = type(ev.out) == "table" and ev.out or {}
    local n = 0
    for g, t in pairs(out) do
        n = n + 1
        t = sane(t)
        if n <= 200 and type(g) == "string" and #g <= 40 and t and t > (tonumber(ev.out[g]) or 0) then ev.out[g] = t end
    end
    for g, s in pairs(ev.signups or {}) do
        if type(s) == "table" and withdrawn(ev, g, s.t) then ev.signups[g] = nil end
    end
end
function M.SetSignup(ev, g, s, t)
    if s then
        ev.signups[g] = s
        if type(ev.out) == "table" then ev.out[g] = nil end
    else
        ev.signups[g] = nil
        ev.out = type(ev.out) == "table" and ev.out or {}
        ev.out[g] = t or GetServerTime()
    end
end

function M:Delete(id)
    local ev = db.events[id]
    if not ev or not canManage(ev) then return end
    db.events[id] = nil
    noteDeleted(id, ev)
    if not ev.practice then self:Send("DELETE", { id = id }, "ORG") end
    changed()
end

-- Stop a weekly event from posting further weeks (this week stays).
function M:StopRepeating(id)
    local ev = db.events[id]
    if not ev or not canManage(ev) or not ev.weekly then return end
    ev.weekly, ev.t = false, GetServerTime()
    if not ev.practice then self:Send("EVENT", ev, "ORG") end
    self:Print(ev.title .. " will not repeat after this week.")
    changed()
end

-- role: "T" | "H" | "M" | "R" | nil (withdraw); "D" from older callers. Keeps your soft reserve.
function M:SignUp(id, role)
    local ev = db.events[id]
    if not ev then return end
    local p = R:GetPlayer()
    local old = ev.signups[p.guid]
    local s = { n = p.name, gu = p.guild, c = p.class, role = role, t = GetServerTime(), sr = old and old.sr }
    M.SetSignup(ev, p.guid, role and s or nil, s.t)
    if not ev.practice then self:Send("SIGN", { id = id, g = p.guid, s = s }, "ORG") end
    changed()
end

-- Soft reserve: an item link or name, one per player per event.
function M:Reserve(id, item)
    local ev = db.events[id]
    local me = R:GetPlayerGUID()
    if not ev or not me then return end
    local s = ev.signups[me]
    if not s then return self:Print("Sign up for " .. ev.title .. " first, then reserve an item.") end
    item = R.Util.Trim(item or "")
    s.sr = item ~= "" and item:sub(1, 120) or nil
    s.t = GetServerTime()
    if not ev.practice then self:Send("SIGN", { id = id, g = me, s = s }, "ORG") end
    self:Print(s.sr and ("Reserved " .. s.sr .. " for " .. ev.title .. ".") or "Reserve cleared.")
    changed()
end

function M:OnEvent(ev, sender)
    if not validEvent(ev) then return end
    if wasDeleted(ev.id, ev.by) then
        if mayChange(ev, sender) then M.TellDeleted(ev.id) end    -- the sender missed the deletion
        return
    end
    local cur = db.events[ev.id]
    -- the author or a moderator; nobody takes over someone else's event
    if cur and not cur.practice then
        if not mayChange(cur, sender) then return end
        ev.by, ev.gu, ev.bg = cur.by, cur.gu, cur.bg
    elseif not mayChange(ev, sender) then
        return
    else
        -- the poster's character ID: from the poster themselves (the game
        -- vouches for the sender), or passed on by a moderator
        local own = sameName(sender, ev.by) and (not R.GUIDMatches or R:GUIDMatches(sender, ev.bg))
        if type(ev.bg) ~= "string" or not ev.bg:match("^Player%-%d+%-%x+$") or not (own or moderator(sender)) then ev.bg = nil end
    end
    if type(ev.by) ~= "string" then return end
    ev.practice = nil
    ev.id, ev.title = ev.id:sub(1, 48), ev.title:sub(1, 40)
    ev.t = sane(ev.t)
    if not ev.t then return end
    if ev.at > GetServerTime() + MAX_AHEAD or ev.at < 0 then return end
    if ev.rosterT ~= nil then ev.rosterT = sane(ev.rosterT) end
    if type(ev.signups) ~= "table" then ev.signups = {} end
    local out = ev.out
    ev.out = nil
    if cur then mergeOut(ev, cur.out); mergeOut(cur, out) end
    mergeOut(ev, out)
    if type(ev.roster) ~= "table" then ev.roster = nil end
    ev.rally = cleanRally(ev.rally)
    -- a pin on everyone's map: only from a moderator, or a guildmate whose
    -- rank your guild lets create events (nobody else can lure the org)
    if ev.rally and not moderator(sender) then
        local rank = R.GuildRankOf and R:GuildRankOf(sender)
        local allowed = rank ~= nil and R.GetEventRank and rank <= R:GetEventRank()
        if not allowed then ev.rally = nil end
    end
    if ns.Squads then ns.Squads.Clean(ev) end
    if cur and (cur.t or 0) >= (ev.t or 0) then
        -- keep our version, but merge any sign-ups we have not seen
        for g, s in pairs(ev.signups or {}) do
            if not cur.signups[g] or (cur.signups[g].t or 0) < (s.t or 0) then cur.signups[g] = s end
        end
        if ev.roster and (ev.rosterT or 0) > (cur.rosterT or 0) then cur.roster, cur.rosterT = ev.roster, ev.rosterT end
    else
        if cur then
            for g, s in pairs(cur.signups or {}) do
                ev.signups = ev.signups or {}
                if not ev.signups[g] or (ev.signups[g].t or 0) < (s.t or 0) then ev.signups[g] = s end
            end
            if cur.roster and (cur.rosterT or 0) > (ev.rosterT or 0) then ev.roster, ev.rosterT = cur.roster, cur.rosterT end
        end
        ev.signups = ev.signups or {}
        db.events[ev.id] = ev
        if not cur and ev.rally and ev.at <= GetServerTime() and rallyActive(ev) then
            self:Toast(("Rally now: %s%s, pinned on your map (%s)"):format(ev.title,
                ev.rally.zone ~= "" and (" in " .. ev.rally.zone) or "", W.ClassName(sender)), { sound = true })
        elseif not cur and ev.at > GetServerTime() then
            self:Toast(("New %s: %s, %s"):format(ev.kind or "event", ev.title, whenText(ev.at)))
        end
    end
    changed()
end

function M:OnSign(d, sender)
    local ev = type(d.id) == "string" and db.events[d.id]
    if not ev or type(d.g) ~= "string" or type(d.s) ~= "table" then return end
    -- your own sign-up only: the name is the sender's, the GUID theirs
    if not sameName(d.s.n, sender) then return end
    if R.GUIDMatches and not R:GUIDMatches(sender, d.g) then return end
    local cur = ev.signups[d.g]
    if cur and not sameName(cur.n, sender) then return end
    d.s.t = sane(d.s.t)
    if not d.s.t then return end
    if d.s.role ~= nil and not VALID_ROLE[d.s.role] then return end
    if cur and (cur.t or 0) > (d.s.t or 0) then return end
    if d.s.role and withdrawn(ev, d.g, d.s.t) then return end
    M.SetSignup(ev, d.g, d.s.role and d.s or nil, d.s.t)
    changed()
end

function M:OnDelete(d, sender)
    if type(d.id) ~= "string" or #d.id > 48 then return end
    telling[d.id] = nil                          -- someone else said so
    local ev = db.events[d.id]
    if ev and mayChange(ev, sender) then
        noteDeleted(d.id, ev)
        db.events[d.id] = nil
        changed()
    elseif not ev and moderator(sender) then
        noteDeleted(d.id)                        -- we never had it: don't take it from someone who missed this
    end
end

-- Someone just connected: share the upcoming events we know.
function M:OnAsk()
    if ns.Raids then ns.Raids.Share() end
    if ns.Loot then ns.Loot.Share() end
    C_Timer.After(2 + math.random() * 8, function()
        local now = GetServerTime()
        local me = R:GetPlayer().name
        local officer = R:IsOfficer()
        for _, ev in pairs(db.events) do
            -- only copies others will accept: your own events, or every event when you're an officer
            if ev.at + KEEP_AFTER > now and not ev.practice and (officer or sameName(ev.by, me)) then
                self:Send("EVENT", ev, "ORG", nil, R.PRIORITY.BULK)
            end
        end
    end)
end

---------------------------------------------------------------------------
-- Raid roster: groups of five and a bench
---------------------------------------------------------------------------
local function groupCount(ev)
    local size = ev.size or 0
    if size <= 0 then
        local n = 0
        for _ in pairs(ev.signups) do n = n + 1 end
        size = math.max(5, n)
    end
    return math.min(8, math.ceil(size / 5))
end

local function sortedSignups(ev)
    local list = {}
    for g, s in pairs(ev.signups) do list[#list + 1] = { g = g, s = s } end
    table.sort(list, function(a, b)
        if (a.s.t or 0) ~= (b.s.t or 0) then return (a.s.t or 0) < (b.s.t or 0) end
        return a.g < b.g
    end)
    return list
end

-- Fill groups in sign-up order: tanks spread first, one healer per group,
-- then DPS into the free places. Anyone past the size goes to the bench.
function M:AutoRoster(id)
    local ev = db.events[id]
    if not ev or not canManage(ev) then return end
    local groups, cap = groupCount(ev), ev.size or 999
    local fill, roster, placed = {}, {}, 0
    for i = 1, groups do fill[i] = 0 end
    local function place(g, preferSpread)
        if placed >= cap then roster[g] = 0; return end
        local best
        for i = 1, groups do
            if fill[i] < 5 and (not best or (preferSpread and fill[i] < fill[best])) then best = i end
        end
        if not best then roster[g] = 0; return end
        roster[g] = best
        fill[best] = fill[best] + 1
        placed = placed + 1
    end
    local list = sortedSignups(ev)
    for _, role in ipairs(ROLE_ORDER) do
        for _, e in ipairs(list) do
            if e.s.role == role then place(e.g, role == "T" or role == "H") end
        end
    end
    ev.roster, ev.rosterT = roster, GetServerTime()
    changed()
end

-- Move one player to the next group, then the bench, then group 1 again.
function M:CycleGroup(id, guid)
    local ev = db.events[id]
    if not ev or not canManage(ev) or not ev.signups[guid] then return end
    ev.roster = ev.roster or {}
    local groups = groupCount(ev)
    local cur = ev.roster[guid] or 0
    ev.roster[guid] = (cur >= groups) and 0 or cur + 1
    ev.rosterT = GetServerTime()
    changed()
end

function M:PublishRoster(id)
    local ev = db.events[id]
    if not ev or not canManage(ev) or not ev.roster then return end
    ev.rosterT = GetServerTime()
    if not ev.practice then
        self:Send("ROSTER", { id = id, r = ev.roster, t = ev.rosterT }, "ORG")
    end
    self:Toast("Roster for " .. ev.title .. " sent to RUIN.")
    changed()
end

function M:OnRoster(d, sender)
    local ev = type(d.id) == "string" and db.events[d.id]
    if not ev or type(d.r) ~= "table" or not mayChange(ev, sender) then return end
    local t = sane(d.t)
    if not t or t <= (ev.rosterT or 0) then return end
    ev.roster, ev.rosterT = d.r, t
    local me = R:GetPlayerGUID()
    local g = me and d.r[me]
    if g then
        self:Toast(("%s: you are in %s."):format(ev.title, g == 0 and "the bench" or ("group " .. g)))
    end
    changed()
end

local function myGroupText(ev)
    local me = R:GetPlayerGUID()
    local g = me and ev.roster and ev.roster[me]
    if g == nil then return "" end
    return g == 0 and " (bench)" or (" (group " .. g .. ")")
end

---------------------------------------------------------------------------
-- Weekly events and open slots for Finder
---------------------------------------------------------------------------
-- When a weekly event has started, the next week is posted with an id made
-- from the series, so two officers doing it at once post the same event.
local function rollWeekly(now)
    for _, ev in pairs(db.events) do
        if ev.weekly and ev.at <= now and canManage(ev) and (ev.practice or not practicing() or R:IsOfficer()) then
            local week = (ev.week or 0) + 1
            local nid = (ev.series or ev.id) .. "w" .. week
            if not db.events[nid] and not wasDeleted(nid, ev.by) then
                local nxt = { id = nid, title = ev.title, kind = ev.kind, at = ev.at + WEEK, by = ev.by, bg = ev.bg, gu = ev.gu,
                              signups = {}, t = GetServerTime(), desc = ev.desc, size = ev.size, need = ev.need, needDps = ev.needDps,
                              weekly = true, series = ev.series or ev.id, week = week, practice = ev.practice,
                              rally = ev.rally }
                db.events[nid] = nxt
                if not nxt.practice then M:Send("EVENT", nxt, "ORG", nil, R.PRIORITY.BULK) end
            end
            ev.weekly = false            -- this week's copy no longer drives the series
        end
    end
end

-- For RUIN Finder: upcoming events that still want players, soonest first.
-- Each: { id, title, kind, at, open = { T = n, H = n, D = n, M = n, R = n } }
-- (D is all damage still wanted; M and R only when the poster split it)
function M:GetOpenSlots()
    local list, now = {}, GetServerTime()
    if not db then return list end
    for _, ev in pairs(db.events) do
        if ev.at > now and ev.at - now <= SLOTS_AHEAD and not ev.practice then
            local open, any = openSlots(ev)
            if any then
                list[#list + 1] = { id = ev.id, title = ev.title, kind = ev.kind, at = ev.at, open = open, by = ev.by }
            end
        end
    end
    table.sort(list, function(a, b) return a.at < b.at end)
    return list
end

-- For other modules (Codex raid planning, Finder): upcoming events, soonest
-- first. Each: { id, title, kind, at, size, signed = number signed up, by,
-- open = { T, H, D [, M, R] } still needed (nil when the event asks for no roles),
-- mine = true when you're signed up }
function M:GetUpcoming()
    local list, now = {}, GetServerTime()
    if not db then return list end
    local me = R:GetPlayerGUID()
    for _, ev in pairs(db.events) do
        if ev.at > now and not ev.practice then
            local n = 0
            for _ in pairs(ev.signups) do n = n + 1 end
            list[#list + 1] = { id = ev.id, title = ev.title, kind = ev.kind, at = ev.at, size = ev.size, signed = n,
                by = ev.by, open = openSlots(ev), mine = (me and ev.signups[me]) and true or nil }
        end
    end
    table.sort(list, function(a, b) return a.at < b.at end)
    return list
end

-- Officers can post from other modules (Codex's raid planner) through this.
function M:CanPost() return canPost() end

-- A rally right now, where you stand (what Warfront's "Mark objective here"
-- became): a PvP event starting this minute with a map pin for the org.
function M:Rally(title)
    if not canPost() then return self:Print("Your guild rank can't call rallies (or switch on practice mode). Your guild's officers choose who can.") end
    local pos = here()
    if not pos then return self:Print("Couldn't read your position here.") end
    title = R.Util.Trim(title or "")
    if title == "" then title = "Rally: " .. (pos.zone ~= "" and pos.zone or "here") end
    return self:Create(title, date("%Y-%m-%d %H:%M", time()), { kind = "PvP", rally = pos,
        desc = "Rally point set by " .. tostring(R:GetPlayer().name) .. "." })
end

---------------------------------------------------------------------------
-- Rally pins on the map, and enemy sightings (from RUIN Warfront) that contest them
---------------------------------------------------------------------------
updatePins = function()
    if not db then return end
    local keep, now = {}, GetServerTime()
    if db.pins then
        for id, ev in pairs(db.events) do
            if rallyActive(ev, now) then
                local contested = ev.contested and now - (ev.contested.t or 0) <= CONTEST_SECONDS
                R.Map:SetPin("Muster", id, { map = ev.rally.map, x = ev.rally.x, y = ev.rally.y, icon = RALLY_ICON,
                    color = contested and W.MARKERS.enemy or W.MARKERS.event,
                    title = ev.title .. (contested and "  (contested)" or ""),
                    text = whenText(ev.at) .. "  ·  " .. (ev.kind or "Event") })
                keep[id] = true
            end
        end
    end
    for id in pairs(R.Map:GetPins("Muster")) do
        if not keep[id] then R.Map:RemovePin("Muster", id) end
    end
end

local function yardsBetween(map, x1, y1, x2, y2)
    return R.Map.Yards and R.Map:Yards(map, x1, y1, x2, y2)
end

local function onSighting(sp)
    if type(sp) ~= "table" or (sp.kind ~= "enemy" and sp.kind ~= "attack") or type(sp.map) ~= "number" or not db then return end
    local now = GetServerTime()
    for _, ev in pairs(db.events) do
        if rallyActive(ev, now) then
            local tx, ty = R.Map:Translate(sp.map, sp.x, sp.y, ev.rally.map)
            local yards = tx and yardsBetween(ev.rally.map, ev.rally.x, ev.rally.y, tx, ty)
            if yards and yards <= CONTEST_YARDS then
                local fresh = not (ev.contested and now - (ev.contested.t or 0) <= CONTEST_SECONDS)
                ev.contested = { t = now, text = sp.text or "", by = sp.by }
                if fresh then
                    M:Toast(("%s rally point is contested%s (%s)"):format(ev.title,
                        (sp.text or "") ~= "" and (": " .. sp.text) or "", W.ClassName(sp.by)), { sound = true })
                end
            end
        end
    end
    updatePins()
    refreshPage()
end

M.OnSighting = onSighting
-- RUIN Warfront calls this for each enemy sighting: rally points near it are
-- contested for ten minutes. sp = { kind, text, by, map, x, y }.
function M:ContestRallies(sp) onSighting(sp) end

changed = function()
    refreshPage()
    updatePins()
    M:Publish("EVENTS")
end

---------------------------------------------------------------------------
-- Reminders and cleanup
---------------------------------------------------------------------------
local function tick()
    local now, me = GetServerTime(), R:GetPlayerGUID()
    rollWeekly(now)
    updatePins()
    for id, ev in pairs(db.events) do
        if ev.at + (ev.aar and 7 * 86400 or KEEP_AFTER) < now and not ev.weekly then
            db.events[id] = nil
            db.reminded[id] = nil
        elseif me and ev.signups[me] and not db.reminded[id] and ev.at - now <= REMIND_BEFORE and ev.at > now then
            db.reminded[id] = true
            M:Toast(("%s starts in %d minutes%s.%s"):format(ev.title, math.ceil((ev.at - now) / 60), myGroupText(ev),
                ns.Squads and ns.Squads.ReminderText(ev) or ""), { sound = true })
        end
    end
end

function M:SetPractice(on)
    db.practice = on and true or false
    if not db.practice then
        for id, ev in pairs(db.events) do if ev.practice then db.events[id] = nil end end
    end
    if ui.practiceCheck then ui.practiceCheck:Refresh() end
    self:Print(db.practice and "Practice mode on: post events and rallies to try Muster. Only you see practice items."
        or "Practice mode off. Practice events cleared.")
    changed()
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------
local function upcoming()
    local items, now = {}, GetServerTime()
    for _, ev in pairs(db.events) do
        if ev.at + 3600 > now then items[#items + 1] = ev end
    end
    table.sort(items, function(a, b) return a.at < b.at end)
    return items
end

-- What an event counts, in order: { { role, signed up, wanted or nil } }
local function roleCounts(ev)
    local n, need = counts(ev), needOf(ev)
    local out = {}
    local function add(role, have, want) out[#out + 1] = { role = role, have = have, want = (want and want > 0) and want or nil } end
    add("T", n.T, need and need.T)
    add("H", n.H, need and need.H)
    if need and not need.M and need.D > 0 then
        add("D", n.dps, need.D)                   -- posted before the split: damage as one
    else
        add("M", n.M, need and need.M)
        add("R", n.R, need and need.R)
        if n.D > 0 then add("D", n.D) end         -- signed up as DPS on an older version
    end
    return out
end

local function countText(c)
    return ((c.want and c.have >= c.want) and C.good or C.white) .. (c.want and (c.have .. "/" .. c.want) or tostring(c.have)) .. "|r"
end

-- Damage an older version counts as one (events posted before the split into
-- melee and ranged, sign-ups as plain DPS): the role buttons have no place for it.
local function damageText(ev)
    for _, c in ipairs(roleCounts(ev)) do
        if c.role == "D" then return W.RoleIcon("D") .. " Damage " .. countText(c) end
    end
    return ""
end

-- A role's sign-up button and its count in one: icon, name and "4/10", the
-- button filling with the role's color as the role fills. Yours is lit, with a check.
local ROLE_COLORS = { T = { 0.27, 0.52, 0.90 }, H = { 0.26, 0.72, 0.38 }, M = { 0.86, 0.27, 0.22 }, R = { 0.90, 0.50, 0.18 } }
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:13:13|t "
local SLOT_W, SLOT_H = 116, 26

local function shade(c, k) return { c[1] * k, c[2] * k, c[3] * k } end

local function paintSlot(b)
    local c = ROLE_COLORS[b.role]
    W.Skin(b, shade(c, b.mine and 0.26 or (b.hover and 0.28 or 0.17)), 1, shade(c, b.mine and 1 or (b.hover and 0.85 or 0.50)))
    b.fill:SetColorTexture(c[1], c[2], c[3], 0.34)
    b.bar:SetShown(b.mine)
    b.name:SetText(b.mine and (CHECK .. ROLE_NAMES[b.role]) or ROLE_NAMES[b.role])
end

local function roleSlot(row, role)
    local b = CreateFrame("Button", nil, row)
    local c = ROLE_COLORS[role]
    b.role, b.mine, b.hover = role, false, false
    b:SetSize(SLOT_W, SLOT_H)
    W.Skin(b, shade(c, 0.17), 1, shade(c, 0.50))
    b.fill = b:CreateTexture(nil, "BORDER")
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMLEFT", 1, 1)
    b.bar = b:CreateTexture(nil, "ARTWORK")        -- a bright foot under your own role
    b.bar:SetColorTexture(c[1], c[2], c[3], 1)
    b.bar:SetHeight(2)
    b.bar:SetPoint("BOTTOMLEFT", 1, 1)
    b.bar:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon = W.Label(b, W.RoleIcon(role, 18))
    b.icon:SetPoint("LEFT", 5, 0)
    b.count = W.Label(b, "", "GameFontHighlight")
    b.count:SetPoint("RIGHT", -7, 0)
    b.name = W.Label(b, "", "GameFontHighlightSmall")
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
    b.name:SetPoint("RIGHT", b.count, "LEFT", -2, 0)
    b.name:SetWordWrap(false)
    b:SetScript("OnEnter", function(self)
        self.hover = true; paintSlot(self)
        if not GameTooltip then return end
        W.TipOwner(self)
        GameTooltip:AddLine(self.mine and ("You're signed up as " .. ROLE_NAMES[role]) or ("Sign up as " .. ROLE_NAMES[role]), 1, 1, 1)
        if self.have then GameTooltip:AddLine("Signed up: " .. countText(self), 0.8, 0.8, 0.8) end
        if row.ev then
            for _, e in ipairs(sortedSignups(row.ev)) do
                if e.s.role == role then GameTooltip:AddLine(W.ClassName(e.s.n, e.s.c)) end
            end
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        self.hover = false; paintSlot(self)
        if GameTooltip then GameTooltip:Hide() end
    end)
    b:SetScript("OnClick", function(self) if row.ev and not self.mine then M:SignUp(row.ev.id, role) end end)
    -- count: { have, want or nil }; mine: you signed up as this role
    function b:Set(n, mine)
        self.have, self.want, self.mine = n.have, n.want, mine
        self.count:SetText(self.want and (self.have .. "/" .. self.want) or tostring(self.have))
        local part = self.want and math.min(1, self.have / self.want) or 0
        self.fill:SetWidth(math.max(1, (SLOT_W - 2) * part))
        self.fill:SetShown(part > 0)
        paintSlot(self)
    end
    return b
end

local function eventTooltip(ev)
    return function(tip)
        tip:AddLine(ev.title, 1, 0.82, 0)
        tip:AddLine(("%s  ·  %s%s"):format(whenText(ev.at), ev.kind or "?", ev.size and ("  ·  " .. ev.size .. " players") or ""), 1, 1, 1)
        if ev.desc and ev.desc ~= "" then tip:AddLine(ev.desc, 0.9, 0.9, 0.9, true) end
        if ev.weekly or ev.series then tip:AddLine(ev.weekly and "Repeats weekly" or "Part of a weekly series", 0.6, 0.8, 1) end
        if ev.rally then
            tip:AddLine(("Rally point: %s %.1f, %.1f (pinned on your map near the start)"):format(ev.rally.zone, ev.rally.x * 100, ev.rally.y * 100), 1, 0.6, 0.2)
            if ev.contested and GetServerTime() - (ev.contested.t or 0) <= CONTEST_SECONDS then
                tip:AddLine("Contested: " .. (ev.contested.text ~= "" and ev.contested.text or "enemies reported nearby") .. " (" .. tostring(ev.contested.by) .. ")", 1, 0.3, 0.3)
            end
        end
        tip:AddLine("Posted by " .. tostring(ev.by) .. (ev.gu and (", " .. ev.gu) or ""), 0.6, 0.6, 0.6)
        local list = sortedSignups(ev)
        tip:AddLine(" ")
        for _, c in ipairs(roleCounts(ev)) do
            tip:AddLine(W.RoleIcon(c.role) .. " " .. ROLE_NAMES[c.role] .. "  " .. countText(c), 0.8, 0.8, 0.8)
        end
        if #list > 0 then tip:AddLine(" ") end
        for _, e in ipairs(list) do
            local g = ev.roster and ev.roster[e.g]
            local where = g == nil and "" or (g == 0 and "  bench" or ("  g" .. g))
            tip:AddLine(W.RoleIcon(e.s.role) .. " " .. W.ClassName(e.s.n, e.s.c) .. C.dim .. where .. "|r"
                .. (e.s.sr and (C.dim .. "  SR: |r" .. e.s.sr) or ""))
        end
    end
end

-- Events sub-page: post form (officers) and the list with sign-up buttons.
local function buildEvents(page)
    -- Top line: the list's title, practice mode, and (for whoever can post) New event.
    ui.listHeader = W.Header(page, "Upcoming events")
    ui.listHeader:SetPoint("TOPLEFT", 0, -4)
    if ns.Sync and ns.Sync.AttachToEvents then ui.discordBtn = ns.Sync.AttachToEvents(page, ui.listHeader) end
    if ns.AppData and ui.discordBtn then ui.fromDiscordBtn = ns.AppData.AttachToEvents(page, ui.discordBtn) end
    ui.newBtn = W.Button(page, "New event", 96, function()
        ui.formOpen = not ui.formOpen
        refreshPage()
    end)
    ui.newBtn:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
    ui.practiceCheck = W.Check(page, "Practice mode", function() return db.practice end,
        function(v) M:SetPractice(v); refreshPage() end)
    ui.practiceCheck.label:SetFontObject(GameFontHighlightSmall)
    ui.practiceCheck:SetPoint("RIGHT", ui.newBtn, "LEFT", -96, 0)
    ui.practiceCheck:SetScript("OnEnter", function(self)
        W.SetBorder(self.box, "glow")
        if not GameTooltip then return end
        W.TipOwner(self)
        GameTooltip:AddLine("Practice mode", 1, 1, 1)
        GameTooltip:AddLine("Try posting events, rallies and bounties. Practice items stay on your screen only.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ui.practiceCheck:SetScript("OnLeave", function(self)
        W.SetBorder(self.box, self:GetChecked() and "glow" or (W.BTN_EDGE or W.GOLD_EDGE or "border"))
        if GameTooltip then GameTooltip:Hide() end
    end)

    -- The form, shown under the top line while New event is open:
    --   title, type, size / day, time, weekly, rally / description, needs, Post
    ui.officer = W.Card(page)
    ui.officer:SetPoint("TOPLEFT", 0, -28)
    ui.officer:SetPoint("RIGHT", page, "RIGHT", -4, 0)
    ui.officer:SetHeight(122)
    local f = ui.officer
    local h = W.Header(f, "New event")
    h:SetPoint("TOPLEFT", 8, -6)
    local title = W.EditBox(f, 250, nil, "Event title, e.g. Molten Core")
    title:SetPoint("TOPLEFT", 64, -28)
    local tl = W.Label(f, C.dim .. "Title|r", "GameFontHighlightSmall")
    tl:SetPoint("RIGHT", title, "LEFT", -8, 0)
    local kind = W.Cycle(f, 108, KINDS, function() return ui.kind end, function(v) ui.kind = v end, "Type: ")
    kind:SetPoint("LEFT", title, "RIGHT", 10, 0)
    local needBoxes = {}
    local size = W.Cycle(f, 100, SIZES, function() return ui.size end, function(v)
        ui.size = v
        local d = NEED_FOR[v] or { 0, 0, 0, 0 }
        for i = 1, 4 do ui.need[i] = d[i]; needBoxes[i]:SetText(d[i] > 0 and tostring(d[i]) or "") end
    end, "Size: ")
    size:SetPoint("LEFT", kind, "RIGHT", 6, 0)
    size.tipTitle = "Group size; fills in how many tanks, healers, melee and ranged are needed"
    local cal = W.Check(f, "Guild Calendar", function() return db.calendar ~= false end, function(v) db.calendar = v end)
    cal:SetPoint("LEFT", size, "RIGHT", 10, 0)
    cal.label:SetFontObject(GameFontHighlightSmall)
    cal.tip = "Also put the event on the in-game Guild Calendar (your guild rank must be able to add guild events)."
    ui.calendarCheck = cal

    -- when: a day list and hour : minute AM/PM boxes (your local time)
    local when = W.WhenPicker(f)
    when:SetPoint("TOPLEFT", 64, -58)
    ui.when = when
    local wl = W.Label(f, C.dim .. "Starts|r", "GameFontHighlightSmall")
    wl:SetPoint("RIGHT", when, "LEFT", -8, 0)
    local tz = W.Label(f, C.dim .. "your time|r", "GameFontHighlightSmall")
    tz:SetPoint("LEFT", when, "RIGHT", 8, 0)

    local desc = W.EditBox(f, 250, nil, "Description (optional)")
    desc:SetPoint("TOPLEFT", 64, -88)
    local dl = W.Label(f, C.dim .. "About|r", "GameFontHighlightSmall")
    dl:SetPoint("RIGHT", desc, "LEFT", -8, 0)
    local nl = W.Label(f, C.dim .. "Needs|r", "GameFontHighlightSmall")
    nl:SetPoint("LEFT", desc, "RIGHT", 10, 0)
    local prev = nl
    for i, role in ipairs({ "T", "H", "M", "R" }) do
        local icon = W.Label(f, W.RoleIcon(role, 14))
        icon:SetPoint("LEFT", prev, "RIGHT", i == 1 and 6 or 8, 0)
        local b = W.EditBox(f, 30, function(t) ui.need[i] = tonumber(t) or 0 end)
        b:SetPoint("LEFT", icon, "RIGHT", 3, 0)
        if b.SetNumeric then b:SetNumeric(true) end
        if b.SetMaxLetters then b:SetMaxLetters(2) end
        needBoxes[i] = b
        prev = b
    end
    local weekly = W.Check(f, "Weekly", function() return ui.weekly end, function(v) ui.weekly = v end)
    weekly:SetPoint("LEFT", tz, "RIGHT", 18, 0)
    weekly.tip = "Post it again for the same day and time every week."
    local rally = W.Check(f, "Rally here", function() return ui.rally end, function(v) ui.rally = v end)
    rally:SetPoint("LEFT", weekly, "RIGHT", 58, 0)
    rally.tip = "Put a rally point on everyone's map where you stand now."
    local post = W.Button(f, "Post", 72, function()
        for i = 1, 4 do ui.need[i] = tonumber(needBoxes[i]:GetText()) or 0 end
        local at, err = when:GetTime()
        if not at then return M:Print("Check the start time: " .. tostring(err) .. ".") end
        if at < GetServerTime() - 60 then return M:Print("That start time has already passed. Pick a later day or time.") end
        local ev = M:Create(title:GetText(), at, { kind = ui.kind, desc = desc:GetText(), size = ui.size,
                                                   need = ui.need, weekly = ui.weekly, rally = ui.rally })
        if ev then
            title:SetText(""); desc:SetText("")
            ui.formOpen = false
            refreshPage()
        end
    end)
    post:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 8)
    ui.postBtn, ui.titleBox = post, title

    -- Two lines an event: when and title (your group and the rally point on the
    -- right); under it a button for each role that also shows its count.
    ui.list = W.List(page, 60, function(row)
        row.info = W.Label(row, "")
        row.info:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -7)
        row.info:SetWordWrap(false)
        row.text = W.Label(row, "")
        row.text:SetPoint("TOPLEFT", 6, -7)
        row.text:SetPoint("RIGHT", row.info, "LEFT", -10, 0)
        row.text:SetWordWrap(false)
        row.slots = {}
        for i, role in ipairs({ "T", "H", "M", "R" }) do
            local b = roleSlot(row, role)
            b:SetPoint("BOTTOMLEFT", 6 + (i - 1) * (SLOT_W + 4), 6)
            row.slots[role] = b
        end
        row.no = W.Button(row, "Leave", 62)   -- room for the whole word
        row.no:SetPoint("LEFT", row.slots.R, "RIGHT", 8, 0)
        row.del = W.Button(row, "Delete", 62)
        row.del:SetPoint("BOTTOMRIGHT", -4, 7)
    end, function(row, ev)
        row.ev = ev
        local mine = ev.signups[R:GetPlayerGUID() or ""]
        local rep = (ev.weekly or ev.series) and (C.dim .. " (weekly)|r") or ""
        local prac = ev.practice and (C.dim .. " [practice]|r") or ""
        row.text:SetText(("%s%s|r  %s%s%s"):format(C.gold, whenText(ev.at), ev.title, rep, prac))
        local info = {}
        local group = mine and myGroupText(ev):match("%((.-)%)")
        for _, t in ipairs({ damageText(ev), group and (C.good .. "You: " .. group .. "|r") or "", (rallyText(ev):gsub("  ", "", 1)) }) do
            if t ~= "" then info[#info + 1] = t end
        end
        row.info:SetText(table.concat(info, "   "))
        row.tip = eventTooltip(ev)
        local by, n = {}, counts(ev)
        for _, c in ipairs(roleCounts(ev)) do by[c.role] = c end
        for role, b in pairs(row.slots) do b:Set(by[role] or { have = n[role] }, mine ~= nil and mine.role == role) end
        row.no:SetScript("OnClick", function() M:SignUp(ev.id, nil) end)
        row.del:SetScript("OnClick", function() M:Delete(ev.id) end)
        row.no:SetShown(mine ~= nil)
        row.del:SetShown(canManage(ev) and true or false)
    end)
    ui.list:SetEmptyText("No upcoming events yet. Officers (and the ranks they allow) post raid nights, PvP pushes and leveling groups here, for every RUIN guild.")

    local foot = W.Label(page, C.dim .. "Press a role to sign up. Hover an event for details and who's coming. Times are your local time.|r", "GameFontHighlightSmall")
    foot:SetPoint("BOTTOMLEFT", 0, 2)
    foot:SetPoint("RIGHT", page, "RIGHT", -6, 0)
end

local function layoutEvents()
    local can = canPost()
    if not can then ui.formOpen = false end
    ui.newBtn:SetShown(can)
    ui.newBtn:SetText(ui.formOpen and "Close" or "New event")
    ui.practiceCheck:ClearAllPoints()
    if can then
        ui.practiceCheck:SetPoint("RIGHT", ui.newBtn, "LEFT", -96, 0)
    else
        ui.practiceCheck:SetPoint("TOPRIGHT", ui.eventsPage, "TOPRIGHT", -96, 0)
    end
    ui.practiceCheck:SetShown(not R:IsOfficer() or db.practice)
    ui.officer:SetShown(ui.formOpen)
    ui.list.frame:ClearAllPoints()
    ui.list.frame:SetPoint("TOPLEFT", 0, ui.formOpen and -160 or -30)
    ui.list.frame:SetPoint("BOTTOMRIGHT", ui.eventsPage, "BOTTOMRIGHT", -24, 22)
end

-- Events the Roster, Reserves and Loot pages can show: upcoming,
-- and those that started in the last hours (loot notes and reports come after).
local function pickable()
    local items, now = {}, GetServerTime()
    for _, ev in pairs(db.events) do
        if ev.at + KEEP_AFTER > now or (ev.aar and ev.at + 7 * 86400 > now) then items[#items + 1] = ev end
    end
    table.sort(items, function(a, b) return a.at < b.at end)
    return items
end

-- Pick which event the Roster, Reserves and Loot pages show.
local function pickedEvent()
    local items = pickable()
    if #items == 0 then return nil, items end
    for _, ev in ipairs(items) do if ev.id == ui.picked then return ev, items end end
    ui.picked = items[1].id
    return items[1], items
end

local function eventPicker(page, onChange)
    local b = W.MarkChoice(W.Button(page, "", 300, nil))
    b.tipTitle = "Which event"
    local byId = {}
    W.AttachMenu(b, { width = 300,
        items = function()
            local _, items = pickedEvent()
            local ids = {}
            byId = {}
            for _, ev in ipairs(items or {}) do ids[#ids + 1] = ev.id; byId[ev.id] = ev end
            return ids
        end,
        label = function(id) local ev = byId[id]; return ev and (ev.title .. "  ·  " .. dayClock(ev.at)) or tostring(id) end,
        current = function() return ui.picked end, pick = function(id) ui.picked = id; onChange() end })
    b.Refresh = function()
        local ev = pickedEvent()
        b:SetText(ev and (ev.title .. "  ·  " .. dayClock(ev.at)) or "No upcoming events")
    end
    return b
end

-- Roster sub-page: up to eight groups of five plus the bench.
local function buildRoster(page)
    local h = W.Header(page, "Event")
    h:SetPoint("TOPLEFT", 0, -2)
    ui.rosterPick = eventPicker(page, function() refreshPage() end)
    ui.rosterPick:SetPoint("TOPLEFT", 50, 2)
    ui.autoBtn = W.Button(page, "Auto-fill", 90, function() if ui.picked then M:AutoRoster(ui.picked) end end)
    ui.autoBtn:SetPoint("LEFT", ui.rosterPick, "RIGHT", 8, 0)
    ui.sendBtn = W.Button(page, "Send roster", 100, function() if ui.picked then M:PublishRoster(ui.picked) end end)
    ui.sendBtn:SetPoint("LEFT", ui.autoBtn, "RIGHT", 4, 0)

    ui.groups = {}
    for i = 1, 8 do
        local card = W.Card(page)
        card:SetSize(166, 112)
        local col, rowN = (i - 1) % 4, math.floor((i - 1) / 4)
        card:SetPoint("TOPLEFT", col * 172, -34 - rowN * 118)
        card.title = W.Label(card, C.gold .. "Group " .. i .. "|r", "GameFontNormalSmall")
        card.title:SetPoint("TOPLEFT", 6, -4)
        card.slots = {}
        for j = 1, 5 do
            local b = CreateFrame("Button", nil, card)
            b:SetSize(156, 17)
            b:SetPoint("TOPLEFT", 5, -4 - j * 18)
            b.text = W.Label(b, "", "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 2, 0)
            b.text:SetPoint("RIGHT", b, "RIGHT", 0, 0)
            b.text:SetWordWrap(false)
            card.slots[j] = b
        end
        ui.groups[i] = card
    end
    local bh = W.Header(page, "Bench")
    bh:SetPoint("TOPLEFT", 0, -276)
    ui.bench = W.Label(page, "", "GameFontHighlightSmall")
    ui.bench:SetPoint("TOPLEFT", 0, -300)
    ui.bench:SetPoint("RIGHT", page, "RIGHT", -6, 0)
    ui.bench:SetJustifyV("TOP")
    ui.rosterHint = W.Label(page, "", "GameFontHighlightSmall")
    ui.rosterHint:SetPoint("BOTTOMLEFT", 0, 2)
    ui.rosterHint:SetPoint("RIGHT", page, "RIGHT", -6, 0)
end

local function refreshRoster()
    local ev = pickedEvent()
    ui.rosterPick.Refresh()
    local officer = canManage(ev)
    ui.autoBtn:SetShown(officer and ev ~= nil)
    ui.sendBtn:SetShown(officer and ev ~= nil and ev.roster ~= nil)
    for i, card in ipairs(ui.groups) do
        card:SetShown(ev ~= nil and i <= groupCount(ev))
        for _, b in ipairs(card.slots) do b.text:SetText(""); b:SetScript("OnClick", nil) end
    end
    if not ev then
        ui.bench:SetText("")
        ui.rosterHint:SetText(C.dim .. "No upcoming events.|r")
        return
    end
    local used, bench, unplaced = {}, {}, {}
    for _, e in ipairs(sortedSignups(ev)) do
        local g = ev.roster and ev.roster[e.g]
        local label = W.RoleIcon(e.s.role) .. " " .. W.ClassName(e.s.n, e.s.c)
        if g and g > 0 and ui.groups[g] then
            used[g] = (used[g] or 0) + 1
            local b = ui.groups[g].slots[used[g]]
            if b then
                b.text:SetText(label)
                if officer then b:SetScript("OnClick", function() M:CycleGroup(ev.id, e.g) end) end
            end
        elseif g == 0 then
            bench[#bench + 1] = label
        else
            unplaced[#unplaced + 1] = label
        end
    end
    local benchText = #bench > 0 and table.concat(bench, "   ") or (C.dim .. "Nobody on the bench.|r")
    if #unplaced > 0 then benchText = benchText .. "\n" .. C.dim .. "Not placed yet: |r" .. table.concat(unplaced, "   ") end
    ui.bench:SetText(benchText)
    ui.rosterHint:SetText(C.dim .. (officer and "Auto-fill places sign-ups by role; click a name to move it to the next group or the bench, then Send roster."
        or "Officers arrange the groups. You get an alert with your group when they send the roster.") .. "|r")
end

-- Reserves sub-page: your soft reserve and everyone's, with clashes counted.
local function buildReserves(page)
    local h = W.Header(page, "Event")
    h:SetPoint("TOPLEFT", 0, -2)
    ui.srPick = eventPicker(page, function() refreshPage() end)
    ui.srPick:SetPoint("TOPLEFT", 50, 2)

    local card = W.Card(page)
    card:SetPoint("TOPLEFT", 0, -34)
    card:SetPoint("RIGHT", page, "RIGHT", -4, 0)
    card:SetHeight(52)
    local lbl = W.Label(card, C.gold .. "Your soft reserve|r", "GameFontNormalSmall")
    lbl:SetPoint("TOPLEFT", 8, -6)
    ui.srBox = W.EditBox(card, 300)
    ui.srBox:SetPoint("TOPLEFT", 12, -24)
    local save = W.Button(card, "Reserve", 80, function() if ui.picked then M:Reserve(ui.picked, ui.srBox:GetText()) end end)
    save:SetPoint("LEFT", ui.srBox, "RIGHT", 8, 0)
    local clear = W.Button(card, "Clear", 60, function() if ui.picked then ui.srBox:SetText(""); M:Reserve(ui.picked, "") end end)
    clear:SetPoint("LEFT", save, "RIGHT", 4, 0)
    local hint = W.Label(card, C.dim .. "Shift-click an item, or type its name|r", "GameFontHighlightSmall")
    hint:SetPoint("LEFT", clear, "RIGHT", 8, 0)

    local h2 = W.Header(page, "Reserved by RUIN")
    h2:SetPoint("TOPLEFT", 0, -96)
    ui.srList = W.List(page, 22, function(row)
        row.text = W.Label(row, "")
        row.text:SetPoint("LEFT", 4, 0)
        row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.text:SetWordWrap(false)
    end, function(row, e)
        local clash = e.clash > 1 and (C.bad .. "  ·  " .. e.clash .. " reserves|r") or ""
        row.text:SetText(e.item .. "  " .. W.RoleIcon(e.role) .. " " .. W.ClassName(e.name, e.class) .. clash)
        row.link = e.item:match("|H(item:[^|]+)|h")
    end)
    ui.srList:SetEmptyText("No reserves yet for this event.")
    ui.srList.frame:SetPoint("TOPLEFT", 0, -114)
    ui.srList.frame:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -24, 0)

    -- Shift-clicking an item while the reserve box has focus drops its link in.
    local function insert(link)
        if ui.srBox and ui.srBox:HasFocus() and type(link) == "string" then ui.srBox:SetText(link) end
    end
    if ChatEdit_InsertLink then pcall(hooksecurefunc, "ChatEdit_InsertLink", insert) end
    if ChatFrameUtil and ChatFrameUtil.InsertLink then pcall(hooksecurefunc, ChatFrameUtil, "InsertLink", insert) end
end

local function refreshReserves()
    local ev = pickedEvent()
    ui.srPick.Refresh()
    local items = {}
    if ev then
        local byItem = {}
        for _, e in ipairs(sortedSignups(ev)) do
            if e.s.sr then
                local key = (e.s.sr:match("item:(%d+)") or e.s.sr:lower())
                byItem[key] = (byItem[key] or 0) + 1
                items[#items + 1] = { item = e.s.sr, key = key, name = e.s.n, class = e.s.c, role = e.s.role }
            end
        end
        for _, it in ipairs(items) do it.clash = byItem[it.key] end
        table.sort(items, function(a, b) if a.key ~= b.key then return a.key < b.key end return a.name < b.name end)
        local mine = ev.signups[R:GetPlayerGUID() or ""]
        if ui.srBox and not ui.srBox:HasFocus() then ui.srBox:SetText(mine and mine.sr or "") end
    end
    ui.srList:SetItems(items)
end

-- For Loot, Attendance and Raids (M.Internals for other addons).
local internals = {
    db = function() return db end,
    canManage = function(ev) return canManage(ev) end,
    changed = function() changed() end,
    eventPicker = function(page, onChange) return eventPicker(page, onChange) end,
    pickedEvent = function() return pickedEvent() end,
    sortedSignups = function(ev) return sortedSignups(ev) end,
}
ns.MusterInternals = internals
M.Internals = internals

-- Four tabs: Events (post and sign up), Plan (the picked event's raid groups
-- and readiness), Loot (soft reserves, drops, wishlist, attendance) and
-- Sightings (world bosses, rares, buffs).
local TABS = { "Events", "Plan", "Loot", "Sightings" }
local SUBS = { Plan = { "Groups", "Readiness" }, Loot = { "Reserves", "Drops", "Wishlist", "Attendance" } }
local function tabIndex(name) for i, n in ipairs(TABS) do if n == name then return i end end end
local sub = {}           -- top tab name -> its own sub-tabs

local function buildPage(panel)
    ui.panel = panel
    ui.tabs = W.SubTabs(panel, TABS, function() refreshPage() end)
    ui.eventsPage = ui.tabs.pages[tabIndex("Events")]
    buildEvents(ui.eventsPage)
    for name, names in pairs(SUBS) do
        sub[name] = W.SubTabs(ui.tabs.pages[tabIndex(name)], names, function() refreshPage() end)
    end
    buildRoster(sub.Plan.pages[1])
    if ns.Raids then ns.Raids.BuildReadiness(sub.Plan.pages[2]) end
    buildReserves(sub.Loot.pages[1])
    ns.Loot.Build(sub.Loot.pages[2])
    if ns.Raids then ns.Raids.BuildWishlist(sub.Loot.pages[3]) end
    if ns.Attendance then ns.Attendance.Build(sub.Loot.pages[4]) end
    ns.World.BuildSightings(ui.tabs.pages[tabIndex("Sightings")])
    for _, st in pairs(sub) do st:Select(1) end

    refreshPage = function()
        if not ui.panel:IsVisible() then return end
        local items = upcoming()
        ui.tabs:SetLabel(tabIndex("Events"), #items > 0 and ("Events (" .. #items .. ")") or "Events")
        local name = TABS[ui.tabs.selected]
        local st = sub[name]
        local page = st and SUBS[name][st.selected or 1]
        if name == "Events" then
            layoutEvents()
            ui.list:SetItems(items)
        elseif page == "Groups" then
            refreshRoster()
        elseif page == "Readiness" then
            ns.Raids.Refresh()
        elseif page == "Wishlist" then
            ns.Raids.RefreshWishlist()
        elseif page == "Attendance" then
            ns.Attendance.Refresh()
        elseif page == "Reserves" then
            refreshReserves()
        elseif page == "Drops" then
            ns.Loot.Refresh()
        elseif name == "Sightings" then
            ns.World.Refresh("sightings")
        end
        local nSight = #ns.World.Active()
        ui.tabs:SetLabel(tabIndex("Sightings"), nSight > 0 and ("Sightings (" .. nSight .. ")") or "Sightings")
    end
    panel:SetScript("OnShow", function() refreshPage() end)
    ui.tabs:Select(1)
end

-- "Events", "Plan", "Groups", "Readiness", "Loot", "Reserves", "Drops", "Wishlist", "Attendance", "Sightings".
-- What moved to RUIN Warfront ("Wanted", "Most Wanted", "Slayers", "Recent", "Bounties") opens there.
local MOVED = { Wanted = "Most Wanted", ["Most Wanted"] = "Most Wanted", Slayers = "Slayers", Recent = "Recent", Bounties = "Bounties" }
function M:SelectSubTab(name)
    if MOVED[name] then
        local wf = R:GetModule("Warfront")
        if wf and wf.Open then return wf:Open(MOVED[name]) end
        return self:Print("Most Wanted and bounties moved to RUIN Warfront. Install RUIN Warfront to use them.")
    end
    if not ui.tabs then return end
    local i = tabIndex(name)
    if i then return ui.tabs:Select(i) end
    for top, names in pairs(SUBS) do
        for j, n in ipairs(names) do
            if n == name then ui.tabs:Select(tabIndex(top)); sub[top]:Select(j); return end
        end
    end
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
function M:OnEnable()
    if type(RUIN_MusterDB) ~= "table" then RUIN_MusterDB = {} end
    db = RUIN_MusterDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end

    self:Listen("EVENT", "OnEvent")
    self:Listen("SIGN", "OnSign")
    self:Listen("DELETE", "OnDelete")
    self:Listen("ROSTER", "OnRoster")
    self:Listen("ASK", "OnAsk")
    self:AddTab("Muster", buildPage)
    ns.World.Init(self, db, function() refreshPage() end)
    ns.Loot.Init(self, internals, db)
    if ns.Attendance then ns.Attendance.Init(self, internals, db) end
    if ns.Raids then ns.Raids.Init(self, internals, db) end
    self.Raids = ns.Raids      -- for RUIN Core's weekly recap

    R:Subscribe("CHANNELS_CHANGED", function()
        C_Timer.After(6, function() if R:IsConnected() then self:Send("ASK", {}, "ORG") end end)
    end)
    C_Timer.NewTicker(30, tick)
    -- the calendar turns an event down after the fact (rank, a full calendar...)
    self:RegisterEvent("CALENDAR_UPDATE_ERROR", function(_, msg)
        if M.calendarAt and GetTime() - M.calendarAt < 10 then
            M.calendarAt = nil
            M:Print("The Guild Calendar didn't take the event" .. (type(msg) == "string" and msg ~= "" and (": " .. msg) or "") .. ".")
        end
    end)
end

function RUIN_Muster_Open() M:OpenTab() end
BINDING_HEADER_RUIN_MUSTER = "RUIN Muster"
BINDING_NAME_RUIN_MUSTER_OPEN = "Open Muster"

-- What moved to RUIN Warfront: /muster bounty|claim|confirm|wanted go there.
local function toWarfront(cmd)
    if SlashCmdList.RUINWARFRONT then return SlashCmdList.RUINWARFRONT(cmd) end
    M:Print("Most Wanted, bounties and enemy sightings moved to RUIN Warfront. Install RUIN Warfront to use them.")
end
M.ToWarfront = toWarfront

-- /muster [spot boss|rare|buff|other [detail] | loot | practice | rally <name> | pins | attendance | remind]
SLASH_RUINMUSTER1 = "/muster"
SlashCmdList.RUINMUSTER = function(input)
    input = input or ""
    local cmd, rest = input:match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    if cmd == "practice" then
        M:SetPractice(not db.practice)
    elseif cmd == "rally" then
        M:Rally(rest)
    elseif cmd == "bounty" or cmd == "claim" or cmd == "confirm" or cmd == "wanted" then
        toWarfront(input)
    elseif cmd == "spot" then
        ns.World.Slash(rest)
    elseif cmd == "timer" or cmd == "timers" then
        if SlashCmdList.RUINFINDER then
            SlashCmdList.RUINFINDER("timer " .. rest)
        else
            M:Print("World boss and buff timers moved to RUIN Finder (Finder > Timers). Install RUIN Finder 0.4.1 or later.")
        end
    elseif cmd == "loot" then
        M:OpenTab()
        M:SelectSubTab("Drops")
    elseif cmd == "remind" and ns.Attendance then
        db.remind = db.remind == false
        M:Print("Reminders before events you signed up for: " .. (db.remind and "on" or "off"))
    elseif cmd == "attendance" then
        M:OpenTab(); M:SelectSubTab("Attendance")
    elseif cmd == "pins" then
        db.pins = not db.pins
        updatePins()
        M:Print("Rally pins " .. (db.pins and "on." or "off."))
    else
        M:OpenTab()
    end
end
