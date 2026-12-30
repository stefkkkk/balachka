-- The message area: bubbles, pictures, and the plain pane for secret text in instances.
local _, ns = ...
local L = ns.L

local C, W = ns.color, ns.W
local SHOWN, MOST, PAGE = 80, 160, 40 -- rows drawn at the end of a chat, at most, and added when one scrolls to the edge
local GAP = 300 -- seconds after which the same author gets a new header
local AV = 28
local QUOTE = 33 -- height of the quoted lines above a reply
local GOLD, GREY = { 0.85, 0.65, 0.15 }, { 0.5, 0.5, 0.56 } -- borders of the bubbles in the Warcraft theme
local rows, contentHeight, drawn = {}, 0, 0
local top, last -- the first and the last message drawn; no "last" while the end of the chat is drawn
local below = 0 -- messages after the drawn ones

-- A failure told for a few seconds; the line of a reply or an edit is not covered by it.
local function Tell(text)
    if ns.editing or ns.replying then return end
    ns.Notice(text)
    local shown = W.notice:GetText()
    C_Timer.After(6, function()
        if not ns.editing and not ns.replying and W.notice:GetText() == shown then ns.Notice(nil) end
    end)
end

-- "Show Message" of a line the game's filter has hidden: the game puts the text only into its own chat frames.
-- Line numbers start anew at each login, so older messages may not be looked up by them.
local function Uncensor(line)
    -- Right after an update by /reload the login is not known yet: only today's messages then.
    local since, text = ns.db.opts.login or time() - 12 * 3600, nil
    if C_ChatInfo.IsValidChatLine(line) then
        C_ChatInfo.UncensorChatLine(line)
        text = C_ChatInfo.GetChatLineText(line)
    end
    if ns.Secret(text) then return Tell(L["The game does not let addons read messages here. Try again outside"]) end
    local done
    if text and text ~= "" then
        for _, c in pairs(ns.db.convs) do
            for _, m in ipairs(c.msgs) do
                if m.t >= since and m.x and ns.IsHidden(m.x, line) then
                    m.x = m.sys and text:find(m.a, 1, true) ~= 1 and m.a .. " " .. text or text -- "/e" comes without the name
                    done = true
                    ns.Changed(c)
                end
            end
        end
    end
    if not done then return Tell(L["The game no longer keeps the text of this message"]) end
    ns.RefillFeed()
end

local function OnLink(_, link, text, button)
    local line = tonumber(link:match("^censoredmessage:(%d+)"))
    if line then return Uncensor(line) end
    local url = link:match("^balachka:(.+)$")
    if url then return ns.CopyText(url) end
    -- The game would open its own field from our code and taint it: whispers go through us.
    local ref = ns.Ref(link:match("^player:.*:b(%d+)$"))
    local chat = link:match("^balachkachat:(.+)$")
    if chat then
        ns.Select(chat)
        return ns.Focus()
    end
    local player = link:match("^player:([^:]+)")
    if player and button == "RightButton" then return ns.PlayerMenu(player, nil, ref and ref.m, ref and ref.c) end
    if player then return ns.WhisperTo(player) end
    if link:find("^trade:") and not IsModifiedClick() then ns.OpenRecipes(text) end
    local ok, err = pcall(SetItemRef, link, text, button, DEFAULT_CHAT_FRAME)
    if not ok then ns.Notice(L["The game did not open the link: %s"]:format(tostring(err):sub(1, 80))) end
end

-- A profession opens only after the server answers, so say what is going on meanwhile.
local asked, opening = 0, nil
function ns.OpenRecipes(text)
    if ns.editing or ns.replying then return end
    asked = asked + 1
    local mine = asked
    ns.Notice(L["Opening %s…"]:format(text:match("|h(%[.-%])|h") or L["recipes"]))
    opening = W.notice:GetText()
    C_Timer.After(5, function()
        if mine == asked then ns.Notice(L["The recipes did not open: the player may be offline"]) end
    end)
end

function ns.RecipesOpened()
    if opening and W.notice:GetText() == opening then ns.Notice(nil) end
    asked, opening = asked + 1, nil
end

