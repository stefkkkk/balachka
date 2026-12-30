-- The window: conversation list, header, composer, popups.
local _, ns = ...

local SIDEBAR, HEADER, COMPOSER, ITEM, SEARCH = 214, 46, 46, 46, 44
local C, L = ns.color, ns.L
local W = {}
ns.W = W

local function Clock(t)
    if date("%Y%m%d", t) == date("%Y%m%d", time()) then return date("%H:%M", t) end
    return date("%d.%m", t)
end
ns.Clock = Clock

-- First letter of a name as its avatar; Cyrillic letters take two bytes.
function ns.Initial(name)
    name = name or "?"
    local b = name:byte(1) or 63
    local n = b >= 240 and 4 or b >= 224 and 3 or b >= 192 and 2 or 1
    local s = name:sub(1, n)
    return n == 1 and s:upper() or s
end

function ns.Avatar(parent, size)
    local a = CreateFrame("Frame", nil, parent)
    a:SetSize(size, size)
    a.bg = a:CreateTexture(nil, "BACKGROUND")
    a.bg:SetTexture(ns.MEDIA .. "circle.tga")
    a.bg:SetAllPoints()
    a.letter = ns.Text(a, math.floor(size * 0.44), "semibold")
    a.letter:SetPoint("CENTER")
    function a:Set(name, class, channel) -- class hue; without a class, who the player is to us
        local r, g, b = ns.ClassColor(class)
        local c = channel and ns.ChannelColor(channel) or not ns.CLASS[class or ""] and ns.NameColor(name)
        if c then r, g, b = c[1], c[2], c[3] end
        self.bg:SetVertexColor(r * 0.36, g * 0.36, b * 0.36)
        self.letter:SetTextColor(r, g, b)
        self.letter:SetText(channel and "#" or ns.Initial(name))
        local art, left, right, top, bottom = ns.Portrait(class, channel)
        self.bg:SetTexture(art or ns.MEDIA .. "circle.tga")
        self.bg:SetTexCoord(left or 0, right or 1, top or 0, bottom or 1)
        if art then
            self.bg:SetVertexColor(1, 1, 1)
            self.letter:SetText("")
        end
    end
    return a
end

function ns.IsReading(c)
    if not W.frame or not W.frame:IsShown() then return false end
    if BalachkaSettingsPanel:IsShown() then return false end -- it covers the chat
    if ns.Compact() then return ns.InSight(c) end -- the feed is always in sight
    return ns.active == c.id and W.AtBottom()
end

local function Preview(c)
    local m = c.msgs[#c.msgs]
    if not m then return "" end
    local text = ns.Render(ns.Bare(m), c.kind == "system")
    if m.out and not m.sys then return L["You"] .. ": " .. text end
    if not ns.IsDialog(c) and m.a then return ns.Tint(m.a:match("^%S+"), ns.NameColor(m.a)) .. ": " .. text end
    return text
end

-- Sidebar ---------------------------------------------------------------------------------

local ORDER = { guild = 1, officer = 2, party = 3, raid = 4, instance = 5, say = 6, channel = 7, system = 8 }
local items = {}

local function Closable(b) return b.id ~= nil and (b.dialog or b.channel) end

-- The cross shows on the open conversation and on the row under the mouse, in the badge's place.
local function Paint(b)
    local active = b.id ~= nil and b.id == ns.active
    local target = b.id or b.player
    b.bg:SetShown(target ~= nil and (active or b.hover == true))
    b.bg:SetAlpha(active and 1 or 0.5)
    local cross = Closable(b) and (active or b.hover)
    b.close:SetShown(Closable(b) or false)
    b.close:SetAlpha(cross and 1 or 0)
    b.badge:SetAlpha(cross and 0 or 1)
end

-- Closing only takes the row away. History stays: a new message or the search brings it back.
function ns.Close(id)
    local c = ns.db.convs[id]
    if not c then return end
    if ns.IsDialog(c) then
        c.closed = true
        if ns.active == id then -- what was typed to one player must not go to the chat opened instead
            W.input:SetText("")
            if ns.Compact() then W.input:ClearFocus() end
        end
        ns.MarkRead(c)
    elseif c.kind == "channel" then
        ns.db.hidden[c.title] = true
        ns.MarkRead(c)
    else
        return
    end
    ns.StepOut(id)
    ns.Changed()
end

local function Item(i)
    if items[i] then return items[i] end
    local b = CreateFrame("Button", nil, W.list)
    b:SetHeight(ITEM)
    b.bg = ns.Fill(b, "active", nil, "row")
    b.bg:SetAllPoints()
    b.avatar = ns.Avatar(b, 30)
    b.avatar:SetPoint("LEFT", 12, 0)
    b.time = ns.Text(b, 11, "regular", "muted")
    b.time:SetPoint("TOPRIGHT", -12, -8)
    b.name = ns.Text(b, 13, "medium")
    b.name:SetPoint("TOPLEFT", 52, -7)
    b.name:SetPoint("RIGHT", b.time, "LEFT", -6, 0)
    b.name:SetWordWrap(false)
    b.badge = CreateFrame("Frame", nil, b)
    b.badge:SetSize(20, 16)
    b.badge:SetPoint("BOTTOMRIGHT", -12, 7)
    local bg = b.badge:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(ns.MEDIA .. "pill.tga")
    bg:SetTextureSliceMargins(8, 8, 8, 8)
    b.badge.bg = bg
    bg:SetAllPoints()
    b.count = ns.Text(b.badge, 11, "semibold", "onAccent")
    b.count:SetPoint("CENTER")
    b.preview = ns.Text(b, 12, "regular", "muted")
    b.preview:SetPoint("BOTTOMLEFT", 52, 7)
    b.preview:SetWordWrap(false)
    b.label = ns.Text(b, 11, "semibold", "head")
    b.label:SetPoint("BOTTOMLEFT", 12, 5)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            local c = self.id and ns.db.convs[self.id]
            if c and c.kind == "dm" or self.player then
                ns.PlayerMenu(c and c.addr or c and c.title or self.player, "list")
            elseif Closable(self) then
                ns.Close(self.id)
            end
        elseif self.id or self.player then
            local id, player = self.id, self.player
            W.search:SetText("")
            W.search:ClearFocus()
            if id then ns.Select(id) else ns.WhisperTo(player) end
        end
    end)
    b.close = ns.IconButton(b, "close", 10, function() ns.Close(b.id) end, "Close. The history stays: search finds it")
    b.close:SetPoint("BOTTOMRIGHT", -10, 5)
    local function Hover(on) return function() b.hover = on Paint(b) end end
    b:SetScript("OnEnter", Hover(true))
    b:SetScript("OnLeave", Hover(false))
    b.close:HookScript("OnEnter", Hover(true))
    b.close:HookScript("OnLeave", Hover(false))
    items[i] = b
    return b
