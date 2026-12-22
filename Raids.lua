-- RUIN Muster: raid readiness and loot wishlists
-- Readiness (Plan > Readiness): every member's RUIN shares, for raids, whether
-- they're attuned to Onyxia's Lair, their fire resistance and how many
-- potions, elixirs and flasks they carry. The picked event's sign-ups are
-- listed with theirs, so the raid leader sees who isn't ready before the
-- night. A day before a raid you signed up for, Muster reminds you.
-- Wishlist (Loot > Wishlist): with RUIN Codex, each open raid's bosses and
-- the pieces RUIN members want from them (their Best in Slot picks), and who
-- already has each one.
local ADDON, ns = ...
local R = RUIN_API
if not R or (R.apiLevel or 1) < 8 then return end
local W = R.Widgets
local C = W.COLORS

local RD = {}
ns.Raids = RD

local KEEP = 30 * 86400
local ONY_QUESTS = { 6502, 6602 }      -- Drakefire Amulet (Alliance), Blood of the Black Dragon Champion (Horde)
local ONY_AMULET = 16309               -- Drakefire Amulet
local FIRE = 2                         -- UnitResistance index for fire
local CONSUMABLE, POTION, ELIXIR, FLASK = 0, 1, 2, 3

local M, MC, db
local ui = { raid = nil }
local function now() return GetServerTime() end
local function short(n) return R.Util.ShortName(n or "?") end
local function key(n) return short(n):lower() end

local function store()
    db.ready = type(db.ready) == "table" and db.ready or {}
    return db.ready
end

---------------------------------------------------------------------------
-- Your readiness
---------------------------------------------------------------------------
local function questDone(id)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
        if ok and v then return true end
    end
    local f = rawget(_G, "IsQuestFlaggedCompleted")
    if f then local ok, v = pcall(f, id); if ok and v then return true end end
    return false
end

function RD.OnyAttuned()
    for _, q in ipairs(ONY_QUESTS) do if questDone(q) then return true end end
    local count = (C_Item and C_Item.GetItemCount) or rawget(_G, "GetItemCount")
    if count then
        local ok, n = pcall(count, ONY_AMULET, true)
        if ok and (tonumber(n) or 0) > 0 then return true end
    end
    return false
end

function RD.FireRes()
    if not UnitResistance then return 0 end
    local ok, base, total = pcall(UnitResistance, "player", FIRE)
    return ok and (tonumber(total) or tonumber(base) or 0) or 0
end

-- potions, elixirs and flasks in your bags
function RD.Consumables()
    local n = 0
    local CC = rawget(_G, "C_Container")
    local slots = CC and CC.GetContainerNumSlots or rawget(_G, "GetContainerNumSlots")
    local info = CC and CC.GetContainerItemInfo
    local instant = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
    if not (slots and info and instant) then return 0 end
    for bag = 0, 4 do
        for slot = 1, (slots(bag) or 0) do
            local it = info(bag, slot)
            if type(it) == "table" and it.itemID then
                local _, _, _, _, _, class, sub = instant(it.itemID)
                if class == CONSUMABLE and (sub == POTION or sub == ELIXIR or sub == FLASK) then n = n + (it.stackCount or 1) end
            end
        end
    end
    return n
end

function RD.Mine()
    return { o = RD.OnyAttuned() and 1 or 0, f = RD.FireRes(), k = RD.Consumables(), l = (UnitLevel and UnitLevel("player")) or 0 }
end

local lastSig
function RD.Send(force)
    if not M then return end
    local d = RD.Mine()
    local sig = d.o .. ":" .. d.f .. ":" .. d.k .. ":" .. d.l
    if not force and sig == lastSig then return end
    lastSig = sig
    local p = R:GetPlayer()
    d.c = p.class
    RD.Add(d, p.name)
    M:Send("READY", d, "ORG", nil, R.PRIORITY.BULK)
end

