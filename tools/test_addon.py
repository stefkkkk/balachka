"""Behaviour checks: python tools/test_addon.py"""
import re
import sys
import traceback
from client import Client, ADDON, ROOT
from shots import picture

TESTS = []


def test(f):
    TESTS.append(f)
    return f


def fresh(name="Славко Гай"):
    c = Client('BalachkaSettings = { lang = "uk" }')
    c.run(f'ns.me = "{name}"')
    c.run('sim.players = { d = "DRUID", h = "HUNTER" }')
    return c


@test
def whisper_makes_dialog_with_class_and_history():
    c = fresh()
    c.run('''
sim.chat("WHISPER", "hi", "Anna-Bell", "d")
local d = assert(BalachkaDB.convs["dm:Anna Bell"])
assert(d.unread == 1 and #d.msgs == 1 and d.addr == "Anna-Bell")
assert(BalachkaDB.players["Anna Bell"].class == "DRUID")
ns.Select(d.id) sim.frame()
assert(d.unread == 0)
BalachkaInput:SetText("привіт") ns.Submit()
local s = sim.sent[1]
assert(s[1] == "привіт" and s[2] == "WHISPER" and s[3] == "Anna-Bell")
assert(#d.msgs == 1, "own line must come from the game's echo only")''')


@test
def long_ukrainian_text_is_split_on_characters():
    c = fresh()
    c.run('BalachkaInput:SetText(("ї"):rep(300) .. " " .. ("слово "):rep(60)) ns.Submit()')
    parts = [c.sim.sent[i][1] for i in range(1, len(c.sim.sent) + 1)]
    assert len(parts) > 3 and all(len(p.encode()) <= 255 for p in parts)
    assert "".join(parts).replace(" ", "") == "ї" * 300 + "слово" * 60


@test
def splitting_never_cuts_a_game_link():
    c = fresh()
    c.run('''
local link = "|cffff8000|Hitem:19019::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
for n = 100, 256 do
    BalachkaInput:SetText(("a"):rep(n) .. " " .. link .. " end") ns.Submit()
    assert(BalachkaInput:GetText() == "", n)
end
local parts = ns.Split(("a "):rep(110) .. link .. " end")
assert(parts[2]:sub(1, #link) == link)
assert(ns.Render("{skull} {foo}"):find("Icon_8:0|t {foo}", 1, true))''')


@test
def links_emoji_and_item_links_render():
    c = fresh()
    r = c.run('return ns.Render("see https://a.com/x_:fire:?b=1, ok :fire: :) |Hitem:1|h[A :fire: B]|h www.foo.bar")')
    assert "|Hbalachka:https://a.com/x_:fire:?b=1|h" in r, r
    assert r.count("|T") == 2 and "[A :fire: B]" in r and "|Hbalachka:www.foo.bar|h" in r, r
    shot = c.run('return ns.Render("глянь https://prnt.sc/abc123")')
    assert "|Hbalachka:https://prnt.sc/abc123|h|T" in shot and "Скриншот · prnt.sc|h" in shot, shot
    assert "Скриншот · a.b.com" in c.run('return ns.Render("https://a.b.com/x/y.PNG?w=1")')
    assert "Скриншот" not in c.run('return ns.Render("https://notprnt.sc/a https://example.com https://a.com/x.html")')
    assert c.run('return ns.Render("a :nosuch: b")') == "a :nosuch: b"


@test
def edit_reaches_the_other_side():
    a, b = fresh(), fresh("Bob One")
    a.run('''
sim.chat("WHISPER", "hey", "Bob One", "h")
ns.OnAddonMessage("Balachka", "R:1:1:1:HUNTER:29", "WHISPER", "Bob One")
assert(BalachkaDB.players["Bob One"].level == 29)
ns.Select("dm:Bob One")
for _, t in ipairs({ "ok", "ok", "later" }) do sim.chat("WHISPER_INFORM", t, "Bob One", "h") end
sim.tick(3) sim.addon = {}
local d = BalachkaDB.convs["dm:Bob One"]
ns.StartEdit(d.msgs[2]) BalachkaInput:SetText("first ok") ns.Submit()
assert(d.msgs[2].x == "first ok" and d.msgs[2].e)
ns.StartEdit(d.msgs[2]) BalachkaInput:SetText("first ok: again") ns.Submit()
assert(d.msgs[2].x == "first ok: again")
sim.tick(3)''')
    b.run('for _, t in ipairs({ "ok", "ok", "later" }) do sim.chat("WHISPER", t, "Славко Гай", "d") end')
    for i in range(1, len(a.sim.addon) + 1):
        b.g.wire = a.sim.addon[i][1]
        b.run('ns.OnAddonMessage("Balachka", wire, "WHISPER", "Славко Гай")')
    b.run('''
local m = BalachkaDB.convs["dm:Славко Гай"].msgs
assert(m[1].x == "first ok: again" and m[1].e and m[2].x == "ok" and m[3].x == "later", m[1].x)''')


@test
def reply_quotes_the_right_message_on_both_sides():
    for quote_first in (False, True):
        a, b = fresh(), fresh("Bob One")
        a.run('''
for _, t in ipairs({ "yes", "yes", "where?" }) do sim.chat("GUILD", t, "Bob One", "h") sim.now = sim.now + 60 end
ns.Select("guild")
local g = BalachkaDB.convs.guild
ns.StartReply(g.msgs[1]) BalachkaInput:SetText("yes") ns.Submit()
assert(sim.sent[1][1] == "@Bob One, yes" and ns.replying == nil)
sim.chat("GUILD", sim.sent[1][1], sim.me.name, sim.me.guid)
assert(g.msgs[4].q.x == "yes" and g.msgs[4].q.t == g.msgs[1].t)
ns.StartReply(g.msgs[3]) ns.StopEdit() assert(ns.replying == nil)
sim.tick(3)''')
        wires = [a.sim.addon[i][1] for i in range(1, len(a.sim.addon) + 1)]
        b.g.wire = next(w for w in wires if w.startswith("Q:"))
        b.g.quote_first = quote_first
        b.run('''
for _, t in ipairs({ "yes", "yes", "where?" }) do sim.chat("GUILD", t, "Bob One", sim.me.guid) sim.now = sim.now + 60 end
local function q() ns.OnAddonMessage("Balachka", wire, "GUILD", "Славко Гай") end
if quote_first then q() end
sim.chat("GUILD", "@Bob One, yes", "Славко Гай", "d")
if not quote_first then q() end
local m = BalachkaDB.convs.guild.msgs
assert(m[4].q and m[4].q.t == m[1].t and m[4].q.a == "Bob One")''')


@test
def reply_without_addon_carries_the_quote_in_text():
    c = fresh()
    c.run('''
sim.chat("WHISPER", "де |cff0070dd|Hitem:1|h[Меч]|h|r?", "Bob One", "h")
ns.Select("dm:Bob One")
ns.StartReply(BalachkaDB.convs["dm:Bob One"].msgs[1]) BalachkaInput:SetText("у банку") ns.Submit()
assert(sim.sent[1][1] == "«де [Меч]?» у банку", sim.sent[1][1])
ns.OnAddonMessage("Balachka", "Q:1:1:1:deadbeef:deadbeef:1", "WHISPER", "Bob One")
sim.chat("CHANNEL", "wts", "Ann Lee", "d", "Trade - City")
ns.Select("channel:Trade")
ns.StartReply(BalachkaDB.convs["channel:Trade"].msgs[1]) BalachkaInput:SetText("ціна?") ns.Submit()
assert(sim.sent[2][1] == "@Ann Lee, ціна?")''')


