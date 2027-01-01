-- The compact view: a see-through feed of the chosen chats for playing, with the field only while typing.
-- The mouse goes through it to the game, except for links, the strip at the bottom and the edges.
local _, ns = ...

local W, C, L = ns.W, ns.color, ns.L
local STRIP, SIDEBAR, NOTICE = 26, 214, 24
local LIFT, TYPING = 19, 40 -- the field stands above the strip
local feed, strip, counts, down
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

-- The filter: only the open chat, or all the chats chosen in the settings.
local function Only() return ns.db.opts.only end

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

-- The name with its link, and the level.
local function Player(m, c)
    local color = m.out and C.accent or c.kind == "bn" and C.friend or ns.FeedColor(m.a)
    local name = ns.Tint(m.out and L["You"] or m.a, color)
    if m.out or c.kind == "bn" then return name, "" end
    return "|Hplayer:" .. (m.addr or c.kind == "dm" and c.addr or m.a) .. ":b" .. #refs .. "|h" .. name .. "|h", ns.Tag(m.a)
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

local pinned -- how many lines there are from the first new one on, while the feed stands at it

local function Line(c, m)
    if m.sys then
        local color = m.c or C.muted
        refs[#refs + 1] = { c = c, m = m }
        feed:AddMessage(ns.Render(m.x, true, true), color[1], color[2], color[3])
        return
    end
    refs[#refs + 1] = { c = c, m = m }
    local tag, name, level = "", Player(m, c)
    local only = Only() -- then the chat is known
    if not only and ns.IsDialog(c) then
        if m.out then
            name = name .. " » " .. ns.Tint(c.title, c.kind == "bn" and C.friend or ns.FeedColor(c.title))
            level = c.kind == "dm" and ns.Tag(c.title) or ""
        end
    elseif not only then
        tag = "|Hbalachkachat:" .. c.id .. "|h" .. ns.Tint("[" .. c.title .. "]", ns.ChannelColor(c)) .. "|h "
    end
    local text = (m.img and L["Picture"] or ns.Render(m.x)) .. ns.ReactionText(m)
    feed:AddMessage(tag .. name .. level .. ": " .. text, C.text[1], C.text[2], C.text[3], { c = c, m = m, tag = tag, name = name, level = level, text = text })
end

function ns.Feed(c, m)
    if not feed or not Shown(c) then return end
    pinned = nil
    Line(c, m)
end

-- Secret lines (the chat lockdown) can be shown, but not read or saved. They are held until its end, so that
-- the feed can be filled anew for another chat: which chat a line belongs to is not secret.
local held = {}
local function ShownSecret(key)
    -- Who whispers is secret, and no number would tell of a whisper left out: it is always shown.
    -- The name of a channel may be secret too ("channel:"): then it is shown in any channel.
    if Only() then return key == "dm" or key == ns.active or key == "channel:" and (ns.active or ""):find("^channel:") ~= nil end
    return ns.Get(key, "feed")
end

local function Secret(key, text, r, g, b)
    if not feed then return end
    if ns.Locked() then
        held[#held + 1] = { key = key, t = time(), text, r, g, b }
        if #held > 300 then table.remove(held, 1) end
    end
    if ShownSecret(key) then feed:AddMessage(text, r, g, b) end
end

function ns.FeedSecret(key, format, ...) Secret(key, format:format(...), C.text[1], C.text[2], C.text[3]) end

-- A secret line of the game: its kind is unknown, so it goes where System goes.
function ns.FeedLine(text, r, g, b)
    Secret("system", text, r or 1, g or 1, b or 1)
end

-- Opens the feed at the "New messages" line: as many of the newest lines as do not fit below it stay out of sight.
local function ScrollBack(count)
    if ns.Locked() then return end
    pinned = count
    feed:SetScrollOffset(0)
    local room, lines = feed:GetHeight(), feed:GetNumMessages()
    for i = lines - count, lines do -- from the line itself
        room = room - feed:Measure(i)
        if room < 0 then return feed:SetScrollOffset(lines - i + 1) end
    end
end

-- The arrow at the corner shows while the newest lines are out of sight.
function ns.FeedScrolled() down:SetShown(not feed:AtBottom()) end

function ns.FeedDown()
    pinned = nil
    feed:SetScrollOffset(0)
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
    if not feed then return end
    feed.Switch()
    local list, only = {}, Only()
    stale = nil
    local back = drawn == (only and ns.active or "") and feed:GetScrollOffset() or 0 -- the same chat stays where it was scrolled
    drawn = only and ns.active or ""
    for _, c in pairs(ns.db.convs) do
        if Shown(c) then
            for i = math.max(1, #c.msgs - (only and 79 or 39)), #c.msgs do list[#list + 1] = { c = c, m = c.msgs[i], i = i } end
        end
    end
    for i, h in ipairs(held) do -- "~": after the others of the same second
        if ShownSecret(h.key) then list[#list + 1] = { c = { id = "~" }, m = h, i = i, secret = true } end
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
        -- The mark may be older than what is drawn.
        if list[i].m == ns.mark or i == from and ns.mark and ns.mark.t < list[i].m.t then
            feed:AddMessage("— " .. L["New messages"] .. " —", C.accent[1], C.accent[2], C.accent[3])
            after = i
        end
        if list[i].secret then feed:AddMessage(unpack(list[i].m, 1, 4)) else Line(list[i].c, list[i].m) end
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
    feed:SetPoint("BOTTOMRIGHT", -10, STRIP + 2 + (typing and TYPING or 0) + (notice and NOTICE + (typing and 0 or TYPING) or 0))
    feed:Dirty()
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
local function Rank(c)
    -- A group chat without its group gives way to the chats in use.
    if (c.kind == "party" or c.kind == "raid" or c.kind == "instance") and not c.live then return 8 + ORDER[c.kind] / 10 end
    return ORDER[c.kind]
end
local function Chats(all)
    local list, now = {}, time()
    for _, c in pairs(ns.db.convs) do
        local open = ns.IsDialog(c) and not c.closed and (all or c.last > now - 3600) or not ns.IsDialog(c) and ns.Listed(c)
        if c.kind ~= "system" and (c.id == ns.active or open and not ns.Hidden(c) and (all or ns.InFeed(c) or ns.db.opts.row and ns.db.opts.row[c.id])) then list[#list + 1] = c end
    end
    table.sort(list, function(a, b)
        local x, y = Rank(a), Rank(b)
        if x ~= y then return x < y end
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

local ICON = 14
local function Chip(i)
    if chips[i] then return chips[i] end
    local b = CreateFrame("Button", nil, strip)
    b:SetHeight(20)
    b.bg = ns.Rounded(b, "active")
    b.bg:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK") -- the class of the player or the picture of the channel
    b.icon:SetSize(ICON, ICON)
    b.icon:SetPoint("LEFT", 6, 0)
    b.text = ns.Text(b, 12, "medium")
    b.text:SetWordWrap(false)
    b.text:SetShadowOffset(1, -1)
    b.count = ns.Text(b, 11, "semibold")
    b.count:SetPoint("LEFT", b.text, "RIGHT", 4, 0)
    ns.Paint(b.count, "text", "accent")
    b:SetScript("OnEnter", function()
        if b.alone then
            GameTooltip:SetOwner(b, "ANCHOR_TOP")
            GameTooltip:SetText(b.text:GetText())
            GameTooltip:Show()
        end
        if b.bg:IsShown() then return end
        b.bg:SetVertexColor(C.active[1], C.active[2], C.active[3])
        b.bg:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() Mark(b) end)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(_, button)
        GameTooltip:Hide()
        if button ~= "RightButton" then return Filter(b.id ~= "" and b.id or nil) end
        if ns.Locked() then return end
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
    local width, alone = {}, {}
    local function Measure(cap)
        local total = 0
        for i, c in ipairs(list) do
            local b = Chip(i)
            local n = c.unread > 0 and (c.unread > 99 and "99+" or c.unread)
            b.text:SetText(c == ALL and L["All"] or c.title)
            b.count:SetText(n or "")
            b.alone = alone[c]
            width[i] = b.alone and 1 or math.min(cap, math.ceil(b.text:GetUnboundedStringWidth()) + 1)
            b.text:SetWidth(width[i])
            b.text:SetAlpha(b.alone and 0 or 1)
            b.crossed = c ~= ALL and Only() and c.id == ns.active and ns.IsDialog(c) or false -- the dialog shown alone has a cross
            local known = ns.IsDialog(c) and ns.db.players[c.title]
            local file, left, right, top, bottom
            if c ~= ALL then file, left, right, top, bottom = ns.Portrait(known and known.class, not ns.IsDialog(c) and c or nil) end
            b.icon:SetShown(file ~= nil)
            if file then
                b.icon:SetTexture(file)
                b.icon:SetTexCoord(left, right, top, bottom)
            end
            b.text:SetPoint("LEFT", file and 6 + ICON + (b.alone and 0 or 4) or 7, 0)
            width[i] = width[i] + 14 + (file and ICON + (b.alone and -1 or 3) or 0) + (b.crossed and 12 or 0) + (n and math.ceil(b.count:GetUnboundedStringWidth()) + 4 or 0)
            total = total + width[i] + 2
        end
        return total
    end
    -- Long names are cut first; then channels with a picture of their own lose the name one by one, the open one keeps it; then
    -- the chats at the end go, those put there by hand last, the open one never.
    local function Spare()
        local row = ns.db.opts.row or {}
        for i = #list, 2, -1 do if list[i] ~= own and not row[list[i].id] then return i end end
        for i = #list, 2, -1 do if list[i] ~= own then return i end end
    end
    local function Shorten()
        for i = #list, 2, -1 do
            local c = list[i]
            if c ~= own and not alone[c] and not ns.IsDialog(c) and ns.OwnPicture(c) then
                alone[c] = true
                return true
            end
        end
    end
    local cap = 90
    while Measure(cap) > room do
        if cap > 40 then
            cap = cap - 10
        elseif not Shorten() then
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
        if not ns.IsDialog(c) or room >= 0 then list[#list + 1] = { ns.Pic(c, 14) .. ns.Tint(c.title, Hue(c)), function()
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
    feed.Switch()
    if stale and feed:AtBottom() or drawn ~= (Only() and ns.active or "") then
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
    if ns.Refused() then return end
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

-- The lines of the feed -----------------------------------------------------------------

-- The game's own message frame has one font and one gap for everything, so names, texts and messages run together.
-- Here a line is a frame: the arrow at the left, a bold name, a small level, the text in a quieter regular font, and
-- more air between two messages than inside one. Every message has its name: one without it looks like one's own.
-- The game's frame ("plain") stays for the chat lockdown: secret texts can be shown, but not measured.
local GUTTER, AIR = 19, 7

local function FeedRow()
    local r = CreateFrame("Frame", nil, feed)
    ns.Links(r)
    local function Part(weight, color)
        local fs = ns.Text(r, 14, weight, color)
        fs.keepShadow = true
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 0.9)
        return fs
    end
    r.tag, r.name, r.lvl, r.text = Part("medium"), Part("semibold"), Part("medium", "muted"), Part("regular")
    for _, fs in ipairs({ r.tag, r.name, r.lvl }) do fs:SetWordWrap(false) end
    r.text:SetSpacing(2)
    r.icon = r:CreateTexture(nil, "ARTWORK") -- the class: a picture of its own, not one inside the text
    r.icon:SetAlpha(0.9)
    r.secret = Part("regular")
    r.secret:SetPoint("TOPLEFT", GUTTER, 0)
    r.secret:SetWordWrap(false)
    r.reply = ns.IconButton(r, "reply", 12, nil, "Reply")
    r.reply:SetSize(GUTTER - 2, 18)
    r.reply:SetAlpha(0.45)
    r.reply:HookScript("OnEnter", function() r.reply:SetAlpha(1) end)
    r.reply:HookScript("OnLeave", function() r.reply:SetAlpha(0.45) end)
    r.reply:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.reply:SetScript("OnClick", function(_, button)
        local at = r.row
        if button == "RightButton" and not at.m.out and at.c.kind ~= "bn" then
            return ns.PlayerMenu(at.m.addr or at.c.kind == "dm" and at.c.addr or at.m.a, nil, at.m, at.c)
        end
        ns.ReplyIn(at.c, at.m)
    end)
    return r
end

-- An empty place at the start of a text, at least as wide as the name over it. It is made of spaces, measured in the
-- same font: the width of a picture inside a text is in other units than the text (it depends on the interface scale).
local function Blank(fs, width)
    fs:SetText("||")
    local one = fs:GetUnboundedStringWidth()
    fs:SetText("||" .. (" "):rep(50) .. "||")
    local space = (fs:GetUnboundedStringWidth() - one * 2) / 50
    return space > 0 and (" "):rep(math.ceil(width / space))
end

local function Size(fs, weight, size) if fs.fontSize ~= size then ns.SetFont(fs, weight, size) end end

-- Puts a message into a line; answers with its height.
local function Fill(r, m)
    local size, width, row = ns.db.opts.size, feed:GetWidth(), m.row
    local small = size - 3
    r.row = row
    r:SetWidth(width)
    -- A secret text can come at the edge of the lockdown too. It must not be measured: one line of a known height.
    local hidden = ns.Secret(m[1])
    r.secret:SetShown(hidden)
    r.text:SetShown(not hidden)
    if hidden then
        Size(r.secret, "regular", size)
        for _, part in ipairs({ r.reply, r.tag, r.icon, r.name, r.lvl }) do part:Hide() end
        r.secret:SetWidth(width - GUTTER)
        r.secret:SetText(m[1])
        r:SetHeight(size + 5)
        return size + 5
    end
    r.secret:SetText("")
    Size(r.text, "regular", row and size or size - 1)
    r.reply:SetShown(row and ns.CanReply(row.m) or false)
    r.reply:SetPoint("TOPLEFT", -1, 9 - (size + 5) / 2)
    local head = row ~= nil
    r.tag:SetShown(head) r.icon:Hide() r.name:SetShown(head) r.lvl:SetShown(head)
    local x, lead, top = GUTTER, "", 0
    if head then
        Size(r.tag, "medium", small)
        Size(r.name, "semibold", size)
        Size(r.lvl, "medium", small)
        r.tag:SetText(strtrim(row.tag))
        r.name:SetText(row.name)
        r.lvl:SetText(strtrim(row.level))
        local a = row.tag ~= "" and math.ceil(r.tag:GetUnboundedStringWidth()) + 5 or 0
        local b = math.ceil(r.name:GetUnboundedStringWidth()) + 1
        local c = row.level ~= "" and math.ceil(r.lvl:GetUnboundedStringWidth()) + 5 or 0
        local known, _, mine = ns.db.players[row.m.a or ""], UnitClass("player")
        local file, left, right, up, bottom = ns.ClassIcon(row.m.out and mine or not row.m.out and known and known.class)
        if file then
            r.icon:SetTexture(file)
            r.icon:SetTexCoord(left, right, up, bottom)
            r.icon:SetSize(size, size)
            r.icon:SetPoint("RIGHT", r.name, "LEFT", -4, 0)
            r.icon:Show()
            a = a + size + 4
        end
        r.name:SetPoint("TOPLEFT", x + a, 0)
        r.tag:SetPoint("BOTTOMLEFT", r.name, "BOTTOMLEFT", -a, 1)
        r.lvl:SetPoint("BOTTOMLEFT", r.name, "BOTTOMRIGHT", 4, 1)
        lead = a + b + c < (width - x) * 0.8 and Blank(r.text, a + b + c + 5)
        if not lead then -- a narrow window: the text goes under the name
            lead = ""
            top = math.ceil(r.name:GetStringHeight()) + 1
        end
    end
    local color = { m[2], m[3], m[4] }
    if row then for i = 1, 3 do color[i] = C.text[i] * 0.6 + C.quote[i] * 0.4 end end
    r.text:SetTextColor(color[1], color[2], color[3])
    r.text:SetPoint("TOPLEFT", x, -top)
    r.text:SetWidth(width - x)
    r.text:SetText(lead .. (row and row.text or m[1]))
    local h = top + math.ceil(r.text:GetStringHeight())
    r:SetHeight(h)
    return h
end

local function BuildFeed(f)
    feed = CreateFrame("Frame", "BalachkaFeed", f)
    W.feed = feed
    feed:SetPoint("TOPLEFT", 10, -8)
    feed:SetPoint("BOTTOMRIGHT", -10, STRIP + 2)
    feed:SetClipsChildren(true)
    local plain = CreateFrame("ScrollingMessageFrame", nil, feed)
    W.feedPlain = plain
    plain:SetAllPoints()
    ns.Font(plain, "medium", ns.db.opts.size, true)
    plain:SetShadowOffset(1, -1)
    plain:SetShadowColor(0, 0, 0, 0.9)
    plain:SetJustifyH("LEFT")
    plain:SetSpacing(3)
    plain:SetIndentedWordWrap(true)
    plain:SetFading(false)
    plain:SetMaxLines(300)
    ns.Links(plain)
    plain:Hide()

    local lines, ruler, offset, dirty, locked = {}, nil, 0, true, false
    feed.messages = {}
    function feed:Dirty() dirty = true end
    -- The lockdown comes and goes, each with its own frame: the feed is filled anew.
    local function Switch()
        if locked == ns.Locked() then return end
        locked, dirty = not locked, true
        plain:SetShown(locked)
        plain:Clear()
        if down then ns.FeedScrolled() end -- the other frame stands at its own place
        drawn = nil
        ns.Changed()
        if not locked then
            held = {}
            return
        end
        for _, r in ipairs(lines) do r:Hide() end
    end
    feed.Switch = Switch
    -- "row": the parts of a player's message; without it the line is one text.
    function feed:AddMessage(text, r, g, b, row)
        Switch()
        if locked then return plain:AddMessage(text, r, g, b) end
        local all = self.messages
        all[#all + 1] = { text, r, g, b, row = row }
        if #all > 300 then table.remove(all, 1) end
        if offset > 0 then offset = math.min(offset + 1, #all - 1) end
        dirty = true
    end
    function feed:Clear()
        self.messages, offset, dirty = {}, 0, true
        plain:Clear()
    end
    function feed:GetNumMessages() return #self.messages end
    function feed:SetScrollOffset(n)
        if locked then return plain:SetScrollOffset(n) end
        offset, dirty = math.max(0, math.min(n, #self.messages - 1)), true
    end
    function feed:GetScrollOffset() return locked and plain:GetScrollOffset() or offset end
    function feed:AtBottom() return self:GetScrollOffset() == 0 end
    function feed:Measure(i)
        ruler = ruler or FeedRow()
        ruler:Hide()
        local m = self.messages[i]
        return m and Fill(ruler, m) + AIR or 0
    end
    feed:SetScript("OnUpdate", function(self)
        if not dirty or locked then return end
        dirty = false
        local all, y, room, n = self.messages, 0, self:GetHeight(), 0
        for i = #all - offset, 1, -1 do
            local r = lines[n + 1] or FeedRow()
            lines[n + 1] = r
            local h = Fill(r, all[i])
            if n > 0 and y + h > room then break end
            n = n + 1
            r.at = i
            r:ClearAllPoints()
            r:SetPoint("BOTTOMLEFT", 0, y)
            r:Show()
            y = y + h + AIR
        end
        if n == 1 and lines[1]:GetHeight() > room then -- taller than the feed: its beginning is shown
            lines[1]:ClearAllPoints()
            lines[1]:SetPoint("TOPLEFT")
        end
        for i = n + 1, #lines do lines[i]:Hide() end
    end)
    feed:SetScript("OnSizeChanged", function() dirty = true end)
    feed:EnableMouseWheel(true)
    feed:SetScript("OnMouseWheel", function(self, delta)
        pinned = nil
        self:SetScrollOffset(self:GetScrollOffset() + (delta > 0 and 1 or -1))
        ns.FeedScrolled()
        if stale and self:AtBottom() then ns.Changed() end
    end)
end

function ns.BuildCompact(f)
    BuildFeed(f)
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
    strip.more = ns.IconButton(strip, "down", 10, AllChats, "All chats")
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
