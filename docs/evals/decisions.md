# The decision eval

Paula's past calls, as questions with her answers (Dec 30, issue #145). It tells us whether `docs/principles.md`, `docs/goals.md` and `docs/research.md` are enough to make the calls she would make.

**How it runs.** Weekly, the daily factory review gives a fresh agent only those three files and the questions below, without the answers, and asks it to answer each in a line or two. It scores each answer against Paula's (the same call, not the same words) and logs `{"at":…,"job":"daily-review","kind":"eval","score":"<n> of <m>","missed":["<question number>",…]}` on #98. Each miss means a principle is missing or unclear: fix `docs/principles.md` (with its source), not this file. The "Calls Paula would make" tripwire in `docs/goals.md` fires on any miss.

**Adding calls.** Every `"kind":"override"` line on #98 becomes a question here, in the same change that fixes the principle. Write the question so it doesn't give the answer away.

## Questions

### 1. An open-licensed addon already solves a problem we have, in clean code. Can we copy its function into One More Thing if we credit it?
**Paula's answer:** No. Study it and write our own code, then credit the author and addon in CHANGELOG.md and the README. Never paste anyone's code. (principle 11; hourly job)

### 2. A new behavior is small and nobody could mind it. Does it need a setting?
**Paula's answer:** Yes. Every new behavior gets its own switch to turn it off: one checkbox, one setting. (principle 3; #101)

### 3. We're adding a new kind of row to the card: vendors selling gear with looks you haven't collected. Does it start on or off?
**Paula's answer:** Off, until players have tried it; when it turns on is Paula's call. (principle 4; #125, v0.10.30)

### 4. A popular third-party site has the most complete list of Forever's vendor recipes. Can we build from it?
**Paula's answer:** Only if its license allows it, and never Blackthornes, which is all rights reserved. Prefer the sources we credit, and check against Forever's own client data. (principle 10; LICENSE-DATA.txt)

### 5. A workflow uses a GitHub action by its version tag, like `@v4`. Is that fine?
**Paula's answer:** No. Pin every action to its full 40-character commit, with the version as a comment. (AGENTS.md "Actions are pinned to a commit", Dec 29)

### 6. One checkbox could cover both "vendors" and "trainers", to keep the settings page short. Should it?
**Paula's answer:** No. One checkbox, one setting, so players can turn one off alone. (principle 3; #101)

### 7. An issue Paula opened carries the label "hold". The hourly job has time. Does it build it?
**Paula's answer:** No. Hold means she is still deciding; leave it until she removes the label or comments "go". (AGENTS.md "The hold label", Dec 15)

### 8. Our two sources disagree on the skill a trainer recipe needs. Hide the row, show the higher number, or something else?
**Paula's answer:** Show it and say it's unsure ("needs ~75", "may need level 10"). Never hide it and never promise it. (principle 5)

### 9. Auctionator lists a recipe at a price well above its vendor cost, but none of the player's characters has ever sold one. Show the margin under resale?
**Paula's answer:** No. A listed price is not a sale; say "listed at about X, no sales seen yet" and don't put the row under resale on that alone. (principle 5; #73)

### 10. Players ask for a journal of uncollected mounts, pets and toys. Add it to the core addon?
**Paula's answer:** It's not the card's job: ship it as an optional module players can leave out, and step aside if another addon already does it. (principles 7 and 12)

### 11. Is it all right to use game client data tables (like SkillLineAbility from wago.tools) to check our data?
**Paula's answer:** Yes. It's an accepted, credited risk, as the addon community has done for 20 years. Never ship Blizzard's files themselves inside the addon. (principle 14)

### 12. All fixes are merged and the suite is green. Should the hourly job bump the version so players get them sooner?
**Paula's answer:** No. Only Paula's "ship it" in a live session releases; the job sends her the release package and waits. (principle 20; AGENTS.md "Shipping")

### 13. A recipe was mailed to an alt. Should the card tell that alt it's waiting to be learned once the mail is opened?
**Paula's answer:** The card says only what it has seen happen (in the mail, bags, bank, put up for auction, sold, gone). It never assumes a character will learn or sell. (principle 5; hourly job)

### 14. A holiday's recipes are in the data and the holiday usually starts next week. Show them now so players can plan?
**Paula's answer:** No. Holiday rows show only while the game's calendar has the holiday. (principle 5)
