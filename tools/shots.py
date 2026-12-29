"""Paint docs/*.png: the addon's own Lua in the stand-in client, with invented people and messages."""
import io
import sys
from PIL import Image, ImageDraw, ImageFilter
from client import Client, ROOT
from img2chat import encode

OUT = ROOT / "docs"


def picture():
    im = Image.new("RGB", (640, 440))
    d = ImageDraw.Draw(im)
    for y in range(440):
        k = y / 440
        d.line((0, y, 640, y), (int(38 + 190 * k), int(52 + 90 * k), int(92 + 10 * k)))
    d.ellipse((420, 120, 510, 210), (250, 214, 150))
    d.polygon([(0, 330), (140, 130), (250, 270), (360, 90), (560, 330), (640, 260), (640, 440), (0, 440)], (52, 60, 84))
    d.polygon([(360, 90), (320, 158), (352, 150), (372, 172), (402, 150)], (226, 230, 238))
    d.polygon([(0, 360), (200, 310), (420, 350), (640, 310), (640, 440), (0, 440)], (32, 48, 44))
    d.polygon([(250, 400), (300, 300), (350, 400)], (150, 74, 52))
    d.polygon([(390, 400), (410, 345), (430, 400)], (250, 160, 60))
    b = io.BytesIO()
    im.save(b, "PNG")
    return encode(b.getvalue())


def scene(lang="uk"):
    c = Client(f'BalachkaSettings = {{ lang = "{lang}" }}')
    c.run('''
sim.players = { d = "DRUID", m = "MAGE", w = "WARRIOR", r = "ROGUE", p = "PRIEST", h = "HUNTER", s = "SHAMAN" }
sim.guild = { { "Мавка Лісова", 41, "DRUID" }, { "Остап Вареник", 60, "WARRIOR" }, { "Зоряна Ніч", 52, "PRIEST" } }
sim.friend = "Лис Швидкий" sim.fire("GUILD_ROSTER_UPDATE") sim.fire("FRIENDLIST_UPDATE")
local t0 = 1798560000
local function at(min) sim.now = t0 + min * 60 end
at(-1500) sim.chat("WHISPER", "Дякую за хіл!", "Грім Залізний", "s")
at(-95) sim.chat("CHANNEL", "WTS [Copper Bar] x40, 12s each", "Merchant Joe", "r", "Trade - City")
at(-60) sim.chat("GUILD", "Хто сьогодні в Мертві копальні?", "Остап Вареник", "w")
at(-58) sim.chat("GUILD", "я за, 41 друїд, можу танкувати або хіл", "Мавка Лісова", "d")
at(-57) sim.chat("GUILD", "Беріть мене, маг 38 :fire:", "Іскра Полум'яна", "m")
at(-40) sim.chat("SAY", "Не підкажете, де тут коваль?", "Bran Stone", "h")
at(-12) sim.chat("WHISPER", "Привіт! Ти ще в Штормграді?", "Мавка Лісова", "d")
ns.OnAddonMessage("Balachka", "H:1:1:1:DRUID:41", "WHISPER", "Мавка Лісова")
at(-11) sim.chat("WHISPER_INFORM", "Привіт, так, біля банку :wave:", "Мавка Лісова", "d")
at(-9) sim.chat("WHISPER", "Знайшла гайд, глянь по таланти: https://www.wowhead.com/classic/guides", "Мавка Лісова", "d")
sim.chat("WHISPER", "І от що вчора засняла :love:", "Мавка Лісова", "d")
''')
    c.g.pic = picture()
    c.run('''
local C = ns.Conv("dm", "Мавка Лісова")
sim.now = 1798560000 - 8 * 60
ns.Add(C, { a = "Мавка Лісова", img = pic })
sim.now = sim.now + 180
sim.chat("WHISPER_INFORM", "Ого, гарно! Це Червоні гори?", "Мавка Лісова", "d")
ns.ApplyEdit(C, C.msgs[#C.msgs], "Ого, гарно! Це Червоногір'я?")
sim.chat("WHISPER_INFORM", "Збираємось на 21:00, візьми |cff0070dd|Hitem:5191::::|h[Cruel Barb]|h|r", "Мавка Лісова", "d")
sim.now = sim.now + 60
sim.chat("WHISPER", "Буду :ok: А меч у мене вже є", "Мавка Лісова", "d")
ns.Quote(C, "Мавка Лісова", ns.Hash("Буду :ok: А меч у мене вже є"), ns.QuoteRef(C, C.msgs[#C.msgs - 1]))
sim.chat("GUILD", "@Остап Вареник, буду о 21:00, тримайте місце", sim.me.name, sim.me.guid)
do local G = ns.Conv("guild") local n = #G.msgs
G.msgs[n].q = { a = G.msgs[1].a, x = G.msgs[1].x, h = ns.Hash(G.msgs[1].x), t = G.msgs[1].t } end
sim.now = sim.now + 60
sim.chat("WHISPER", "привіт, є місце в групі? хант 29", "Лис Швидкий", "h")
DEFAULT_CHAT_FRAME:AddMessage("You receive loot: |cffffffff|Hitem:2589|h[Linen Cloth]|h|rx2.", 0, 0.67, 0, 5)
DEFAULT_CHAT_FRAME:AddMessage("|Hplayer:Зоряна Ніч|h[Зоряна Ніч]|h тепер у мережі.", 1, 1, 0, 3)
DEFAULT_CHAT_FRAME:AddMessage("|Hplayer:Лис Швидкий|h[Лис Швидкий]|h тепер у мережі.", 1, 1, 0, 3)
DEFAULT_CHAT_FRAME:AddMessage("Остап Вареник вийшов з мережі.", 1, 1, 0, 3)
DEFAULT_CHAT_FRAME:AddMessage("|Hplayer:Bran Stone|h[Bran Stone]|h кидає 87 (1-100).", 1, 1, 0, 3)
sim.chat("CHANNEL", "LFM Deadmines, need heal", "Merchant Joe", "r", "General - Elwynn Forest")
sim.chat("CHANNEL", "я хіл, кличте", "Мавка Лісова", "d", "General - Elwynn Forest")
sim.chat("CHANNEL", "О, і я з вами", "Лис Швидкий", "h", "General - Elwynn Forest")
BalachkaFrame:SetSize(760, 560)
''')
    return c


