-- Game events in, Blizzard chat out of sight, keys and slash command.
local ADDON, ns = ...

local W, L = ns.W, ns.L
local EVENTS = {
    CHAT_MSG_SAY = "say", CHAT_MSG_YELL = "say", CHAT_MSG_EMOTE = "say", CHAT_MSG_TEXT_EMOTE = "say",
    CHAT_MSG_PARTY = "party", CHAT_MSG_PARTY_LEADER = "party",
    CHAT_MSG_RAID = "raid", CHAT_MSG_RAID_LEADER = "raid", CHAT_MSG_RAID_WARNING = "raid",
    CHAT_MSG_INSTANCE_CHAT = "instance", CHAT_MSG_INSTANCE_CHAT_LEADER = "instance",
    CHAT_MSG_GUILD = "guild", CHAT_MSG_OFFICER = "officer",
    CHAT_MSG_CHANNEL = "channel",
    CHAT_MSG_WHISPER = "dm", CHAT_MSG_WHISPER_INFORM = "dm",
    CHAT_MSG_BN_WHISPER = "bn", CHAT_MSG_BN_WHISPER_INFORM = "bn",
}
local SECRET_LABEL = { say = "Nearby", party = "Party", raid = "Raid", instance = "Instance", guild = "Guild", officer = "Officers", channel = "Channel", dm = "Whisper", bn = "Battle.net" }

function ns.SecretColor(kind)
    return (kind == "dm" or kind == "bn") and ns.color.accent or ns.ChannelColor({ kind = kind, title = kind })
end

local function BattleTag(id)
    local info = C_BattleNet.GetAccountInfoByID(id)
    return info and info.battleTag
end

local function OnChat(event, text, sender, _, channelName, _, flags, _, index, baseName, _, _, guid, bnID)
    local kind = EVENTS[event]
    local inform = event:find("_INFORM$") ~= nil
    if ns.Secret(text) or ns.Secret(sender) then
        local key = kind == "bn" and "dm" or kind
        if kind == "channel" then
            local base = not ns.Secret(baseName) and baseName ~= "" and baseName or not ns.Secret(channelName) and channelName
            base = base and ns.ChannelBase(base)
            if base and ns.db.hidden[base] then return end
            key = "channel:" .. (base or "")
        elseif not ns.Get(key, "show") then
            return
        end
        local color = (kind == "dm" or kind == "bn") and ns.color.accent or ns.color.text
        local label = "[" .. L[SECRET_LABEL[kind]] .. "]" .. (inform and " " .. L["You"] .. " »" or "")
        ns.AddSecret(label, sender, text, color)
        ns.FeedSecret(key, "%s %s: %s", ns.Tint(label, ns.SecretColor(kind)), sender, text)
        return
    end
    local name = ns.Key(sender)
    local out = inform or (guid ~= nil and guid == UnitGUID("player"))
    if kind == "bn" then
        local tag = BattleTag(bnID)
        if not tag then return end
        local c = ns.Conv("bn", tag, tag)
        c.title = tag:match("^[^#]+")
        if not out then ns.db.opts.lastWhisper = c.id end
        ns.Notify(c, ns.Add(c, { a = not out and c.title or ns.me, out = out or nil, x = text }))
        return
    end
    if not name then return end
    if guid and guid ~= "" and not (inform and guid == UnitGUID("player")) then
        local _, class, _, _, _, _, _, level = GetPlayerInfoByGUID(guid)
        if not ns.Secret(class) and not ns.Secret(level) then ns.Learn(name, class, level) end
    end
    local c
    if kind == "dm" then
        c = ns.Conv("dm", name, sender)
        if not out then
            ns.db.opts.lastWhisper = c.id
            if flags ~= "GM" and flags ~= "DEV" then ns.Hello(c) end
        end
    elseif kind == "channel" then
        c = ns.Conv("channel", ns.ChannelBase(baseName ~= "" and baseName or channelName), baseName ~= "" and baseName or channelName)
        c.index = index
    else
        c = ns.Conv(kind)
    end
    if event == "CHAT_MSG_EMOTE" then text = name .. " " .. text end
    local ping = not out and ns.PingKind(c, text) or nil
    if not out and ns.IsSpam(c, name, text) then return ns.Catch(c, { a = name, addr = sender, x = text }) end
    local m = ns.Add(c, {
        ping = ping,
        a = out and ns.me or name, addr = not out and sender or nil, out = out or nil, x = text,
        yell = event == "CHAT_MSG_YELL" or nil,
        sys = (event == "CHAT_MSG_EMOTE" or event == "CHAT_MSG_TEXT_EMOTE") or nil,
    })
    ns.Notify(c, m)
