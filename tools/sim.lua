-- A small stand-in for the WoW client: enough widgets and API to run the addon and lay it out.
-- An unknown widget method is an error, so a typo in the addon fails here.
local M = {} -- methods by widget
local py = ...
sim = { frames = {}, timers = {}, sent = {}, addon = {}, now = 1798560000, uptime = 0, bindings = {}, events = {}, locked = false, instance = false, combat = false }

local function rel(self, t) return t or self.parent end
local POINT = { TOPLEFT = { 0, 1 }, TOP = { .5, 1 }, TOPRIGHT = { 1, 1 }, LEFT = { 0, .5 }, CENTER = { .5, .5 }, RIGHT = { 1, .5 }, BOTTOMLEFT = { 0, 0 }, BOTTOM = { .5, 0 }, BOTTOMRIGHT = { 1, 0 } }

local R = {} -- region
function R:SetPoint(p, a, b, c, d)
    local to, tp, x, y
    if type(a) == "table" then to, tp, x, y = a, b, c, d elseif type(a) == "string" then error("named frame") else tp, x, y = p, a, b end
    if type(tp) ~= "string" then tp, x, y = p, tp, x end
    assert(POINT[p] and POINT[tp], "bad point")
    self.points[p] = { rel(self, to), tp, x or 0, y or 0 }
end
function R:GetNumPoints() local n = 0 for _ in pairs(self.points) do n = n + 1 end return n end
function R:ClearAllPoints() self.points = {} end
function R:SetAllPoints(t) self.points = {} self:SetPoint("TOPLEFT", rel(self, t), "TOPLEFT") self:SetPoint("BOTTOMRIGHT", rel(self, t), "BOTTOMRIGHT") end
function R:SetSize(w, h) self.w, self.h = w, h end
function R:SetWidth(w) self.w = w end
function R:SetHeight(h) self.h = h end
function R:Show() if not self.shown then self.shown = true if self.scripts and self.scripts.OnShow then self.scripts.OnShow(self) end end end
function R:Hide() self.shown = false end
function R:SetShown(v) if v then self:Show() else self:Hide() end end
function R:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function R:IsShown() return self.shown end
function R:SetAlpha(a) self.alpha = a end
function R:GetParent() return self.parent end

local function own(self)
    local w, h = self.w, self.h
    if self.kind == "FontString" then
        if not w or w == 0 then w = self:GetUnboundedStringWidth() end
        if not h or h == 0 then h = self:GetStringHeight() end
    end
    return w or 0, h or 0
end
function sim.rect(self)
    if self == UIParent then return 0, 0, self.w, self.h end
    if self.scrollOf then
        local l, b, w, h = sim.rect(self.scrollOf)
        return l, b + h + self.scrollOf.scroll - self.h, self.w, self.h
    end
    local xs, ys = {}, {}
    for p, a in pairs(self.points) do
        local l, b, w, h = sim.rect(a[1])
        local f, t = POINT[p], POINT[a[2]]
        xs[f[1]] = l + w * t[1] + a[3]
        ys[f[2]] = b + h * t[2] + a[4]
    end
    assert(next(xs), "no anchor: " .. tostring(self.name or self.kind))
    local function axis(v, size)
        if v[0] and v[1] then return v[0], v[1] - v[0] end
        if v[0] then return v[0], size end
        if v[1] then return v[1] - size, size end
        return v[.5] - size / 2, size
    end
    local ow, oh
    if not (xs[0] and xs[1]) or not (ys[0] and ys[1]) then
        if self.kind == "FontString" and xs[0] and xs[1] then self.fitw = xs[1] - xs[0] end
        ow, oh = own(self)
        self.fitw = nil
    end
    local l, w = axis(xs, ow)
    local b, h = axis(ys, oh)
    return l, b, w, h
end
function R:GetWidth() return self.w or select(3, sim.rect(self)) end
function R:GetObjectType() return self.kind end
function R:GetHeight() return self.h or select(4, sim.rect(self)) end
function R:GetLeft() return (sim.rect(self)) end
function R:GetBottom() return (select(2, sim.rect(self))) end