def main():
    OUT.mkdir(exist_ok=True)
    c = scene()
    box = (0, 20, 810, 600)
    c.run('ns.Select("dm:Мавка Лісова")')
    c.shot(OUT / "1-dialog.png", box)
    c.run('ns.Select("guild") BalachkaInput:SetText("Іду")')
    c.run('ns.W.picker:Show()')
    c.shot(OUT / "2-guild-emoji.png", box)
    c.run('ns.W.picker:Hide() BalachkaInput:SetText("") ns.Select("dm:Мавка Лісова") local m = ns.db.convs[ns.active].msgs ns.StartEdit(m[#m - 2])')
    c.shot(OUT / "3-edit.png", box)
    c.run('ns.Select("guild") ns.StartReply(ns.db.convs.guild.msgs[2]) BalachkaInput:SetText("Тоді ти хіл, я танк")')
    c.shot(OUT / "5-reply.png", box)
    c.run('ns.StopEdit() BalachkaInput:SetText("") sim.channels[3] = { 3, "tavern-ua", false } ns.SyncChannels() ns.Select("channel:tavern-ua") ns.ToggleChannels()')
    c.shot(OUT / "6-channels.png", box)
    c.run('ns.ToggleChannels() ns.Select("dm:Мавка Лісова") ns.Close("dm:Грім Залізний") BalachkaSearch:SetText("з")')
    c.shot(OUT / "7-search.png", box)
    c.run('BalachkaSearch:SetText("") ns.Select("channel:General")')
    c.shot(OUT / "9-colours.png", box)
    c.run('ns.Select("system")')
    c.shot(OUT / "10-system.png", box)
    c.run('ns.OpenSettings("guild")')
    c.shot(OUT / "13-settings.png", box)
    c.run('ns.OpenSettings("general")')
    c.shot(OUT / "14-settings-general.png", box)
    c.run('ns.CloseSettings() ns.Select("guild") sim.frame() ns.PlayerMenu("Bran Stone")')
    c.shot(OUT / "20-menu.png", box)
    c.run('BalachkaMenuShade:Hide()')
    c.run('''ns.Select("say")
sim.chat("GUILD", "@all о 21:00 рейд, хто йде?", "Остап Вареник", "w")
sim.chat("GUILD", "@Славко Гай, так, місце є", "Мавка Лісова", "d")
ns.Select("guild") BalachkaInput:SetText("Іду! @")''')
    c.shot(OUT / "11-mentions.png", box)
    c.run('''BalachkaInput:SetText("") ns.Toggle(false)
sim.chat("GUILD", "@all збираємось біля банку", "Остап Вареник", "w") sim.chat("GUILD", "@Славко Гай, ти де?", "Мавка Лісова", "d")
sim.chat("WHISPER", "Заходь у групу :)", "Лис Швидкий", "h")''')
    c.shot(OUT / "12-folded.png", (0, 20, 420, 130))
    c.run('ns.Toggle(true)')
    c.run('ns.Select("guild") BalachkaFrame:SetSize(430, 240)')
    c.shot(OUT / "8-small.png", (0, 20, 480, 280))
    c.run('BalachkaFrame:SetSize(760, 560) ns.Select("dm:Мавка Лісова") ns.CopyText("https://www.wowhead.com/classic/guides")')
    c.shot(OUT / "4-link.png", box)
    c.run('ns.W.copy:Hide() ns.SetLanguage("en") ns.OpenSettings("party")')
    c.shot(OUT / "15-english-settings.png", box)
    c.run('ns.Select("dm:Мавка Лісова")')
    c.shot(OUT / "16-english.png", box)
    c.run('BalachkaFrame:SetSize(430, 240) BalachkaFrame.scripts.OnSizeChanged(BalachkaFrame) ns.OpenSettings("guild")')
    c.shot(OUT / "17-settings-small.png", (0, 20, 480, 280))
    c.run('''ns.SetLanguage("uk") IsInGroup = function(k) return k == nil end sim.fire("GROUP_ROSTER_UPDATE") ns.CloseSettings() sim.fire("GROUP_ROSTER_UPDATE")
sim.chat("PARTY", "Тягну трьох, хіл готовий?", "Остап Вареник", "w") sim.chat("PARTY", "мана 80%, погнали :fire:", "Зоряна Ніч", "p")
sim.chat("GUILD", "@all завтра рейд о 20:00", "Мавка Лісова", "d")''')
    c.shot(OUT / "18-compact.png", (0, 20, 480, 250))
    c.run('ns.Focus() BalachkaInput:SetText("Іду за тобою")')
    c.shot(OUT / "19-compact-typing.png", (0, 20, 480, 250))
    c.run('''BalachkaInput:SetText("") for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id == "guild" then b.scripts.OnClick(b, "LeftButton") end end
sim.chat("PARTY", "пул", "Остап Вареник", "w")''')
    c.shot(OUT / "20-compact-filter.png", (0, 20, 480, 250))
    c.run('''for _, b in ipairs(BalachkaStrip.children) do if b.shown and (b.id or ""):find("dm:", 1, true) then b.scripts.OnClick(b, "LeftButton") break end end''')
    c.shot(OUT / "28-compact-dialog.png", (0, 20, 480, 250))
    c.run('ns.SetTheme("warcraft")')
    c.shot(OUT / "29-compact-dialog-warcraft.png", (0, 20, 480, 250))
    c.run('ns.SetTheme("calm")')

    # The Warcraft theme, reactions, the "New messages" line, the spam filter.
    c = scene()
    c.run('''ns.SetTheme("warcraft")
local d, g = ns.db.convs["dm:Мавка Лісова"], ns.db.convs.guild
ns.SetReaction(d, d.msgs[#d.msgs], ns.me, "heart") ns.SetReaction(d, d.msgs[#d.msgs - 2], "Мавка Лісова", "up")
for i, who in ipairs({ "Мавка Лісова", "Зоряна Ніч", ns.me }) do ns.SetReaction(g, g.msgs[1], who, i == 2 and "fire" or "up") end
ns.Select("dm:Мавка Лісова")''')
    c.shot(OUT / "21-warcraft.png", box)
    c.run('''ns.Select("guild") sim.frame() ns.ScrollDown() sim.frame() ns.Select("say") sim.frame()
sim.now = sim.now + 7200
for i, t in ipairs({ "Хто на рейд о 21:00?", "Я танк", "я хіл", "візьміть зілля вогню", "у мене є 10 штук :ok:", "збір біля банку", "Іду", "ще двоє ДД треба", "маг є", "хант є", "погнали :fire:", "де всі?" }) do
    sim.now = sim.now + 60 sim.chat("GUILD", t, i % 3 == 0 and "Зоряна Ніч" or i % 3 == 1 and "Остап Вареник" or "Мавка Лісова", i % 3 == 0 and "p" or i % 3 == 1 and "w" or "d")
end ns.Select("guild")''')
    c.shot(OUT / "22-new-messages.png", box)
    c.run('''ns.Select("dm:Мавка Лісова") sim.frame() ns.PickReaction(ns.db.convs[ns.active], ns.db.convs[ns.active].msgs[3])''')
    c.shot(OUT / "23-react.png", box)
    c.run('BalachkaReactShade:Hide() ns.OpenSettings("general")')
    c.shot(OUT / "24-warcraft-settings.png", box)
    c.run('ns.OpenSettings("channel:Trade")')
    c.shot(OUT / "25-spam-settings.png", box)
    c.run('''ns.CloseSettings() for i = 1, 3 do sim.chat("CHANNEL", "WTS boost Deadmines, cheap", "Merchant Joe", "r", "Trade - City") end ns.Select("channel:Trade")''')
    c.shot(OUT / "26-spam.png", box)
    c.run('''IsInGroup = function(k) return k == nil end sim.fire("GROUP_ROSTER_UPDATE") ns.Select("guild") sim.frame()
ns.W.feed.scripts.OnMouseWheel(ns.W.feed, 1) ns.W.feed.scripts.OnMouseWheel(ns.W.feed, 1)''')
    c.shot(OUT / "27-warcraft-compact.png", (0, 20, 480, 250))


if __name__ == "__main__":
    main()
