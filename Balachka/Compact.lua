-- The compact view: a see-through feed of the chosen chats for playing, with the field only while typing.
-- The mouse goes through it to the game, except for links, the strip at the bottom and the edges.
local _, ns = ...

local W, C, L = ns.W, ns.color, ns.L
local STRIP, SIDEBAR, NOTICE = 26, 214, 24
local LIFT, TYPING = 19, 40 -- the field stands above the strip
local feed, strip, counts, ruler, down
local chips, refs = {}, {}
local drawn -- the chat the feed was last filled for, "" for all

function ns.Compact() return ns.db.opts.view == "compact" end

-- Each view keeps its own place and size.
function ns.Place()
    local o = ns.db.opts
    if not ns.Compact() then return o, 640, 400 end
    o.compact = o.compact or { x = o.x, y = o.y }
    return o.compact, 380, 170
end

function ns.InFeed(c) return ns.Opt(c, "feed") and not ns.Hidden(c) end

-- The filter: only the open chat, or all the chats chosen in the settings. Under the chat lockdown the
-- feed cannot be filled anew, so it takes everything until the end.
local function Only() return ns.db.opts.only and not ns.Locked() end

function ns.InSight(c)
    if Only() then return c.id == ns.active end
    return not ns.IsDialog(c) and ns.InFeed(c) -- a whisper among the rest is easy to miss: it stays counted
end

local function Shown(c)
    if Only() then return c.id == ns.active end
    return ns.InFeed(c)
end

-- Feed -----------------------------------------------------------------------------------

-- What a link in the feed points to.
function ns.Ref(n) return refs[tonumber(n or "")] end

local function Player(m, c)
    local color = m.out and C.accent or c.kind == "bn" and C.friend or ns.NameColor(m.a)
    local name = ns.Tint(m.out and L["You"] or m.a, color)
    if m.out or c.kind == "bn" then return name end
    local tag = ns.Tag(m.a)
    return "|Hplayer:" .. (m.addr or c.kind == "dm" and c.addr or m.a) .. ":b" .. #refs .. "|h" .. name .. "|h" .. tag
end

-- A class or a level found out later goes into the lines already shown.
local stale
function ns.FeedLearned(name)
    if stale or not feed then return end
    for _, r in ipairs(refs) do
        if r.m.a == name or ns.IsDialog(r.c) and r.c.title == name or r.m.sys and r.m.x:find(name, 1, true) then
            return ns.FeedChanged()
        end
    end
end

local REPLY = "|Hbalachkareply:%d|h|T%sreply.tga:13:13:0:0:64:64:0:64:0:64:%s|t|h "

