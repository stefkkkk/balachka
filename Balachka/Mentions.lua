-- Mentions: "@all", "@Name", the counters on the folded window, the pop-up note, hints after "@".
local _, ns = ...

local W, C, L = ns.W, ns.color, ns.L
local ALL = { "@all", "@ll", "@всі" }
local GROUP = { guild = true, officer = true, party = true, raid = true, instance = true }

-- "@all" counts among people who chose to be together, not in General or Trade, where anyone could ring everyone.
function ns.CanAll(c)
    if GROUP[c.kind] then return true end
    return ns.OwnChannel(c)
end

-- A channel made by players. The game's own ones (General, Trade, Services) have a zone channel number;
-- when the game does not tell, the channel is taken for its own.
local GAME = { General = true, Trade = true, TradeLocal = true, Services = true, LocalDefense = true, WorldDefense = true, LookingForGroup = true, GuildRecruitment = true }
function ns.GameChannel(c)
    return c ~= nil and c.kind == "channel" and (GAME[c.title] or (c.addr or ""):find(" - ", 1, true) ~= nil)
end

function ns.OwnChannel(c)
    if c.kind ~= "channel" or ns.GameChannel(c) then return false end
    for _, name in ipairs({ EnumerateServerChannels() }) do
        if type(name) == "string" and ns.ChannelBase(name) == c.title then return false end
    end
    local info = C_ChatInfo.GetChannelInfoFromIdentifier(c.addr or c.title)
    if not info then return false end
    local kinds = Enum.PermanentChatChannelType
    return info.zoneChannelID == 0 and info.channelType ~= kinds.Zone and info.channelType ~= kinds.Communities
end

-- Plain search for a tag that ends where it ends: "@all" is not in "@alley".
local function FindTag(low, tag, from)
    local pos = from or 1
    while true do
        local a, b = low:find(tag, pos, true)
        if not a then return end
        local after = low:byte(b + 1)
        if not after or not (after >= 128 or low:sub(b + 1, b + 1):find("[%w_]")) then return a, b end
        pos = b + 1
    end
end

local function FindMe(low)
    if not ns.me then return end
    local me = "@" .. ns.Lower(ns.me)
    local a, b = FindTag(low, me)
    if a then return a, b end
    local first = me:match("^%S+")
    a, b = FindTag(low, first)
    if not a then return end
    -- "@Anna Bell" is not for "Anna Stone".
    local second = low:sub(b + 1):match("^ ([^%s,.:!?]+)")
    if second then
        for name in pairs(ns.db.players) do
            if ns.Lower(name) == first:sub(2) .. " " .. second then return end
        end
    end
    return a, b
end

function ns.NamesMe(text) return FindMe(ns.Lower(text)) ~= nil end

-- "replies" (someone addressed me: a reply starts with my name), "alls", or nil.
function ns.PingKind(c, text)
    if ns.IsDialog(c) or c.kind == "system" or ns.Hidden(c) or not ns.Opt(c, "mentions") then return end
    local low = ns.Lower(text)
    if FindMe(low) then return "replies" end
    if not ns.CanAll(c) then return end
    for _, tag in ipairs(ALL) do if FindTag(low, tag) then return "alls" end end
end

-- Lower keeps byte positions (each letter stays two bytes), so tags are found in it and cut from the text.
function ns.TintTags(s)
    if not s:find("@", 1, true) then return s end
    local low = ns.Lower(s)
    local a, b = FindMe(low)
    if not a then
        for _, tag in ipairs(ALL) do
            a, b = FindTag(low, tag)
            if a then break end
        end
    end
    if not a then return s end
    return s:sub(1, a - 1) .. ns.Tint(s:sub(a, b), C.mention) .. s:sub(b + 1)
end

function ns.MarkRead(c) c.unread, c.replies, c.alls, c.fresh = 0, nil, nil, nil end

function ns.Pings()
    local n = { dms = 0, replies = 0, alls = 0 }
    for _, c in pairs(ns.db.convs) do
        if ns.IsDialog(c) then
            n.dms = n.dms + c.unread
        elseif ns.Opt(c, "every") and not ns.Hidden(c) then -- its mentions have their own numbers
            n.dms = n.dms + math.max(0, c.unread - (c.replies or 0) - (c.alls or 0))
        end
        if not ns.Hidden(c) then
            n.replies = n.replies + (c.replies or 0)
            n.alls = n.alls + (c.alls or 0)
        end
    end
    return n