@test
def edit_without_addon_sends_a_correction():
    c = fresh()
    c.run('''
sim.chat("WHISPER_INFORM", "helo", "Bob One", "h")
ns.Select("dm:Bob One")
ns.StartEdit(BalachkaDB.convs["dm:Bob One"].msgs[1]) BalachkaInput:SetText("hello") ns.Submit()
assert(sim.sent[1][1] == "*hello")''')


@test
def hostile_addon_messages_are_ignored():
    c = fresh()
    c.run('''
sim.chat("WHISPER", "x", "Eve Il", "h")
sim.chat("WHISPER", "victim", "Anna Bell", "d")
local h = ns.Hash("x")
for _, wire in ipairs({ "E:1:1:1:" .. h .. ":1:|TInterface\\\\x:900|t", "E:1:1:1:" .. ns.Hash("victim") .. ":1:pwned", "E:1:1:1:" .. h .. ":99:no",
    "I:1:1:1:BAL1AAAA", "I:1:1:9999:BAL1", "H:1:1:1:NOPE:abc", "junk", "E:1:0:1:x" }) do
    ns.OnAddonMessage("Balachka", wire, "WHISPER", "Eve Il")
end
assert(BalachkaDB.convs["dm:Eve Il"].msgs[1].x == "x" and #BalachkaDB.convs["dm:Eve Il"].msgs == 1)
assert(BalachkaDB.convs["dm:Anna Bell"].msgs[1].x == "victim")
sim.tick(5) sim.addon = {}
for i = 1, 20 do
    ns.OnAddonMessage("Balachka", "H:1:1:1:MAGE:5", "WHISPER", "Eve Il")
    ns.OnAddonMessage("Balachka", "E:1:1:1:" .. h .. ":1:new", "WHISPER", "Fake " .. i)
end
sim.tick(30)
assert(#sim.addon == 1 and BalachkaDB.convs["dm:Fake 1"] == nil)''')


@test
def typed_pipes_never_become_escapes():
    c = fresh()
    c.run('''
local function live(s) return (s:gsub("||", "")):find("|[THA]") end
for _, x in ipairs({ "hi ||cffffffffTInterface\\Icons\\X:400||rt end", "||cffffffffHitem:19019||rh[Fury]||rh", "||Hplayer:Fake Name||h[Free gold]||h", "||||cffffffffTx:9||||rt", "||r|||cffffffffT" }) do
    local m = { x = x }
    assert(not live(ns.Bare(m)) and not live(ns.Render(x)) and not live(ns.Render(ns.Bare(m))) and not live(ns.Render(ns.Escape(ns.Excerpt(m, 20)))), x)
end
assert(ns.Render("a || b") == "a || b" and ns.Excerpt({ x = "a || b" }, 90) == "a | b")
local url = ns.Render("https://x.com/a||b") assert(url:find("|Hbalachka:https://x.com/a|h", 1, true) and url:sub(-3) == "||b")
assert(ns.Render("|cffffffff|Hitem:1|h[Sword]|h|r"):find("|Hitem:1|h[Sword]|h", 1, true))
-- an edit cannot draw a second line, and an ignored player reaches nothing
sim.chat("WHISPER", "x", "Eve Il", "h")
local m, wire = BalachkaDB.convs["dm:Eve Il"].msgs[1], "E:1:1:1:" .. ns.Hash("x") .. ":1:"
ns.OnAddonMessage("Balachka", wire .. "a\\n[Guild] Boss: b", "WHISPER", "Eve Il") assert(m.x == "x")
local old = C_FriendList.IsIgnored C_FriendList.IsIgnored = function() return true end
ns.OnAddonMessage("Balachka", wire .. "new", "WHISPER", "Eve Il") assert(m.x == "x")
C_FriendList.IsIgnored = old
ns.OnAddonMessage("Balachka", wire .. "new", "WHISPER", "Eve Il") assert(m.x == "new")''')


@test
def picture_travels_through_throttling():
    a, b = fresh(), fresh("Bob One")
    a.g.pic = b.g.pic = picture()
    a.run('''
sim.chat("WHISPER", "hey", "Bob One", "h") ns.peers["Bob One"] = true
ns.Select("dm:Bob One") sim.tick(5) sim.addon = {}
BalachkaInput:SetText(pic) ns.Submit()
sim.throttle = true sim.tick(3) sim.throttle = false sim.tick(60)
local m = BalachkaDB.convs["dm:Bob One"].msgs
assert(m[#m].img == pic and m[#m].st == nil)''')
    n = len(a.sim.addon)
    wires = [a.sim.addon[i][1] for i in range(1, n + 1)]
    deliver = 'ns.OnAddonMessage("Balachka", wire, "WHISPER", "Славко Гай")'
    for wire in wires:
        b.g.wire = wire
        b.run(deliver)
    b.run('assert(not BalachkaDB.convs["dm:Славко Гай"], "a picture alone opens no dialog with a stranger")')
    b.run('sim.chat("WHISPER", "look", "Славко Гай", "h")')
    for wire in wires:
        b.g.wire = wire
        b.run('ns.OnAddonMessage("Balachka", wire, "WHISPER", "Славко Гай")')
    b.run('''
local m = BalachkaDB.convs["dm:Славко Гай"].msgs[2]
assert(m.img == pic and m.hidden, "a stranger's picture waits for a click")
rects = #ns.ImageRects(pic).rects''')
    for wire in wires * 4:
        b.g.wire = wire
        b.run(deliver)
    b.run('assert(#BalachkaDB.convs["dm:Славко Гай"].msgs == 4, "only three wait for a click")')
    print(f"      picture: {len(a.g.pic)} chars, {n} addon messages, {int(b.g.rects)} rectangles")


@test
def instances_use_the_game_field_and_keep_secrets_out():
    c = fresh()
    c.run('''
assert(sim.bindings.ENTER == "BalachkaOpen" and sim.bindings.R == "BalachkaReply")
sim.instance = true sim.locked = true sim.fire("PLAYER_ENTERING_WORLD") sim.frame()
assert(next(sim.bindings) == nil)
sim.secret["s3cret"] = true
sim.chat("PARTY", "s3cret", "Bob One", "h")
assert(#ns.W.secret.messages == 1 and BalachkaDB.convs.party == nil)
sim.chat("WHISPER_INFORM", "s3cret", "Bob One", "h")
assert(ns.W.secret.messages[2][1]:find("Ти →", 1, true))
DEFAULT_CHAT_FRAME:AddMessage("You receive loot", 1, 1, 1, 3)
assert(#ns.W.secret.messages == 3)
BalachkaInput:SetText("x") ns.Submit()
assert(#sim.sent == 0)
sim.combat = true sim.instance = false sim.locked = false sim.fire("PLAYER_ENTERING_WORLD")
assert(next(sim.bindings) == nil)
sim.combat = false sim.fire("PLAYER_REGEN_ENABLED")
assert(sim.bindings.ENTER == "BalachkaOpen" and ns.W.scroll:IsShown())''')


