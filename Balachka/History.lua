-- The long history: older messages are kept packed, whispers and the guild for the days set, the rest for a session. And what the guild wrote while nobody listened, taken from the server.
local _, ns = ...

local BLOCK, BLOCKS = 200, 9 -- messages in a packed block; blocks of a chat that is not kept for days
local LINES = 40 -- loot and the like shown in a chat must not push people's words out

-- Packed blocks ---------------------------------------------------------------------------

function ns.Unpack(s)
    local ok, list = pcall(function()
        return C_EncodingUtil.DeserializeCBOR(C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64(s)))
    end)
    if ok and type(list) == "table" then return list end
end

-- Nothing is thrown away before it was read back from the packed form.
local function Pack(list)
    local ok, s = pcall(function()
        return C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR(list)))
    end)
    local back = ok and type(s) == "string" and ns.Unpack(s)
    if not back or #back ~= #list then return end
    for i, m in ipairs(list) do
        local b = back[i]
        if b.t ~= m.t or b.x ~= m.x or b.a ~= m.a or b.img ~= m.img then return end
    end
    return s
end

-- Blocks of the first test builds are plain strings, without the time of the last message.
function ns.CheckBlocks()
    for _, c in pairs(ns.db.convs) do
        for i = #(c.old or {}), 1, -1 do
            local b = c.old[i]
            if type(b) == "string" then
                local list = ns.Unpack(b)
                b = list and #list > 0 and { s = b, to = list[#list].t } or nil
                if b then c.old[i] = b else table.remove(c.old, i) end
            end
        end
    end
end

local kept = {} -- the server's messages (".k", see below) of the times that are packed already; for this session

-- What is said before this time is not kept; 0: all is.
local function Limit(c)
    local days = ns.Days(c)
    return days and days > 0 and time() - days * 86400 or 0
end

local older -- { c, list, left }: messages unpacked for the open chat, and how many blocks are still packed
function ns.Older(c)
    if older and older.c ~= c then older = nil end
    return older and older.list or {}
end