end

-- Folded window --------------------------------------------------------------------------

local pill, toast, parts = nil, nil, nil

-- The three numbers, on the pill and on the strip of the compact view.
function ns.Counts(host, height)
    local list = {}
    for i, kind in ipairs({ { "dms", "bubble", C.accent }, { "replies", "reply", C.mention }, { "alls", "at", C.other } }) do
        local p, color = CreateFrame("Frame", nil, host), kind[3]
        p:SetHeight(height)
        p.icon = p:CreateTexture(nil, "ARTWORK")
        p.icon:SetTexture(ns.MEDIA .. kind[2] .. ".tga")
        p.icon:SetSize(14, 14)
        p.icon:SetPoint("LEFT")
        ns.Paint(p.icon, "tint", color)
        p.count = ns.Text(p, 13, "semibold")
        ns.Paint(p.count, "text", color)
        p.count:SetPoint("LEFT", 18, 0)
        p.key = kind[1]
        list[i] = p
    end
    return list
end

function ns.DrawCounts(list, x)
    local n = ns.Pings()
    for _, p in ipairs(list) do
        local v = n[p.key]
        p:SetShown(v > 0)
        if v > 0 then
            p.count:SetText(v > 99 and "99+" or tostring(v))
            p:SetWidth(18 + p.count:GetUnboundedStringWidth())
            p:ClearAllPoints()
            p:SetPoint("LEFT", x, 0)
            x = x + p:GetWidth() + 10
        end
    end
    return x
end

-- Opens what waits: a dialog first, then a reply, then "@all", then a followed chat.
local function OpenWaiting()
    local best, rank
    for _, c in pairs(ns.db.convs) do
        local r = not ns.Hidden(c) and (ns.IsDialog(c) and c.unread > 0 and 4 or c.replies and 3 or c.alls and 2 or c.unread > 0 and ns.Opt(c, "every") and 1)
        if r and (not rank or r > rank or r == rank and c.last > best.last) then best, rank = c, r end
    end
    if best and ns.Compact() then ns.SetView("full") end
    ns.Toggle(true, best and best.id)
end
ns.OpenWaiting = OpenWaiting

function ns.BuildPill()
    pill = CreateFrame("Button", "BalachkaPill", UIParent)
    W.pill = pill
    pill:SetHeight(30)
    pill:SetFrameStrata("MEDIUM")
    pill:SetClampedToScreen(true)
    ns.Rounded(pill, "active", nil, true):SetAllPoints()
    local name = ns.Text(pill, 13, "medium")
    name:SetPoint("LEFT", 14, 0)
    name:SetText("Balachka")
    pill.nameWidth = name:GetUnboundedStringWidth()
    parts = ns.Counts(pill, 30)
    pill:SetScript("OnClick", OpenWaiting)
    pill:SetScript("OnEnter", function(self)
        local n = ns.Pings()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Whispers and chats you follow: %d\nReplies and mentions: %d\n@all: %d"]:format(n.dms, n.replies, n.alls))
        GameTooltip:Show()
    end)
    pill:SetScript("OnLeave", function() GameTooltip:Hide() end)

    toast = CreateFrame("Button", "BalachkaToast", UIParent)
    toast:SetSize(300, 50)
    toast:SetPoint("BOTTOMLEFT", pill, "TOPLEFT", 0, 6)
    toast:SetFrameStrata("HIGH")
    toast:SetClampedToScreen(true)
    ns.Rounded(toast, "active", nil, true):SetAllPoints()
    toast.name = ns.Text(toast, 13, "medium")
    toast.name:SetPoint("TOPLEFT", 14, -8)
    toast.name:SetWidth(272)
    toast.name:SetWordWrap(false)
    toast.text = ns.Text(toast, 12, "regular", "quote")
    toast.text:SetPoint("BOTTOMLEFT", 14, 8)
    toast.text:SetWidth(272)
    toast.text:SetWordWrap(false)
    toast:SetScript("OnClick", function()
        toast:Hide()
        if ns.Compact() then ns.SetView("full") end
        ns.Toggle(true, toast.id)
    end)
    toast:Hide()
end

function ns.DrawPill()
    pill:SetWidth(ns.DrawCounts(parts, 14 + pill.nameWidth + 12) + 2)
end