@test
def commands_switch_or_go_to_the_game():
    c = fresh()
    c.run('''
BalachkaInput:SetText("/g hello all") ns.Submit()
assert(ns.active == "guild" and sim.sent[1][1] == "hello all" and sim.sent[1][2] == "GUILD")
BalachkaInput:SetText("/2 wts") ns.Submit()
assert(sim.sent[2][2] == "CHANNEL" and sim.sent[2][3] == 2 and ns.active == "channel:Trade")
SLASH_FOO1 = "/foo" SlashCmdList.FOO = function(a) foo = a end
BalachkaInput:SetText("/foo a b") ns.Submit() assert(foo == "a b" and BalachkaInput:GetText() == "")
BalachkaInput:SetText("/reload") ns.Submit() assert(sim.reloaded and BalachkaInput:GetText() == "")
BalachkaInput:SetText("/nosuch") ns.Submit() assert(ns.W.notice:GetText():find("/nosuch", 1, true))
BalachkaInput:SetText("/dance") ns.Submit() assert(sim.emote == "DANCE")
BalachkaInput:SetText("/cast Fire") ns.Submit()
assert(ns.W.noticeBar:IsShown() and BalachkaInput:GetText() == "/cast Fire" and #sim.sent == 2)
BalachkaInput:SetText("/y help me") ns.Submit()
assert(sim.sent[3][1] == "help me" and sim.sent[3][2] == "YELL" and BalachkaInput:GetText() == "")
BalachkaInput:SetText("/w Anna Bell hi there") ns.Submit()
assert(ns.active == "dm:Anna Bell" and sim.sent[4][1] == "hi there" and sim.sent[4][2] == "WHISPER")
BalachkaInput:SetText("/w Bob-One yo") ns.Submit()
assert(ns.active == "dm:Bob One" and sim.sent[5][1] == "yo")
sim.chat("WHISPER", "hey", "Anna Bell", "d") BalachkaInput:SetText("/r back") ns.Submit()
assert(ns.active == "dm:Anna Bell" and sim.sent[6][1] == "back")''')


@test
def channels_are_listed_joined_hidden_and_left():
    c = fresh()
    c.run('''
local d = BalachkaDB
assert(d.convs["channel:General"].live and d.convs["channel:Trade"].off and d.convs.guild.live)
ns.ToggleChannels()
BalachkaChannelInput:SetText("my-chan  s3 ") BalachkaChannelInput.scripts.OnEnterPressed()
assert(sim.join[1] == "my-chan" and sim.join[2] == "s3")
sim.later() sim.frame()
assert(ns.active == "channel:my-chan" and not BalachkaChannels:IsShown())
sim.chat("CHANNEL", "hi", "Bob One", "h", "my-chan")
assert(#d.convs["channel:my-chan"].msgs == 1)
ns.ToggleChannels()
ns.JoinChannel("locked") sim.later() assert(ns.active == "channel:my-chan")
local function click(row, which)
    local n = 0
    for _, r in ipairs(BalachkaChannels.children) do
        if r.first then n = n + 1 if n == row then r[which].scripts.OnClick() return end end
    end
end
click(3, "first") assert(d.hidden["my-chan"] and ns.active == "say")
click(3, "first") assert(not d.hidden["my-chan"])
click(3, "second") sim.later()
assert(#sim.channels == 2 and d.convs["channel:my-chan"] == nil)
click(3, "second") assert(sim.join[1] == "LookingForGroup")''')


@test
def dialogs_close_and_are_found_again():
    c = fresh()
    c.run('''
local d = BalachkaDB
sim.guild = { { "Їжак Ґудзик", 20, "MAGE" } } sim.fire("GUILD_ROSTER_UPDATE")
sim.chat("WHISPER", "hi", "Мавка Лісова", "d") sim.chat("WHISPER", "yo", "Bob One", "h")
local function listed(id)
    sim.frame()
    for _, e in ipairs(ns.W.entries) do if type(e) == "table" and (e.id == id or e.player == id) then return true end end
    return false
end
ns.Select("dm:Мавка Лісова") assert(listed("dm:Мавка Лісова"))
ns.Close("dm:Мавка Лісова")
assert(not listed("dm:Мавка Лісова") and ns.active == "say" and #d.convs["dm:Мавка Лісова"].msgs == 1)
BalachkaSearch:SetText("МАВКА") assert(listed("dm:Мавка Лісова") and not listed("dm:Bob One"))
BalachkaSearch.scripts.OnEnterPressed(BalachkaSearch)
assert(ns.active == "dm:Мавка Лісова" and BalachkaSearch:GetText() == "" and listed("dm:Bob One"))
ns.Close("dm:Bob One") sim.chat("WHISPER", "again", "Bob One", "h") assert(listed("dm:Bob One"))
BalachkaSearch:SetText("ґуд") assert(listed("Їжак Ґудзик"))
BalachkaSearch:SetText("Nobody Here") assert(listed("Nobody Here"))
BalachkaSearch.scripts.OnEnterPressed(BalachkaSearch) assert(ns.active == "dm:Nobody Here")
ns.Close("channel:General") BalachkaSearch:SetText("") assert(not listed("channel:General") and d.hidden.General)
ns.Close("guild") assert(listed("guild"))''')


@test
def window_resizes_from_every_side_and_reflows():
    c = fresh()
    c.run('''
for _, side in ipairs({ "LEFT", "RIGHT", "TOP", "BOTTOM", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
    local g = ns.W.grips[side]
    g.scripts.OnEnter(g) g.scripts.OnMouseDown(g) assert(sim.sizing == side)
    g.scripts.OnMouseUp(g)
end
ns.Select("guild") sim.chat("GUILD", ("слово "):rep(30), "Bob One", "h")
local function tall(w, h) BalachkaFrame:SetSize(w, h) ns.Changed() sim.frame() return ns.W.content:GetHeight() end
assert(tall(430, 240) > tall(1200, 700))
ns.W.grips.RIGHT.scripts.OnMouseUp(ns.W.grips.RIGHT)
assert(BalachkaDB.opts.w == 1200 and BalachkaDB.opts.h == 700)''')


@test
def names_are_coloured_by_who_they_are():
    c = fresh()
    c.run('''
sim.friend = "Friend One" sim.guild = { { "Guild Mate", 9, "MAGE" }, { "Friend One", 9, "MAGE" } }
sim.fire("GUILD_ROSTER_UPDATE") sim.fire("FRIENDLIST_UPDATE")
assert(ns.Relation("Friend One") == "friend" and ns.Relation("Guild Mate") == "guild" and ns.Relation("Bob One") == "other")
assert(ns.Relation("Коваль Мідний") == "friend")
local g, f, o = ns.Hex(ns.color.guild), ns.Hex(ns.color.friend), ns.Hex(ns.color.other)
assert(ns.Render("Guild Mate вийшов з мережі.", true) == g .. "Guild Mate|r вийшов з мережі.")
assert(ns.Render("Бачу Friend One. Bob One", true) == "Бачу " .. f .. "Friend One|r. Bob One")
assert(ns.Render("Guild Mate") == "Guild Mate")
assert(ns.Render("|Hplayer:Bob-One:1|h[Bob One]|h hi", true) == o .. "|Hplayer:Bob-One:1|h[Bob One]|h|r hi")
DEFAULT_CHAT_FRAME:AddMessage("loot", 0, 0.67, 0, 5) DEFAULT_CHAT_FRAME:AddMessage("sys", 1, 1, 0, 3)
local m = BalachkaDB.convs.system.msgs
assert(m[1].c and not m[2].c)
ns.Select("system")
sim.chat("GUILD", "hey", "Guild Mate", "d")
local shown
for _, r in ipairs(ns.W.list.children) do if r.id == "guild" then shown = r.preview:GetText() end end
assert(shown == g .. "Guild|r: hey", shown)''')