local function OnLinkEnter(self, link)
    if link:find("^item:") or link:find("^spell:") or link:find("^quest:") or link:find("^enchant:") then
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetHyperlink(link)
        GameTooltip:Show()
    elseif link:find("^trade:") then
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetText(L["Click to see the recipes"])
        GameTooltip:Show()
    elseif link:find("^balachkachat:") or link:find("^player:.*:b%d+$") then
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetText(link:find("^player:") and L["Click: whisper. Right click: react and more"] or L["Write here"])
        GameTooltip:Show()
    end
end

-- The layer that holds the links must not take the mouse itself, as in the game's own chat.
local function Links(frame)
    frame:EnableMouse(false)
    frame:SetHyperlinksEnabled(true)
    frame:SetScript("OnHyperlinkClick", OnLink)
    frame:SetScript("OnHyperlinkEnter", OnLinkEnter)
    frame:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)
end

ns.Links = Links

local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Frame", nil, W.content)
    r.day = ns.Text(r, 11, "medium", "muted")
    r.day:SetPoint("TOP", 0, -10)
    r.fresh = CreateFrame("Frame", nil, r)
    r.fresh:SetHeight(20)
    r.fresh.text = ns.Text(r.fresh, 11, "semibold", "accent")
    r.fresh.text:SetPoint("CENTER")
    for _, side in ipairs({ "LEFT", "RIGHT" }) do
        local line = ns.Fill(r.fresh, "accent", "ARTWORK")
        line:SetHeight(1)
        line:SetPoint(side, side == "LEFT" and 10 or -10, 0)
        line:SetPoint(side == "LEFT" and "RIGHT" or "LEFT", r.fresh.text, side, side == "LEFT" and -10 or 10, 0)
    end
    r.avatar = ns.Avatar(r, AV)
    r.who = CreateFrame("Button", nil, r)
    r.who:SetHeight(18)
    r.name = ns.Text(r.who, 13, "medium")
    r.name:SetPoint("LEFT")
    r.meta = ns.Text(r.who, 11, "regular", "muted")
    r.meta:SetPoint("LEFT", r.name, "RIGHT", 7, 0)
    r.who:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.who:SetScript("OnClick", function(_, button)
        local c, addr = ns.db.convs[ns.active], r.m.addr or r.m.a
        if not addr or c.kind == "bn" then return end
        if button == "RightButton" then ns.PlayerMenu(addr, nil, r.m, c) else ns.WhisperTo(addr) end
    end)
    r.bubble = CreateFrame("Frame", nil, r)
    r.bg = ns.Rounded(r.bubble, "bubble", nil, true)
    r.bg:SetAllPoints()
    r.links = CreateFrame("Frame", nil, r.bubble)
    r.links:SetAllPoints()
    r.text = ns.Text(r.links, 14)
    r.text:SetSpacing(3)
    Links(r.links)
    r.time = ns.Text(r, 11, "regular", "muted")
    r.edit = ns.IconButton(r, "pencil", 13, function() ns.StartEdit(r.m) end, "Edit")
    r.reply = ns.IconButton(r, "reply", 13, function() ns.StartReply(r.m) end, "Reply")
    r.react = ns.IconButton(r, "smile", 13, function() ns.PickReaction(ns.db.convs[ns.active], r.m) end, "React")
    r.edit:SetAlpha(0)
    r.reply:SetAlpha(0)
    r.react:SetAlpha(0)
    local function Hover(on) -- the buttons take the place of the time
        return function()
            r.edit:SetAlpha(on and 1 or 0)
            r.reply:SetAlpha(on and 1 or 0)
            r.react:SetAlpha(on and 1 or 0)
            r.time:SetAlpha(on and not r.m.sys and 0 or 1)
        end
    end
    r.bubble:EnableMouse(true)
    r.bubble:SetScript("OnEnter", Hover(true))
    r.bubble:SetScript("OnLeave", Hover(false))
    r.edit:HookScript("OnEnter", Hover(true))
    r.edit:HookScript("OnLeave", Hover(false))
    r.reply:HookScript("OnEnter", Hover(true))
    r.reply:HookScript("OnLeave", Hover(false))
    r.react:HookScript("OnEnter", Hover(true))
    r.react:HookScript("OnLeave", Hover(false))
    r.quote = CreateFrame("Button", nil, r.bubble)
    r.quote:SetPoint("TOPLEFT", 11, -8)
    r.quote:SetHeight(QUOTE)
    r.quote:SetScript("OnClick", function() ns.GoTo(r.m.q) end)
    r.quote:SetScript("OnEnter", Hover(true))
    r.quote:SetScript("OnLeave", Hover(false))
    local bar = ns.Fill(r.quote, "accent", "ARTWORK")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("BOTTOMLEFT")
    bar:SetWidth(2)
    r.qname = ns.Text(r.quote, 12, "medium", "accent")
    r.qname:SetPoint("TOPLEFT", 9, 0)
    r.qtext = ns.Text(r.quote, 12, "regular", "quote")
    r.qtext:SetPoint("BOTTOMLEFT", 9, 0)
    r.qtext:SetWordWrap(false)
    r.bubble:SetScript("OnMouseUp", function(_, button)
        local c = ns.db.convs[ns.active]
        if button == "RightButton" then
            if not r.m.out and r.m.a and c.kind ~= "bn" then ns.PlayerMenu(r.m.addr or r.m.a, nil, r.m, c) end
            return
        end
        if r.m.hidden then
            r.m.hidden = nil
            ns.Changed()
        end
    end)
    r.px = {}
    rows[i] = r
    return r