local T = setmetatable({}, { __index = R })
function T:SetTexture(p, h) self.file, self.solid, self.wrap = p, nil, h == "REPEAT" end
function T:SetHorizTile(v) self.tile = v or nil end
function T:SetVertTile(v) self.tile = v or nil end
function T:SetColorTexture(r, g, b, a) self.solid = true self.color = { r, g, b, a or 1 } end
function T:SetVertexColor(r, g, b, a) self.color = { r, g, b, a or 1 } end
function T:SetTexCoord(...) self.coords = { ... } end
function T:SetTextureSliceMargins(l) self.slice = l end

local S = setmetatable({}, { __index = R })
-- sim.cold: just after the start of the game an addon's font file may not be loaded yet. SetFont then answers
-- false, GetFont gives nothing and the size 0, and a text without any font is an error.
function S:SetFont(f, size, flags)
    assert(type(f) == "string" and flags)
    assert(type(size) == "number" and size > 0, "SetFont: invalid font height")
    if sim.cold and f:find("AddOns", 1, true) then return false end
    self.font, self.size = f, size
    return true
end
function S:SetFontObject(o) self.font, self.size = o.font, o.size end
function S:GetFont() return self.font, self.size or 0, "" end
function S:SetShadowColor() end
function S:SetTextColor(r, g, b) self.color = { r, g, b, 1 } end
function S:SetText(t) 
    assert(self.font, "SetText: Font not set")
    t = t == nil and "" or tostring(t)
    if t ~= self.text then self.blank = sim.cold end -- drawn too early it stays empty until the text changes
    self.text = t
end
function S:GetText() return self.text end
function S:SetJustifyH(v) self.justify = v end
function S:SetWordWrap(v) self.nowrap = not v end
function S:SetShadowOffset() end
function S:SetSpacing(v) self.spacing = v end
function S:SetIndentedWordWrap(v) self.indent = v and 12 or 0 end
local function open(s) assert(not sim.secret[s.text], "a secret text is measured") end
function S:GetUnboundedStringWidth() open(self) return (py.measure(self.text, self.font, self.size, 0, self.spacing or 0)) end
function S:GetWrappedWidth() return (py.measure(self.text, self.font, self.size, self.w or 0, self.spacing or 0)) end
function S:GetStringWidth() return math.min(self:GetUnboundedStringWidth(), self.w or math.huge) end
function S:GetStringHeight()
    local w = self.fitw or self.w or 0
    open(self)
    local _, h = py.measure(self.text, self.font, self.size, self.nowrap and 0 or w, self.spacing or 0)
    return h
end

local F = setmetatable({}, { __index = R })
local function make(kind, parent, meta)
    local o = setmetatable({ kind = kind, parent = parent, points = {}, shown = true, text = kind ~= "Texture" and "" or nil, regions = {}, children = {}, scripts = {}, scroll = 0, messages = {} },
        { __index = function(_, k)
            local v = meta[k]
            if v == nil and type(k) == "string" and k:match("^[A-Z]") and k ~= "OnEvent" then error("widget " .. kind .. " has no method " .. k, 2) end
            return v
        end })
    return o
end
function F:CreateTexture(_, layer) local t = make("Texture", self, T) t.layer = layer or "ARTWORK" table.insert(self.regions, t) return t end
function F:CreateFontString(_, layer) local t = make("FontString", self, S) t.layer = layer or "ARTWORK" table.insert(self.regions, t) return t end
function F:SetScript(n, f) self.scripts[n] = f end
function F:HookScript(n, f) local old = self.scripts[n] self.scripts[n] = function(...) if old then old(...) end f(...) end end
function F:RegisterEvent(e) sim.events[e] = true self.ev = self.ev or {} self.ev[e] = true end
function F:UnregisterEvent(e) self.ev[e] = nil end
function F:IsEventRegistered(e) return self.ev ~= nil and self.ev[e] == true end
function F:StartSizing(p) assert(POINT[p] and p ~= "CENTER") sim.sizing = p end
function F:GetID() return 1 end
-- As in the game: a child stands one level above its parent, and a level set by hand moves its children too.
function F:GetFrameLevel() return self.level or self.parent and self.parent:GetFrameLevel() + 1 or 0 end
function F:SetFrameLevel(n) self.level = n end
function F:SetParent(p)
    for i, c in ipairs(self.parent and self.parent.children or {}) do if c == self then table.remove(self.parent.children, i) break end end
    self.parent = p
    table.insert(p.children, self)
