-- The long history: older messages are kept packed. And what the guild wrote while nobody listened, taken from the server.
local _, ns = ...

local BLOCK, BLOCKS = 200, 9 -- messages in a packed block, blocks per chat: about 2000 messages with the unpacked ones
local EDGE = 5 -- seconds of doubt at the ends of the time the guild was not heard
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
    local list = ns.Unpack(c.old[older.left]) or {} -- a damaged block is skipped, the ones before it stay
    older.left = older.left - 1
    for _, m in ipairs(list) do m.old = true end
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
function ns.LastWords(msgs)
    for i = #msgs, 1, -1 do if msgs[i].a then return msgs[i].t end end
end

-- Keeps 200 to 399 messages as they are. Those not read yet are not packed up to MAX_HISTORY of them, or the place of
-- reading would be lost. When the client cannot pack, the old ones go only beyond that number.
local broken
function ns.Trim(c)
    local msgs = c.msgs
    if #msgs < 2 * BLOCK then return end
    if c.kind ~= "system" then DropLines(c) end
    while #msgs >= 2 * BLOCK and (#msgs - BLOCK >= (c.fresh or 0) or #msgs >= ns.MAX_HISTORY) do
        local list, n, s = {}, #msgs, nil
        for i = 1, BLOCK do list[i] = msgs[i] end
        if c.kind ~= "system" then
            s = not broken and Pack(list)
            broken = not s
            if not s and n < ns.MAX_HISTORY then return end
        end
        for i = 1, n do msgs[i] = msgs[i + BLOCK] end
        if c.fresh and c.fresh > #msgs then
            c.fresh = #msgs
            c.unread = math.min(c.unread, c.fresh)
        end
        -- What was missed before these messages can no longer be put in its place.
        local gap = c.kind == "guild" and ns.db.opts.gap
        local heard = gap and ns.LastWords(list)
        if heard and heard > gap then ns.db.opts.gap = heard + EDGE + 1 end
        if s then
            c.old = c.old or {}
            -- The chat may be open and scrolled up to these very messages: they stay in sight.
            ns.Older(c)
            if ns.active == c.id and (ns.Compact() or not ns.W.frame:IsShown() or ns.W.AtBottom()) then
                older = nil
            elseif ns.active == c.id then
                older = older or { c = c, list = {}, left = #c.old }
                for _, m in ipairs(list) do
                    m.old = true
                    older.list[#older.list + 1] = m
                end
            end
            c.old[#c.old + 1] = s
            if #c.old > BLOCKS then
                table.remove(c.old, 1)
                if older then older.left = math.max(0, older.left - 1) end
            end
        end
    end
end

-- Missed guild messages -------------------------------------------------------------------

-- The game gives an addon no chat while it is not running, and none it can read during the chat lockdown.
-- The server keeps the guild's messages, the game's own guild window shows them. db.opts.gap is the time
-- from which they are missing here; it stays until they are taken.
local PAGE, PAGES = 100, 5 -- messages asked for at once, times
local job, resumed

function ns.OpenGap()
    ns.db.opts.gap = ns.db.opts.gap or time()
    job, resumed = nil, nil
end

-- The first run, or an update from a version that did not note the time.
function ns.FirstGap()
    if ns.db.opts.gap then return end
    local c = ns.db.convs.guild
    local heard = c and ns.LastWords(c.msgs)
    ns.db.opts.gap = heard and heard + EDGE + 1 or 0
end

local function Finish(note)
    ns.db.opts.gap, job, resumed = nil, nil, nil
    ns.db.opts.missed = note -- for a report about a problem
end

local function Import(list)
    local c, from, to = ns.Conv("guild"), ns.db.opts.gap, resumed
    local msgs, skew = c.msgs, GetServerTime() - time()
    local unread = c.fresh and msgs[#msgs - c.fresh + 1] -- the first message not read before
    local first, talk, calls, added, skipped = nil, 0, 0, 0, 0
    local used = {}
    local function Known(name, text, t)
        local hash = ns.Hash(text)
        for i = #msgs, 1, -1 do
            local m = msgs[i]
            if m.t < t - 15 then return false end
            if m.t <= t + 15 and m.a == name and m.x and not used[m] and (m.h or ns.Hash(m.x)) == hash then
                used[m] = true
                return true
            end
        end
    end
    for _, info in ipairs(list) do
        local t = math.floor(info.messageId.epoch / 1e6) - skew
        if not info.destroyed and t >= from - EDGE and t <= to + EDGE then
            local text, who = info.content, info.author
            local out = who.isSelf
            local name = out and ns.me or ns.Key(who.name)
            -- "|K" hides a text that only this session of the game can show: there is nothing to keep.
            if not name or type(text) ~= "string" or text == "" or text:find("|K", 1, true) or name:find("|", 1, true) then
                skipped = skipped + 1
            elseif not Known(name, text, t) then
                if who.guid then
                    local _, class = GetPlayerInfoByGUID(who.guid)
                    ns.Learn(name, class, who.level)
                end
                local m = { a = name, addr = not out and who.name or nil, out = out or nil, x = text, t = t, ping = not out and ns.PingKind(c, text) or nil }
                local at = #msgs + 1
                while at > 1 and msgs[at - 1].t > t do at = at - 1 end
                table.insert(msgs, at, m)
                used[m] = true
                added = added + 1
                if not out and (not first or t < first.t) then first = m end
                if not out then
                    talk = talk + 1
                    if m.ping and from > 0 then c[m.ping], calls = (c[m.ping] or 0) + 1, calls + 1 end
                end
            end
        end
    end
    Finish(("+%d -%d"):format(added, skipped))
    if added == 0 then return end
    c.last = math.max(c.last, msgs[#msgs].t)
    if from == 0 then first = nil end
    if first or unread then
        for i, m in ipairs(msgs) do
            if m == first or m == unread then
                c.fresh = #msgs - i + 1
                break
            end
        end
    end
    local compact, pings = ns.Compact(), first and calls or 0
    local seen = first and compact and ns.IsReading(c) -- drawn in the feed at once: the line is enough, only calls stay counted
    if first and ns.Opt(c, "count") then c.unread = c.unread + (seen and pings or talk) end
    local mark = first and c.fresh and (not compact or ns.db.opts.only) and ns.active == c.id and msgs[#msgs - c.fresh + 1]
    if first and compact and not ns.db.opts.only then mark = ns.FeedMark() end
    if mark then ns.mark, ns.toMark = mark, true end
    if seen then c.fresh = nil end
    ns.Trim(c)
    if compact then ns.RefillFeed() end
    ns.Changed(c)
end

local function Epoch(id) return id.epoch / 1e6 - (GetServerTime() - time()) end

-- One look at what the game has downloaded: takes the messages, or asks for more of them and waits for the answer.
-- "last": no more waiting. With no answer at all nothing is taken, and the gap stays for another time.
local function Look(last)
    if job.waiting and not last then return end
    local club = C_Club.GetGuildClubId()
    if not club then return end
    local stream
    for _, s in ipairs(C_Club.GetStreams(club) or {}) do
        if s.streamType == Enum.ClubStreamType.Guild then stream = s.streamId end
    end
    if not stream then return end
    job.club, job.stream = club, stream
    if not C_Club.IsSubscribedToStream(club, stream) then return C_Club.FocusStream(club, stream) end
    local pages = ns.db.opts.gap > 0 and PAGES or 1
    while true do
        local ranges = C_Club.GetMessageRanges(club, stream)
        local range = ranges and ranges[#ranges]
        local oldest, newest = range and range.oldestMessageId, range and range.newestMessageId
        if range and (newest.epoch < oldest.epoch or newest.epoch == oldest.epoch and newest.position < oldest.position) then oldest = nil end
        local key = oldest and oldest.epoch .. "/" .. oldest.position or ""
        local whole = oldest and (Epoch(oldest) < ns.db.opts.gap - EDGE or C_Club.IsBeginningOfStream(club, stream, oldest))
        if whole or job.pages >= pages or job.pages > 0 and (last or job.asked == key) then
            return Import(oldest and C_Club.GetMessagesBefore(club, stream, newest, pages * PAGE) or {})
        end
        if last then return end
        job.asked = key
        if not C_Club.RequestMoreMessagesBefore(club, stream, oldest, PAGE) then
            job.waiting = true
            return
        end
        job.pages = job.pages + 1 -- the game had them already
    end
end

-- An error of the game's functions stays inside: the gap waits for another try.
local function Try(last)
    if not job or ns.Locked() then return end
    local ok, err = pcall(Look, last)
    if not ok then ns.db.opts.missed = "error: " .. tostring(err):sub(1, 200) end
end
function ns.LookForMissed() Try() end

function ns.MissedCame(club, stream)
    if not job or not job.waiting or club ~= job.club or stream ~= job.stream then return end
    job.waiting, job.pages = nil, job.pages + 1
    Try()
end

function ns.CatchUp()
    if job or not ns.db.opts.gap or ns.Locked() then return end
    resumed = resumed or time()
    job = { pages = 0 }
    local mine = job
    for _, s in ipairs({ 2, 5, 10, 20 }) do C_Timer.After(s, function() if job == mine then Try() end end) end
    C_Timer.After(40, function()
        if job ~= mine or ns.Locked() then return end
        if not IsInGuild() then return Finish("no guild") end -- what a guild wrote before one joins it is not missed
        Try(true)
        if job == mine then job = nil end -- asked again at the next loading screen
    end)
end