local function Line(c, m)
    if m.sys then
        local color = m.c or C.muted
        refs[#refs + 1] = { c = c, m = m }
        feed:AddMessage(ns.Render(m.x, true, true), color[1], color[2], color[3])
        return
    end
    refs[#refs + 1] = { c = c, m = m }
    local who = Player(m, c)
    local only = Only() -- then the chat is known
    if not only and ns.IsDialog(c) then
        if m.out then who = who .. " » " .. ns.Tint(c.title, c.kind == "bn" and C.friend or ns.NameColor(c.title)) .. (c.kind == "dm" and ns.Tag(c.title) or "") end
    elseif not only then
        who = "|Hbalachkachat:" .. c.id .. "|h" .. ns.Tint("[" .. c.title .. "]", ns.ChannelColor(c)) .. "|h " .. who
    end
    local text = (m.img and L["Picture"] or ns.Render(m.x)) .. ns.ReactionText(m)
    if not m.hidden then who = REPLY:format(#refs, ns.MEDIA, ns.IconHex(C.muted)) .. who end
    feed:AddMessage(who .. ": " .. text, C.text[1], C.text[2], C.text[3])
end

function ns.Feed(c, m)
    if not feed or not Shown(c) then return end
    pinned = nil
    Line(c, m)
end

-- Secret lines (dungeons under the chat lockdown) can be shown, but not kept: they are only added.
function ns.FeedSecret(key, format, ...)
    if feed and ns.Get(key, "feed") then feed:AddMessage(format:format(...), C.text[1], C.text[2], C.text[3]) end
end

-- A secret line of the game: its kind is unknown, so it goes where System goes.
function ns.FeedLine(text, r, g, b)
    if feed and ns.Get("system", "feed") then feed:AddMessage(text, r or 1, g or 1, b or 1) end
end

-- Opens the feed at the "New messages" line: as many of the newest lines as do not fit below it stay out of sight.
local pinned -- how many lines there are from the first new one on, while the feed stands at it
local function ScrollBack(count)
    pinned = count
    feed:SetScrollOffset(0)
    local room, lines = feed:GetHeight(), feed:GetNumMessages()
    ruler:SetFont(ns.font.medium, ns.db.opts.size, "")
    ruler:SetWidth(feed:GetWidth())
    for i = lines - count, lines do -- from the line itself
        ruler:SetText((feed:GetMessageInfo(i)))
        room = room - ruler:GetStringHeight() - 2
        if room < 0 then return feed:SetScrollOffset(lines - i + 1) end
    end
end

-- The arrow at the corner shows while the newest lines are out of sight.
function ns.FeedScrolled() down:SetShown(not feed:AtBottom()) end

function ns.FeedDown()
    pinned = nil
    feed:ScrollToBottom()
    ns.FeedScrolled()
    ns.Changed() -- what waited for the end of reading is drawn now
end

-- The first line not seen yet among the chats shown together.
function ns.FeedMark()
    if not ns.Compact() or Only() then return end
    local first
    for _, c in pairs(ns.db.convs) do
        local m = c.fresh and ns.InSight(c) and c.msgs[math.max(1, #c.msgs - c.fresh + 1)]
        if m and (not first or m.t < first.t) then first = m end
    end
    return first
end

-- Lines already shown have changed: drawn once a frame, and not while the player reads above.
function ns.FeedChanged()
    stale = true
    ns.Changed()
end

function ns.RefillFeed()
    if not feed or ns.Locked() then return end
    local list, only = {}, Only()
    stale = nil
    local back = drawn == (only and ns.active or "") and feed:GetScrollOffset() or 0 -- the same chat stays where it was scrolled
    drawn = only and ns.active or ""
    for _, c in pairs(ns.db.convs) do
        if Shown(c) then
            for i = math.max(1, #c.msgs - (only and 79 or 39)), #c.msgs do list[#list + 1] = { c = c, m = c.msgs[i], i = i } end
        end
    end
    table.sort(list, function(a, b)
        if a.m.t ~= b.m.t then return a.m.t < b.m.t end
        if a.c.id ~= b.c.id then return a.c.id < b.c.id end
        return a.i < b.i
    end)
    feed:Clear()
    refs = {}
    pinned = nil
    local after -- the lines from the first new message on
    local from = math.max(1, #list - 79)
    for i = from, #list do
        -- Among all the chats together the mark may be older than what is drawn.
        if list[i].m == ns.mark or i == from and not only and ns.mark and ns.mark.t < list[i].m.t then
            feed:AddMessage("— " .. L["New messages"] .. " —", C.accent[1], C.accent[2], C.accent[3])
            after = i
        end
        Line(list[i].c, list[i].m)
    end
    if after and ns.toMark then ScrollBack(#list - after + 1) else feed:SetScrollOffset(back) end
    ns.toMark = nil
    ns.FeedScrolled()
    if only and #list == 0 then feed:AddMessage(L["No messages here yet"], C.muted[1], C.muted[2], C.muted[3]) end
end

-- View -----------------------------------------------------------------------------------

function ns.LayoutCompact()
    if not strip then return end
    local compact, typing, notice = ns.Compact(), W.composer:IsShown(), W.noticeBar:IsShown()
    strip:SetShown(compact)
    W.target:SetShown(compact)
    feed:SetPoint("BOTTOMRIGHT", -10, STRIP + (typing and TYPING or 0) + (notice and NOTICE + (typing and 0 or TYPING) or 0))
    if compact and pinned then -- the field takes room from the feed: the first new line stays in sight
        ScrollBack(pinned)
        ns.FeedScrolled()
    end
end

local function PlaceTarget()
    local width = 0
    if ns.Compact() then
        local c = ns.db.convs[ns.active]
        local color = ns.IsDialog(c) and (c.kind == "bn" and C.friend or ns.NameColor(c.title)) or ns.ChannelColor(c)
        W.target:SetText(c.title)
        W.target:SetTextColor(color[1], color[2], color[3])
        width = math.min(110, math.ceil(W.target:GetUnboundedStringWidth()) + 1)
        W.target:SetWidth(width)
        width = width + 8
    end
    W.input:SetPoint("BOTTOMLEFT", 24 + width, 9)
end

-- Chats one can write to from the feed, in a steady order.
local ORDER = { party = 1, raid = 2, instance = 3, guild = 4, officer = 5, dm = 6, bn = 7, say = 8, channel = 9 }
local function Chats(all)
    local list, now = {}, time()
    for _, c in pairs(ns.db.convs) do
        local open = ns.IsDialog(c) and not c.closed and (all or c.last > now - 3600) or not ns.IsDialog(c) and ns.Reachable(c)
        if c.kind ~= "system" and (c.id == ns.active or open and not ns.Hidden(c) and (all or ns.InFeed(c) or ns.db.opts.row and ns.db.opts.row[c.id])) then list[#list + 1] = c end
    end
    table.sort(list, function(a, b)
        if ORDER[a.kind] ~= ORDER[b.kind] then return ORDER[a.kind] < ORDER[b.kind] end
        if ns.IsDialog(a) and a.last ~= b.last then return a.last > b.last end
        return a.id < b.id
    end)
    return list
end

local function Hue(c)
    if ns.IsDialog(c) then return c.kind == "bn" and C.friend or ns.NameColor(c.title) end
    return ns.ChannelColor(c)
end

-- Shows one chat alone; without "id", all of them together. It does not open the field: a click made while running
-- must not turn the movement keys into letters. Enter writes to the chat chosen.
local function Filter(id)
    ns.db.opts.only = id and true or nil
    if id then return ns.Select(id) end
    ns.mark = ns.FeedMark()
    ns.toMark = ns.mark ~= nil
    for _, c in pairs(ns.db.convs) do
        if ns.InSight(c) then ns.MarkRead(c) end
    end
    ns.Changed()
end

-- The feed has come into sight: its plain lines are read. Calls stay counted, one may be away.
function ns.SeeFeed()
    if not ns.Compact() or not W.frame:IsShown() then return end
    for _, c in pairs(ns.db.convs) do
        if ns.InSight(c) then
            c.unread = math.min(c.unread, (c.replies or 0) + (c.alls or 0))
            c.fresh = nil
        end
    end
end

-- A chat taken from the menu stays in the row.
local function Pin(id, on)
    local o = ns.db.opts
    o.row = o.row or {}
    o.row[id] = on or nil
    ns.Changed()
end

-- A dialog leaves the row; if it was shown alone, all the chats are shown again.
local function CloseDialog(id)
    local alone = Only() and ns.active == id
    if ns.db.opts.row then ns.db.opts.row[id] = nil end
    ns.Close(id)
    if alone then Filter(nil) end
end

-- Green: what the feed shows. Grey: where the text goes when the feed shows all.
local function Mark(b)
    local only = Only()
    local shown = b.id == (only and ns.active or "")
    local color = shown and C.bubbleOut or C.active
    b.bg:SetVertexColor(color[1], color[2], color[3])
    b.bg:SetShown(shown or not only and b.id == ns.active and W.composer:IsShown())
end

local function Chip(i)
    if chips[i] then return chips[i] end
    local b = CreateFrame("Button", nil, strip)
    b:SetHeight(20)
    b.bg = ns.Rounded(b, "active")
    b.bg:SetAllPoints()
    b.text = ns.Text(b, 12, "medium")
    b.text:SetPoint("LEFT", 7, 0)
    b.text:SetWordWrap(false)
    b.text:SetShadowOffset(1, -1)
    b.count = ns.Text(b, 11, "semibold")
    b.count:SetPoint("LEFT", b.text, "RIGHT", 4, 0)
    ns.Paint(b.count, "text", "accent")
    b:SetScript("OnEnter", function()
        if b.bg:IsShown() then return end
        b.bg:SetVertexColor(C.active[1], C.active[2], C.active[3])
        b.bg:Show()
    end)
    b:SetScript("OnLeave", function() Mark(b) end)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(_, button)
        if ns.Locked() then return end
        if button ~= "RightButton" then return Filter(b.id ~= "" and b.id or nil) end
        local c = ns.db.convs[b.id]
        if c and ns.IsDialog(c) then
            ns.ShowMenu(c.title, Hue(c), { { L["Close the dialog"], function() CloseDialog(c.id) end } })
        elseif c and ns.db.opts.row and ns.db.opts.row[c.id] then
            ns.ShowMenu(c.title, Hue(c), { { L["Remove from the row"], function() Pin(c.id, false) end } })
        end
    end)
    b.close = ns.IconButton(b, "close", 8, function() if not ns.Locked() then CloseDialog(b.id) end end, "Close. The history stays: search finds it")
    b.close:SetPoint("RIGHT", 1, 0)
    chips[i] = b
    return b
end

-- "All", then the chats, the open one always among them; what does not fit is in the menu beside.
local ALL = { id = "", title = "All", unread = 0 }
local function DrawChips(room)
    local list, own = Chats(), ns.db.convs[ns.active]
    room = room - 6 - 24 -- the margin and the arrow
    table.insert(list, 1, ALL)
    local width = {}
    local function Measure(cap)
        local total = 0
        for i, c in ipairs(list) do
            local b = Chip(i)
            local n = c.unread > 0 and (c.unread > 99 and "99+" or c.unread)
            b.text:SetText(c == ALL and L["All"] or c.title)
            b.count:SetText(n or "")
            width[i] = math.min(cap, math.ceil(b.text:GetUnboundedStringWidth()) + 1)
            b.text:SetWidth(width[i])
            b.crossed = c ~= ALL and Only() and c.id == ns.active and ns.IsDialog(c) or false -- the dialog shown alone has a cross
            width[i] = width[i] + 14 + (b.crossed and 12 or 0) + (n and math.ceil(b.count:GetUnboundedStringWidth()) + 4 or 0)
            total = total + width[i] + 2
        end
        return total
    end
    -- Long names are cut first; then the chats at the end go, those put there by hand last, the open one never.
    local function Spare()
        local row = ns.db.opts.row or {}
        for i = #list, 2, -1 do if list[i] ~= own and not row[list[i].id] then return i end end
        for i = #list, 2, -1 do if list[i] ~= own then return i end end
    end
    local cap = 90
    while Measure(cap) > room do
        if cap > 40 then
            cap = cap - 10
        else
            local i = Spare()
            if not i then break end
            table.remove(list, i)
        end
    end
    local x = 6
    for i, c in ipairs(list) do
        local b, color = Chip(i), c == ALL and C.text or Hue(c)
        b.id = c.id
        b.text:SetTextColor(color[1], color[2], color[3])
        Mark(b)
        b.close:SetShown(b.crossed)
        b:SetWidth(width[i])
        b:ClearAllPoints()
        b:SetPoint("LEFT", x, 0)
        b:Show()
        x = x + width[i] + 2
    end
    for i = #list + 1, #chips do chips[i]:Hide() end
    strip.more:ClearAllPoints()
    strip.more:SetPoint("LEFT", x, 0)
end

local function AllChats()
    local all, list = Chats(true), {}
    local room = 18 -- lines of the menu: every channel, and as many of the latest dialogs as fit
    for _, c in ipairs(all) do if not ns.IsDialog(c) then room = room - 1 end end
    for _, c in ipairs(all) do
        if ns.IsDialog(c) then room = room - 1 end
        if not ns.IsDialog(c) or room >= 0 then list[#list + 1] = { ns.Tint(c.title, Hue(c)), function()
            Pin(c.id, true)
            Filter(c.id)
        end } end
    end
    local open = Only() and ns.db.convs[ns.active]
    if open and ns.Caught(open) > 0 then
        table.insert(list, 1, { L["hidden as spam: %d, click to show"]:format(ns.Caught(open)), function() ns.ShowCaught(open) end })
    end
    ns.ShowMenu(L["Show a chat"], C.muted, list)
end

function ns.DrawCompact()
    if ns.Locked() then
        drawn = nil
    elseif stale and feed:AtBottom() or drawn ~= (Only() and ns.active or "") then
        ns.RefillFeed()
    end
    PlaceTarget()
    local c = ns.db.convs[ns.active]
    W.placeholder:SetText(ns.Locked() and L["Only the game's own field can write here: press /"] or L["Tab: another chat"])
    W.image:SetShown(c.kind ~= "system")
    local width = ns.DrawCounts(counts, 0)
    strip.counts:SetWidth(math.max(width, 1))
    strip.counts:SetShown(width > 0)
    DrawChips(W.frame:GetWidth() - width - 80) -- 80: the three buttons at the right
end

-- What the window was doing is kept: only its shape changes.
function ns.SetView(view)
    local f, o = W.frame, ns.db.opts
    o.view = view == "compact" and "compact" or nil
    o.auto = nil
    local compact = ns.Compact()
    local c = ns.db.convs[ns.active or ""] -- none yet when the game started with the window folded
    if not c or c.kind == "system" then o.only = nil end
    if not compact then ns.StopEdit() end
    W.picker:Hide()
    W.copy:Hide()
    BalachkaChannels:Hide()
    local p, w, h = ns.Place()
    if compact then f:SetResizeBounds(300, 90, 1600, 1200) else f:SetResizeBounds(430, 240, 1600, 1200) end
    f:SetSize(math.max(p.w or w, 300), p.h or h)
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", p.x or 24, p.y or 40)
    f:EnableMouse(not compact)
    W.bg:SetAlpha(compact and (ns.settings.shade or 60) / 100 or 1)
    W.mark:SetAlpha(compact and 0.4 or 1)
    ns.DrawMark()
    W.full:SetShown(not compact)
    feed:SetShown(compact)
    W.composer:SetPoint("BOTTOMLEFT", compact and 0 or SIDEBAR, compact and LIFT or 0)
    W.composer:SetPoint("BOTTOMRIGHT", 0, compact and LIFT or 0)
    W.composer:SetShown(not compact or W.input:HasFocus())
    if compact then
        if not Only() then
            ns.mark = ns.FeedMark()
            ns.toMark = ns.mark ~= nil
        end
        ns.RefillFeed()
        ns.SeeFeed()
    else
        PlaceTarget()
        ns.toBottom = true
    end
    ns.PlacePill()
    ns.LayoutCompact()
    ns.Changed()
end

-- Every way to start typing goes through here: in the compact view the field is hidden until then.
function ns.Focus()
    if ns.Compact() then
        local c = ns.db.convs[ns.active]
        if c.kind == "system" then
            ns.Select(IsInRaid() and "raid" or IsInGroup() and "party" or IsInGuild() and "guild" or "say")
        end
        W.composer:Show()
        ns.LayoutCompact()
        W.dirty = true
    end
    W.input:SetFocus()
end

function ns.FocusLost()
    if not ns.Compact() then return end
    W.composer:Hide()
    W.picker:Hide()
    BalachkaHints:Hide()
    if ns.editing or ns.replying or W.noticeBar:IsShown() then ns.StopEdit() end
    ns.LayoutCompact()
end

-- A reply from the feed or the menu: the chat of the message becomes the open one.
function ns.ReplyIn(c, m)
    if ns.Locked() then return end
    if ns.active ~= c.id then ns.Select(c.id) end
    ns.StartReply(m)
end

-- Tab in the empty field: the next chat of the row.
function ns.NextChat()
    if not ns.Compact() or W.input:GetText() ~= "" then return end
    local list = Chats()
    for i, c in ipairs(list) do
        if c.id == ns.active then ns.Select(list[i % #list + 1].id) break end
    end
    ns.Focus()
end

-- In a party or raid the screen is needed for frames: the window becomes compact by itself, and
-- comes back after the group unless the player has chosen a view meanwhile.
function ns.GroupChanged()
    local o, now = ns.db.opts, IsInGroup() and true or nil
    if now == o.grouped then return end
    if W.input:HasFocus() or W.search:HasFocus() or W.copy:IsShown() or BalachkaChannels:IsShown() or BalachkaMenuShade:IsShown() or BalachkaReactShade:IsShown()
        or BalachkaSettingsPanel:IsShown() then return end -- not under the player's hands: the ticker asks again
    o.grouped = now
    if now and ns.settings.autoCompact ~= false and not ns.Compact() then
        ns.SetView("compact")
        o.auto, o.only = true, nil
        local id = IsInRaid() and "raid" or "party"
        if W.frame:IsShown() then ns.Select(id) else ns.active, o.active = ns.Conv(id).id, id end
        ns.FeedDown() -- in a group what is said now matters more than what was missed
    elseif not now and o.auto then
        ns.SetView("full")
    end
end

function ns.BuildCompact(f)
    feed = CreateFrame("ScrollingMessageFrame", "BalachkaFeed", f)
    W.feed = feed
    feed:SetPoint("TOPLEFT", 10, -8)
    feed:SetPoint("BOTTOMRIGHT", -10, STRIP)
    ns.Font(feed, "medium", ns.db.opts.size, true)
    feed:SetShadowOffset(1, -1)
    feed:SetShadowColor(0, 0, 0, 0.9)
    feed:SetJustifyH("LEFT")
    feed:SetSpacing(2)
    feed:SetFading(false)
    feed:SetMaxLines(300)
    feed:EnableMouseWheel(true)
    feed:SetScript("OnMouseWheel", function(self, delta) 
        pinned = nil
        if delta > 0 then self:ScrollUp() else self:ScrollDown() end
        ns.FeedScrolled()
        if stale and self:AtBottom() then ns.Changed() end
    end)
    ns.Links(feed)
    ruler = ns.Text(feed, 14, "medium")
    ruler:SetPoint("TOPLEFT")
    ruler:SetSpacing(2)
    ruler:Hide()
    down = ns.IconButton(feed, "down", 14, ns.FeedDown, "To the latest")
    W.feedDown = down
    down:SetPoint("BOTTOMRIGHT", 0, 2)
    down:SetFrameStrata("HIGH")
    down:Hide()
    C_Timer.NewTicker(1, ns.GroupChanged)

    strip = CreateFrame("Button", "BalachkaStrip", f)
    strip:SetPoint("BOTTOMLEFT")
    strip:SetPoint("BOTTOMRIGHT")
    strip:SetHeight(STRIP)
    strip:RegisterForDrag("LeftButton")
    strip:SetScript("OnDragStart", function() f:StartMoving() end)
    strip:SetScript("OnDragStop", function() ns.SavePlace(f) end)
    ns.Border(strip, "tip", f)
    strip.more = ns.IconButton(strip, "down", 10, function() if not ns.Locked() then AllChats() end end, "All chats")
    local fold = ns.IconButton(strip, "minus", 12, function() ns.Toggle(false) end, "Fold")
    fold:SetPoint("RIGHT", -8, 0)
    local open = ns.IconButton(strip, "expand", 12, function()
        ns.SetView("full")
        ns.Select(ns.active)
    end, "Full window")
    open:SetPoint("RIGHT", fold, "LEFT", 0, 0)
    strip.gear = ns.IconButton(strip, "gear", 13, function() ns.OpenSettings() end, "Settings")
    strip.gear:SetPoint("RIGHT", open, "LEFT", 0, 0)
    strip.counts = CreateFrame("Button", nil, strip)
    strip.counts:SetHeight(STRIP)
    strip.counts:SetPoint("RIGHT", strip.gear, "LEFT", -2, 0)
    strip.counts:SetScript("OnClick", ns.OpenWaiting)
    counts = ns.Counts(strip.counts, STRIP)

    W.target = ns.Text(W.composer, 14, "medium")
    W.target:SetPoint("LEFT", W.composer, "BOTTOMLEFT", 24, 25)
    W.target:SetWordWrap(false)
end
