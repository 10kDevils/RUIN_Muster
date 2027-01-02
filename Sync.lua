-- RUIN Muster: Sync to Discord
-- The RUIN Platform's Scribe uploads Muster's events to the org's Discord,
-- but it can only read what the game has saved, and WoW saves addon data
-- only on a reload, logout or exit. For players who run a Scribe
-- (/event scribe), a small movable button appears whenever the events,
-- sign-ups or rosters held here differ from what was last saved; one click
-- reloads the UI, which saves them for the Scribe. Addons can't reload by
-- themselves, so it always takes the click (or /event sync).
-- Kept in its own file so it needs nothing from Muster.lua beyond RUIN_MusterDB.
local ADDON, ns = ...
local R = RUIN_API
if not R or not ns.Muster then return end
local W = R.Widgets
local M = ns.Muster

local KEEP_AFTER = 6 * 3600      -- Muster drops an event this long after its start: not worth a sync
local CHECK_EVERY = 5
local NUDGE_EVERY = 10 * 60      -- at most one "waiting for Discord" toast per 10 minutes

local S = {}
ns.Sync = S

local function db() return type(RUIN_MusterDB) == "table" and RUIN_MusterDB or nil end

local function settings()
    local d = db()
    if not d then return nil end
    if type(d.sync) ~= "table" then d.sync = {} end
    return d.sync
end

-- What the Scribe would send for each event, as one string per event id.
-- Practice events and events that have ended are left out, as the Scribe
-- and the Discord channel leave them out.
-- One event as the Scribe would send it (nil for practice or finished events).
local function entryFor(ev, now)
    if type(ev) ~= "table" or ev.practice or type(ev.at) ~= "number" or ev.at + KEEP_AFTER <= now then return nil end
    local parts = {}
    if type(ev.signups) == "table" then
        for guid, s in pairs(ev.signups) do
            if type(s) == "table" and s.role then
                parts[#parts + 1] = tostring(guid) .. ":" .. tostring(s.role) .. ":" .. tostring(s.t or 0) .. ":" .. tostring(s.sr or "")
            end
        end
    end
    table.sort(parts)
    return tostring(ev.t or 0) .. "/" .. tostring(ev.rosterT or 0) .. "/" .. table.concat(parts, ",")
end

S.EntryFor = entryFor

function S.Snapshot()
    local d, out = db(), {}
    if not d or type(d.events) ~= "table" then return out end
    local now = GetServerTime()
    for id, ev in pairs(d.events) do
        local e = entryFor(ev, now)
        if e then out[tostring(id)] = e end
    end
    return out
end

-- A change that came from Discord is already in Discord: don't ask for a
-- sync because of it. (If the event had other changes waiting, those still count.)
function S.FromDiscord(id, before, ev)
    if S.saved and S.saved[tostring(id)] == before then
        S.saved[tostring(id)] = entryFor(ev, GetServerTime())
    end
end

-- How many events were added, changed or removed since the last save.
function S.Pending()
    if not S.saved then return 0 end
    local now, n = S.Snapshot(), 0
    for id, v in pairs(now) do if S.saved[id] ~= v then n = n + 1 end end
    for id in pairs(S.saved) do if now[id] == nil then n = n + 1 end end
    return n
end

function S.IsOn()
    local s = settings()
    return s ~= nil and s.on == true
end

function S.Sync()
    if InCombatLockdown and InCombatLockdown() then
        M:Print("Sync after combat: it reloads your UI.")
        return false
    end
    ReloadUI()
    return true
end

---------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------
local frame, button

local function build()
    if frame then return end
    frame = W.HudFrame("RUIN_MusterSyncFrame", "Muster", settings(), "pos", { "TOP", UIParent, "TOP", 0, -150 })
    frame:SetSize(176, 34)
    button = W.Button(frame, "Sync to Discord", 164, function() S.Sync() end)
    button:SetPoint("CENTER", 0, 0)
    button.tip = "Saves RUIN so your RUIN Scribe can post the latest events and sign-ups to the org's Discord. "
        .. "Reloads your UI (a few seconds). Drag the edge to move it; /event scribe turns it off."
    frame:Hide()
end

local lastNudge = 0
function S.Refresh()
    if not S.IsOn() then
        if frame then frame:Hide() end
        return
    end
    local n = S.Pending()
    if n == 0 then
        if frame then frame:Hide() end
        return
    end
    build()
    button:SetText(("Sync to Discord (%d)"):format(n))
    if not frame:IsShown() then
        frame:Show()
        local now = GetTime()
        if now - lastNudge > NUDGE_EVERY then
            lastNudge = now
            M:Toast(("%d Muster change%s waiting for Discord: press Sync to Discord when it suits you."):format(n, n == 1 and "" or "s"))
        end
    end
end

function S.SetOn(on)
    local s = settings()
    if not s then return end
    s.on = on and true or nil
    if on then
        M:Print("Scribe mode on: a Sync to Discord button appears when events or sign-ups change, "
            .. "so your RUIN Scribe can post them. /event scribe again turns it off.")
    else
        M:Print("Scribe mode off.")
    end
    S.Refresh()
end

---------------------------------------------------------------------------
-- Start-up: remember what the game loaded from disk, then keep checking
---------------------------------------------------------------------------
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == ADDON then
        -- saved data has just been read from disk: that is what the Scribe sees
        S.saved = S.Snapshot()
    elseif event == "PLAYER_LOGIN" then
        self:UnregisterAllEvents()
        C_Timer.NewTicker(CHECK_EVERY, function()
            if not S.saved and db() then S.saved = S.Snapshot() end
            S.Refresh()
        end)
    end
end)

