# Balachka: a messenger instead of the chat window (WoW Forever)

![Dialogs](curseforge/screens/01-dialog.png)

<details><summary>More pictures</summary>

![Compact view](curseforge/screens/02-compact.png)
![Mentions](curseforge/screens/03-mentions.png)
![Edit and reply](curseforge/screens/04-edit.png)
![Player menu and search](curseforge/screens/05-menu.png)
![Settings](curseforge/screens/06-settings.png)
![Warcraft theme](curseforge/screens/10-warcraft.png)
![Reactions and new messages](curseforge/screens/11-new.png)
![Spam filter](curseforge/screens/12-spam.png)

</details>

The pictures are painted by the stand-in client below, with invented people and messages.

`Balachka/` is the addon; its interface is in English (default) or Ukrainian. It is played with in the game since 29.12.2026 and checked in the stand-in
client below; the plain feed under the chat lockdown of instances has been seen only in the stand-in. `make shots` paints its pictures into `docs/` (not kept in the repo) from the addon's real Lua, fonts and
textures, with invented people and messages.

## Why this one

- Whispers, guild, party, raid, nearby and all channels in one messenger window, with history and unread numbers, instead of the game's chat and not beside it.
- Two views: the full window, and a see-through feed for playing with the name, class and level of the speaker, a one-click reply and a filter by chat.
- Sent messages can be edited.
- Every chat has its own settings: notifications, sound, and which game lines (loot, experience, professions, money, …) it shows.
- The spam filter shows its catch: a click puts the hidden messages back in their places (the last 50 of a channel, until logout or `/reload`).
- A calm look by default, the Warcraft one by choice; Ukrainian and English whatever the language of the game; MIT.

**Beside other chat addons** (checked on 29.12.2026 by their pages and sources, not by running them): WhisperMessenger, Chattynator, Prat 3.0, WIM,
Glass and GudaChat work on WoW Forever too. In none of these six did we find editing of sent messages or a Ukrainian interface. The closest is
WhisperMessenger: it also has quotes, reactions, mentions, a spam filter and a line of new messages.

Take another one if you need: other versions of the game as well (WhisperMessenger, Glass and others), ElvUI skins (Chattynator), dozens of separate modules (Prat), a window for each conversation (WIM).
Balachka is young and for WoW Forever only.

## What works and where the client stops it

