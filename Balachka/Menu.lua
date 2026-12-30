-- The menu at the mouse; first of all of a player: right click on a name in a chat, in the feed or in the list. It is our own,
-- because opening the game's player menu from an addon taints it.
local _, ns = ...

local W, L = ns.W, ns.L
local WIDTH, ROW = 210, 26
local menu, shade, items = nil, nil, {}

local function Item(i)
    if items[i] then return items[i] end
    local b = CreateFrame("Button", nil, menu)
    b:SetSize(WIDTH - 12, ROW)
    b:SetPoint("TOPLEFT", 6, -34 - (i - 1) * ROW)
    local light = ns.Rounded(b, "hover", "BORDER")
    light:SetAllPoints()
    light:Hide()
    b.text = ns.Text(b, 13, "regular")
    b.text:SetPoint("LEFT", 8, 0)
    b.text:SetWidth(WIDTH - 28)
    b.text:SetWordWrap(false)
    b:SetScript("OnEnter", function() light:Show() end)
    b:SetScript("OnLeave", function() light:Hide() end)
    b:SetScript("OnClick", function()
        shade:Hide()
        b.run()
    end)
    items[i] = b
    return b
end

-- One can invite to a channel made by players; the game's own ones take everyone.
local function OwnChannels()
    local list = {}
    for _, c in pairs(ns.db.convs) do
        if c.kind == "channel" and c.live and ns.OwnChannel(c) then list[#list + 1] = c end
    end
    table.sort(list, function(a, b) return a.title < b.title end)
    return list
end

local function Actions(name, addr, from, m, chat)
    local list, c = {}, chat or ns.db.convs[ns.active]
    local function Put(text, run) list[#list + 1] = { text, run } end
    if m and chat and not m.sys and not m.hidden then
        if not ns.ReadOnly(m) then Put(L["Reply to this message"], function() ns.ReplyIn(chat, m) end) end
        if ns.CanReact(chat, m) then Put(L["React to this message"], function() ns.PickReaction(chat, m) end) end
    end
    Put(L["Write a whisper"], function() ns.WhisperTo(addr) end)
    if from ~= "list" and not ns.IsDialog(c) and c.kind ~= "system" then
        Put(L["Mention here"], function()
            if ns.active ~= c.id then ns.Select(c.id) end
            W.input:Insert("@" .. name .. " ")
            ns.Focus()
        end)
    end
    Put(L["Invite to the party"], function() C_PartyInfo.InviteUnit(addr) end)
    if ChannelInvite then
        for i, ch in ipairs(OwnChannels()) do
            if i <= 4 then Put(L["Invite to %s"]:format(ch.title), function() ChannelInvite(ch.addr, addr) end) end
        end
    end
    if CanGuildInvite and CanGuildInvite() and not (ns.guild and ns.guild[name]) then
        Put(L["Invite to the guild"], function() C_GuildInfo.Invite(addr) end)
    end
    Put(L["Copy the name"], function() ns.CopyText(name, true) end)
    if not (ns.friends and ns.friends[name]) then Put(L["Add to friends"], function() C_FriendList.AddFriend(addr) end) end
    if not C_FriendList.IsIgnored(addr) then Put(L["Ignore"], function() C_FriendList.AddIgnore(addr) end) end
    local dialog = ns.db.convs["dm:" .. name]
    if from == "list" and dialog then Put(L["Close the dialog"], function() ns.Close(dialog.id) end) end
    return list
end

-- "m" is the message whose author was clicked, in "chat".
function ns.PlayerMenu(addr, from, m, chat)
    local name = ns.Key(addr)
    if not name or name == ns.me or name == "?" then return end
    ns.ShowMenu(name, ns.NameColor(name), Actions(name, addr, from, m, chat))
end

function ns.ShowMenu(title, color, list)
    menu.title:SetText(title)
    menu.title:SetTextColor(color[1], color[2], color[3])
    for i, a in ipairs(list) do
        local b = Item(i)
        b.text:SetText(a[1])
        b.run = a[2]
        b:Show()
    end
    for i = #list + 1, #items do items[i]:Hide() end
    menu:SetHeight(#list * ROW + 42)
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale + 4, y / scale)
    shade:Show()
end

function ns.BuildMenu()
    -- Covers the screen while the menu is open, so that a click anywhere closes it.
    shade = CreateFrame("Button", "BalachkaMenuShade", UIParent)
    shade:SetAllPoints()
    shade:SetFrameStrata("FULLSCREEN")
    shade:RegisterForClicks("LeftButtonDown", "RightButtonDown")
    shade:SetScript("OnClick", function() shade:Hide() end)
    menu = CreateFrame("Frame", "BalachkaMenu", shade)
    menu:SetSize(WIDTH, 60)
    menu:SetPoint("CENTER")
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    ns.Rounded(menu, "active", nil, true):SetAllPoints()
    menu.title = ns.Text(menu, 13, "semibold")
    menu.title:SetPoint("TOPLEFT", 14, -11)
    menu.title:SetWidth(WIDTH - 28)
    menu.title:SetWordWrap(false)
    shade:Hide()
end
