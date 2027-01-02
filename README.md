<img src="docs/icon.png" alt="One More Thing icon" width="96" align="right">

# One More Thing

A quiet in-town reminder of profession recipes you can pick up right where you're standing, for WoW: Forever.
Get it on [CurseForge](https://www.curseforge.com/projects/1864723).

**Why:** One More Thing turns what the game knows into what you should do next, right where you are. Less backtracking, fewer lookups, more time doing what you enjoy.

![The card in town, with a recipe's skill-up tooltip](docs/screenshots/card.jpg)

A quiet reminder for profession recipes. When you arrive somewhere (walking, flying, a
portal, a teleport or your hearthstone) near a vendor, trainer or mob with recipes for you, a
small card lists what you can pick up there that you don't know yet, grouped by profession.
No resting and nothing to type: you just play. Click a row (or its map button) for a waypoint.
Polestar Guides or TomTom are used if installed, otherwise the game's own map pin.

## What it tells you about
- **Vendors and trainers** where you are: recipes ready to learn now, and ones a few skill
  points ahead ("9 to go").
- **Mobs nearby that drop recipes**, with the drop chance (only drops of 1% or better, so it
  stays calm), and **dungeon drops** anywhere in the zone the entrance is in.
- **Quests that teach recipes**, near whoever starts them, like Forever's "Camping 101".
- **Trainers who can raise your skill cap** when you're at it, and Cooking, First Aid and
  Fishing if you don't have them yet.
- **Your other characters:** recipes your alts can learn now, ones they'll need later, and the
  ones you've mailed them: still in the mail, in their bags or bank, up for auction or sold,
  as far as the game has shown. Soulbound ones say who has to buy them.
- **A new character:** pick the professions your next character will have.
- **Resale** (with Auctionator): vendor recipes worth buying to sell on the auction house,
  after the cut. Only once one of your characters has sold one (a listed price isn't a sale),
  only on a recent price, never when your own last auctions of it expired unsold, and never
  "buy more" when you already have some.
- **A small gem** on recipes only one vendor on your side sells, in limited stock.
- **New looks:** a "new look" note on recipes whose item has an appearance you haven't collected,
  and a reminder before you sell, mail or disenchant gear with one: equip it once to keep the look.
  Turn on **vendor looks** to see, on a Looks tab, vendors where you stand selling gear with one.
- **How much of each profession you've collected**, on each heading ("42 of 118").
- **Holiday vendors and quests** only while the holiday is on (Winter Veil, the Darkmoon Faire,
  the Lunar Festival and the rest, by the game's calendar).

Each recipe shows once, under its strongest reason. Every one of these can be turned off in
the settings. To see them all at once, press **Preview the card** in the settings.

## Where the list comes from
1. **Built in:** every recipe vendor, trainer and drop from ForeverDB (Forever's own game
   files, QuestieDB, the MaNGOS databases and players' recordings), placed on Forever's maps,
   plus trainer skills from ForeverDB.net and levels from What's Training?. Works on your first
   visit to any town. Prices players saw at a Forever vendor show exactly; list prices from the
   game files are marked "~" until you open that vendor yourself. When the data isn't sure,
   the card says so ("~", "may need level 10").
2. **What you see yourself:** each vendor or trainer you open is recorded and wins over the
   built-in entry, so anything Forever changed is corrected as you play.

It asks the game which recipes you already know. If your client doesn't answer that, open
each profession window once; until then it leaves that profession out and says so.
A getting-started window appears on first login.

<img src="docs/screenshots/welcome.jpg" alt="Getting-started window" width="480">

 Learned recipes are matched by
spell ID as well as name, since some names changed between Classic and Forever.

The list is best first: recipes you've starred, then the biggest skill-ups, then the nearest NPC.
Star a recipe (the star on its row) to keep it at the top on all your characters. Long lists
show the first dozen; "Show all" opens the rest, and the mouse wheel scrolls them.

In cities the whole city counts as "here". Elsewhere (a small town, or a lone vendor out in the
wild) only vendors and trainers within about 120 yards are listed. Each vendor or trainer
pops the card up once; it can again after you've gone well away from it.

## The card
<img src="docs/screenshots/pill.jpg" alt="The small reminder after the card shrinks" width="480">

- Each row shows whether the recipe would still give you **skill-ups** (orange, yellow, green or gray),
  from Forever's own SkillLineAbility table.
- **Available now** lists what you can learn today. **Coming soon** lists recipes a few points
  ahead, with how far to go, like "9 to go (needs 200)".
- **Waypoints to all** sets one waypoint per vendor or trainer.
- **Later** shrinks the card to a small pill; it also shrinks on its own after 25 seconds,
  and when combat starts. Click the pill to open it again, right-click to be done.
- **X** on a row: don't remind me about that one again.
- Drag the card (or pill) to move it. Ctrl + mouse wheel makes it bigger or smaller
  (BlizzMove works too). Controllers work through the game's Gamepad UI.
- **Tabs, one list at a time**: the banner says how many things are here for you and the top
  thing to do, with a waypoint to it. Under it, a tab for you, each of your characters with
  something here (up to 3, then "Other characters"), the mail, selling, later, the Collections
  journal and settings. Click a tab for just its list; right-click one for its settings. Untick
  "Card: tabs, one list at a time" under Look in the settings for one long list.
- **Compact card** (a setting): one slim line saying what's here, with a button per category.
- **Two themes** (a setting): Forever, the game's own gold dialog edge on warm dark brown (the default), or Modern, flatter and cooler.

## Settings
![Settings page](docs/screenshots/settings.jpg)

Options > AddOns > One More Thing (or `/omt config`, the gear on the card, right-click the
minimap button, or shift-click the small reminder). Six sections, one at a time, from a row of
icons at the top: Pop-ups (when the card appears, the small reminder, the reopen key, the
minimap button), Recipes (which sources to list, how far ahead and below your skill to look),
Characters (your professions, your other characters, a character you haven't made yet), Selling
(auction prices and resale), Look (how the card looks) and Help (getting started, what's new,
report a bug, credits). It remembers the section you last opened.

After an update, the first time you log in, a small "What's new in One More Thing" card shows
that version's changes, once for your whole account (never in a fight, or over the card or a
vendor). Turn it off with Update notes in Help, where What's new opens it again any time.

### Languages
The settings page speaks German, Spanish and French when your game does, with the card and
everything else to follow; anything not translated yet shows in English. These first
translations are drafts: if you're a native speaker and something reads oddly, tell us through
the Community feedback form and we'll fix it and credit you. "Show it in English" (under Look)
keeps One More Thing in English whatever your game's language.

## Commands
- `/omt` show the card for where you are now
- `/omt config` settings
- `/omt minimap` show or hide the minimap button
- `/omt soon <n>` also list recipes up to n skill points ahead (default 10)
- `/omt low <n>` or `/omt low all` hide recipes more than n points below your skill (default 25)
- `/omt collapse <seconds>` when the card shrinks (0 = never)
- `/omt list` what it remembers
- `/omt unhide` bring back hidden recipes
- `/omt demo` preview the card
- `/omt welcome` the getting-started window
- `/omt reset` forget all vendors and trainers

## Found a bug?

Press **Report a bug** in the settings (or type `/omt bug`). The link is already selected: press Ctrl+C, paste it in your browser and press Submit. The GitHub issue is filled in for you, including any errors the addon caught by itself, with every player's and character's name left out. Or paste the report into a comment on CurseForge or Reddit. I read every comment.

(Report a bug and the error guard follow [Manners](https://github.com/fpsacha/Manners) by Sacha, MIT. Thank you.)

(Showing uncollected mounts, pets, toys and appearances in the Collections journal is learned from Uncollected by Brandon Birkholz, MIT. If you have Uncollected installed, it does this and One More Thing stays out of its way. Thank you.)

## License
GPL-3.0, because the built-in data comes from ForeverDB (GPL-3.0). LICENSE-DATA.txt lists
ForeverDB's sources and their licenses. `tools/make_data.lua` rebuilds Data.lua from a
ForeverDB download, plus (optionally) Forever's new trainer recipes from RecipeFinder's data.

## Credits
Optional, never bundled: Polestar Guides by 0xFitz, TomTom, Auctionator, BlizzMove and Can I Mog It.
Minimap button through LibDataBroker-1.1, LibDBIcon-1.0, CallbackHandler-1.0 and LibStub
(embedded libraries keep their own licenses). Built-in vendor and trainer data from the
ForeverDB addon by Fatedfr (GPL-3.0). Trainer skills and Forever's new trainer recipes: [Data from
ForeverDB.net](https://foreverdb.net), partly via RecipeFinder by quaantax (https://github.com/quaantax/RecipeFinder, GPL-3.0).
Forever's level requirements, quests and boss drops from What's Training? by Sveng (MIT), and
AllTheThings (MIT) as a second witness. Corrections from players' own exports (`/omt export`).
The right-click menu on card rows is an idea from EasyFind (all rights reserved: the idea only, none of its code).
The What's new card after an update is an idea from EasyFind (all rights reserved: the idea
only, none of its code).

## Development
- `lua tests/harness.lua` runs the test suite against a mock WoW client (Lua 5.1).
- `tools/make_data.lua` rebuilds `Data.lua` from ForeverDB (see the usage note at the top of the file).
- Releases: pushing a new `## Version` to `main` releases it. See RELEASING.md.
- Notes for AI agents working on this repo: AGENTS.md.
- The factory page: how this addon gets built, live. Where work flows and waits, how stable, tested and secure the builds are, and what the system learned: https://urbanpabs.github.io/onemorething/
