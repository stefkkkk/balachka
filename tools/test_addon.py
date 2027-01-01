"""Behaviour checks: python tools/test_addon.py"""
import contextlib
import io
import os
import re
import sys
import traceback
from concurrent.futures import ProcessPoolExecutor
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
    assert "|Hbalachka:https://prnt.sc/abc123|h|T" in shot and "Скриншот • prnt.sc|h" in shot, shot
    assert "Скриншот • a.b.com" in c.run('return ns.Render("https://a.b.com/x/y.PNG?w=1")')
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
assert(#sim.addon == 2 and BalachkaDB.convs["dm:Fake 1"] == nil)''')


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
assert(#ns.W.secret.messages == 1 and #BalachkaDB.convs.party.msgs == 0)
sim.chat("WHISPER_INFORM", "s3cret", "Bob One", "h")
assert(ns.W.secret.messages[2][1]:find("Ти »", 1, true))
DEFAULT_CHAT_FRAME:AddMessage("You receive loot", 1, 1, 1, 3)
assert(#ns.W.secret.messages == 3)
BalachkaInput:SetText("x") ns.Submit()
assert(#sim.sent == 0)
sim.combat = true sim.instance = false sim.locked = false sim.fire("PLAYER_ENTERING_WORLD")
assert(next(sim.bindings) == nil)
sim.combat = false sim.fire("PLAYER_REGEN_ENABLED")
assert(sim.bindings.ENTER == "BalachkaOpen" and ns.W.scroll:IsShown())
-- a dungeon without the lockdown: Enter writes to the chat chosen in our window
ns.SetView("compact") IsInGroup = function() return true end ns.Select("party") sim.instance = true sim.fire("PLAYER_ENTERING_WORLD") sim.frame() assert(sim.bindings.ENTER == "BalachkaOpen")
BalachkaOpen.scripts.OnClick() assert(BalachkaInput:HasFocus()) BalachkaInput:SetText("hi") ns.Submit() assert(sim.sent[1][1] == "hi" and sim.sent[1][2] == "PARTY") BalachkaInput:ClearFocus()
-- the lockdown begins in combat: the keys stay ours, but our field does not open, or the "/" would go into it
sim.combat = true sim.locked = true sim.fire("ADDON_RESTRICTION_STATE_CHANGED") sim.frame() assert(sim.bindings.ENTER == "BalachkaOpen") ns.db.opts.lastWhisper = "party"
BalachkaOpen.scripts.OnClick() BalachkaReply.scripts.OnClick() assert(not BalachkaInput:HasFocus() and #sim.errors == 2 and sim.errors[1]:find("/p", 1, true))
ns.WhisperTo("Bob One") assert(not BalachkaInput:HasFocus() and #sim.errors == 3) -- nor by a click on a name
BalachkaInput:SetFocus() BalachkaInput:SetText("typed before") local sent = #sim.sent ns.Submit() assert(#sim.sent == sent and BalachkaInput:GetText() == "typed before" and ns.W.notice:GetText():find("Esc", 1, true)) BalachkaInput:SetText("") BalachkaInput:ClearFocus()
sim.combat = false sim.fire("PLAYER_REGEN_ENABLED") assert(next(sim.bindings) == nil) sim.locked = false sim.fire("ADDON_RESTRICTION_STATE_CHANGED") assert(sim.bindings.ENTER == "BalachkaOpen")''')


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
ns.Toggle(false) BalachkaPill.scripts.OnClick() assert(ns.active == "guild") sim.frame() ns.ScrollDown()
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
assert(ns.W.title:GetText():match("|t (.+)$") == "Guild" and ns.W.placeholder:GetText() == "Message")
ns.OpenSettings("general") ns.SetLanguage("uk") sim.frame()
assert(ns.W.title:GetText():match("|t (.+)$") == "Гільдія" and ns.W.empty:GetText() == "Тут ще немає повідомлень")
assert(BalachkaSettings.lang == "uk" and BalachkaSettingsPanel:IsShown())
ns.SetLanguage("en") sim.frame() assert(ns.W.title:GetText():match("|t (.+)$") == "Guild")''')


@test
def every_word_is_translated():
    src = {p.name: p.read_text() for p in ADDON.glob("*.lua")}
    uk = set(re.findall(r'^        \["(.*?)"\] = ".+",$', src["Locale.lua"], re.M))
    code = "\n".join(re.sub(r"--.*", "", s) for n, s in src.items() if n != "Locale.lua")
    used = set(re.findall(r'\bL\["(.*?)"\]', code)) | set(re.findall(r'ns\.Static\([\w.]+, "(.*?)"\)', code))
    used |= set(re.findall(r'(?:Put|Switch)\("\w+", "(.*?)"', code)) | set(re.findall(r'\{ "[a-z]+", "([^"]+)" \}', code))
    used |= {m for line in code.split("\n") if "IconButton(" in line or line.strip().startswith("end, \"") for m in re.findall(r', "([A-Z][^"]*)"\)', line)}
    assert len(used) > 80 and not used - uk, sorted(used - uk)
    allowed = {"Core.lua", "Mentions.lua", "Spam.lua"}  # the alphabet, "@всі", words of sellers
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
for i = 1, 900 do sim.fire("CHAT_MSG_LOOT", "junk " .. i) end
assert(#ns.db.convs.guild.msgs < 400 and not ns.db.convs.guild.old and has("guild", "important"))
for i = 1, 210 do sim.chat("GUILD", "word " .. i, "Bob One", "h") end
sim.fire("CHAT_MSG_LOOT", "loot A") sim.chat("GUILD", "next", "Bob One", "h") sim.fire("CHAT_MSG_LOOT", "loot B")
assert(has("guild", "loot A") and has("guild", "loot B") and #ns.db.convs.guild.msgs < 400)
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
local function fed(what) for _, m in ipairs((ns.Locked() and W.feedPlain or W.feed).messages) do if m[1]:find(what, 1, true) then return true end end return false end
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
assert(sim.sent[1][2] == "GUILD" and W.composer:IsShown() and sim.focus == BalachkaInput and BalachkaInput:GetText() == "") -- the next message can be typed at once
BalachkaInput:SetText("/dance") ns.Submit() assert(sim.focus == BalachkaInput)
ns.Submit() assert(sim.focus == nil and not W.composer:IsShown() and BalachkaStrip:IsShown()) -- Enter in the empty field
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
local click = W.feedPlain.scripts.OnHyperlinkClick
local line for _, m in ipairs(W.feed.messages) do if m[1]:find("who tanks", 1, true) then line = m[1] end end
-- a reply from the menu of the name
click(W.feed, line:match("|H(player:[^|]+)|h"), "", "RightButton")
for _, b in ipairs(BalachkaMenu.children) do if b.shown and b.run and b.text:GetText() == ns.L["Reply to this message"] then b.scripts.OnClick(b) break end end
assert(ns.active == "guild" and ns.replying.x == "who tanks?" and W.composer:IsShown() and W.noticeBar:IsShown())
BalachkaInput:SetText("me") ns.Submit()
assert(sim.sent[1][1] == "@Bob One, me" and sim.sent[1][2] == "GUILD" and W.composer:IsShown() and not ns.replying and not W.noticeBar:IsShown())
BalachkaInput.scripts.OnEscapePressed(BalachkaInput) assert(not W.composer:IsShown())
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
def shift_click_puts_links_into_the_field():
    c = fresh()
    c.run('''
local item, quest = "|cffffffff|Hitem:2589|h[Linen Cloth]|h|r", "|cffffff00|Hquest:783:1|h[A Threat Within]|h|r"
local later C_Timer.After = function(_, f) later = f end
-- closed: the click keeps its other meaning, and other addons see no open field
BalachkaInput:ClearFocus() BalachkaInput:SetText("") ChatFrameUtil.InsertLink(item)
assert(not ChatEdit_InsertLink(quest) and ChatEdit_GetActiveWindow() == nil and BalachkaInput:GetText() == "" and not later)
sim.gamebox = {} assert(ChatEdit_GetActiveWindow() == sim.gamebox) sim.gamebox = nil
for _, view in ipairs({ "full", "compact" }) do
    ns.SetView(view) sim.frame() ns.Select("guild") ns.Focus() BalachkaInput:SetText("")
    -- the game's bags, and addons by the old names
    ChatFrameUtil.InsertLink(item) assert(BalachkaInput:GetText() == item, BalachkaInput:GetText()) later()
    assert(ChatEdit_GetActiveWindow() == BalachkaInput and ChatEdit_InsertLink(quest) == true and BalachkaInput:GetText() == item .. quest)
    later()
end
-- the click's other meaning is taken back: tracking in either direction, the splitting of a stack
sim.watched[783] = true ChatFrameUtil.InsertLink(quest) sim.watched[783] = nil later() assert(sim.watched[783])
sim.watched[783] = nil ChatFrameUtil.InsertLink(quest) sim.watched[783] = true later() assert(not sim.watched[783])
ChatFrameUtil.InsertLink(item) StackSplitFrame:Show() later() assert(not StackSplitFrame:IsShown())
-- and the message goes with the link whole
BalachkaInput:SetText("need ") ChatEdit_InsertLink(quest) sim.sent = {} ns.Submit()
assert(sim.sent[1][1] == "need " .. quest, sim.sent[1][1])''')


@test
def starts_when_the_fonts_are_not_loaded_yet():
    for theme in ("calm", "warcraft"):
        c = Client('sim.cold = true BalachkaSettings = { lang = "uk", theme = "%s" } BalachkaDB = { opts = { view = "compact" } }' % theme)
        c.run('''
local W = ns.W
assert(W.frame:IsShown() and W.title:GetFont() and W.input:GetFont() and W.feedPlain:GetFont())
sim.chat("WHISPER", "hi", "Ann Lee", "d") ns.SetView("full") ns.Select("dm:Ann Lee") ns.OpenSettings() sim.frame() ns.CloseSettings()
local plex = select(1, W.title:GetFont()):find("IBMPlex", 1, true)
assert(not plex)
sim.wait() -- still not loaded: tried again
sim.cold = false sim.wait()
for _, o in ipairs({ W.title, W.input, W.feedPlain, W.search }) do
    local file, size = o:GetFont()
    assert((file:find("IBMPlex", 1, true) ~= nil) == (ns.Theme() == "calm") and size >= 12, file)
end''')


@test
def texts_drawn_before_the_fonts_are_ready_are_drawn_again():
    for lock in ("false", "true"):  # started in a dungeon too
        c = Client('''sim.cold = true sim.locked = LOCK sim.due = {} C_Timer.After = function(d, f) if d == 0 then f() else table.insert(sim.due, f) end end
BalachkaSettings = { lang = "uk" } BalachkaDB = { opts = { view = "compact" } }'''.replace("LOCK", lock))
        c.run('''
local function chip() for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id == "" then return b.text end end end
assert(chip():GetText() == "Усі" and chip().blank)
sim.cold = false
for _ = 1, 9 do local due = sim.due sim.due = {} for _, f in ipairs(due) do f() end sim.frame() end
assert(#sim.due == 0, "the timers must end")
assert(chip():GetText() == "Усі" and not chip().blank and chip():GetFont():find("Plex"))''')


@test
def a_failed_start_leaves_the_games_chat_and_says_why():
    c = fresh()
    c.run('''
local said = {}
hooksecurefunc(DEFAULT_CHAT_FRAME, "AddMessage", function(_, t) said[#said + 1] = t end)
assert(not ns.Start(function() error("boom") end) and said[2]:find("boom", 1, true) and not ns.W.frame:IsShown())''')


@test
def compact_view_filters_by_chat():
    c = fresh()
    c.run('''
local W = ns.W
local function chip(name) for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id and b.text:GetText() == name then return b end end end
local function feed() local t = {} for _, m in ipairs((ns.Locked() and W.feedPlain or W.feed).messages) do t[#t + 1] = m[1] end return table.concat(t, "\\n") end
local function press(name, button) sim.frame() local b = chip(name) b.scripts.OnClick(b, button or "LeftButton") sim.frame() end
sim.chat("GUILD", "from guild", "Bob One", "h") sim.chat("SAY", "from say", "Ann Lee", "d")
BalachkaFrame:SetSize(640, 400) ns.SetView("compact") BalachkaFrame:SetSize(500, 170) sim.frame()
assert(chip("Усі").bg.shown and feed():find("from guild") and feed():find("from say"))
-- one chat alone; the others are counted beside their names
press("Гільдія") assert(sim.focus == nil and not W.composer:IsShown()) -- running goes on
ns.Focus() assert(W.composer:IsShown() and W.target:GetText() == "Гільдія") BalachkaInput:ClearFocus() sim.frame()
assert(chip("Гільдія").bg.shown and not chip("Усі").bg.shown and feed():find("from guild") and not feed():find("from say"))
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
-- under the lockdown the chat chosen stays alone and another can be chosen; whispers always come, who wrote them is secret
press("Гільдія") sim.locked = true for _, k in ipairs({ "s-say", "s-guild", "s-dm" }) do sim.secret[k] = true end ns.Changed() sim.frame() assert(chip("Гільдія").bg.shown and feed():find("guild again") and not feed():find("say again"))
sim.chat("SAY", "s-say", "Ann Lee", "d") sim.chat("GUILD", "s-guild", "Bob One", "h") sim.chat("WHISPER", "s-dm", "Ann Lee", "d") sim.frame() assert(feed():find("s%-guild") and feed():find("s%-dm") and not feed():find("s%-say"))
press("Поруч") assert(ns.active == "say" and chip("Поруч").bg.shown and feed():find("say again.*s%-say") and feed():find("s%-dm") and not feed():find("s%-guild"))
press("Усі") assert(feed():find("s%-say.*s%-guild") and feed():find("guild again")) BalachkaStrip.more.scripts.OnClick(BalachkaStrip.more) assert(BalachkaMenuShade:IsShown()) BalachkaMenuShade:Hide()
press("Гільдія") sim.locked = false ns.Changed() sim.frame() sim.frame() assert(feed():find("guild again") and not feed():find("s%-") and chip("Гільдія").bg.shown)
for _, c in pairs(ns.db.convs) do for _, m in ipairs(c.msgs) do assert(not sim.secret[m.x]) end end
press("General", "RightButton") for _, b in ipairs(BalachkaMenu.children) do if b.shown and b.text:GetText() == "Прибрати з ряду" then b.scripts.OnClick(b) end end
sim.frame() assert(not chip("General"))
-- a group starts with all the chats
ns.SetView("full") IsInGroup = function(kind) return kind == nil end BalachkaInput:ClearFocus() sim.fire("GROUP_ROSTER_UPDATE") sim.frame() assert(ns.Compact() and chip("Усі").bg.shown and ns.active == "party")''')


@test
def dialogs_are_closed_from_the_compact_row():
    c = fresh()
    c.run('''
local W, L = ns.W, ns.L
local function chip(name) for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id and b.text:GetText() == name then return b end end end
sim.chat("WHISPER", "one", "Ann Lee", "d") sim.chat("WHISPER", "two", "Bob One", "h") sim.chat("GUILD", "hey", "Bob One", "h")
ns.SetView("compact") sim.frame() assert(not chip("Ann Lee").close:IsShown() and not chip("Гільдія").close:IsShown())
-- the cross of the dialog shown alone: all the chats come back, and the unsent whisper does not go to another chat
chip("Ann Lee").scripts.OnClick(chip("Ann Lee"), "LeftButton") sim.frame() assert(chip("Ann Lee").close:IsShown() and not chip("Bob One").close:IsShown())
ns.Focus() BalachkaInput:SetText("a secret") chip("Ann Lee").close.scripts.OnClick() sim.frame()
assert(not chip("Ann Lee") and chip("Усі").bg.shown and BalachkaInput:GetText() == "" and not W.composer:IsShown() and #ns.db.convs["dm:Ann Lee"].msgs == 1)
-- a right click closes one that is not open; the filter stays
chip("Гільдія").scripts.OnClick(chip("Гільдія"), "LeftButton") sim.frame() assert(not chip("Гільдія").close:IsShown())
chip("Bob One").scripts.OnClick(chip("Bob One"), "RightButton")
for _, b in ipairs(BalachkaMenu.children) do if b.shown and b.run and b.text:GetText() == L["Close the dialog"] then b.scripts.OnClick(b) break end end
sim.frame() assert(not chip("Bob One") and ns.active == "guild" and chip("Гільдія").bg.shown)
-- the next message brings it back
sim.chat("WHISPER", "again", "Ann Lee", "d") assert(chip("Ann Lee"))''')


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
assert(ns.active == "guild" and BalachkaInput:GetText() == "@Bob One ") BalachkaInput:SetText("/y hello") ns.Submit() assert(W.composer:IsShown()) BalachkaInput.scripts.OnEscapePressed(BalachkaInput) assert(not W.composer:IsShown())
-- opening one waiting chat leaves the others unread
ns.Select("guild") ns.Toggle(false) sim.chat("GUILD", "@all x", "Bob One", "h") sim.chat("WHISPER", "psst", "Ann Lee", "d")
ns.OpenWaiting() sim.frame() assert(ns.active == "dm:Ann Lee" and ns.Pings().alls == 1 and ns.Pings().dms == 0)
-- under the lockdown a channel follows its own settings
ns.SetView("compact") sim.locked = true sim.secret.s1, sim.secret.s2 = true, true
sim.frame() local n = #W.feedPlain.messages sim.chat("CHANNEL", "s1", "Bob One", "h", "Trade - City") assert(#W.feedPlain.messages == n)
ns.settings.chats["channel:Trade"] = { feed = true } sim.chat("CHANNEL", "s2", "Bob One", "h", "Trade - City") assert(#W.feedPlain.messages == n + 1)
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
assert(ChatFrame1EditBox.alpha == 0) ChatFrame1EditBox:Deactivate() assert(ChatFrame1EditBox.alpha == 0)
-- left with a text in it: the game keeps it open, it must not stay on the screen
ChatFrame1EditBox:SetText("/g hi") ChatFrame1EditBox:SetAlpha(1) ChatFrame1EditBox.scripts.OnEditFocusLost(ChatFrame1EditBox) assert(ChatFrame1EditBox.alpha == 0)
ChatFrame1EditBox:SetFocus() ChatFrame1EditBox:SetAlpha(1) ChatFrame1EditBox.scripts.OnEditFocusLost(ChatFrame1EditBox) assert(ChatFrame1EditBox:HasFocus() and ChatFrame1EditBox.alpha == 1)''')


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
assert(ns.Describe("Bob One") == "Мисливець • 17" and sim.whoq == "x-Bob-One")
assert(LFGWhoListFrame:IsEventRegistered("WHO_LIST_UPDATE") and ns.asking == nil)
ns.AskLevel(BalachkaDB.convs["dm:Bob One"]) sim.later() assert(ns.asking == nil)
sim.levels = { h = 18 } sim.chat("WHISPER", "ding", "Bob One", "h")
assert(ns.Describe("Bob One") == "Мисливець • 18")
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
for i = 1, 460 do sim.chat("GUILD", "line " .. i, "Bob One", "h") end
assert(#BalachkaDB.convs.guild.msgs == 260 and #BalachkaDB.convs.guild.old == 1)
local h = ns.W.content:GetHeight()
ns.SetTextSize(4) sim.frame()
assert(ns.W.content:GetHeight() > h and ns.W.AtBottom())
ns.W.scroll.scripts.OnMouseWheel(ns.W.scroll, 5)
sim.chat("GUILD", "new", "Bob One", "h")
assert(BalachkaDB.convs.guild.unread == 1 and ns.W.down:IsShown())''')


@test
def themes_repaint_the_window_at_once():
    c = fresh()
    c.run('''
local name = ns.W.title local bg, input, C = ns.W.bg, BalachkaInput, ns.color
local calm, saved = { unpack(input.color) }, C.accent
assert(ns.Theme() == "calm" and bg.solid)
ns.OpenSettings("general") sim.frame()
ns.SetTheme("warcraft") sim.frame()
assert(ns.settings.theme == "warcraft" and C.accent == saved and input.color[1] ~= calm[1] and input.color[1] == C.text[1])
assert(not bg.solid and bg.file:find("UI-Background-Rock", 1, true) and bg.tile and input.font:find("FRIZQT", 1, true) and name.font == input.font)
ns.SetTheme("calm") sim.frame()
assert(bg.solid and not bg.tile and bg.color[1] == C.window[1] and input.color[1] == calm[1] and input.font:find("Plex", 1, true))
ns.settings.theme = "nonsense" ns.ApplyTheme() assert(ns.Theme() == "calm")''')
    late = Client('BalachkaSettings = { theme = "warcraft" }')
    late.run('assert(not ns.W.bg.solid and BalachkaInput.color[1] == ns.color.text[1] and ns.color.accent[1] > 0.8)')


@test
def reactions_reach_the_other_side():
    a, b = fresh(), fresh("Bob One")
    a.run('''
for _, t in ipairs({ "yes", "yes", "later" }) do sim.chat("GUILD", t, "Bob One", "h") end
ns.Select("guild") sim.frame()
local g = BalachkaDB.convs.guild
sim.tick(3) sim.addon = {} ns.PickReaction(g, g.msgs[1]) assert(BalachkaReactShade:IsShown())
local b = BalachkaReact.list[4] b.scripts.OnClick(b) sim.tick(2)
assert(not BalachkaReactShade:IsShown() and g.msgs[1].r[1][2] == "fire" and not g.msgs[2].r and #sim.addon == 1)''')
    b.run('for _, t in ipairs({ "yes", "yes", "later" }) do sim.chat("GUILD", t, sim.me.name, sim.me.guid) end')

    def carry():
        b.g.wire = a.sim.addon[len(a.sim.addon)][1]
        b.run('ns.OnAddonMessage("Balachka", wire, "GUILD", "Славко Гай") ns.Select("guild") sim.frame()')
    b.run('ns.me = "Bob One" for _, m in ipairs(BalachkaDB.convs.guild.msgs) do m.a = "Bob One" end')
    carry()
    b.run('''
local m = BalachkaDB.convs.guild.msgs
assert(#m[1].r == 1 and m[1].r[1][1] == "Славко Гай" and m[1].r[1][2] == "fire" and not m[2].r)
assert(ns.ReactionText(m[1]):find("emoji.tga"))
-- junk from a stranger's addon
for _, body in ipairs({ "x", ns.Hash("yes") .. ":0:fire", ns.Hash("yes") .. ":999:fire", ns.Hash("yes") .. ":1:nosuch", ns.Hash("yes") .. ":1:|Tx|t", ns.Hash("nope") .. ":1:fire" }) do
    ns.OnAddonMessage("Balachka", "T:5:1:1:" .. body, "GUILD", "Eve One")
end
assert(#m[1].r == 1 and not m[2].r)
for i = 1, 60 do ns.OnAddonMessage("Balachka", "T:5:1:1:" .. ns.Hash("later") .. ":1:up", "GUILD", "P N" .. i) end
assert(#m[3].r == 40)''')
    a.run('''local g = BalachkaDB.convs.guild
assert(ns.SendReaction(g, g.msgs[1], "heart") and #g.msgs[1].r == 1 and g.msgs[1].r[1][2] == "heart")
assert(ns.SendReaction(g, g.msgs[1], "heart") and g.msgs[1].r == nil) sim.tick(3)''')
    carry()
    b.run('assert(BalachkaDB.convs.guild.msgs[1].r == nil)')
    a.run('''sim.chat("WHISPER", "hi", "Ann Lee", "d") local d = BalachkaDB.convs["dm:Ann Lee"]
local ok, err = ns.SendReaction(d, d.msgs[1], "up") assert(not ok and err and not d.msgs[1].r)
ns.OnAddonMessage("Balachka", "R:1:1:1:DRUID:9", "WHISPER", "Ann Lee") assert(not ns.SendReaction(d, d.msgs[1], "up"))
ns.OnAddonMessage("Balachka", "V:2:1:1:3", "WHISPER", "Ann Lee") assert(ns.SendReaction(d, d.msgs[1], "up") and d.msgs[1].r)
sim.chat("CHANNEL", "hi", "Ann Lee", "d", "Trade - City") local t = BalachkaDB.convs["channel:Trade"]
assert(not ns.CanReact(t, t.msgs[1]) and ns.CanReact(d, d.msgs[1]))''')


@test
def spam_is_hidden_in_game_channels_and_can_be_shown():
    c = fresh()
    c.run('''
sim.friend = "Лис Швидкий" sim.fire("FRIENDLIST_UPDATE")
sim.channels[3] = { 3, "tavern-ua", false } ns.SyncChannels()
local function say(text, who, chan) sim.now = sim.now + 1 sim.uptime = sim.uptime + 1 sim.chat("CHANNEL", text, who or "Bob One", "h", chan or "Trade - City") end
local T = ns.db.convs["channel:Trade"]
for _, t in ipairs({ "WTS |cff0070dd|Hitem:1|h[Carry Bag of Gold]|h|r 5g", "WTS Gold Bar x20", "LFM Deadmines, need heal", "can someone boost me please?", "New guild Golden Dawn recruits, discord.gg/abc", "шукаю групу на буст репи",
    "Guild of friends: we carry new players for free, offering help, all welcome", "LFM Deadmines, 60 mage will carry, offer stands for 1 more",
    "WTS |Hitem:1|h[Elixir]|h, will boost your stamina", "Продам зілля для прокачки алхімії", "Дешево продам мечі, буст не потрібен",
    "how to earn gold? guide on https://wowhead.com", "my account got hacked, wrote to https://support.blizzard.com", "LF boost Deadmines, pay 5g",
    "yes", "where?", "?", ":)", "WTS gold necklace 2g" }) do
    local n = #T.msgs say(t, "Seller " .. #t .. n) assert(#T.msgs == n + 1, t)
end
local n = #T.msgs
for _, t in ipairs({ "yes", "?", "!!!", "yes" }) do say(t) end n = #T.msgs
for i, t in ipairs({ "WTS boost Deadmines 5g", "{star} SELLING power-leveling {star}", "Cheap GOLD www.gold.shop", "gold 10$ = 1000", "Продам буст в копальні", "Boosting DM, 5g per run", "WTS gold cheap", "selling gold, whisper me", "WTS 1000 gold", "Продам голд дешево" }) do say(t, "Ad " .. i) assert(#T.msgs == n, t) end
assert(ns.Caught(T) == 10)
say("WTB copper") say("WTB  copper!!") say("WTB copper", "Ann Lee") assert(#T.msgs == n + 2 and ns.Caught(T) == 11)
sim.uptime = sim.uptime + 301 say("WTB copper") assert(#T.msgs == n + 3)
say("WTS boost, @Славко Гай") say("WTS boost", "Лис Швидкий") assert(#T.msgs == n + 5)
say("WTS boost", nil, "tavern-ua") assert(#ns.db.convs["channel:tavern-ua"].msgs == 1)
sim.chat("GUILD", "WTS boost", "Bob One", "h") assert(#ns.db.convs.guild.msgs == 1)
ns.Select("channel:Trade") sim.frame() assert(ns.W.sub:GetText():find("11", 1, true))
ns.ShowCaught(T) sim.frame() assert(#T.msgs == n + 16 and ns.Caught(T) == 0 and not ns.W.sub:GetText():find("11", 1, true))
for i = 2, #T.msgs do assert(T.msgs[i - 1].t <= T.msgs[i].t) end
ns.settings.chats["channel:Trade"] = { ads = false, repeats = false }
say("WTS boost") say("WTS boost") assert(#T.msgs == n + 18)
ns.settings.chats["channel:Trade"] = { mentions = false } say("WTS boost, @Славко Гай") assert(#T.msgs == n + 19)''')


@test
def a_message_hidden_by_the_game_is_shown_on_click():
    c = fresh()
    off = Client('BalachkaDB = { opts = { off = true } }')
    off.run('sim.fire("PLAYER_ENTERING_WORLD", true, false) assert(ns.db.opts.login and not ns.running)')
    c.run('''
local function hide(n, kind, text, base) sim.lines[n] = { text = text }
    sim.chat(kind, "Message from Ann Lee is potentially inappropriate. |Hcensoredmessage:" .. n .. "|h[Show Message]|h", "Ann Lee", "d", base) end
local function click(n) local f for _, x in ipairs(sim.frames) do f = f or x.scripts.OnHyperlinkClick end f(nil, "censoredmessage:" .. n, "[Show Message]", "LeftButton") sim.frame() end
-- Updated by a reload: the login is not known, an old message with the same number must stay.
ns.db.opts.login = nil hide(5, "GUILD", "today") local g = ns.db.convs.guild.msgs g[1].t = g[1].t - 86400
click(5) assert(ns.IsHidden(g[1].x))
sim.fire("PLAYER_ENTERING_WORLD", true, false)
hide(7, "WHISPER", "damn |Hitem:1|h[Sword]|h") hide(71, "WHISPER", "other")
local d = ns.db.convs["dm:Ann Lee"]
click(7) assert(d.msgs[1].x == "damn |Hitem:1|h[Sword]|h" and d.msgs[2].x:find("censoredmessage"))
hide(8, "EMOTE", "swears") click(8) local s = ns.db.convs.say.msgs assert(s[#s].x == "Ann Lee swears")
hide(81, "TEXT_EMOTE", "Ann Lee waves") click(81) assert(s[#s].x == "Ann Lee waves")
hide(9, "CHANNEL", "one", "Trade - City") hide(10, "CHANNEL", "two", "Trade - City") local t = ns.db.convs["channel:Trade"]
assert(#t.msgs == 2 and ns.Caught(t) == 0)
ns.SetView("compact") sim.frame() ns.db.opts.only = true ns.Select("channel:Trade") ns.RefillFeed() sim.frame()
local function fed(what) for _, m in ipairs(ns.W.feed.messages) do if m[1]:find(what, 1, true) then return true end end return false end
assert(not fed(": one")) click(9) assert(t.msgs[1].x == "one" and fed(": one"))
-- The same words typed by a player: "|" is doubled by the game.
local typed = "WTS boost 50g ||Hcensoredmessage:10||h" assert(not ns.IsHidden(typed) and ns.IsSpam(t, "Bob One", typed))
sim.chat("WHISPER", typed, "Bob One", "h")
-- Where the chat is locked for addons the text is secret: said so, and nothing is lost.
sim.secret.two = true click(10) assert(ns.IsHidden(t.msgs[2].x) and ns.W.notice:GetText():find("назовні")) sim.secret.two = nil
-- After the next login the same number is another line; a loading screen and a reload change nothing.
sim.fire("PLAYER_ENTERING_WORLD", false, true) sim.now = sim.now + 100
click(10) assert(t.msgs[2].x == "two" and ns.db.convs["dm:Bob One"].msgs[1].x == typed)
sim.fire("PLAYER_ENTERING_WORLD", true, false) sim.lines = { [71] = { text = "not hers" } }
click(71) assert(d.msgs[2].x:find("censoredmessage") and ns.W.notice:GetText():find("не зберігає"))
sim.lines = {} click(71) assert(d.msgs[2].x:find("censoredmessage"))
-- The failure goes away by itself and does not cover the line of a reply.
sim.later() assert(not ns.W.noticeBar:IsShown())
ns.StartReply(t.msgs[1]) local line = ns.W.notice:GetText() click(71) assert(ns.replying and ns.W.notice:GetText() == line)''')


@test
def a_chat_opens_at_the_first_new_message():
    c = fresh()
    c.run('''
local W, g = ns.W
local function say(i) sim.chat("GUILD", "line " .. i, i % 2 == 0 and "Bob One" or "Ann Lee", "h") end
for i = 1, 30 do say(i) end
g = ns.db.convs.guild ns.Select("guild") sim.frame() ns.ScrollDown() sim.frame()
assert(g.unread == 0 and not g.fresh and W.AtBottom())
ns.Select("say") sim.frame()
for i = 31, 130 do say(i) end
assert(g.fresh == 100 and g.unread == 100)
ns.Select("guild") sim.frame() sim.frame()
assert(ns.mark == g.msgs[31] and not W.AtBottom() and W.down:IsShown())
local row
for _, r in ipairs(W.content.children) do if r.shown and r.fresh.shown then assert(not row) row = r end end
assert(row.m == g.msgs[31]) local off = row.top - W.scroll:GetVerticalScroll() assert(off >= 0 and off < 60, off)
-- reading on: the number goes down, and what is left is found again
local left = g.fresh assert(left < 100 and left > 50 and g.unread == left, left)
W.scroll.scripts.OnMouseWheel(W.scroll, -5) sim.frame() assert(g.fresh < left)
left = g.fresh ns.Select("say") sim.frame() ns.Select("guild") sim.frame() assert(ns.mark == g.msgs[130 - left + 1])
W.down.scripts.OnClick(W.down) sim.frame() assert(g.unread == 0 and not g.fresh and not W.down:IsShown())
-- one more while at the bottom: read at once; while scrolled up: a new line above it
say(131) sim.frame() assert(not g.fresh)
W.scroll.scripts.OnMouseWheel(W.scroll, 10) say(132) sim.frame() assert(g.fresh == 1 and ns.mark == g.msgs[132])
BalachkaInput:SetText("ok") ns.Submit() sim.frame() assert(not ns.mark and not g.fresh)
-- the oldest are packed, the place stays
ns.Select("say") sim.frame() for i = 133, 460 do say(i) end
assert(#g.msgs == 460 and g.fresh == 328) for i = 461, 560 do say(i) end assert(#g.msgs == 560 and not g.old) ns.Select("guild") sim.frame() assert(ns.mark.x == "line 133", ns.mark.x)
-- read to the end is read, even where nothing is counted
ns.settings.chats.guild = { count = false } ns.ScrollDown() sim.frame() ns.Select("say") sim.frame() for i = 1, 30 do say(i) end
ns.Select("guild") sim.frame() ns.ScrollDown() sim.frame() assert(not g.fresh) ns.Select("say") ns.Select("guild") sim.frame() assert(not ns.mark and W.AtBottom())
-- lines saved by the version before
ns.Select("say") g.unread, g.fresh = 7, nil ns.InitDB() assert(g.fresh == 7)''')


@test
def compact_feed_has_a_way_down_and_the_new_line():
    c = fresh()
    c.run('''
local W, L = ns.W, ns.L
for i = 1, 30 do sim.chat("GUILD", "line " .. i, "Bob One", "h") end
ns.SetView("compact") sim.frame() assert(W.feedDown:IsShown()) ns.FeedDown() assert(not W.feedDown:IsShown())
W.feed.scripts.OnMouseWheel(W.feed, 1) assert(W.feedDown:IsShown())
local at = W.feed:GetScrollOffset()
ns.ApplyEdit(ns.db.convs.guild, ns.db.convs.guild.msgs[3], "edited") assert(W.feed:GetScrollOffset() == at)
W.feedDown.scripts.OnClick(W.feedDown) assert(W.feed:AtBottom() and not W.feedDown:IsShown())
ns.db.opts.only = true ns.Select("say") sim.frame()
for i = 31, 60 do sim.chat("GUILD", "line " .. i, "Bob One", "h") end
ns.Select("guild") sim.frame()
local line for i, m in ipairs(W.feed.messages) do if m[1]:find(L["New messages"], 1, true) then line = i end end
assert(line and W.feed.messages[line + 1][1]:find("line 31", 1, true))
assert(W.feedDown:IsShown() and #W.feed.messages - W.feed:GetScrollOffset() >= line + 2, W.feed:GetScrollOffset())
W.feedDown.scripts.OnClick(W.feedDown) ns.Select("say") sim.frame() ns.Select("guild") sim.frame() assert(not W.feedDown:IsShown())
-- the field takes room from the feed: the line stays the first in sight
local function first() -- the topmost line that fits
    sim.frame()
    local top
    for _, x in ipairs(W.feed.children) do if x.at and x.shown and (not top or x.at < top) then top = x.at end end
    return W.feed.messages[top][1]
end
ns.Select("say") sim.frame() for i = 61, 90 do sim.chat("GUILD", "line " .. i, "Bob One", "h") end
for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id == "guild" then b.scripts.OnClick(b, "LeftButton") end end sim.frame()
assert(not W.composer:IsShown() and first():find(L["New messages"], 1, true), first()) ns.Focus() sim.frame()
assert(W.composer:IsShown() and first():find(L["New messages"], 1, true), first())
BalachkaInput:ClearFocus() assert(first():find(L["New messages"], 1, true), first())
-- a group turns the view on by itself: the latest lines are in sight, whatever was missed
ns.db.opts.only = nil ns.SetView("full") ns.Select("say") sim.frame() for i = 1, 30 do sim.chat("GUILD", "old " .. i, "Bob One", "h") end
IsInGroup = function(k) return k == nil end BalachkaInput:ClearFocus() sim.fire("GROUP_ROSTER_UPDATE") sim.frame()
assert(ns.Compact() and W.feed:AtBottom() and not W.feedDown:IsShown()) IsInGroup = function() return false end ns.db.opts.grouped = nil ns.db.opts.auto = nil
-- all the chats together: what came while folded stands under the line
ns.FeedDown() ns.db.opts.only = nil sim.now = sim.now + 60 ns.Toggle(false) for i = 91, 95 do sim.now = sim.now + 1 sim.chat(i % 2 == 0 and "SAY" or "GUILD", "line " .. i, "Bob One", "h") end
ns.Toggle(true) sim.frame()
local lines = 0 for i, m in ipairs(W.feed.messages) do if m[1]:find(L["New messages"], 1, true) then lines = lines + 1 assert(W.feed.messages[i + 1][1]:find("line 91", 1, true)) end end assert(lines == 1, lines)
ns.Toggle(false) ns.Toggle(true) sim.frame() for _, m in ipairs(W.feed.messages) do assert(not m[1]:find(L["New messages"], 1, true)) end
-- a level found out does not move what is being read
for i = 1, 200 do sim.chat("GUILD", "long " .. i, "Bob One", "h") end
W.feed:SetScrollOffset(120) ns.FeedScrolled() local n, at = #W.feed.messages, W.feed:GetScrollOffset()
ns.Learn("Bob One", "HUNTER", 44) sim.frame() assert(#W.feed.messages == n and W.feed:GetScrollOffset() == at)
ns.FeedDown() sim.frame() assert(W.feed.messages[#W.feed.messages][1]:find("44", 1, true))''')


@test
def compact_feed_tells_messages_apart():
    c = fresh()
    c.run('''
local W = ns.W
sim.chat("GUILD", "first", "Ann Lee", "d") sim.chat("GUILD", "second", "Ann Lee", "d") sim.chat("GUILD", ("long "):rep(40), "Bob One", "h") sim.chat("GUILD", "third", "Ann Lee", "d")
ns.SetView("compact") ns.Select("guild") ns.db.opts.only = true ns.RefillFeed() BalachkaFrame:SetSize(500, 400) sim.frame()
local rows = {} for _, x in ipairs(W.feed.children) do if x.at and x.shown and x.row then table.insert(rows, x) end end
table.sort(rows, function(a, b) return a.at < b.at end)
assert(#rows == 4, #rows) assert(rows[1].name:IsShown() and rows[2].name:IsShown() and rows[3].name:IsShown() and rows[4].name:IsShown())
assert(rows[1].name:GetFont():find("SemiBold", 1, true) and rows[1].text:GetFont():find("Regular") and rows[2].reply:IsShown())
-- the class is a picture before the name; the second message in a row of one player has both too
assert(rows[1].icon:IsShown() and rows[1].icon.file:find("Classes") and rows[2].icon:IsShown() and rows[3].icon:IsShown())
assert(rows[1].icon:GetLeft() >= rows[1]:GetLeft() + 18 and rows[1].icon:GetLeft() + rows[1].icon:GetWidth() < rows[1].name:GetLeft())
-- the text begins right after the name and the level: not over them, not far away
for i = 1, 4 do
    local x, all = rows[i], rows[i].text:GetText()
    local probe = BalachkaFrame:CreateFontString() probe:SetFont(x.text:GetFont(), x.text.fontSize, "")
    probe:SetText("||") local one = probe:GetUnboundedStringWidth() probe:SetText("||" .. all:match("^ *") .. "||")
    local free = x.text:GetLeft() + probe:GetUnboundedStringWidth() - 2 * one - (x.lvl:GetText() ~= "" and x.lvl or x.name):GetLeft() - (x.lvl:GetText() ~= "" and x.lvl or x.name):GetUnboundedStringWidth()
    assert(free >= 3 and free <= 12, free)
end
-- the gap between messages is the same
local function gap(a, b) return a:GetBottom() - b:GetBottom() - b:GetHeight() end
assert(gap(rows[1], rows[2]) == gap(rows[2], rows[3]) and gap(rows[3], rows[4]) == gap(rows[2], rows[3]))
-- one click answers that very message
rows[2].reply.scripts.OnClick(rows[2].reply, "LeftButton") assert(ns.replying.x == "second" and W.composer:IsShown()) ns.StopEdit() BalachkaInput:ClearFocus()
rows[3].reply.scripts.OnClick(rows[3].reply, "RightButton") assert(BalachkaMenu:IsShown())
-- scrolled: the top one has its name
local function top() local t for _, x in ipairs(W.feed.children) do if x.at and x.shown and (not t or x.at < t.at) then t = x end end return t end
BalachkaFrame:SetSize(500, 66) W.feed:Dirty() W.feed:SetScrollOffset(2) sim.frame()
assert(top().row.m.x == "second" and top().name:IsShown(), top().row.m.x)
-- and is never cut at the edge, whatever the height; what is taller than the feed shows its beginning
for i = 1, 12 do sim.chat("GUILD", ("слово "):rep(i * 5), i % 5 == 0 and "Bob One" or "Ann Lee", "d") end
for h = 60, 400, 7 do for at = 0, 8 do
    BalachkaFrame:SetSize(330, h) W.feed:Dirty() W.feed:SetScrollOffset(at) sim.frame()
    local t = top() assert(t:GetBottom() + t:GetHeight() <= W.feed:GetBottom() + W.feed:GetHeight() + 0.01, h .. " " .. at) assert(not t.row or t.name:IsShown())
end end
rows = {} rows[1] = nil
-- a very narrow window puts the text under the name
BalachkaFrame:SetSize(95, 9000) W.feed:Dirty() W.feed:SetScrollOffset(12) sim.frame()
for _, x in ipairs(W.feed.children) do if x.at and x.shown and x.row and x.row.m.x == "first" then rows[1] = x end end
assert(rows[1].text:GetText() == "first", rows[1].text:GetText())''')


@test
def pictures_are_in_both_looks_and_in_the_bottom_row():
    c = fresh()
    c.run('''
local W = ns.W
sim.chat("GUILD", "first", "Ann Lee", "d") sim.chat("WHISPER", "psst", "Ann Lee", "d") sim.chat("GUILD", "mine", sim.me.name, sim.me.guid)
ns.SetView("compact") ns.Select("guild") sim.frame()
-- the bottom row and the calm look have pictures too; "All" has none; in a narrow row a channel is its picture alone
local function chip(id) for _, b in ipairs(BalachkaStrip.children) do if b.shown and b.id == id then return b end end end
BalachkaFrame:SetSize(900, 200) ns.Changed() sim.frame()
assert(not ns.IsArt() and chip("guild").icon:IsShown() and chip("guild").icon.file:find("GuildTabard") and not chip("").icon:IsShown())
assert(ns.OwnPicture({ kind = "channel", title = "Trade" }) and ns.OwnPicture({ kind = "guild" }) and not ns.OwnPicture({ kind = "channel", title = "tavern" }))
assert(ns.Portrait("MAGE"):find("Classes") and not ns.Portrait(nil))
assert(not chip("guild").alone) ns.Select("say")
for w = 320, 200, -5 do BalachkaFrame:SetSize(w, 200) ns.Changed() sim.frame() if not chip("guild") or chip("guild").alone then break end end
assert(chip("guild") and chip("guild").alone and chip("guild").icon:IsShown() and not chip("say").alone) chip("guild").scripts.OnEnter() chip("guild").scripts.OnLeave()
assert(chip("dm:Ann Lee") == nil or chip("dm:Ann Lee").icon.file:find("Classes"))
-- one's own class in the feed
ns.Select("guild") ns.db.opts.only = true BalachkaFrame:SetSize(500, 400) ns.RefillFeed() sim.frame()
local mine for _, x in ipairs(W.feed.children) do if x.at and x.shown and x.row and x.row.m.out then mine = x end end
assert(mine and mine.icon:IsShown() and mine.icon.file:find("Classes"))
-- the list of the full window
ns.SetView("full") sim.frame()
local seen = {} for _, b in ipairs(W.list.children) do if b.shown and b.id then seen[b.id] = b.avatar.bg.file end end
assert(seen.guild:find("GuildTabard") and seen["dm:Ann Lee"]:find("Classes"))
ns.Select("dm:Ann Lee") sim.frame() assert(W.title:GetText():find("Classes", 1, true) and ns.Pic("Nobody Known", 14) == "")
-- a command in the middle of a reply or an edit ends it: the next message is a plain one
for _, view in ipairs({ "compact", "full" }) do
    for _, cmd in ipairs({ "/dance", "/y hey" }) do
        ns.SetView(view) ns.Select("guild") local g = ns.db.convs.guild
        ns.StartReply(g.msgs[1]) BalachkaInput:SetText(cmd) ns.Submit() assert(not ns.replying)
        sim.sent = {} BalachkaInput:SetText("plain") ns.Submit() assert(sim.sent[1][1] == "plain", sim.sent[1][1])
        local mine for _, m in ipairs(g.msgs) do if m.out then mine = m break end end
        local was = mine.x ns.StartEdit(mine) BalachkaInput:SetText(cmd) ns.Submit() assert(not ns.editing and mine.x == was)
    end
end''')


@test
def secret_text_outside_the_lockdown_is_shown_unmeasured():
    c = fresh()
    c.run('''
ns.settings.chats.system = { feed = true } ns.SetView("compact") sim.frame()
sim.chat("SAY", "before", "Ann Lee", "d") sim.secret.zz = true ns.FeedLine("zz") sim.chat("SAY", "after", "Ann Lee", "d") sim.frame()
local seen for _, x in ipairs(ns.W.feed.children) do if x.at and x.shown and x.secret:IsShown() then seen = x.secret:GetText() end end
assert(seen == "zz") ns.Redraw() sim.frame()
sim.locked = true ns.Changed() sim.frame() assert(ns.W.feedPlain:IsShown()) sim.locked = false ns.Changed() sim.frame() assert(not ns.W.feedPlain:IsShown())''')


@test
def compact_feed_names_class_and_level():
    c = fresh()
    c.run('''
sim.players.x = nil
local function last() return (ns.W.feed.messages[#ns.W.feed.messages][1]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
sim.guild = { { "Мавка Лісова", 41, "DRUID" } } sim.fire("GUILD_ROSTER_UPDATE")
ns.SetView("compact") sim.frame()
sim.chat("GUILD", "hi", "Мавка Лісова", "d") assert(last():find("Мавка Лісова|h 41: hi", 1, true), last())
sim.chat("SAY", "yo", "Bob One", "h") assert(last():find("Bob One|h: yo", 1, true), last())
ns.Learn("Bob One", "HUNTER", 29) sim.frame() assert(last():find("Bob One|h 29: yo", 1, true), last())
sim.chat("TEXT_EMOTE", "Bob One dances.", "Bob One", "h") assert(last() == "Bob One 29 dances.", last())
assert(ns.W.feed.messages[#ns.W.feed.messages][1]:find(ns.Hex({ ns.ClassColor("HUNTER", 0.2) }) .. "Bob One", 1, true))
sim.chat("SAY", "hm", "Nobody Known") assert(last():find("Nobody Known|h: hm", 1, true), last())
sim.chat("WHISPER_INFORM", "psst", "Bob One", "h") assert(last():find("Ти » Bob One 29: psst", 1, true), last())
DEFAULT_CHAT_FRAME:AddMessage("|Hplayer:Bob One|h[Bob One]|h has come online.", 1, 1, 0, 3)
ns.settings.chats.system = { feed = true } ns.RefillFeed()
DEFAULT_CHAT_FRAME:AddMessage("Bob One joins the party.", 1, 1, 0, 3) assert(last() == "Bob One 29 joins the party.", last())
assert(ns.Render("|Hplayer:Bob One|h[Bob One]|h has come online.", true, true):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == "|Hplayer:Bob One|h[Bob One]|h 29 has come online.")
-- the full window stays without it: the header of a message says it already
assert(not ns.Render("Мавка Лісова has gone offline.", true):find("41"))
assert(ns.Render("Мавка Лісова has gone offline.", true, true):find("41"))
-- the class is the colour of the name
sim.chat("GUILD", "hi", "Мавка Лісова", "d")
assert(ns.W.feed.messages[#ns.W.feed.messages][1]:find("|h" .. ns.Hex({ ns.ClassColor("DRUID", 0.2) }) .. "Мавка Лісова", 1, true))''')


@test
def older_messages_are_packed_and_come_back_by_scrolling():
    c = fresh()
    c.run('''
local W, g = ns.W, ns.Conv("guild")
ns.Select("guild")
for i = 1, 2700 do sim.now = sim.now + 1 ns.Add(g, { a = i % 3 == 0 and "Bob One" or "Ann Lee", x = "line " .. i }) end sim.frame() ns.ScrollDown()
assert(#g.old == 12 and #g.msgs == 300 and not g.fresh and #ns.Older(g) == 0)
for _, b in ipairs(g.old) do assert(not b.s:find("line")) end
local function drawn() local a, b, n = nil, nil, 0 for _, r in ipairs(W.content.children) do if r.shown and r.m then n = n + 1
    local i = tonumber(r.m.x:match("%d+")) assert(not b or i == b + 1, i) a, b = a or i, i end end return a, b, n end
local function sight() for _, r in ipairs(W.content.children) do if r.shown and r.m and r.top + r.tall > W.scroll:GetVerticalScroll() then return tonumber(r.m.x:match("%d+")) end end end
sim.frame() assert(select(2, drawn()) == 2700 and W.AtBottom())
local wheel = W.scroll.scripts.OnMouseWheel
local was, steps = sight(), 0
repeat -- up to the oldest one: no jump, never more than 160 rows
    wheel(W.scroll, 3) steps = steps + 1
    local now = sight() assert(now <= was and was - now <= 9, was .. " " .. now) was = now
    assert(select(3, drawn()) <= 160)
until W.scroll:GetVerticalScroll() == 0 or steps > 5000
local a = drawn() assert(a == 1, a)
for _, r in ipairs(W.content.children) do if r.shown and r.m then assert(r.m.old and r.reply:IsShown() and not r.react:IsShown()) end end
-- a new message neither moves the text nor counts as read
sim.chat("GUILD", "line 2701", "Bob One", "h") sim.frame() assert(sight() == was and g.fresh == 1 and W.down:IsShown() and not W.AtBottom())
for _ = 1, 20 do wheel(W.scroll, -1) end was = sight() assert(g.fresh == 1)
steps = 0 repeat wheel(W.scroll, -3) steps = steps + 1 local now = sight() assert(now >= was and now - was <= 9, was .. " " .. now) was = now until W.AtBottom() or steps > 5000
sim.frame() assert(select(2, drawn()) == 2701 and not g.fresh and g.unread == 0)
for _ = 1, 100 do wheel(W.scroll, 3) end W.down.scripts.OnClick(W.down) sim.frame() assert(W.AtBottom() and select(2, drawn()) == 2701)
-- packed while one reads there: the text stays
for _ = 1, 80 do wheel(W.scroll, 1) end was = sight()
for i = 2702, 3000 do ns.Add(g, { a = "Bob One", x = "line " .. i }) end sim.frame() assert(sight() == was, sight() .. " " .. was)
-- a damaged block is skipped; without packing in the client the old are dropped, not kept for ever
g.old[#g.old].s = "zzz" ns.Select("say") ns.Select("guild") ns.LoadOlder(g) assert(#ns.Older(g) == 0 and ns.HasOlder(g)) ns.LoadOlder(g) assert(#ns.Older(g) == 200)
C_EncodingUtil.CompressString = function() end ns.MarkRead(g) local n, k = #g.old, #g.msgs for i = 1, 400 do ns.Add(g, { a = "Bob One", x = "kept " .. i }) end assert(#g.msgs == k + 400)
for i = 1, 1500 do ns.Add(g, { a = "Bob One", x = "more " .. i }) end assert(#g.old == n and #g.msgs < 1000)''')


def guild_client(n, opts="", more="", holes="gaps = {}, hole = sim.now - 3600, read = sim.now - 3600"):
    # one message heard before the hole, n written in it; the server gives marks instead of texts
    c = Client('BalachkaSettings = { lang = "uk" } BalachkaDB = { opts = { active = "guild", %s %s }, convs = { guild = { id = "guild", kind = "guild", title = "g", unread = 0, last = 1, msgs = { { a = "Ann Lee", x = "before", t = sim.now - 3700 } } } } } '
               'sim.skew = 7 sim.club = { focus = true, { "Ann Lee", "before", sim.now - 3700 } } for i = 1, %d do sim.club[i + 1] = { "Ann Lee", "old " .. i, sim.now - 2000 + i } end %s' % (holes, opts, n, more))
    c.run('''g = ns.db.convs.guild function sim.live(t) sim.now = sim.now + 6 sim.club[#sim.club + 1] = { "Bob One", t, sim.now } sim.club.have = (sim.club.have or 0) + 1 sim.chat("GUILD", t, "Bob One", "h") end
function sim.texts() local t = {} for i, m in ipairs(g.msgs) do t[i] = sim.shown(m.x) end return table.concat(t, "/") end
function sim.look() ns.LookForMissed() ns.LookForMissed() for _ = 1, 20 do if sim.club.want then sim.clubAnswer() end end sim.frame() sim.frame() end
function sim.world(login) sim.fire("PLAYER_ENTERING_WORLD", false, not login) end
function sim.saved() local n = 0 for _, m in ipairs(g.msgs) do assert(not m.x or not m.x:find("|K")) n = n + 1 end return n end''')
    return c


@test
def missed_guild_messages_are_taken_from_the_server():
    c = guild_client(0, more='''sim.club.focus = nil for _, m in ipairs({ { "Bob-One", "missed", sim.now - 3000, "h", 44 }, { "Bob-One", "gone", sim.now - 2900, destroyed = true }, { nil, "left", sim.now - 2800 }, { "Ann Lee", "where?", sim.now - 60 } }) do sim.club[#sim.club + 1] = m end''')
    c.run('''ns.me = "Славко Гай" sim.players = { h = "HUNTER" } ns.Select("say")
sim.live("live") assert(#g.msgs == 2) ns.LookForMissed() assert(sim.club.focus and not sim.club.asked) sim.look()
assert(sim.texts() == "before/missed/left/where?/live", sim.texts())
local m = g.msgs[2] assert(m.a == "Bob One" and ns.db.players["Bob One"].class == "HUNTER" and ns.db.players["Bob One"].level == 44 and g.msgs[3].a == "?")
assert(g.fresh == 4 and g.unread == 4 and ns.db.opts.missed == "3 of 6", ns.db.opts.missed) ns.Select("guild") sim.frame() assert(ns.mark == m)
-- a reply goes by the name, without a quote and without the mark; no reaction or edit; nobody to answer: no reply
sim.sent, sim.addon = {}, {} ns.StartReply(m) assert(ns.replying == m and not ns.W.notice:GetText():find("Kq")) BalachkaInput:SetText("here") ns.Submit()
assert(#sim.sent == 1 and sim.sent[1][1] == "@Bob One, here" and sim.sent[1][2] == "GUILD" and not ns.replying, sim.sent[1][1])
assert(g.msgs[3].a == "?" and not ns.CanReply(g.msgs[3])) assert(not ns.CanReact(g, m)) ns.PlayerMenu("Bob One", nil, m, g) assert(BalachkaMenu.children[1].text:GetText() == ns.L["Reply to this message"])
sim.wait() sim.world() sim.wait() assert(#g.msgs == 5) -- once
ns.ScrollDown() sim.frame() assert(not g.fresh)
-- a mark means nothing after the session: it is not saved, the time is, and the next login brings the message again, read already
ns.Select("say") sim.fire("PLAYER_LOGOUT") assert(sim.saved() == 2 and #ns.db.opts.gaps == 1) sim.now = sim.now + 100
sim.club[#sim.club + 1] = { "Ann Lee", "second", sim.now - 50 } sim.club.have = 0
sim.world(true) sim.look() assert(sim.texts() == "before/missed/left/where?/live/second", sim.texts()) assert(g.fresh == 1 and g.unread == 1)
-- the lockdown: secret there, taken when it ends
sim.locked = true sim.world() assert(ns.db.opts.hole == sim.now) sim.now = sim.now + 100
sim.club[#sim.club + 1] = { "Ann Lee", "during", sim.now } sim.club.have = sim.club.have + 1 sim.now = sim.now + 100
ns.LookForMissed() assert(#g.msgs == 6) sim.locked = false sim.world() sim.look() assert(sim.texts():find("second/during$"), sim.texts())
-- not read at logout: still new at the next login
ns.Select("say") sim.chat("GUILD", "unread", "Bob One", "h") local fresh = g.fresh sim.club[#sim.club + 1] = { "Bob One", "unread", sim.now } sim.fire("PLAYER_LOGOUT") sim.now = sim.now + 20 sim.club.have = 0 sim.world(true) sim.look() assert(g.fresh == fresh and g.unread == fresh, g.fresh .. " " .. fresh)
-- an error of the game's functions stays inside, and costs nothing: taken the next time
local streams = C_Club.GetStreams C_Club.GetStreams = function() error("boom") end sim.fire("PLAYER_LOGOUT") sim.now = sim.now + 50 sim.club[#sim.club + 1] = { "Ann Lee", "later", sim.now - 20 } sim.club.have = 0
sim.world(true) sim.wait() assert(ns.db.opts.missed:find("boom") and not sim.texts():find("later"))
C_Club.GetStreams = streams sim.world() sim.look() assert(sim.texts():find("later$"), sim.texts())
-- what the server no longer gives is not looked for
sim.fire("PLAYER_LOGOUT") sim.club = { focus = true, { "Ann Lee", "new", sim.now + 900 } } sim.now = sim.now + 1000 sim.world(true) sim.look() assert(#ns.db.opts.gaps == 1 and sim.texts():find("new$"), #ns.db.opts.gaps)
-- another guild joined while away: its talk before is not missed
sim.fire("PLAYER_LOGOUT") C_Club.GetGuildClubId = function() return "8" end sim.club = { focus = true, { "Ann Lee", "theirs", sim.now + 10 } } sim.now = sim.now + 100 sim.world(true) sim.look() assert(not sim.texts():find("theirs"))''')
    # the first run: the last hundred, nothing marked as new
    c = Client('sim.club = { focus = true, have = 1 } for i = 1, 150 do sim.club[i] = { "Ann Lee", "old " .. i, sim.now - 900 + i } end')
    c.run('for _ = 1, 4 do ns.LookForMissed() end local g = ns.db.convs.guild assert(#g.msgs == 0) sim.clubAnswer() assert(#g.msgs == 100 and not g.fresh and g.unread == 0 and sim.shown(g.msgs[1].x) == "old 51")')
    # updated from 1.0, which heard the talk after a gap: the gap is found, what was heard does not come twice
    c = guild_client(4, holes="", more='sim.club[5][1] = nil for i = 4, 5 do table.insert(BalachkaDB.convs.guild.msgs, { a = "Ann Lee", x = "old " .. (i - 1), t = sim.club[i][3] }) end')
    c.run('sim.look() assert(sim.texts() == "before/old 1/old 2/old 3/old 4" and g.msgs[3].k and not g.msgs[4].k and not g.msgs[5].k and not g.fresh, sim.texts())')
    # updated from 1.0: since the last words, not since a line about a skill
    c = guild_client(5, holes="", more='table.insert(BalachkaDB.convs.guild.msgs, { x = "skill", sys = true, t = sim.now - 5 })')
    c.run('sim.look() assert(#g.msgs == 7 and g.msgs[7].x == "skill" and sim.shown(g.msgs[2].x) == "old 1")')


@test
def missed_guild_messages_in_an_open_chat_and_with_a_slow_server():
    for n in (10, 100, 450, 1300):  # the chat is open: it goes to the line, nothing is read by itself
        c = guild_client(n)
        c.run('''ns.SetView("full") ns.Select("guild") sim.frame() sim.live("live") sim.look()
local W, row = ns.W for _, r in ipairs(W.content.children) do if r.shown and r.fresh and r.fresh.shown then row = r end end
assert(#g.msgs <= 1002, #g.msgs) assert(row and sim.shown(row.m.x) == (#sim.club < 1000 and "old 1" or "old 302"), row and sim.shown(row.m.x)) assert(g.fresh and g.fresh >= 1 and g.unread == g.fresh and not W.AtBottom(), #g.msgs .. " " .. tostring(g.fresh) .. " " .. g.unread)
local at = row.top - W.scroll:GetVerticalScroll() assert(at >= 0 and at < 60, at)
for _ = 1, 500 do W.scroll.scripts.OnMouseWheel(W.scroll, -6) end sim.frame() assert(g.unread == 0 and not g.fresh and W.AtBottom())''')
    for only in ("", ", only = true"):  # the feed is in sight: the line, and no number that stays
        c = guild_client(150, ', view = "compact"' + only)
        c.run('''sim.live("live") sim.look() assert(#g.msgs == 152 and g.unread == 0 and not g.fresh, g.unread)
assert(ns.W.feed.messages[1][1]:find(ns.L["New messages"], 1, true))''')
    # one live message, and no answer: nothing is given up; the answer of another community is not ours
    c = guild_client(30)
    c.run('''sim.live("live") sim.wait() assert(#g.msgs == 2) sim.world() ns.LookForMissed()
sim.fire("CLUB_MESSAGE_HISTORY_RECEIVED", "99", "2") sim.fire("CLUB_MESSAGE_HISTORY_RECEIVED", "7", "1") assert(#g.msgs == 2) sim.look() assert(#g.msgs == 32)''')
    # long talk with the server's messages among it: they are not packed, nothing comes twice or out of order
    c = guild_client(30)
    c.run('''sim.look() assert(#g.msgs == 31) ns.Select("say") ns.Select("guild") ns.ScrollDown() for i = 1, 450 do sim.live("word " .. i) ns.MarkRead(g) end assert(#g.old == 1 and #g.msgs == 251)
for _, m in ipairs(ns.Unpack(g.old[1].s)) do assert(not m.x:find("|K")) end
sim.fire("PLAYER_LOGOUT") sim.now = sim.now + 60 sim.club[#sim.club + 1] = { "Ann Lee", "night", sim.now - 30 } sim.club.have = 0 sim.world(true) sim.look() assert(#g.msgs == 252 and sim.texts():find("/night$"), #g.msgs)''')
    # only one's own words were missed: the place of reading stays
    c = guild_client(0, more='sim.club[2] = { "me", "mine", sim.now - 100 }')
    c.run('''ns.me = "me" ns.Select("say") sim.live("unread one") assert(g.fresh == 1) sim.look() assert(#g.msgs == 3 and g.unread == 1) ns.Select("guild") assert(ns.mark.x == "unread one")''')
    # out of a guild nothing is missed
    c = guild_client(5)
    c.run('IsInGuild = function() return false end local club = sim.club sim.club = nil sim.wait() assert(#ns.db.opts.gaps == 0) sim.club = club sim.world() sim.wait() assert(#g.msgs == 1)')


@test
def missed_guild_messages_survive_a_bad_day():
    relog = 'function sim.relog() sim.fire("PLAYER_LOGOUT") sim.saved() sim.now = sim.now + 60 sim.club.have, sim.club.want = 0, nil sim.world(true) end '
    # half an answer: shown at once, the rest comes at the next login; the same for an answer that brings nothing
    c = guild_client(450)
    c.run(relog + '''ns.Select("say") ns.LookForMissed() sim.clubAnswer() sim.club.want = nil sim.wait() assert(#g.msgs == 101, #g.msgs) sim.relog() sim.look() assert(#g.msgs == 451 and g.fresh == 450, #g.msgs)''')
    c = guild_client(450)
    c.run(relog + '''ns.Select("say") ns.LookForMissed() sim.fire("CLUB_MESSAGE_HISTORY_RECEIVED", "7", "2") assert(#g.msgs == 1) sim.clubAnswer()
sim.fire("CLUB_MESSAGE_HISTORY_RECEIVED", "7", "2") assert(#g.msgs == 101) for _ = 1, 9 do if sim.club.want then sim.clubAnswer() end end assert(#g.msgs == 451 and g.fresh == 450 and g.unread == 450, #g.msgs)''')
    # out again before they came: still new the next time; the same after a login into the lockdown
    c = guild_client(5)
    c.run(relog + 'ns.Select("say") sim.relog() sim.look() assert(g.fresh == 5 and g.unread == 5)')
    c = guild_client(5)
    c.run(relog + 'ns.Select("say") sim.locked = true sim.world(true) sim.relog() sim.locked = false sim.world() sim.look() assert(g.fresh == 5 and g.unread == 5)')
    # two quick messages of one player around the edge: the heard one is the heard one
    c = guild_client(0)
    c.run('''local t = sim.now sim.club[2] = { "Bob One", "missed", t - 2 } sim.now = t + 1 sim.club[3] = { "Bob One", "heard", t + 1 } sim.club.have = 1 sim.chat("GUILD", "heard", "Bob One", "h") sim.look()
assert(sim.texts() == "before/missed/heard" and not g.msgs[3].k, sim.texts())''')
    # long talk after them: found by scrolling up, in their places, also after the next login
    c = guild_client(30)
    c.run(relog + '''local function check()
    ns.Select("say") ns.Select("guild") while ns.HasOlder(g) do ns.LoadOlder(g) end
    local n, was = 0, 0 for _, l in ipairs({ ns.Older(g), g.msgs }) do for _, m in ipairs(l) do assert(m.t >= was) was = m.t if m.k then n = n + 1 end end end return n end
sim.look() for i = 1, 850 do sim.live("word " .. i) ns.MarkRead(g) end assert(#g.old == 3 and check() == 30, check()) sim.relog() sim.look() assert(check() >= 30 and check() <= 31, check())''')
    # a new guild: its first missed messages are not lost
    c = guild_client(5)
    c.run(relog + '''sim.look() C_Club.GetGuildClubId = function() return "8" end sim.club = { focus = true } sim.fire("PLAYER_LOGOUT") sim.now = sim.now + 100 sim.club[1] = { "Ann Lee", "hello", sim.now - 50 } sim.world(true) sim.look() ns.LookForMissed() assert(sim.texts():find("hello$"), sim.texts())''')
    # a quote made up from a mark does not bring it into the saved file
    c = guild_client(3)
    c.run('sim.look() local m = g.msgs[2] assert(not ns.FindQuoted(g, nil, ns.Hash(m.x), 1) and not ns.FindEdited(g, m.a, ns.Hash(m.x), 1))')


@test
def history_is_kept_by_days():
    c = Client("""BalachkaSettings = { lang = "uk" } local D = 86400 local function conv(id, kind, ...) local c = { id = id, kind = kind, title = id, unread = 0, last = 1, msgs = {} }
for _, days in ipairs({ ... }) do c.msgs[#c.msgs + 1] = { a = "Bob One", x = "d" .. days, t = sim.now - days * D } end BalachkaDB.convs[id] = c return c end
BalachkaDB = { opts = { active = "say", gaps = { { sim.now - 50 * D, sim.now - 40 * D }, { sim.now - 35 * D, sim.now - 1 * D } }, hole = sim.now - D, read = 1 }, convs = {} }
conv("dm:Bob One", "dm", 100, 80, 1).fresh = 2 BalachkaDB.convs["dm:Bob One"].unread = 2 conv("dm:Old One", "dm", 95) conv("guild", "guild", 40, 31, 29) conv("officer", "officer", 31, 2)
conv("channel:Trade", "channel", 2, 0.01).replies = 1 conv("say", "say", 1).unread = 1 conv("system", "system", 1) conv("party", "party", 1) conv("raid", "raid", 0.1) conv("instance", "instance", 0.1)""")
    c.run("""local d = ns.db.convs local function has(id) local t = {} for i, m in ipairs(d[id].msgs) do t[i] = m.x end return table.concat(t, " ") end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2 local home, inside = true, false IsInGroup = function(k) if k == 2 then return inside end return home or inside end
sim.fire("PLAYER_ENTERING_WORLD", false, true) assert(has("say") == "d1" and has("guild") == "d40 d31 d29") -- a reload clears nothing
sim.chat("SAY", "just now", "Bob One", "h") ns.Print("line of this login")
sim.fire("PLAYER_ENTERING_WORLD", true, false)
assert(has("dm:Bob One") == "d80 d1" and d["dm:Bob One"].fresh == 2 and not d["dm:Old One"], has("dm:Bob One"))
assert(has("guild") == "d29" and has("officer") == "d2" and has("channel:Trade") == "" and not d["channel:Trade"].replies)
assert(has("say") == "just now" and d.system.msgs[#d.system.msgs].x == "line of this login")
for _, h in ipairs(ns.db.opts.gaps) do assert(h[1] >= sim.now - 30 * 86400) end
-- still in the group: its talk stays; after leaving too, until a login without the group
sim.wait() assert(has("party") == "d1" and has("raid") == "d0.1" and has("instance") == "")
home = false IsInGroup = function(k) if k == 1 then return home end return inside end sim.fire("GROUP_ROSTER_UPDATE") sim.wait() ns.Select("say") ns.SyncChannels()
assert(has("party") == "d1" and ns.Listed(d.party) and ns.Listed(d.raid) and not ns.Listed(d.instance))
sim.fire("PLAYER_ENTERING_WORLD", false, true) sim.wait() assert(has("party") == "d1") sim.fire("PLAYER_ENTERING_WORLD", true, false) sim.wait() assert(has("party") == "" and has("raid") == "" and not ns.Listed(d.raid))
-- Party is there without a group in both views, one can open it, and a text written to nobody is not lost
sim.frame() local n for _, e in ipairs(ns.W.entries) do if e == d.party then n = true end end assert(n) ns.Select("party") sim.frame() assert(ns.W.sub:GetText() == "Ти зараз не в цій групі")
local sent = #sim.sent BalachkaInput:SetText("hi") ns.Submit() assert(#sim.sent == sent and BalachkaInput:GetText() == "hi") BalachkaInput:SetText("") home = true IsInGroup = function() return home end ns.SendText(d.party, "hi") assert(#sim.sent == sent + 1)
-- the settings
ns.OpenSettings()
assert(ns.Days(d.guild) == 30 and ns.Days(d["dm:Bob One"]) == 90 and ns.Days(d.officer) == 30 and not ns.Days(d.say) and not ns.Days(d.party))
local function steps() local function walk(f) for _, k in ipairs(f.children or {}) do if k.step and k.plus and k.plus.shown and k.text:GetText() == ns.L["Days to keep messages"] then return k end local r = walk(k) if r then return r end end end return assert(walk(BalachkaSettingsPanel)) end
ns.OpenSettings("guild") assert(steps().value:GetText() == "30") steps().plus.scripts.OnClick() assert(ns.Days(d.guild) == 60 and steps().value:GetText() == "60") for _ = 1, 9 do steps().plus.scripts.OnClick() end assert(ns.Days(d.guild) == 0 and steps().value:GetText() == "Завжди" and ns.Days(d.officer) == 30)
steps().minus.scripts.OnClick() assert(ns.Days(d.guild) == 365)
ns.settings.chats.guild = { days = 1 } ns.settings.chats.dm = { days = 0 } sim.fire("PLAYER_ENTERING_WORLD", true, false) assert(has("guild") == "" and has("dm:Bob One") == "d80 d1")""")
    # packed blocks go by their last message; the rest of a block that is half over is not shown
    c = fresh()
    c.run("""local g = ns.Conv("guild") ns.Select("guild") local start = sim.now for i = 1, 1000 do sim.now = start + i * 3600 ns.Add(g, { a = "Bob One", x = "h" .. i }) end ns.MarkRead(g)
assert(#g.old == 4) sim.fire("PLAYER_ENTERING_WORLD", true, false) assert(#g.old == 3 and #g.msgs == 200) while ns.HasOlder(g) do ns.LoadOlder(g) end assert(#ns.Older(g) == 521 and ns.Older(g)[1].x == "h280", #ns.Older(g) .. ns.Older(g)[1].x)""")


@test
def clearing_at_login_keeps_what_is_unread():
    # blocks of the first test builds: plain strings, one of them damaged
    c = fresh()
    c.run("""local g = ns.Conv("guild") for i = 1, 850 do sim.now = sim.now + 1 ns.Add(g, { a = "Bob One", x = "h" .. i }) ns.MarkRead(g) end assert(#g.old == 3)
for i, b in ipairs(g.old) do g.old[i] = b.s end g.old[2] = "zzz" ns.InitDB() assert(#g.old == 2 and g.old[2].to == g.msgs[1].t - 1)
sim.fire("PLAYER_ENTERING_WORLD", true, false) ns.Select("guild") while ns.HasOlder(g) do ns.LoadOlder(g) end assert(#ns.Older(g) == 400)""")
    # the compact view: calls are counted without the place of reading, an old message that goes does not take them along
    c = fresh()
    c.run("""local g = ns.Conv("guild") ns.SetView("compact") for _, d in ipairs({ 40, 3, 2, 1 }) do g.msgs[#g.msgs + 1] = { a = "Bob One", x = "d" .. d, t = sim.now - d * 86400 } end
g.fresh, g.unread, g.replies, g.alls = nil, 2, 1, 1 sim.now = sim.now + 5 ns.began = sim.now sim.fire("PLAYER_ENTERING_WORLD", true, false) assert(#g.msgs == 3 and g.unread == 2 and g.replies == 1 and g.alls == 1)""")
    # the line of new messages moves to the first one that stays
    c = fresh()
    c.run("""local g = ns.Conv("guild") ns.Select("guild") for _, d in ipairs({ 40, 35, 2, 1 }) do g.msgs[#g.msgs + 1] = { a = "Bob One", x = "d" .. d, t = sim.now - d * 86400 } end
g.fresh, g.unread, ns.mark = 4, 4, g.msgs[1] ns.StartSession(sim.now) assert(g.fresh == 2 and g.unread == 2 and ns.mark == g.msgs[1] and ns.mark.x == "d2")""")
    # a reload soon after the login does not lose the clearing of the group; nothing can be sent to a group that is over
    c = Client('BalachkaDB = { opts = {}, convs = { party = { id = "party", kind = "party", title = "p", unread = 0, last = 1, msgs = { { a = "Bob One", x = "old", t = sim.now - 60 }, { a = "me", out = true, x = "mine", t = sim.now - 50 } } } } }')
    c.run("""local p = ns.db.convs.party sim.fire("PLAYER_ENTERING_WORLD", true, false) local m = p.msgs[2] assert(not ns.CanReact(p, p.msgs[1]) and not ns.SendEdit(p, m, "new") and m.x == "mine")
sim.queue = {} ns.InitDB() sim.fire("PLAYER_ENTERING_WORLD", false, true) assert(#p.msgs == 2) sim.wait() assert(#p.msgs == 0 and not ns.db.opts.groupsFrom)
ns.Add(p, { a = "Bob One", x = "new group" }) sim.fire("PLAYER_ENTERING_WORLD", false, false) sim.wait() assert(#p.msgs == 1)""")
    # hundreds of dialogs: the latest are listed, the search finds the rest
    c = fresh()
    c.run("""for i = 1, 200 do sim.now = sim.now + 1 ns.Add(ns.Conv("dm", "Name" .. i, "Name" .. i), { a = "Name" .. i, x = "hi", out = i ~= 2 or nil }) end sim.frame()
local function count() local n = 0 for _, e in ipairs(ns.W.entries) do if type(e) == "table" and e.kind == "dm" then n = n + 1 end end return n end assert(count() == 81) -- one of them is old, but not read
ns.Select("dm:Name1") sim.frame() assert(count() == 82) BalachkaSearch:SetText("name7") sim.frame() assert(count() == 11, count())""")


@test
def every_message_can_be_answered():
    c = guild_client(3, ', view = "compact", only = true')
    c.run("""sim.live("live") sim.look() ns.FeedDown() sim.frame() local n = 0 for _, r in ipairs(ns.W.feedRows or ns.W.feed.children) do if r.shown and r.reply and r.row then n = n + 1 assert(r.reply:IsShown(), r.row.m.x) end end assert(n >= 4, n)
for _, r in ipairs(ns.W.feed.children) do if r.shown and r.row and r.row.m.k then r.reply.scripts.OnClick(r.reply, "LeftButton") break end end assert(ns.replying and ns.replying.k)
BalachkaInput:SetText("yes") ns.Submit() assert(sim.sent[1][1] == "@Ann Lee, yes" and sim.sent[1][2] == "GUILD")""")
    # an old whisper: with its words, as to a player without the addon
    c = fresh()
    c.run("""local d = ns.Conv("dm", "Bob One", "Bob One") ns.Select(d.id) for i = 1, 450 do ns.Add(d, { a = "Bob One", x = "word " .. i }) ns.MarkRead(d) end ns.LoadOlder(d)
ns.StartReply(ns.Older(d)[5]) BalachkaInput:SetText("yes") ns.Submit() assert(sim.sent[1][1] == "«word 5» yes", sim.sent[1][1])
-- one's own packed message in the guild, in words too; a mark never goes out, in no chat
local g = ns.Conv("guild") sim.sent = {} ns.SendReply(g, { a = ns.me, out = true, old = true, x = "my plan" }, "still so") assert(sim.sent[1][1] == "«my plan» still so")
assert(not ns.CanReply({ a = ns.me, out = true, k = "1", x = "|Kq1|k" })) sim.sent = {} ns.SendReply(d, { a = "Bob One", k = "1", x = "|Kq1|k" }, "hm") assert(not sim.sent[1][1]:find("Kq"))""")


@test
def reading_above_stays_in_place():
    c = fresh()
    c.run('''
local W, g = ns.W, ns.Conv("guild") local wheel = W.scroll.scripts.OnMouseWheel
for i = 1, 300 do ns.Add(g, i % 2 == 0 and { x = "loot " .. i, sys = true } or { a = "Bob One", x = "line " .. i }) end
ns.Select("say") sim.frame() ns.Select("guild") ns.MarkRead(g) ns.mark, ns.toMark, ns.toBottom = nil, nil, true
wheel(W.scroll, 1) sim.frame() assert(W.AtBottom()) -- a step before the chat is drawn does not lose the place
local function sight() for _, r in ipairs(W.content.children) do if r.shown and r.m and r.top + r.tall > W.scroll:GetVerticalScroll() then return tonumber(r.m.x:match("%d+")) end end end
for _ = 1, 30 do wheel(W.scroll, 1) end local was = sight()
for i = 301, 420 do ns.Add(g, { a = "Bob One", x = "line " .. i }) sim.frame() end assert(math.abs(sight() - was) < 30, sight() .. " " .. was)
-- more unread than is kept unread: the number says what is there
ns.Select("say") for i = 1, 1700 do ns.Add(g, { a = "Bob One", x = "more " .. i }) end assert(g.fresh <= #g.msgs and g.unread <= g.fresh)''')


@test
def text_contrast_is_readable():
    for theme in ("calm", "warcraft"):
        contrast(theme)


def contrast(theme):
    c = fresh()
    c.run(f'ns.SetTheme("{theme}")')
    c.run('names = {} for k in pairs(ns.CLASS) do names[#names + 1] = k end')

    def lum(rgb):
        v = [x / 12.92 if x <= .03928 else ((x + .055) / 1.055) ** 2.4 for x in rgb]
        return .2126 * v[0] + .7152 * v[1] + .0722 * v[2]

    def ratio(a, b):
        a, b = sorted((lum(a), lum(b)), reverse=True)
        return (a + .05) / (b + .05)
    col = {k: [v[1], v[2], v[3]] for k, v in c.run("return ns.color").items()}
    pairs = [("text", b) for b in ("window", "sidebar", "active", "input", "bubble", "bubbleOut")] + [
        ("muted", b) for b in ("window", "sidebar", "active", "input")] + [("quote", "bubble"), ("quote", "bubbleOut"), ("accent", "bubble"), ("accent", "bubbleOut")] + [("link", "bubble"), ("link", "bubbleOut"), ("onAccent", "accent")] + [(n, b) for n in ("guild", "friend", "other", "mention") for b in ("window", "sidebar", "active", "bubble", "bubbleOut")] + [("accent", "window"), ("accent", "active"), ("muted", "bubble"), ("text", "bubblePing"), ("quote", "bubblePing"), ("mention", "bubblePing"), ("onAccent", "mention")]
    low = min((ratio(col[a], col[b]), a, b) for a, b in pairs)
    cls = min((ratio(c.run(f"return {{ ns.ClassColor(names[{i}]) }}").values(), col["window"]), i) for i in range(1, 10))
    print(f"      {theme}: lowest contrast {low[0]:.1f} ({low[1]} on {low[2]}); class names {cls[0]:.1f}")
    for item in ("9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000"):
        out = c.run(f'return ns.Render("|cff{item}|Hitem:1|h[A]|h|r")')[4:10]
        rgb = [int(out[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        assert min(ratio(rgb, col["bubble"]), ratio(rgb, col["bubbleOut"])) >= 4.5, (item, out)
    assert low[0] >= 4.5 and cls[0] >= 4.5


@test
def every_widget_method_and_event_exists_in_the_client():
    known = set((ROOT / "tools/client_api_1.60.1.txt").read_text().split())
    src = "\n".join(p.read_text() for p in ADDON.glob("*.lua"))
    lua = {"gsub", "gmatch", "find", "match", "sub", "byte", "upper", "lower", "rep", "format", "Set"}
    # GameTooltip and ScrollingMessageFrame methods come from the client and its Lua, not the generated docs.
    lua |= {"SetOwner", "SetHyperlink", "ScrollUp", "ScrollDown", "ScrollToBottom", "SetScrollOffset", "GetScrollOffset", "AtBottom", "GetNumMessages", "GetMessageInfo"}
    lua |= {"Dirty", "Measure"}  # the compact feed's own
    used = set(re.findall(r"[\w\)\]]:([A-Za-z]+)\(", src)) - lua
    used |= {f"{a}.{b}" for a, b in re.findall(r"\b(C_\w+)\.(\w+)", src)}
    used |= set(re.findall(r'"((?:CHAT_MSG|PLAYER|GUILD|FRIENDLIST|GROUP|UPDATE|WHO|ADDON|CHANNEL|BN|TRADE|CLUB|INITIAL)_[A-Z_]+)"', src)) | set(re.findall(r"\b(CHAT_MSG_\w+) =", src))
    missing = sorted(used - known)
    assert not missing, missing


def attempt(name):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        try:
            globals()[name]()
            return True, out.getvalue() + f"ok    {name}"
        except Exception:
            return False, out.getvalue() + f"FAIL  {name}\n" + traceback.format_exc(limit=-2)


if __name__ == "__main__":
    with ProcessPoolExecutor(min(4, os.cpu_count() or 1)) as pool:  # each test has a client of its own
        done = []
        for good, text in pool.map(attempt, [t.__name__ for t in TESTS]):
            done.append(good)
            print(text, flush=True)
    sys.exit(not all(done))
