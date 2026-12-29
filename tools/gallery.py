"""Paint curseforge/screens/*.png: the pictures of the project page, in English, from the same scene as shots.py."""
import re
from PIL import Image, ImageDraw, ImageFont
import client
import shots

OUT = client.ROOT / "curseforge" / "screens"
WORDS = {
    "Славко Гай": "Rowan Hale", "Мавка Лісова": "Mavka Willow", "Остап Вареник": "Ostap Miller", "Зоряна Ніч": "Zora Night",
    "Лис Швидкий": "Swift Fox", "Грім Залізний": "Grim Ironside", "Іскра Полум'яна": "Iskra Flame",
    "Дякую за хіл!": "Thanks for the heal!", "Хто сьогодні в Мертві копальні?": "Anyone for Deadmines today?",
    "я за, 41 друїд, можу танкувати або хіл": "I'm in, 41 druid, can tank or heal", "Беріть мене, маг 38": "Take me, mage 38",
    "Не підкажете, де тут коваль?": "Where is the blacksmith here?", "Привіт! Ти ще в Штормграді?": "Hi! Are you still in Stormwind?",
    "Привіт, так, біля банку": "Hey, yes, by the bank", "Знайшла гайд, глянь по таланти:": "Found a guide, look at the talents:",
    "І от що вчора засняла": "The druid part is great", "Ого, гарно! Це Червоні гори?": "Thanks, reading it",
    "Ого, гарно! Це Червоногір'я?": "Thanks! Reading it now", "Збираємось на 21:00, візьми": "We meet at 21:00, bring",
    "Буду :ok: А меч у мене вже є": "I'll be there :ok: Already have the sword", ", буду о 21:00, тримайте місце": ", I'll come at 21:00, keep me a spot",
    "привіт, є місце в групі? хант 29": "hi, any room in the group? hunter 29", "тепер у мережі.": "has come online.",
    "вийшов з мережі.": "has gone offline.", "кидає 87": "rolls 87", "я хіл, кличте": "I can heal, invite me", "О, і я з вами": "Oh, me too",
}


class English(client.Client):
    def __init__(self, _=None):
        super().__init__('BalachkaSettings = { lang = "en" } sim.me.name = "Rowan Hale"')

    def run(self, code):
        # A player from CurseForge has no tool to send pictures: the page must not promise them.
        code = code.replace('ns.Add(C, { a = "Мавка Лісова", img = pic })', "")
        for word in sorted(WORDS, key=len, reverse=True):
            code = code.replace(word, WORDS[word])
        assert not re.search("[а-яіїєґ]", code, re.I), re.findall(".*[а-яіїєґ].*", code, re.I)
        return super().run(code)


def font(weight, size):
    return ImageFont.truetype(str(client.ROOT / "Balachka" / "Media" / f"IBMPlexSans-{weight}.ttf"), size)


