# 1.1.4

- Compact view: while the game restricts chat, mostly during a boss fight, the feed stays on the chat you have chosen and the chats in the row can be switched. Whispers are shown in any of them, as the game hides who wrote

# 1.1.3

- In dungeons Enter and R open Balachka's field again and write to the chat you have chosen, not the game's field with "Say". Only while the game restricts chat for addons, mostly during a boss fight, one writes through the game's own field: press / and type, for example, /p hello. Balachka reminds of it

# 1.1.2

- The game's own chat field no longer stays on the screen as a bar under the window when you leave it with a text inside

# 1.1.1

- One can reply to every message of a player: to the guild messages from the time you were offline and to old packed ones too. In the guild and other group chats such a reply starts with the author's name and has no quote. There is no reply arrow only when the game does not know the author any more, and on your own messages sent while the addon was off

# 1.1.0

- What the guild wrote while you were offline is shown at login, with its real time, under the "New messages" line: as far as the last 1000 messages of the guild go. The same after a reload, and after a dungeon where the game hides chat from addons. The game does not let an addon read these texts, only show them: they have no emoji, replies or reactions
- History is kept by days, not by the number of messages: whispers for 90 days, the guild for 30, both can be set in the settings, up to forever. Older messages are stored packed and come back as you scroll up in the full window
- A party's or raid's chat stays after the group is over and is cleared at the next login. Party is always in the list, like the other chats. Nearby, channels and System are cleared at each login

# 1.0.0

The first full release: a calm, messenger-style window instead of the default chat of WoW Forever. Everything it does, from the start:

**The window**

- Whispers, Battle.net ones too, guild, party, raid, instance, nearby and all channels in one list, with history, unread numbers and the time of each message
- Class and level of the other player, pictures of classes and channels, names coloured by relation: guild, friends, others
- A chat opens at the first message you have not read, under a "New messages" line
- Search over dialogs, channels and every player the addon has met; dialogs can be closed and come back with the next message
- Moved by the header, resized from any side or corner; text size from 12 to 20
- Folded into a small button with counters and a pop-up of the newest message

**Messages**

- Replies with a quote, edits of what you have sent, reactions
- 40 emoji, with a picker
- Mentions of one player or of everybody, with a counter of their own; Tab completes the name
- Clickable links: a click gives the address to copy; a link to a screenshot site is shown as "Screenshot" with the name of the site
- Items, quests and spells go into the message by shift click, from Questie and other addons too
- Very small pictures between players with Balachka, made by a tool from the repository
- "Show Message" opens messages hidden by the game's language filter

**Compact view**

- A see-through feed for playing, turned on by hand or by itself in a party or raid, with its own place and size
- The class, name and level of the speaker, and a reply by one click; the background from clear to solid
- A row of chats at the bottom: one chat or all of them, unread numbers, whispers can be closed there
- A click on a chat only switches to it, so you can do it on the run. The field stays open after sending; Esc, or Enter in the empty field, goes back to the game, Tab in the empty one takes the next chat

**Players and channels**

- Right click on a name: reply, whisper, mention, invite, copy the name, add to friends, ignore
- A click on the header of a dialog asks the game for the level
- Your own channels: create one, with a password or without, join, hide or leave
- Spam filter in General, Trade and the like: hides repeats and sellers of boosts and gold; a click brings them back

**Settings**

- For each chat: notifications, sound, pop-ups, and which lines of the game it shows (experience, professions, loot, money, reputation, honor); whispers have the sound of the game itself
- Commands: /bal hides or shows, /bal settings, /bal off gives the default chat back, /bal on, /bal reset
- Two looks: the calm one, and a Warcraft one made of the game's own stone, gold frame, icons and font
- English and Ukrainian, whatever the language of the game

Quotes, edits and reactions are seen by players with Balachka; everybody else gets plain text. While the game restricts chat in dungeons, raids and battlegrounds, a plain feed is shown.

Known limit: when the game holds a whisper of yours because of its language, its question "rewrite or send anyway" is not shown in Balachka, and the whisper may not arrive.

**New since 0.3.0-beta**

- Pictures of classes and channels in the calm look too, and in more places: the list, the header, beside messages, pop-ups, hints after @, the bottom row of the compact view and before your own name in its feed
- Compact view: the field stays open after a message is sent, so you can write the next one at once. Esc, or Enter in the empty field, goes back to the game
- The addon starts after a full restart of the game too: the font files could be not loaded yet, and the game's own chat stayed instead, or some names in the compact row were empty
- Compact view: a click on a chat in the bottom row only switches to it and no longer starts typing, so you can do it on the run. Enter writes there
- Compact view: whispers can be closed, by the cross on the open one or a right click on any of them in the bottom row
- Compact view: messages are easy to tell apart. The picture of the class and a bold name in its colour instead of the class in words, a small level, the text in a quieter font, and more air between messages than inside one
- "Show Message" works on messages hidden by the game's language filter: a click puts the text in place. Two of them in a row from one player are no longer taken for a repeat by the spam filter
- Shift click puts links into the field from Questie and other addons too, and no longer changes the tracking of the quest or opens the stack splitter on the way

# 0.3.0-beta

- Warcraft theme: the game's own stone, gold frame, icons and font (Settings → Look); the calm look stays the default
- Reactions under messages: the smile on hover, or a right click on a name in the compact view. Seen by players with Balachka 0.3 or newer
- A chat opens at the first message you have not read, under a "New messages" line; it counts as read as you scroll down
- Spam filter in General, Trade and the like: hides repeats within 5 minutes and sellers of boosts and gold. A click on the chat's header brings them back; both switches are in the settings of each channel
- Compact view: class and level after every name, as soon as they are known
- Compact view: an arrow jumps to the latest messages after scrolling up

# 0.2.0-beta

First public beta.

- Messenger-style window: dialogs with history, unread numbers, class and level
- Compact see-through view for parties and raids, with a filter by chat
- Replies, edits, mentions, emoji, clickable links
- Own channels, player search, a menu on right click
- Settings for each chat; English and Ukrainian