end

-- Levels: the game may know the sender's by GUID (OnChat); the rest come from guild, friends, group,
-- target, /who and other Balachka users.
local function LearnUnit(unit)
    if not UnitExists(unit) or not UnitIsPlayer(unit) then return end
    local name, level = GetUnitName(unit, true), UnitLevel(unit)
    if ns.Secret(name) or ns.Secret(level) then return end
    local _, class = UnitClass(unit)
    if ns.Secret(class) then return end
    ns.Learn(ns.Key(name), class, level)
end

local function LearnGuild()
    ns.guild = {}
    for i = 1, (GetNumGuildMembers()) do
        local name, _, _, level, _, _, _, _, _, _, class = GetGuildRosterInfo(i)
        if name and not ns.Secret(name) then
            local key = ns.Key(name)
            ns.guild[key] = true
            ns.Learn(key, class, level)
        end
    end
    ns.Changed()
end

local function LearnFriends()
    ns.friends = {}
    for i = 1, C_FriendList.GetNumFriends() do
        local f = C_FriendList.GetFriendInfoByIndex(i)
        if f and f.name and not ns.Secret(f.name) then
            ns.friends[ns.Key(f.name)] = true
            ns.Learn(ns.Key(f.name), nil, f.level)
        end
    end
    for i = 1, (BNGetNumFriends()) do -- the characters Battle.net friends are on now
        local info = C_BattleNet.GetFriendAccountInfo(i)
        local name = info and info.gameAccountInfo and info.gameAccountInfo.characterName
        if name and not ns.Secret(name) and name ~= "" then ns.friends[ns.Key(name)] = true end
    end
    ns.Changed()
end

-- The game's own /who windows would pop up with our answer: they do not hear it while we ask.
local muted = {}
local function EndWho()
    ns.asking = nil
    for frame in pairs(muted) do frame:RegisterEvent("WHO_LIST_UPDATE") end
    muted = {}
    if not (LFGWhoListFrame and LFGWhoListFrame:IsVisible()) then C_FriendList.SetWhoToUi(false) end
end

function ns.AskLevel(c)
    if ns.asking then return end
    ns.asking = c.title
    for _, name in ipairs({ "LFGWhoListFrame", "FriendsFrame" }) do
        local frame = _G[name]
        if frame and frame:IsEventRegistered("WHO_LIST_UPDATE") and not frame:IsVisible() then
            frame:UnregisterEvent("WHO_LIST_UPDATE")
            muted[frame] = true
        end
    end
    C_FriendList.SetWhoToUi(true) -- the answer comes as an event, not as chat lines
    local query = 'n-"' .. c.title .. '"'
    if WHO_TAG_EXACT and C_NameUtil and C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator then
        query = WHO_TAG_EXACT .. C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator(c.addr or c.title)
    end
    C_FriendList.SendWho(query)
    C_Timer.After(5, function() if ns.asking == c.title then EndWho() end end)
end

local function OnWho()
    if not ns.asking then return end
    for i = 1, (C_FriendList.GetNumWhoResults()) do
        local w = C_FriendList.GetWhoInfo(i)
        if w then ns.Learn(ns.Key(w.fullName), w.filename, w.level) end
    end
    EndWho()
    ns.Changed()
end

-- Blizzard chat ---------------------------------------------------------------------------

local attic = CreateFrame("Frame")
attic:Hide()

