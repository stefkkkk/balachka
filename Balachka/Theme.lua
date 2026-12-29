-- Every colour, font and size of the addon lives here, in two themes. The Warcraft one takes the art and the font from the game itself.
local _, ns = ...

local MEDIA = "Interface\\AddOns\\Balachka\\Media\\"
ns.MEDIA = MEDIA

local PLEX = {
    regular = MEDIA .. "IBMPlexSans-Regular.ttf",
    medium = MEDIA .. "IBMPlexSans-Medium.ttf",
    semibold = MEDIA .. "IBMPlexSans-SemiBold.ttf",
}
ns.font = { regular = PLEX.regular, medium = PLEX.medium, semibold = PLEX.semibold } -- by weight, in the theme in use

-- Low-saturation dark themes: nothing is pure white, pure black or fully saturated.
local THEMES = {
    calm = {
        window = { 0.106, 0.118, 0.137 },
        sidebar = { 0.086, 0.096, 0.112 },
        line = { 0.180, 0.196, 0.224 },
        hover = { 0.137, 0.153, 0.176 },
        active = { 0.173, 0.204, 0.227 },
        input = { 0.141, 0.157, 0.180 },
        bubble = { 0.153, 0.169, 0.196 },
        bubbleOut = { 0.169, 0.259, 0.247 },
        head = { 0.592, 0.624, 0.671 }, -- headings
        text = { 0.851, 0.863, 0.882 },
        muted = { 0.592, 0.624, 0.671 },
        quote = { 0.690, 0.718, 0.757 }, -- muted text that also stands on one's own bubble
        accent = { 0.494, 0.722, 0.678 },
        onAccent = { 0.071, 0.110, 0.102 },
        -- who is speaking
        guild = { 0.525, 0.804, 0.565 },
        friend = { 0.784, 0.671, 0.949 },
        mention = { 0.965, 0.627, 0.533 }, -- "@all", "@me", replies to me
        bubblePing = { 0.243, 0.180, 0.176 },
        other = { 0.902, 0.769, 0.541 },
        link = { 0.545, 0.733, 0.859 },
        frame = { 0.180, 0.196, 0.224 },
    },
    -- The game's own windows: stone, the gold frame, tooltip borders, Friz Quadrata. All the art is the client's,
    -- named by its path; the colours are what text stands on.
    warcraft = {
        window = { 0.155, 0.140, 0.125 },
        sidebar = { 0.070, 0.070, 0.070 },
        line = { 0.420, 0.330, 0.160 },
        hover = { 0.200, 0.165, 0.080 },
        active = { 0.080, 0.075, 0.090 },
        input = { 0.050, 0.050, 0.055 },
        bubble = { 0.065, 0.065, 0.100 },
        bubbleOut = { 0.170, 0.115, 0.030 },
        head = { 1.000, 0.820, 0.000 }, -- headings
        text = { 0.960, 0.945, 0.910 },
        muted = { 0.720, 0.680, 0.600 },
        quote = { 0.800, 0.765, 0.690 },
        accent = { 1.000, 0.820, 0.000 }, -- the gold of the game's headings
        onAccent = { 0.100, 0.070, 0.000 },
        guild = { 0.350, 0.950, 0.350 },
        friend = { 1.000, 0.600, 1.000 },
        mention = { 1.000, 0.580, 0.300 },
        bubblePing = { 0.220, 0.050, 0.035 },
        other = { 0.980, 0.780, 0.450 },
        link = { 0.440, 0.800, 1.000 },
    },
}
ns.THEMES = { { "calm", "Calm" }, { "warcraft", "Warcraft" } }

local ART = {
    stone = "Interface\\FrameGeneral\\UI-Background-Rock",
    marble = "Interface\\FrameGeneral\\UI-Background-Marble",
    row = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar",
    gold = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
    tip = "Interface\\Tooltips\\UI-Tooltip-Border",
    plate = "Interface\\DialogFrame\\UI-DialogBox-Gold-Header",
    classes = "Interface\\TargetingFrame\\UI-Classes-Circles",
    font = "Fonts\\FRIZQT___CYR.TTF", -- Latin and Cyrillic
    -- round and square buttons with wide empty edges, hence drawn larger than our icons
    icons = { close = "Interface\\Buttons\\UI-Panel-MinimizeButton-Up", minus = "Interface\\Buttons\\UI-Panel-HideButton-Up", down = "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up" },
}
ns.ART = ART

