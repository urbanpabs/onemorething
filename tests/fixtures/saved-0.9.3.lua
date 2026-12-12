-- OneMoreThingDB as 0.9.3 left it: characters (one an alt), stars and a watch list,
-- an error kept from before, and vendor scans still without a copper price (added in 0.9.4).
return {
  soonWindow = 10, lowWindow = -1, defaultsRev = 3, autoShow = true, altRecipes = true,
  pins = { i22307 = true }, watchProfs = { Leatherworking = true }, ignored = {},
  errors = {},
  chars = {
    ["Brightwing-Test"] = { name = "Brightwing", class = "HUNTER", faction = "Alliance",
      profs = { Tailoring = { rank = 200 } }, knownProf = { Tailoring = true }, known = {}, knownIDs = {} },
  },
  vendors = {
    npc1318 = { name = "Jessara Cordell", mapID = 1453, x = 0.5283, y = 0.7426, zone = "Stormwind City", seen = 1765500000,
      items = {
        [22307] = { name = "Pattern: Enchanted Mageweave Pouch", recipe = "Enchanted Mageweave Pouch", prof = "Tailoring", req = 190, cost = "60s" },
      } },
  },
  trainers = {},
}