local function HideBlizzard()
    for _, name in ipairs(CHAT_FRAMES) do
        local f = _G[name]
        if f then f:SetParent(attic) end
        if _G[name .. "Tab"] then _G[name .. "Tab"]:SetParent(attic) end
    end
    for _, name in ipairs({ "GeneralDockManager", "ChatFrameMenuButton", "ChatFrameChannelButton", "QuickJoinToastButton" }) do
        if _G[name] then _G[name]:SetParent(attic) end
    end
    -- Its input stays: "/" opens it, so /cast, /target and macros keep working untainted.
    local e = ChatFrame1EditBox
    e:ClearAllPoints()
    e:SetPoint("TOPLEFT", W.frame, "BOTTOMLEFT", 0, -2)
    e:SetPoint("TOPRIGHT", W.frame, "BOTTOMRIGHT", 0, -2)
    e:SetClampedToScreen(true)
    -- In the game's "im" chat style it stays half visible when idle, an empty bar under our window.
    -- The game itself makes it opaque again when it is opened.
    e:EnableMouse(false)
    e:SetAlpha(0)
    hooksecurefunc(e, "Deactivate", function(self) self:SetAlpha(0) end)
    -- With a text in it the game leaves it open when another field takes the focus. It is only made invisible:
    -- closing it from here would taint it for /cast and the like. The next "/" shows it again.
    e:HookScript("OnEditFocusLost", function(self)
        -- Another addon may give the focus back at once: nobody should type into an unseen field.
        C_Timer.After(0, function() if not self:HasFocus() then self:SetAlpha(0) end end)
    end)
end

-- Everything else the game's main chat frame prints (system, loot, notices, AFK replies, addons'
-- print()) is taken from it ready-made. The kinds we draw ourselves are told apart by their id.
-- Experience, skills and loot may be set to another tab (experience is in "Combat Log" by default),
-- which nobody sees now: those the main frame does not print are taken from their events.
local GAINS = { COMBAT_XP_GAIN = "xp", COMBAT_HONOR_GAIN = "honor", COMBAT_FACTION_CHANGE = "rep", SKILL = "skill", LOOT = "loot", MONEY = "money", CURRENCY = "money" }

local function CatchPrints()
    local ours, kinds = {}, {}
    for name, kind in pairs(GAINS) do
        local info = ChatTypeInfo[name]
        if info and info.id then kinds[info.id] = kind end
    end
    for event in pairs(EVENTS) do
        local info = ChatTypeInfo[event:sub(10)]
        if info and info.id then ours[info.id] = true end
    end
    for i = 1, 20 do
        local info = ChatTypeInfo["CHANNEL" .. i]
        if info and info.id then ours[info.id] = true end
    end
    local function Line(_, text, r, g, b, id)
        if type(text) ~= "string" then return end
        if id and not ns.Secret(id) and ours[id] then return end
        local kind = id and not ns.Secret(id) and kinds[id] or "other"
        if ns.Locked() and ns.Wanted(kind) then ns.AddLine(text, r, g, b) end
        if ns.Secret(text) then return ns.FeedLine(text, r, g, b) end
        -- Loot, experience and the like keep their game colour, softened; plain system lines stay quiet.
        local color
        if id and not ns.Secret(id) and id ~= ChatTypeInfo.SYSTEM.id and type(r) == "number" and not ns.Secret(r) then
            local t = ns.color.text
            color = { r * 0.45 + t[1] * 0.55, g * 0.45 + t[2] * 0.55, b * 0.45 + t[3] * 0.55 }
        end
        ns.PrintLine(kind, text, color)
    end
    hooksecurefunc(DEFAULT_CHAT_FRAME, "AddMessage", Line)
    local gains = CreateFrame("Frame")
    for name in pairs(GAINS) do gains:RegisterEvent("CHAT_MSG_" .. name) end
    gains:SetScript("OnEvent", function(_, event, text)
        if DEFAULT_CHAT_FRAME:IsEventRegistered(event) then return end
        local info = ChatTypeInfo[event:sub(10)]
        Line(nil, text, info.r, info.g, info.b, info.id)
    end)
end