-- The colours in use. The tables stay the same when the theme changes, only the numbers in them do.
ns.color = {}
for name, c in pairs(THEMES.calm) do ns.color[name] = { c[1], c[2], c[3] } end

function ns.Theme() return THEMES[ns.settings and ns.settings.theme or ""] and ns.settings.theme or "calm" end
function ns.IsArt() return ns.Theme() == "warcraft" end

-- Just after the start of the game the addon's font files may not be loaded yet: SetFont then sets nothing, and a text
-- without a font is an error. A font of the game stands in, and ours is tried again every second for a while.
local late, tries, waiting = {}, 0, false
local function Set(obj, file, size)
    local ok, set = pcall(obj.SetFont, obj, file, size, "")
    return ok and set ~= false and obj:GetFont() ~= nil
end
local function Retry()
    waiting, tries = false, tries + 1
    local list = late
    late = {}
    for obj in pairs(list) do ns.SetFont(obj, obj.fontWeight, obj.fontSize) end
    if next(late) == nil then tries = 0 end
    ns.Redraw()
end

-- Every font of the addon is set here: the size is remembered, as the client may not know it yet.
function ns.SetFont(obj, weight, size)
    obj.fontWeight, obj.fontSize = weight, size
    late[obj] = nil
    if Set(obj, ns.font[weight], size) then return end
    if not Set(obj, ART.font, size) then obj:SetFontObject(GameFontNormal) end
    late[obj] = true
    if waiting or tries >= 30 then return end
    waiting = true
    C_Timer.After(1, Retry)
end

-- What gets its look once, when it is made, is remembered here and dressed again with a new theme.
local dressed, frames = {}, {}

local function Tiled(tex, file)
    tex:SetTexture(file, "REPEAT", "REPEAT")
    tex:SetHorizTile(true)
    tex:SetVertTile(true)
end

local DRESS = {
    text = function(obj, c) obj:SetTextColor(c[1], c[2], c[3]) end,
    tint = function(obj, c) obj:SetVertexColor(c[1], c[2], c[3]) end, -- a texture of ours
    fill = function(obj, c) -- a plain rectangle
        obj:SetVertexColor(1, 1, 1)
        obj:SetColorTexture(c[1], c[2], c[3], 1)
    end,
    font = function(obj, weight)
        ns.SetFont(obj, weight, obj.fontSize)
        if not obj.keepShadow then
            local on = ns.IsArt() and 1 or 0 -- as the game writes on its windows
            obj:SetShadowOffset(on, -on)
            obj:SetShadowColor(0, 0, 0, on)
        end
    end,
}
-- Rectangles with the client's art in the Warcraft theme.
local function Background(name, shade)
    return function(obj, c)
        if not ns.IsArt() then
            obj:SetHorizTile(false)
            obj:SetVertTile(false)
            return DRESS.fill(obj, c)
        end
        Tiled(obj, ART[name])
        obj:SetVertexColor(shade, shade, shade)
    end
end
DRESS.stone, DRESS.marble = Background("stone", 0.75), Background("marble", 1)
function DRESS.row(obj, c)
    if not ns.IsArt() then return DRESS.fill(obj, c) end
    obj:SetTexture(ART.row)
    obj:SetVertexColor(0.62, 0.62, 0.62)
end