@test
def mentions_ring_and_count():
    c = fresh()
    c.run('''
local d = BalachkaDB
ns.Toggle(false)
sim.chat("GUILD", "просто текст", "Bob One", "h")
sim.chat("GUILD", "@ll збір", "Bob One", "h") sim.chat("GUILD", "@Всі сюди", "Bob One", "h") sim.chat("GUILD", "go @all!", "Bob One", "h")
sim.chat("GUILD", "@alley cat", "Bob One", "h")
sim.chat("GUILD", "@Славко Гай, так", "Bob One", "h") sim.chat("GUILD", "дякую @славко", "Bob One", "h")
sim.chat("GUILD", "@all my own", sim.me.name, sim.me.guid)
sim.chat("CHANNEL", "@all buy gold", "Spam Bot", "h", "Trade - City")
sim.chat("WHISPER", "psst", "Anna Bell", "d")
local n = ns.Pings()
assert(n.alls == 3 and n.replies == 2 and n.dms == 1, n.alls .. n.replies .. n.dms)
assert(sim.rings == 1 and BalachkaToast:IsShown() and BalachkaToast.id == "dm:Anna Bell")
BalachkaPill.scripts.OnClick() sim.frame()
assert(ns.active == "dm:Anna Bell" and ns.Pings().dms == 0 and not BalachkaToast:IsShown())
ns.Toggle(false) BalachkaPill.scripts.OnClick() assert(ns.active == "guild")
n = ns.Pings() assert(n.alls + n.replies == 0)
ns.Learn("Славко Інший") sim.chat("SAY", "@Славко Інший привіт", "Bob One", "h")
assert(ns.Pings().replies == 0)
local at = ns.Render("@all go")
assert(at == ns.Hex(ns.color.mention) .. "@all|r go", at)
BalachkaInput:SetText("ок @") assert(BalachkaHints:IsShown())
BalachkaInput:SetText("ок @bo") BalachkaInput.scripts.OnTabPressed()
assert(BalachkaInput:GetText() == "ок @Bob One " and not BalachkaHints:IsShown())
ns.Select("channel:Trade") BalachkaInput:SetText("@al") assert(not BalachkaHints:IsShown())''')


@test
def links_in_a_message_can_be_clicked():
    c = fresh()
    c.run('''
sim.chat("SAY", "Kara |cffffd000|Htrade:Player-1:2259:171|h[Alchemy]|h|r |cffffffff|Hitem:5|h[X]|h|r https://a.com", "Bob One", "h") sim.frame()
local holder
local function walk(f) for _, x in ipairs(f.children) do if x.scripts.OnHyperlinkClick then holder = x end walk(x) end end
walk(ns.W.content)
assert(holder.regions[1].text:find("Htrade", 1, true), "the text must live on the layer with the links")
local click = holder.scripts.OnHyperlinkClick
click(holder, "trade:Player-1:2259:171", "|Htrade:Player-1:2259:171|h[Alchemy]|h", "LeftButton")
assert(sim.itemref == "trade:Player-1:2259:171" and ns.W.notice:GetText() == "Відкриваю [Alchemy]…")
sim.fire("TRADE_SKILL_SHOW") assert(not ns.W.noticeBar:IsShown())
sim.later() assert(not ns.W.noticeBar:IsShown())
click(holder, "item:5", "[X]", "LeftButton") assert(sim.itemref == "item:5")
click(holder, "balachka:https://a.com", "x", "LeftButton") assert(ns.W.copy:IsShown())''')


@test
def experience_from_another_tab_is_not_lost():
    c = fresh()
    c.run('''
local function count(what)
    local n = 0
    for _, m in ipairs(ns.Conv("system").msgs) do if m.x:find(what, 1, true) then n = n + 1 end end
    return n
end
sim.fire("CHAT_MSG_COMBAT_XP_GAIN", "Boar dies, you gain 120 experience.")
assert(count("120 experience") == 1, "experience lost")
DEFAULT_CHAT_FRAME:RegisterEvent("CHAT_MSG_SKILL")
sim.fire("CHAT_MSG_SKILL", "Your skill in Mining has increased to 76.")
assert(count("Mining") == 0, "the main frame prints it itself")
DEFAULT_CHAT_FRAME:AddMessage("Your skill in Mining has increased to 76.", 0.33, 0.33, 1, 7)
assert(count("Mining") == 1)''')


@test
def english_by_default_and_language_switches_live():
    c = Client()
    c.run('''
assert(ns.db.convs.system == nil or ns.db.convs.system.title == "System")
sim.chat("GUILD", "hi", "Bob One", "h") ns.Select("guild") sim.frame()
assert(ns.W.title:GetText() == "Guild" and ns.W.placeholder:GetText() == "Message")
ns.OpenSettings("general") ns.SetLanguage("uk") sim.frame()
assert(ns.W.title:GetText() == "Гільдія" and ns.W.empty:GetText() == "Тут ще немає повідомлень")
assert(BalachkaSettings.lang == "uk" and BalachkaSettingsPanel:IsShown())
ns.SetLanguage("en") sim.frame() assert(ns.W.title:GetText() == "Guild")''')


@test
def every_word_is_translated():
    src = {p.name: p.read_text() for p in ADDON.glob("*.lua")}
    uk = set(re.findall(r'^        \["(.*?)"\] = ".+",$', src["Locale.lua"], re.M))
    code = "\n".join(re.sub(r"--.*", "", s) for n, s in src.items() if n != "Locale.lua")
    used = set(re.findall(r'\bL\["(.*?)"\]', code)) | set(re.findall(r'ns\.Static\([\w.]+, "(.*?)"\)', code))
    used |= set(re.findall(r'(?:Put|Switch)\("\w+", "(.*?)"', code)) | set(re.findall(r'\{ "[a-z]+", "([^"]+)" \}', code))
    used |= {m for line in code.split("\n") if "IconButton(" in line or line.strip().startswith("end, \"") for m in re.findall(r', "([A-Z][^"]*)"\)', line)}
    assert len(used) > 80 and not used - uk, sorted(used - uk)
    allowed = {"Core.lua", "Mentions.lua"}  # the alphabet and "@всі"
    for name, s in src.items():
        if name not in allowed | {"Locale.lua"}:
            assert not re.search("[А-Яа-яІіЇїЄє]", re.sub(r"--.*", "", s)), name