-- Links from a shift click: into our field while it is open for typing.
local function InsertLink(link)
    if not (W.input and W.input:HasFocus() and type(link) == "string") then return false end
    W.input:Insert(link)
    -- The game does not know that the link was taken and goes on with the click's other meaning:
    -- it changes the tracking of the quest or opens the window that splits a stack. Taken back at once.
    local quest = tonumber(link:match("|Hquest:(%d+)"))
    local watched = quest and C_QuestLog.GetQuestWatchType(quest) ~= nil
    local splitting = StackSplitFrame and StackSplitFrame:IsShown()
    C_Timer.After(0, function()
        if quest and (C_QuestLog.GetQuestWatchType(quest) ~= nil) ~= watched then
            if watched then C_QuestLog.AddQuestWatch(quest) else C_QuestLog.RemoveQuestWatch(quest) end
        end
        if StackSplitFrame and StackSplitFrame:IsShown() and not splitting then StackSplitFrame:Hide() end
    end)
    return true
end

-- The old names of these functions are used by addons only (Questie among them), so they may be replaced.
-- ChatFrameUtil itself is only hooked: replacing it would taint the game's own field, needed in instances.
local insert, active = ChatEdit_InsertLink, ChatEdit_GetActiveWindow
if insert then ChatEdit_InsertLink = function(...) return InsertLink((...)) or insert(...) end end
if active then ChatEdit_GetActiveWindow = function() return W.input and W.input:HasFocus() and W.input or active() end end

-- Keys: Enter and R open our field, in instances too. Only the chat lockdown (a boss fight, a battleground) leaves
-- writing to the game's own field. It mostly begins in combat, when keys cannot be given back to the game:
-- then our field stays closed, or the "/" meant for the game's one would be typed into it.
local function Refused()
    if not ns.Locked() then return false end
    UIErrorsFrame:AddMessage(L["Right now only the game's own field can write: press / and type, for example, /p hello"], 1, 0.82, 0)
    return true
end
local opener = CreateFrame("Button", "BalachkaOpen", UIParent)
opener:SetScript("OnClick", function()
    if Refused() then return end
    if not W.frame:IsShown() then ns.Toggle(true) end
    ns.CloseSettings()
    ns.Focus()
end)
local replier = CreateFrame("Button", "BalachkaReply", UIParent)
replier:SetScript("OnClick", function()
    if Refused() then return end
    local c = ns.db.convs[ns.db.opts.lastWhisper or ""]
    if not c then return end
    if not W.frame:IsShown() then ns.Toggle(true) end
    ns.Select(c.id)
    ns.Focus()
end)

local function UpdateMode()
    if not W.frame then return end
    ns.ShowSecret(ns.Locked())
    if ns.Locked() then ns.OpenHole() else ns.CatchUp() end
    ns.Changed()
    if InCombatLockdown() then
        ns.modePending = true
        return
    end
    ns.modePending = nil
    ClearOverrideBindings(opener)
    if ns.Locked() or ns.db.opts.off then return end
    for action, button in pairs({ OPENCHAT = "BalachkaOpen", REPLY = "BalachkaReply" }) do
        for _, key in ipairs({ GetBindingKey(action) }) do
            SetOverrideBindingClick(opener, false, key, button)
        end
    end
end
ns.UpdateMode = UpdateMode

SLASH_BALACHKA1 = "/bal"
SLASH_BALACHKA2 = "/balachka"
SlashCmdList.BALACHKA = function(arg)
    arg = strtrim(arg or "")
    if arg == "off" or arg == "on" then
        ns.db.opts.off = arg == "off" or nil
        C_UI.Reload()
    elseif ns.db.opts.off then
        print(L["Balachka is off. /bal on brings it back"])
    elseif arg == "settings" then
        ns.Toggle(true)
        ns.OpenSettings()
    elseif arg == "reset" then
        local o = ns.db.opts
        o.x, o.y, o.w, o.h, o.compact = nil, nil, nil, nil, nil
        C_UI.Reload()
    else
        ns.Toggle()
    end
end