def main():
    # Without the game's files grey stand-ins would get onto the project page.
    assert (client.ART / "Fonts/FRIZQT___CYR.TTF").exists(), "tools/art/ is empty: see README, Development"
    shots.Client = English
    OUT.mkdir(parents=True, exist_ok=True)
    raw = {}
    full, feed = (0, 20, 810, 600), (0, 30, 480, 200)

    def take(name, code, box=full, c=None, new=False):
        c = c or shots.scene("en")
        c.run(code)
        if box == full and not new:  # read to the end, without the "New messages" line
            c.run("sim.frame() ns.mark = nil ns.ScrollDown() ns.Changed()")
        path = OUT / "raw.png"
        c.shot(path, box)
        with Image.open(path) as im:
            raw[name] = im.convert("RGB")
        path.unlink()
        return c

    def card(n, title, sub, *names, stack=False):
        ims = [raw[x] for x in names]
        w = max(1620, max(i.width for i in ims) if stack else sum(i.width for i in ims))
        h = sum(i.height for i in ims) if stack else max(i.height for i in ims)
        im = Image.new("RGB", (w, h + 170), ims[0].getpixel((2, 2)))
        d = ImageDraw.Draw(im)
        d.rectangle((0, 0, w, 169), fill=(20, 22, 27))
        d.text((48, 28), title, (236, 238, 240), font("SemiBold", 52))
        d.text((48, 102), sub, (176, 184, 192), font("Regular", 32))
        assert d.textlength(sub, font("Regular", 32)) < w - 90, sub
        x, y = 0, 170
        for i in ims:
            im.paste(i, ((w - i.width) // 2 if stack else x, y))
            x, y = (x, y + i.height) if stack else (x + i.width, y)
        im.save(OUT / f"{n:02}-{names[0]}.png", optimize=True)

    take("dialog", 'ns.Select("dm:Мавка Лісова")')
    take("emoji", 'ns.Select("guild") BalachkaInput:SetText("On my way :fire:") ns.W.picker:Show()')
    take("edit", 'ns.Select("dm:Мавка Лісова") local m = ns.db.convs[ns.active].msgs ns.StartEdit(m[#m - 2])')
    take("reply", 'ns.Select("guild") ns.StartReply(ns.db.convs.guild.msgs[2]) BalachkaInput:SetText("Then you heal, I tank")')
    take("mentions", '''ns.Select("say") sim.chat("GUILD", "@all raid at 21:00, who is coming?", "Остап Вареник", "w")
sim.chat("GUILD", "@Славко Гай, yes, we have a spot", "Мавка Лісова", "d") ns.Select("guild") BalachkaInput:SetText("Coming! @")''')
    c = take("compact", '''IsInGroup = function(k) return k == nil end ns.SyncChannels() sim.fire("GROUP_ROSTER_UPDATE")
sim.chat("PARTY", "Pulling three, healer ready?", "Остап Вареник", "w") sim.chat("PARTY", "mana 80%, go :fire:", "Зоряна Ніч", "p")
sim.chat("GUILD", "@all raid tomorrow at 20:00", "Мавка Лісова", "d")''', feed)
    take("typing", 'ns.Focus() BalachkaInput:SetText("Right behind you")', feed, c)
    take("filter", '''BalachkaInput:SetText("") for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id == "guild" then b.scripts.OnClick(b, "LeftButton") end end
BalachkaInput:ClearFocus() sim.chat("PARTY", "pull", "Остап Вареник", "w")''', feed, c)
    take("folded", '''ns.Toggle(false) sim.chat("WHISPER", "Join the group :)", "Лис Швидкий", "h")
sim.chat("GUILD", "@Славко Гай, where are you?", "Мавка Лісова", "d")''', (0, 30, 480, 100), c)
    take("warfeed", 'ns.SetTheme("warcraft") ns.Toggle(true) ns.db.opts.only = nil ns.RefillFeed()', feed, c)
    take("settings", 'ns.OpenSettings("party")')
    own = 'sim.channels[3] = { 3, "tavern", false } ns.SyncChannels() '
    take("menu", own + 'ns.Select("guild") sim.frame() ns.PlayerMenu("Bran Stone")')
    take("channels", own + 'ns.Select("channel:tavern") ns.ToggleChannels()')
    take("search", 'ns.Select("dm:Мавка Лісова") BalachkaSearch:SetText("z")')
    take("colours", 'ns.Select("channel:General")')
    take("system", 'ns.Select("system")')

    warcraft = 'ns.SetTheme("warcraft") '
    take("warcraft", warcraft + '''local d = ns.db.convs["dm:Мавка Лісова"]
ns.SetReaction(d, d.msgs[#d.msgs], ns.me, "heart") ns.SetReaction(d, d.msgs[#d.msgs - 2], "Мавка Лісова", "up") ns.Select(d.id)''')
    take("new", '''ns.Select("guild") sim.frame() ns.ScrollDown() sim.frame() ns.Select("say") sim.frame() sim.now = sim.now + 7200
for i, t in ipairs({ "Who is in for the raid at 21:00?", "I tank", "I can heal", "take fire potions", "I have 10 of them :ok:", "we meet by the bank", "Coming", "two more damage dealers" }) do
    sim.now = sim.now + 60 sim.chat("GUILD", t, i % 3 == 0 and "Зоряна Ніч" or i % 3 == 1 and "Остап Вареник" or "Мавка Лісова", i % 3 == 0 and "p" or i % 3 == 1 and "w" or "d")
end
local g = ns.db.convs.guild.msgs for i, who in ipairs({ "Мавка Лісова", "Зоряна Ніч", "Лис Швидкий" }) do ns.SetReaction(ns.db.convs.guild, g[#g - 7], who, i == 2 and "fire" or "up") end
ns.Select("guild")''', new=True)
    take("spam", '''for i = 1, 3 do sim.chat("CHANNEL", "WTS boost Deadmines, cheap", "Merchant Joe", "r", "Trade - City") end ns.Select("channel:Trade")''')

    card(1, "A messenger instead of the chat window", "Dialogs, history, unread numbers, class and level of the other player", "dialog")
    card(2, "Compact view for playing", "A see-through feed: class, name, level, one-click reply. Below: typing, one chat only, folded", "compact", "typing", "filter", "folded", stack=True)
    card(3, "Mentions", "@all rings everybody, @Name one player, Tab completes the name", "mentions")
    card(4, "Edit and reply", "Edits and quotes are seen by players with Balachka, everybody else gets plain text", "edit", "reply")
    card(5, "Player menu and search", "Right click on a name: whisper, invite, copy the name. The search knows everyone the addon has met", "menu", "search")
    card(6, "Settings for each chat", "Notifications, sound, and which game lines to show: experience, loot, professions", "settings")
    card(7, "Emoji", "40 pictures. Players without the addon see text like :fire:", "emoji")
    card(8, "Your own channels", "Create one, with a password or without, join, hide or leave", "channels")
    card(9, "Colours by relation, game messages apart", "Guild is green, friends are violet, others are sand. Loot and rolls do not get in the way of talk", "colours", "system")
    card(10, "Warcraft theme", "The game's own stone, gold frame, icons and font. The calm look stays the default", "warcraft", "warfeed", stack=True)
    card(11, "Reactions and the line of new messages", "A chat opens where you stopped reading", "new")
    card(12, "Spam filter", "Repeats and sellers of boosts and gold are hidden in the game's channels; a click brings them back", "spam")


if __name__ == "__main__":
    main()
