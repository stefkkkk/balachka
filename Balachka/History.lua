-- The long history: older messages are kept packed. And what the guild wrote while nobody listened, taken from the server.
local _, ns = ...

local BLOCK, BLOCKS = 200, 9 -- messages in a packed block, blocks per chat: about 2000 messages with the unpacked ones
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

-- Keeps 200 to 399 messages as they are. Those not read yet are not packed, or the place of reading would be lost.
function ns.Trim(c)
    local msgs = c.msgs
    if #msgs < 2 * BLOCK then return end
    if c.kind ~= "system" then DropLines(c) end
    while #msgs >= 2 * BLOCK and (#msgs - BLOCK >= (c.fresh or 0) or #msgs >= ns.MAX_HISTORY) do
        local list, n = {}, #msgs
        for i = 1, n do
            if i <= BLOCK then list[i] = msgs[i] end
            msgs[i] = msgs[i + BLOCK]
        end
        if c.fresh then c.fresh = math.min(c.fresh, #msgs) end
        local s = c.kind ~= "system" and Pack(list)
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
local PAGE, PAGES, EDGE = 100, 5, 5 -- messages asked for at once, times, seconds of doubt at the ends of the gap
local job, resumed

function ns.OpenGap()
    ns.db.opts.gap = ns.db.opts.gap or time()
    job, resumed = nil, nil
end

-- The first run, or an update from a version that did not note the time.
function ns.FirstGap()
    if ns.db.opts.gap then return end
    local c = ns.db.convs.guild
    local m = c and c.msgs[#c.msgs]
    ns.db.opts.gap = m and m.t + EDGE + 1 or 0
end

local function Finish(note)
    ns.db.opts.gap, job, resumed = nil, nil, nil
    ns.db.opts.missed = note -- for a report about a problem
end

local function Import(list)
    local c, from, to = ns.Conv("guild"), ns.db.opts.gap, resumed
    local msgs, skew = c.msgs, GetServerTime() - time()
    local unread = c.fresh and msgs[#msgs - c.fresh + 1] -- the first message not read before
    local first, talk, added, skipped = nil, 0, 0, 0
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
                    if m.ping and from > 0 then c[m.ping] = (c[m.ping] or 0) + 1 end
                end
            end
        end
    end
    Finish(("+%d -%d"):format(added, skipped))
    if added == 0 then return end
    c.last = math.max(c.last, msgs[#msgs].t)
    if from > 0 and first then
        for i, m in ipairs(msgs) do
            if m == first or m == unread then
                c.fresh = #msgs - i + 1
                break
            end
        end
    end
    if from > 0 and ns.Opt(c, "count") then c.unread = c.unread + talk end
    if c.fresh and ns.active == c.id and (not ns.Compact() or ns.db.opts.only) then
        ns.mark = msgs[#msgs - c.fresh + 1]
        ns.toMark = true
    elseif c.fresh and ns.Compact() and not ns.db.opts.only then
        ns.mark = ns.FeedMark()
        ns.toMark = ns.mark ~= nil
    end
    ns.Trim(c)
    ns.RefillFeed()
    ns.Changed(c)
end

local function Epoch(id) return id.epoch / 1e6 - (GetServerTime() - time()) end

-- One look at what the game has downloaded: takes the messages, or asks for more of them and waits.
local function Look(last)
    local club = C_Club.GetGuildClubId()
    if not club then return end
    local stream
    for _, s in ipairs(C_Club.GetStreams(club) or {}) do
        if s.streamType == Enum.ClubStreamType.Guild then stream = s.streamId end
    end
    if not stream then return end
    if not C_Club.IsSubscribedToStream(club, stream) then
        C_Club.FocusStream(club, stream)
        if not last then return end
    end
    for _ = 1, PAGES + 1 do
        local ranges = C_Club.GetMessageRanges(club, stream)
        local range = ranges and ranges[#ranges]
        if range and (range.newestMessageId.epoch < range.oldestMessageId.epoch) then range = nil end
        local oldest = range and range.oldestMessageId
        local whole = oldest and (Epoch(oldest) < ns.db.opts.gap - EDGE or C_Club.IsBeginningOfStream(club, stream, oldest))
        local pages = ns.db.opts.gap > 0 and PAGES or 1
        if whole or last or job.pages >= pages and oldest then
            if range then Import(C_Club.GetMessagesBefore(club, stream, range.newestMessageId, pages * PAGE)) end
            return
        end
        local key = oldest and oldest.epoch or 0
        if job.asked == key then return end -- the answer is on its way
        job.asked, job.pages = key, job.pages + 1
        if not C_Club.RequestMoreMessagesBefore(club, stream, oldest, PAGE) then return end
        job.asked = nil
    end
end

function ns.LookForMissed()
    if not job or ns.Locked() then return end
    local mine = job
    local ok, err = pcall(Look)
    if not ok and job == mine then Finish("error: " .. tostring(err):sub(1, 200)) end
end

function ns.CatchUp()
    if job or not ns.db.opts.gap or ns.Locked() or not IsInGuild() then return end
    resumed = resumed or time()
    job = { pages = 0 }
    local mine = job
    for _, s in ipairs({ 2, 5, 10, 20 }) do C_Timer.After(s, function() if job == mine then ns.LookForMissed() end end) end
    C_Timer.After(40, function() -- no whole answer: what has come is taken, the rest waits for the next loading screen
        if job ~= mine or ns.Locked() then return end
        local ok, err = pcall(Look, true)
        if not ok and job == mine then return Finish("error: " .. tostring(err):sub(1, 200)) end
        if job == mine then job = nil end
    end)
end