local rang, shows = -10, 0
function ns.Notify(c, m)
    local every = m.a and not ns.Hidden(c) and ns.Opt(c, "every")
    if m.out or not (m.ping or every or ns.IsDialog(c)) then return end
    -- The game itself rings for whispers, but not for our pictures.
    if (m.img or not ns.IsDialog(c)) and ns.Opt(c, "sound") and GetTime() - rang > 3 then
        rang = GetTime()
        PlaySound(SOUNDKIT.TELL_MESSAGE)
    end
    if W.frame:IsShown() or not ns.Opt(c, "popup") then return end
    toast.id = c.id
    local color = c.kind == "bn" and C.friend or ns.NameColor(m.a)
    toast.name:SetText(ns.Pic(m.a, 14) .. ns.Tint(m.a, color) .. (ns.IsDialog(c) and "" or ns.Tint(" • " .. c.title, C.muted)))
    toast.text:SetText(ns.Render(ns.Bare(m)))
    toast:Show()
    shows = shows + 1
    local mine = shows
    C_Timer.After(6, function() if mine == shows then toast:Hide() end end)
end

function ns.HideToast() if toast then toast:Hide() end end

-- Hints after "@" ------------------------------------------------------------------------

local box, hints, found = nil, {}, {}

local function Complete(name)
    local text = W.input:GetText()
    local at = text:match("^.*()@")
    if not at then return end
    W.input:SetText(text:sub(1, at) .. name .. " ")
    ns.Focus()
end

function ns.PickHint()
    if box:IsShown() and found[1] then
        Complete(found[1])
        return true
    end
end

function ns.DrawHints()
    local c = ns.db.convs[ns.active]
    local typed = W.input:GetText():match("@([^@]*)$")
    found = {}
    if c and typed and #typed <= 40 and not ns.IsDialog(c) and c.kind ~= "system" then
        local low, seen = ns.Lower(typed), {}
        local function Try(name)
            if #found < 6 and name and name ~= ns.me and not seen[name] and ns.Lower(name):sub(1, #low) == low then
                seen[name] = true
                found[#found + 1] = name
            end
        end
        if ns.CanAll(c) then Try("all") end
        for i = #c.msgs, 1, -1 do if not c.msgs[i].out then Try(c.msgs[i].a) end end
        if low ~= "" and c.kind == "guild" then
            local rest = {}
            for name in pairs(ns.guild or {}) do rest[#rest + 1] = name end
            table.sort(rest)
            for _, name in ipairs(rest) do Try(name) end
        end
    end
    for i = 1, 6 do
        local b, name = hints[i], found[i]
        b:SetShown(name ~= nil)
        if name then
            local color = name == "all" and C.mention or ns.NameColor(name)
            b.name:SetText((name == "all" and "" or ns.Pic(name, 14)) .. ns.Tint("@" .. name, color) .. (name == "all" and ns.Tint("  " .. L["notify everyone"], C.quote) or ""))
            b.key:SetShown(i == 1)
        end
    end
    box:SetHeight(#found * 26 + 12)
    box:SetShown(#found > 0)
end

function ns.BuildHints(f)
    box = CreateFrame("Frame", "BalachkaHints", f)
    box:SetSize(260, 40)
    box:SetPoint("BOTTOMLEFT", W.composer, "TOPLEFT", 12, 2)
    box:SetFrameStrata("DIALOG")
    box:EnableMouse(true)
    ns.Rounded(box, "active", nil, true):SetAllPoints()
    for i = 1, 6 do
        local b = CreateFrame("Button", nil, box)
        b:SetSize(260, 26)
        b:SetPoint("TOPLEFT", 0, -6 - (i - 1) * 26)
        b.name = ns.Text(b, 13, "medium")
        b.name:SetPoint("LEFT", 14, 0)
        b.key = ns.Text(b, 11, "regular", "quote")
        b.key:SetPoint("RIGHT", -14, 0)
        b.key:SetText("Tab")
        local light = ns.Fill(b, "hover", "BORDER")
        light:SetPoint("TOPLEFT", 6, 0)
        light:SetPoint("BOTTOMRIGHT", -6, 0)
        light:Hide()
        b:SetScript("OnEnter", function() light:Show() end)
        b:SetScript("OnLeave", function() light:Hide() end)
        b:SetScript("OnClick", function() Complete(found[i]) end)
        hints[i] = b
    end
    box:Hide()
end
