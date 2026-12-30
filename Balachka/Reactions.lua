-- Reactions: one emoji of each player under a message. They travel as hidden messages between Balachka users.
local _, ns = ...

local C, L = ns.color, ns.L
local QUICK = { "up", "heart", "joy", "fire", "ok", "tada", "sad", "down" }
local MAX, CHIP = 40, 22 -- players remembered per message; height of the row under a bubble
local shade, bar

function ns.CanReact(c, m) return ns.CanAddon(c) and ns.CanWrite(c) and not m.sys and not m.hidden and not ns.ReadOnly(m) end

-- m.r: { { player, emoji }, ... } in the order they came.
function ns.ReactionOf(m, name)
    for _, r in ipairs(m.r or {}) do if r[1] == name then return r[2] end end
end

function ns.SetReaction(c, m, name, emoji)
    local list = m.r or {}
    for i, r in ipairs(list) do if r[1] == name then table.remove(list, i) break end end
    if emoji and #list < MAX then list[#list + 1] = { name, emoji } end
    m.r = #list > 0 and list or nil
    ns.FeedChanged()
    ns.Changed(c)
end

-- { emoji, number, names, mine } for each emoji, the first one first.
local function Groups(m)
    local out, at = {}, {}
    for _, r in ipairs(m.r or {}) do
        local g = at[r[2]]
        if not g then
            g = { r[2], 0, {}, false }
            at[r[2]], out[#out + 1] = g, g
        end
        g[2] = g[2] + 1
        g[3][#g[3] + 1] = r[1] == ns.me and L["You"] or r[1]
        g[4] = g[4] or r[1] == ns.me
    end
    return out
end

-- At the end of a line of the compact feed.
function ns.ReactionText(m)
    local s = ""
    for _, g in ipairs(Groups(m)) do s = s .. "  " .. ns.EmojiMarkup(g[1]) .. ns.Tint(tostring(g[2]), C.muted) end
    return s
end

local function React(c, m, emoji)
    local ok, err = ns.SendReaction(c, m, emoji)
    if not ok then ns.Notice(err) end
end

local function Chip(r, i)
    r.chips = r.chips or {}
    if r.chips[i] then return r.chips[i] end
    local b = CreateFrame("Button", nil, r)
    b:SetHeight(20)
    b.bg = ns.Rounded(b, "bubble")
    b.bg:SetAllPoints()
    b.text = ns.Text(b, 12, "medium")
    b.text:SetPoint("LEFT", 6, 0)
    b:SetScript("OnClick", function() React(ns.db.convs[ns.active], r.m, b.emoji) end)
    b:SetScript("OnEnter", function()
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:SetText(b.names)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.chips[i] = b
    return b
end

-- The row of reactions under a bubble; returns its height.
function ns.DrawReactions(r, m, out)
    local list, x = Groups(m), 0
    for i, g in ipairs(list) do
        local b = Chip(r, i)
        b.emoji, b.names = g[1], table.concat(g[3], ", ")
        b.text:SetText(ns.EmojiMarkup(g[1]) .. " " .. g[2])
        local c = g[4] and C.bubbleOut or C.bubble
        b.bg:SetVertexColor(c[1], c[2], c[3])
        b:SetWidth(math.ceil(b.text:GetUnboundedStringWidth()) + 12)
        b:ClearAllPoints()
        if out then b:SetPoint("TOPRIGHT", r.bubble, "BOTTOMRIGHT", -x, -3) else b:SetPoint("TOPLEFT", r.bubble, "BOTTOMLEFT", x, -3) end
        b:SetShown(x + b:GetWidth() <= r:GetWidth() - 60)
        x = x + b:GetWidth() + 4
    end
    for i = #list + 1, #(r.chips or {}) do r.chips[i]:Hide() end
    return #list > 0 and CHIP + 2 or 0
end

-- The choice at the mouse.
function ns.PickReaction(c, m)
    bar.chat, bar.message = c, m
    local mine = ns.ReactionOf(m, ns.me)
    for _, b in ipairs(bar.list) do b.mine:SetShown(b.emoji == mine) end
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    bar:ClearAllPoints()
    bar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / scale - 40, y / scale + 10)
    shade:Show()
end

function ns.BuildReactions()
    shade = CreateFrame("Button", "BalachkaReactShade", UIParent) -- a click anywhere else closes the choice
    shade:SetAllPoints()
    shade:SetFrameStrata("FULLSCREEN")
    shade:RegisterForClicks("LeftButtonDown", "RightButtonDown")
    shade:SetScript("OnClick", function() shade:Hide() end)
    bar = CreateFrame("Frame", "BalachkaReact", shade)
    bar:SetSize(#QUICK * 32 + 12, 42)
    bar:SetPoint("CENTER")
    bar:SetFrameStrata("FULLSCREEN_DIALOG")
    bar:SetClampedToScreen(true)
    bar:EnableMouse(true)
    ns.Rounded(bar, "active", nil, true):SetAllPoints()
    bar.list = {}
    for i, name in ipairs(QUICK) do
        local b = CreateFrame("Button", nil, bar)
        b:SetSize(30, 30)
        b:SetPoint("LEFT", 7 + (i - 1) * 32, 0)
        b.mine = ns.Rounded(b, "bubbleOut", "BORDER")
        b.mine:SetAllPoints()
        b.emoji = name
        local light = ns.Rounded(b, "line", "BORDER")
        light:SetAllPoints()
        light:Hide()
        local text = ns.Text(b, 14)
        text:SetPoint("CENTER")
        text:SetText((ns.EmojiMarkup(name):gsub(":18:18:", ":22:22:")))
        b:SetScript("OnEnter", function() light:Show() end)
        b:SetScript("OnLeave", function() light:Hide() end)
        b:SetScript("OnClick", function()
            shade:Hide()
            React(bar.chat, bar.message, name)
        end)
        bar.list[i] = b
    end
    shade:Hide()
end