@test
def each_chat_has_its_own_settings():
    c = fresh()
    c.run('''
ns.settings.autoCompact = false
local function click(page, label)
    ns.OpenSettings(page)
    local function walk(f)
        for _, x in ipairs(f.children) do
            if x.run and x.shown and x.text:GetText() == ns.L[label] then x.scripts.OnClick(x) return true end
            if walk(x) then return true end
        end
    end
    assert(walk(BalachkaSettingsPanel), label)
end
local function has(id, what)
    for _, m in ipairs(ns.db.convs[id] and ns.db.convs[id].msgs or {}) do if m.x:find(what, 1, true) then return true end end
    return false
end
-- loot: to the guild chat instead of System
click("guild", "Loot") click("system", "Loot")
sim.fire("CHAT_MSG_LOOT", "loot one") assert(has("guild", "loot one") and not has("system", "loot one"))
-- experience: to the party; without a party it falls back to System
click("party", "Experience") click("system", "Experience")
sim.fire("CHAT_MSG_COMBAT_XP_GAIN", "xp one") assert(has("system", "xp one") and not has("party", "xp one"))
IsInGroup = function(kind) return kind == nil end ns.SyncChannels()
sim.fire("CHAT_MSG_COMBAT_XP_GAIN", "xp two") assert(has("party", "xp two") and not has("system", "xp two"))
-- switched off everywhere: nowhere
click("system", "Honor") sim.fire("CHAT_MSG_COMBAT_HONOR_GAIN", "honor one") assert(not has("system", "honor one"))
-- lines from the game never push people's words out
sim.chat("GUILD", "important", "Bob One", "h")
for i = 1, 300 do sim.fire("CHAT_MSG_LOOT", "junk " .. i) end
assert(#ns.db.convs.guild.msgs == 200 and has("guild", "important"))
for i = 1, 210 do sim.chat("GUILD", "word " .. i, "Bob One", "h") end
sim.fire("CHAT_MSG_LOOT", "loot A") sim.chat("GUILD", "next", "Bob One", "h") sim.fire("CHAT_MSG_LOOT", "loot B")
assert(has("guild", "loot A") and has("guild", "loot B") and #ns.db.convs.guild.msgs == 200)
for _, k in ipairs({ "MONEY", "CURRENCY", "COMBAT_FACTION_CHANGE" }) do sim.fire("CHAT_MSG_" .. k, "line " .. k) assert(has("system", "line " .. k), k) end
-- notifications
ns.Select("say") ns.Toggle(false)
local g = ns.db.convs.guild ns.MarkRead(g) sim.rings = 0
sim.chat("GUILD", "plain", "Bob One", "h") assert(sim.rings == 0 and g.unread == 1 and ns.Pings().dms == 0)
click("guild", "Notify about every message") ns.Toggle(false) sim.uptime = 100
sim.chat("GUILD", "plain", "Bob One", "h") assert(sim.rings == 1 and BalachkaToast:IsShown() and ns.Pings().dms == 2)
click("guild", "Sound") click("guild", "Pop-up when the window is folded") click("guild", "Count unread messages") ns.HideToast() sim.uptime = 200
sim.chat("GUILD", "plain", "Bob One", "h") assert(sim.rings == 1 and not BalachkaToast:IsShown() and g.unread == 0)
sim.chat("GUILD", "@all go", "Bob One", "h") assert(g.alls == 1)
click("guild", "Notify about @mentions, replies and @all")
sim.chat("GUILD", "@all go", "Bob One", "h") assert(not g.alls)
sim.chat("WHISPER", "psst", "Anna Bell", "d") assert(BalachkaToast:IsShown())
ns.HideToast() click("dm", "Pop-up when the window is folded") sim.chat("WHISPER", "psst", "Anna Bell", "d") assert(not BalachkaToast:IsShown())
-- the list
local function listed(id) ns.Toggle(true) ns.Select("say") sim.frame() for _, e in ipairs(ns.W.entries) do if type(e) == "table" and e.id == id then return true end end return false end
assert(listed("guild") and listed("channel:Trade"))
click("guild", "Show in the chat list") click("channel:Trade", "Show in the chat list")
assert(not listed("guild") and not listed("channel:Trade") and ns.db.hidden.Trade)
assert(not BalachkaSettingsPanel:IsShown(), "opening a chat closes the settings")
SlashCmdList.BALACHKA("settings") assert(BalachkaSettingsPanel:IsShown())
BalachkaOpen.scripts.OnClick() assert(not BalachkaSettingsPanel:IsShown())''')


@test
def compact_view_shows_the_chosen_chats_and_hides_the_field():
    c = fresh()
    c.run('''
local W = ns.W
sim.chat("GUILD", "old line", "Bob One", "h")
BalachkaDB.opts.x = 77
ns.SetView("compact") sim.frame()
local function fed(what) for _, m in ipairs(W.feed.messages) do if m[1]:find(what, 1, true) then return true end end return false end
assert(W.feed:IsShown() and not W.full:IsShown() and not W.composer:IsShown() and BalachkaStrip:IsShown())
assert(fed("old line"))
sim.chat("GUILD", "new line", "Bob One", "h") sim.chat("CHANNEL", "wts junk", "Bob One", "h", "Trade - City")
assert(fed("new line") and not fed("wts junk"))
assert(ns.db.convs.guild.unread == 0 and ns.db.convs["channel:Trade"].unread == 1, "what is in sight is read")
sim.chat("GUILD", "@all go", "Bob One", "h") assert(ns.Pings().alls == 1)
-- typing
ns.Select("guild") BalachkaOpen.scripts.OnClick() sim.frame()
assert(W.composer:IsShown() and BalachkaStrip:IsShown() and W.target:GetText() == "Гільдія" and sim.focus == BalachkaInput)
BalachkaInput:SetText("hello") ns.Submit()
assert(sim.sent[1][2] == "GUILD" and not W.composer:IsShown() and BalachkaStrip:IsShown() and sim.focus == nil)
ns.Focus() BalachkaInput.scripts.OnTabPressed(BalachkaInput) assert(ns.active ~= "guild" and W.composer:IsShown())
BalachkaInput.scripts.OnEscapePressed(BalachkaInput) assert(not W.composer:IsShown())
-- its own place
BalachkaFrame:SetSize(300, 120) BalachkaFrame:ClearAllPoints() BalachkaFrame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 5, 6) ns.SavePlace(BalachkaFrame)
ns.SetView("full") sim.frame()
assert(BalachkaFrame.w == 640 and BalachkaDB.opts.x == 77 and W.full:IsShown() and W.composer:IsShown() and not W.feed:IsShown() and not BalachkaStrip:IsShown())
ns.SetView("compact") assert(BalachkaFrame.w == 300 and BalachkaFrame:GetLeft() == 5)
-- secret lines in a dungeon are seen too
sim.locked = true sim.secret["s1"] = true sim.fire("CHAT_MSG_PARTY", "s1", "Bob One") assert(fed("s1"))
sim.locked = false
ns.OpenSettings("general") assert(not ns.Compact() and BalachkaSettingsPanel:IsShown())''')


@test
def a_group_while_folded_since_the_start():
    c = Client('BalachkaSettings = { lang = "uk" } BalachkaDB = { opts = { collapsed = true, only = true } }')
    c.run('''
local grouped = true
IsInGroup = function(kind) return kind == nil and grouped end
sim.fire("GROUP_ROSTER_UPDATE") assert(ns.Compact() and ns.db.opts.auto and not BalachkaFrame:IsShown())
ns.Toggle(true) sim.frame() assert(ns.active == "party" and BalachkaFeed:IsShown())
grouped = false sim.fire("GROUP_ROSTER_UPDATE") assert(not ns.Compact())
for n = 250, 258 do
    for _, part in ipairs(ns.Split(("a"):rep(n) .. "||||" .. ("b"):rep(20))) do assert(not part:gsub("||", ""):find("|"), part) end
end''')


