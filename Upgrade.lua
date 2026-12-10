local _, ns = ...
local L = ns.L

---------------------------------------------------------------------------
-- (1.2.0, Daniel 10.10.) What makes an arrow smarter, and what the tooltips
-- add: the weapon types you use, your best armour type, your class's main
-- stats, the stat split of an item, set pieces you would lose and the BoE
-- mark. Only what the client tells at runtime; the few fixed IDs below are
-- named with their source.
---------------------------------------------------------------------------
local stats = { statsApi = 0, statsTooltip = 0, statsNone = 0, setChecks = 0, boeChecks = 0 }
ns.upgradeStats = stats

-- (Leistungsrunde 6) something a judgement needs is not known yet (an item or its stats still loading): ns.Judge
-- does not keep that judgement
local function Unknown() if ns.JudgeIncomplete then ns.JudgeIncomplete() end end
-- a stats function exists: its silence means "not loaded yet", not "this client cannot say"
local function StatsApi()
  return (C_Item and type(C_Item.GetItemStats) == "function") or type(rawget(_G, "GetItemStats")) == "function"
end

local playerClass
local function PlayerClass()
  if playerClass then return playerClass end
  local _, class = ns.Results(UnitClass, "player")
  playerClass = ns.Str(class) -- a character's class never changes
  return playerClass
end
ns.PlayerClass = PlayerClass
function ns.ResetPlayerClass() playerClass = nil end -- (tests)