| Wish | How it works | Limit |
|---|---|---|
| Calm look | own dark theme, IBM Plex Sans, text 12–20 (`A−`/`A+`) | |
| Warcraft theme | «Look» in the settings: the game's own stone, gold dialog frame, tooltip borders, check boxes and Friz Quadrata, switched at once. The addon only names the client's files (`ART` in `Theme.lua`), none are shipped | |
| Colour of a name | guild mates green, friends (game and Battle.net) violet, everyone else sand: in chats, the list and the search; in the compact view the name has the colour of the class; the class colours the class word | |
| Pictures | the class of a player and the picture of a channel, in both themes: in the list, the search, the header, beside the messages, in the pop-up and the hints after `@`; in the compact view in the bottom row, in the menu of its arrow and before the names in the feed, one's own too. When the row is narrow, the built-in chats, General, Trade and LookingForGroup shrink to the picture, with the name in the tooltip; other channels share one picture and keep the name. The files are the game's | a player whose class is not known yet, and a Battle.net friend, has a letter or nothing |
| Dialogs, history, unread | saved per character. Whispers are kept for 90 days, the guild and its officers for 30, both set on their pages of the settings (1 day to forever); a group's talk until the first login without that group, so it can be read after leaving, and Party stands in both lists even without a group; nearby, channels and System until the next login (a `/reload` keeps them). What is over is deleted at the login. In memory: the last 200–400 as they are (up to 1000 while not read), older ones packed in blocks of 200 (`History.lua`) and unpacked as one scrolls up in the full window; a chat that is not kept for days has about 2000 messages at most, System only the last ones. A chat opens at the first message not read yet, under the line «New messages»; the number goes down as one scrolls, the arrow goes to the end. In the compact view the line stands before what came while the window was folded or another chat was filtered; when a group turns the view on by itself, it stays at the latest lines | the game writes them to disk on logout or `/reload`; packed messages can be read, but not replied to or reacted to, and the compact view shows only the latest lines |
| Guild messages missed while offline | shown at login, after a reload and at the end of the chat lockdown (`C_Club`, the source of the game's own guild window): among the last 1000 of the guild, the last 100 on the first run; counted as unread, without sounds or pop-ups | the game gives an addon a mark (`\|K…\|k`) that it draws as the text, not the text itself: so no emoji, mentions or reactions there, a reply carries the author's name without a quote, and nothing can be saved. The addon keeps the times when it did not listen and takes these messages from the server again at each login. Only the guild: the server gives addons no whispers, groups or channels |
| Class | from the sender's GUID | |
| Level | from the sender's GUID when the game knows it; guild, friends, group, target, mouseover, other Balachka users; click the dialog's header for `/who`. The compact view shows the class picture before a name and the level after it, and colours the name by class; the game's lines have the colour and the level | how often the game knows a stranger's level is to be seen in the game; under the chat lockdown names are secret, so nothing is added |
| Channels | every joined channel is listed, even a silent one; `+` by «Channels» joins or creates one (name, then an optional password), hides or leaves | `Trade` and the like work only in some zones |
| Emoji | 40 pictures; sent as `:fire:` | people without the addon see `:fire:` |
| Links of the game | shift click on an item, a quest, a spell while the field is open puts the link into it; also from addons that use the old `ChatEdit_InsertLink` (Questie) | a few places of the game ask first whether its own field is open (the link button of a profession, quest items in the tracker) and do not see ours; telling them would taint the chat needed in instances |
| Links | click → the address is selected for Ctrl+C | an addon may not open a browser or use the clipboard |
| Edit | pencil on hover, or Up in an empty field; whispers, party, raid, guild, officers | seen only by Balachka users; in a whisper to anyone else a `*new text` message goes instead |
| Messages hidden by the game's language filter | a click on `[Show Message]` puts the text in place | works until logout: later the game no longer has the text; not in instances while the game locks the chat for addons |
| Own whisper held by the game for its language | not handled: the game asks «rewrite or send anyway» only in its own chat (`CAUTIONARY_CHAT_MESSAGE`), which is hidden | the whisper may not arrive, without a notice |
| Compact view | the lines icon in the header, «Turn on now» in the settings, or by itself on joining a party or raid (it goes back after the group unless the view was changed by hand): a see-through feed of the chats chosen in the settings, with its own place and size; the mouse goes through it except for links, the bottom strip and the edges. Enter shows the field; it stays open after sending, until Esc or Enter in the empty field. The row at the bottom is the filter: «All» shows the chats chosen in the settings together, a click on a chat shows it alone, with the number of unread messages beside the name, and Enter then writes there; the click itself does not open the field, so the movement keys keep working on the run. The arrow in the row lists every channel and the latest dialogs; one taken from it stays in the row until removed by a right click. A dialog is closed by the cross on it while it is shown alone, or by a right click on it at any time; it comes back with the next message, the history stays. Under «All», a click on `[Guild]` in a line writes there. Tab in the empty field takes the next chat. The small arrow before a message replies to it, a right click on it or on the name reacts and more; every message has its name; the arrow at the corner of the feed goes back to the latest lines after scrolling up | |
| Player menu | right click on a name in a chat, the feed or the list: reply, whisper, mention, invite to the party, to one's own channel or to the guild, copy the name, add to friends, ignore | our own menu: the game's one would be tainted, so there is no Target, Follow or Report |
| Settings | the gear by the search or in the bottom strip of the compact view, or `/bal settings`: language, look, text size, background of the compact view, for how many days whispers and the guild are kept, and for each chat whether it is listed, counts unread messages, notifies (mentions, every message), sounds, pops up, is seen in the compact view, and which game lines (experience, skills, loot, money, reputation, honor, the rest) it shows; shared by all characters, except hidden channels, the text size and the window | the whisper sound is the game's own and is not switched here |
| Mentions | `@all` (also `@ll`, `@всі`) rings everyone who has Balachka in the guild, group, raid or one's own channel; `@Name` rings one player; Tab after `@` completes. The folded window counts whispers (with chats set to notify about every message), replies with mentions, and `@all` apart, and shows the newest one for 6 seconds | people without the addon see plain text; `@all` rings nobody in General, Trade and the like |
| Reactions | the smile on hover, or «React to this message» in the player menu; one of 8 emoji per player and message, the same one again takes it back; a click on a reaction joins it, hovering names the players | seen only by Balachka users (0.3 or newer); whispers, party, raid, guild, officers |
| Spam filter | in the game's own channels (General, Trade, …) hides a message its author repeats within 5 minutes, and sellers of boosts and gold (a selling word next to the goods, real money, a shop's address, or a boost with a price); two switches in the settings of each channel, on at first. Friends, guild mates and whoever mentions you are never hidden. The header tells how many were hidden, a click puts them back in their places (in the compact view: the arrow menu of the filtered channel) | word lists in `Spam.lua`, English and Cyrillic; the hidden ones (the last 50 of a channel) are kept until logout |
| Reply | arrow on hover; the quote stands above the answer, a click on it scrolls to the original | Balachka users see the quote (whispers, party, raid, guild, officers); others read `@Name, …` in a group or channel, `«quote» …` in a whisper |
| Screenshots | upload with any cloud screenshot tool and paste the link: it shows as «Screenshot · prnt.sc», a click gives the address to copy | the client cannot download a picture, so it opens in the browser |
| Pictures in the chat itself | `tools/img2chat photo.jpg`, then Ctrl+V and Enter; up to 80×80 px, 16 colours | seen only by Balachka users; not in say or channels. A real photo cannot be shown: the client loads images only from its own folder |