---------------------------------------------------------------------------
-- Sync to Discord: no program needed. Every upcoming event goes into one
-- code; an officer pastes it into /event sync in Discord and RUIN Herald
-- updates the event posts. The code carries the whole list, so events
-- deleted here disappear from Discord too.
--   RUIN-DISCORD1:<base64 of LZW-compressed serialized payload>.<djb2 hash>
-- payload = { v = 1, t = export time, by = who, e = { event, ... } }
-- event   = { id, title, kind, at, t, by, gu, desc, size, weekly (1/0), need,
--             rally zone, signups { [guid] = { name, class, role, t, reserve } },
--             roster { [guid] = group }, rosterT, poster's character ID,
--             needDps { melee, ranged }, series, week }
-- payload.l = link claims, payload.sn = events made in Discord this Muster added
-- The RUIN Platform's Worker reads it (worker/src/code.js).
---------------------------------------------------------------------------
local CODE_PREFIX = "RUIN-DISCORD1:"
local PART_SIZE = 3900           -- Discord's paste boxes hold 4000 characters each
local MAX_PARTS = 5              -- and /event sync has five of them

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64(data)
    local out = {}
    for i = 1, #data, 3 do
        local a, b, c = data:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local function ch(k) return B64:sub(k + 1, k + 1) end
        out[#out + 1] = ch(math.floor(n / 262144) % 64) .. ch(math.floor(n / 4096) % 64)
            .. (b and ch(math.floor(n / 64) % 64) or "=") .. (c and ch(n % 64) or "=")
    end
    return table.concat(out)
end

local HEX = "0123456789abcdef"
local function djb2(str)
    local h = 5381
    for i = 1, #str do h = (h * 33 + str:byte(i)) % 4294967296 end
    local out = {}
    for i = 8, 1, -1 do
        local d = h % 16
        out[i] = HEX:sub(d + 1, d + 1)
        h = math.floor(h / 16)
    end
    return table.concat(out)
end

-- Same format as RUIN Core's serializer (Util.lua), kept here so the code
-- doesn't depend on Core's internals.
local function serialize(v, out)
    local t = type(v)
    if t == "string" then out[#out + 1] = "s" .. #v .. ":" .. v
    elseif t == "number" then out[#out + 1] = "n" .. tostring(v) .. ";"
    elseif t == "boolean" then out[#out + 1] = v and "T" or "F"
    elseif t == "table" then
        out[#out + 1] = "{"
        for k, val in pairs(v) do
            local kt, vt = type(k), type(val)
            if (kt == "string" or kt == "number") and (vt == "string" or vt == "number" or vt == "boolean" or vt == "table") then
                serialize(k, out); serialize(val, out)
            end
        end
        out[#out + 1] = "}"
    end
    return out
end

-- LZW over bytes. The j-th code is written in max(9, bits for 256 + j) bits
-- (at most 16), least significant bit first; the Worker mirrors this.
local function bitsFor(n)
    local b = 0
    while n > 0 do b = b + 1; n = math.floor(n / 2) end
    return b
end

local function lzw(s)
    local dict, size = {}, 256
    for i = 0, 255 do dict[string.char(i)] = i end
    local out, acc, nbits, j = {}, 0, 0, 0
    local function emit(code)
        j = j + 1
        local width = math.min(16, math.max(9, bitsFor(256 + j)))
        acc = acc + code * 2 ^ nbits
        nbits = nbits + width
        while nbits >= 8 do
            out[#out + 1] = string.char(acc % 256)
            acc = math.floor(acc / 256)
            nbits = nbits - 8
        end
    end
    local w = ""
    for i = 1, #s do
        local c = s:sub(i, i)
        local wc = w .. c
        if dict[wc] then
            w = wc
        else
            emit(dict[w])
            if size < 65536 then dict[wc] = size; size = size + 1 end
            w = c
        end
    end
    if w ~= "" then emit(dict[w]) end
    if nbits > 0 then out[#out + 1] = string.char(acc % 256) end
    return table.concat(out)
end
S.lzw = lzw  -- for tests

function S.Payload()
    local d, list = db(), {}
    local now = GetServerTime()
    if d and type(d.events) == "table" then
        for _, ev in pairs(d.events) do
            if type(ev) == "table" and not ev.practice and type(ev.id) == "string" and type(ev.at) == "number"
               and ev.at + KEEP_AFTER > now then
                local signups = {}
                if type(ev.signups) == "table" then
                    for guid, s in pairs(ev.signups) do
                        if type(s) == "table" and s.role then
                            signups[tostring(guid)] = { s.n or "?", s.c or "", s.role, tonumber(s.t) or 0, s.sr }
                        end
                    end
                end
                list[#list + 1] = { ev.id, ev.title or "?", ev.kind or "Raid", ev.at, tonumber(ev.t) or 0, ev.by, ev.gu,
                    ev.desc, tonumber(ev.size), ev.weekly and 1 or 0, type(ev.need) == "table" and ev.need or nil,
                    type(ev.rally) == "table" and ev.rally.zone or nil, signups,
                    type(ev.roster) == "table" and ev.roster or nil, tonumber(ev.rosterT), type(ev.bg) == "string" and ev.bg or nil,
                    type(ev.needDps) == "table" and ev.needDps or nil,
                    type(ev.series) == "string" and ev.series or nil, tonumber(ev.week) }
            end
        end
    end
    local name, realm = UnitName("player")
    realm = realm or (GetRealmName and GetRealmName()) or ""
    local by = name or "?"
    if realm ~= "" then by = by .. "-" .. (realm:gsub("%s", "")) end
    local links = {}
    for code, c in pairs(type(d and d.linkClaims) == "table" and d.linkClaims or {}) do
        if type(c) == "table" then links[#links + 1] = { code, c.n, c.g, c.c, c.gu, c.t } end
    end
    -- events made in Discord that this Muster added (discordSeen): RUIN Herald
    -- then knows the game has them, so one missing from the list was deleted
    local seen = {}
    for id in pairs(type(d and d.discordSeen) == "table" and d.discordSeen or {}) do
        if type(id) == "string" then seen[#seen + 1] = id end
    end
    table.sort(seen)
    return { v = 1, t = now, by = by, e = list, l = #links > 0 and links or nil, sn = #seen > 0 and seen or nil }, #list
end

-- The code, split into parts that fit Discord's paste boxes.
function S.DiscordCode()
    local payload, n = S.Payload()
    local body = b64(lzw(table.concat(serialize(payload, {}))))
    local code = CODE_PREFIX .. body .. "." .. djb2(body)
    local parts = {}
    for i = 1, #code, PART_SIZE do parts[#parts + 1] = code:sub(i, i + PART_SIZE - 1) end
    return parts, n
end

function S.CopyForDiscord()
    local parts, n = S.DiscordCode()
    if #parts > MAX_PARTS then
        M:Print(("Too many events for one Discord sync (%d). Delete some finished ones and try again."):format(n))
        return
    end
    local function show(i)
        local last = i == #parts
        local title = #parts > 1 and ("Sync to Discord (%d of %d)"):format(i, #parts) or "Sync to Discord"
        local hint
        if #parts == 1 then
            hint = ("%d event%s. Ctrl+C, then in Discord type /event sync and paste it in."):format(n, n == 1 and "" or "s")
        else
            hint = ("Ctrl+C, then paste into box %d of /event sync in Discord.%s"):format(i,
                last and " Then submit." or " OK shows the next part.")
        end
        R:ShowText(title, hint, parts[i], function() if not last then show(i + 1) end end, true)
    end
    show(1)
end

-- A button beside the "Upcoming events" heading (Muster.lua calls this when it builds its page).
function S.AttachToEvents(page, heading)
    local b = W.Button(page, "Sync to Discord", 116, function() S.CopyForDiscord() end)
    b:SetPoint("LEFT", heading, "RIGHT", 12, 0)
    b.tip = "Copies every upcoming event into a code. In Discord, type /event sync and paste it, "
        .. "and RUIN Herald updates the event posts. Nothing to install."
    return b
end

---------------------------------------------------------------------------
-- Signing up from Discord
-- In Discord, members click Tank / Healer / DPS / Withdraw on RUIN Herald's
-- event posts. First they link their Discord account to their character:
-- Herald gives a code, they type /event link CODE here, and every RUIN
-- client keeps the claim only if it really came from that character (the
-- game vouches for who sent a message). Scribes and Sync to Discord carry
-- the claims to Herald.
-- The Scribe writes Discord sign-ups into DiscordInbox.lua (in this addon's
-- folder), which the game reads at login and on a reload. An officer's Muster
-- adds them to the events and shares them (DSIGN); other players accept a
-- Discord sign-up only from a verified officer, and only if it's newer than
-- what that player chose in game.
---------------------------------------------------------------------------
local LINK_KEEP = 7 * 86400
local function sameName(a, b) return R.SameName and R:SameName(a, b) or a == b end
local function sane(t) if R.SaneTime then return R:SaneTime(t) end return tonumber(t) end
local function officer(name)
    if R.IsModeratorName then return R:IsModeratorName(name) end
    return R.IsOfficerName and R:IsOfficerName(name) or false
end
local function changed() if ns.MusterInternals then ns.MusterInternals.changed() end end

local function keepClaim(code, n, g, c, gu, t)
    local d = db()
    if not d then return end
    if type(d.linkClaims) ~= "table" then d.linkClaims = {} end
    local now = GetServerTime()
    for k, v in pairs(d.linkClaims) do
        if type(v) ~= "table" or (v.t or 0) < now - LINK_KEEP then d.linkClaims[k] = nil end
    end
    d.linkClaims[code] = { n = n, g = g, c = c, gu = gu, t = t }
end

function S.Link(code)
    code = tostring(code or ""):upper():gsub("[%s%-]", "")
    if not code:match("^[A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9]$") then
        return M:Print("Type the 6-character code RUIN Herald gave you in Discord (/event link there): /event link K7P2QX")
    end
    local p = R:GetPlayer()
    local t = GetServerTime()
    keepClaim(code, p.name, p.guid, p.class, p.guild, t)
    M:Send("LINK", { c = code, n = p.name, g = p.guid, cl = p.class, gu = p.guild, t = t }, "ORG")
    M:Print(("Linking your Discord account to %s. Discord confirms after an officer's RUIN Scribe next syncs (usually within minutes); then the sign-up buttons work for you."):format(p.name))
end

function S.OnLink(_, d, sender)
    if type(d) ~= "table" or type(d.c) ~= "string" or not d.c:match("^[A-Z0-9]+$") or #d.c ~= 6 then return end
    -- only for yourself: the name is the sender's, the GUID theirs
    if not sameName(d.n, sender) or type(d.g) ~= "string" then return end
    if R.GUIDMatches and not R:GUIDMatches(sender, d.g) then return end
    local t = sane(d.t)
    if not t then return end
    keepClaim(d.c, d.n, d.g, type(d.cl) == "string" and d.cl or nil, type(d.gu) == "string" and d.gu or nil, t)
end

-- Put one Discord sign-up into the event if it's newer than what's there.
local function applySignup(ev, g, s)
    local cur = ev.signups[g]
    if cur and (cur.t or 0) >= (s.t or 0) then return false end
    if s.role and type(ev.out) == "table" and (tonumber(ev.out[g]) or 0) >= (s.t or 0) then return false end   -- withdrawn since
    if s.role then
        M.SetSignup(ev, g, { n = s.n, gu = s.gu, c = s.c, role = s.role, t = s.t, sr = cur and cur.sr, d = 1 })
    elseif cur then
        M.SetSignup(ev, g, nil, s.t)
    else
        return false
    end
    return true
end

S.ApplySignup = applySignup

function S.OnDiscordSign(_, d, sender)
    if not officer(sender) then return end                 -- relayed by a verified officer only
    local dbm = db()
    local ev = dbm and type(d) == "table" and type(d.id) == "string" and dbm.events and dbm.events[d.id]
    if not ev or ev.practice or type(d.g) ~= "string" or type(d.s) ~= "table" then return end
    local s = d.s
    s.t = sane(s.t)
    if not s.t or type(s.n) ~= "string" then return end
    if s.role ~= nil and not (M.VALID_ROLE or {})[s.role] then return end
    local before = entryFor(ev, GetServerTime())
    if applySignup(ev, d.g, { n = s.n, gu = s.gu, c = s.c, role = s.role, t = s.t }) then
        S.FromDiscord(d.id, before, ev)
        changed()
    end
end

-- Apply the Scribe's inbox; an officer also shares what was new to the org.
function S.ApplyInbox()
    local inbox = type(RUIN_DiscordInbox) == "table" and RUIN_DiscordInbox.s
    local dbm = db()
    if type(inbox) ~= "table" or not dbm or type(dbm.events) ~= "table" then return 0 end
    local share = R.IsOfficer and R:IsOfficer()
    local n = 0
    for _, e in ipairs(inbox) do
        local ev = type(e) == "table" and type(e.e) == "string" and dbm.events[e.e]
        local role = e.r ~= "X" and e.r or nil
        if ev and not ev.practice and type(e.g) == "string" and type(e.n) == "string" and tonumber(e.t)
           and (role == nil or (M.VALID_ROLE or {})[role]) then
            local s = { n = e.n, gu = e.gu, c = e.c, role = role, t = tonumber(e.t) }
            local before = entryFor(ev, GetServerTime())
            if applySignup(ev, e.g, s) then
                S.FromDiscord(e.e, before, ev)
                n = n + 1
                if share then M:Send("DSIGN", { id = e.e, g = e.g, s = s }, "ORG") end
            end
        end
    end
    if n > 0 then changed() end
    return n
end

-- Events made in Discord (/event create), from the Scribe's inbox. RUIN Herald
-- made each for the member's linked character, so in game it is theirs like
-- any event they post (they, or an officer, can edit or delete it). Only an
-- officer's Muster adds them, since only an officer can share an event that
-- someone else posted. discordSeen remembers each one, so an event deleted in
-- game isn't added again, and (through the Scribe) tells RUIN Herald the
-- game has it. Discord has these already, so they don't light up Sync.
local EVENT_KINDS = { Raid = true, Dungeon = true, PvP = true, Leveling = true, Social = true }
local SEEN_DAYS = 100
local MAX_AHEAD = 90 * 86400

function S.ApplyInboxEvents()
    local list = type(RUIN_DiscordInbox) == "table" and RUIN_DiscordInbox.ev
    local dbm = db()
    if type(list) ~= "table" or not dbm or type(dbm.events) ~= "table" then return 0 end
    local me = R.GetPlayer and R:GetPlayer()
    if not (me and me.name and officer(me.name)) then return 0 end
    if type(dbm.discordSeen) ~= "table" then dbm.discordSeen = {} end
    local seen, now, n = dbm.discordSeen, GetServerTime(), 0
    for id, t in pairs(seen) do
        if type(t) ~= "number" or t < now - SEEN_DAYS * 86400 then seen[id] = nil end
    end
    for _, e in ipairs(list) do
        if type(e) == "table" and type(e.id) == "string" and #e.id <= 48 and e.id:match("^D%x+$") and not seen[e.id]
           and type(e.title) == "string" and e.title ~= "" and type(e.by) == "string" and e.by ~= ""
           and type(e.at) == "number" and e.at > now - KEEP_AFTER and e.at < now + MAX_AHEAD then
            seen[e.id] = now
            if not dbm.events[e.id] then
                local ev = {
                    id = e.id, title = e.title:sub(1, 40), kind = EVENT_KINDS[e.kind] and e.kind or "Raid",
                    at = math.floor(e.at), by = e.by:sub(1, 48),
                    bg = type(e.bg) == "string" and e.bg:match("^Player%-%d+%-%x+$") and e.bg or nil,
                    gu = type(e.gu) == "string" and e.gu ~= "" and e.gu:sub(1, 48) or nil,
                    signups = {}, t = sane(e.t) or now,
                    desc = type(e.desc) == "string" and e.desc:sub(1, 120) or "",
                }
                local size = tonumber(e.size)
                if size and size > 0 then ev.size = size end
                dbm.events[e.id] = ev
                S.FromDiscord(e.id, nil, ev)
                M:Send("EVENT", ev, "ORG", nil, R.PRIORITY and R.PRIORITY.BULK)
                n = n + 1
            end
        end
    end
    if n > 0 then changed() end
    return n
end

-- Events their creators deleted in Discord (/event delete), from the Scribe's
-- inbox. RUIN Herald only lets the member delete events they made, and says
-- which character that is (g, n); this deletes the event only if that
-- character really posted it. Only an officer's Muster acts on them, since
-- the org takes a deletion of someone else's event only from an officer.
function S.ApplyInboxDeletes()
    local list = type(RUIN_DiscordInbox) == "table" and RUIN_DiscordInbox.del
    local dbm = db()
    if type(list) ~= "table" or not dbm or type(dbm.events) ~= "table" then return 0 end
    local me = R.GetPlayer and R:GetPlayer()
    if not (me and me.name and officer(me.name)) then return 0 end
    local n = 0
    for _, d in ipairs(list) do
        local ev = type(d) == "table" and type(d.e) == "string" and dbm.events[d.e]
        if ev and not ev.practice and type(d.g) == "string" and type(d.n) == "string" then
            local theirs
            if type(ev.bg) == "string" and ev.bg ~= "" then theirs = ev.bg == d.g
            else theirs = type(ev.by) == "string" and sameName(ev.by, d.n) end
            if theirs then
                dbm.events[d.e] = nil
                M.NoteDeleted(d.e, ev)
                M:Send("DELETE", { id = d.e }, "ORG")
                n = n + 1
            end
        end
    end
    if n > 0 then changed() end
    return n
end

local listening = false
local starter = CreateFrame("Frame")
starter:RegisterEvent("PLAYER_LOGIN")
starter:SetScript("OnEvent", function()
    if not listening and M.Listen then
        listening = true
        M:Listen("LINK", S.OnLink)
        M:Listen("DSIGN", S.OnDiscordSign)
    end
    -- once Muster has its data and the org channel is up
    local tries = 0
    local function apply()
        tries = tries + 1
        if db() and type(db().events) == "table" and (not R.IsConnected or R:IsConnected()) then
            local e = S.ApplyInboxEvents()           -- events first: sign-ups may be for them
            if e > 0 then M:Print(("Added %d event%s made in Discord."):format(e, e == 1 and "" or "s")) end
            local x = S.ApplyInboxDeletes()
            if x > 0 then M:Print(("Deleted %d event%s their creators deleted in Discord."):format(x, x == 1 and "" or "s")) end
            local n = S.ApplyInbox()
            if n > 0 then M:Print(("Added %d sign-up%s from Discord."):format(n, n == 1 and "" or "s")) end
        elseif tries < 12 then
            C_Timer.After(10, apply)
        end
    end
    C_Timer.After(15, apply)
end)

-- The Discord commands, in game: /event link, /event discord, /event sync,
-- /event scribe and /event help, as in Discord (where they're /event too).
-- /muster link, /muster discord, /muster sync and /muster scribe still work.
local HELP = {
    "|cffd4a017RUIN Muster and Discord|r",
    "  /event link <code> - link your Discord account (get the code with /event link in Discord)",
    "  /event discord - copy the upcoming events for /event sync in Discord",
    "  /event paste - bring in the events from Discord (copy them with Sync to App there)",
    "  /event sync - save now, for your RUIN Scribe (reloads your UI)",
    "  /event scribe - the Sync to Discord button, for players who run a RUIN Scribe",
    "  /muster - open RUIN Muster",
    "  In Discord: /event create, image, delete, link, sync; /herald or /muster lists them",
}
function S.Help() for _, l in ipairs(HELP) do M:Print(l) end end

local function discordCommand(input)
    local cmd = ((input or ""):match("^%s*(%S*)") or ""):lower()
    if cmd == "scribe" then
        S.SetOn(not S.IsOn())
    elseif cmd == "sync" then
        S.Sync()
    elseif cmd == "discord" then
        S.CopyForDiscord()
    elseif cmd == "paste" and ns.AppData then
        ns.AppData.Paste()
    elseif cmd == "link" then
        S.Link((input or ""):match("^%s*%S+%s+(.-)%s*$"))
    else
        return false
    end
    return true
end

local muster = SlashCmdList.RUINMUSTER
SlashCmdList.RUINMUSTER = function(input)
    if discordCommand(input) then return end
    if muster then return muster(input) end
end

SLASH_RUINEVENT1 = "/event"
SlashCmdList.RUINEVENT = function(input)
    if not discordCommand(input) then S.Help() end
end
