-- Which channels the character is in, and the panel to join, create, hide and leave them.
local _, ns = ...

local W, C, L = ns.W, ns.color, ns.L
local WIDTH, ROW = 340, 28
local rows, panel, input, note = {}, nil, nil, nil

-- "Trade - City" and "Trade - Stormwind" are one conversation; "my-channel" stays whole.
function ns.ChannelBase(name)
    return name:match("^(.-) %- ") or name
end

local function Joined()
    local list, raw = {}, { GetChannelList() }
    for i = 1, #raw - 2, 3 do -- number, name, disabled (joined, but silent in this zone)
        if type(raw[i + 1]) == "string" then list[#list + 1] = { index = raw[i], name = raw[i + 1], off = raw[i + 2] or nil } end
    end
    return list
end

-- Show what the character can write to now, not only what has already spoken.
function ns.SyncChannels()
    for _, c in pairs(ns.db.convs) do c.live, c.off = nil, nil end
    for _, ch in ipairs(Joined()) do
        local c = ns.Conv("channel", ns.ChannelBase(ch.name), ch.name)
        c.live, c.index, c.off = true, ch.index, ch.off
    end
    if IsInGuild() then ns.Conv("guild").live = true end
    ns.Conv("party") -- always in the lists, see ns.Listed
    if IsInRaid() then ns.Conv("raid").live = true elseif IsInGroup() then ns.Conv("party").live = true end
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then ns.Conv("instance").live = true end
    if panel and panel:IsShown() then ns.DrawChannels() end
    ns.Changed()
end

local function Find(name)
    for _, ch in ipairs(Joined()) do
        if ns.ChannelBase(ch.name):lower() == ns.ChannelBase(name):lower() then return ch end
    end
end

function ns.JoinChannel(name, password)
    local function Opened()
        local ch = Find(name)
        if not ch then return false end
        ns.SyncChannels()
        ns.db.hidden[ns.ChannelBase(ch.name)] = nil
        panel:Hide()
        ns.Select("channel:" .. ns.ChannelBase(ch.name))
        return true
    end
    if Opened() then return end
    note:SetText(L["Joining %s…"]:format(name))
    JoinPermanentChannel(name, password, DEFAULT_CHAT_FRAME:GetID(), 1)
    -- The server answers a little later; a refusal comes only as a notice in the game's chat.
    C_Timer.After(2, function()
        if not Opened() then
            note:SetText(L["Could not join. Check the name (no spaces, no leading digit) and password"])
        end
    end)
end

local function Submit()
    local name, password = strtrim(input:GetText()):match("^(%S+)%s*(%S*)$")
    if not name then
        note:SetText(L["Type a name, then a space and the password if there is one"])
        return
    end
    input:SetText("")
    ns.JoinChannel(name, password ~= "" and password or nil)
end

local function Leave(name)
    LeaveChannelByName(name)
    local id = "channel:" .. ns.ChannelBase(name)
    ns.db.convs[id] = nil
    if ns.active == id then ns.Select("say") end
    C_Timer.After(1, ns.SyncChannels)
end

local function TextButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(ROW)
    b.text = ns.Text(b, 12, "medium", "accent")
    b.text:SetPoint("RIGHT")
    b:SetScript("OnEnter", function() b.text:SetTextColor(C.text[1], C.text[2], C.text[3]) end)
    b:SetScript("OnLeave", function() b.text:SetTextColor(C.accent[1], C.accent[2], C.accent[3]) end)
    return b
end

local function Action(b, label, run)
    b:SetShown(label ~= nil)
    if not label then return end
    b.text:SetText(label)
    b:SetWidth(b.text:GetUnboundedStringWidth() + 4)
    b:SetScript("OnClick", run)
end

local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Frame", nil, panel)
    r:SetSize(WIDTH - 32, ROW)
    r:SetPoint("TOPLEFT", 16, -92 - (i - 1) * ROW)
    r.second = TextButton(r)
    r.second:SetPoint("RIGHT")
    r.first = TextButton(r)
    r.first:SetPoint("RIGHT", -52, 0)
    r.name = ns.Text(r, 13, "regular")
    r.name:SetPoint("LEFT")
    r.name:SetWidth(170)
    r.name:SetWordWrap(false)
    rows[i] = r
    return r
end

function ns.DrawChannels()
    local n, seen = 0, {}
    for _, ch in ipairs(Joined()) do
        n = n + 1
        local r, base, name = Row(n), ns.ChannelBase(ch.name), ch.name
        seen[base] = true
        r.name:SetText(ch.index .. "  " .. base .. (ch.off and " (" .. L["not here"] .. ")" or ""))
        Action(r.first, ns.db.hidden[base] and L["Show"] or L["Hide"], function()
            ns.db.hidden[base] = not ns.db.hidden[base] or nil
            if ns.db.hidden[base] then
                ns.MarkRead(ns.Conv("channel", base))
                ns.StepOut("channel:" .. base)
            end
            ns.DrawChannels()
            ns.Changed()
        end)
        Action(r.second, L["Leave"], function() Leave(name) end)
        r:Show()
    end
    for _, name in ipairs({ EnumerateServerChannels() }) do
        if type(name) == "string" and not seen[ns.ChannelBase(name)] then
            n = n + 1
            local r = Row(n)
            r.name:SetText(name)
            Action(r.first)
            Action(r.second, L["Join"], function() ns.JoinChannel(name) end)
            r:Show()
        end
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    panel:SetHeight(104 + n * ROW)
end

function ns.BuildChannels(f, left, top)
    panel = CreateFrame("Frame", "BalachkaChannels", f)
    panel:SetSize(WIDTH, 104)
    panel:SetPoint("TOPLEFT", left + 10, -top - 8)
    panel:SetFrameStrata("DIALOG")
    panel:EnableMouse(true)
    ns.Rounded(panel, "active", nil, true):SetAllPoints()
    local title = ns.Text(panel, 14, "semibold")
    title:SetPoint("TOPLEFT", 16, -12)
    ns.Static(title, "Channels")
    local close = ns.IconButton(panel, "close", 12, function() panel:Hide() end)
    close:SetPoint("TOPRIGHT", -8, -8)

    local bg = ns.Rounded(panel, "window", "BORDER", true)
    bg:SetPoint("TOPLEFT", 14, -36)
    bg:SetSize(WIDTH - 28, 30)
    input = CreateFrame("EditBox", "BalachkaChannelInput", panel)
    ns.Font(input, "regular", 13)
    ns.Paint(input, "text", "text")
    input:SetAutoFocus(false)
    input:SetPoint("TOPLEFT", 26, -36)
    input:SetSize(WIDTH - 52, 30)
    local hint = ns.Text(input, 13, "regular", "muted")
    hint:SetPoint("LEFT")
    ns.Static(hint, "Channel name, password if you like")
    input:SetScript("OnTextChanged", function(self) hint:SetShown(self:GetText() == "") end)
    input:SetScript("OnEnterPressed", Submit)
    input:SetScript("OnEscapePressed", function() panel:Hide() end)
    note = ns.Text(panel, 11, "regular", "quote")
    note:SetPoint("TOPLEFT", 16, -72)
    note:SetWidth(WIDTH - 32)
    note:SetWordWrap(false)
    panel:Hide()
end

function ns.ToggleChannels()
    if panel:IsShown() then return panel:Hide() end
    note:SetText(L["Enter joins the channel, or creates it if there is none"])
    ns.DrawChannels()
    panel:Show()
end