@test
def a_group_turns_the_compact_view_on_and_off():
    c = fresh()
    c.run('''
local grouped = false
IsInGroup = function(kind) return kind == nil and grouped end
local function set(v) grouped = v sim.fire("GROUP_ROSTER_UPDATE") sim.frame() end
set(true) assert(ns.Compact() and ns.active == "party")
set(false) assert(not ns.Compact())
set(true) ns.SetView("full") set(true) assert(not ns.Compact(), "the player's choice stays")
set(false) ns.SetView("compact") set(true) set(false) assert(ns.Compact(), "was compact before the group")
ns.SetView("full") ns.settings.autoCompact = false set(true) assert(not ns.Compact())''')


@test
def compact_view_replies_and_switches_chats_by_a_click():
    c = fresh()
    c.run('''
local W = ns.W
sim.chat("GUILD", "who tanks?", "Bob One", "h") sim.chat("SAY", "hello", "Ann Lee", "d") sim.chat("WHISPER", "psst", "Anna Bell", "d")
ns.SetView("compact") ns.Select("say") sim.frame()
local click = W.feed.scripts.OnHyperlinkClick
local line for _, m in ipairs(W.feed.messages) do if m[1]:find("who tanks", 1, true) then line = m[1] end end
-- the arrow by a message
local reply = line:match("|H(balachkareply:%d+)|h") click(W.feed, reply, "", "LeftButton")
assert(ns.active == "guild" and ns.replying.x == "who tanks?" and W.composer:IsShown() and W.noticeBar:IsShown())
BalachkaInput:SetText("me") ns.Submit()
assert(sim.sent[1][1] == "@Bob One, me" and sim.sent[1][2] == "GUILD" and not W.composer:IsShown())
-- the chat's name in a line
ns.Select("say") click(W.feed, line:match("|H(balachkachat:.-)|h"), "", "LeftButton") assert(ns.active == "guild" and W.composer:IsShown())
-- the menu of the author knows the message
click(W.feed, line:match("|H(player:.-)|h"), "", "RightButton")
assert(BalachkaMenu.children[1].text:GetText() == "Відповісти на це повідомлення") BalachkaMenuShade:Hide()
-- the row of chats
sim.frame()
local function chip(name) for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id and b.text:GetText() == name then return b end end end
assert(chip("Гільдія") and chip("Поруч") and chip("Anna Bell") and not chip("Trade") and not chip("General"))
BalachkaInput:SetText("draft") chip("Anna Bell").scripts.OnClick() sim.frame()
assert(ns.active == "dm:Anna Bell" and BalachkaInput:GetText() == "draft" and chip("Anna Bell").bg.shown and not chip("Поруч").bg.shown)
-- a narrow window keeps the open chat in the row
BalachkaFrame:SetSize(260, 120) ns.Select("say") sim.frame() assert(chip("Поруч"))''')


@test
def compact_row_keeps_what_was_put_there():
    c = fresh()
    c.run('''
local function chip(name) for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id and b.text:GetText() == name then return b end end end
for i = 1, 5 do sim.chat("GUILD", "g" .. i, "Bob One", "h") end
sim.chat("GUILD", "@all go", "Bob One", "h")
for i = 1, 25 do sim.chat("WHISPER", "w", "Ann L" .. ("e"):rep(i), "d") end
ns.SetView("compact") sim.frame()
-- plain lines now in sight are read, a call is still counted
assert(ns.db.convs.guild.unread == 1 and ns.Pings().alls == 1)
ns.Toggle(false) sim.chat("GUILD", "later", "Bob One", "h") assert(ns.db.convs.guild.unread == 2)
ns.Toggle(true) assert(ns.db.convs.guild.unread == 1)
-- the menu has the channels however many dialogs there are
BalachkaStrip.more.scripts.OnClick(BalachkaStrip.more)
local general, lines = nil, 0
for _, b in ipairs(BalachkaMenu.children) do if b.shown and b.run then lines = lines + 1 if b.text:GetText():find("General") then general = b end end end
assert(general and lines == 18, lines) general.scripts.OnClick(general)
-- and General stays in a row full of whispers
ns.Select("guild") sim.frame() assert(chip("General") and chip("Гільдія"))''')


@test
def compact_view_filters_by_chat():
    c = fresh()
    c.run('''
local W = ns.W
local function chip(name) for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id and b.text:GetText() == name then return b end end end
local function feed() local t = {} for _, m in ipairs(W.feed.messages) do t[#t + 1] = m[1] end return table.concat(t, "\\n") end
local function press(name, button) sim.frame() local b = chip(name) b.scripts.OnClick(b, button or "LeftButton") sim.frame() end
sim.chat("GUILD", "from guild", "Bob One", "h") sim.chat("SAY", "from say", "Ann Lee", "d")
BalachkaFrame:SetSize(640, 400) ns.SetView("compact") BalachkaFrame:SetSize(500, 170) sim.frame()
assert(chip("Усі").bg.shown and feed():find("from guild") and feed():find("from say"))
-- one chat alone; the others are counted beside their names
press("Гільдія") assert(chip("Гільдія").bg.shown and not chip("Усі").bg.shown and feed():find("from guild") and not feed():find("from say"))
sim.chat("SAY", "say again", "Ann Lee", "d") sim.chat("GUILD", "guild again", "Bob One", "h") sim.frame()
assert(feed():find("guild again") and not feed():find("say again") and chip("Поруч").count:GetText() == "1" and ns.db.convs.guild.unread == 0)
-- Tab takes the next chat, and the feed goes along
BalachkaInput:SetText("") ns.NextChat() sim.frame() assert(ns.active == "say" and feed():find("say again") and not feed():find("guild again"))
-- a chat from the menu is shown even when it is not in the common feed, and stays in the row after Tab
sim.chat("CHANNEL", "from general", "Bob One", "h", "General - City")
sim.frame() assert(not chip("General")) BalachkaStrip.more.scripts.OnClick(BalachkaStrip.more)
for _, b in ipairs(BalachkaMenu.children) do if b.shown and b.text:GetText():find("General") then b.scripts.OnClick(b) end end
sim.frame() assert(ns.active == "channel:General" and feed():find("from general") and not feed():find("from say"))
ns.NextChat() sim.frame() assert(ns.active ~= "channel:General" and chip("General"))
press("Усі") assert(feed():find("say again") and feed():find("guild again") and not feed():find("from general") and ns.db.convs.say.unread == 0 and chip("General"))
-- under the lockdown everything comes, whatever the filter; it is back afterwards
press("Гільдія") sim.locked = true sim.secret.s9 = true sim.chat("SAY", "s9", "Ann Lee", "d") ns.Changed() sim.frame() assert(feed():find("s9") and chip("Усі").bg.shown)
sim.locked = false ns.Changed() sim.frame() assert(not feed():find("s9") and chip("Гільдія").bg.shown)
press("General", "RightButton") for _, b in ipairs(BalachkaMenu.children) do if b.shown and b.text:GetText() == "Прибрати з ряду" then b.scripts.OnClick(b) end end
sim.frame() assert(not chip("General"))
-- a group starts with all the chats
ns.SetView("full") IsInGroup = function(kind) return kind == nil end BalachkaInput:ClearFocus() sim.fire("GROUP_ROSTER_UPDATE") sim.frame() assert(ns.Compact() and chip("Усі").bg.shown and ns.active == "party")''')


