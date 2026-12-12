-- OneMoreThingDB as 0.6.x left it: one shared known list (no characters yet), no stars,
-- no watch list, old default ranges, and vendor scans without a copper price.
return {
  soonWindow = 15, lowWindow = 40, autoShow = true,
  known = { ["enchant chest - minor intellect"] = true },
  knownIDs = { [7418] = true },
  knownProf = { Enchanting = true, Tailoring = true },
  ignored = { i20758 = true },
  vendors = {
    npc1318 = { name = "Jessara Cordell", mapID = 1453, x = 0.5283, y = 0.7426, zone = "Stormwind City", seen = 1765000000,
      items = {
        [20752] = { name = "Formula: Minor Mana Oil", recipe = "Minor Mana Oil", prof = "Enchanting", req = 150, cost = "30s" },
        [22307] = { name = "Pattern: Enchanted Mageweave Pouch", recipe = "Enchanted Mageweave Pouch", prof = "Tailoring", req = 190, cost = "60s" },
      } },
  },
  trainers = {
    npcOld = { name = "Lucan Cordell", mapID = 1453, x = 0.53, y = 0.74, zone = "Stormwind City", seen = 1765000000,
      services = { ["Enchant Bracer - Minor Health"] = { recipe = "Enchant Bracer - Minor Health", prof = "Enchanting", req = 1, cost = "1s" } } },
  },
}