function ns.HasOlder(c)
    ns.Older(c)
    return (older and older.left or #(c.old or {})) > 0
end

function ns.LoadOlder(c)
    if not ns.HasOlder(c) then return end
    older = older or { c = c, list = {}, left = #c.old }
    local list, limit = {}, Limit(c)
    for _, m in ipairs(ns.Unpack(c.old[older.left].s) or {}) do -- a damaged block is skipped, the ones before it stay
        if m.t >= limit then list[#list + 1] = m end
    end
    older.left = older.left - 1
    for _, m in ipairs(list) do m.old = true end
    if c.kind == "guild" and list[1] then -- the server's messages stand between them
        local from, have = older.left > 0 and list[1].t or 0, {}
        for _, m in ipairs(older.list) do have[m] = true end
        for _, m in ipairs(kept) do
            if m.t >= from and not have[m] then
                local at = #list + 1
                while at > 1 and list[at - 1].t > m.t do at = at - 1 end
                table.insert(list, at, m)
            end
        end
    end
    for _, m in ipairs(older.list) do list[#list + 1] = m end
    older.list = list
end

function ns.ForgetOlder() older = nil end

local function DropLines(c)
    local msgs, lines, keep = c.msgs, 0, {}
    for i = #msgs, 1, -1 do
        local line = msgs[i].sys and not msgs[i].a
        if line then lines = lines + 1 end
        keep[i] = not line or lines <= LINES
    end
    local n, total = 0, #msgs
    for i = 1, total do
        local m = msgs[i]
        msgs[i] = nil
        if keep[i] then
            n = n + 1
            msgs[n] = m
        elseif c.fresh and i > total - c.fresh then
            c.fresh = c.fresh - 1
        end
    end
    if c.fresh == 0 then c.fresh = nil end
end

-- When somebody last spoke; the game's own lines (skills, loot) may stand in the same chat.
local function LastWords(msgs)
    for i = #msgs, 1, -1 do if msgs[i].a and not msgs[i].k then return msgs[i].t end end
end

-- Keeps 200 to 399 messages as they are. Those not read yet are not packed up to MAX_HISTORY of them, or the place of
-- reading would be lost. When the client cannot pack, the old ones go only beyond that number.
-- Messages with ".k" (see below) are not counted and not packed.
local broken
function ns.Trim(c)
    local msgs = c.msgs
    if #msgs < 2 * BLOCK then return end
    if c.kind ~= "system" then DropLines(c) end
    while true do
        local own, list, cut = 0, {}, 0
        for i, m in ipairs(msgs) do
            if not m.k then
                own = own + 1
                if own <= BLOCK then list[own], cut = m, i end
            end
        end
        if own < 2 * BLOCK or own < ns.MAX_HISTORY and #msgs - cut < (c.fresh or 0) then return end
        local s
        if c.kind ~= "system" then
            s = not broken and Pack(list)
            broken = not s
            if not s and own < ns.MAX_HISTORY then return end
        end
        local gone, n = {}, #msgs
        for i = 1, n do
            if i <= cut then gone[i] = msgs[i] end
            if i <= cut and msgs[i].k then kept[#kept + 1] = msgs[i] end
            msgs[i] = msgs[i + cut]
        end
        if c.fresh and c.fresh > #msgs then
            c.fresh = #msgs
            c.unread = math.min(c.unread, c.fresh)
        end
        c.oldTo = list[BLOCK].t -- nothing can be put before it any more
        if s then
            c.old = c.old or {}
            -- The chat may be open and scrolled up to these very messages: they stay in sight.
            ns.Older(c)
            if ns.active == c.id and (ns.Compact() or not ns.W.frame:IsShown() or ns.W.AtBottom()) then
                older = nil
            elseif ns.active == c.id then
                older = older or { c = c, list = {}, left = #c.old }
                for _, m in ipairs(gone) do
                    m.old = true
                    older.list[#older.list + 1] = m
                end
            end
            c.old[#c.old + 1] = { s = s, to = c.oldTo }
            if #c.old > BLOCKS and not ns.Days(c) then
                table.remove(c.old, 1)
                if older then older.left = math.max(0, older.left - 1) end
            end
        end
    end
end

-- Takes away what was said before this time.
local function Cut(c, limit)
    if older and older.c == c then older = nil end
    while c.old and c.old[1] and c.old[1].to < limit do table.remove(c.old, 1) end
    if c.old and #c.old == 0 then c.old = nil end
    local msgs, total, n, fresh = c.msgs, #c.msgs, 0, c.fresh or 0
    local cutMark = false
    for i = 1, total do
        local m = msgs[i]
        msgs[i] = nil
        if m.t >= limit then
            n = n + 1
            msgs[n] = m
        else
            if i > total - (c.fresh or 0) then fresh = fresh - 1 end
            if m == ns.mark then cutMark = true end
        end
    end
    if n == total then return end
    -- In the compact view calls stay counted without "fresh": what was in sight may have been missed.
    local most = c.fresh and fresh or n
    c.fresh = fresh > 0 and fresh or nil
    c.unread = math.min(c.unread, most)
    for calls in pairs({ replies = true, alls = true }) do if c[calls] then c[calls] = most > 0 and math.min(c[calls], most) or nil end end
    if cutMark then
        ns.mark = nil
        if ns.Compact() and not ns.db.opts.only then ns.mark = ns.FeedMark() elseif c.fresh then ns.mark = msgs[n - c.fresh + 1] end
    end
end

local function Redrawn()
    if not ns.running then return end
    if ns.Compact() then ns.RefillFeed() end
    ns.Changed()
end

local GROUPS = { party = true, raid = true, instance = true }

-- At a login, not at a reload. Whispers and the guild stay for the days set, a group's talk when one is still in the group,
-- nothing else does. "began": when the addon was loaded; what came since then is of this session.
function ns.StartSession(began)
    local o = ns.db.opts
    for id, c in pairs(ns.db.convs) do
        if not GROUPS[c.kind] then
            local had = #c.msgs > 0
            Cut(c, ns.Days(c) and Limit(c) or began)
            if had and ns.IsDialog(c) and #c.msgs == 0 and not c.old and id ~= ns.active then ns.db.convs[id] = nil end
        end
    end
    local limit = Limit({ kind = "guild", id = "guild" })
    if o.hole and o.hole > 0 then o.hole = math.max(o.hole, limit) end
    for i = #(o.gaps or {}), 1, -1 do
        local h = o.gaps[i]
        if h[1] > 0 then h[1] = math.max(h[1], limit) end -- 0: the first run
        if h[2] < h[1] then table.remove(o.gaps, i) end
    end
    Redrawn()
    o.groupsFrom = began
end

-- The game may learn of the group a little after the login. A reload before that must not lose the clearing.
function ns.ClearGroups()
    local o = ns.db.opts
    if not o.groupsFrom then return end
    C_Timer.After(10, function()
        if not o.groupsFrom then return end
        local home, inside = IsInGroup(LE_PARTY_CATEGORY_HOME), IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
        for _, c in pairs(ns.db.convs) do
            if c.kind == "instance" and not inside or (c.kind == "party" or c.kind == "raid") and not home then Cut(c, o.groupsFrom) end
        end
        o.groupsFrom = nil
        Redrawn()
    end)
end

-- A message that cannot be changed, quoted or reacted to: a packed one, or one from the server.
function ns.ReadOnly(m) return m.old or m.k end

-- One can answer such a message too, only without a quote, see ns.SendReply. "?": the game does not know the author. One's own message
-- from the server has neither words nor a name to call.
function ns.CanReply(m) return not m.sys and not m.hidden and m.a ~= "?" and not (m.k and m.out) end

-- Missed guild messages -------------------------------------------------------------------

-- The game gives an addon no chat while it is not running, and none it can read during the chat lockdown.
-- The server keeps the guild's messages, the game's own guild window shows them. An addon gets their time and author,
-- but instead of the text only a mark, "|Kv12|k": the game draws the text in its place, for this session only.
-- So such messages (".k") are never saved. The times when nobody listened are, and at each login the messages of
-- those times are taken from the server again, as long as they are among its last thousand.
--   opts.hole: the time since when nobody listens; opts.gaps: { { from, to }, ... }; opts.read: read up to this time
local PAGE, LIMIT, PAGES = 100, 1000, 10 -- messages asked for at once, shown at most, requests at most
local EDGE = 5 -- seconds of doubt at the ends of a hole
local job, wanted -- the look going on; whether something is still to be taken

function ns.OpenHole()
    local o = ns.db.opts
    o.hole = o.hole or time()
    job = nil
end

-- Before the game saves the file, at logout and before a reload.
function ns.LeaveServerMessages()
    local c, o = ns.db.convs.guild, ns.db.opts
    -- What was not taken yet was not read either.
    o.read = wanted and o.read or math.min(time(), o.hole or time())
    local ok, club = pcall(C_Club.GetGuildClubId)
    if ok and club and club ~= o.club then -- another guild since the last look
        if o.club then o.gaps, o.hole = {}, time() end
        o.club = club
    end
    if not c then return end
    local msgs, fresh, n, total = c.msgs, c.fresh or 0, 0, #c.msgs
    if fresh > 0 and msgs[total - fresh + 1] then o.read = math.min(o.read, msgs[total - fresh + 1].t) end
    for i = 1, total do
        local m = msgs[i]
        msgs[i] = nil
        if not m.k then
            n = n + 1
            msgs[n] = m
        elseif i > total - (c.fresh or 0) then
            fresh = fresh - 1
            if not m.out then c.unread = math.max(0, c.unread - 1) end
        end
    end
    c.fresh = fresh > 0 and fresh or nil
    c.last = n > 0 and msgs[n].t or c.last
end

-- The first run, or an update from a version that did not note the times: all the talk kept is compared with the server.
local function FirstHole()
    local o, c = ns.db.opts, ns.db.convs.guild
    if o.gaps then return end
    local heard = c and LastWords(c.msgs)
    o.gaps, o.hole, o.read = {}, heard and c.msgs[1].t or 0, heard and heard + 1 or time()
end

-- Which of the server's messages have come as chat too, at the ends of a hole: pairs of one author, the closest first.
local function Heard(list, msgs, skew)
    local found, heard, used = {}, {}, {}
    local at = 1
    for i, info in ipairs(list) do
        local t = info.messageId.epoch / 1e6 - skew
        local name = info.author and (info.author.isSelf and ns.me or ns.Key(info.author.name))
        while msgs[at] and msgs[at].t < t - EDGE do at = at + 1 end
        local j = at
        while msgs[j] and msgs[j].t <= t + EDGE do
            -- An author the game does not know any more may be anybody who fits.
            if msgs[j].a and (msgs[j].a == name or not name) and not msgs[j].k then
                found[#found + 1] = { math.abs(msgs[j].t - t) + (name and 0 or 0.5), i, j }
            end
            j = j + 1
        end
    end
    table.sort(found, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        if a[2] ~= b[2] then return a[2] < b[2] end
        return a[3] < b[3]
    end)
    for _, p in ipairs(found) do
        if not heard[p[2]] and not used[p[3]] then heard[p[2]], used[p[3]] = true, true end
    end
    return heard
end

-- "whole": the server has no more for us. Otherwise what came is shown, and the rest is still waited for.
local function Import(list, whole)
    local o, c = ns.db.opts, ns.Conv("guild")
    local msgs, skew = c.msgs, GetServerTime() - time()
    local unread = c.fresh and msgs[#msgs - c.fresh + 1] -- the first message not read before
    local first, talk, added = nil, 0, 0
    local have, heard = {}, Heard(list, msgs, skew)
    for _, m in ipairs(msgs) do if m.k then have[m.k] = true end end
    for _, m in ipairs(kept) do have[m.k] = true end
    local function InHole(t)
        for _, h in ipairs(o.gaps) do if t >= h[1] - EDGE and t <= h[2] + EDGE then return true end end
    end
    for i, info in ipairs(list) do
        local t = math.floor(info.messageId.epoch / 1e6) - skew
        local id = info.messageId.epoch .. "/" .. info.messageId.position
        local text, who = info.content, info.author or {}
        if not info.destroyed and not have[id] and not heard[i] and InHole(t) and type(text) == "string" and text ~= "" then
            local out = who.isSelf
            local name = out and ns.me or ns.Key(who.name)
            if not name or name:find("|", 1, true) then name = "?" end -- the game may not know somebody who has left
            if who.guid and name ~= "?" then
                local _, class = GetPlayerInfoByGUID(who.guid)
                ns.Learn(name, class, who.level)
            end
            local m = { a = name, addr = not out and name ~= "?" and who.name or nil, out = out or nil, x = text, t = t, k = id }
            if t <= (c.oldTo or 0) then
                kept[#kept + 1] = m
            else
                local at = #msgs + 1
                while at > 1 and msgs[at - 1].t > t do at = at - 1 end
                table.insert(msgs, at, m)
                added = added + 1
                if not out and t >= o.read then
                    talk = talk + 1
                    if not first or t < first.t then first = m end
                end
            end
        end
    end
    o.missed = ("%d of %d%s"):format(added, #list, whole and "" or ", not all")
    if whole then -- what the server no longer gives is not looked for again
        local oldest = list[1] and math.floor(list[1].messageId.epoch / 1e6) - skew or time()
        for i = #o.gaps, 1, -1 do
            local h = o.gaps[i]
            h[1] = math.max(h[1], oldest)
            if h[2] < h[1] - EDGE then table.remove(o.gaps, i) end
        end
        job, wanted = nil, nil
    end
    if added == 0 then return end
    c.last = math.max(c.last, msgs[#msgs].t)
    if first or unread then
        for i, m in ipairs(msgs) do
            if m == first or m == unread then
                c.fresh = #msgs - i + 1
                break
            end
        end
    end
    local compact = ns.Compact()
    local seen = first and compact and ns.IsReading(c) -- drawn in the feed at once: the line is enough
    if first and not seen and ns.Opt(c, "count") then c.unread = c.unread + talk end
    local mark = first and c.fresh and (not compact or o.only) and ns.active == c.id and msgs[#msgs - c.fresh + 1]
    if first and compact and not o.only then mark = ns.FeedMark() end
    if mark then ns.mark, ns.toMark = mark, true end
    if seen then c.fresh = nil end
    if compact then ns.RefillFeed() end
    ns.Changed(c)
end

-- One look at what the game has downloaded: takes the messages, or asks for more of them and waits for the answer.
-- "last": no more waiting: what there is is taken, and the rest is tried again another time.
local function Look(last)
    if job.waiting and not last then return end
    local o, club = ns.db.opts, C_Club.GetGuildClubId()
    if not club then return end
    if o.club and o.club ~= club then o.gaps = {} end -- another guild: its earlier talk was not missed
    o.club = club
    local stream
    for _, s in ipairs(C_Club.GetStreams(club) or {}) do
        if s.streamType == Enum.ClubStreamType.Guild then stream = s.streamId end
    end
    if not stream then return end
    job.club, job.stream = club, stream
    if not C_Club.IsSubscribedToStream(club, stream) then return C_Club.FocusStream(club, stream) end
    local from = math.huge
    for _, h in ipairs(o.gaps) do from = math.min(from, h[1]) end
    local limit = from == 0 and PAGE or LIMIT -- the first run
    while true do
        local ranges = C_Club.GetMessageRanges(club, stream)
        local range = ranges and ranges[#ranges]
        local oldest, newest = range and range.oldestMessageId, range and range.newestMessageId
        if range and (newest.epoch < oldest.epoch or newest.epoch == oldest.epoch and newest.position < oldest.position) then oldest = nil end
        local key = oldest and oldest.epoch .. "/" .. oldest.position or ""
        local list = oldest and C_Club.GetMessagesBefore(club, stream, newest, limit) or {}
        local whole = oldest and (#list >= limit or oldest.epoch / 1e6 - (GetServerTime() - time()) < from - EDGE or C_Club.IsBeginningOfStream(club, stream, oldest))
        if whole or job.pages >= PAGES then return Import(list, true) end
        if last then return Import(list) end
        if job.asked == key then -- an answer with nothing new; the right one may still come
            job.waiting = true
            return Import(list)
        end
        job.asked = key
        if not C_Club.RequestMoreMessagesBefore(club, stream, oldest, PAGE) then
            job.waiting = true
            return
        end
        job.pages = job.pages + 1 -- the game had them already
    end
end

-- An error of the game's functions stays inside: it is tried again another time.
local function Try(last)
    if not job or ns.Locked() then return end
    local ok, err = pcall(Look, last)
    if not ok then ns.db.opts.missed = "error: " .. tostring(err):sub(1, 200) end -- for a report about a problem
end
function ns.LookForMissed() Try() end

function ns.MissedCame(club, stream)
    if not job or not job.waiting or club ~= job.club or stream ~= job.stream then return end
    job.waiting, job.pages = nil, job.pages + 1
    Try()
end

-- The addon hears the chat again.
function ns.CatchUp()
    if job or ns.Locked() then return end
    FirstHole()
    local o = ns.db.opts
    if o.hole then
        o.gaps[#o.gaps + 1] = { o.hole, time() }
        if #o.gaps > 500 then table.remove(o.gaps, 1) end
        o.hole, wanted = nil, true
    end
    if not wanted then return end
    job = { pages = 0 }
    local mine = job
    for _, s in ipairs({ 2, 5, 10, 20 }) do C_Timer.After(s, function() if job == mine then Try() end end) end
    C_Timer.After(40, function()
        if job ~= mine or ns.Locked() then return end
        if not IsInGuild() then o.gaps, wanted = {}, nil else Try(true) end -- before one joins a guild nothing is missed
        if job == mine then job = nil end -- asked again at the next loading screen
    end)
end
