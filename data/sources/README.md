# Data sources kept in the repo

The weekly data refresh (`.github/workflows/data-refresh.yml`) rebuilds `Data.lua` from these,
plus Fatedfr's ForeverDB, which it clones fresh from github.com/foreverfraddons/forever-db.

| Folder | What | Licence | How to update |
|---|---|---|---|
| `foreverdb-net/` | `Recipes.lua` and `NPCs.lua` from ForeverDB.net's addon ("ForeverDB" on CurseForge, by ForeverDB.net) | GPL-3.0 with an attribution term (`LICENSE.txt`): credit "Data from ForeverDB.net" with a link | Copy the two files from its newest zip's `ForeverDB/Data` folder |
| `recipefinder/` | `ForeverDB.lua` from RecipeFinder by quaantax (Forever's new trainer recipes) | GPL-3.0 | Copy from its newest release |
| `SkillLineAbility.*.csv` | Forever's skill-up colors, from wago.tools for the client build | Blizzard client data | Export again for a new client build |
| `api/` | Blizzard's generated API documentation for the client build (tests only, issue #41; see its README) | Blizzard client data | Copy again for a new client build |
