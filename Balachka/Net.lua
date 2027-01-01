-- Sending: ordinary chat, and the hidden addon messages Balachka users exchange
-- (hello with class and level, edits, quotes of replies, reactions, pictures).
local _, ns = ...
local L = ns.L

local PREFIX = "Balachka"
local CHUNK = 220
local MAX_CHUNKS = 40
local MAX_SIDE = 80
local queue, tokens = {}, 8
local VERSION = "3" -- what our messages can do: 3 knows reactions; versions before it do not tell
ns.peers = {} -- name -> true: has the addon, seen this session
ns.version = {} -- name -> number

local function Print(text, color)
    ns.Add(ns.Conv("system"), { x = text, sys = true, out = true, c = color })
end
ns.Print = Print

function ns.Locked()
    return C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() or false
end

-- Under the lockdown our field does not open, or the "/" meant for the game's one would be typed into it.
-- One that is being typed in already is left alone: the next letters would press the keys of abilities.
function ns.Refused()
    if not ns.Locked() then return false end
    UIErrorsFrame:AddMessage(L["Right now only the game's own field can write: press / and type, for example, /p hello"], 1, 0.82, 0)
    return true
end

local function ChannelIndex(c)
    local id = GetChannelName(c.addr or c.title)
    if id and id > 0 then return id end
    -- The number the channel had when it last spoke, if it is still the same channel.
    local at, name = GetChannelName(c.index or 0)
    if at and at > 0 and type(name) == "string" and name:sub(1, #c.title) == c.title then return at end
end

local CHAT_TYPE = { say = "SAY", party = "PARTY", raid = "RAID", instance = "INSTANCE_CHAT", guild = "GUILD", officer = "OFFICER" }

local function BNetID(tag)
    for i = 1, (BNGetNumFriends()) do
        local info = C_BattleNet.GetFriendAccountInfo(i)
        if info and info.battleTag == tag then return info.bnetAccountID end
    end
end

-- Must run from a key press or a click: the game demands it for say, yell and channels.
-- Only for the group chats: they stay in the lists without the group.
function ns.CanWrite(c)
    if c.kind == "party" then return IsInGroup(LE_PARTY_CATEGORY_HOME) end
    if c.kind == "raid" then return IsInRaid(LE_PARTY_CATEGORY_HOME) end
    return c.kind ~= "instance" or IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
end

function ns.SendText(c, text)
    if ns.Locked() then return false, L["Right now only the game's own field can write: press Esc, then /, and type, for example, /p hello"] end
    if c.kind == "system" then return false, L["You cannot write here"] end
    if not ns.CanWrite(c) then return false, L["You are not in this group"] end
    local target
    if c.kind == "bn" then
        target = BNetID(c.addr)
        if not target then return false, L["This friend is offline"] end
    elseif c.kind == "channel" then
        target = ChannelIndex(c)
        if not target then return false, L["You are not in this channel"] end
    end
    for _, part in ipairs(ns.Split(text)) do
        if c.kind == "bn" then
            C_BattleNet.SendWhisper(target, part)
        elseif c.kind == "dm" then
            C_ChatInfo.SendChatMessage(part, "WHISPER", nil, c.addr)
        elseif c.kind == "channel" then
            C_ChatInfo.SendChatMessage(part, "CHANNEL", nil, target)
        else
            C_ChatInfo.SendChatMessage(part, CHAT_TYPE[c.kind])
        end
    end
    return true
end

-- Addon messages --------------------------------------------------------------------------

local ADDON_ROUTE = { dm = "WHISPER", party = "PARTY", raid = "RAID", guild = "GUILD", officer = "OFFICER" }
function ns.CanAddon(c) return ADDON_ROUTE[c.kind] ~= nil end

local function Pump()
    tokens = math.min(8, tokens + 1)
    while queue[1] and tokens > 0 do
        local q = queue[1]
        if q.job and q.job.failed then
            table.remove(queue, 1)
        else
            local result = C_ChatInfo.SendAddonMessage(PREFIX, q.text, q.route, q.target)
            tokens = tokens - 1
            if result == 3 or result == 8 then -- throttled: keep it and try again next second
                tokens = 0
                return
            end
            table.remove(queue, 1)
            if q.job then
                if result ~= 0 and result ~= true and result ~= nil then
                    q.job.failed = true
                    q.job.done(false)
                elseif q.last then
                    q.job.done(true)
                end
            end
        end
    end
end

function ns.StartNet()
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    C_Timer.NewTicker(1, Pump)
end

local serial = 0
local function Post(c, kind, body, done)
    local route = ADDON_ROUTE[c.kind]
    if not route or ns.Locked() then
        if done then done(false) end
        return
    end
    serial = (serial + 1) % 1000
    local count = math.max(1, math.ceil(#body / CHUNK))
    local job = done and { done = done }
    for i = 1, count do
        queue[#queue + 1] = {
            text = ("%s:%d:%d:%d:%s"):format(kind, serial, i, count, body:sub((i - 1) * CHUNK + 1, i * CHUNK)),
            route = route, target = c.kind == "dm" and c.addr or nil, job = job, last = i == count,
        }
    end
end

local function Me()
    local _, class = UnitClass("player")
    return (class or "") .. ":" .. UnitLevel("player")
end

local CONTROL = "[%z\1-\31\127]" -- a new line would let an edit draw a line of somebody else
local greeted = {}
function ns.Hello(c)
    if c.kind ~= "dm" then return end
    local now = GetTime()
    if greeted[c.id] and now - greeted[c.id] < 600 then return end
    greeted[c.id] = now
    Post(c, "H", Me())
    Post(c, "V", VERSION)
end

function ns.SendEdit(c, m, text)
    if text:find("|", 1, true) or m.x:find("|", 1, true) then return false, L["A message with a game link cannot be edited"] end
    if #text > 255 then return false, L["Too long for an edit"] end
    if not ns.CanWrite(c) then return false, L["You are not in this group"] end
    text = text:gsub(CONTROL, " ")
    if ns.Locked() then return false, L["Editing does not work while the game restricts chat"] end
    if c.kind == "dm" and ns.peers[c.title] or (ns.CanAddon(c) and c.kind ~= "dm") then
        local hash, nth = ns.EditId(c, m)
        if not hash then return false, L["This message is no longer in the history"] end
        Post(c, "E", hash .. ":" .. nth .. ":" .. text)
        ns.ApplyEdit(c, m, text)
        return true
    end
    -- The other side has no addon: say it the way people do in chat.
    return ns.SendText(c, "*" .. text)
end

-- A reply to one message. Balachka users get the quote by a hidden message; everyone else reads
-- whom or what it answers in the text itself.
function ns.SendReply(c, target, text)
    local hash, nth = ns.QuoteRef(c, target)
    -- In words: where a quote cannot go, and for one's own packed message, which has no name to call. Never a mark.
    if not target.k and (ns.IsDialog(c) and (not hash or c.kind == "bn" or not ns.peers[c.title]) or not hash and target.out) then
        return ns.SendText(c, "«" .. ns.Escape(ns.Excerpt(target, 60)) .. "» " .. text)
    end
    if c.kind ~= "dm" and not target.out then text = "@" .. target.a .. ", " .. text end
    if not hash then return ns.SendText(c, text) end -- a packed message, or one from the server: the name alone
    local first = ns.Hash(ns.Split(text)[1])
    ns.Quote(c, ns.me, first, hash, nth) -- waits for our own line to come back from the game
    local ok, err = ns.SendText(c, text)
    if ok and ns.CanAddon(c) then Post(c, "Q", first .. ":" .. hash .. ":" .. nth) end
    return ok, err
end

-- One reaction of ours per message: the same one again takes it back. Only Balachka users see it.
function ns.SendReaction(c, m, emoji)
    if ns.Locked() then return false, L["Reactions do not work while the game restricts chat"] end
    if c.kind == "dm" and not ns.peers[c.title] then return false, L["They do not have Balachka: they would not see a reaction"] end
    if c.kind == "dm" and (ns.version[c.title] or 0) < 3 then return false, L["They have an older Balachka: they would not see a reaction"] end
    local hash, nth = ns.QuoteRef(c, m)
    if not hash or not ns.CanAddon(c) then return false, L["This message is no longer in the history"] end
    if ns.ReactionOf(m, ns.me) == emoji then emoji = nil end
    Post(c, "T", hash .. ":" .. nth .. ":" .. (emoji or "-"))
    ns.SetReaction(c, m, ns.me, emoji)
    return true
end

-- Pictures: "BAL1" + base64(zlib(width, height, colours, palette, 4 bits a pixel)), made by tools/img2chat.
function ns.DecodeImage(code)
    local b64 = code:match("^BAL1([%w%+/=]+)$")
    if not b64 or #b64 > CHUNK * MAX_CHUNKS then return end
    local ok, raw = pcall(function()
        return C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64(b64), Enum.CompressionMethod.Zlib)
    end)
    if not ok or type(raw) ~= "string" or #raw < 6 then return end
    local w, h, n = raw:byte(1, 3)
    if w < 1 or h < 1 or w > MAX_SIDE or h > MAX_SIDE or n < 1 or n > 16 then return end
    local stride = math.ceil(w / 2)
    if #raw ~= 3 + n * 3 + stride * h then return end
    local palette, px = {}, {}
    for i = 0, n - 1 do
        local r, g, b = raw:byte(4 + i * 3, 6 + i * 3)
        palette[i] = { r / 255, g / 255, b / 255 }
    end
    local base = 3 + n * 3
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local byte = raw:byte(base + y * stride + math.floor(x / 2) + 1)
            local v = x % 2 == 0 and math.floor(byte / 16) or byte % 16
            if v >= n then return end
            px[y * w + x] = v
        end
    end
    return { w = w, h = h, palette = palette, px = px }
end

function ns.SendImage(c, code)
    if not ns.CanAddon(c) then return false, L["Pictures go only to whispers, party, raid and guild"] end
    if ns.Locked() then return false, L["Pictures cannot be sent while the game restricts chat"] end
    if not ns.CanWrite(c) then return false, L["You are not in this group"] end
    if c.kind == "dm" and not ns.peers[c.title] then return false, L["They do not have Balachka: send a link"] end
    if not ns.DecodeImage(code) then return false, L["This is not a picture code"] end
    local m = ns.Add(c, { a = ns.me, out = true, img = code, st = "sending" })
    Post(c, "I", code, function(ok)
        m.st = not ok and "failed" or nil
        ns.Changed(c)
    end)
    return true
end

local function Trusted(name)
    if ns.guild and ns.guild[name] then return true end
    return ns.friends ~= nil and ns.friends[name] == true
end

-- A stranger's picture opens no dialog by itself, and only a few wait for a click.
local function Welcome(c, name)
    local waiting = 0
    for _, m in ipairs(c and c.msgs or {}) do
        if m.hidden and m.a == name then waiting = waiting + 1 end
    end
    return c ~= nil and waiting < 3
end

local KIND = { WHISPER = "dm", PARTY = "party", RAID = "raid", GUILD = "guild", OFFICER = "officer" }
local partial = {}
local answered = {}

function ns.OnAddonMessage(prefix, text, route, sender)
    if prefix ~= PREFIX or ns.Secret(text) or ns.Secret(sender) then return end
    local name = ns.Key(sender)
    local kind = KIND[route]
    if not name or name == ns.me or not kind or C_FriendList.IsIgnored(sender) or C_FriendList.IsIgnored(name) then return end
    local op, id, i, n, body = text:match("^(%u):(%d+):(%d+):(%d+):(.*)$")
    i, n = tonumber(i), tonumber(n)
    if not op or n < 1 or n > MAX_CHUNKS or i < 1 or i > n then return end
    ns.peers[name] = true

    -- One transfer at a time per sender: chunks arrive in order, a new id drops the old one.
    if n > 1 then
        local key = name .. ":" .. route
        local p = partial[key]
        if i == 1 then
            for k, old in pairs(partial) do
                if GetTime() - old.t > 300 then partial[k] = nil end
            end
            p = { id = id, next = 1, parts = {}, t = GetTime() }
            partial[key] = p
        end
        if not p or p.id ~= id or p.next ~= i then
            partial[key] = nil
            return
        end
        p.parts[i], p.next = body, i + 1
        if i < n then return end
        partial[key] = nil
        body = table.concat(p.parts)
    end

    if op == "H" or op == "R" then
        local class, level = body:match("^(%u*):(%d+)$")
        level = tonumber(level)
        if level and level <= 100 then
            ns.Learn(name, ns.CLASS[class] and class, level)
            if op == "H" and route == "WHISPER" and GetTime() - (answered[name] or -60) >= 60 then
                answered[name] = GetTime()
                Post({ kind = "dm", addr = sender }, "R", Me())
                Post({ kind = "dm", addr = sender }, "V", VERSION)
            end
        end
        if ns.Changed then ns.Changed() end
    elseif op == "E" then
        local hash, nth, new = body:match("^(%x+):(%d+):(.+)$")
        -- "|" starts a game escape sequence: never take one from another player's addon.
        if hash and #new <= 255 and not new:find("|", 1, true) and not new:find(CONTROL) then
            local c = ns.db.convs[kind == "dm" and "dm:" .. name or kind]
            local m = c and ns.FindEdited(c, name, hash, tonumber(nth))
            if m then ns.ApplyEdit(c, m, new) end
        end
    elseif op == "Q" then
        local first, hash, nth = body:match("^(%x+):(%x+):(%d+)$")
        nth = tonumber(nth)
        local c = ns.db.convs[kind == "dm" and "dm:" .. name or kind]
        if c and first and #first == 8 and #hash == 8 and nth <= ns.MAX_HISTORY then
            ns.Quote(c, name, first, hash, nth)
        end
    elseif op == "V" then
        ns.version[name] = tonumber(body:match("^%d%d?$"))
    elseif op == "T" then
        local hash, nth, emoji = body:match("^(%x+):(%d+):([%w_%-]+)$")
        nth = tonumber(nth)
        local c = ns.db.convs[kind == "dm" and "dm:" .. name or kind]
        if c and hash and #hash == 8 and nth >= 1 and nth <= ns.MAX_HISTORY and (emoji == "-" or ns.EmojiMarkup(emoji)) then
            local m = ns.FindQuoted(c, nil, hash, nth)
            if m then ns.SetReaction(c, m, name, emoji ~= "-" and emoji or nil) end
        end
    elseif op == "I" and ns.DecodeImage(body) then
        local trusted = Trusted(name)
        if not trusted and not Welcome(ns.db.convs[kind == "dm" and "dm:" .. name or kind], name) then return end
        local c = ns.Conv(kind, kind == "dm" and name or nil, kind == "dm" and sender or nil)
        ns.Notify(c, ns.Add(c, { a = name, addr = sender, img = body, hidden = not trusted or nil }))
    end
end