-- a member's own readiness, from them
function RD.Add(d, sender)
    if type(d) ~= "table" or type(sender) ~= "string" then return end
    local function num(v, max) v = tonumber(v); return v and v >= 0 and math.min(math.floor(v), max) or 0 end
    store()[key(sender)] = { n = short(sender), c = type(d.c) == "string" and d.c:sub(1, 16) or nil,
        o = d.o == 1 or d.o == true, f = num(d.f, 1000), k = num(d.k, 9999), l = num(d.l, 100), t = now() }
    for k, e in pairs(store()) do if now() - (e.t or 0) > KEEP then store()[k] = nil end end
    RD.Refresh()
end

function RD.Of(name) return store()[key(name)] end

-- someone connected (Muster's ASK): each member sends their own, a little later
local sharePending = false
function RD.Share()
    if sharePending then return end
    sharePending = true
    C_Timer.After(2 + math.random() * 8, function() sharePending = false; RD.Send(true) end)
end

---------------------------------------------------------------------------
-- Which raid an event is for: from its title
---------------------------------------------------------------------------
local RAID_WORDS = { { "onyxia", "Onyxia's Lair" }, { "ony", "Onyxia's Lair" }, { "barrow", "Barrow Deeps" }, { "hyjal", "Hyjal Summit" },
    { "molten", "Molten Core" }, { "mc", "Molten Core" }, { "blackwing", "Blackwing Lair" }, { "bwl", "Blackwing Lair" },
    { "zul'gurub", "Zul'Gurub" }, { "zg", "Zul'Gurub" }, { "aq20", "Ruins of Ahn'Qiraj" }, { "aq40", "Temple of Ahn'Qiraj" }, { "naxx", "Naxxramas" } }
function RD.RaidOf(ev)
    local t = ev and type(ev.title) == "string" and ev.title:lower() or ""
    for _, w in ipairs(RAID_WORDS) do
        if t:find("%f[%w]" .. w[1] .. "%f[%W]") then return w[2] end
    end
    return nil
end

-- the picked event's sign-ups with their readiness, and a summary
function RD.Rows(ev)
    local rows, sum = {}, { n = 0, T = 0, H = 0, M = 0, R = 0, D = 0, attuned = 0, noData = 0 }
    local raid = RD.RaidOf(ev)
    local codex = R:GetModule("Codex")
    local wl = codex and codex.Wishlist
    local loot = wl and wl.RaidLoot and wl.RaidLoot().items
    local list = {}
    if ev then
        for _, e in ipairs(MC.sortedSignups(ev)) do list[#list + 1] = { name = e.s.n, class = e.s.c, role = e.s.role } end
    else
        for _, r in pairs(store()) do list[#list + 1] = { name = r.n, class = r.c } end
        table.sort(list, function(a, b) return a.name < b.name end)
    end
    for _, e in ipairs(list) do
        local r = RD.Of(e.name)
        local wants = 0
        if wl and raid and loot then
            for _, id in ipairs(wl.Of(e.name)) do if loot[id] and loot[id].raid == raid then wants = wants + 1 end end
        end
        rows[#rows + 1] = { name = e.name, class = e.class or (r and r.c), role = e.role, r = r, wants = wants, raid = raid }
        sum.n = sum.n + 1
        if e.role and sum[e.role] then sum[e.role] = sum[e.role] + 1 end
        if not r then sum.noData = sum.noData + 1 elseif r.o then sum.attuned = sum.attuned + 1 end
    end
    return rows, sum, raid
end

---------------------------------------------------------------------------
-- Plan > Readiness
---------------------------------------------------------------------------
local ROLE = { T = "Tank", H = "Healer", M = "Melee", R = "Ranged", D = "DPS" }
-- the columns' x (row labels and headings) and headings
local COLS = { { 6, "Name" }, { 180, "Role" }, { 245, "Attunement" }, { 340, "Fire res." }, { 425, "Consumables" }, { 530, "Wishlist" } }
local ATT = 3
local function count(n, one, many) return n .. " " .. (n == 1 and one or many) end
local function tick(ok) return ok and (C.good .. "yes|r") or (C.bad .. "no|r") end

function RD.BuildReadiness(page)
    ui.page = page
    local h = W.Header(page, "Event")
    h:SetPoint("TOPLEFT", 0, -2)
    ui.pick = MC.eventPicker(page, function() RD.Refresh() end)
    ui.pick:SetPoint("TOPLEFT", 50, 2)
    ui.refresh = W.Button(page, "Check mine", 100, function() RD.Send(true) end)
    ui.refresh:SetPoint("LEFT", ui.pick, "RIGHT", 8, 0)
    ui.refresh.tip = "Share your attunement, fire resistance and consumables now (they're shared by themselves as they change)."
    ui.sum = W.Label(page, "", "GameFontHighlightSmall")
    ui.sum:SetPoint("TOPLEFT", 0, -32)
    ui.sum:SetPoint("TOPRIGHT", page, "TOPRIGHT", -8, -32)
    ui.sum:SetJustifyH("LEFT")
    ui.sum:SetWordWrap(false)
    -- one heading per column, at the same x as the row's labels
    ui.head = {}
    for _, c in ipairs(COLS) do
        local l = W.Label(page, c[2], "GameFontDisableSmall")
        l:SetPoint("TOPLEFT", c[1], -52)
        ui.head[#ui.head + 1] = l
    end
    ui.list = W.List(page, 22, function(row)
        row.name = W.Label(row, ""); row.name:SetPoint("LEFT", 6, 0); row.name:SetWidth(170); row.name:SetWordWrap(false)
        row.role = W.Label(row, "", "GameFontHighlightSmall"); row.role:SetPoint("LEFT", 180, 0); row.role:SetWidth(60)
        row.att = W.Label(row, "", "GameFontHighlightSmall"); row.att:SetPoint("LEFT", 245, 0); row.att:SetWidth(90)
        row.fr = W.Label(row, "", "GameFontHighlightSmall"); row.fr:SetPoint("LEFT", 340, 0); row.fr:SetWidth(80)
        row.cons = W.Label(row, "", "GameFontHighlightSmall"); row.cons:SetPoint("LEFT", 425, 0); row.cons:SetWidth(100)
        row.wish = W.Label(row, "", "GameFontHighlightSmall"); row.wish:SetPoint("LEFT", 530, 0); row.wish:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.wish:SetWordWrap(false)
    end, function(row, e)
        row.name:SetText(W.ClassName(e.name, e.class))
        row.role:SetText(e.role and ROLE[e.role] or (C.dim .. "-|r"))
        local r = e.r
        if not r then
            row.att:SetText(C.dim .. "no RUIN data|r"); row.fr:SetText(""); row.cons:SetText(""); row.wish:SetText("")
            return
        end
        row.att:SetText((e.raid == nil or e.raid == "Onyxia's Lair") and tick(r.o) or (C.dim .. "not needed|r"))
        local fr = r.f or 0
        row.fr:SetText(((e.raid == "Molten Core" or e.raid == "Onyxia's Lair") and fr < 50 and C.warn or C.white) .. fr .. "|r")
        row.cons:SetText(((r.k or 0) < 5 and C.warn or C.white) .. (r.k or 0) .. "|r" .. (r.l and r.l < 60 and (C.dim .. "  lvl " .. r.l .. "|r") or ""))
        row.wish:SetText(e.wants > 0 and (C.gold .. e.wants .. "|r" .. C.dim .. " wanted|r") or "")
    end)
    ui.list.frame:SetPoint("TOPLEFT", 0, -68)
    ui.list.frame:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -24, 0)
    page:HookScript("OnShow", RD.Refresh)
end

function RD.Refresh()
    if not (ui.page and ui.page:IsVisible()) then return end
    if ui.pick and ui.pick.Refresh then ui.pick.Refresh() end
    local ev = MC.pickedEvent()
    local rows, s, raid = RD.Rows(ev)
    ui.head[ATT]:SetText((raid == nil or raid == "Onyxia's Lair") and "Ony attuned" or "Attunement")
    if ev then
        -- "DPS" only for sign-ups from versions before the melee/ranged split
        ui.sum:SetText(("%s%s|r  ·  %d signed (%s, %s, %d melee, %d ranged%s)  ·  %s%d attuned|r%s"):format(C.white, raid or ev.title, s.n,
            count(s.T, "tank", "tanks"), count(s.H, "healer", "healers"), s.M, s.R, s.D > 0 and (", " .. s.D .. " DPS") or "",
            C.good, s.attuned, s.noData > 0 and (C.dim .. "  ·  " .. s.noData .. " without RUIN data|r") or ""))
        ui.list:SetEmptyText("Nobody has signed up yet.")
    else
        ui.sum:SetText(C.dim .. "No upcoming event: everyone RUIN has heard from.|r")
        ui.list:SetEmptyText("Nobody has shared their readiness yet.")
    end
    ui.list:SetItems(rows)
end

---------------------------------------------------------------------------
-- Loot > Wishlist
---------------------------------------------------------------------------
local wui = {}
local function codexWL()
    local codex = R:GetModule("Codex")
    local wl = codex and codex.Wishlist
    if wl and not wl.onChange then wl.onChange = function() RD.RefreshWishlist(); RD.Refresh() end end
    return wl
end

function RD.WishRows(raidName)
    local wl = codexWL()
    if not wl then return {}, nil end
    local raids = wl.RaidLoot().raids
    local raid
    for _, r in ipairs(raids) do if r.name == raidName then raid = r end end
    raid = raid or raids[1]
    local rows = {}
    for _, b in ipairs(raid and raid.bosses or {}) do
        local items = {}
        for _, id in ipairs(b.items) do
            local want, has = wl.For(id)
            if #want > 0 or #has > 0 then items[#items + 1] = { id = id, want = want, has = has } end
        end
        if #items > 0 then
            rows[#rows + 1] = { boss = b.name }
            for _, it in ipairs(items) do rows[#rows + 1] = it end
        end
    end
    return rows, raid and raid.name
end

function RD.BuildWishlist(page)
    wui.page = page
    wui.raidBtn = W.Dropdown(page, 220, function()
        local wl = codexWL()
        local out = {}
        for _, r in ipairs(wl and wl.RaidLoot().raids or {}) do out[#out + 1] = r.name end
        return out
    end, function() return wui.raid end, function(v) wui.raid = v; RD.RefreshWishlist() end, "Raid: ")
    wui.raidBtn:SetPoint("TOPLEFT", 0, 0)
    wui.info = W.Label(page, "", "GameFontHighlightSmall")
    wui.info:SetPoint("LEFT", wui.raidBtn, "RIGHT", 10, 0)
    -- the right edge on the dropdown's row too (the page's RIGHT is its middle)
    wui.info:SetPoint("RIGHT", page, "TOPRIGHT", -8, -(wui.raidBtn:GetHeight() or 22) / 2)
    wui.info:SetJustifyH("LEFT")
    wui.info:SetWordWrap(false)
    wui.list = W.List(page, 22, function(row)
        row.a = W.Label(row, ""); row.a:SetPoint("LEFT", 6, 0); row.a:SetWidth(240); row.a:SetWordWrap(false)
        row.b = W.Label(row, "", "GameFontHighlightSmall"); row.b:SetPoint("LEFT", 250, 0); row.b:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.b:SetWordWrap(false)
    end, function(row, e)
        if e.boss then
            row.a:SetText(C.gold .. e.boss .. "|r"); row.b:SetText("")
            return
        end
        local name, link
        if GetItemInfo then name, link = GetItemInfo(e.id) end
        row.a:SetText("   " .. (link or name or ("item " .. e.id)))
        local wl = codexWL()
        local parts = {}
        for i, x in ipairs(e.want) do
            if i > 5 then parts[#parts + 1] = C.dim .. "+" .. (#e.want - 5) .. "|r"; break end
            parts[#parts + 1] = W.ClassName(x.name, x.class) .. C.dim .. " (" .. wl.RankName(x.rank) .. ")|r"
        end
        local hp = {}
        for i, x in ipairs(e.has) do if i <= 3 then hp[#hp + 1] = short(x.name) end end
        row.b:SetText(table.concat(parts, ", ") .. (#e.has > 0 and (C.dim .. "   has it: " .. table.concat(hp, ", ") .. (#e.has > 3 and " +" .. (#e.has - 3) or "") .. "|r") or ""))
    end)
    wui.list.frame:SetPoint("TOPLEFT", 0, -32)
    wui.list.frame:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -24, 0)
    page:HookScript("OnShow", RD.RefreshWishlist)
end

-- "No raid is open yet: Onyxia's Lair, Barrow Deeps and Hyjal Summit open on 9 December."
local function nextOpen(wl)
    -- open, but no loot list known for any of them (the game hasn't sent the Journal's drops yet)
    local okOpen, open = pcall(function() return wl.OpenRaids and wl.OpenRaids() end)
    if okOpen and type(open) == "table" and #open > 0 then
        return "The raids are open, but RUIN has no loot list for them yet."
    end
    local text = "No raid is open yet."
    local ok, up = pcall(function() return wl.Upcoming and wl.Upcoming() end)
    if not (ok and type(up) == "table" and up[1]) then return text end
    local names = {}
    for _, r in ipairs(up) do if r.at == up[1].at then names[#names + 1] = r.name end end
    local list = #names == 1 and names[1] or (table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names])
    local d = date("*t", up[1].at)
    return ("No raid is open yet: %s open%s on %d %s."):format(list, #names == 1 and "s" or "", d.day, date("%B", up[1].at))
end

function RD.RefreshWishlist()
    if not (wui.page and wui.page:IsVisible()) then return end
    local wl = codexWL()
    if not wl then
        wui.info:SetText(C.dim .. "Install RUIN Codex: wishlists come from each member's Best in Slot.|r")
        wui.list:SetItems({})
        return
    end
    local rows, shown = RD.WishRows(wui.raid)
    wui.raid = shown
    if wui.raidBtn.Refresh then wui.raidBtn.Refresh() end
    if shown then
        wui.info:SetText(C.dim .. "What RUIN members want from " .. shown .. " (their Best in Slot picks), and who already has it. "
            .. wl.Members() .. " lists heard.|r")
        wui.list:SetEmptyText("Nobody's wishlist has anything from this raid yet. Lists come from level 60s with RUIN Codex.")
    else
        -- no raid open: one message, in the list, and when the next ones open
        local okOpen, open = pcall(function() return wl.OpenRaids and wl.OpenRaids() end)
        wui.raidBtn:SetText((okOpen and type(open) == "table" and #open > 0) and "Raid: no loot list yet" or "Raid: none open")
        wui.info:SetText("")
        wui.list:SetEmptyText(nextOpen(wl))
    end
    wui.list:SetItems(rows)
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
function RD.Init(module, internals, mdb)
    M, MC, db = module, internals, mdb
    store()
    M:Listen("READY", function(_, d, sender) RD.Add(d, sender) end)
    R:Subscribe("CHANNELS_CHANGED", function()
        C_Timer.After(20, function() if R:IsConnected() then RD.Send(true) end end)
    end)
    -- bags and gear change what you carry and your resistance
    local pending = false
    local function soon()
        if pending then return end
        pending = true
        C_Timer.After(60, function() pending = false; RD.Send() end)
    end
    pcall(M.RegisterEvent, M, "BAG_UPDATE_DELAYED", soon)
    pcall(M.RegisterEvent, M, "PLAYER_EQUIPMENT_CHANGED", soon)
    pcall(M.RegisterEvent, M, "QUEST_TURNED_IN", soon)
    C_Timer.After(1, codexWL)
end