local function Dress(d) DRESS[d[2]](d[1], d[3]) end
local function Remember(obj, how, with)
    local d = { obj, how, with }
    dressed[#dressed + 1] = d
    Dress(d)
end

function ns.Paint(obj, how, color)
    Remember(obj, how, type(color) == "string" and ns.color[color] or color)
end

-- A text written before its font was ready stays empty on the screen, and the game does not draw it again while the
-- text is the same ("All" in the compact row). So each is given another size and text for a moment.
function ns.Redraw() -- under the chat lockdown too: only secret texts are left alone
    for _, d in ipairs(dressed) do
        local obj = d[1]
        if d[2] == "font" then
            Set(obj, (obj:GetFont()), obj.fontSize + 1)
            ns.SetFont(obj, obj.fontWeight, obj.fontSize)
            local text = obj:GetObjectType() == "FontString" and obj:GetText()
            if not ns.Secret(text) and text and text ~= "" then
                obj:SetText("")
                obj:SetText(text)
            end
        end
    end
    if ns.W.feed then ns.W.feed:Dirty() end
    ns.Changed()
end

-- For whatever has a font of its own: it is set now and with every change of the theme.
function ns.Font(obj, weight, size, keepShadow)
    obj.fontSize, obj.keepShadow = size, keepShadow
    Remember(obj, "font", weight)
end

function ns.ApplyTheme()
    for name, c in pairs(THEMES[ns.Theme()]) do
        local use = ns.color[name]
        use[1], use[2], use[3] = c[1], c[2], c[3]
    end
    for weight, file in pairs(PLEX) do ns.font[weight] = ns.IsArt() and ART.font or file end
    for _, f in ipairs(frames) do f:Dress() end
    for _, d in ipairs(dressed) do Dress(d) end -- after the plates: they get their colours here
end

function ns.SetTheme(theme)
    ns.settings.theme = theme
    ns.ApplyTheme()
    ns.DrawMark()
    ns.RefillFeed()
    ns.Changed()
end

-- A border from one of the client's edge files: eight pieces in a row, the top and the bottom one lying on their side.
-- They are drawn "out" beyond the region "to". The pieces belong to "parent", so they lie under its text.
local PIECE = { LEFT = 0, RIGHT = 1, TOP = 2, BOTTOM = 3, TOPLEFT = 4, TOPRIGHT = 5, BOTTOMLEFT = 6, BOTTOMRIGHT = 7 }
local function Edges(parent, to, file, size, out, layer)
    local list = {}
    for side, i in pairs(PIECE) do
        local t = parent:CreateTexture(nil, layer)
        t:SetTexture(file, "REPEAT", "REPEAT")
        list[side] = t
        if i > 3 then
            t:SetSize(size, size)
            t:SetPoint(side, to, side, side:find("LEFT") and -out or out, side:find("TOP") and out or -out)
            t:SetTexCoord(i / 8 + 0.0078, (i + 1) / 8 - 0.0078, 0.0625, 0.9375)
        end
    end
    for side, ends in pairs({ LEFT = { "TOPLEFT", "BOTTOMLEFT" }, RIGHT = { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        list[side]:SetPoint("TOPLEFT", list[ends[1]], "BOTTOMLEFT")
        list[side]:SetPoint("BOTTOMRIGHT", list[ends[2]], "TOPRIGHT")
    end
    for side, ends in pairs({ TOP = { "TOPLEFT", "TOPRIGHT" }, BOTTOM = { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
        list[side]:SetPoint("TOPLEFT", list[ends[1]], "TOPRIGHT")
        list[side]:SetPoint("BOTTOMRIGHT", list[ends[2]], "BOTTOMLEFT")
    end
    -- The pattern repeats along a side instead of being stretched.
    function list.Fit(w, h)
        local x, y = math.max(0.1, (w + out * 2) / size - 2), math.max(0.1, (h + out * 2) / size - 2)
        for side, long in pairs({ LEFT = y, RIGHT = y }) do
            local u = PIECE[side] / 8
            list[side]:SetTexCoord(u + 0.0078, u + 0.1172, 0, long)
        end
        for side, long in pairs({ TOP = x, BOTTOM = x }) do
            local u, v = PIECE[side] / 8 + 0.0078, PIECE[side] / 8 + 0.1172
            list[side]:SetTexCoord(u, long, v, long, u, 0, v, 0)
        end
    end
    list.Fit(size * 3, size * 3)
    return list
end

-- f:Dress() runs now and with every change of the theme.
function ns.OnTheme(f)
    frames[#frames + 1] = f
    f:Dress()
end

-- The name plate on the frame, as on the game's dialogs.
function ns.Plate(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()
    f:SetFrameLevel(parent:GetFrameLevel() + 21)
    function f:Dress()
        self:SetShown(ns.IsArt())
        if not ns.IsArt() or self.art then return end
        self.art = self:CreateTexture(nil, "BORDER")
        self.art:SetTexture(ART.plate)
        self.art:SetSize(300, 68)
        self.art:SetPoint("TOP", 0, 26)
        local name = ns.Text(self, 13, "semibold", "accent")
        name:SetPoint("CENTER", self.art, "CENTER", 0, 13)
        name:SetText("Balachka")
    end
    ns.OnTheme(f)
end

local function EachPiece(list, run) for side in pairs(PIECE) do run(list[side]) end end

-- The frame of a whole window, seen only in the Warcraft theme: "gold" as of the game's dialogs, "tip" as of a tooltip.
-- It takes no mouse. "to" is the window when the frame belongs to a part of it.
function ns.Border(parent, style, to)
    to = to or parent
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(to)
    f:SetFrameLevel(parent:GetFrameLevel() + 20)
    local gold = style == "gold"
    local list
    function f:Dress()
        if ns.IsArt() and not list then
            list = Edges(f, f, ART[style], gold and 32 or 16, gold and 9 or 4, "OVERLAY")
            if not gold then for side in pairs(PIECE) do list[side]:SetVertexColor(0.8, 0.72, 0.55) end end
            local function Fit() list.Fit(to:GetWidth(), to:GetHeight()) end
            to:HookScript("OnSizeChanged", Fit)
            if to:GetNumPoints() > 0 then Fit() end -- else the window gets its place, and with it a size, later
        end
        f:SetShown(ns.IsArt())
    end
    f:Dress()
    frames[#frames + 1] = f
    return f
end

local CLASS = {
    WARRIOR = { 0.78, 0.61, 0.43, "Warrior" },
    PALADIN = { 0.96, 0.55, 0.73, "Paladin" },
    HUNTER = { 0.67, 0.83, 0.45, "Hunter" },
    ROGUE = { 1.00, 0.96, 0.41, "Rogue" },
    PRIEST = { 0.90, 0.90, 0.90, "Priest" },
    SHAMAN = { 0.00, 0.44, 0.87, "Shaman" },
    MAGE = { 0.25, 0.78, 0.92, "Mage" },
    WARLOCK = { 0.53, 0.53, 0.93, "Warlock" },
    DRUID = { 1.00, 0.49, 0.04, "Druid" },
}
ns.CLASS = CLASS

-- The game's class hue, pulled halfway to the text colour so it does not glare; in the Warcraft theme almost as it is.
function ns.ClassColor(class, share)
    local c, t = CLASS[class or ""], ns.color.text
    if not c then return t[1], t[2], t[3] end
    local k = share or ns.IsArt() and 0.25 or 0.5
    return c[1] + (t[1] - c[1]) * k, c[2] + (t[2] - c[2]) * k, c[3] + (t[3] - c[3]) * k
end

-- The client's round class pictures: four in a row.
local CIRCLE = { WARRIOR = { 0, 0 }, MAGE = { 1, 0 }, ROGUE = { 2, 0 }, DRUID = { 3, 0 }, HUNTER = { 0, 1 }, SHAMAN = { 1, 1 }, PRIEST = { 2, 1 }, WARLOCK = { 3, 1 }, PALADIN = { 0, 2 } }
local CHANNEL = {
    guild = "INV_Shirt_GuildTabard_01", officer = "INV_BannerPVP_02", party = "INV_Misc_GroupLooking", raid = "INV_Misc_Head_Dragon_01",
    instance = "INV_Misc_Key_03", say = "Ability_Warrior_BattleShout", system = "Trade_Engineering", channel = "INV_Misc_Horn_01",
    General = "INV_Misc_Map_01", Trade = "INV_Misc_Coin_01", LookingForGroup = "INV_Misc_GroupNeedMore",
}
-- The round picture of a class and its part of the file.
function ns.ClassIcon(class)
    local at = CIRCLE[class or ""]
    if at then return ART.classes, at[1] * 0.2475 + 0.004, at[1] * 0.2475 + 0.244, at[2] * 0.25 + 0.004, at[2] * 0.25 + 0.246 end
end
-- Player-made channels share one picture: it does not tell which one it is.
function ns.OwnPicture(c) return CHANNEL[c.kind == "channel" and c.title or c.kind] ~= nil end
-- Picture and its part for a player or a channel, in both themes; nothing when the class is not known.
function ns.Portrait(class, channel)
    if channel then return "Interface\\Icons\\" .. (CHANNEL[channel.title] or CHANNEL[channel.kind] or CHANNEL.channel), 0.07, 0.93, 0.07, 0.93 end
    return ns.ClassIcon(class)
end
-- The same picture inside a text, before a name: "c" is a chat, or the name of a player.
function ns.Pic(c, size)
    local player = type(c) == "string" and c or ns.IsDialog(c) and c.title
    local known = player and ns.db.players[player]
    local file, left, right, top, bottom = ns.Portrait(known and known.class, not player and c or nil)
    if not file then return "" end
    local side = player and 256 or 64 -- of the file
    return ("|T%s:%d:%d:0:0:%d:%d:%d:%d:%d:%d|t "):format(file, size, size, side, side, left * side, right * side, top * side, bottom * side)
end

function ns.ClassName(class)
    return CLASS[class or ""] and ns.L[CLASS[class][4]] or nil
end

-- Each channel keeps one hue: fixed for the game's own kinds, picked by name for the rest.
local KIND = {
    guild = ns.color.guild, officer = { 0.42, 0.72, 0.66 }, party = { 0.52, 0.70, 0.95 }, raid = { 0.95, 0.62, 0.42 },
    instance = { 0.95, 0.62, 0.42 }, say = ns.color.other, system = ns.color.muted,
}
local HUES = { { 0.93, 0.60, 0.62 }, { 0.48, 0.77, 0.86 }, { 0.86, 0.78, 0.45 }, { 0.87, 0.60, 0.82 }, { 0.62, 0.68, 0.95 }, { 0.70, 0.80, 0.45 } }
function ns.ChannelColor(c)
    if KIND[c.kind] then return KIND[c.kind] end
    local sum = 0
    for i = 1, #c.title do sum = (sum * 7 + c.title:byte(i)) % 9973 end
    return HUES[sum % #HUES + 1]
end

function ns.Hex(c)
    return ("|cff%02x%02x%02x"):format(c[1] * 255 + 0.5, c[2] * 255 + 0.5, c[3] * 255 + 0.5)
end

-- The same colour for a picture inside text ("|T...|t").
function ns.IconHex(c) return ("%d:%d:%d"):format(c[1] * 255 + 0.5, c[2] * 255 + 0.5, c[3] * 255 + 0.5) end

function ns.Text(parent, size, weight, color, layer)
    local fs = parent:CreateFontString(nil, layer or "ARTWORK")
    ns.Font(fs, weight or "regular", size)
    ns.Paint(fs, "text", color or "text")
    fs:SetJustifyH("LEFT")
    return fs
end

function ns.Fill(parent, color, layer, art)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND")
    ns.Paint(tex, art or "fill", color)
    return tex
end

-- "skin": in the Warcraft theme it is a dark plate in a tooltip's border instead of rounded corners.
function ns.Rounded(parent, color, layer, skin)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND")
    local over = { BACKGROUND = "BORDER", BORDER = "ARTWORK", ARTWORK = "OVERLAY" }
    function tex.Dress()
        if skin and ns.IsArt() then
            tex:SetColorTexture(1, 1, 1, 1)
            tex.edges = tex.edges or Edges(parent, tex, ART.tip, 16, 3, over[layer or "BACKGROUND"])
        else
            tex:SetTexture(MEDIA .. "rounded.tga")
            tex:SetTextureSliceMargins(12, 12, 12, 12)
        end
        ns.Edge(tex, tex:IsShown())
    end
    tex:Dress()
    ns.Paint(tex, "tint", color)
    if skin then frames[#frames + 1] = tex end
    return tex
end

-- Shows or hides the border with its plate, and gives it a colour.
function ns.Edge(tex, on, color)
    if not tex.edges then return end
    EachPiece(tex.edges, function(t)
        t:SetShown(on and ns.IsArt())
        if color then t:SetVertexColor(color[1], color[2], color[3]) end
    end)
end

function ns.IconButton(parent, icon, size, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size + 10, size + 10)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("CENTER")
    local m, t = ns.color.muted, ns.color.text
    local art = ART.icons[icon] -- a ready button of the client: it keeps its own colours
    local function Light(c)
        if ns.IsArt() then
            local on = c == t
            if art then c = on and { 1, 1, 1 } or { 0.88, 0.88, 0.88 } else c = on and { 1, 0.9, 0.5 } or { 0.85, 0.7, 0.3 } end
        end
        tex:SetVertexColor(c[1], c[2], c[3])
    end
    function b:Dress()
        local on = art and ns.IsArt()
        tex:SetTexture(on and art or MEDIA .. icon .. ".tga")
        tex:SetSize(on and 16 + size or size, on and 16 + size or size)
        Light(m)
    end
    b:Dress()
    frames[#frames + 1] = b
    b.icon = tex
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        Light(t)
        if tip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(ns.L[tip])
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        Light(m)
        GameTooltip:Hide()
    end)
    return b
end
