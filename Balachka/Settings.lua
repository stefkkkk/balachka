-- Settings: the language, and for each chat what it shows and when it calls. Shared by all characters.
local _, ns = ...

local W, C, L = ns.W, ns.color, ns.L
local LEFT, ROW = 150, 30

-- Values ---------------------------------------------------------------------------------

local DEFAULT = { show = true, count = true, mentions = true, every = false, sound = true, popup = true, repeats = true, ads = true }
-- The game's own lines: each kind can be shown in any chats; at first all of them are in System.
local LINES = {
    { "xp", "Experience" }, { "skill", "Professions and skills" }, { "loot", "Loot" }, { "money", "Money and currency" },
    { "rep", "Reputation" }, { "honor", "Honor" }, { "other", "Level-ups, other game and addon messages" },
}

-- How long the talk is kept, in days; 0: forever. Only these chats are kept from one login to the next.
local DAYS = { dm = 90, guild = 30, officer = 30 }
local STEPS = { 1, 3, 7, 14, 30, 60, 90, 180, 365, 0 }

-- All whispers share one set of settings.
local function KeyOf(c) return ns.IsDialog(c) and "dm" or c.id end

local function Get(key, name)
    local own = ns.settings.chats[key]
    if own and own[name] ~= nil then return own[name] end
    if DEFAULT[name] ~= nil then return DEFAULT[name] end
    if name == "days" then return DAYS[key] end
    if name == "feed" then return key ~= "system" and not key:find("^channel:") end -- the compact view
    return key == "system"
end

ns.Get = Get

function ns.Days(c)
    local key = KeyOf(c)
    return DAYS[key] and Get(key, "days")
end

local function Set(key, name, value)
    local own = ns.settings.chats[key] or {}
    ns.settings.chats[key] = own
    own[name] = value
end

function ns.Opt(c, name) return Get(KeyOf(c), name) end

-- A channel is hidden per character: the "+" panel and the cross on a channel do the same.
function ns.Hidden(c)
    if ns.IsDialog(c) then return false end
    if c.kind == "channel" then return ns.db.hidden[c.title] == true end
    return not ns.Opt(c, "show")
end

local function Reachable(c)
    return c.live or c.kind == "say" or c.kind == "officer" and IsInGuild()
end

-- Whether a chat stands in the lists of both views: the party always does, a raid also while its talk is kept.
function ns.Listed(c)
    return Reachable(c) or c.kind == "party" or (c.kind == "raid" or c.kind == "instance") and #c.msgs > 0
end

-- Whether a kind of line is shown anywhere at all.
function ns.Wanted(kind)
    if Get("system", kind) then return true end
    for key, own in pairs(ns.settings.chats) do if key ~= "system" and own[kind] then return true end end
    return false
end

-- One line of the game goes to every chat chosen for its kind. When none of them is there now
-- (loot is set to Party, but there is no party), it goes to System rather than nowhere.
function ns.PrintLine(kind, text, color)
    local chosen, shown = false, false
    for key, own in pairs(ns.settings.chats) do
        if key ~= "system" and own[kind] then
            chosen = true
            local c = key == "say" and ns.Conv("say") or ns.db.convs[key]
            if c and Reachable(c) and not ns.Hidden(c) then
                ns.Add(c, { x = text, sys = true, out = true, c = color })
                shown = true
            end
        end
    end
    if Get("system", kind) or chosen and not shown then ns.Print(text, color) end
end

-- Panel ----------------------------------------------------------------------------------

local panel, page, left, right = nil, "general", nil, nil
-- The settings need the full window. When they close, the compact view follows if opts.after is set:
-- "hand" when the player chose it, "auto" when a group did.
local tabs, rows = {}, {}

local function Scroller(parent)
    local s = CreateFrame("ScrollFrame", nil, parent)
    s.content = CreateFrame("Frame", nil, s)
    s.content:SetSize(1, 1)
    s:SetScrollChild(s.content)
    s:EnableMouseWheel(true)
    function s.To(v)
        s:SetVerticalScroll(math.max(0, math.min(v, math.max(0, s.content:GetHeight() - s:GetHeight()))))
    end
    s:SetScript("OnMouseWheel", function(self, delta) self.To(self:GetVerticalScroll() - delta * 40) end)
    return s
end

