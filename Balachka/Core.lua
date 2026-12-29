-- Data: conversations, messages, known players, and turning raw text into display text.
local ADDON, ns = ...
local L = ns.L
_G.Balachka = ns

ns.MAX_HISTORY = 200
ns.MAX_CONVS = 80
ns.callbacks = {}

function ns.Secret(v)
    return issecretvalue and issecretvalue(v) or false
end

-- On Forever a name is "First Last"; some APIs give "First-Last". One key for both.
function ns.Key(name)
    if type(name) ~= "string" or name == "" then return nil end
    if Ambiguate then name = Ambiguate(name, "none") end
    return (name:gsub("%-", " "))
end

function ns.InitDB()
    BalachkaDB = BalachkaDB or {}
    local db = BalachkaDB
    db.convs = db.convs or {}
    db.players = db.players or {}
    db.opts = db.opts or {}
    db.hidden = db.hidden or {}
    db.opts.size = db.opts.size or 14
    ns.db = db
    BalachkaSettings = BalachkaSettings or {}
    BalachkaSettings.chats = BalachkaSettings.chats or {}
    ns.settings = BalachkaSettings
    ns.ApplyTheme()
    for _, c in pairs(db.convs) do -- saved by a version that did not keep the place of reading
        if not c.fresh and (c.unread or 0) > 0 then c.fresh = math.min(c.unread, #c.msgs) end
    end
    ns.Retitle()
end

local TITLES = { say = "Nearby", party = "Party", raid = "Raid", instance = "Instance", guild = "Guild", officer = "Officers", system = "System" }

-- The names of the game's own chats follow the addon's language.
function ns.Retitle()
    for _, c in pairs(ns.db.convs) do
        if TITLES[c.kind] then c.title = L[TITLES[c.kind]] end
    end
end

-- kind: dm, bn, channel, say, party, raid, instance, guild, officer, system
function ns.Conv(kind, name, addr)
    local id = name and (kind .. ":" .. name) or kind
    local c = ns.db.convs[id]
    if not c then
        c = { id = id, kind = kind, title = TITLES[kind] and L[TITLES[kind]] or name, msgs = {}, unread = 0, last = 0 }
        ns.db.convs[id] = c
        ns.TrimConvs(id)
    end
    if addr then c.addr = addr end
    return c
end

function ns.TrimConvs(keep)
    local list = {}
    for id, c in pairs(ns.db.convs) do
        if c.kind == "dm" or c.kind == "bn" then list[#list + 1] = id end
    end
    if #list <= ns.MAX_CONVS then return end
    table.sort(list, function(a, b) return ns.db.convs[a].last < ns.db.convs[b].last end)
    for _, id in ipairs(list) do
        if id ~= keep and id ~= ns.active then
            ns.db.convs[id] = nil
            return
        end
    end
end

-- string.lower knows only Latin letters.
local LOWER = { ["Ґ"] = "ґ", ["Є"] = "є", ["І"] = "і", ["Ї"] = "ї", ["Ё"] = "ё", ["Ў"] = "ў" }
for i = 0, 31 do -- А..Я are D0 90..D0 AF; а..п are D0 B0..D0 BF, р..я are D1 80..D1 8F
    LOWER["\208" .. string.char(144 + i)] = i < 16 and "\208" .. string.char(176 + i) or "\209" .. string.char(112 + i)
end
function ns.Lower(s)
    return (s:lower():gsub("[\208-\210][\128-\191]", LOWER))
end

function ns.IsDialog(c) return c.kind == "dm" or c.kind == "bn" end

function ns.Add(c, m)
    m.t = m.t or time()
    local msgs = c.msgs
    msgs[#msgs + 1] = m
    ns.TakeQuote(c, m)
    if #msgs > ns.MAX_HISTORY then
        local at = 1
        if c.kind ~= "system" then -- loot and the like shown in a chat must not push people's words out
            local first, lines = 1, 0
            for i = #msgs, 1, -1 do if msgs[i].sys and not msgs[i].a then first, lines = i, lines + 1 end end
            if lines > 40 then at = first end
        end
        if c.fresh and at > #msgs - 1 - c.fresh then c.fresh = c.fresh - 1 end
        table.remove(msgs, at)
    end
    c.last = m.t
    c.closed = nil -- a closed dialog comes back with its next message
    local reading = ns.IsReading(c)
    -- How many of the last messages were not seen: the first of them gets the "New messages" line.
    if c.fresh then
        c.fresh = c.fresh + 1
    elseif not m.out and not reading then
        c.fresh = 1
        if c.id == ns.active then ns.mark = m end
    end
    if not m.out and (not reading or ns.Compact()) then -- a call stays counted in the compact view: one may be away
        if (not reading or m.ping) and ns.Opt(c, "count") then c.unread = c.unread + 1 end
        if m.ping then c[m.ping] = (c[m.ping] or 0) + 1 end
    end
    ns.Feed(c, m)
    if ns.Changed then ns.Changed(c) end
    return m
end

function ns.Learn(name, class, level)
    if not name then return end
    local p = ns.db.players[name]
    if not p then
        p = {}
        ns.db.players[name] = p
    end
    local was, had = p.class, p.level
    if class and class ~= "" then p.class = class end
    if type(level) == "number" and level > 0 then p.level = level end
    if p.class ~= was or p.level ~= had then ns.FeedLearned(name) end
    return p
end

function ns.Describe(name)
    local p = ns.db.players[name or ""]
    if not p then return "" end
    local class = ns.ClassName(p.class)
    if class and p.level then return class .. " • " .. p.level end
    return class or (p.level and tostring(p.level)) or ""
end

-- Who a player is to us: a friend (also when in the guild), a guild mate, or anyone else.
function ns.Relation(name)
    if ns.friends and ns.friends[name] then return "friend" end
    if ns.guild and ns.guild[name] then return "guild" end
    return "other"
end

function ns.NameColor(name) return ns.color[ns.Relation(name)] end

function ns.Tint(text, color) return ns.Hex(color) .. text .. "|r" end

-- The same words as Describe, with the class in its own colour.
function ns.DescribeTinted(name)
    local p = ns.db.players[name or ""]
    local class = p and ns.ClassName(p.class)
    if not class then return ns.Describe(name) end
    return ns.Tint(class, { ns.ClassColor(p.class) }) .. (p.level and " • " .. p.level or "")
end

-- A name in the compact feed: its colour is the class, as everywhere in the game, and the level stands after it, quiet.
-- One colour a line is enough there: the chat's own tag already tells who is from the guild.
function ns.FeedColor(name)
    local p = ns.db.players[name or ""]
    if p and ns.CLASS[p.class or ""] then return { ns.ClassColor(p.class, 0.2) } end
    return ns.color.quote
end
function ns.Tag(name)
    local p = ns.db.players[name or ""]
    return p and p.level and " " .. ns.Tint(tostring(p.level), ns.color.muted) or ""
end

function ns.Hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return ("%08x"):format(h)
end

-- An edit names a message by the hash of its first text and by which copy of it,
-- counted from the newest, so a repeated "ок" is still told apart.
function ns.EditId(c, target)
    local hash, nth = target.h or ns.Hash(target.x), 0
    for i = #c.msgs, 1, -1 do
        local m = c.msgs[i]
        if m.x and m.a == target.a and m.out == target.out and (m.h or ns.Hash(m.x)) == hash then
            nth = nth + 1
            if m == target then return hash, nth end
        end
    end
end

function ns.FindEdited(c, author, hash, nth)
    for i = #c.msgs, 1, -1 do
        local m = c.msgs[i]
        if m.x and not m.out and m.a == author and (m.h or ns.Hash(m.x)) == hash then
            nth = nth - 1
            if nth == 0 then return m end
        end
    end
end

function ns.ApplyEdit(c, m, text)
    m.h = m.h or ns.Hash(m.x)
    m.x = text
    m.e = true
    ns.FeedChanged()
    if ns.Changed then ns.Changed(c) end
end

-- Replies: a reply names the quoted message by hash and by which copy of it, counted back from the
-- reply. The quote is always taken from our own history, so nobody can put words in another's mouth.
local function RefHash(m) return m.h or ns.Hash(m.img or m.x) end

function ns.CutText(s, limit)
    if #s <= limit then return s end
    while limit > 0 and s:byte(limit + 1) >= 128 and s:byte(limit + 1) < 192 do limit = limit - 1 end
    return s:sub(1, limit) .. "…"
end

-- The game doubles every "|" typed by a player. Such pairs are put aside while escapes are looked for:
-- half of a pair and the letter after it would make a live escape out of a stranger's text.
local function Aside(s) return (s:gsub("\1", ""):gsub("||", "\1")) end
local function Back(s) return (s:gsub("\1", "||")) end
function ns.Escape(s) return (s:gsub("|", "||")) end

-- A line hidden by the game's language filter; the same words typed by a player have a doubled "|".
function ns.IsHidden(s, line) return (" " .. s):find("[^|]|Hcensoredmessage:" .. (line or "%d+") .. "[:|]") ~= nil end

-- Readable text of a message without links, colours and textures; a typed "|" stays doubled.
function ns.Bare(m)
    if m.img then return L["Picture"] end
    return Back(Aside(m.x):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", ""))
end

-- The beginning of it as plain text: to be escaped before it is shown or sent.
function ns.Excerpt(m, limit) return ns.CutText((ns.Bare(m):gsub("||", "|")), limit) end

function ns.QuoteRef(c, target)
    local hash, nth = RefHash(target), 0
    for i = #c.msgs, 1, -1 do
        local m = c.msgs[i]
        if not m.sys and RefHash(m) == hash then
            nth = nth + 1
            if m == target then return hash, nth end
        end
    end
end

function ns.FindQuoted(c, before, hash, nth)
    local seen = before == nil
    for i = #c.msgs, 1, -1 do
        local m = c.msgs[i]
        if seen and not m.sys and RefHash(m) == hash then
            nth = nth - 1
            if nth <= 0 then return m, i end
        end
        if m == before then seen = true end
    end
end

local waiting = {} -- quotes whose chat line has not come yet

local function Attach(c, m, hash, nth)
    local q = ns.FindQuoted(c, m, hash, nth)
    if q then m.q = { a = q.a, x = ns.Excerpt(q, 120), h = hash, t = q.t } end
end

-- The chat line and the hidden message about its quote may come in either order.
function ns.Quote(c, author, textHash, hash, nth)
    for i = #c.msgs, math.max(1, #c.msgs - 9), -1 do
        local m = c.msgs[i]
        if m.a == author and m.x and not m.q and time() - m.t < 30 and RefHash(m) == textHash and author ~= ns.me then
            Attach(c, m, hash, nth)
            if ns.Changed then ns.Changed(c) end
            return
        end
    end
    for k, w in pairs(waiting) do
        if GetTime() - w[3] > 30 then waiting[k] = nil end
    end
    waiting[c.id .. "/" .. author .. "/" .. textHash] = { hash, nth, GetTime() }
end

function ns.TakeQuote(c, m)
    if not m.x or m.sys or not next(waiting) then return end
    local key = c.id .. "/" .. (m.a or "") .. "/" .. ns.Hash(m.x)
    local w = waiting[key]
    waiting[key] = nil
    if w and GetTime() - w[3] < 30 then Attach(c, m, w[1], w[2]) end
end

-- Text ------------------------------------------------------------------------------------

local function Emoji(s)
    return (s:gsub(":([%w_]+):", function(name)
        return ns.EmojiMarkup(name)
    end))
end

local SMILEYS = { [":)"] = "smile", [":D"] = "grin", [";)"] = "wink", [":("] = "sad", [":'("] = "sob", ["<3"] = "heart", ["xD"] = "rofl", ["XD"] = "rofl" }
local function Smileys(s)
    return (s:gsub("%S+", function(word)
        return SMILEYS[word] and ns.EmojiMarkup(SMILEYS[word]) or nil
    end))
end

local RAID = { star = 1, circle = 2, diamond = 3, triangle = 4, moon = 5, square = 6, cross = 7, x = 7, skull = 8 }
local function RaidIcons(s)
    return (s:gsub("{(%w+)}", function(name)
        local i = RAID[name:lower()] or tonumber(name:lower():match("^rt([1-8])$"))
        return i and ("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:0|t"):format(i) or nil
    end))
end

local function Plain(s)
    return ns.TintTags(RaidIcons(Emoji(Smileys(s))))
end

-- A link to a screenshot reads as a picture, not as a long address. The client cannot show it itself.
local SHOT_ICON = "|T%simage.tga:16:16:0:0:64:64:0:64:0:64:%s|t"
local SHOTS = { "prnt.sc", "prntscr.com", "imgur.com", "gyazo.com", "ibb.co", "postimg.cc", "snipboard.io", "puu.sh", "monosnap.com" }
local function ShotHost(url)
    local host = (url:match("^https?://([^/]+)") or url:match("^([^/]+)")):lower():gsub("^www%.", "")
    if url:lower():gsub("[?#].*$", ""):find("%.%a+$") then
        local ext = url:lower():gsub("[?#].*$", ""):match("/[^/]+%.(%a+)$")
        if ext == "png" or ext == "jpg" or ext == "jpeg" or ext == "gif" or ext == "webp" then return host end
    end
    for _, known in ipairs(SHOTS) do
        if host == known or host:sub(-#known - 1) == "." .. known then return host end
    end
end

local function LinkUrls(s)
    local out, pos = {}, 1
    while true do
        local a, b
        for _, p in ipairs({ "https?://[^%s|\1]+", "www%.[^%s|\1]+%.[^%s|\1]+", "discord%.gg/[%w%-]+" }) do
            local x, y = s:find(p, pos)
            if x and (not a or x < a) then a, b = x, y end
        end
        if not a then break end
        while s:sub(b, b):find("[%.,!%?;:%)%]\"']") and b > a do b = b - 1 end
        local url = s:sub(a, b)
        out[#out + 1] = Plain(s:sub(pos, a - 1))
        out[#out + 1] = ns.Hex(ns.color.link) .. "|Hbalachka:" .. url .. "|h" .. (ShotHost(url) and SHOT_ICON:format(ns.MEDIA, ns.IconHex(ns.color.link)) .. " " .. L["Screenshot"] .. " • " .. ShotHost(url) or url) .. "|h|r"
        pos = b + 1
    end
    out[#out + 1] = Plain(s:sub(pos))
    return table.concat(out)
end

-- Game colours (blue and purple items above all) are too dark on our bubbles: pull them to the text colour.
local function Soften(r, g, b)
    local out = { r, g, b }
    for i = 1, 3 do out[i] = tonumber(out[i], 16) / 255 * 0.4 + ns.color.text[i] * 0.6 end
    return ns.Hex(out)
end

-- Names of friends and guild mates in the game's own lines ("First Last has gone offline").
local function Names(s, tag)
    local out, pos = {}, 1
    while true do
        local a, b, first, second = s:find("([^%s%[%]%.,:!|]+) ([^%s%[%]%.,:!|]+)", pos)
        if not a then break end
        local name = first .. " " .. second
        if ns.Relation(name) ~= "other" then
            out[#out + 1] = s:sub(pos, a - 1) .. ns.Tint(name, tag and ns.FeedColor(name) or ns.NameColor(name)) .. (tag and ns.Tag(name) or "")
            pos = b + 1
        elseif tag and ns.db.players[name] then
            local known = ns.CLASS[ns.db.players[name].class or ""]
            out[#out + 1] = s:sub(pos, a - 1) .. (known and ns.Tint(name, ns.FeedColor(name)) or name) .. ns.Tag(name)
            pos = b + 1
        else
            out[#out + 1] = s:sub(pos, a + #first)
            pos = a + #first + 1
        end
    end
    out[#out + 1] = s:sub(pos)
    return table.concat(out)
end

-- Game links (|Hitem:...|h[...]|h) pass through untouched; the rest gets URLs and emoji.
-- "tag": class and level after the names in a line of the game.
function ns.Render(s, system, tag)
    s = Aside(s):gsub("|c%x%x(%x%x)(%x%x)(%x%x)", Soften)
    local out, pos = {}, 1
    while true do
        local a, b = s:find("|H.-|h.-|h", pos)
        if not a then break end
        local before, link = s:sub(pos, a - 1), s:sub(a, b)
        out[#out + 1] = LinkUrls(system and Names(before, tag) or before)
        local player = link:match("^|Hplayer:([^:|]+)")
        out[#out + 1] = player and ns.Tint(link, tag and ns.FeedColor(ns.Key(player)) or ns.NameColor(ns.Key(player))) .. (tag and ns.Tag(ns.Key(player)) or "") or link
        pos = b + 1
    end
    local rest = s:sub(pos)
    out[#out + 1] = LinkUrls(system and Names(rest, tag) or rest)
    return Back(table.concat(out))
end

-- A chat message holds 255 bytes, and a Ukrainian letter takes two: long text goes as several.
-- A game link is never cut: the server refuses half of one.
local function InLink(text, cut)
    for _, pattern in ipairs({ "|c[^|]*|H.-|h.-|h|r", "|H.-|h.-|h" }) do
        local pos = 1
        while true do
            local a, b = text:find(pattern, pos)
            if not a or a > cut then break end
            if cut <= b then return a end
            pos = b + 1
        end
    end
end

function ns.Split(text, limit)
    limit = limit or 255
    local parts = {}
    while #text > limit do
        local cut
        local link = InLink(text, limit + 1)
        for i = limit + 1, math.floor(limit / 2), -1 do
            if text:sub(i, i) == " " and not InLink(text, i) then cut = i break end
        end
        if not cut and link and link > 1 then
            parts[#parts + 1] = text:sub(1, link - 1)
            text = text:sub(link)
        elseif cut then
            parts[#parts + 1] = text:sub(1, cut - 1)
            text = text:sub(cut + 1)
        else
            cut = limit
            while cut > 1 and text:byte(cut + 1) >= 128 and text:byte(cut + 1) < 192 do cut = cut - 1 end
            if #text:sub(1, cut):match("|*$") % 2 == 1 and text:sub(cut + 1, cut + 1) == "|" then cut = cut - 1 end -- a typed "|" is a pair
            parts[#parts + 1] = text:sub(1, cut)
            text = text:sub(cut + 1)
        end
    end
    if text ~= "" then parts[#parts + 1] = text end
    return parts
end
