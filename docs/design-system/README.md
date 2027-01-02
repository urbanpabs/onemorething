# One More Thing

One More Thing tells a player what they can do **right now, nearby**, to get something they want: a recipe to learn, a trainer to visit, a drop in this zone, something for an alt. Every screen in this system serves that promise, and nothing competes with it.

This is the one reference for every One More Thing window: the card, the overview, settings and the welcome page. Agents build from it, and pictures are checked against it. Approved by Paula, the owner, before anything is built from it.

## Where it comes from

What we learned from building One More Thing, and from three addons players love (studied, never copied):

- **Veil of Azeroth:** a native look (the game's gold dialog edge, warm dark brown), the same skeleton on every screen, one straight column of controls, segmented choices, preset cards, and a dashboard with a live preview.
- **Books on map Forever:** a header that answers "what's next?" with progress and milestones, have/don't-have icon grids per character, search plus two filters, and a **Forever and a Modern theme**.
- **Skycoat** (MIT): weather and frost that settle on the game's own frames, driven by the zone's live weather. An optional effects layer here, credited.

## Principles

1. **Act now, nearby.** The first thing a window shows is what the player can do here, now. Everything else is one click away.
2. **Two seconds to read.** A player knows what a window is for, and what to do next, in two seconds. If a screen needs a sentence to explain, the screen is wrong.
3. **A click budget per task.** The most common task costs the fewest clicks: arriving somewhere is 0 (the card pops up), going there is 1 (the map pin), why this is 0 (hover), planning a profession is 2, changing a setting is 3 at most.
4. **Adapt, don't ask.** The card picks its own layout from what it has to show. Players choose what we track, not how the window is drawn.
5. **One job per window.** The card is the pop-up for here and now. The overview is the window you open on purpose, with Professions and Collections. Settings set things. The welcome page teaches once. They share one skeleton, so they feel like one addon, and never look like each other's job.
6. **Icons carry signals; words on hover.** Skill color, source (vendor, trainer, drop, quest, dungeon), new look and price are icons and numbers. The tooltip has the words. Color never works alone: gray recipes also get a dashed border.
7. **Native fantasy, two themes.** Forever looks like the game itself. Modern is flatter and cooler. Both use the game's gold for headings and one accent for the single primary action.
8. **Add, never take away.** Every feature a player can reach today stays reachable, with its saved value.
9. **Effects are seasoning.** Glow, motion and weather are optional, subtle, never in combat, and off for players who ask for less motion. Nothing runs while a window is closed.
10. **Measure it.** Every window has a click-budget test and a picture check against this system. The number of layouts a window can take is counted, and kept small.

## The skeleton (every window)

From top to bottom, always in this order:

1. **Header:** the icon disc, the window title in `gold`, the version in `muted`, at most one action (a theme or language menu), and the close button.
2. **Tabs** (or a rail, in the overview): each section once, the current one lit with `panel-lit`.
3. **Context strip:** where you are ("Kharanos · Settlement · Snow") and at most one action.
4. **Panels:** a gold section name, a count on the right ("0 / 16"), a fold, then rows or controls, then **one help line** at the bottom in `muted`. No help text inside rows.
5. **Footer:** one hint line ("Click: waypoint · Right-click: more") and at most two buttons. The primary one in `accent`.

## Components

- **Window:** the frame and the skeleton above.
- **Tabs are icons (Paula, Jan 2).** Characters are their portraits, professions their icons, settings sections a symbol each. The open one is lit and glows; its name shows beside the row or on hover. This is how the game itself navigates.
- **Character portraits:** what the addon already draws (your live face on your tab, the race and gender portrait for alts, the class icon when race is unknown, a plain silhouette otherwise, and new race art turned on by itself when a patch adds it). A count badge and a class-color stripe.
- **Character banner:** the picked character's portrait, name, level, race and class (class color), spec, faction crest, two or three good-to-know chips (profession ranks, hearth, rested), over their home zone's scene (Dun Morogh for dwarves and gnomes). Because players love the character they've invested in.
- **Category medallion:** a group on the card is an icon, not a heading: the gold pin for here now, coins for worth selling, a letter for your alts. The count beside it, the word on hover and for screen readers.
- **Danger skulls (Paula, Jan 2, from Books on map):** on a mob drop, the mob's level against yours. One gold skull: within 2 levels of you. Two gold: 3 or 4 above. Three red: 5 or more above. Err on the side of caution. No skulls when the mob's level isn't known: never a guess.
- **Profession art:** the game's own profession picture, faint, behind the overview's hero. Never over numbers or words.
- **Recipe row:** an icon framed in its skill color, the name, one line of where, then exactly two affordances: the map pin and a done mark. Everything else is in the tooltip.
- **Icon grid:** have/don't-have at a glance. What you have is in full color; what you don't is dimmed gray. One row per character, with a count.
- **Control row:** the label on the left, then minus, a slider, the value and plus, always in one straight column.
- **Segmented choice:** two to four choices side by side, the current one lit ("Light / Normal / Heavy").
- **Section header:** a gold name (in the overview and settings) or a medallion (on the card), a count, a fold.
- **Hero:** a progress ring with skill / cap, the next step in words, a milestone track, and the one primary button.

## Writing

Sentence case. US English. Short plain sentences. No em dashes. Numbers over words ("150 / 150", not "capped at one hundred fifty"). A button says what it does ("Waypoint", "Let's go"). Translations fit: every label is checked in all four languages.

## Tokens in use

- Text: `ink` on `ground`, `panel` and `panel-raised`; `muted` for second lines; `gold` for titles and section names.
- The one primary action: `accent` with `accent-ink`. Nothing else in `accent`.
- Selected: `panel-lit` (and `glow` with Effects on). Never a new hue.
- Skill colors: `skill-orange`, `skill-yellow`, `skill-green`, `skill-gray`: the game's own values, as a frame on the recipe's icon.
- Sizes: rows `row-height`, controls `control-height`, words at least `space-3` from any border.

## In the game

The game draws with its own fonts and textures. Forever uses the game's gold dialog edge and tooltip borders. Modern uses our own rounded panels. The font here stands in for the game's Friz Quadrata. Numbers in the game use its number font.