In dungeons, raids and battlegrounds, while the game's chat lockdown is on, message text is secret to addons: the
full window shows the chats and lines switched on in the settings together in one plain pane. The compact feed still shows the chat chosen in the row, or all of them;
whispers come in any chat, as their sender is secret too, and lines of a channel whose name the game hides come in any channel. Lines that came under the lockdown have no emoji, edits, replies, unread numbers or pop-ups and are gone when it ends, and only the game's own field can write. Otherwise Enter opens Balachka's field in instances too. When the lockdown begins in combat, the keys cannot be given back to the game until the combat ends: Enter then only reminds of `/` (`/p hello`). The `/` key always opens the game's own field, for `/cast`, `/target` and other protected commands. `/reload`,
`/w`, `/r`, `/y`, `/e`, addon commands and emotes work in Balachka's field too.

The System conversation holds what the game's main chat window would print besides chat itself, so its contents follow
the game's settings for that window. Experience, honor, reputation, skills, loot and money come even if the game shows them
in another tab (experience is in «Combat Log» by default). The settings can send each kind to other chats instead or as
well; while the character is in none of the chosen chats, the line goes to System.

Words live in `Balachka/Locale.lua`: the English text is the key, another language is one more table there and a row in
`ns.LANGUAGES`.

A picture from someone who is neither a friend nor in the guild waits for a click: at most three at a time, and only
where there is already a chat with them. Players on the ignore list reach nothing.

Class and level go in a hidden addon message to a player who whispers, whose dialog is opened, or whose addon asks (at
most once in 10 minutes for a dialog, once a minute for an answer): this is how two copies of Balachka find each other.

## Commands

Drag the header to move the window, any edge or corner to resize it (from 430×240).

`/bal` hide or show · `/bal settings` · `/bal off` back to the Blizzard chat · `/bal on` · `/bal reset` window place and size.
The cross on a dialog (or its menu) takes it off the list; its history stays, and a new message or the search brings
it back. On a channel it hides the channel; `+` shows it again. The search covers dialogs, channels and every player the
addon has met (guild, friends, chat); Enter opens the first result, and an unknown name can be written to directly.
The list shows the 80 latest dialogs and all with unread messages, the search finds the rest.

## Development (needs Docker)

- `make test` — behaviour checks in the stand-in client (`tools/sim.lua`, `tools/client.py`); also checks that every
  widget method, `C_*` function and event the addon uses exists in the client's API list (`tools/client_api_1.60.1.txt`,
  taken from the `forever` branch of Gethe/wow-ui-source, build 71619).
- `make shots` — repaint `docs/`; `make gallery` — repaint the English pictures of the project page, `curseforge/screens/`; `make assets` — redraw `Media/*.tga` and `Emoji.lua`.
- Class and channel pictures and the Warcraft theme need the game's files, which are not in the repository: put them into `tools/art/` (ignored by git) as
  `Fonts/FRIZQT___CYR.TTF` and `Interface/<path in small letters>.png`, for example from the `forever` branch of
  Gethe/wow-ui-textures. Without them grey stand-ins are painted; the tests do not need them.
- `make install` — replace the addon in the game's folder (`ADDONS=…/_forever_/Interface/AddOns`, on the command line or in `local.mk`, which git ignores), then `/reload`; when
  files or textures were added, restart the game so that it sees them.

## Release to CurseForge and GitHub

`.github/workflows/release.yml` runs `make test` on every push to `main`. A tag like `v1.0.0` also uploads the addon to
CurseForge with the BigWigs packager (`.pkgmeta`) and makes a GitHub release with the same notes and archive:

1. Describe the changes in `CHANGELOG.md` under `# 1.0.0` (this part becomes the release notes; the upload stops without this
   heading), commit, push.
2. `git tag v1.0.0 && git push origin v1.0.0`. A tag with `alpha` or `beta` in it makes a file of that type, any
   other a release. The version in the TOC comes from the tag. On GitHub each one is
   shown as the latest release.

Set up once: `## X-Curse-Project-ID` in `Balachka/Balachka.toc`, and the secret `CF_API_KEY` in the GitHub
environment `curseforge`, whose deployment rule lets in only tags `v*` (a token from https://authors.curseforge.com/#/settings/api-tokens). Without either the upload stops with an error. The
project page's text, logo and pictures are in `curseforge/`; the workflow does not update them.

The code is under the MIT licence (`LICENSE`). Fonts: IBM Plex Sans (OFL, `Balachka/Media/IBMPlexSans-OFL.txt`). Emoji: Twemoji 17.0.3 (CC-BY 4.0,
`tools/assets/emoji/LICENSE-GRAPHICS`).