local function Pages()
    local list = { { "general", L["General"] }, { nil, L["Chats"] }, { "dm", L["Whispers"] }, { "guild", L["Guild"] } }
    if ns.db.convs.officer then list[#list + 1] = { "officer", L["Officers"] } end
    list[#list + 1] = { "party", L["Party"] }
    list[#list + 1] = { "raid", L["Raid"] }
    list[#list + 1] = { "instance", L["Instance"] }
    list[#list + 1] = { "say", L["Nearby"] }
    local channels = {}
    for id, c in pairs(ns.db.convs) do
        if c.kind == "channel" then channels[#channels + 1] = { id, c.title } end
    end
    table.sort(channels, function(a, b) return a[2] < b[2] end)
    for _, ch in ipairs(channels) do list[#list + 1] = ch end
    list[#list + 1] = { "system", L["System"] }
    return list
end

local function Tab(i)
    if tabs[i] then return tabs[i] end
    local b = CreateFrame("Button", nil, left.content)
    b:SetSize(LEFT, ROW)
    b.bg = ns.Fill(b, "active", nil, "row")
    b.bg:SetAllPoints()
    b.text = ns.Text(b, 13, "medium")
    b.text:SetPoint("LEFT", 16, 0)
    b.text:SetWidth(LEFT - 24)
    b.text:SetWordWrap(false)
    b:SetScript("OnEnter", function() b.bg:SetShown(b.page ~= nil) end)
    b:SetScript("OnLeave", function() b.bg:SetShown(b.page ~= nil and b.page == page) end)
    b:SetScript("OnClick", function()
        if not b.page then return end
        page = b.page
        right:SetVerticalScroll(0)
        ns.DrawSettings()
    end)
    tabs[i] = b
    return b
end

local function Paint(tex, c) tex:SetVertexColor(c[1], c[2], c[3]) end

local function Mark(parent, file, size)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(ns.MEDIA .. file .. ".tga")
    t:SetSize(size, size)
    return t
end

-- One pool of rows serves as headings, notes, switches, choices and the text size.
local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, right.content)
    r.hover = ns.Rounded(r, "hover")
    r.hover:SetAllPoints()
    r.hover:Hide()
    r.text = ns.Text(r, 13, "regular")
    r.track = Mark(r, "pill", 16)
    r.track:SetTextureSliceMargins(8, 8, 8, 8)
    r.track:SetWidth(30)
    r.track:SetPoint("RIGHT", -10, 0)
    r.knob = CreateFrame("Frame", nil, r)
    r.knob:SetSize(12, 12)
    r.dot = Mark(r.knob, "circle", 12)
    r.dot:SetPoint("CENTER")
    r.ring = Mark(r, "circle", 16)
    r.ring:SetPoint("RIGHT", -10, 0)
    r.box = r:CreateTexture(nil, "ARTWORK") -- the client's own check box and radio button
    r.box:SetPoint("CENTER", r, "RIGHT", -22, 0)
    r.check = r:CreateTexture(nil, "OVERLAY")
    r.check:SetPoint("CENTER", r.box)
    r.minus = ns.IconButton(r, "textminus", 18, function() r.step(-1) ns.DrawSettings() end)
    r.plus = ns.IconButton(r, "textplus", 18, function() r.step(1) ns.DrawSettings() end)
    r.plus:SetPoint("RIGHT", -4, 0)
    r.value = ns.Text(r, 13, "medium")
    r.value:SetPoint("RIGHT", r.plus, "LEFT", -4, 0)
    r.minus:SetPoint("RIGHT", r.value, "LEFT", -4, 0)
    r:SetScript("OnEnter", function() r.hover:SetShown(r.run ~= nil) end)
    r:SetScript("OnLeave", function() r.hover:Hide() end)
    r:SetScript("OnClick", function()
        if not r.run then return end
        r.run()
        ns.RefillFeed()
        ns.Changed()
        ns.DrawSettings()
    end)
    rows[i] = r
    return r
end

-- What was switched off must not leave its numbers, or the chat itself, behind.
local function Settle(key, name)
    if name ~= "show" and name ~= "count" and name ~= "mentions" then return end
    if not key:find("^channel:") and Get(key, name) then return end
    if key:find("^channel:") and name ~= "show" and Get(key, name) then return end
    for _, c in pairs(ns.db.convs) do
        if KeyOf(c) == key then
            if name ~= "mentions" then c.unread = 0 end
            if name ~= "count" then c.replies, c.alls = nil, nil end
            if name == "show" then ns.StepOut(c.id) end
        end
    end
end

local function Content()
    local list = {}
    local function Put(kind, text, on, run) list[#list + 1] = { kind = kind, text = L[text], on = on, run = run } end
    if page == "general" then
        Put("head", "Language")
        for _, lang in ipairs(ns.LANGUAGES) do
            Put("choice", lang[2], ns.Language() == lang[1], function() ns.SetLanguage(lang[1]) end)
        end
        Put("head", "Look")
        for _, theme in ipairs(ns.THEMES) do
            Put("choice", theme[2], ns.Theme() == theme[1], function() ns.SetTheme(theme[1]) end)
        end
        Put("size", "Text size", ns.db.opts.size, ns.SetTextSize)
        Put("head", "Compact view")
        Put("switch", "Turn on now", ns.db.opts.after ~= nil, function()
            local o = ns.db.opts
            o.after = not o.after and "hand" or nil
            if o.after then ns.CloseSettings() end -- to be seen at once
        end)
        Put("switch", "Turn on by itself in a party or raid", ns.settings.autoCompact ~= false, function()
            ns.settings.autoCompact = ns.settings.autoCompact == false
            local o = ns.db.opts
            if ns.settings.autoCompact and IsInGroup() then o.after = o.after or "auto" elseif o.after == "auto" then o.after = nil end
        end)
        Put("size", "Background", (ns.settings.shade or 60) .. "%", function(delta)
            ns.settings.shade = math.max(0, math.min(100, (ns.settings.shade or 60) + delta * 10))
        end)
        return list
    end
    local function Switch(name, text)
        Put("switch", text, Get(page, name), function()
            Set(page, name, not Get(page, name))
            Settle(page, name)
        end)
    end
    local channel = page:match("^channel:(.+)$")
    if channel then
        Put("switch", "Show in the chat list", not ns.db.hidden[channel], function()
            ns.db.hidden[channel] = not ns.db.hidden[channel] or nil
            if ns.db.hidden[channel] then Settle(page, "show") end
        end)
    elseif page ~= "dm" then
        Switch("show", "Show in the chat list")
    end
    Switch("feed", "Show in the compact view")
    if page ~= "system" then
        Put("head", "Notifications")
        Switch("count", "Count unread messages")
        if page ~= "dm" then
            Switch("mentions", "Notify about @mentions, replies and @all")
            Switch("every", "Notify about every message")
            Switch("sound", "Sound")
        end
        Switch("popup", "Pop-up when the window is folded")
    end
    if channel and ns.GameChannel(ns.db.convs[page]) then
        Put("head", "Spam filter")
        Switch("repeats", "Hide a message repeated within 5 minutes")
        Switch("ads", "Hide sellers of boosts and gold")
        Put("note", "Friends, guild mates and those who mention you are never hidden. A click on the chat's header shows what was hidden.")
    end
    Put("head", "History")
    if DAYS[page] then
        local days = Get(page, "days")
        Put("size", "Days to keep messages", days > 0 and days or L["Forever"], function(delta)
            for i, step in ipairs(STEPS) do
                if step == days then return Set(page, "days", STEPS[math.max(1, math.min(#STEPS, i + delta))]) end
            end
        end)
        Put("note", "What is older is deleted at the next login.")
    elseif page == "party" or page == "raid" or page == "instance" then
        Put("note", "Cleared at a login when you are no longer in the group.")
    else
        Put("note", "Cleared at each login.")
    end
    if page ~= "dm" then
        Put("head", "Game lines shown here")
        for _, line in ipairs(LINES) do Switch(line[1], line[2]) end
        if page ~= "system" then Put("note", "If you are in none of the chosen chats right now, the line goes to System.") end
    end
    return list
end

function ns.DrawSettings()
    if not panel:IsShown() then return end
    local pages = Pages()
    for i, p in ipairs(pages) do
        local b = Tab(i)
        b.page = p[1]
        b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        b.bg:SetShown(p[1] ~= nil and p[1] == page)
        b.text:SetText(p[2])
        local c = p[1] and C.text or C.muted
        b.text:SetTextColor(c[1], c[2], c[3])
        b:Show()
    end
    for i = #pages + 1, #tabs do tabs[i]:Hide() end
    left.content:SetSize(LEFT, #pages * ROW)

    local width, y = panel:GetWidth() - LEFT - 20, 4
    local list = Content()
    for i, e in ipairs(list) do
        local r = Row(i)
        local switch, choice, size = e.kind == "switch", e.kind == "choice", e.kind == "size"
        r.run, r.step = not size and e.run or nil, size and e.run or nil
        if not r.run then r.hover:Hide() end
        ns.SetFont(r.text, e.kind == "head" and "semibold" or "regular", e.kind == "note" and 12 or 13)
        local c = e.kind == "head" and C.head or e.kind == "note" and C.muted or C.text
        r.text:SetTextColor(c[1], c[2], c[3])
        r.text:SetText(e.text)
        r.text:SetWidth(width - (size and 110 or (switch or choice) and 62 or 20))
        r.text:ClearAllPoints()
        if e.kind == "head" then r.text:SetPoint("BOTTOMLEFT", 10, 6) else r.text:SetPoint("LEFT", 10, 0) end
        r.track:SetShown(switch)
        r.ring:SetShown(choice)
        r.knob:SetShown(switch or choice and e.on)
        r.knob:ClearAllPoints()
        if switch then
            r.knob:SetPoint("CENTER", r.track, "CENTER", e.on and 7 or -7, 0)
            r.dot:SetSize(12, 12)
            Paint(r.track, e.on and C.accent or C.line)
            Paint(r.dot, e.on and C.onAccent or C.muted)
        elseif choice then
            r.knob:SetPoint("CENTER", r.ring, "CENTER")
            r.dot:SetSize(8, 8)
            Paint(r.ring, e.on and C.accent or C.line)
            Paint(r.dot, C.onAccent)
        end
        local art = ns.IsArt()
        r.box:SetShown(art and (switch or choice))
        r.check:SetShown(art and (switch or choice) and e.on or false)
        if art then
            r.track:Hide()
            r.ring:Hide()
            r.knob:Hide()
            local size = choice and 18 or 26
            r.box:SetTexture("Interface\\Buttons\\" .. (choice and "UI-RadioButton" or "UI-CheckBox-Up"))
            r.box:SetSize(size, size)
            r.box:SetTexCoord(0, choice and 0.25 or 1, 0, 1)
            r.check:SetTexture("Interface\\Buttons\\" .. (choice and "UI-RadioButton" or "UI-CheckBox-Check"))
            r.check:SetSize(size, size)
            r.check:SetTexCoord(choice and 0.25 or 0, choice and 0.5 or 1, 0, 1)
        end
        r.minus:SetShown(size)
        r.plus:SetShown(size)
        r.value:SetText(size and tostring(e.on) or "")
        r.minus.icon:SetTexture(ns.MEDIA .. (e.text == L["Text size"] and "textminus" or "minus") .. ".tga")
        r.plus.icon:SetTexture(ns.MEDIA .. (e.text == L["Text size"] and "textplus" or "plus") .. ".tga")
        local h = math.max(ROW, math.ceil(r.text:GetStringHeight()) + 12) + (e.kind == "head" and i > 1 and 10 or 0)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 6, -y)
        r:SetSize(width, h)
        r:Show()
        y = y + h
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    right.content:SetSize(width + 12, y + 8)
    left.To(left:GetVerticalScroll())
    right.To(right:GetVerticalScroll())
end

function ns.CloseSettings()
    if not panel or not panel:IsShown() then return end
    panel:Hide()
    local after = ns.db.opts.after
    if after then
        local auto = after == "auto" or nil
        ns.db.opts.after = nil
        ns.SetView("compact")
        ns.db.opts.auto = auto
    end
    ns.GroupChanged()
    ns.Changed()
end

function ns.OpenSettings(to)
    if to then page = to end
    if ns.Compact() then
        local after = ns.db.opts.auto and "auto" or "hand"
        ns.SetView("full")
        ns.db.opts.after = after
    end
    W.picker:Hide()
    W.copy:Hide()
    BalachkaHints:Hide()
    if BalachkaChannels:IsShown() then ns.ToggleChannels() end
    ns.StopEdit()
    W.input:ClearFocus()
    panel:Show()
    ns.DrawSettings()
end

function ns.BuildSettings(f, header)
    panel = CreateFrame("Frame", "BalachkaSettingsPanel", f)
    panel:SetAllPoints()
    panel:SetFrameStrata("HIGH")
    panel:SetFrameLevel(panel:GetFrameLevel() + 10)
    panel:EnableMouse(true)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function() end) -- the chat below must not scroll
    ns.Fill(panel, "window", nil, "stone"):SetAllPoints()
    ns.Border(panel, "gold", W.frame)
    ns.Plate(panel)
    local side = ns.Fill(panel, "sidebar", "BORDER", "marble")
    side:SetPoint("TOPLEFT", 0, -header)
    side:SetPoint("BOTTOMLEFT")
    side:SetWidth(LEFT)
    local line = ns.Fill(panel, "line", "BORDER")
    line:SetPoint("TOPLEFT", 0, -header)
    line:SetPoint("TOPRIGHT", 0, -header)
    line:SetHeight(1)

    local drag = CreateFrame("Button", nil, panel)
    drag:SetPoint("TOPLEFT")
    drag:SetPoint("TOPRIGHT")
    drag:SetHeight(header)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() f:StartMoving() end)
    drag:SetScript("OnDragStop", function() ns.SavePlace(f) end)
    local title = ns.Text(drag, 15, "semibold")
    title:SetPoint("LEFT", 16, 0)
    ns.Static(title, "Settings")
    local close = ns.IconButton(drag, "close", 14, ns.CloseSettings)
    close:SetPoint("RIGHT", -10, 0)

    left = Scroller(panel)
    left:SetPoint("TOPLEFT", 0, -header - 7)
    left:SetPoint("BOTTOMLEFT", 0, 6)
    left:SetWidth(LEFT)
    right = Scroller(panel)
    right:SetPoint("TOPLEFT", LEFT, -header - 5)
    right:SetPoint("BOTTOMRIGHT", 0, 6)
    f:HookScript("OnSizeChanged", ns.DrawSettings)
    panel:Hide()
end