end

-- Search: dialogs (closed too), channels, then players the addon has met but not written to.
local function Found(query)
    local dialogs, channels, players, out = {}, {}, {}, {}
    local function Match(name) return ns.Lower(name):find(query, 1, true) ~= nil end
    for _, c in pairs(ns.db.convs) do
        if Match(c.title) then
            if ns.IsDialog(c) then dialogs[#dialogs + 1] = c else channels[#channels + 1] = c end
        end
    end
    for name in pairs(ns.db.players) do
        if name ~= ns.me and not ns.db.convs["dm:" .. name] and Match(name) then players[#players + 1] = name end
    end
    table.sort(dialogs, function(a, b) if a.last ~= b.last then return a.last > b.last end return a.id < b.id end)
    table.sort(channels, function(a, b) return a.title < b.title end)
    table.sort(players)
    local function Section(title, list, wrap)
        if #list == 0 then return end
        out[#out + 1] = title
        for i = 1, math.min(#list, 12) do out[#out + 1] = wrap and { player = list[i] } or list[i] end
    end
    Section(L["Whispers"], dialogs)
    Section(L["Channels"], channels)
    Section(L["Other players"], players, true)
    if #out == 0 then
        out[1] = L["Nobody found"]
        out[2] = { player = strtrim(W.search:GetText()), new = true }
    end
    return out
end

local DIALOGS = 80 -- the latest ones in the list, and those with unread messages; the search finds the rest
local function Entries()
    local query = ns.Lower(strtrim(W.search:GetText()))
    if query ~= "" then return Found(query) end
    local dialogs, rest = {}, {}
    for _, c in pairs(ns.db.convs) do
        if ns.IsDialog(c) then
            if not c.closed then dialogs[#dialogs + 1] = c end
        elseif ns.Hidden(c) and c.id ~= ns.active then
            -- hidden in the settings or in the channels panel
        elseif ns.Listed(c) or #c.msgs > 0 or c.id == ns.active then
            rest[#rest + 1] = c
        end
    end
    table.sort(dialogs, function(a, b)
        if a.last ~= b.last then return a.last > b.last end
        return a.id < b.id
    end)
    table.sort(rest, function(a, b)
        if ORDER[a.kind] ~= ORDER[b.kind] then return ORDER[a.kind] < ORDER[b.kind] end
        return a.title < b.title
    end)
    local out = {}
    if #dialogs > 0 then
        out[1] = L["Whispers"]
        for i, c in ipairs(dialogs) do
            if i <= DIALOGS or c.unread > 0 or c.id == ns.active then out[#out + 1] = c end
        end
    end
    out[#out + 1] = L["Channels"]
    for _, c in ipairs(rest) do out[#out + 1] = c end
    return out
end

local function DrawSidebar()
    local entries, y = Entries(), 0
    W.entries = entries
    W.plus:SetShown(false)
    for i, e in ipairs(entries) do
        local b = Item(i)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 0, -y)
        b:SetWidth(SIDEBAR)
        local header = type(e) == "string"
        b:SetHeight(header and 26 or ITEM)
        if e == L["Channels"] then
            W.plus:SetPoint("RIGHT", b, "RIGHT", -8, -1)
            W.plus:Show()
        end
        b.label:SetText(header and e or "")
        b.avatar:SetShown(not header)
        b.badge:SetShown(not header and not e.player and (e.unread > 0 or e.replies or e.alls) and true or false)
        b.id, b.player, b.dialog, b.channel = nil, nil, nil, nil
        if header then
            b.name:SetText("")
            b.preview:SetText("")
            b.time:SetText("")
        elseif e.player then
            b.player = e.player
            local p = ns.db.players[e.player]
            b.avatar:Set(e.player, p and p.class)
            b.name:SetText(e.player)
            local nc = ns.NameColor(e.player)
            b.name:SetTextColor(nc[1], nc[2], nc[3])
            b.time:SetText("")
            b.preview:SetText(e.new and L["Write to this player"] or ns.DescribeTinted(e.player))
            b.preview:SetWidth(SIDEBAR - 64)
        else
            b.id, b.dialog, b.channel = e.id, ns.IsDialog(e), e.kind == "channel"
            local p = ns.db.players[e.title]
            b.avatar:Set(e.title, p and p.class, not b.dialog and e or nil)
            b.name:SetText(e.title)
            local nc = e.kind == "bn" and C.friend or b.dialog and ns.NameColor(e.title) or C.text
            b.name:SetTextColor(nc[1], nc[2], nc[3])
            b.time:SetText(e.last > 0 and Clock(e.last) or "")
            b.preview:SetText(Preview(e))
            b.preview:SetWidth(SIDEBAR - 64 - ((e.unread > 0 or e.replies or e.alls or e.id == ns.active) and 28 or 0))
            local pings = (e.replies or 0) + (e.alls or 0)
            local count = pings > 0 and "@" .. math.min(pings, 99) or e.unread > 99 and "99+" or tostring(e.unread)
            local bc = pings > 0 and C.mention or C.accent
            b.count:SetText(count)
            b.badge.bg:SetVertexColor(bc[1], bc[2], bc[3])
            b.badge:SetWidth(#count > 2 and 30 or #count > 1 and 24 or 18)
        end
        Paint(b)
        b:Show()
        y = y + (header and 26 or ITEM)
    end
    for i = #entries + 1, #items do items[i]:Hide() end
    W.list:SetSize(SIDEBAR, math.max(y, 1))
    W.listHeight = y
end

-- Header ----------------------------------------------------------------------------------

local function DrawHeader()
    local c = ns.db.convs[ns.active]
    W.title:SetText(ns.Pic(c, 16) .. c.title)
    W.title:SetWidth(W.frame:GetWidth() - SIDEBAR - 134)
    W.sub:SetWidth(W.frame:GetWidth() - SIDEBAR - 134)
    local sub
    if ns.IsDialog(c) then
        local p = ns.db.players[c.title]
        sub = ns.DescribeTinted(c.title)
        local who = ({ friend = L["friend"], guild = L["your guild"] })[ns.Relation(c.title)]
        if c.kind == "bn" then sub = "Battle.net" end
        if c.kind == "dm" and not (p and p.level) then
            sub = (sub ~= "" and sub .. " • " or "") .. L["find out the level"]
        end
        if who then sub = sub .. " • " .. ns.Tint(who, ns.NameColor(c.title)) end
        if ns.peers[c.title] then sub = sub .. " • " .. L["has Balachka"] end
        local nc = c.kind == "bn" and C.friend or ns.NameColor(c.title)
        W.title:SetTextColor(nc[1], nc[2], nc[3])
    else
        sub = ({ say = L["Say and yell nearby"], system = L["Loot, experience, game and addon messages"], channel = c.off and L["This channel is silent in this zone"] or not c.live and L["You are not in this channel"] or L["Channel"] })[c.kind]
            or not ns.CanWrite(c) and L["You are not in this group"] or L["Group chat"]
        local cc = c.kind == "system" and C.text or ns.ChannelColor(c)
        W.title:SetTextColor(cc[1], cc[2], cc[3])
    end
    local caught = ns.Caught(c)
    if caught > 0 then sub = sub .. " • " .. L["hidden as spam: %d, click to show"]:format(caught) end
    W.sub:SetText(sub)
    W.image:SetShown(c.kind ~= "system")
    W.placeholder:SetText(ns.Locked() and L["Only the game's own field can write here: press /"] or
        c.kind == "system" and L["You cannot write here"] or L["Message"])
end

-- Drawing is batched to once a frame: trade chat can bring many lines at once.
function ns.Changed(c)
    W.dirty = true
    if not c or c.id == ns.active then W.threadDirty = true end
end

function ns.Flush()
    if not W.frame or not W.dirty then return end
    W.dirty = false
    ns.DrawPill()
    if not W.frame:IsShown() then return end
    if ns.Compact() then return ns.DrawCompact() end
    DrawSidebar()
    DrawHeader()
    if W.threadDirty then
        W.threadDirty = false
        ns.DrawThread()
    end
end

-- A chat taken off the list must not stay open: opening it again would bring it back.
function ns.StepOut(id)
    if ns.active ~= id or id == "say" then return end
    ns.StopEdit()
    ns.active, ns.db.opts.active = ns.Conv("say").id, "say"
    ns.toBottom, ns.mark = true, nil
    ns.ForgetOlder()
end

function ns.Select(id)
    local c = ns.db.convs[id] or ns.Conv("say")
    ns.StopEdit()
    ns.CloseSettings()
    ns.active, ns.db.opts.active = c.id, c.id
    ns.ForgetOlder()
    -- A chat opens at the first message not seen yet; it becomes read as it is scrolled down.
    local fresh = math.min(c.fresh or 0, #c.msgs)
    if not ns.Compact() or ns.db.opts.only then -- the feed of all the chats has its own mark
        ns.mark = fresh > 0 and c.msgs[#c.msgs - fresh + 1] or nil
        ns.toMark = ns.mark ~= nil
    end
    ns.toBottom = not ns.toMark
    if ns.Compact() or not ns.mark then ns.MarkRead(c) end
    if ns.Compact() and ns.db.opts.only and ns.mark then ns.RefillFeed() end
    c.closed = nil
    if c.kind == "channel" then ns.db.hidden[c.title] = nil end
    if c.kind == "dm" then ns.Hello(c) end
    ns.Changed(c)
end

-- Composer --------------------------------------------------------------------------------

local function Notice(text)
    W.notice:SetText(text or "")
    W.noticeBar:SetShown(text ~= nil)
    W.scroll:SetPoint("BOTTOMRIGHT", W.frame, "BOTTOMRIGHT", -8, COMPOSER + (text and 30 or 6))
    ns.LayoutCompact()
    ns.Changed(ns.db.convs[ns.active])
end
ns.Notice = Notice

function ns.StopEdit()
    if not W.frame then return end
    if ns.editing then
        ns.editing = nil
        W.input:SetText("")
    end
    ns.replying = nil
    Notice(nil)
end

function ns.StartEdit(m)
    local c = ns.db.convs[ns.active]
    if not m.out or m.img or m.sys then return end
    if m.x:find("|", 1, true) then return Notice(L["A message with a game link cannot be edited"]) end
    ns.editing, ns.replying = m, nil
    W.input:SetText(m.x)
    ns.Focus()
    if c.kind == "dm" and ns.peers[c.title] then
        Notice(L["Editing. Esc cancels"])
    elseif c.kind ~= "dm" and ns.CanAddon(c) then
        Notice(L["Editing. Those who have Balachka will see the change"])
    else
        Notice(L["They do not have Balachka: it goes as a new message with *"])
    end
end

function ns.StartReply(m)
    if not ns.CanReply(m) then return end
    ns.StopEdit()
    ns.replying = m
    ns.Focus()
    local who = m.out and L["yourself"] or m.a
    if m.k then return Notice(L["Reply • %s • Esc cancels"]:format(who)) end -- its text cannot be cut
    Notice(L["Reply • %s: %s • Esc cancels"]:format(who, ns.Escape(ns.Excerpt(m, 90))))
end

local COMMANDS = { s = "say", say = "say", p = "party", party = "party", g = "guild", guild = "guild", o = "officer", ra = "raid", raid = "raid", i = "instance" }

local WHISPER = { w = true, whisper = true, t = true, tell = true }
local DIRECT = { y = "YELL", yell = "YELL", e = "EMOTE", em = "EMOTE", me = "EMOTE", emote = "EMOTE", rw = "RAID_WARNING" }

-- "/p hello" typed into our field switches the conversation; RunCommand takes the rest.
local function Command(text)
    local cmd, rest = text:match("^/(%S+)%s*(.*)$")
    if not cmd then return false end
    cmd = cmd:lower()
    if COMMANDS[cmd] then
        ns.Select(ns.Conv(COMMANDS[cmd]).id)
        return true, rest
    end
    if WHISPER[cmd] and rest ~= "" then
        -- A name is "First-Last" or "First Last"; what follows it is the message.
        local name, message = rest:match("^(%S+%-%S+)%s*(.*)$")
        if not name then name, message = rest:match("^(%S+ %S+)%s*(.*)$") end
        if not name then name, message = rest, "" end
        ns.WhisperTo(name)
        return true, message
    end
    if (cmd == "r" or cmd == "reply") and ns.db.convs[ns.db.opts.lastWhisper or ""] then
        ns.Select(ns.db.opts.lastWhisper)
        return true, rest
    end
    if DIRECT[cmd] and rest ~= "" and not ns.Locked() then
        for _, part in ipairs(ns.Split(rest)) do C_ChatInfo.SendChatMessage(part, DIRECT[cmd]) end
        return true, ""
    end
    if tonumber(cmd) then
        local id, name = GetChannelName(tonumber(cmd))
        if id and id > 0 and name then
            ns.Select(ns.Conv("channel", ns.ChannelBase(name), name).id)
            return true, rest
        end
    end
    return false
end

-- The game's own field must not be opened from addon code: that taints it, and /cast typed there
-- would be blocked. So ordinary commands and emotes run from here, protected ones ask for "/".
local function RunCommand(text)
    local cmd, rest = text:match("^(/%S+)%s*(.*)$")
    if not cmd then return end
    cmd = cmd:upper()
    if IsSecureCmd and IsSecureCmd(cmd) then
        return L["A protected command: press Esc, then / and type it there"]
    end
    -- The game moves commands from SlashCmdList to this table each time one is typed in its own field.
    local run = hash_SlashCmdList and hash_SlashCmdList[cmd]
    if not run then
        for name, candidate in pairs(SlashCmdList) do
            local i = 1
            local alias = _G["SLASH_" .. name .. i]
            while alias and not run do
                if alias:upper() == cmd then run = candidate end
                i = i + 1
                alias = _G["SLASH_" .. name .. i]
            end
            if run then break end
        end
    end
    if run then
        run(rest, W.input)
        return
    end
    local emote = hash_EmoteTokenList and hash_EmoteTokenList[cmd]
    if emote then
        C_ChatInfo.PerformEmote(emote, rest)
        return
    end
    return L["No such command: %s"]:format(cmd:lower())
end

-- The field stays open after sending, in both views: Esc, or Enter in the empty field, goes back to the game.
function ns.Submit()
    local text = strtrim(W.input:GetText())
    if text == "" then W.input:ClearFocus() return end
    if text:sub(1, 1) == "/" then
        local known, rest = Command(text)
        if not known then
            local err = RunCommand(text)
            if not err then
                ns.StopEdit() -- a reply or an edit begun before must not catch the next message
                W.input:SetText("")
            end
            Notice(err)
            return
        end
        ns.StopEdit()
        W.input:SetText("")
        if rest == "" then return end
        text = rest
    end
    local c = ns.db.convs[ns.active]
    local ok, err
    if ns.editing then
        local m = ns.editing
        if text == m.x then
            ns.StopEdit()
            return
        end
        ok, err = ns.SendEdit(c, m, text)
    elseif text:find("^BAL1") then
        ok, err = ns.SendImage(c, text)
    elseif ns.replying then
        ok, err = ns.SendReply(c, ns.replying, text)
    else
        ok, err = ns.SendText(c, text)
    end
    if ok then
        ns.editing, ns.replying = nil, nil
        W.input:SetText("")
        ns.toBottom, ns.mark = true, nil
        ns.MarkRead(c)
        Notice(nil)
        ns.FeedDown()
    else
        Notice(err)
    end
end

function ns.WhisperTo(addr)
    local name = ns.Key(addr)
    if not name or name == ns.me or name == "?" then return end
    if not W.frame:IsShown() then ns.Toggle(true) end
    ns.Select(ns.Conv("dm", name, addr).id)
    ns.Focus()
end

local function BuildComposer(f)
    local window = f
    f = CreateFrame("Frame", nil, window)
    W.composer = f
    f:SetPoint("BOTTOMLEFT", SIDEBAR, 0)
    f:SetPoint("BOTTOMRIGHT")
    f:SetHeight(COMPOSER)
    local bg = ns.Rounded(f, "input", "BORDER", true)
    bg:SetPoint("BOTTOMLEFT", 12, 9)
    bg:SetPoint("BOTTOMRIGHT", -12, 9)
    bg:SetHeight(32)

    local e = CreateFrame("EditBox", "BalachkaInput", f)
    e:SetAutoFocus(false)
    ns.Font(e, "regular", 14)
    ns.Paint(e, "text", "text")
    e:SetPoint("BOTTOMLEFT", 24, 9)
    e:SetPoint("BOTTOMRIGHT", -82, 9)
    e:SetHeight(32)
    e:SetHistoryLines(20)
    W.input = e
    W.placeholder = ns.Text(e, 14, "regular", "muted")
    W.placeholder:SetPoint("LEFT")
    e:SetScript("OnTextChanged", function(self) 
        W.placeholder:SetShown(self:GetText() == "")
        ns.DrawHints()
    end)
    e:SetScript("OnTabPressed", function() if not ns.PickHint() then ns.NextChat() end end)
    e:SetScript("OnEditFocusLost", ns.FocusLost)
    e:SetScript("OnEnterPressed", ns.Submit)
    e:SetScript("OnEscapePressed", function(self)
        ns.StopEdit()
        self:ClearFocus()
    end)
    e:SetScript("OnArrowPressed", function(self, key)
        if key ~= "UP" or self:GetText() ~= "" then return end
        local msgs = ns.db.convs[ns.active].msgs
        for i = #msgs, 1, -1 do
            if msgs[i].out and msgs[i].x and not msgs[i].sys and not msgs[i].k then return ns.StartEdit(msgs[i]) end
        end
    end)

    local smile = ns.IconButton(f, "smile", 18, function() W.picker:SetShown(not W.picker:IsShown()) end, "Emoji")
    smile:SetPoint("BOTTOMRIGHT", -16, 11)
    W.image = ns.IconButton(f, "image", 18, function()
        Notice(L["Screenshot: upload it and paste the link here"])
        ns.Focus()
    end, "Send a screenshot as a link")
    W.image:SetPoint("RIGHT", smile, "LEFT", 0, 0)

    W.noticeBar = CreateFrame("Frame", nil, window)
    W.noticeBar:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 14, 0)
    W.noticeBar:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -14, 0)
    W.noticeBar:SetHeight(22)
    W.notice = ns.Text(W.noticeBar, 12, "regular", "accent")
    W.notice:SetPoint("LEFT")
    W.notice:SetPoint("RIGHT")
    W.notice:SetWordWrap(false)
    W.noticeBar:Hide()
end

local function BuildPicker(f)
    local p = CreateFrame("Frame", nil, f)
    W.picker = p
    p:SetSize(8 * 32 + 16, 5 * 32 + 16)
    p:SetPoint("BOTTOMRIGHT", -12, COMPOSER + 2)
    p:SetFrameStrata("DIALOG")
    p:EnableMouse(true)
    ns.Rounded(p, "active", nil, true):SetAllPoints()
    for i, name in ipairs(ns.EMOJI) do
        local b = CreateFrame("Button", nil, p)
        b:SetSize(32, 32)
        b:SetPoint("TOPLEFT", 8 + (i - 1) % 8 * 32, -8 - math.floor((i - 1) / 8) * 32)
        local tex = b:CreateTexture(nil, "ARTWORK")
        tex:SetTexture(ns.MEDIA .. "emoji.tga")
        tex:SetTexCoord(ns.EmojiCoords(i))
        tex:SetSize(22, 22)
        tex:SetPoint("CENTER")
        b:SetScript("OnClick", function()
            W.input:Insert(":" .. name .. ": ")
            ns.Focus()
            if not IsShiftKeyDown() then p:Hide() end
        end)
    end
    p:Hide()
end

-- Addons cannot open a browser or reach the clipboard, so the address comes selected for Ctrl+C.
local function BuildCopy(f)
    local p = CreateFrame("Frame", nil, f)
    W.copy = p
    p:SetSize(360, 76)
    p:SetPoint("CENTER", SIDEBAR / 2, 0)
    p:SetClampedToScreen(true)
    p:SetFrameStrata("DIALOG")
    p:EnableMouse(true)
    ns.Rounded(p, "active", nil, true):SetAllPoints()
    local label = ns.Text(p, 12, "medium", "muted")
    label:SetPoint("TOPLEFT", 14, -12)
    local e = CreateFrame("EditBox", nil, p)
    ns.Font(e, "regular", 14)
    ns.Paint(e, "text", "link")
    e:SetAutoFocus(false)
    e:SetPoint("BOTTOMLEFT", 14, 12)
    e:SetPoint("BOTTOMRIGHT", -14, 12)
    e:SetHeight(24)
    e:SetScript("OnEscapePressed", function() p:Hide() end)
    e:SetScript("OnKeyUp", function(_, key)
        if IsControlKeyDown() and not key:find("CTRL") and key ~= "V" and key ~= "A" then p:Hide() end
    end)
    local close = ns.IconButton(p, "close", 12, function() p:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)
    p:Hide()
    function ns.CopyText(text, plain)
        p:SetPoint("CENTER", ns.Compact() and 0 or SIDEBAR / 2, 0)
        label:SetText(plain and "Ctrl+C" or L["Ctrl+C, then paste it in a browser"])
        p:Show()
        e:SetText(text)
        e:SetFocus()
        e:HighlightText()
    end
end

-- Window ----------------------------------------------------------------------------------

local function SavePlace(f)
    f:StopMovingOrSizing()
    local o = ns.Place()
    o.x, o.y, o.w, o.h = f:GetLeft(), f:GetBottom(), f:GetWidth(), f:GetHeight()
    ns.PlacePill()
end

function ns.PlacePill()
    local o = ns.Place()
    W.pill:ClearAllPoints()
    W.pill:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", o.x or 24, o.y or 40)
end
ns.SavePlace = SavePlace

-- Every edge and corner resizes the window; the edge lights up under the mouse.
local GRIPS = {
    { "LEFT", "TOPLEFT", "BOTTOMLEFT" }, { "RIGHT", "TOPRIGHT", "BOTTOMRIGHT" },
    { "TOP", "TOPLEFT", "TOPRIGHT" }, { "BOTTOM", "BOTTOMLEFT", "BOTTOMRIGHT" },
    { "TOPLEFT" }, { "TOPRIGHT" }, { "BOTTOMLEFT" }, { "BOTTOMRIGHT" },
}
local EDGE, CORNER = 6, 14

local function BuildGrips(f)
    local lit = {}
    for _, g in ipairs(GRIPS) do
        local side, from, to = g[1], g[2], g[3]
        local b = CreateFrame("Button", nil, f)
        W.grips = W.grips or {}
        W.grips[side] = b
        b:SetFrameStrata("HIGH")
        b:SetFrameLevel(b:GetFrameLevel() + 30) -- above the settings too
        if from then
            b:SetPoint(from)
            b:SetPoint(to)
            if side == "LEFT" or side == "RIGHT" then b:SetWidth(EDGE) else b:SetHeight(EDGE) end
            local line = ns.Fill(b, "accent", "OVERLAY")
            line:SetPoint(from)
            line:SetPoint(to)
            if side == "LEFT" or side == "RIGHT" then line:SetWidth(2) else line:SetHeight(2) end
            line:Hide()
            lit[side] = line
        else
            b:SetSize(CORNER, CORNER)
            b:SetPoint(side)
            b:SetFrameLevel(b:GetFrameLevel() + 5) -- a corner wins over the two edges it touches
        end
        local function Light(on)
            for name, line in pairs(lit) do
                if side == name or (not from and side:find(name, 1, true)) then line:SetShown(on) end
            end
        end
        b:SetScript("OnEnter", function() Light(true) end)
        b:SetScript("OnLeave", function() if not b.sizing then Light(false) end end)
        b:SetScript("OnMouseDown", function()
            b.sizing = true
            f:StartSizing(side)
        end)
        b:SetScript("OnMouseUp", function()
            b.sizing = nil
            Light(false)
            SavePlace(f)
            ns.Changed()
        end)
    end
    local mark = f:CreateTexture(nil, "OVERLAY")
    W.mark = mark
    mark:SetTexture(ns.MEDIA .. "corner.tga")
    mark:SetSize(10, 10)
    mark:SetPoint("BOTTOMRIGHT", -2, 2)
    ns.Paint(mark, "tint", "muted")
end

-- The corner of the gold frame stands where the mark of resizing is.
function ns.DrawMark() W.mark:SetShown(ns.Compact() or not ns.IsArt()) end

function ns.SetTextSize(delta)
    ns.db.opts.size = math.max(12, math.min(20, ns.db.opts.size + delta))
    ns.SetFont(W.secret, "regular", ns.db.opts.size)
    ns.SetFont(W.feedPlain, "medium", ns.db.opts.size)
    W.feed:Dirty()
    ns.Changed()
end

function ns.Build()
    local o = ns.db.opts
    local f = CreateFrame("Frame", "BalachkaFrame", UIParent)
    W.frame = f
    f:SetFrameStrata("MEDIUM")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    W.bg = ns.Fill(f, "window", nil, "stone")
    W.bg:SetAllPoints()
    -- What only the full view has.
    local window = f
    f = CreateFrame("Frame", nil, window)
    f:SetAllPoints()
    W.full = f

    ns.Border(f, "gold", window)
    ns.Plate(f)

    local side = ns.Fill(f, "sidebar", "BORDER", "marble")
    side:SetPoint("TOPLEFT")
    side:SetPoint("BOTTOMLEFT")
    side:SetWidth(SIDEBAR)
    local line = ns.Fill(f, "line", "BORDER")
    line:SetPoint("TOPLEFT", SIDEBAR, -HEADER)
    line:SetPoint("TOPRIGHT", 0, -HEADER)
    line:SetHeight(1)

    local ls = CreateFrame("ScrollFrame", nil, f)
    ls:SetPoint("TOPLEFT", 0, -SEARCH)
    ls:SetPoint("BOTTOMLEFT", 0, 6)
    ls:SetWidth(SIDEBAR)
    W.list = CreateFrame("Frame", nil, ls)
    W.list:SetSize(SIDEBAR, 1)
    ls:SetScrollChild(W.list)
    W.plus = ns.IconButton(W.list, "plus", 13, function() ns.ToggleChannels() end, "Add a channel")
    W.plus:SetFrameLevel(W.list:GetFrameLevel() + 5)
    ls:EnableMouseWheel(true)
    ls:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, (W.listHeight or 0) - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * ITEM)))
    end)

    local sbg = ns.Rounded(f, "input", "ARTWORK", true)
    sbg:SetPoint("TOPLEFT", 10, -9)
    sbg:SetSize(SIDEBAR - 48, 28)
    local q = CreateFrame("EditBox", "BalachkaSearch", f)
    W.search = q
    q:SetAutoFocus(false)
    ns.Font(q, "regular", 13)
    ns.Paint(q, "text", "text")
    q:SetPoint("TOPLEFT", 38, -9)
    q:SetSize(SIDEBAR - 102, 28)
    local gear = ns.IconButton(f, "gear", 16, function() ns.OpenSettings() end, "Settings")
    gear:SetPoint("LEFT", sbg, "RIGHT", 3, 0)
    local lens = q:CreateTexture(nil, "ARTWORK")
    lens:SetTexture(ns.MEDIA .. "search.tga")
    lens:SetSize(13, 13)
    lens:SetPoint("RIGHT", q, "LEFT", -7, 0)
    ns.Paint(lens, "tint", "muted")
    local qhint = ns.Text(q, 13, "regular", "muted")
    qhint:SetPoint("LEFT")
    ns.Static(qhint, "Find a player")
    local clear = ns.IconButton(f, "close", 10, function()
        q:SetText("")
        q:ClearFocus()
    end)
    clear:SetPoint("LEFT", q, "RIGHT", 2, 0)
    clear:Hide()
    q:SetScript("OnTextChanged", function(self)
        local empty = self:GetText() == ""
        qhint:SetShown(empty)
        clear:SetShown(not empty)
        ls:SetVerticalScroll(0)
        ns.Changed()
    end)
    q:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    q:SetScript("OnEnterPressed", function(self) -- opens the first result
        if strtrim(self:GetText()) == "" then return self:ClearFocus() end
        W.dirty = true
        ns.Flush()
        for _, e in ipairs(W.entries) do
            if type(e) == "table" then
                self:SetText("")
                self:ClearFocus()
                if e.player then ns.WhisperTo(e.player) else ns.Select(e.id) ns.Focus() end
                return
            end
        end
    end)

    local drag = CreateFrame("Button", nil, f)
    drag:SetPoint("TOPLEFT", SIDEBAR, 0)
    drag:SetPoint("TOPRIGHT")
    drag:SetHeight(HEADER)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() window:StartMoving() end)
    drag:SetScript("OnDragStop", function() SavePlace(window) end)
    drag:SetScript("OnClick", function()
        local c = ns.db.convs[ns.active]
        if c.kind == "dm" then ns.AskLevel(c) elseif c.kind == "channel" then ns.ShowCaught(c) end
    end)
    W.title = ns.Text(drag, 15, "semibold")
    W.title:SetPoint("TOPLEFT", 16, -7)
    W.sub = ns.Text(drag, 12, "regular", "muted")
    W.sub:SetPoint("TOPLEFT", 16, -26)
    W.title:SetWordWrap(false)
    W.sub:SetWordWrap(false)

    local close = ns.IconButton(drag, "minus", 14, function() ns.Toggle(false) end, "Fold")
    close:SetPoint("RIGHT", -10, 0)
    local plus = ns.IconButton(drag, "textplus", 18, function() ns.SetTextSize(1) end, "Larger text")
    local compact = ns.IconButton(drag, "compact", 14, function() ns.SetView("compact") end, "Compact view for playing")
    compact:SetPoint("RIGHT", close, "LEFT", 0, 0)
    plus:SetPoint("RIGHT", compact, "LEFT", -2, 0)
    local minus = ns.IconButton(drag, "textminus", 18, function() ns.SetTextSize(-1) end, "Smaller text")
    minus:SetPoint("RIGHT", plus, "LEFT", 0, 0)

    ns.BuildThread(f, SIDEBAR, HEADER, COMPOSER)
    f = window
    BuildGrips(f)
    f:HookScript("OnSizeChanged", function() ns.Changed() end)
    BuildComposer(f)
    BuildPicker(f)
    BuildCopy(f)
    ns.BuildChannels(f, SIDEBAR, HEADER)
    ns.BuildSettings(f, HEADER)

    ns.BuildHints(f)
    ns.BuildPill()
    ns.BuildCompact(f)
    ns.BuildMenu()
    ns.BuildReactions()
    ns.active = ns.Conv("say").id
    if o.after then o.view, o.auto, o.after = "compact", o.after == "auto" or nil, nil end -- left with the settings open
    local auto = o.auto
    ns.SetView(o.view)
    o.auto = auto
    ns.active = nil

    -- The pill's parent is always shown, so the once-a-frame redraw runs from its own frame.
    CreateFrame("Frame"):SetScript("OnUpdate", ns.Flush)
    ns.Toggle(not o.collapsed)
end

-- "id" is the chat to open: only it becomes read.
function ns.Toggle(show, id)
    if show == nil then show = not W.frame:IsShown() end
    ns.db.opts.collapsed = not show or nil
    local opens = show and not W.frame:IsShown() and ns.Compact() and not ns.db.opts.only
    local mark = opens and ns.FeedMark() or nil
    W.frame:SetShown(show)
    W.pill:SetShown(not show)
    if show then ns.HideToast() end
    if show then
        ns.Select(id or ns.active or ns.db.opts.active or "say")
        ns.SeeFeed()
        if opens then
            ns.mark, ns.toMark = mark, mark ~= nil
            ns.RefillFeed()
        end
    end
    ns.Changed()
end