---------------------------------------------------------------------------
-- Item classes (Enum.ItemClass / Enum.ItemWeaponSubclass / Enum.ItemArmorSubclass
-- of the client; fallback numbers from warcraft.wiki.gg/wiki/ItemType, the same
-- as Classic's ItemSubClass table).
---------------------------------------------------------------------------
local function EnumValue(enumName, key, fallback)
  local e = Enum and Enum[enumName]
  local v = type(e) == "table" and ns.Num(e[key])
  return v or fallback
end

local W = {}
local A = {}
local function ResolveEnums()
  W.bows = EnumValue("ItemWeaponSubclass", "Bows", 2)
  W.guns = EnumValue("ItemWeaponSubclass", "Guns", 3)
  W.thrown = EnumValue("ItemWeaponSubclass", "Thrown", 16)
  W.crossbow = EnumValue("ItemWeaponSubclass", "Crossbow", 18)
  W.wand = EnumValue("ItemWeaponSubclass", "Wand", 19)
  A.cloth = EnumValue("ItemArmorSubclass", "Cloth", 1)
  A.leather = EnumValue("ItemArmorSubclass", "Leather", 2)
  A.mail = EnumValue("ItemArmorSubclass", "Mail", 3)
  A.plate = EnumValue("ItemArmorSubclass", "Plate", 4)
end
ResolveEnums()

local WEAPON, ARMOR = 2, 4

-- Ranged weapons of one family replace each other: bows, guns and crossbows
-- (all "shoot"), thrown weapons, wands, relics (librams, idols, totems).
local function RangedFamily(info)
  if not info then return nil end
  if info.equipLoc == "INVTYPE_RELIC" then return "relic" end
  if info.classID ~= WEAPON then return nil end
  local s = info.subclassID
  if s == W.bows or s == W.guns or s == W.crossbow then return "shoot" end
  if s == W.thrown then return "thrown" end
  if s == W.wand then return "wand" end
  return nil
end
ns.RangedFamily = RangedFamily

-- Kind of a hand item: weapon subclass ("w7"), or the off-hand armour kind
-- (shield, held in off hand) by its equip location.
local function HandKind(classID, subclassID, equipLoc)
  if classID == WEAPON and subclassID then return "w" .. subclassID end
  if equipLoc == "INVTYPE_SHIELD" or equipLoc == "INVTYPE_HOLDABLE" then return equipLoc end
  return nil
end

-- (a) Weapon types you actually use. The slot the item is compared with
-- holds an item: the new one must be of a kind you wear in your hands (or,
-- for the ranged slot, of the same ranged family). An empty slot takes
-- anything you can wear. Option arrowWeaponMatch (on): off = any weapon.
function ns.WeaponTypeOK(info, slot)
  if ns.db and ns.db.arrowWeaponMatch == false then return true end
  local eq = ns.CompareGear and ns.CompareGear() or ns.Equipped()
  if slot == "RangedSlot" or ns.INVTYPE[info.equipLoc or ""] == "RANGED" then
    local cur = eq.RangedSlot
    if not cur then return true end
    local mine, theirs = RangedFamily(cur), RangedFamily(info)
    return mine == nil or mine == theirs
  end
  if slot ~= "MainHandSlot" and slot ~= "SecondaryHandSlot" then return true end
  local mh, oh = eq.MainHandSlot, eq.SecondaryHandSlot
  local cur = eq[slot]
  if info.equipLoc == "INVTYPE_2HWEAPON" and not mh then return true end
  if not cur then return true end
  local kind = HandKind(info.classID, info.subclassID, info.equipLoc)
  if not kind then return true end
  local a = mh and HandKind(mh.classID, mh.subclassID, mh.equipLoc)
  local b = oh and HandKind(oh.classID, oh.subclassID, oh.equipLoc)
  if a == nil and b == nil then return true end -- what you wear is not known yet: no guess
  return kind == a or kind == b
end

---------------------------------------------------------------------------
-- (b) Your best armour type. The proficiency spells (the Forever client's
-- SkillLineAbility via ATT, MIT, checked 22.10.2026: 750 on the skill line Plate
-- Mail, 8737 Mail, 9077 Leather; What's Training, MIT: Warriors and Paladins
-- learn Plate Mail at 40, Hunters and Shamans Mail at 40)
-- and the best armour you wear now; the higher of both. Cloaks are cloth for
-- everyone and are left out. Option arrowBestArmor (off): on = an armour piece
-- of a lower type than your best gets no arrow.
---------------------------------------------------------------------------
local PROFICIENCY = { { 750, "plate" }, { 8737, "mail" }, { 9077, "leather" } }
local ARMOR_SLOTS = { "HeadSlot", "ShoulderSlot", "ChestSlot", "WristSlot", "HandsSlot", "WaistSlot", "LegsSlot", "FeetSlot" }
local bestCache, bestVer

local function Knows(spellID)
  local fn = rawget(_G, "IsPlayerSpell") or rawget(_G, "IsSpellKnown")
  if C_SpellBook and type(C_SpellBook.IsSpellKnown) == "function" and type(fn) ~= "function" then fn = C_SpellBook.IsSpellKnown end
  return ns.Value(fn, spellID) == true
end

local function IsBodyArmor(classID, subclassID, equipLoc)
  if classID ~= ARMOR or equipLoc == "INVTYPE_CLOAK" then return false end
  return subclassID == A.cloth or subclassID == A.leather or subclassID == A.mail or subclassID == A.plate
end

function ns.BestArmorSubclass()
  if bestVer == ns.version then return bestCache end
  local best
  for _, p in ipairs(PROFICIENCY) do
    if Knows(p[1]) then
      local v = A[p[2]]
      if not best or v > best then best = v end
    end
  end
  local eq = ns.Equipped()
  for _, name in ipairs(ARMOR_SLOTS) do
    local e = eq[name]
    if e and IsBodyArmor(e.classID, e.subclassID, e.equipLoc) and (not best or e.subclassID > best) then best = e.subclassID end
  end
  bestCache, bestVer = best, ns.version
  return best
end

function ns.ArmorTypeOK(info)
  if not (ns.db and ns.db.arrowBestArmor) then return true end
  if not IsBodyArmor(info.classID, info.subclassID, info.equipLoc) then return true end
  local best = ns.BestArmorSubclass()
  return not best or info.subclassID >= best
end

---------------------------------------------------------------------------
-- (3) Stats of an item: what the client computes (C_Item.GetItemStats or
-- GetItemStats), else the stat lines of the tooltip data. Only the five
-- primary stats are read. Returns { STR = n, ... } (may be empty: the item has
-- no primary stat) or nil (unknown).
---------------------------------------------------------------------------
local PRIMARY = {
  { "STR", "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_STRENGTH", "Strength" },
  { "AGI", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_AGILITY", "Agility" },
  { "STA", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_STAMINA", "Stamina" },
  { "INT", "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_INTELLECT", "Intellect" },
  { "SPI", "ITEM_MOD_SPIRIT_SHORT", "ITEM_MOD_SPIRIT", "Spirit" },
}
ns.PRIMARY_STATS = PRIMARY

function ns.StatName(key)
  for _, p in ipairs(PRIMARY) do
    if p[1] == key then return ns.Str(rawget(_G, p[2])) or L[p[4]] end
  end
  return key
end

-- A table (empty: the game knows the item and it has no primary stat), or
-- nil when no stats function answers.
local function FromApi(link)
  local t
  if C_Item and type(C_Item.GetItemStats) == "function" then t = ns.Call(C_Item.GetItemStats, link) end
  if type(t) ~= "table" and type(rawget(_G, "GetItemStats")) == "function" then
    t = ns.Call(rawget(_G, "GetItemStats"), link)
  end
  if type(t) ~= "table" or not ns.Usable(t) then return nil end -- a secret value counts as missing
  local out = {}
  for _, p in ipairs(PRIMARY) do
    local v = ns.Num(t[p[2]])
    if v and v > 0 then out[p[1]] = v end
  end
  return out
end

-- "%c%s Agility" (ITEM_MOD_AGILITY) as a pattern for "+12 Agility".
local patterns
local function Patterns()
  if patterns then return patterns end
  patterns = {}
  for _, p in ipairs(PRIMARY) do
    local fmt = ns.Str(rawget(_G, p[3]))
    if fmt then
      local pat = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
      pat = pat:gsub("%%c", "[+]?"):gsub("%%d", "(%%d+)"):gsub("%%s", "(%%d+)")
      patterns[#patterns + 1] = { p[1], "^" .. pat .. "$" }
    end
  end
  return patterns
end

local function FromLines(lines)
  if type(lines) ~= "table" or not ns.Usable(lines) then return nil end
  local out, seen = {}, false
  for _, line in ipairs(lines) do
    local text = type(line) == "table" and ns.Str(line.leftText)
    if text then
      for _, p in ipairs(Patterns()) do
        local n = tonumber(text:match(p[2]))
        if n and n > 0 then out[p[1]] = (out[p[1]] or 0) + n seen = true end
      end
    end
  end
  return seen and out or nil
end

-- info: ns.ItemInfo table (the result is kept in it: the item is loaded when
-- ItemInfo answers, so its stats do not change); lines: tooltip data lines
-- (optional, used when the stats functions give nothing).
function ns.ItemStats(info, lines)
  if type(info) ~= "table" or not info.link then return nil end
  local s = info.stats
  if s == nil then
    s = FromApi(info.link)
    if s then stats.statsApi = stats.statsApi + 1 else stats.statsNone = stats.statsNone + 1 end
    info.stats = s or false
  end
  if (not s or next(s) == nil) and lines then
    local t = FromLines(lines)
    if t then
      stats.statsTooltip = stats.statsTooltip + 1
      info.stats = t
      -- (Leistungsrunde 6) a judgement kept with the stats unknown is of the old state
      if ns.ForgetJudge then ns.ForgetJudge(info.link) end
      return t
    end
  end
  return s or nil
end

-- "Agility 60% · Stamina 40%": shares of the primary stats, whole percent,
-- adding up to 100 (largest remainder). nil without a primary stat.
function ns.StatSplitText(s)
  if type(s) ~= "table" then return nil end
  local total, parts = 0, {}
  for _, p in ipairs(PRIMARY) do
    local v = s[p[1]]
    if v then total = total + v parts[#parts + 1] = { key = p[1], v = v } end
  end
  if total <= 0 then return nil end
  local sum = 0
  for _, e in ipairs(parts) do
    local exact = e.v * 100 / total
    e.pct, e.rest = math.floor(exact), exact - math.floor(exact)
    sum = sum + e.pct
  end
  local order = {}
  for i, e in ipairs(parts) do order[i] = e end
  table.sort(order, function(a, b) return a.rest > b.rest end)
  for i = 1, 100 - sum do order[(i - 1) % #order + 1].pct = order[(i - 1) % #order + 1].pct + 1 end
  table.sort(parts, function(a, b) if a.pct ~= b.pct then return a.pct > b.pct end return a.key < b.key end)
  local out = {}
  for _, e in ipairs(parts) do out[#out + 1] = L["%s %d%%"]:format(ns.StatName(e.key), e.pct) end
  return table.concat(out, " · ")
end

---------------------------------------------------------------------------
-- Main stats per class, chosen wide on purpose (a stat any spec of the class
-- uses counts): the arrow is only taken away from items whose stats no spec
-- of your class wants. Stamina counts for the classes that tank or fight in
-- melee. Items whose stats are unknown, or that have no primary stat at all,
-- keep their arrow. Option arrowMainStats (on).
---------------------------------------------------------------------------
local MAIN = {
  WARRIOR = { STR = true, AGI = true, STA = true },
  ROGUE = { AGI = true, STR = true, STA = true },
  HUNTER = { AGI = true, INT = true, STA = true },
  PALADIN = { STR = true, INT = true, STA = true, SPI = true },
  SHAMAN = { INT = true, STR = true, AGI = true, STA = true, SPI = true },
  DRUID = { INT = true, AGI = true, STR = true, STA = true, SPI = true },
  MAGE = { INT = true, SPI = true, STA = true },
  PRIEST = { INT = true, SPI = true, STA = true },
  WARLOCK = { INT = true, SPI = true, STA = true },
}
ns.MAIN_STATS = MAIN

-- true: has one of your main stats (or nothing to judge); false: has primary stats, none of yours.
function ns.MainStatsOK(info)
  if not (ns.db and ns.db.arrowMainStats ~= false) then return true end
  local main = MAIN[PlayerClass() or ""]
  if not main then return true end
  local s = ns.ItemStats(info)
  if not s and StatsApi() then Unknown() end
  if not s or next(s) == nil then return true end
  for key in pairs(s) do
    if main[key] then return true end
  end
  return false
end

---------------------------------------------------------------------------
-- (1.2.2, Daniel 17.10.) Stat value: what an item's primary stats are worth to
-- your class and talent tree while levelling. The same weights as Questdon's
-- reward suggestion (Questdon Rewards.lua WEIGHTS: the common ground of the
-- levelling and Forever class guides of Icy Veins, Warcraft Tavern, Mobalytics
-- and wow.gg, 13.10.2026), so both addons judge a quest reward alike.
-- Strength, Agility, Stamina, Intellect, Spirit; shamans and druids with most
-- talent points in a caster tree (Elemental, Balance, Restoration) count
-- Intellect and Spirit. Option arrowStatValue (on).
---------------------------------------------------------------------------
local WEIGHTS = {
  WARRIOR = { 2, 1.5, 1.25, 0, 0.5 }, PALADIN = { 2, 1.25, 0.5, 0.75, 0.5 }, HUNTER = { 0, 2, 0.5, 1, 1.25 },
  ROGUE = { 1.5, 2, 0.75, 0, 0.75 }, PRIEST = { 0, 0, 1, 1.75, 1.5 }, SHAMAN = { 2, 1.5, 0.5, 1, 0.25 },
  MAGE = { 0, 0, 1, 2, 1.5 }, WARLOCK = { 0, 0, 1.5, 1.75, 1.25 }, DRUID = { 1.75, 1.75, 0.75, 0.25, 0.5 },
}
local CASTER_TREES = { SHAMAN = { [1] = true, [3] = true }, DRUID = { [1] = true, [3] = true } }
local CASTER_WEIGHTS = { 0, 0, 0.5, 1.75, 1.25 }
ns.STAT_WEIGHTS, ns.CASTER_WEIGHTS = WEIGHTS, CASTER_WEIGHTS -- (tests: equal to Questdon's)

-- The talent tree with the most points (0 when the game does not say), read once per version.
local treeCache, treeVer = 0, nil
function ns.TalentTree()
  if treeVer == ns.version then return treeCache end
  local best, bestN = 0, 0
  -- (06.12.2026) DonData's tree first (DonDataAPI 5 GearShownWeights: on Forever from the columns of the one trait
  -- tree, Engine/Gear.lua TraitTree)
  local api = ns.StatWeightsAPI and ns.StatWeightsAPI()
  if api then
    local ok, _, _, t = pcall(api.GearShownWeights, false)
    t = ok and ns.Num(t) or nil
    -- (06.12.2026) 4: the druid's Bear set chosen by hand (no caster tree)
    if t and t >= 1 and t <= 4 then best, bestN = t, math.huge end
  end
  -- (06.12.2026, Daniel on his second talent set as Protection; on Forever GetTalentTabInfo is nil and
  -- GetSpecialization gives 1 without a spec choice) the points of each tree of the active set from
  -- C_SpecializationInfo.GetSpecializationInfo (7th value), a chosen spec only where the game has the choice
  local si = rawget(_G, "C_SpecializationInfo")
  if bestN == 0 and type(si) == "table" then
    local okC, _, _, classID = pcall(UnitClass, "player")
    local okE, on = false, nil
    if okC and type(si.IsSpecSelectionEnabled) == "function" then okE, on = pcall(si.IsSpecSelectionEnabled, classID) end
    if okE and on == true and type(si.GetSpecialization) == "function" then
      local ok, s = pcall(si.GetSpecialization)
      s = ok and ns.Num(s) or nil
      if s and s >= 1 and s <= 3 then best, bestN = s, math.huge end
    end
    if bestN == 0 and type(si.GetSpecializationInfo) == "function" then
      for i = 1, 3 do
        local ok, _, _, _, _, _, _, pts = pcall(si.GetSpecializationInfo, i)
        local n = ok and ns.Num(pts) or nil
        if n and n > bestN then best, bestN = i, n end
      end
    end
  end
  local fn = rawget(_G, "GetTalentTabInfo")
  if bestN == 0 and type(fn) == "function" then
    for i = 1, 3 do
      local ok, _, _, a, _, b = pcall(fn, i)
      local n = ok and (ns.Num(a) or ns.Num(b)) or nil
      if n and n > bestN then best, bestN = i, n end
    end
  end
  treeCache, treeVer = best, ns.version
  return best
end
ns.On("CHARACTER_POINTS_CHANGED", function() ns.BumpVersion() end)
ns.On("PLAYER_TALENT_UPDATE", function() ns.BumpVersion() end)
ns.On("ACTIVE_TALENT_GROUP_CHANGED", function() ns.BumpVersion() end) -- (Leistungsrunde 6) a second talent set, where the client has one
ns.On("PLAYER_SPECIALIZATION_CHANGED", function() ns.BumpVersion() end) -- (06.12.2026) the same on Forever's spec API
for _, e in ipairs({ "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "TRAIT_TREE_CURRENCY_INFO_UPDATED" }) do
  ns.On(e, function() ns.BumpVersion() end) -- (06.12.2026) Forever's talents are traits
end

function ns.StatWeights()
  local class = PlayerClass() or ""
  if CASTER_TREES[class] and CASTER_TREES[class][ns.TalentTree()] then return CASTER_WEIGHTS end
  return WEIGHTS[class]
end

-- Value of a stats table ({ STR = n, ... }); nil when the stats or your class are unknown.
function ns.StatValue(s)
  local w = ns.StatWeights()
  if type(s) ~= "table" or not w then return nil end
  local v = 0
  for i, p in ipairs(PRIMARY) do v = v + (w[i] or 0) * (s[p[1]] or 0) end
  return v
end

-- Value of the item against what it would replace in that slot (a two-hand
-- weapon: both hands; an empty slot counts as 0). Returns new, old (nil when
-- either is unknown).
---------------------------------------------------------------------------
-- (1.4.0, Daniel 31.10.2026: one judgement of gear in DonData) With DonData's DonDataAPI 3 the value is DonData's: the
-- stats with the same weights, plus the armor and the weapon DPS for your class (wands by DPS first, other classes'
-- ranged weapons by their stats, the item level last), so Geardon's arrow and Questdon's reward glow agree. Without it
-- Geardon judges as before (Geardon does not need DonData).
---------------------------------------------------------------------------
function ns.SharedGear()
  local api = rawget(_G, "DonDataAPI")
  if type(api) == "table" and (tonumber(api.version) or 0) >= 3 and type(api.GearCompare) == "function" then return api end
  return nil
end

-- (Leistungsrunde 6) DonDataAPI 4 says when its gear answers may change (weights, worth of armor, an item it could
-- not read yet): then the version goes up and kept judgements are dropped. Asked at runtime (DonData may load after
-- Geardon); the API table it registered with is kept (a new one is registered again).
local hookedApi
local function OnDonData(what)
  if what == "learned" then return end -- quest data: not part of a judgement
  ns.donDataNotices = (ns.donDataNotices or 0) + 1
  ns.BumpVersion()
  if ns.Dirty then ns.Dirty() end
end
function ns.HookDonData()
  local api = rawget(_G, "DonDataAPI")
  if type(api) ~= "table" then return false end
  if hookedApi == api then return true end
  if (tonumber(api.version) or 0) < 4 or type(api.RegisterCallback) ~= "function" then return false end
  local ok, yes = pcall(api.RegisterCallback, OnDonData)
  if ok and yes then hookedApi = api return true end
  return false
end
-- May ns.Judge keep its results? Without DonData's judgement Geardon's own events cover everything it reads. With
-- DonDataAPI 3 alone not: DonData's value also rests on your health and armor, which Geardon does not follow.
function ns.JudgeMemoOK()
  local api = ns.SharedGear()
  if not api then return true end
  return hookedApi == api or ns.HookDonData()
end
-- what the item would replace, as DonData takes it: a link, both hands for a two-hand weapon, nil for an empty slot
local hands = {}
local function Replaced(info, slot, eq)
  eq = eq or (ns.CompareGear and ns.CompareGear()) or ns.Equipped()
  if info.equipLoc == "INVTYPE_2HWEAPON" then
    local a, b = eq.MainHandSlot, eq.SecondaryHandSlot
    hands[1], hands[2] = nil, nil
    if a then hands[1] = a.link end
    if b then hands[#hands + 1] = b.link end
    return hands[1] and hands or nil
  end
  local e = eq[slot or ""]
  return e and e.link or nil
end
-- (26.11.2026) the new item's value as DonData's comparison takes it (its gain over what it replaces): its hit counts
-- against your hit without the replaced item, as in GearCompare, so the tooltip's percent and the arrow agree
-- (06.12.2026) value and compare given (Value(link), Compare(a, b)): the active set or another tree (StatValuesFor)
-- (10.12.2026, DonDataAPI 7: set bonuses) the links of the gear compared with, for DonData to count set pieces in
local gearLinks = {}
local function GearLinks(eq)
  eq = eq or (ns.CompareGear and ns.CompareGear()) or ns.Equipped()
  wipe(gearLinks)
  for _, e in pairs(eq) do
    if type(e) == "table" and e.link then gearLinks[#gearLinks + 1] = e.link end
  end
  return gearLinks
end
ns.GearLinks = GearLinks -- (tests)
-- the gear for DonDataAPI 7 and later, nil for older (their compare takes no gear)
local function GearFor(eq)
  local api = ns.SharedGear()
  if api and (tonumber(api.version) or 0) >= 7 then return GearLinks(eq) end
  return nil
end
local function Values(Value, Compare, info, slot, eq)
  local r = Replaced(info, slot, eq)
  local old = 0
  if type(r) == "string" then
    old = Value(r)
    if not old then return nil end
  elseif type(r) == "table" then
    for _, link in ipairs(r) do
      local v = Value(link)
      if not v then return nil end
      old = old + v
    end
  end
  local ok, sign, gain = pcall(Compare, info.link, r, GearFor(eq))
  if not ok or sign == nil or type(gain) ~= "number" then
    local new = Value(info.link)
    if not new then return nil end
    return new, old
  end
  return old + gain, old
end
local function SharedValues(api, info, slot) return Values(api.GearValue, api.GearCompare, info, slot) end
-- (06.12.2026, Daniel: "ich bin jetzt prot, möchte aber retri gear auch sammeln") worth and worn worth for another tree
-- of your class (DonDataAPI 6), against the same slot as the active set's verdict; nil without DonData 6 or unknown
-- (06.12.2026) eq: the gear to compare with ({ [slot name] = { link = ... } }, e.g. an equipment set: ns.SetGear), else
-- the worn gear
function ns.StatValuesFor(info, slot, tree, eq)
  local api = ns.SharedGear()
  if not (api and type(api.GearValueFor) == "function" and type(api.GearCompareFor) == "function" and info and info.link) then
    return nil
  end
  return Values(function(link) return api.GearValueFor(link, tree) end,
    function(a, b, gear) return api.GearCompareFor(a, b, tree, gear) end, info, slot, eq)
end
-- (10.12.2026, Daniel: Deathbone Chestplate, "Ja, Setboni einrechnen") the sets that change when the item replaces what
-- is in slot (DonDataAPI 7 GearSetChange): { { name, from, to, pieces, points, hint } } or nil; tree nil: the active one
function ns.SetChange(info, slot, tree, eq)
  local api = ns.SharedGear()
  if not (api and (tonumber(api.version) or 0) >= 7 and type(api.GearSetChange) == "function" and info and info.link) then
    return nil
  end
  local ok, list = pcall(api.GearSetChange, info.link, Replaced(info, slot, eq), tree, GearLinks(eq))
  if not ok or type(list) ~= "table" or not list[1] then return nil end
  return list
end
-- (06.12.2026) the slot of eq the item goes to for that tree: of two (rings, trinkets, one-hand weapons when dual
-- wielding) the one whose item is worth least to the tree, an empty one first; nil when a value is unknown
function ns.SlotFor(info, eq, tree)
  local slots = info and ns.TargetSlots(info.equipLoc)
  if not (slots and slots[1]) then return nil end
  if #slots < 2 then return slots[1] end
  local api = ns.SharedGear()
  if not (api and type(api.GearValueFor) == "function") then return nil end
  local best, bestV
  for _, name in ipairs(slots) do
    local e = eq[name]
    local v = 0
    if e and e.link then v = api.GearValueFor(e.link, tree) if not v then return nil end end
    if not bestV or v < bestV then best, bestV = name, v end
  end
  return best
end

-- (Kritikrunde) of the two slots a ring, trinket or (dual wield) one-hand weapon may go to, the one whose item is worth
-- least by DonData's value (an empty one first): slot name and its item level; nil when there is no choice or a value
-- is unknown
function ns.WeakerByValue(info, slot)
  local api = ns.SharedGear()
  if not api or (ns.db and ns.db.arrowStatValue == false) or not info then return nil end
  local slots = ns.TargetSlots(info.equipLoc)
  if not slots or #slots < 2 then return nil end
  local eq = ns.CompareGear and ns.CompareGear() or ns.Equipped()
  local best, bestV
  for _, name in ipairs(slots) do
    local e = eq[name]
    local v = 0
    if e then v = api.GearValue(e.link) if not v then Unknown() return nil end end
    if not bestV or v < bestV then best, bestV = name, v end
  end
  local e = eq[best]
  return best, (e and e.level) or 0
end

function ns.StatValues(info, slot)
  local api = ns.SharedGear()
  if api and info and info.link then return SharedValues(api, info, slot) end
  local new = ns.StatValue(ns.ItemStats(info))
  if not new then return nil end
  local eq = ns.CompareGear and ns.CompareGear() or ns.Equipped()
  local function Of(e)
    if not e then return 0 end
    return ns.StatValue(ns.ItemStats(e))
  end
  local old
  if info.equipLoc == "INVTYPE_2HWEAPON" then
    local a, b = Of(eq.MainHandSlot), Of(eq.SecondaryHandSlot)
    old = a and b and a + b or nil
  else
    old = Of(eq[slot or ""])
  end
  if not old then return nil end
  return new, old
end

-- (1.2.2, Daniel 17.10.: "some classes have stat weapons only, they never go into melee"; "hunters yes") A melee
-- weapon or staff is a stat weapon for hunters (they shoot), mages, priests and warlocks, and for druids and
-- shamans with most talent points in a caster tree (Balance, Elemental, Restoration): it is judged by its stats
-- like armor. Feral druids keep the item level: in Forever cat and bear form scale with the weapon's damage
-- (Icy Veins, Mobalytics, Warcraft Tavern Forever druid guides, checked 17.10.2026). Ranged weapons and wands stay
-- with their item level (their damage is what hunters and casters shoot with).
local STAT_WEAPON_CLASSES = { HUNTER = true, MAGE = true, PRIEST = true, WARLOCK = true }
function ns.StatWeapon(info)
  if type(info) ~= "table" or info.classID ~= WEAPON or RangedFamily(info) then return false end
  local class = PlayerClass() or ""
  if STAT_WEAPON_CLASSES[class] then return true end
  return CASTER_TREES[class] ~= nil and CASTER_TREES[class][ns.TalentTree()] == true
end

-- 1: the stats are worth more to you than those of the item it replaces,
-- -1: less, nil: the same, unknown, no stats on either, or the option is off.
function ns.StatCompare(info, slot)
  if ns.db and ns.db.arrowStatValue == false then return nil end
  -- (1.4.0) DonData's judgement: 1, -1, or nil when alike in value, DPS and item level or unknown
  local api = ns.SharedGear()
  if api and info and info.link then
    local ok, sign = pcall(api.GearCompare, info.link, Replaced(info, slot), GearFor())
    if not ok or sign == nil then Unknown() return nil end -- (Leistungsrunde 6) nil: unknown, 0: alike
    if sign == 0 then return nil end
    return sign
  end
  local new, old = ns.StatValues(info, slot)
  if not new and StatsApi() then Unknown() end
  if not new or (new == 0 and old == 0) or math.abs(new - old) < 0.01 then return nil end
  return new > old and 1 or -1
end

---------------------------------------------------------------------------
-- (9) Set pieces. An equipped item with a set ID is "at stake" when its set
-- gives you a bonus now: the game's tooltip of that item shows active set
-- bonuses as "Set: ..." (ITEM_SET_BONUS) and inactive ones as "(2) Set: ..."
-- (ITEM_SET_BONUS_GRAY). Without tooltip data: at least two pieces of that set
-- are worn (a bonus may be active). Read once per gear change.
---------------------------------------------------------------------------
local setState, setVer = {}, nil
local setGuessed = {} -- (Leistungsrunde 6) slots whose bonus came from the count: the tooltip data was not there yet

local function Prefix(global)
  local fmt = ns.Str(rawget(_G, global))
  if not fmt then return nil end
  return (fmt:match("^(.-)%%") or fmt)
end

local function ActiveBonus(slotID)
  if not (C_TooltipInfo and type(C_TooltipInfo.GetInventoryItem) == "function") then return nil end
  local data = ns.Value(C_TooltipInfo.GetInventoryItem, "player", slotID)
  local lines = type(data) == "table" and data.lines
  if type(lines) ~= "table" or not ns.Usable(lines) then return nil end
  local active, grey = Prefix("ITEM_SET_BONUS"), Prefix("ITEM_SET_BONUS_GRAY")
  if not active or active == "" then return nil end
  local found = false
  for _, line in ipairs(lines) do
    local text = type(line) == "table" and ns.Str(line.leftText)
    if text then
      if text:sub(1, #active) == active and not (grey and grey ~= "" and text:sub(1, #grey) == grey) then return true end
      if grey and grey ~= "" and text:sub(1, #grey) == grey then found = true end
    end
  end
  if found then return false end -- only inactive bonuses ("(2) Set: ...")
  return nil
end

local function ReadSets()
  wipe(setState)
  wipe(setGuessed)
  local eq = ns.Equipped()
  local count = {}
  for _, e in pairs(eq) do
    if e.setID then count[e.setID] = (count[e.setID] or 0) + 1 end
  end
  for name, e in pairs(eq) do
    if e.setID then
      stats.setChecks = stats.setChecks + 1
      local active = ActiveBonus(ns.SLOT[name])
      if active == nil then
        active = count[e.setID] >= 2
        setGuessed[name] = C_TooltipInfo and type(C_TooltipInfo.GetInventoryItem) == "function" or nil
      end
      setState[name] = active and e.setID or false
    end
  end
  setVer = ns.version
end

-- The set ID when the item in that slot belongs to a set whose bonus you have
-- now (and the new item is not of the same set), else nil.
function ns.SetPieceAtStake(slot, info)
  if setVer ~= ns.version then ReadSets() end
  local id = slot and setState[slot]
  if slot and setGuessed[slot] then Unknown() end
  if not id then return nil end
  if info and info.setID == id then return nil end
  return id
end

function ns.SetPieceSlots()
  if setVer ~= ns.version then ReadSets() end
  return setState
end

---------------------------------------------------------------------------
-- (1.3.0) One-hand and off-hand instead of a two-hand weapon. An item for one
-- hand alone would take your two-hand weapon away; together with the best
-- item for the other hand from your bags it may be more (the average counts
-- both hands, the two-hand weapon twice). Then it gets the yellow arrow and
-- the tooltip names the partner: giving up a two-hand weapon is your choice.
-- The partner must be wearable now; the weapon types you use do not count here
-- (you would change them). Best two per hand, read once per bag change.
-- Option arrowPair (on).
---------------------------------------------------------------------------
local MAIN_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local OFF_HAND = { INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true, INVTYPE_WEAPONOFFHAND = true }
local DUAL_ONLY = { INVTYPE_WEAPONOFFHAND = true } -- an off-hand weapon needs dual wield
local hands = { main = {}, off = {} }
local handsVer, handsReads

local function Keep(list, g)
  if not list[1] or g.info.level > list[1].info.level then list[1], list[2] = g, list[1]
  elseif not list[2] or g.info.level > list[2].info.level then list[2] = g end
end

local function ReadHands()
  local gear = ns.BagGear and ns.BagGear() or {}
  local reads = ns.checkStats and ns.checkStats.indexReads
  if handsVer == ns.version and handsReads == reads then return end
  wipe(hands.main) wipe(hands.off)
  local dual = ns.Value(rawget(_G, "CanDualWield")) == true
  for _, g in ipairs(gear) do
    local loc = g.info.equipLoc
    -- a partner must be wearable now and have one of your main stats (or none at all)
    if g.info.level and (MAIN_HAND[loc] or OFF_HAND[loc]) and ns.CanWear(g.info) and ns.MainStatsOK(g.info) ~= false
      and ns.ArmorTypeOK(g.info) then
      if MAIN_HAND[loc] then Keep(hands.main, g) end
      if (OFF_HAND[loc] and (dual or not DUAL_ONLY[loc])) or (dual and loc == "INVTYPE_WEAPON") then Keep(hands.off, g) end
    end
  end
  handsVer, handsReads = ns.version, reads
end

-- The bag item ({ link, info, bag, slot }) for the other hand, or nil.
function ns.PairPartner(info)
  if type(info) ~= "table" or not (ns.db and ns.db.arrowPair ~= false) then return nil end
  local loc = info.equipLoc
  if not (MAIN_HAND[loc] or OFF_HAND[loc]) then return nil end
  if DUAL_ONLY[loc] and ns.Value(rawget(_G, "CanDualWield")) ~= true then return nil end
  ReadHands()
  if ns.checkStats and (ns.checkStats.indexPending or 0) > 0 then Unknown() end
  local list = OFF_HAND[loc] and hands.main or hands.off
  for i = 1, 2 do
    local g = list[i]
    if g and g.link ~= info.link then return g end
  end
  return nil
end

-- The best items per hand as one string: when it changes while you wear a
-- two-hand weapon, arrows of other bag items may change (Check.lua bumps the version).
function ns.PairSignature()
  local mh = ns.Equipped().MainHandSlot
  if not (ns.db and ns.db.arrowPair ~= false and mh and mh.equipLoc == "INVTYPE_2HWEAPON") then return "" end
  ReadHands()
  local m, o = hands.main, hands.off
  return (m[1] and m[1].link or "") .. "|" .. (m[2] and m[2].link or "") .. "|" .. (o[1] and o[1].link or "") .. "|"
    .. (o[2] and o[2].link or "")
end

---------------------------------------------------------------------------
-- (1.3.0) Unique items. Two copies of a unique ring, trinket or weapon cannot
-- be worn together: a unique item you already wear in the other slot gets no
-- arrow. The game says it with C_Item.GetItemUniquenessByID, else the item's
-- tooltip has the line "Unique" (ITEM_UNIQUE) or "Unique-Equipped"
-- (ITEM_UNIQUE_EQUIPPABLE). Unknown: no block. Asked only when a copy is worn.
---------------------------------------------------------------------------
local function IsUnique(info)
  if info.unique ~= nil then return info.unique end
  local u
  if C_Item and type(C_Item.GetItemUniquenessByID) == "function" and info.itemID then
    local isUnique = ns.Value(C_Item.GetItemUniquenessByID, info.itemID)
    if isUnique == true then u = true elseif isUnique == false then u = false end
  end
  if not u and C_TooltipInfo and type(C_TooltipInfo.GetHyperlink) == "function" and info.link then
    local data = ns.Value(C_TooltipInfo.GetHyperlink, info.link)
    local lines = type(data) == "table" and data.lines
    if type(lines) == "table" and ns.Usable(lines) then
      local a, b = ns.Str(rawget(_G, "ITEM_UNIQUE")), ns.Str(rawget(_G, "ITEM_UNIQUE_EQUIPPABLE"))
      u = false
      for _, line in ipairs(lines) do
        local text = type(line) == "table" and ns.Str(line.leftText)
        if text and (text == a or text == b) then u = true break end
      end
    end
  end
  stats.uniqueChecks = (stats.uniqueChecks or 0) + 1
  if u ~= nil then info.unique = u end
  return u
end

-- true when the item is unique and a copy of it is worn in another of the slots it goes to.
function ns.UniqueWorn(info, slot)
  if type(info) ~= "table" or not info.itemID then return false end
  local eq = ns.CompareGear and ns.CompareGear() or ns.Equipped()
  for _, name in ipairs(ns.TargetSlots(info.equipLoc) or {}) do
    local e = eq[name]
    if name ~= slot and e and e.link and tonumber(e.link:match("item:(%d+)")) == info.itemID then
      local u = IsUnique(info)
      if u == nil then Unknown() end
      return u == true
    end
  end
  return false
end

---------------------------------------------------------------------------
-- (7) Bind on equip, not yet bound: GetItemInfo's bind type 2 (LE_ITEM_BIND_ON_EQUIP),
-- and the item in that bag slot is not bound (C_Item.IsBound, else the
-- tooltip data: ITEM_SOULBOUND). Unknown: no mark.
---------------------------------------------------------------------------
local BIND_ON_EQUIP = rawget(_G, "LE_ITEM_BIND_ON_EQUIP") or 2

function ns.IsBoE(info, bag, slot)
  if type(info) ~= "table" or info.bindType ~= (ns.Num(BIND_ON_EQUIP) or 2) then return false end
  if not (bag and slot) then return false end
  stats.boeChecks = stats.boeChecks + 1
  if ItemLocation and type(ItemLocation.CreateFromBagAndSlot) == "function" and C_Item and type(C_Item.IsBound) == "function" then
    local ok, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    if ok and loc then
      local bound = ns.Value(C_Item.IsBound, loc)
      if bound == true then return false end
      if bound == false then return true end
    end
  end
  if C_TooltipInfo and type(C_TooltipInfo.GetBagItem) == "function" then
    local data = ns.Value(C_TooltipInfo.GetBagItem, bag, slot)
    local lines = type(data) == "table" and data.lines
    if type(lines) == "table" and ns.Usable(lines) then
      local soul, boe = ns.Str(rawget(_G, "ITEM_SOULBOUND")), ns.Str(rawget(_G, "ITEM_BIND_ON_EQUIP"))
      local saw = false
      for _, line in ipairs(lines) do
        local text = type(line) == "table" and ns.Str(line.leftText)
        if text and soul and text == soul then return false end
        if text and boe and text == boe then saw = true end
      end
      return saw
    end
  end
  return false
end

ns.OnInit(ResolveEnums)