end

-- Merge equal pixels into rectangles, so a picture needs hundreds of textures, not thousands.
local decoded = setmetatable({}, { __mode = "v" })
function ns.ImageRects(code)
    if decoded[code] then return decoded[code] end
    local img = ns.DecodeImage(code)
    if not img then return end
    local w, h, px, used, rects = img.w, img.h, img.px, {}, {}
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local at = y * w + x
            if not used[at] then
                local v, rw, rh = px[at], 1, 1
                while x + rw < w and px[at + rw] == v and not used[at + rw] do rw = rw + 1 end
                local grow = true
                while grow and y + rh < h do
                    for dx = 0, rw - 1 do
                        local p = at + rh * w + dx
                        if px[p] ~= v or used[p] then grow = false break end
                    end
                    if grow then rh = rh + 1 end
                end
                for dy = 0, rh - 1 do
                    for dx = 0, rw - 1 do used[at + dy * w + dx] = true end
                end
                rects[#rects + 1] = { x, y, rw, rh, img.palette[v] }
            end
        end
    end
    img.rects = rects
    decoded[code] = img
    return img
end

local function DrawImage(r, m)
    local img = m and not m.hidden and ns.ImageRects(m.img)
    local n = img and #img.rects or 0
    local scale = 3
    if img and r.code ~= m.img then
        for i, q in ipairs(img.rects) do
            local t = r.px[i]
            if not t then
                t = r.bubble:CreateTexture(nil, "ARTWORK")
                r.px[i] = t
            end
            t:SetColorTexture(q[5][1], q[5][2], q[5][3], 1)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", 6 + q[1] * scale, -6 - q[2] * scale)
            t:SetSize(q[3] * scale, q[4] * scale)
            t:Show()
        end
    end
    local code = img and m.img or nil
    if r.code ~= code then
        for i = n + 1, #r.px do r.px[i]:Hide() end
    end
    r.code = code
    if img then return img.w * scale + 12, img.h * scale + 12 end
end

local DAYS = {}
local function DayName(t)
    local d = date("%d.%m.%Y", t)
    if d == date("%d.%m.%Y", time()) then return L["Today"] end
    if d == date("%d.%m.%Y", time() - 86400) then return L["Yesterday"] end
    DAYS[d] = DAYS[d] or d
    return DAYS[d]
end

local function DrawRow(r, m, prev, width)
    r.m = m
    local y = 0
    local newDay = not prev or date("%Y%m%d", prev.t) ~= date("%Y%m%d", m.t)
    r.day:SetText(newDay and DayName(m.t) or "")
    if newDay then y = 32 end
    local fresh = m == ns.mark
    r.fresh:SetShown(fresh)
    if fresh then
        r.fresh.text:SetText(L["New messages"])
        r.fresh:ClearAllPoints()
        r.fresh:SetPoint("TOPLEFT", 0, -y - (newDay and 0 or 8))
        r.fresh:SetPoint("TOPRIGHT", 0, -y - (newDay and 0 or 8))
        y = y + (newDay and 28 or 26)
    end

    local first = newDay or fresh or prev.a ~= m.a or prev.out ~= m.out or prev.sys ~= m.sys or m.t - prev.t > GAP
    local out, head = m.out and not m.sys, first and not m.out and not m.sys
    if first and not newDay then y = y + 10 end
    r.avatar:SetShown(head)
    r.who:SetShown(head)
    if head then
        local p = ns.db.players[m.a]
        r.avatar:Set(m.a, p and p.class)
        r.avatar:ClearAllPoints()
        r.avatar:SetPoint("TOPLEFT", 8, -y)
        r.who:ClearAllPoints()
        r.who:SetPoint("TOPLEFT", 8 + AV + 10, -y)
        r.name:SetText(m.a)
        local conv = ns.db.convs[ns.active]
        local nc = conv.kind == "bn" and C.friend or ns.NameColor(m.a)
        r.name:SetTextColor(nc[1], nc[2], nc[3])
        r.meta:SetText(ns.DescribeTinted(m.a) .. (m.yell and " • " .. L["yells"] or ""))
        r.who:SetWidth(r.name:GetStringWidth() + r.meta:GetStringWidth() + 8)
        y = y + 21
    end

    local size = ns.db.opts.size
    ns.SetFont(r.text, "regular", m.sys and size - 1 or size)
    local color = m.sys and (m.c or C.muted) or C.text
    r.text:SetTextColor(color[1], color[2], color[3])
    local bw, bh = DrawImage(r, m.img and m or nil)
    if bw then
        r.text:SetText("")
    else
        r.text:SetText(m.hidden and L["A picture from a stranger. Click to show it"] or m.img and L["The picture is damaged"] or ns.Render(m.x, m.sys))
        local max = m.sys and width - 90 or math.floor((width - 60) * 0.8)
        r.text:SetWidth(math.min(max, math.ceil(r.text:GetUnboundedStringWidth()) + 1))
        r.text:SetWidth(math.ceil(r.text:GetWrappedWidth()) + 1) -- a wrapped bubble hugs its longest line
        bw, bh = r.text:GetWidth() + 22, math.ceil(r.text:GetStringHeight()) + 15
        if m.q then
            r.qname:SetText(m.q.a == ns.me and L["You"] or m.q.a or "")
            local qc = m.q.a == ns.me and C.accent or ns.NameColor(m.q.a)
            r.qname:SetTextColor(qc[1], qc[2], qc[3])
            r.qtext:SetText(ns.Render(ns.Escape(m.q.x)))
            local want = math.max(r.qname:GetUnboundedStringWidth(), r.qtext:GetUnboundedStringWidth()) + 10
            bw = math.max(bw, math.min(max, math.ceil(want)) + 22)
            r.quote:SetWidth(bw - 22)
            r.qtext:SetWidth(bw - 32)
            bh = bh + QUOTE + 5
        end
        if m.sys then bh = bh - 9 end
    end
    r.quote:SetShown(m.q ~= nil and not m.img)
    r.text:ClearAllPoints()
    r.text:SetPoint("TOPLEFT", r.bubble, "TOPLEFT", 11, m.q and -(7 + QUOTE + 5) or -7)
    r.bg:SetShown(not m.sys)
    local bc = out and C.bubbleOut or m.ping and C.bubblePing or C.bubble
    r.bg:SetVertexColor(bc[1], bc[2], bc[3])
    ns.Edge(r.bg, not m.sys, out and GOLD or m.ping and C.mention or GREY)
    r.bubble:SetSize(bw, bh)
    r.bubble:ClearAllPoints()
    r.time:ClearAllPoints()
    r.edit:ClearAllPoints()
    r.reply:ClearAllPoints()
    r.react:ClearAllPoints()
    if out then
        r.bubble:SetPoint("TOPRIGHT", -8, -y)
        r.time:SetPoint("BOTTOMRIGHT", r.bubble, "BOTTOMLEFT", -7, 5)
        r.edit:SetPoint("BOTTOMRIGHT", r.bubble, "BOTTOMLEFT", -3, 0)
        r.reply:SetPoint("BOTTOMRIGHT", r.bubble, "BOTTOMLEFT", m.img and -3 or -26, 0)
        r.react:SetPoint("RIGHT", r.reply, "LEFT", 0, 0)
    else
        r.bubble:SetPoint("TOPLEFT", m.sys and 0 or 8 + AV + 10, -y)
        r.time:SetPoint("BOTTOMLEFT", r.bubble, "BOTTOMRIGHT", 7, m.sys and 0 or 5)
        r.reply:SetPoint("BOTTOMLEFT", r.bubble, "BOTTOMRIGHT", 3, 0)
        r.react:SetPoint("LEFT", r.reply, "RIGHT", 0, 0)
    end
    r.edit:SetShown(out and not m.img and not ns.ReadOnly(m))
    r.reply:SetShown(not m.sys and not m.hidden and not ns.ReadOnly(m))
    r.react:SetShown(ns.CanReact(ns.db.convs[ns.active], m))
    local state = m.st == "sending" and L["sending"] or m.st == "failed" and L["not sent"] or nil
    r.time:SetText(state or ((m.e and L["edited"] .. " " or "") .. date("%H:%M", m.t)))
    return y + bh + 3 + ns.DrawReactions(r, m, out)
end

function W.AtBottom()
    return below == 0 and W.scroll:GetVerticalScroll() >= contentHeight - W.scroll:GetHeight() - 4
end

local function ScrollTo(v)
    local max = math.max(0, contentHeight - W.scroll:GetHeight())
    W.scroll:SetVerticalScroll(math.max(0, math.min(max, v)))
    local bottom = W.AtBottom()
    W.down:SetShown(not bottom)
    local c = ns.db.convs[ns.active]
    if bottom and c and (c.unread > 0 or c.replies or c.alls or c.fresh) and W.frame:IsShown() and not BalachkaSettingsPanel:IsShown() then
        ns.MarkRead(c)
        W.dirty = true
    elseif c and c.fresh and W.frame:IsShown() and not BalachkaSettingsPanel:IsShown() then -- read down to the last row in sight
        local edge, under = W.scroll:GetVerticalScroll() + W.scroll:GetHeight(), below
        local talk = 0 -- lines of the game are not counted as unread
        for i = #c.msgs - below + 1, #c.msgs do
            if c.msgs[i] and not c.msgs[i].sys and not c.msgs[i].out then talk = talk + 1 end
        end
        for i = drawn, 1, -1 do
            if rows[i].top + rows[i].tall <= edge then break end
            under = under + 1
            if not rows[i].m.sys and not rows[i].m.out then talk = talk + 1 end
        end
        if under > 0 and under < c.fresh then
            c.fresh = under
            c.unread = math.max(math.min(c.unread, talk), (c.replies or 0) + (c.alls or 0))
            W.dirty = true
        end
    end
end

-- "page": -1 or 1 draws more of the older or the newer messages, and what is in sight stays where it is.
function ns.DrawThread(page)
    local c = ns.db.convs[ns.active]
    local toMark = ns.toMark and ns.mark
    local stick = not page and (ns.toBottom or not toMark and W.AtBottom())
    ns.toBottom, ns.toMark = nil, nil
    local width = W.scroll:GetWidth()
    local held, offset -- the topmost message in sight
    if page then
        for i = 1, drawn do
            if rows[i].top + rows[i].tall > W.scroll:GetVerticalScroll() then
                held, offset = rows[i].m, rows[i].top - W.scroll:GetVerticalScroll()
                break
            end
        end
    end
    local list = ns.Older(c)
    local before = #list
    local function At(i) return i <= before and list[i] or c.msgs[i - before] end
    local count = before + #c.msgs
    local from, to = math.max(1, count - SHOWN + 1), count
    if not stick then
        local first, final
        for i = count, 1, -1 do
            local m = At(i)
            if toMark then
                if m == toMark then first = math.max(1, i - 3) end
            else
                if m == top then first = i end
                if m == last then final = i end
            end
        end
        if toMark then -- the first new message is drawn however far back it is
            from = math.min(from, first or from)
        elseif not first and top then -- it left the history: the one next to it
            for i = count, 1, -1 do if At(i).t >= top.t then first = i end end
        end
        if not toMark and first then -- while one reads above the bottom, the text must not move under the eyes
            from = last and first or math.min(from, first)
            to = final or count
        end
        if page == -1 then from = math.max(1, from - PAGE) end
        if page == 1 then
            to = math.min(count, to + PAGE)
            from = math.max(from, to - MOST + 1)
        end
        to = math.min(to, from + MOST - 1)
    end
    top, last, below = At(from), to < count and At(to) or nil, count - to
    local msgs = setmetatable({}, { __index = function(_, i) return At(i) end })
    local markTop
    local y, n = 8, 0
    local heldTop
    for i = from, to do
        n = n + 1
        local r = Row(n)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetWidth(width)
        r.top = y
        local h = DrawRow(r, msgs[i], i > from and msgs[i - 1] or nil, width)
        r:SetHeight(h)
        r.tall = h
        if msgs[i] == toMark then markTop = y end
        if msgs[i] == held then heldTop = y - offset end
        r:Show()
        y = y + h
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    contentHeight, drawn = y + 6, n
    W.content:SetSize(width, contentHeight)
    W.empty:SetShown(n == 0)
    ScrollTo(stick and contentHeight or markTop and markTop - 40 or heldTop or W.scroll:GetVerticalScroll())
end

-- Click on a quote: scroll to the message it quotes, if it is still in the drawn history.
function ns.GoTo(q)
    for _, r in ipairs(rows) do
        local m = r.m
        if q and r:IsShown() and m.t == q.t and m.a == q.a and (m.h or ns.Hash(m.img or m.x)) == q.h then
            ScrollTo(r.top - 20)
            return
        end
    end
end

function ns.ScrollDown()
    if below > 0 then
        ns.toBottom = true
        return ns.DrawThread()
    end
    ScrollTo(contentHeight)
end

-- By the wheel; near an edge of what is drawn the next messages are added.
local function Wheel(delta)
    if ns.toBottom or ns.toMark then return end -- another chat is about to be drawn
    ScrollTo(W.scroll:GetVerticalScroll() - delta * 60)
    local at, c = W.scroll:GetVerticalScroll(), ns.db.convs[ns.active]
    if delta > 0 and at < 200 and drawn > 0 then
        local list = ns.Older(c)
        if top == (list[1] or c.msgs[1]) then
            if not ns.HasOlder(c) then return end
            ns.LoadOlder(c)
        end
        ns.DrawThread(-1)
    elseif delta < 0 and below > 0 and at > contentHeight - W.scroll:GetHeight() - 200 then
        ns.DrawThread(1)
    end
end

-- In dungeons, raids and battlegrounds the game hands chat over as secret values: they can be
-- shown, but not read, measured or saved. A ScrollingMessageFrame shows them as they are.
function ns.AddLine(text, r, g, b)
    W.secret:AddMessage(text, r or 1, g or 1, b or 1)
end

function ns.AddSecret(label, sender, text, color)
    W.secret:AddMessage(string.format("%s  %s: %s", label, sender, text), color[1], color[2], color[3])
end

function ns.ShowSecret(on)
    W.secret:SetShown(on)
    W.scroll:SetShown(not on)
    W.secretLabel:SetShown(on)
end

function ns.BuildThread(f, sidebar, header, composer)
    local s = CreateFrame("ScrollFrame", nil, f)
    W.scroll = s
    s:SetPoint("TOPLEFT", sidebar + 6, -header - 1)
    s:SetPoint("BOTTOMRIGHT", W.frame, "BOTTOMRIGHT", -8, composer + 6)
    W.content = CreateFrame("Frame", nil, s)
    W.content:SetSize(1, 1)
    s:SetScrollChild(W.content)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(_, delta) Wheel(delta) end)

    W.empty = ns.Text(f, 13, "regular", "muted")
    W.empty:SetPoint("CENTER", s, "CENTER")
    ns.Static(W.empty, "No messages here yet")

    W.down = ns.IconButton(f, "down", 16, ns.ScrollDown, "To the latest")
    W.down:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -8, 6)
    W.down:SetFrameStrata("HIGH")
    W.down:Hide()

    local m = CreateFrame("ScrollingMessageFrame", nil, f)
    W.secret = m
    m:SetPoint("TOPLEFT", s, "TOPLEFT", 10, -30)
    m:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -10, 4)
    ns.Font(m, "regular", ns.db.opts.size, true)
    m:SetJustifyH("LEFT")
    m:SetSpacing(4)
    m:SetFading(false)
    m:SetMaxLines(300)
    m:EnableMouseWheel(true)
    m:SetScript("OnMouseWheel", function(self, delta) if delta > 0 then self:ScrollUp() else self:ScrollDown() end end)
    m:Hide()
    W.secretLabel = ns.Text(f, 12, "medium", "accent")
    W.secretLabel:SetPoint("TOPLEFT", s, "TOPLEFT", 10, -9)
    ns.Static(W.secretLabel, "Dungeon: all chats together, no history. Press Enter to answer")
    W.secretLabel:Hide()
end
