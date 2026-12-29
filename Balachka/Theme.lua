-- Every colour, font and size of the addon lives here.
local _, ns = ...

local MEDIA = "Interface\\AddOns\\Balachka\\Media\\"
ns.MEDIA = MEDIA

ns.font = {
    regular = MEDIA .. "IBMPlexSans-Regular.ttf",
    medium = MEDIA .. "IBMPlexSans-Medium.ttf",
    semibold = MEDIA .. "IBMPlexSans-SemiBold.ttf",
}

-- Low-saturation dark theme: nothing is pure white, pure black or fully saturated.
ns.color = {
    window = { 0.106, 0.118, 0.137 },
    sidebar = { 0.086, 0.096, 0.112 },
    line = { 0.180, 0.196, 0.224 },
    hover = { 0.137, 0.153, 0.176 },
    active = { 0.173, 0.204, 0.227 },
    input = { 0.141, 0.157, 0.180 },
    bubble = { 0.153, 0.169, 0.196 },
    bubbleOut = { 0.169, 0.259, 0.247 },
    text = { 0.851, 0.863, 0.882 },
    muted = { 0.592, 0.624, 0.671 },
    quote = { 0.690, 0.718, 0.757 }, -- muted text that also stands on the green bubble
    accent = { 0.494, 0.722, 0.678 },
    onAccent = { 0.071, 0.110, 0.102 },
    -- who is speaking
    guild = { 0.525, 0.804, 0.565 },
    friend = { 0.784, 0.671, 0.949 },
    mention = { 0.965, 0.627, 0.533 }, -- "@all", "@me", replies to me
    bubblePing = { 0.243, 0.180, 0.176 },
    other = { 0.902, 0.769, 0.541 },
    link = { 0.545, 0.733, 0.859 },
}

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

-- The game's class hue, pulled halfway to the text colour so it does not glare.
function ns.ClassColor(class)
    local c, t = CLASS[class or ""], ns.color.text
    if not c then return t[1], t[2], t[3] end
    return (c[1] + t[1]) / 2, (c[2] + t[2]) / 2, (c[3] + t[3]) / 2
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

function ns.Text(parent, size, weight, color, layer)
    local fs = parent:CreateFontString(nil, layer or "ARTWORK")
    fs:SetFont(ns.font[weight or "regular"], size, "")
    local c = ns.color[color or "text"]
    fs:SetTextColor(c[1], c[2], c[3])
    fs:SetJustifyH("LEFT")
    return fs
end

function ns.Fill(parent, color, layer)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND")
    local c = ns.color[color]
    tex:SetColorTexture(c[1], c[2], c[3], 1)
    return tex
end

function ns.Rounded(parent, color, layer)
    local tex = parent:CreateTexture(nil, layer or "BACKGROUND")
    tex:SetTexture(MEDIA .. "rounded.tga")
    tex:SetTextureSliceMargins(12, 12, 12, 12)
    local c = ns.color[color]
    tex:SetVertexColor(c[1], c[2], c[3])
    return tex
end

function ns.IconButton(parent, icon, size, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size + 10, size + 10)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetTexture(MEDIA .. icon .. ".tga")
    tex:SetSize(size, size)
    tex:SetPoint("CENTER")
    local m, t = ns.color.muted, ns.color.text
    tex:SetVertexColor(m[1], m[2], m[3])
    b.icon = tex
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        tex:SetVertexColor(t[1], t[2], t[3])
        if tip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(ns.L[tip])
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        tex:SetVertexColor(m[1], m[2], m[3])
        GameTooltip:Hide()
    end)
    return b
end