@test
def group_and_view_changes_do_not_break_what_is_open():
    c = fresh()
    c.run('''
local W, grouped = ns.W, false
IsInGroup = function(kind) return kind == nil and grouped end
local function group(v) grouped = v sim.fire("GROUP_ROSTER_UPDATE") end
-- leaving while typing in the compact view
group(true) ns.Focus() group(false) assert(ns.Compact()) BalachkaInput.scripts.OnEscapePressed(BalachkaInput) sim.tick() assert(not ns.Compact())
-- joining while typing: neither the settings nor the copy box are broken
ns.Focus() group(true) ns.OpenSettings() assert(not ns.Compact() and BalachkaSettingsPanel:IsShown()) sim.tick() assert(not ns.Compact())
ns.CloseSettings() assert(ns.Compact())
ns.SetView("full") group(false) ns.Focus() group(true) ns.CopyText("x") sim.tick() assert(W.copy:IsShown() and not ns.Compact())
W.copy:Hide() sim.tick() assert(ns.Compact())
-- the channels panel and the hints go away
ns.SetView("full") ns.ToggleChannels() ns.SetView("compact") assert(not BalachkaChannels:IsShown())
ns.Focus() BalachkaInput:SetText("@") BalachkaInput.scripts.OnEscapePressed(BalachkaInput) assert(not BalachkaHints:IsShown()) BalachkaInput:SetText("")
-- a mention goes to the chat of the line
ns.Select("say") sim.chat("GUILD", "hey", "Bob One", "h")
ns.PlayerMenu("Bob One", nil, ns.db.convs.guild.msgs[1], ns.db.convs.guild)
for _, b in ipairs(BalachkaMenu.children) do if b.shown and b.text:GetText() == "Згадати в цьому чаті" then b.scripts.OnClick(b) end end
assert(ns.active == "guild" and BalachkaInput:GetText() == "@Bob One ") BalachkaInput:SetText("/y hello") ns.Submit() assert(not W.composer:IsShown())
-- opening one waiting chat leaves the others unread
ns.Select("guild") ns.Toggle(false) sim.chat("GUILD", "@all x", "Bob One", "h") sim.chat("WHISPER", "psst", "Ann Lee", "d")
ns.OpenWaiting() assert(ns.active == "dm:Ann Lee" and ns.Pings().alls == 1 and ns.Pings().dms == 0)
-- under the lockdown a channel follows its own settings
ns.SetView("compact") sim.locked = true sim.secret.s1, sim.secret.s2 = true, true
local n = #W.feed.messages sim.chat("CHANNEL", "s1", "Bob One", "h", "Trade - City") assert(#W.feed.messages == n)
ns.settings.chats["channel:Trade"] = { feed = true } sim.chat("CHANNEL", "s2", "Bob One", "h", "Trade - City") assert(#W.feed.messages == n + 1)
sim.locked = false
-- the way back survives a reload with the settings open
ns.OpenSettings() assert(BalachkaDB.opts.after == "hand")''')


@test
def compact_view_from_the_settings():
    c = fresh()
    c.run('''
function switch(label)
    local function walk(f) for _, x in ipairs(f.children) do if x.run and x.shown and x.text:GetText() == label then x.scripts.OnClick(x) return true end if walk(x) then return true end end end
    assert(walk(BalachkaSettingsPanel), label)
end
ns.OpenSettings("general") switch("Увімкнути зараз")
assert(ns.Compact() and not BalachkaSettingsPanel:IsShown() and ns.W.feed:IsShown())
-- the settings opened from it come back to it, or not, if switched off there
BalachkaStrip.gear.scripts.OnClick(BalachkaStrip.gear) assert(not ns.Compact() and BalachkaSettingsPanel:IsShown()) ns.CloseSettings() assert(ns.Compact())
ns.OpenSettings() switch("Увімкнути зараз") ns.CloseSettings() assert(not ns.Compact())
-- switched on while already in a group
IsInGroup = function(kind) return kind == nil end
ns.settings.autoCompact = false sim.fire("GROUP_ROSTER_UPDATE") assert(not ns.Compact())
ns.OpenSettings() switch("Вмикати самому в групі та рейді") ns.CloseSettings() assert(ns.Compact())
IsInGroup = function() return false end sim.fire("GROUP_ROSTER_UPDATE") assert(not ns.Compact())
-- joining under open settings takes effect when they close
ns.OpenSettings() IsInGroup = function(kind) return kind == nil end sim.fire("GROUP_ROSTER_UPDATE") assert(not ns.Compact())
ns.CloseSettings() assert(ns.Compact())''')


@test
def right_click_on_a_player_opens_a_menu():
    c = fresh()
    c.run('''
sim.channels[3] = { 3, "tavern", false } sim.channels[4] = { 4, "TradeLocal", false } sim.channels[5] = { 5, "Bazaar", false } ns.SyncChannels()
assert(ns.CanAll(ns.Conv("channel", "tavern")) and not ns.CanAll(ns.Conv("channel", "TradeLocal")) and not ns.CanAll(ns.Conv("channel", "Bazaar")))
sim.chat("GUILD", "hi", "Bob-One", "h") ns.Select("guild") sim.frame()
local who
local function walk(f) for _, x in ipairs(f.children) do if x.scripts.OnClick and x.regions[1] and x.regions[1].text == "Bob One" then who = who or x end walk(x) end end
walk(ns.W.content)
local function pick(label)
    who.scripts.OnClick(who, "RightButton") assert(BalachkaMenu:IsVisible())
    for _, b in ipairs(BalachkaMenu.children) do if b.shown and b.text:GetText() == label then b.scripts.OnClick(b) assert(not BalachkaMenu:IsVisible()) return end end
    error("no item " .. label)
end
pick("Запросити в групу") assert(sim.invited == "Bob-One")
who.scripts.OnClick(who, "RightButton")
for _, b in ipairs(BalachkaMenu.children) do local t = b.text:GetText() assert(not (b.shown and (t:find("Trade") or t:find("Bazaar"))), t) end
pick("Відповісти на це повідомлення") assert(ns.replying and ns.replying.x == "hi") ns.StopEdit()
pick("Запросити в tavern") assert(sim.invited[1] == "tavern" and sim.invited[2] == "Bob-One")
pick("Додати в друзі") assert(sim.befriended == "Bob-One")
pick("Згадати в цьому чаті") assert(BalachkaInput:GetText() == "@Bob One ")
pick("Скопіювати нік") assert(ns.W.copy:IsShown())
pick("Написати в особисті") assert(ns.active == "dm:Bob One")
assert(ChatFrame1EditBox.alpha == 0) ChatFrame1EditBox:Deactivate() assert(ChatFrame1EditBox.alpha == 0)''')


