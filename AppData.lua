-- RUIN Muster: Sync from Discord
-- Anyone can copy the events from Discord (Sync to App, on RUIN Herald's
-- upcoming events message) and paste them here. RUIN Herald signs the code,
-- so it counts whoever pastes it: this Muster takes in what's newer and passes
-- it on, and every other Muster checks the signature for itself before it
-- believes any of it, whoever it came from.
--
-- The code is RUIN-APP1:<time>.<hashes>.<signature>.<item>.<item>... with one
-- item per event (worker/src/appdata.js in the RUIN Platform). In game:
--   DHEAD { t, h, s, c }  a snapshot's time, hashes and signature, and which
--                         items the sender is about to send (the changed ones)
--   DITEM { t, i, d }     one item; it counts when its hash is in the header
--   DASK  { a }           "I have the snapshot of this time": after connecting
--   DHAVE { t }           a newer one is here; whoever wants it whispers DWANT
--   DWANT { t, i, h }     the items (and the header) a Muster misses
-- Items go out one at a time, no faster than the org channel carries them.
local ADDON, ns = ...
local R = RUIN_API
if not R or not ns.Muster or not ns.Sync then return end
local W, U = R.Widgets, R.Util
local M, S = ns.Muster, ns.Sync

local A = {}
ns.AppData = A