-- An error while the window is made leaves the game's own chat in place, with the reason written there:
-- by default the game shows no errors of addons.
function ns.Start(build)
    local ok, err = xpcall(build, function(e) return tostring(e) .. "\n" .. debugstack(2, 4, 0) end)
    if ok then return true end
    if W.frame then W.frame:Hide() end
    print(L["Balachka could not start, so the game's chat stays. Try /reload; the error:"])
    print(err)
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        self:UnregisterEvent("ADDON_LOADED")
        ns.InitDB()
        ns.began = time()
        self:RegisterEvent("PLAYER_LOGIN")
    elseif event == "PLAYER_LOGIN" then
        self:RegisterEvent("PLAYER_ENTERING_WORLD") -- also while off: the time of the login is needed later
        if ns.db.opts.off then return end
        ns.me = ns.Key(GetUnitName("player", true))
        if not ns.Start(ns.Build) then return end
        ns.running = true
        for _, s in ipairs({ 1, 3, 6, 15 }) do C_Timer.After(s, ns.Redraw) end -- by then the fonts are loaded
        HideBlizzard()
        CatchPrints()
        ns.StartNet()
        hooksecurefunc(ChatFrameUtil, "InsertLink", InsertLink)
        for e in pairs(EVENTS) do self:RegisterEvent(e) end
        for _, e in ipairs({ "CHAT_MSG_ADDON", "ADDON_RESTRICTION_STATE_CHANGED", "PLAYER_REGEN_ENABLED",
            "GUILD_ROSTER_UPDATE", "FRIENDLIST_UPDATE", "GROUP_ROSTER_UPDATE", "PLAYER_TARGET_CHANGED",
            "UPDATE_MOUSEOVER_UNIT", "WHO_LIST_UPDATE", "CHANNEL_UI_UPDATE", "PLAYER_GUILD_UPDATE",
            "BN_FRIEND_INFO_CHANGED", "TRADE_SKILL_SHOW", "PLAYER_LOGOUT",
            "CLUB_MESSAGE_HISTORY_RECEIVED", "CLUB_STREAM_SUBSCRIBED", "INITIAL_CLUBS_LOADED" }) do self:RegisterEvent(e) end
        if IsInGuild() then C_GuildInfo.GuildRoster() end
        C_FriendList.ShowFriends()
        UpdateMode()
        ns.SyncChannels()
    elseif EVENTS[event] then
        OnChat(event, ...)
    elseif event == "CHAT_MSG_ADDON" then
        ns.OnAddonMessage(...)
    elseif event == "PLAYER_ENTERING_WORLD" then
        if ... then -- a login, not a reload or a loading screen
            ns.db.opts.login = time()
            ns.StartSession(ns.began)
        end
        ns.ClearGroups()
        if not ns.running then return end
        UpdateMode()
        ns.SyncChannels()
        ns.GroupChanged()
    elseif event == "CHANNEL_UI_UPDATE" or event == "PLAYER_GUILD_UPDATE" then
        ns.SyncChannels()
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
        C_Timer.After(0, UpdateMode) -- it fires just before the state flips
    elseif event == "PLAYER_REGEN_ENABLED" then
        if ns.modePending then UpdateMode() end
    elseif event == "GUILD_ROSTER_UPDATE" then
        LearnGuild()
    elseif event == "FRIENDLIST_UPDATE" or event == "BN_FRIEND_INFO_CHANGED" then
        LearnFriends()
    elseif event == "PLAYER_LOGOUT" then -- also before a reload
        ns.OpenHole()
        ns.LeaveServerMessages()
    elseif event == "CLUB_MESSAGE_HISTORY_RECEIVED" then
        ns.MissedCame(...)
    elseif event == "CLUB_STREAM_SUBSCRIBED" or event == "INITIAL_CLUBS_LOADED" then
        ns.LookForMissed()
    elseif event == "TRADE_SKILL_SHOW" then
        ns.RecipesOpened()
    elseif event == "GROUP_ROSTER_UPDATE" then
        local unit = IsInRaid() and "raid" or "party"
        for i = 1, GetNumGroupMembers() do LearnUnit(unit .. i) end
        ns.SyncChannels()
        ns.GroupChanged()
    elseif event == "PLAYER_TARGET_CHANGED" then
        LearnUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        LearnUnit("mouseover")
    elseif event == "WHO_LIST_UPDATE" then
        OnWho()
    end
end)
