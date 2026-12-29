-- The spam filter of the game's own channels (General, Trade and the like). What it hides is kept until logout
-- and can be brought back by a click on the chat's header.
local _, ns = ...

local AGAIN, KEEP = 300, 50 -- seconds a repeat stays hidden; messages kept per channel
local seen, caught = {}, {}

local function Set(words)
    local set = {}
    for word in words:gmatch("%S+") do set[word] = true end
    return set
end

-- A message as words. Links become "item" (an item may be called anything), signs that end a thought become ".".
local function Words(text)
    text = ns.Lower(ns.Bare({ x = (text:gsub("|H.-|h.-|h", " item ")) })):gsub("{%w+}", " ")
    local list = {}
    for word in text:gsub("[.,;!?]+", " . "):gsub("[^%w%s.\128-\255]+", " "):gmatch("%S+") do list[#list + 1] = word end
    return list
end

local SELL = Set("wts sell selling cheap продам продаю продаж продажа дешево дёшево")
local BUY = Set("wtb lf lfm lfg lfb need looking buying шукаю куплю потрібен потрібна треба ищу нужен нужна")
local BOOST = Set("boost boosts boosting carry carries powerlevel powerlevels powerleveling powerlvl буст бусти бусты бусту буста прокачка прокачку")
local BREAK = Set(". item will not no для for не без")
-- After "WTS gold" comes one of these or nothing; "WTS gold bar" sells a thing.
local AFTER = Set(". cheap fast safe instant delivery whisper pst w me now best www дешево дёшево швидко быстро")

local function IsBoost(w, i)
    return BOOST[w[i]] or w[i] == "power" and (w[i + 1] == "leveling" or w[i + 1] == "level" or w[i + 1] == "lvl")
end

local function IsAd(text)
    local w, low = Words(text), ns.Lower((text:gsub("|H.-|h.-|h", " ")))
    local boost, gold, buyer, price = false, false, false, false
    for i, word in ipairs(w) do
        gold = gold or word == "gold" or word:find("^голд") ~= nil
        boost = boost or IsBoost(w, i) and not BREAK[w[i - 1] or ""]
        buyer = buyer or BUY[word]
        price = price or word:find("^%d+g$") ~= nil or word:find("^%d+$") and (w[i + 1] == "g" or w[i + 1] == "gold")
        if SELL[word] then
            for k = i + 1, math.min(i + 3, #w) do -- "WTS Deadmines boost"
                if BREAK[w[k]] then break end
                if IsBoost(w, k) then return true end
            end
            local k = i + 1
            while w[k] and w[k]:find("^%d+k?$") do k = k + 1 end -- "WTS 1000 gold"
            if w[k] and (w[k]:find("^голд") or w[k] == "gold" and (not w[k + 1] or AFTER[w[k + 1]])) then return true end
        end
    end
    -- Real money, a shop's own address, or a boost with a price from someone who is not looking for one.
    if (gold or boost) and (low:find("%$") or low:find("€", 1, true) or low:find("£", 1, true) or low:find("₴", 1, true) or low:find("paypal", 1, true)) then return true end
    for host in low:gmatch("[%w%-%.]+%.%a%a+") do
        if host:find("gold", 1, true) or host:find("boost", 1, true) then return true end
    end
    return boost and price and not buyer
end

local function IsRepeat(c, name, text)
    local now, said = GetTime(), seen[c.id] or {}
    seen[c.id] = said
    local words = Words(text)
    local line = table.concat(words, " "):gsub(" ?%.", "")
    -- Short answers ("yes", "where?") are talk, not advertising.
    if #words < 2 or #line:gsub("[\128-\191]", "") < 8 then return false end
    local key = name .. "/" .. line
    if said[key] and now - said[key] < AGAIN then return true end
    said[key] = now
    said.n = (said.n or 0) + 1
    if said.n > 500 then
        said.n = 0
        for k, t in pairs(said) do if k ~= "n" and now - t >= AGAIN then said[k] = nil end end
    end
    return false
end

function ns.IsSpam(c, name, text)
    if not ns.GameChannel(c) or ns.Relation(name) ~= "other" or ns.NamesMe(text) then return false end
    if ns.IsHidden(text) then return false end -- hidden by the game: the same words for any text
    return ns.Opt(c, "ads") and IsAd(text) or ns.Opt(c, "repeats") and IsRepeat(c, name, text)
end

function ns.Catch(c, m)
    m.t = time()
    local list = caught[c.id] or {}
    caught[c.id] = list
    list[#list + 1] = m
    if #list > KEEP then table.remove(list, 1) end
    ns.Changed(c)
end

function ns.Caught(c) return #(caught[c.id] or {}) end

-- Each hidden message goes back to its own place by time.
function ns.ShowCaught(c)
    if ns.Caught(c) == 0 then return end
    local msgs = c.msgs
    for _, m in ipairs(caught[c.id]) do
        local at = #msgs + 1
        while at > 1 and msgs[at - 1].t > m.t do at = at - 1 end
        if c.fresh and at > #msgs - c.fresh + 1 then c.fresh = c.fresh + 1 end
        table.insert(msgs, at, m)
    end
    while #msgs > ns.MAX_HISTORY do table.remove(msgs, 1) end
    caught[c.id] = nil
    ns.RefillFeed()
    ns.Changed(c)
end