end
function F:SetFrameStrata(s) self.strata = s end
for _, n in ipairs({ "SetToplevel", "SetClampedToScreen", "SetMovable", "SetResizable", "SetResizeBounds", "EnableMouse", "EnableMouseWheel", "SetHyperlinksEnabled", "SetClipsChildren", "RegisterForClicks", "RegisterForDrag", "StartMoving", "StopMovingOrSizing", "SetOwner", "SetHyperlink" }) do F[n] = function() end end

local E = setmetatable({}, { __index = F })
E.SetFontObject = S.SetFontObject
E.SetFont, E.SetTextColor, E.GetText = S.SetFont, S.SetTextColor, S.GetText
E.GetFont, E.SetShadowOffset, E.SetShadowColor = S.GetFont, S.SetShadowOffset, S.SetShadowColor
function E:SetText(t) self.text = t if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end end
function E:Insert(t) self:SetText(self.text .. t) end
function E:SetFocus() local old = sim.focus sim.focus = self if old and old ~= self and old.scripts.OnEditFocusLost then old.scripts.OnEditFocusLost(old) end end
function E:ClearFocus() if sim.focus == self then sim.focus = nil if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end end end
function E:HasFocus() return sim.focus == self end
function E:SetAutoFocus() end
function E:SetHistoryLines() end
function E:HighlightText() end

local SF = setmetatable({}, { __index = F })
function SF:SetScrollChild(c) c.scrollOf = self self.child = c end
function SF:SetVerticalScroll(v) self.scroll = v end
function SF:GetVerticalScroll() return self.scroll end