-- Public keys of the RUIN Heralds whose codes count ("appKey" on a bot's /health).
A.KEYS = {
    "625c316a78d9561e143e75af0bdf541fced032af86d14340005a67d590e6684e",   -- RUIN Herald
}

local READY = (R.apiLevel or 1) >= 16
local MAX_AGE = 7 * 86400          -- RUIN Herald signs again every three days at least
local KEEP_AFTER = 6 * 3600
local MAX_AHEAD = 90 * 86400
local MAX_ITEMS, MAX_ITEM = 101, 21000
local PART = 200                   -- bytes of a message that fit one part, roughly
local KINDS = { Raid = true, Dungeon = true, PvP = true, Leveling = true, Social = true }

local function now() return GetServerTime() end
local function db() return type(RUIN_MusterDB) == "table" and type(RUIN_MusterDB.events) == "table" and RUIN_MusterDB or nil end
local function busy() return InCombatLockdown and InCombatLockdown() and true or false end
local function bulk(kind, data, scope, target) M:Send(kind, data, scope, target, R.PRIORITY and R.PRIORITY.BULK) end

---------------------------------------------------------------------------
-- Reading a code
---------------------------------------------------------------------------
-- LZW as Sync.lua writes it: the j-th code has max(9, bits for 256 + j) bits
-- (at most 16), least significant bit first.
local MAX_PLAIN = 400000
local function unlzw(data)
    local dict, size = {}, 256
    for i = 0, 255 do dict[i] = string.char(i) end
    local out, acc, nbits, j, prev, total = {}, 0, 0, 0, nil, 0
    local width, edge = 9, 512
    for i = 1, #data do
        acc = acc + data:byte(i) * 2 ^ nbits
        nbits = nbits + 8
        if 256 + j + 1 >= edge and width < 16 then width = width + 1; edge = edge * 2 end
        if nbits >= width then
            local p = 2 ^ width
            local code = acc % p
            acc = math.floor(acc / p)
            nbits = nbits - width
            j = j + 1
            local s = dict[code]
            if not s then
                if not prev or code ~= size then return nil end
                s = prev .. prev:sub(1, 1)
            end
            total = total + #s
            if total > MAX_PLAIN then return nil end
            out[#out + 1] = s
            if prev and size < 65536 then dict[size] = prev .. s:sub(1, 1); size = size + 1 end
            prev = s
        end
    end
    return table.concat(out)
end
A.unlzw = unlzw   -- for tests

-- A snapshot's header, checked: { t, h, s, hashes = { ... }, items = {} }, or nil and why.
local function openHeader(t, h, s)
    t = tonumber(t)
    if not t or type(h) ~= "string" or type(s) ~= "string" or #h > 4000 or #s > 100 then return nil, "it's damaged or incomplete" end
    if t > now() + 300 then return nil, "it's from the future (check your clock)" end
    if t < now() - MAX_AGE then return nil, "it's more than a week old. Press Sync to App in Discord for a new one" end
    local raw, sig = U.FromBase64(h), U.FromBase64(s)
    if not raw or not sig or #raw == 0 or #raw % 16 ~= 0 or #raw / 16 > MAX_ITEMS then return nil, "it's damaged or incomplete" end
    local text = ("RUIN-APP1\n%d\n%s"):format(t, h)
    for _, key in ipairs(A.KEYS) do
        if U.VerifySignature(key, text, sig) then
            local snap = { t = t, h = h, s = s, hashes = {}, items = {} }
            for i = 1, #raw / 16 do snap.hashes[i] = raw:sub(i * 16 - 15, i * 16) end
            return snap
        end
    end
    return nil, "RUIN Herald's signature on it isn't right"
end

-- Is this text the snapshot's item i?
local function fits(snap, i, item)
    return type(item) == "string" and #item <= MAX_ITEM and snap.hashes[i] ~= nil and U.SHA256(item):sub(1, 16) == snap.hashes[i]
end

---------------------------------------------------------------------------
-- The newest snapshot known here, kept in the saved data: { t, h, s, items }
---------------------------------------------------------------------------
local held                         -- as openHeader returns it, or nil
local function keep(snap)
    held = snap
    local d = db()
    if d then d.app = { t = snap.t, h = snap.h, s = snap.s, items = snap.items } end
end
local function missing()
    local list = {}
    if held then for i = 1, #held.hashes do if not held.items[i] then list[#list + 1] = i end end end
    return list
end
local function complete() return held ~= nil and #missing() == 0 end

local function load()
    local d = db()
    local a = d and d.app
    if held or type(a) ~= "table" then return end
    local snap = type(a.items) == "table" and openHeader(a.t, a.h, a.s)
    if not snap then d.app = nil; return end
    for i, item in pairs(a.items) do if fits(snap, i, item) then snap.items[i] = item end end
    keep(snap)
end

-- Take a new header. What the last snapshot had too needn't come again.
local function adopt(snap)
    local have = {}
    if held then for i, item in pairs(held.items) do have[held.hashes[i]] = item end end
    for i, h in ipairs(snap.hashes) do snap.items[i] = have[h] end
    keep(snap)
end

---------------------------------------------------------------------------
-- Taking an item into the events
---------------------------------------------------------------------------
local function str(v, n) return type(v) == "string" and v ~= "" and v:sub(1, n) or nil end
local function num(v) v = tonumber(v); return v and v == v and v >= 0 and v or nil end
local function past(t) t = num(t); return t and t <= now() + 300 and t or nil end
local function numbers(v, n)
    if type(v) ~= "table" then return nil end
    local out = {}
    for i = 1, n do out[i] = num(v[i]) or 0 end
    return out
end

-- share (a paste by an officer): also say it the way RUIN Muster before this
-- version understands it; those take it from an officer only.
local function applyEvent(e, share, done)
    local d, id, t = db(), e.id, past(e.t)
    if type(id) ~= "string" or id == "" or #id > 48 or type(e.title) ~= "string" or not t then return end
    local at, by = num(e.at), str(e.by, 48)
    if not at or not by or at + KEEP_AFTER <= now() or at > now() + MAX_AHEAD then return end
    if id:match("^D%x+$") and #id == 16 then      -- made in Discord: RUIN Herald then knows the game has (or had) it
        if type(d.discordSeen) ~= "table" then d.discordSeen = {} end
        d.discordSeen[id] = d.discordSeen[id] or now()
    end
    if M.WasDeleted(id, by) then return M.TellDeleted(id) end
    local ev = d.events[id]
    if ev and ev.practice then return end
    local before = ev and S.EntryFor(ev, now())
    local whole, isNew = false, ev == nil
    if not ev then
        ev = { id = id, by = by, gu = str(e.gu, 48), signups = {}, t = -1,
               bg = type(e.bg) == "string" and e.bg:match("^Player%-%d+%-%x+$") or nil }
        d.events[id] = ev
    end
    if (ev.t or 0) < t then
        whole = true
        ev.title, ev.kind, ev.at, ev.t = e.title:sub(1, 40), KINDS[e.kind] and e.kind or "Raid", math.floor(at), t
        ev.desc = str(e.desc, 120) or ""
        ev.size = num(e.size)
        if ev.size == 0 then ev.size = nil end
        ev.need, ev.needDps = numbers(e.need, 3), numbers(e.needDps, 2)
        ev.weekly = e.weekly == 1 or nil
        ev.series, ev.week = str(e.series, 48), num(e.week)
    end
    local signed = {}
    local function sign(g, s)
        if type(g) ~= "string" or #g > 40 or not s.t then return end
        if S.ApplySignup(ev, g, s) then
            signed[#signed + 1] = { g = g, s = s }
            local cur = ev.signups[g]
            if cur then cur.d = s.d; if s.sr then cur.sr = s.sr end end
        end
    end
    for g, s in pairs(type(e.s) == "table" and e.s or {}) do
        if type(s) == "table" and type(s.n) == "string" and M.VALID_ROLE[s.r] then
            sign(g, { n = s.n:sub(1, 48), c = str(s.c, 20), gu = str(s.gu, 48), role = s.r, t = past(s.t), sr = str(s.sr, 120), d = s.d == 1 and 1 or nil })
        end
    end
    for g, x in pairs(type(e.x) == "table" and e.x or {}) do
        local cur = ev.signups[g]
        if cur then sign(g, { n = cur.n, t = past(x) }) end
    end
    local rt = past(e.rt)
    if type(e.ro) == "table" and rt and rt > (ev.rosterT or 0) then ev.roster, ev.rosterT = e.ro, rt; whole = true end
    if not whole and #signed == 0 then return end
    S.FromDiscord(id, before, ev)
    done.any = true
    done.signed = done.signed + (isNew and 0 or #signed)
    if isNew then done.new[#done.new + 1] = ev elseif whole then done.changed = done.changed + 1 end
    if share then
        if whole or #signed > 3 then bulk("EVENT", ev, "ORG") end
        for _, x in ipairs(not isNew and signed or {}) do
            if not x.s.role or not (whole or #signed > 3) then
                bulk("DSIGN", { id = id, g = x.g, s = { n = x.s.n, gu = x.s.gu, c = x.s.c, role = x.s.role, t = x.s.t } }, "ORG")
            end
        end
    end
end

-- Deleted in Discord by whoever made them; only if that character really posted it.
local function applyDeletes(list, share, done)
    local d = db()
    for _, x in ipairs(type(list) == "table" and list or {}) do
        local ev = type(x) == "table" and type(x.e) == "string" and d.events[x.e]
        if ev and not ev.practice and type(x.g) == "string" and type(x.n) == "string" then
            local theirs
            if type(ev.bg) == "string" and ev.bg ~= "" then theirs = ev.bg == x.g
            else theirs = type(ev.by) == "string" and R:SameName(ev.by, x.n) end
            if theirs then
                d.events[x.e] = nil
                M.NoteDeleted(x.e, ev)
                if S.saved then S.saved[x.e] = nil end     -- Discord knows
                if share then M:Send("DELETE", { id = x.e }, "ORG") end
                done.any, done.deleted = true, done.deleted + 1
            end
        end
    end
end

local function newCount() return { new = {}, changed = 0, signed = 0, deleted = 0 } end

local function apply(i, share, done)
    local raw = U.FromBase64(held.items[i])
    local text = raw and unlzw(raw)
    local item = text and U.Unpack(text)
    if type(item) ~= "table" then return end
    if item.k == "E" then applyEvent(item, share, done)
    elseif item.k == "X" then applyDeletes(item.d, share, done) end
end

local function summary(done)
    local parts = {}
    local function add(n, one, many) if n > 0 then parts[#parts + 1] = ("%d %s"):format(n, n == 1 and one or many) end end
    add(#done.new, "new event", "new events")
    add(done.changed, "changed event", "changed events")
    add(done.signed, "sign-up", "sign-ups")
    add(done.deleted, "deleted event", "deleted events")
    return table.concat(parts, ", ")
end

-- Items passed on by others come one by one: say so once, when they're in.
local heard, hearing = newCount(), false
local function hear(i)
    local n = #heard.new
    apply(i, false, heard)
    if not heard.any then return end
    if ns.MusterInternals then ns.MusterInternals.changed() end
    if #heard.new > n then heard.last = heard.new[#heard.new] end
    if hearing then return end
    hearing = true
    C_Timer.After(20, function()
        hearing = false
        local done = heard
        heard = newCount()
        if #done.new == 1 and done.last.at > now() then
            M:Toast(("New %s: %s, %s"):format(done.last.kind, done.last.title, W.WhenText(done.last.at)))
        elseif #done.new > 1 then
            M:Toast(("%d new events from Discord."):format(#done.new))
        end
    end)
end

---------------------------------------------------------------------------
-- Passing it on
---------------------------------------------------------------------------
local outbox, sending = {}, false
local function pump()
    local nxt = table.remove(outbox, 1)
    if not nxt then sending = false; return end
    sending = true
    local wait = 0.1
    local item = held and held.t == nxt.t and held.items[nxt.i]
    if item then
        bulk("DITEM", { t = nxt.t, i = nxt.i, d = item }, nxt.to and "PEER" or "ORG", nxt.to)
        wait = math.ceil(#item / PART + 1) * 1.3
    end
    C_Timer.After(wait, pump)
end
local function post(list, to)
    for _, i in ipairs(list) do
        local dup = false
        for _, o in ipairs(outbox) do if o.i == i and o.t == held.t and (o.to == nil or o.to == to) then dup = true end end
        if not dup then outbox[#outbox + 1] = { t = held.t, i = i, to = to } end
    end
    if not sending then pump() end
end
local function sendHeader(to, coming)
    bulk("DHEAD", { t = held.t, h = held.h, s = held.s, c = coming }, to and "PEER" or "ORG", to)
end

-- Ask for what's missing: first a while after the header, and again only when
-- nothing has come in for a minute.
local source, lastItem, tries, waiting = nil, 0, 0, false
local function wantLater(delay)
    if waiting then return end
    waiting = true
    C_Timer.After(delay, function()
        waiting = false
        local list = missing()
        if #list == 0 then return end
        local due = math.max(source and source.quiet or 0, lastItem + 60) - GetTime()
        if due > 0 then return wantLater(due + math.random() * 20) end
        tries = tries + 1
        if tries > 4 then
            if tries == 5 then M:Send("DASK", { a = 0 }, "ORG", nil, R.PRIORITY and R.PRIORITY.BULK) end
            return                 -- someone who has it all answers DHAVE
        end
        if source then M:Send("DWANT", { t = held.t, i = list }, "PEER", source.name) end
        wantLater(70 + math.random() * 30)
    end)
end

local function gotItem(i, item)
    if not held or held.items[i] or not fits(held, i, item) then return end
    held.items[i] = item
    lastItem = GetTime()
    hear(i)
end

-- A header from someone else. Checking a signature takes a moment, so one at
-- a time, only for a newer snapshot, and never in combat.
local pending, distrust = nil, {}
local function check()
    local p = pending
    if not p then return end
    if busy() then return C_Timer.After(5, check) end
    pending = nil
    if held and held.t >= p.t then return end
    local snap = openHeader(p.t, p.h, p.s)
    if not snap then distrust[p.from] = GetTime() + 600; return end
    adopt(snap)
    source, tries, lastItem = { name = p.from, quiet = GetTime() + 20 + math.random() * 30 }, 0, 0
    for i, item in pairs(p.items) do gotItem(i, item) end
    if #missing() > 0 then
        -- the ones on their way take as long as their sender needs for them
        local coming = {}
        for _, i in ipairs(p.c) do if not held.items[i] then coming[#coming + 1] = i end end
        if #coming > 0 then source.quiet = GetTime() + 90 end
        wantLater(source.quiet - GetTime())
    end
end

function A.OnHead(_, d, sender)
    if not READY or not db() then return end
    load()
    local t = tonumber(d.t)
    if not t or type(d.h) ~= "string" or type(d.s) ~= "string" or #d.h > 4000 or (distrust[sender] or 0) > GetTime() then return end
    if held and held.t == t then
        if #missing() > 0 then
            source, tries = { name = sender, quiet = GetTime() + 20 + math.random() * 30 }, 0
            wantLater(source.quiet - GetTime())
        end
        return
    end
    if (held and held.t > t) or (pending and pending.t >= t) then return end
    local first = pending == nil
    pending = { t = t, h = d.h, s = d.s, c = type(d.c) == "table" and d.c or {}, from = sender, items = {}, n = 0 }
    if first then C_Timer.After(0.1 + math.random(), check) end
end

function A.OnItem(_, d, sender)
    if not READY or not db() or type(d.d) ~= "string" or #d.d > MAX_ITEM or type(d.i) ~= "number" or d.i < 1 or d.i > MAX_ITEMS then return end
    if pending and pending.t == d.t then
        if pending.from == sender and pending.n < MAX_ITEMS then pending.n = pending.n + 1; pending.items[d.i] = d.d end
    elseif held and held.t == d.t then
        gotItem(d.i, d.d)
    end
end

-- Someone connected, with an older snapshot than ours or none: one of those
-- who have the newest says so. The wait is long for most and short for a few,
-- so in a big org one or two answer and the others hear it.
local offering = false
function A.OnAsk(_, d)
    if not READY or not db() then return end
    load()
    if offering or not complete() or (tonumber(d.a) or 0) >= held.t then return end
    offering = true
    C_Timer.After(3 + 40 * math.random() ^ 0.2, function()
        if offering and complete() then M:Send("DHAVE", { t = held.t }, "ORG", nil, R.PRIORITY and R.PRIORITY.BULK) end
        offering = false
    end)
end

function A.OnHave(_, d, sender)
    if not READY or not db() then return end
    load()
    local t = tonumber(d.t)
    if not t or t > now() + 300 then return end
    if held and t >= held.t then offering = false end
    if (held and (held.t > t or (held.t == t and complete()))) or (distrust[sender] or 0) > GetTime() then return end
    C_Timer.After(math.random() * 8, function()
        if held and (held.t > t or (held.t == t and complete())) then return end
        local same = held ~= nil and held.t == t
        M:Send("DWANT", { t = t, h = not same and 1 or nil, i = same and missing() or nil }, "PEER", sender)
    end)
end

-- What others miss, gathered for a few seconds: an item that several want goes
-- to the org once, otherwise by whisper.
local wanted, gathering = {}, false
local function answer()
    gathering = false
    local asked = wanted
    wanted = {}
    if not held then return end
    local heads, n = {}, {}
    for name, w in pairs(asked) do
        if w.h then heads[#heads + 1] = name end
        for i in pairs(w.i) do n[i] = (n[i] or 0) + 1 end
    end
    if #heads >= 3 then sendHeader(nil, {}) else for _, name in ipairs(heads) do sendHeader(name, {}) end end
    for i = 1, #held.hashes do
        if (n[i] or 0) >= 3 then post({ i })
        else for name, w in pairs(asked) do if w.i[i] then post({ i }, name) end end end
    end
end
function A.OnWant(_, d, sender)
    if not READY or not db() then return end
    load()
    if not held or d.t ~= held.t then return end
    local w = { h = d.h == 1, i = {} }
    for _, i in ipairs(type(d.i) == "table" and d.i or {}) do if type(i) == "number" and held.items[i] then w.i[i] = true end end
    wanted[sender] = w
    if not gathering then gathering = true; C_Timer.After(6, answer) end
end

---------------------------------------------------------------------------
-- Pasting
---------------------------------------------------------------------------
-- Returns what changed (see newCount), or nil and why not.
function A.Import(text)
    if not READY then return nil, "update RUIN Core first (0.9.16 or later)" end
    if not db() then return nil, "RUIN Muster is still starting. Try again in a moment" end
    load()
    text = tostring(text or ""):gsub("[%s`]", "")
    local t, h, s, rest = text:match("^RUIN%-APP1:(%d+)%.([%w%+/=]+)%.([%w%+/=]+)%.(.+)$")
    if not t then
        if text:find("^RUIN%-DISCORD1:") then return nil, "that's the code for Discord. In Discord, press Sync to App under Upcoming Events and copy that one" end
        return nil, "that isn't a code from Sync to App. Copy all of it, from RUIN-APP1 to the end"
    end
    local snap, why = openHeader(t, h, s)
    if not snap then return nil, why end
    local items = {}
    for item in rest:gmatch("[^%.]+") do items[#items + 1] = item end
    if #items ~= #snap.hashes then return nil, "it's damaged or incomplete" end
    for i, item in ipairs(items) do if not fits(snap, i, item) then return nil, "it's damaged or incomplete" end end
    if held and held.t > snap.t then return nil, "a newer one is already here" end

    local was = {}
    if held then for i, hash in ipairs(held.hashes) do if held.items[i] then was[hash] = true end end end
    local newer = not held or held.t < snap.t
    snap.items = items
    keep(snap)
    pending, outbox = nil, {}
    local me = R:GetPlayer()
    local share = R:IsConnected() and me and me.name and R:IsModeratorName(me.name)
    local done, fresh = newCount(), {}
    for i, hash in ipairs(snap.hashes) do
        apply(i, share, done)
        if not was[hash] then fresh[#fresh + 1] = i end
    end
    if done.any and ns.MusterInternals then ns.MusterInternals.changed() end
    done.shared = newer and R:IsConnected() and true or false
    if done.shared then
        sendHeader(nil, fresh)
        post(fresh)
    end
    return done
end

function A.Paste()
    if not READY then return M:Print("Sync from Discord needs RUIN Core 0.9.16 or later.") end
    if busy() then return M:Print("Sync from Discord after combat.") end
    R:ShowText("Sync from Discord", "In Discord, press Sync to App under Upcoming Events and copy the code. Paste it here with Ctrl+V, then press OK.", "", function(text)
        if U.Trim(text or "") == "" then return end
        local done, why = A.Import(text)
        if not done then return M:Print("Nothing synced: " .. why .. ".") end
        local what = summary(done)
        M:Print((what ~= "" and ("From Discord: " .. what .. ".") or "You already have everything from Discord.")
            .. (done.shared and " Passing it on to the org." or ""))
    end)
end

function A.AttachToEvents(page, beside)
    local b = W.Button(page, "Sync from Discord", 130, function() A.Paste() end)
    b:SetPoint("LEFT", beside, "RIGHT", 6, 0)
    b.tip = "Brings in the events and sign-ups from Discord. There, press Sync to App under Upcoming Events and copy the code, "
        .. "then paste it here. Your Muster passes what's new on to the org."
    return b
end

local listening = false
local starter = CreateFrame("Frame")
starter:RegisterEvent("PLAYER_LOGIN")
starter:SetScript("OnEvent", function()
    if listening or not M.Listen then return end
    listening = true
    M:Listen("DHEAD", A.OnHead)
    M:Listen("DITEM", A.OnItem)
    M:Listen("DASK", A.OnAsk, { scopes = { ORG = true } })
    M:Listen("DHAVE", A.OnHave, { scopes = { ORG = true } })
    M:Listen("DWANT", A.OnWant, { scopes = { PEER = true } })
    local asked = -999
    R:Subscribe("CHANNELS_CHANGED", function()
        C_Timer.After(20 + math.random() * 20, function()
            if not READY or not db() or not R:IsConnected() or GetTime() - asked < 300 then return end
            asked = GetTime()
            load()
            M:Send("DASK", { a = complete() and held.t or 0 }, "ORG", nil, R.PRIORITY and R.PRIORITY.BULK)
        end)
    end)
end)