@test
def switched_off_leaves_nothing_behind():
    c = fresh()
    c.run('''
function switch(page, label)
    ns.OpenSettings(page)
    local function walk(f) for _, x in ipairs(f.children) do if x.run and x.shown and x.text:GetText() == ns.L[label] then x.scripts.OnClick(x) return true end if walk(x) then return true end end end
    assert(walk(BalachkaSettingsPanel), label)
end
-- hiding the open channel holds after folding
ns.Select("channel:Trade") switch("channel:Trade", "Show in the chat list") assert(BalachkaSettingsPanel:IsShown() and ns.active == "say")
ns.Toggle(false) ns.Toggle(true) assert(ns.db.hidden.Trade)
-- under the settings nothing is read, and the hints go away
ns.Select("guild") BalachkaInput:SetText("hi @") assert(BalachkaHints:IsShown())
ns.OpenSettings() assert(not BalachkaHints:IsShown())
sim.chat("GUILD", "@Славко Гай, go", "Bob One", "h") assert(ns.Pings().replies == 1)
sim.chat("GUILD", "@all go", "Bob One", "h") assert(ns.Pings().alls == 1)
switch("guild", "Notify about @mentions, replies and @all") assert(ns.Pings().alls + ns.Pings().replies == 0)
switch("guild", "Count unread messages") assert(ns.db.convs.guild.unread == 0)
-- a picture calls too
ns.Toggle(false) sim.rings = 0 sim.uptime = 500
''')
    c.g.pic = picture()
    c.run('''
ns.Conv("dm", "Bob One", "Bob-One")
for i = 1, 40 do local part = pic:sub((i - 1) * 220 + 1, i * 220) if part == "" then break end ns.OnAddonMessage("Balachka", ("I:9:%d:%d:%s"):format(i, math.ceil(#pic / 220), part), "WHISPER", "Bob-One") end
assert(ns.Pings().dms == 1 and sim.rings == 1 and BalachkaToast:IsShown())
-- in a dungeon the switched off lines stay off
switch("system", "Loot") sim.locked = true sim.fire("CHAT_MSG_LOOT", "junk")
for _, m in ipairs(ns.W.secret.messages) do assert(m[1] ~= "junk") end''')


@test
def level_by_who_and_prints_and_bnet():
    c = fresh()
    c.run('''
sim.chat("WHISPER", "hi", "Bob One", "h")
sim.who = { fullName = "Bob One", level = 17, filename = "HUNTER" }
ns.AskLevel(BalachkaDB.convs["dm:Bob One"]) sim.fire("WHO_LIST_UPDATE")
assert(ns.Describe("Bob One") == "Мисливець · 17" and sim.whoq == "x-Bob-One")
assert(LFGWhoListFrame:IsEventRegistered("WHO_LIST_UPDATE") and ns.asking == nil)
ns.AskLevel(BalachkaDB.convs["dm:Bob One"]) sim.later() assert(ns.asking == nil)
sim.levels = { h = 18 } sim.chat("WHISPER", "ding", "Bob One", "h")
assert(ns.Describe("Bob One") == "Мисливець · 18")
print("from an addon")
assert(BalachkaDB.convs.system.msgs[1].x == "from an addon")
DEFAULT_CHAT_FRAME:AddMessage("[Guild] dup", 1, 1, 1, 2)
assert(#BalachkaDB.convs.system.msgs == 1)
DEFAULT_CHAT_FRAME:AddMessage("Bob is AFK", 1, 1, 1, 3)
assert(#BalachkaDB.convs.system.msgs == 2)
sim.chat("BN_WHISPER", "yo", "|Kq1|k", nil, nil, 7)
ns.Select("bn:Koval#2147") BalachkaInput:SetText("re") ns.Submit()
assert(sim.sent[1][2] == "BN" and sim.sent[1][3] == 7)
ns.Select("say") BalachkaReply.scripts.OnClick() assert(ns.active == "bn:Koval#2147")''')


@test
def history_is_capped_and_size_changes_layout():
    c = fresh()
    c.run('''
ns.Select(ns.Conv("guild").id)
for i = 1, 260 do sim.chat("GUILD", "line " .. i, "Bob One", "h") end
assert(#BalachkaDB.convs.guild.msgs == 200)
local h = ns.W.content:GetHeight()
ns.SetTextSize(4) sim.frame()
assert(ns.W.content:GetHeight() > h and ns.W.AtBottom())
ns.W.scroll.scripts.OnMouseWheel(ns.W.scroll, 5)
sim.chat("GUILD", "new", "Bob One", "h")
assert(BalachkaDB.convs.guild.unread == 1 and ns.W.down:IsShown())''')


@test
def text_contrast_is_readable():
    c = fresh()
    c.run('names = {} for k in pairs(ns.CLASS) do names[#names + 1] = k end')

    def lum(rgb):
        v = [x / 12.92 if x <= .03928 else ((x + .055) / 1.055) ** 2.4 for x in rgb]
        return .2126 * v[0] + .7152 * v[1] + .0722 * v[2]

    def ratio(a, b):
        a, b = sorted((lum(a), lum(b)), reverse=True)
        return (a + .05) / (b + .05)
    col = {k: [v[1], v[2], v[3]] for k, v in c.run("return ns.color").items()}
    pairs = [("text", b) for b in ("window", "sidebar", "active", "input", "bubble", "bubbleOut")] + [
        ("muted", b) for b in ("window", "sidebar", "active", "input")] + [("quote", "bubble"), ("quote", "bubbleOut"), ("accent", "bubble"), ("accent", "bubbleOut")] + [("link", "bubble"), ("link", "bubbleOut"), ("onAccent", "accent")] + [(n, b) for n in ("guild", "friend", "other", "mention") for b in ("window", "sidebar", "active", "bubble", "bubbleOut")] + [("text", "bubblePing"), ("quote", "bubblePing"), ("mention", "bubblePing"), ("onAccent", "mention")]
    low = min((ratio(col[a], col[b]), a, b) for a, b in pairs)
    cls = min((ratio(c.run(f"return {{ ns.ClassColor(names[{i}]) }}").values(), col["window"]), i) for i in range(1, 10))
    print(f"      lowest contrast: {low[0]:.1f} ({low[1]} on {low[2]}); class names {cls[0]:.1f}")
    for item in ("9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000"):
        out = c.run(f'return ns.Render("|cff{item}|Hitem:1|h[A]|h|r")')[4:10]
        rgb = [int(out[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        assert min(ratio(rgb, col["bubble"]), ratio(rgb, col["bubbleOut"])) >= 4.5, (item, out)
    assert low[0] >= 4.5 and cls[0] >= 4.5


@test
def every_widget_method_and_event_exists_in_the_client():
    known = set((ROOT / "tools/client_api_1.60.1.txt").read_text().split())
    src = "\n".join(p.read_text() for p in ADDON.glob("*.lua"))
    lua = {"gsub", "find", "match", "sub", "byte", "upper", "lower", "rep", "format", "Set"}
    # GameTooltip and ScrollingMessageFrame methods come from the client and its Lua, not the generated docs.
    lua |= {"SetOwner", "SetHyperlink", "ScrollUp", "ScrollDown"}
    used = set(re.findall(r"[\w\)\]]:([A-Za-z]+)\(", src)) - lua
    used |= {f"{a}.{b}" for a, b in re.findall(r"\b(C_\w+)\.(\w+)", src)}
    used |= set(re.findall(r'"((?:CHAT_MSG|PLAYER|GUILD|FRIENDLIST|GROUP|UPDATE|WHO|ADDON|CHANNEL|BN|TRADE)_[A-Z_]+)"', src)) | set(re.findall(r"\b(CHAT_MSG_\w+) =", src))
    missing = sorted(used - known)
    assert not missing, missing


if __name__ == "__main__":
    bad = 0
    for t in TESTS:
        try:
            t()
            print("ok   ", t.__name__)
        except Exception:
            bad += 1
            print("FAIL ", t.__name__)
            traceback.print_exc(limit=-2)
    sys.exit(bad > 0)