local MF = setmetatable({}, { __index = F })
MF.SetFontObject, MF.SetIndentedWordWrap = S.SetFontObject, S.SetIndentedWordWrap
MF.SetFont, MF.SetJustifyH, MF.SetSpacing, MF.GetFont = S.SetFont, S.SetJustifyH, S.SetSpacing, S.GetFont
function MF:Clear() self.messages = {} self.offset = 0 end
function MF:SetShadowOffset() end
function MF:SetShadowColor() end
function MF:SetFading() end
function MF:SetMaxLines() end
function MF:SetScrollOffset(n) self.offset = math.max(0, math.min(n, #self.messages - 1)) end
function MF:GetScrollOffset() return self.offset or 0 end
function MF:ScrollUp() self:SetScrollOffset(self:GetScrollOffset() + 1) end
function MF:ScrollDown() self:SetScrollOffset(self:GetScrollOffset() - 1) end
function MF:ScrollToBottom() self.offset = 0 end
function MF:AtBottom() return self:GetScrollOffset() == 0 end
function MF:GetNumMessages() return #self.messages end
function MF:GetMessageInfo(i) return unpack(self.messages[i]) end
function MF:AddMessage(t, r, g, b) if self:GetScrollOffset() > 0 then self.offset = self.offset + 1 end table.insert(self.messages, { t, r or 1, g or 1, b or 1 }) end

local KINDS = { Frame = F, Button = F, EditBox = E, ScrollFrame = SF, ScrollingMessageFrame = MF }
function CreateFrame(kind, name, parent)
    local f = make(kind, parent, assert(KINDS[kind], kind))
    f.name = name
    if name then _G[name] = f end
    if parent then table.insert(parent.children, f) end
    table.insert(sim.frames, f)
    return f
end

UIParent = CreateFrame("Frame", "UIParent")
UIParent.w, UIParent.h = 1366, 768
GameTooltip = CreateFrame("Frame", "GameTooltip", UIParent)
GameTooltip.SetText = function() end
GameTooltip:Hide()
CHAT_FRAMES = { "ChatFrame1" }
CreateFrame("ScrollingMessageFrame", "ChatFrame1", UIParent)
CreateFrame("EditBox", "ChatFrame1EditBox", UIParent):Hide()
ChatFrame1EditBox.Deactivate = function(self) self:SetAlpha(0.35) end
sim.errors = {}
UIErrorsFrame = { AddMessage = function(_, text) table.insert(sim.errors, text) end }
GetCursorPosition = function() return 500, 400 end
R.GetEffectiveScale = function() return 1 end
ChannelInvite = function(c, n) sim.invited = { c, n } end
CanGuildInvite = function() return true end
C_PartyInfo = { InviteUnit = function(n) sim.invited = n end }
DEFAULT_CHAT_FRAME = ChatFrame1
FriendsFrame = CreateFrame("Frame", "FriendsFrame", UIParent)
FriendsFrame:Hide()
CreateFrame("Frame", "LFGWhoListFrame", UIParent):Hide()
LFGWhoListFrame:RegisterEvent("WHO_LIST_UPDATE")
LFGWhoListFrame:SetScript("OnEvent", function() error("the /who window popped up") end)

-- Lua and client API
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
date = function(f, t) return os.date("!" .. f, t or sim.now) end
time = function() return sim.now end
GetTime = function() return sim.uptime end
hooksecurefunc = function(t, k, f) local old = t[k] rawset(t, k, function(...) local r = { old(...) } f(...) return unpack(r) end) end
debugstack = function() return "" end
GameFontNormal = { font = "Fonts\\FRIZQT__.TTF", size = 12 }
print = function(...) DEFAULT_CHAT_FRAME:AddMessage(table.concat({ ... }, " ")) end
SlashCmdList = {}
ChatTypeInfo = { SAY = { id = 1 }, GUILD = { id = 2 }, SYSTEM = { id = 3 }, CHANNEL2 = { id = 4 }, LOOT = { id = 5, r = 0, g = 0.67, b = 0 },
    COMBAT_XP_GAIN = { id = 6, r = 0.44, g = 0.44, b = 1 }, SKILL = { id = 7, r = 0.33, g = 0.33, b = 1 },
    MONEY = { id = 9, r = 1, g = 1, b = 0 }, CURRENCY = { id = 10, r = 0, g = 0.67, b = 0 }, COMBAT_FACTION_CHANGE = { id = 11, r = 0.5, g = 0.5, b = 1 },
    COMBAT_HONOR_GAIN = { id = 8, r = 0.88, g = 0.79, b = 0.04 } }
SOUNDKIT = { TELL_MESSAGE = 1 }
PlaySound = function() sim.rings = (sim.rings or 0) + 1 end
IsModifiedClick = function() return false end
IsSecureCmd = function(c) return c == "/CAST" end
hash_SlashCmdList = { ["/RELOAD"] = function() sim.reloaded = true end }
hash_EmoteTokenList = { ["/DANCE"] = "DANCE" }
LE_PARTY_CATEGORY_INSTANCE = 2
WHO_TAG_EXACT = "x-"
C_NameUtil = { ReplaceSurnameSeparatorWithLinkSeparator = function(n) return (n:gsub(" ", "-")) end }
Enum = { ClubStreamType = { General = 0, Guild = 1, Officer = 2 }, CompressionMethod = { Zlib = 1 }, PermanentChatChannelType = { None = 0, Zone = 1, Communities = 2, Custom = 3 } }
C_EncodingUtil = { DecodeBase64 = function(s) return py.b64(s) end, DecompressString = function(s)
    local bytes, out = py.unzip(s), {}
    for i = 1, #bytes do out[i] = string.char(bytes[i]) end
    return table.concat(out)
end }
-- Packed history: real deflate and base64, and plain Lua source in place of CBOR.
do
    local U, unzip = C_EncodingUtil, C_EncodingUtil.DecompressString
    local function dump(v)
        if type(v) ~= "table" then return type(v) == "string" and ("%q"):format(v) or type(v) == "number" and ("%.17g"):format(v) or tostring(v) end
        local out = {}
        for k, x in pairs(v) do assert(type(x) ~= "function") out[#out + 1] = "[" .. dump(k) .. "]=" .. dump(x) end
        return "{" .. table.concat(out, ",") .. "}"
    end
    U.SerializeCBOR = function(v) return dump(v) end
    U.DeserializeCBOR = function(s) return assert(loadstring("return " .. s:sub(6)))() end
    U.CompressString = function(s) return "cbor:" .. s end
    U.EncodeBase64 = function(s) sim.packs = (sim.packs or 0) + 1 return py.pack(s) end
    U.DecompressString = function(s, method) if method == Enum.CompressionMethod.Zlib then return unzip(s) end return py.unpack(s) end
end
-- The guild's messages on the server. sim.club = { { author, text, time }, ... }; "have" of the last are downloaded.
GetServerTime = function() return sim.now + (sim.skew or 0) end
C_Club = {
    GetGuildClubId = function() return sim.club and "7" end,
    GetStreams = function() return { { streamId = "1", streamType = 0 }, { streamId = "2", streamType = 1 } } end,
    IsSubscribedToStream = function() return sim.club.focus or false end,
    FocusStream = function(_, s) assert(s == "2") sim.club.focus = true return true end,
    GetMessageRanges = function()
        local n, have = #sim.club, sim.club.have or 0
        if have == 0 then return {} end
        return { { oldestMessageId = sim.clubId(n - have + 1), newestMessageId = sim.clubId(n) } }
    end,
    IsBeginningOfStream = function(_, _, id) return id.position == 1 end,
    RequestMoreMessagesBefore = function(_, _, id, count) sim.club.asked = (sim.club.asked or 0) + 1 sim.club.want = math.min(#sim.club, (sim.club.have or 0) + count) return false end,
    GetMessagesBefore = function(_, _, id, count)
        local out = {}
        for i = math.max(1, id.position - count + 1, #sim.club - sim.club.have + 1), id.position do
            local m = sim.club[i]
            out[#out + 1] = { messageId = sim.clubId(i), content = "|Kq" .. i .. "|k", destroyed = m.destroyed or false, author = { name = m[1], isSelf = m[1] == ns_me(), guid = m[4], level = m[5] } }
        end
        return out
    end,
}
function ns_me() return Balachka and Balachka.me end
-- What the game draws in place of the mark.
function sim.shown(x) return (x:gsub("|Kq(%d+)|k", function(i) return sim.club[tonumber(i)][2] end)) end
function sim.clubId(i) return { epoch = (sim.club[i][3] + (sim.skew or 0)) * 1e6 + 5, position = i } end
function sim.clubAnswer() sim.club.have, sim.club.want = sim.club.want, nil sim.fire("CLUB_MESSAGE_HISTORY_RECEIVED", C_Club.GetGuildClubId(), "2") sim.frame() end
C_UI = { Reload = function() end }
C_Timer = { NewTicker = function(_, f) table.insert(sim.timers, f) end, After = function(d, f) if d == 0 then f() else sim.later = f table.insert(sim.queue, f) end end }
sim.queue = {}
function sim.wait() local q = sim.queue sim.queue = {} for _, f in ipairs(q) do f() end sim.frame() end -- everything put off, in order
Ambiguate = function(n) return n end
local SECRET = {}
sim.secret = SECRET
issecretvalue = function(v) return SECRET[v] == true end
sim.me = { name = "Славко Гай", class = "PALADIN", level = 34, guid = "Player-me" }
sim.players = {}
GetUnitName = function(u) return u == "player" and sim.me.name or sim.target and sim.target.name end
UnitClass = function(u) return "", u == "player" and sim.me.class or sim.target.class end
UnitLevel = function(u) return u == "player" and sim.me.level or sim.target.level end
UnitExists = function(u) return u == "target" and sim.target ~= nil end
UnitIsPlayer = function() return true end
UnitGUID = function() return sim.me.guid end
GetPlayerInfoByGUID = function(g) return "", g == sim.me.guid and sim.me.class or sim.players[g], "", "", 1, "", "", sim.levels and sim.levels[g] end
IsInInstance = function() return sim.instance end
InCombatLockdown = function() return sim.combat end
IsInGuild = function() return true end
IsInRaid = function() return false end
IsInGroup = function() return false end
GetNumGroupMembers = function() return 0 end
IsShiftKeyDown = function() return false end
IsControlKeyDown = function() return true end
sim.guild = {}
GetNumGuildMembers = function() return #sim.guild end
GetGuildRosterInfo = function(i) local g = sim.guild[i] return g[1], "", 1, g[2], "", "", "", "", true, 0, g[3] end
C_GuildInfo = { GuildRoster = function() end }
C_FriendList = {
    ShowFriends = function() end, GetNumFriends = function() return sim.friend and 1 or 0 end, GetFriendInfoByIndex = function() return { name = sim.friend, level = 0 } end,
    GetFriendInfo = function(n) return sim.friend == n and { name = n } or nil end,
    IsIgnored = function() return false end, AddFriend = function(n) sim.befriended = n end, AddIgnore = function() end,
    SetWhoToUi = function() end, SendWho = function(q) sim.whoq = q end,
    GetNumWhoResults = function() return 1 end, GetWhoInfo = function() return sim.who end,
}
C_BattleNet = {
    GetAccountInfoByID = function() return { battleTag = "Koval#2147" } end,
    GetFriendAccountInfo = function() return { battleTag = "Koval#2147", bnetAccountID = 7, gameAccountInfo = { characterName = "Коваль Мідний" } } end,
    SendWhisper = function(id, t) table.insert(sim.sent, { t, "BN", id }) end,
}
BNGetNumFriends = function() return 1 end
sim.channels = { { 1, "General - Elwynn Forest", false }, { 2, "Trade - City", true } }
GetChannelList = function() local o = {} for _, c in ipairs(sim.channels) do for i = 1, 3 do o[#o + 1] = c[i] end end return unpack(o) end
EnumerateServerChannels = function() return "General", "Trade", "LookingForGroup" end
JoinPermanentChannel = function(n, pw) sim.join = { n, pw } if n ~= "locked" then table.insert(sim.channels, { #sim.channels + 1, n, false }) end end
LeaveChannelByName = function(n) for i, c in ipairs(sim.channels) do if c[2] == n then table.remove(sim.channels, i) return end end error("not in " .. n) end
GetChannelName = function(c) if c == 2 or c == "Trade - City" then return 2, "Trade - City" end return 0 end
sim.lines = {} -- number -> { text, open }: lines hidden by the game's filter of bad language
C_ChatInfo = {
    GetChannelInfoFromIdentifier = function(n)
        for _, c in ipairs(sim.channels) do if c[2] == n then
            local zone = n:find(" - ", 1, true) or n == "Bazaar"
            return { name = n, zoneChannelID = zone and 2 or 0, channelType = zone and 1 or 3 }
        end end
    end,
    RegisterAddonMessagePrefix = function() end,
    InChatMessagingLockdown = function() return sim.locked end,
    SendChatMessage = function(t, kind, _, target) assert(not sim.locked, "blocked") assert(#t <= 255) assert(select(2, t:gsub("|H", "")) * 2 == select(2, t:gsub("|h", "")), "broken link") table.insert(sim.sent, { t, kind, target }) end,
    PerformEmote = function(t) sim.emote = t end,
    IsValidChatLine = function(n) return sim.lines[n] ~= nil end,
    UncensorChatLine = function(n) sim.lines[n].open = true end,
    GetChatLineText = function(n) return sim.lines[n].open and sim.lines[n].text or "hidden" end,
    SendAddonMessage = function(p, t, route, target)
        assert(#p <= 16 and #t <= 255, "addon message too long")
        if sim.throttle then return 3 end
        table.insert(sim.addon, { t, route, target })
        return 0
    end,
}
ChatFrameUtil = { OpenChat = function() error("taints the game's field") end, InsertLink = function() return false end, GetActiveWindow = function() return sim.gamebox end }
ChatEdit_InsertLink, ChatEdit_GetActiveWindow = ChatFrameUtil.InsertLink, ChatFrameUtil.GetActiveWindow -- as in Blizzard_DeprecatedChatInfo
sim.watched = {}
C_QuestLog = {
    GetQuestWatchType = function(q) return sim.watched[q] and 0 or nil end,
    AddQuestWatch = function(q) sim.watched[q] = true return true end,
    RemoveQuestWatch = function(q) sim.watched[q] = nil return true end,
}
StackSplitFrame = CreateFrame("Frame", "StackSplitFrame", UIParent)
StackSplitFrame:Hide()
SetItemRef = function(l) sim.itemref = l end
GetBindingKey = function(a) return ({ OPENCHAT = "ENTER", REPLY = "R" })[a] end
SetOverrideBindingClick = function(_, _, k, b) assert(not sim.combat, "blocked in combat") sim.bindings[k] = b end
ClearOverrideBindings = function() assert(not sim.combat, "blocked in combat") sim.bindings = {} end

function sim.fire(event, ...)
    for i = 1, #sim.frames do
        local f = sim.frames[i]
        if f.ev and f.ev[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end
local function sizes()
    for i = 1, #sim.frames do
        local f = sim.frames[i]
        if f.scripts.OnSizeChanged and next(f.points) then
            local w, h = f:GetWidth(), f:GetHeight()
            if f.lastw ~= w or f.lasth ~= h then f.lastw, f.lasth = w, h f.scripts.OnSizeChanged(f, w, h) end
        end
    end
end
function sim.frame()
    sizes()
    for i = 1, #sim.frames do local f = sim.frames[i] if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 0.02) end end
end
function sim.tick(n) for _ = 1, n or 1 do sim.uptime = sim.uptime + 1 for _, f in ipairs(sim.timers) do f() end end sim.frame() end
function sim.chat(event, text, name, guid, base, bn)
    sim.fire("CHAT_MSG_" .. event, text, name, "", base or "", "", "", 0, 0, base or "", 0, 0, guid, bn)
    sim.frame()
end

-- Draw list for the picture, back to front.
local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4 }
local STRATA = { LOW = 1, MEDIUM = 2, HIGH = 3, DIALOG = 4, FULLSCREEN = 5, FULLSCREEN_DIALOG = 6 }
function sim.draw(emit)
    sizes()
    local list, n = {}, 0
    local function visit(f, strata, depth, alpha, clip)
        if not f.shown then return end
        depth = f.level or depth
        strata = f.strata and STRATA[f.strata] or strata
        alpha = alpha * (f.alpha or 1)
        if f.scrollOf then clip = f.scrollOf end
        n = n + 1
        table.insert(list, { strata, depth, n, f, alpha, clip })
        for _, c in ipairs(f.children) do visit(c, strata, depth + 1, alpha, clip) end
    end
    visit(UIParent, 2, 0, 1)
    table.sort(list, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end if a[2] ~= b[2] then return a[2] < b[2] end return a[3] < b[3] end)
    for _, it in ipairs(list) do
        local f, clip = it[4], it[6]
        local cl, cb, cw, ch
        if clip then cl, cb, cw, ch = sim.rect(clip) end
        local rs = {}
        for i, r in ipairs(f.regions) do if r.shown then rs[#rs + 1] = { LAYER[r.layer], i, r } end end
        table.sort(rs, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
        for _, q in ipairs(rs) do
            local r = q[3]
            local l, b, w, h = sim.rect(r)
            emit(r, l, b, w, h, it[5] * (r.alpha or 1), cl, cb, cw, ch)
        end
        if (f.kind == "EditBox" and f.text ~= "") or f.kind == "ScrollingMessageFrame" and #f.messages > 0 then
            local l, b, w, h = sim.rect(f)
            emit(f, l, b, w, h, it[5], cl, cb, cw, ch)
        end
    end
end
