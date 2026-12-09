-- RUIN Muster: Sync to Discord
-- The RUIN Platform's Scribe uploads Muster's events to the org's Discord,
-- but it can only read what the game has saved, and WoW saves addon data
-- only on a reload, logout or exit. For players who run a Scribe
-- (/muster scribe), a small movable button appears whenever the events,
-- sign-ups or rosters held here differ from what was last saved; one click
-- reloads the UI, which saves them for the Scribe. Addons can't reload by
-- themselves, so it always takes the click (or /muster sync).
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
function S.Snapshot()
    local d, out = db(), {}
    if not d or type(d.events) ~= "table" then return out end
    local now = GetServerTime()
    for id, ev in pairs(d.events) do
        if type(ev) == "table" and not ev.practice and type(ev.at) == "number" and ev.at + KEEP_AFTER > now then
            local parts = {}
            if type(ev.signups) == "table" then
                for guid, s in pairs(ev.signups) do
                    if type(s) == "table" and s.role then
                        parts[#parts + 1] = tostring(guid) .. ":" .. tostring(s.role) .. ":" .. tostring(s.t or 0) .. ":" .. tostring(s.sr or "")
                    end
                end
            end
            table.sort(parts)
            out[tostring(id)] = tostring(ev.t or 0) .. "/" .. tostring(ev.rosterT or 0) .. "/" .. table.concat(parts, ",")
        end
    end
    return out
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
        .. "Reloads your UI (a few seconds). Drag the edge to move it; /muster scribe turns it off."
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
            .. "so your RUIN Scribe can post them. /muster scribe again turns it off.")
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
-- Copy for Discord: no program needed. Every upcoming event goes into one
-- code; an officer pastes it into /muster sync in Discord and RUIN Herald
-- updates the event posts. The code carries the whole list, so events
-- deleted here disappear from Discord too.
--   RUIN-DISCORD1:<base64 of LZW-compressed serialized payload>.<djb2 hash>
-- payload = { v = 1, t = export time, by = who, e = { event, ... } }
-- event   = { id, title, kind, at, t, by, gu, desc, size, weekly (1/0), need,
--             rally zone, signups { [guid] = { name, class, role, t, reserve } },
--             roster { [guid] = group }, rosterT }
-- The RUIN Platform's Worker reads it (worker/src/code.js).
---------------------------------------------------------------------------
local CODE_PREFIX = "RUIN-DISCORD1:"
local PART_SIZE = 3900           -- Discord's paste boxes hold 4000 characters each
local MAX_PARTS = 5              -- and /muster sync has five of them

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
                    type(ev.roster) == "table" and ev.roster or nil, tonumber(ev.rosterT) }
            end
        end
    end
    local name, realm = UnitName("player")
    realm = realm or (GetRealmName and GetRealmName()) or ""
    local by = name or "?"
    if realm ~= "" then by = by .. "-" .. (realm:gsub("%s", "")) end
    return { v = 1, t = now, by = by, e = list }, #list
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
        local title = #parts > 1 and ("Copy for Discord (%d of %d)"):format(i, #parts) or "Copy for Discord"
        local hint
        if #parts == 1 then
            hint = ("%d event%s. Ctrl+C, then in Discord type /muster sync and paste it in."):format(n, n == 1 and "" or "s")
        else
            hint = ("Ctrl+C, then paste into box %d of /muster sync in Discord.%s"):format(i,
                last and " Then submit." or " OK shows the next part.")
        end
        R:ShowText(title, hint, parts[i], function() if not last then show(i + 1) end end, true)
    end
    show(1)
end

-- A button beside the "Upcoming events" heading (Muster.lua calls this when it builds its page).
function S.AttachToEvents(page, heading)
    local b = W.Button(page, "Copy for Discord", 124, function() S.CopyForDiscord() end)
    b:SetPoint("LEFT", heading, "RIGHT", 12, 0)
    b.tip = "Copies every upcoming event into a code. In Discord, type /muster sync and paste it, "
        .. "and RUIN Herald updates the event posts. Nothing to install."
    return b
end

-- /muster scribe (on/off), /muster sync and /muster discord, beside Muster's own commands
local muster = SlashCmdList.RUINMUSTER
SlashCmdList.RUINMUSTER = function(input)
    local cmd = ((input or ""):match("^%s*(%S*)") or ""):lower()
    if cmd == "scribe" then
        return S.SetOn(not S.IsOn())
    elseif cmd == "sync" then
        return S.Sync()
    elseif cmd == "discord" then
        return S.CopyForDiscord()
    end
    if muster then return muster(input) end
end
