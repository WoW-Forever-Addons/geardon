local _, ns = ...
local L = ns.L

---------------------------------------------------------------------------
-- (26.11.2026, Daniel: "Die stateweight sollten auch in den optionen einstellbar sein ähnlich wie bei pawn") Your own
-- stat weights, one slider per stat on the options page "Stat weights", for the spec you play (class and talent tree,
-- like Pawn's scales per spec). The weights live in DonData (Engine/Gear.lua, DonDataAPI 5): the sliders start at the
-- spec's numbers from the Forever guides (hit and crit: their worth for you right now), what you change is kept here
-- per class and tree (db.statWeights["<class>:<tree>"]) and handed to DonData after each login and spec change. A slider
-- moved back to the guides' value counts as not changed. Without DonData 5 the page explains that it needs DonData.
-- The sliders show the current spec in db.sw_<stat>; their defaults (ns.defaults.sw_<stat>) follow the spec and your gear.
-- (06.12.2026, Daniel: "bau hier rechts doch einfach zusätzlich ein, welche stat weight wir anbieten ... Wählbar sollte
-- sein, dass man einen zweiten stat weight dazu packen möchte, dann sieht man es im tooltip ... mit einem klick auf holy
-- ändern"; plan docs/GEARDON_SPEZ_PLAN_2026-12-06.md) the right side of the page lists the sets: "Automatic (by talents)",
-- the trees of your class with "Use" and "Tooltip", below them all presets by class and spec (view only). The choice is
-- kept per character (GUID) in db.specChoice = { main = "auto" | 0..3, second = nil | 0..3 } and handed to DonData
-- (DonDataAPI 6 SetGearTree) at login; the second set only adds a line to the item tooltip (Tooltip.lua).
-- (06.12.2026, Daniel: a bear set) druids have a fourth row "Bear" (tree 4, DonData's tank set for bear form): main and
-- second may be 4 for them; the talents never give it, so it is chosen here by hand or shown as the second set.
-- (06.12.2026, Daniel: "dazu finde ich die Regler unpraktisch, um das einzustellen. Besser wäre einfach ein Feld, um das
-- reinzuschreiben in den Optionen") a box per stat instead of the slider (DonCore Options 10, kind "number"): the number is
-- typed with a point or a comma, up to 3 decimals, between 0 and the stat's max; the card on the right names the guides'
-- value ("Default: 2.5") under the explanation. A typed number counts as your own when it differs from the guides' value
-- in the shown decimals (before: half a slider step).
---------------------------------------------------------------------------
local function Fmt(v) return ("%.2f"):format(tonumber(v) or 0) end
local DECIMALS, SAME = 3, 0.0005 -- (06.12.2026) the boxes show 3 decimals; closer to the guides' value counts as theirs

-- key, max, step (min 0); name and tip are option texts (translated in Locales)
ns.STAT_WEIGHT_ITEMS = {
  { header = "Primary stats" },
  { key = "str", max = 5, step = 0.05, name = "Strength", tip = "Points per point of Strength." },
  { key = "agi", max = 5, step = 0.05, name = "Agility", tip = "Points per point of Agility, with the crit it gives you." },
  { key = "sta", max = 5, step = 0.05, name = "Stamina", tip = "Points per point of Stamina. Armor counts as the Stamina it is worth to you." },
  { key = "int", max = 5, step = 0.05, name = "Intellect", tip = "Points per point of Intellect." },
  { key = "spi", max = 5, step = 0.05, name = "Spirit", tip = "Points per point of Spirit." },
  { header = "Attack" },
  { key = "ap", max = 3, step = 0.05, name = "Attack power", tip = "Points per point of attack power." },
  { key = "rap", max = 3, step = 0.05, name = "Ranged attack power", tip = "Points per point of ranged attack power." },
  { key = "dps", max = 60, step = 0.5, name = "Weapon DPS", tip = "Points per 1 damage per second of a weapon you fight with." },
  { key = "hit", max = 120, step = 0.5, name = "Hit (per 1%)", tip = "Points per 1% hit, your hit now included as the character frame shows it. From level 50 up to the cap of 8%. Below level 50 in full up to 6% (mobs up to 2 levels above you), then a third up to 8%. Above it nothing." },
  { key = "crit", max = 120, step = 0.5, name = "Crit (per 1%)", tip = "Points per 1% crit. The start value is what 1% crit adds to your damage now." },
  { key = "wskill", max = 30, step = 0.25, name = "Weapon skill", tip = "Points per point of weapon skill, while you are under the hit cap." },
  { header = "Spells" },
  { key = "shit", max = 120, step = 0.5, name = "Spell hit (per 1%)", tip = "Points per 1% spell hit, your spell hit now included, also talents for one school such as Shadow Focus. From level 50 up to the cap of 17%. Below level 50 in full up to 6%, then a third up to 17%: bosses need it later. Above it nothing." },
  { key = "scrit", max = 120, step = 0.5, name = "Spell crit (per 1%)", tip = "Points per 1% spell crit. The start value is what 1% adds to your damage or healing now." },
  { key = "sd", max = 10, step = 0.05, name = "Spell power", tip = "Points per point of spell damage of all schools." },
  { key = "sd_holy", max = 10, step = 0.05, name = "Holy spell power", tip = "Points per point of holy spell damage." },
  { key = "sd_fire", max = 10, step = 0.05, name = "Fire spell power", tip = "Points per point of fire spell damage." },
  { key = "sd_nature", max = 10, step = 0.05, name = "Nature spell power", tip = "Points per point of nature spell damage." },
  { key = "sd_frost", max = 10, step = 0.05, name = "Frost spell power", tip = "Points per point of frost spell damage." },
  { key = "sd_shadow", max = 10, step = 0.05, name = "Shadow spell power", tip = "Points per point of shadow spell damage." },
  { key = "sd_arcane", max = 10, step = 0.05, name = "Arcane spell power", tip = "Points per point of arcane spell damage." },
  { key = "pen", max = 15, step = 0.05, name = "Spell penetration", tip = "Points per point of spell penetration." },
  { header = "Healing and regeneration" },
  { key = "heal", max = 10, step = 0.05, name = "Healing", tip = "Points per point of healing power." },
  { key = "mp5", max = 10, step = 0.05, name = "Mana per 5 sec.", tip = "Points per point of mana every 5 seconds." },
  { key = "hp5", max = 10, step = 0.05, name = "Health per 5 sec.", tip = "Points per point of health every 5 seconds." },
  { header = "Defense" },
  { key = "def", max = 5, step = 0.05, name = "Defense", tip = "Points per point of defense skill." },
  { key = "dodge", max = 60, step = 0.5, name = "Dodge (per 1%)", tip = "Points per 1% dodge." },
  { key = "parry", max = 60, step = 0.5, name = "Parry (per 1%)", tip = "Points per 1% parry." },
  { key = "block", max = 30, step = 0.5, name = "Block (per 1%)", tip = "Points per 1% block chance." },
  { key = "bv", max = 3, step = 0.05, name = "Block value", tip = "Points per point of block value." },
}

local function API()
  local api = rawget(_G, "DonDataAPI")
  if type(api) == "table" and (tonumber(api.version) or 0) >= 5 and type(api.GearShownWeights) == "function"
    and type(api.SetGearOverrides) == "function" then return api end
  return nil
end
ns.StatWeightsAPI = API

local current -- "<class>:<tree>" shown in the sliders
local shownClass, shownTree

-- the guides' values of the spec into the sliders' defaults; returns them
local function Defaults(api)
  local ok, w, class, tree = pcall(api.GearShownWeights, false)
  if not ok or type(w) ~= "table" then return nil end
  ns.defaults = ns.defaults or {}
  for _, it in ipairs(ns.STAT_WEIGHT_ITEMS) do
    if it.key then ns.defaults["sw_" .. it.key] = tonumber(w[it.key]) or 0 end
  end
  return w, class, tree
end

local function Store()
  ns.db.statWeights = type(ns.db.statWeights) == "table" and ns.db.statWeights or {}
  return ns.db.statWeights
end

-- your numbers of the current spec to DonData; (06.12.2026) with DonData 6 those of every tree of your class (the
-- second set in the tooltip counts with its own numbers)
local function Push(api)
  if not (current and shownClass) then return end
  local own = Store()[current]
  pcall(api.SetGearOverrides, shownClass, shownTree, type(own) == "table" and own or nil)
  if (tonumber(api.version) or 0) < 6 then return end
  local prefix = shownClass .. ":"
  for key, vals in pairs(Store()) do
    if key ~= current and type(vals) == "table" and key:sub(1, #prefix) == prefix then
      pcall(api.SetGearOverrides, shownClass, tonumber(key:sub(#prefix + 1)) or 0, vals)
    end
  end
end

-- (06.12.2026) the choice of this character: { main = "auto" | 0..3, second = nil | 0..3 }
local AUTO = { main = "auto" }
local function CharKey()
  local g = ns.Value(rawget(_G, "UnitGUID"), "player")
  return type(g) == "string" and g ~= "" and g or nil
end
local function Choice(create)
  if not ns.db then return AUTO end
  ns.db.specChoice = type(ns.db.specChoice) == "table" and ns.db.specChoice or {}
  local k = CharKey()
  if not k then return AUTO end
  local c = ns.db.specChoice[k]
  if type(c) ~= "table" then
    if not create then return AUTO end
    c = { main = "auto" }
    ns.db.specChoice[k] = c
  end
  return c
end
ns.SpecChoice = function() return Choice(false) end
local function API6()
  local api = API()
  if api and (tonumber(api.version) or 0) >= 6 and type(api.SetGearTree) == "function" and type(api.GearTrees) == "function" then
    return api
  end
  return nil
end
ns.StatWeightsAPI6 = API6
-- the tree chosen by hand to DonData (only when it differs: DonData then tells every addon)
local function ApplyChoice()
  local api = API6()
  if not api then return end
  local c = Choice(false)
  local want = c.main ~= "auto" and tonumber(c.main) or nil
  local ok, _, _, _, chosen = pcall(api.GearTrees)
  if ok and chosen ~= want then pcall(api.SetGearTree, want) end
end

-- Follow the spec you play: its stored numbers into the sliders, its guides' values as their defaults, both to DonData.
function ns.SyncStatWeights()
  local api = API()
  if not (api and ns.db) then return false end
  ApplyChoice()
  local _, class, tree = Defaults(api)
  if not class then return false end
  local key = class .. ":" .. (tree or 0)
  if key ~= current then
    current, shownClass, shownTree = key, class, tree or 0
    local own = Store()[key]
    for _, it in ipairs(ns.STAT_WEIGHT_ITEMS) do
      if it.key then ns.db["sw_" .. it.key] = type(own) == "table" and tonumber(own[it.key]) or nil end
    end
    Push(api)
    if ns.ClearItemCache then ns.ClearItemCache() end
    if ns.Dirty then ns.Dirty() end
  end
  return true
end

-- A slider moved: what differs from the guides' value is kept for this spec and counts at once.
function ns.StatWeightChanged()
  local api = API()
  if not (api and ns.SyncStatWeights()) then return end
  local own = {}
  for _, it in ipairs(ns.STAT_WEIGHT_ITEMS) do
    if it.key then
      local v, d = tonumber(ns.db["sw_" .. it.key]), tonumber(ns.defaults["sw_" .. it.key]) or 0
      if v and math.abs(v - d) >= SAME then own[it.key] = v else ns.db["sw_" .. it.key] = nil end
    end
  end
  Store()[current] = next(own) and own or nil
  Push(api)
  if ns.BumpVersion then ns.BumpVersion() end
  if ns.ClearItemCache then ns.ClearItemCache() end
  if ns.Dirty then ns.Dirty() end
end

-- All sliders of this spec back to the guides' values.
function ns.ResetStatWeights()
  if not ns.SyncStatWeights() then return end
  Store()[current] = nil
  for _, it in ipairs(ns.STAT_WEIGHT_ITEMS) do if it.key then ns.db["sw_" .. it.key] = nil end end
  local api = API()
  if api then Push(api) end
  if ns.BumpVersion then ns.BumpVersion() end
  if ns.ClearItemCache then ns.ClearItemCache() end
  if ns.Dirty then ns.Dirty() end
end

-- "Fury warrior (your numbers)" style line for the page and the status
local TREE_NAMES = {
  [1] = { "Arms", "Fury", "Protection" }, [2] = { "Holy", "Protection", "Retribution" },
  [3] = { "Beast Mastery", "Marksmanship", "Survival" }, [4] = { "Assassination", "Combat", "Subtlety" },
  [5] = { "Discipline", "Holy", "Shadow" }, [7] = { "Elemental", "Enhancement", "Restoration" },
  [8] = { "Arcane", "Fire", "Frost" }, [9] = { "Affliction", "Demonology", "Destruction" },
  [11] = { "Balance", "Feral", "Restoration", "Bear" }, -- (06.12.2026) 4: Bear, chosen by hand only
}
function ns.StatWeightsSpecText()
  if not (API() and ns.SyncStatWeights()) then return nil end
  local fn = rawget(_G, "GetTalentTabInfo")
  local name
  if shownTree and shownTree > 0 and shownTree <= 3 and type(fn) == "function" then -- (06.12.2026) 4 is no talent tab
    local ok, n = pcall(fn, shownTree)
    if ok and type(n) == "string" and n ~= "" then name = n end
  end
  name = name or (shownTree and shownTree > 0 and TREE_NAMES[shownClass] and L[TREE_NAMES[shownClass][shownTree]])
    or L["No talents yet"]
  local own = Store()[current]
  return own and L["Stat weights: %s (your numbers)"]:format(name) or L["Stat weights: %s (from the guides)"]:format(name)
end

-- (06.12.2026) class tokens of the class IDs with sets, the name of a set
local CLASS_TOKEN = { [1] = "WARRIOR", [2] = "PALADIN", [3] = "HUNTER", [4] = "ROGUE", [5] = "PRIEST", [7] = "SHAMAN",
  [8] = "MAGE", [9] = "WARLOCK", [11] = "DRUID" }
ns.CLASS_TOKEN = CLASS_TOKEN
function ns.SpecName(class, tree)
  tree = tonumber(tree) or 0
  if tree == 0 then return L["Levelling"] end
  local names = TREE_NAMES[tonumber(class) or -1]
  return names and names[tree] and L[names[tree]] or ("#" .. tree)
end
local function ClassName(class)
  local token = CLASS_TOKEN[class]
  local names = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
  local n = token and type(names) == "table" and names[token]
  if type(n) == "string" and n ~= "" then return n end
  return token and (token:sub(1, 1) .. token:sub(2):lower()) or tostring(class)
end
ns.SpecClassName = ClassName

-- the trees DonData uses now: class, tree in use, tree by talents, tree by hand
local function Trees()
  local api = API6()
  if not api then return nil end
  local ok, c, t, auto, chosen = pcall(api.GearTrees)
  if not ok then return nil end
  return c, t, auto, chosen
end
ns.SpecTrees = Trees

local function Changed()
  current = nil
  ns.SyncStatWeights()
  if ns.BumpVersion then ns.BumpVersion() end
  if ns.ClearItemCache then ns.ClearItemCache() end
  if ns.Dirty then ns.Dirty() end
  local O = LibStub and LibStub("DonCore-1.0", true) and LibStub("DonCore-1.0"):Get("Options", 11)
  if O and O.Render then pcall(O.Render) end
end
-- "auto" (by talents) or a tree 0..3 of your class as the active set (druids also 4, Bear)
function ns.SetMainSpec(v)
  if not (API6() and ns.db) then return false end
  local c = Choice(true)
  c.main = (v == "auto" or v == nil) and "auto" or tonumber(v) or "auto"
  ApplyChoice()
  Changed()
  return true
end
-- a tree 0..3 (druids also 4, Bear) as the second set in the tooltip; the same tree again (or nil) takes it away
function ns.SetSecondSpec(tree)
  if not (API6() and ns.db) then return false end
  local c = Choice(true)
  tree = tonumber(tree)
  if tree == nil or tonumber(c.second) == tree then c.second = nil else c.second = tree end
  Changed()
  return true
end
-- the second set's tree, when there is one and it is not the set in use
function ns.SecondSpecTree()
  if not API6() then return nil end
  local s = tonumber(Choice(false).second)
  if not s then return nil end
  local _, t = Trees()
  if s == t then return nil end
  return s
end

---------------------------------------------------------------------------
-- (06.12.2026, Daniel: "ist es möglich für retri die sachen, die ich in dem blizzard Ausrüstungsmanager hinterlegt habe
-- direkt zu vergleichen?"; chosen: a choice per tree) a set of Blizzard's equipment manager per tree: that tree's
-- tooltip line compares with the set's items instead of the worn ones. The set's items come by item ID; the link is the
-- copy you carry (worn or in the bags: random suffix, enchant), else the plain item. Slots the set leaves out (shirt,
-- tabard, ignored slots) keep the worn item.
---------------------------------------------------------------------------
local function SetAPI()
  local E = rawget(_G, "C_EquipmentSet")
  if type(E) == "table" and type(E.GetEquipmentSetIDs) == "function" and type(E.GetItemIDs) == "function" then return E end
  return nil
end
-- { { id, name }, ... } by name
function ns.EquipSets()
  local E, out = SetAPI(), {}
  if not E then return out end
  local ok, ids = pcall(E.GetEquipmentSetIDs)
  for _, id in ipairs(ok and type(ids) == "table" and ids or {}) do
    local name
    if type(E.GetEquipmentSetInfo) == "function" then
      local okN, n = pcall(E.GetEquipmentSetInfo, id)
      if okN and type(n) == "string" and n ~= "" then name = n end
    end
    out[#out + 1] = { id = id, name = name or ("Set " .. tostring(id)) }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end
-- the set chosen for that tree (id, name), when it still exists
function ns.CompareSetOf(tree)
  local c = Choice(false)
  local id = type(c.sets) == "table" and c.sets[tonumber(tree) or -1] or nil
  if id == nil then return nil end
  for _, s in ipairs(ns.EquipSets()) do if s.id == id then return s.id, s.name end end
  return nil
end
-- a set (its id) for that tree, nil or -1 for the worn items (07.12.2026, Daniel's pictures: the game counts its sets
-- from 0, so 0 is a set; it stood for the worn items and the first set could not be chosen)
function ns.SetCompareSet(tree, id)
  tree = tonumber(tree)
  if not (ns.db and tree) then return false end
  local c = Choice(true)
  c.sets = type(c.sets) == "table" and c.sets or {}
  id = tonumber(id)
  if id and id < 0 then id = nil end
  c.sets[tree] = id
  if next(c.sets) == nil then c.sets = nil end
  Changed()
  return true
end
local setGear, setGearKey
local function ItemID(link) return tonumber(tostring(link or ""):match("item:(%d+)")) end
-- { [slot name] = { link = ... } }: the worn gear with the set's items in their slots; nil without the set
function ns.SetGear(id)
  local key = tostring(id) .. ":" .. tostring(ns.version)
  if setGearKey == key then return setGear end
  local E = SetAPI()
  if not E then return nil end
  local ok, items = pcall(E.GetItemIDs, id)
  if not ok or type(items) ~= "table" then return nil end
  -- (07.12.2026) entries like ns.Equipped's (link, level, quality, equipLoc, classID, subclassID, setID), so the
  -- active set's verdict, item level and arrows work with them as with the worn gear
  local out, have = {}, {}
  for name, e in pairs(ns.Equipped()) do
    if e.link then
      out[name] = e
      local i = ItemID(e.link)
      if i and not have[i] then have[i] = e end
    end
  end
  local function Entry(link, info)
    return { link = link, level = info and info.level, quality = info and info.quality, equipLoc = info and info.equipLoc,
      classID = info and info.classID, subclassID = info and info.subclassID, setID = info and info.setID,
      pending = info == nil or (info and info.level == nil) }
  end
  for _, g in ipairs(ns.BagGear and ns.BagGear() or {}) do
    local i = ItemID(g.link)
    if i and not have[i] then have[i] = Entry(g.link, g.info) end
  end
  local get = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
  for name, sid in pairs(ns.SLOT) do
    local itemID = ns.Num(items[sid])
    if itemID and itemID > 0 then
      local e = have[itemID]
      if not e then
        local link
        if type(get) == "function" then
          local okI, _, l = pcall(get, itemID)
          if okI and type(l) == "string" then link = l end
        end
        link = link or ("item:" .. itemID)
        e = Entry(link, ns.ItemInfo(link))
      end
      out[name] = e
    end
  end
  setGear, setGearKey = out, key
  return out
end
-- (07.12.2026, Daniel: "auch für den aktiven vielleicht vergleichen mit"; chosen: everywhere in Geardon) the gear the
-- set in use is judged against: its equipment set when one is chosen for it, else the worn gear. Verdict, percent, item
-- level and the arrows in bags, auction house and roll window use it; read once per version (choosing a set, a set
-- changed, gear changed: the version goes up).
local cgVer, cgGear, cgName
function ns.CompareGear()
  local eq = ns.Equipped() -- first: it may read the gear again and raise the version
  if cgVer == ns.version and cgGear then return cgGear, cgName end
  local gear, name = eq, nil
  if API6() and ns.db then
    local _, t = Trees()
    local id, n = ns.CompareSetOf(t)
    local sg = id and ns.SetGear(id)
    if sg then gear, name = sg, n end
  end
  cgVer, cgGear, cgName = ns.version, gear, name
  return gear, name
end
ns.On("EQUIPMENT_SETS_CHANGED", function()
  if ns.BumpVersion then ns.BumpVersion() end
  if ns.ClearItemCache then ns.ClearItemCache() end
end)

---------------------------------------------------------------------------
-- (06.12.2026) the right side of the page "Stat weights" (DonCore Options 9 previewTall): draws into f, returns its height
---------------------------------------------------------------------------
local PER_POINT = { "str", "agi", "sta", "int", "spi", "ap", "rap", "sd", "sd_holy", "sd_fire", "sd_nature", "sd_frost",
  "sd_shadow", "sd_arcane", "heal", "mp5", "hp5", "def", "bv", "wskill", "pen" }
local ITEM_BY_KEY
local function ItemName(key)
  if not ITEM_BY_KEY then
    ITEM_BY_KEY = {}
    for _, it in ipairs(ns.STAT_WEIGHT_ITEMS) do if it.key then ITEM_BY_KEY[it.key] = it end end
  end
  local it = ITEM_BY_KEY[key]
  return it and L[it.name] or key
end
-- the three weights that count most per point ("Stamina 2 · Defense 2 · Agility 1.25")
local function TopText(e)
  local list = {}
  for _, k in ipairs(PER_POINT) do
    local v = tonumber(e[k])
    if v and v > 0 then list[#list + 1] = { k, v } end
  end
  table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
  local out = {}
  for i = 1, math.min(3, #list) do out[i] = ItemName(list[i][1]) .. " " .. ns.FormatLevel(list[i][2]) end
  return table.concat(out, " · ")
end
-- every weight of a set as tooltip lines; own: the shown weights of your class (hit and crit worth now)
local function WeightLines(e)
  local lines = {}
  for _, it in ipairs(ns.STAT_WEIGHT_ITEMS) do
    if it.key then
      local v = tonumber(e[it.key])
      if v and v ~= 0 then lines[#lines + 1] = { L[it.name], Fmt(v) } end
    end
  end
  if (tonumber(e.hitk) or 0) > 0 or (tonumber(e.critk) or 0) > 0 then
    lines[#lines + 1] = L["Hit and crit: by what 1% adds to your damage."]
  end
  return lines
end
ns.StatWeightLines = WeightLines

-- (06.12.2026, Daniel: "teilweise sehen die optionen da rechts nach dem alten don visual aus") the kit of the look you
-- chose: the game's buttons, fonts and dropdowns with the Blizzard look (ns.LookKit), the Don kit otherwise
local function Kit()
  local k = ns.LookKit and ns.LookKit()
  return k or LibStub("DonCore-1.0"):Get("Kit", 4)
end
-- a button marked as the one in use: the Don kit's kind, the game's button kept lit
local function Kind(b, primary)
  if b.blizz then
    if primary then pcall(b.LockHighlight, b) else pcall(b.UnlockHighlight, b) end
  else
    b:SetKind(primary and "primary" or "secondary")
  end
end
local function Pool(f, kind, make)
  f._pools = f._pools or {}
  local p = f._pools[kind]
  if not p then p = { used = 0 } f._pools[kind] = p end
  p.used = p.used + 1
  local x = p[p.used]
  if not x then x = make() p[p.used] = x end
  x:Show()
  return x
end
local function Row(f, K)
  local r = Pool(f, "row", function()
    local r = CreateFrame("Button", nil, f)
    r:SetHeight(24)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints(r)
    r.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    r.bg:SetVertexColor(1, 1, 1, 0)
    r.name = K.Text(r, "row", K.C.title)
    r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.mark = K.Text(r, "sub", K.C.txGold)
    r.info = K.Text(r, "sub", K.C.muted)
    r.use = K.Button(r, L["Use"], { small = true })
    r.tip = K.Button(r, L["Tooltip"], { small = true })
    -- (06.12.2026) "Compare with:" a set of the equipment manager or the worn items
    r.cmpLabel = K.Text(r, "sub", K.C.muted)
    r.cmp = K.Dropdown(r, { width = 120, items = function() return r._cmpItems or {} end,
      get = function() return r._cmpValue or -1 end, set = function(v) if r._cmpSet then r._cmpSet(v) end end })
    r:SetScript("OnEnter", function(self)
      self.bg:SetVertexColor(1, 1, 1, 0.06)
      if self._lines then K.Tooltip(self, self._title, self._lines, self._hint) end
    end)
    r:SetScript("OnLeave", function(self) self.bg:SetVertexColor(1, 1, 1, 0) K.HideTooltip(self) end)
    return r
  end)
  -- a row from the pool starts plain: both buttons, no texts, no click, the mark in gold, name on one line
  r.use:Show() r.tip:Show()
  r:SetHeight(24)
  r.name:ClearAllPoints() r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
  r.cmp:Hide() r.cmpLabel:Hide()
  r._cmpItems, r._cmpValue, r._cmpSet = nil, nil, nil
  r.mark:SetText("") r.info:SetText("")
  pcall(r.mark.SetTextColor, r.mark, K.C.txGold[1], K.C.txGold[2], K.C.txGold[3])
  r:SetScript("OnClick", nil)
  r._title, r._lines, r._hint = nil, nil, nil
  return r
end
local function Line(f, K, role, color)
  local t = Pool(f, "text:" .. role, function() return K.Text(f, role, color) end)
  return t
end

local function DrawSets(f, w)
  local K = Kit()
  if not K then return 0 end
  -- (06.12.2026) the rows of one look stay apart from the other's: the pools of the look shown, the other's hidden
  local look = K.blizzLook and "blizz" or "don"
  if f._poolLook ~= look then
    for _, p in pairs(f._pools or {}) do for i = 1, #p do p[i]:Hide() end end
    f._byLook = f._byLook or {}
    if f._poolLook then f._byLook[f._poolLook] = f._pools end
    f._pools, f._poolLook = f._byLook[look] or {}, look
  end
  for _, p in pairs(f._pools or {}) do
    for i = 1, #p do p[i]:Hide() end
    p.used = 0
  end
  local y = 4
  local function Put(x, h, indent)
    x:ClearAllPoints()
    x:SetPoint("TOPLEFT", f, "TOPLEFT", indent or 0, -y)
    if x.SetWidth then x:SetWidth(w - (indent or 0)) end
    y = y + h
  end
  local head = Line(f, K, "title", K.C.txGold)
  head:SetText(L["Stat weights"])
  Put(head, 26)
  local api6 = API6()
  local intro = Line(f, K, "sub", K.C.body)
  pcall(intro.SetWordWrap, intro, true)
  intro:SetJustifyH("LEFT")
  if not api6 then
    intro:SetText(L["Sets per spec need a newer DonData (comes with Questdon)."])
    Put(intro, 40)
    return y
  end
  -- (06.12.2026, Daniel's picture: cut after one line) the Kit's texts are one line; this one wraps
  pcall(intro.SetMaxLines, intro, 0)
  intro:SetWidth(w)
  intro:SetText(L["Use: the set for arrows and percent. Tooltip: a second line in the item tooltip, e.g. your other spec."])
  Put(intro, math.max(20, (tonumber(ns.Method(intro, "GetStringHeight")) or 36) + 10))
  local class, tree, auto = Trees()
  local choice = Choice(false)
  local second = tonumber(choice.second)
  -- (06.12.2026, Daniel's picture: names cut to "Beast M...") two lines per row: the name above, below it the mark
  -- ("active", "2nd set") or the tree the talents give; the buttons on the right, the name gets all the room left of them
  local function TwoLines(r, indent, buttons)
    r:SetHeight(36)
    r.name:ClearAllPoints() r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -3)
    r.mark:ClearAllPoints() r.mark:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -20)
    local bw = 4
    for _, b in ipairs(buttons) do bw = bw + (tonumber(ns.Method(b, "GetWidth")) or 48) + 4 end
    local room = w - (indent or 0) - 6 - bw - 6
    K.Fit(r.name, room)
    K.Fit(r.mark, room)
  end
  -- automatic
  local r = Row(f, K)
  local isAuto = choice.main == "auto"
  r.name:SetText(L["Automatic (by talents)"])
  r.mark:SetText(isAuto and (L["active"] .. ": " .. ns.SpecName(class, auto)) or ns.SpecName(class, auto))
  if not isAuto then pcall(r.mark.SetTextColor, r.mark, K.C.muted[1], K.C.muted[2], K.C.muted[3]) end
  r.info:SetText("")
  r.use:ClearAllPoints() r.use:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -4)
  r.use:SetText(L["Use"]) Kind(r.use, isAuto)
  r.use._onClick = function() ns.SetMainSpec("auto") end
  r.tip:Hide()
  TwoLines(r, 0, { r.use })
  Put(r, 38)
  r._title, r._lines, r._hint = L["Automatic (by talents)"], nil, nil
  -- your class
  local yours = Line(f, K, "group", K.C.txGold)
  yours:SetText(L["Your sets (%s)"]:format(ClassName(class)))
  Put(yours, 22)
  -- (06.12.2026) the druid's fourth row: Bear
  local nTrees = TREE_NAMES[tonumber(class) or -1] and #TREE_NAMES[tonumber(class)] or 3
  for t = 1, nTrees do
    r = Row(f, K)
    r.name:SetText(ns.SpecName(class, t))
    local active = t == tree
    local mark = active and L["active"] or (second == t and L["2nd set"] or "")
    r.mark:SetText(mark)
    pcall(r.mark.SetTextColor, r.mark, active and K.C.txGold[1] or K.C.blue[1], active and K.C.txGold[2] or K.C.blue[2],
      active and K.C.txGold[3] or K.C.blue[3])
    -- (06.12.2026, Daniel's picture: the buttons lay on "Compare with") at the top of the row, beside the name
    r.tip:ClearAllPoints() r.tip:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -4)
    r.tip:Show()
    r.tip:SetText(L["Tooltip"]) Kind(r.tip, second == t)
    r.tip._onClick = function() ns.SetSecondSpec(t) end
    r.use:ClearAllPoints() r.use:SetPoint("TOPRIGHT", r.tip, "TOPLEFT", -4, 0)
    r.use:SetText(L["Use"]) Kind(r.use, not isAuto and tonumber(choice.main) == t)
    r.use._onClick = function() ns.SetMainSpec(t) end
    TwoLines(r, 8, { r.use, r.tip })
    -- (06.12.2026) a tree that can be the second set: the gear its tooltip line compares with
    local sets = ns.EquipSets() -- (07.12.2026) the active tree too: its verdict and arrows against the set
    if #sets > 0 then
      r:SetHeight(64)
      r.cmpLabel:SetText(L["Compare with:"])
      r.cmpLabel:ClearAllPoints() r.cmpLabel:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 6, 10)
      r.cmpLabel:Show()
      local items = { { value = -1, text = L["Worn items"] } }
      for _, s in ipairs(sets) do items[#items + 1] = { value = s.id, text = s.name } end
      r._cmpItems, r._cmpValue = items, ns.CompareSetOf(t) or -1
      r._cmpSet = function(v) ns.SetCompareSet(t, v) end
      local lw = (tonumber(ns.Method(r.cmpLabel, "GetStringWidth")) or 70) + 8
      r.cmp:ClearAllPoints() r.cmp:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 6 + lw, 4)
      r.cmp:Layout(math.max(80, w - 8 - 6 - lw - 6))
      r.cmp:Update(r._cmpValue)
      r.cmp:Show()
      Put(r, 66, 8)
    else
      Put(r, 38, 8)
    end
    local ok, sw = pcall(api6.GearShownWeights, true, t)
    r._title = ns.SpecName(class, t)
    r._lines = ok and type(sw) == "table" and WeightLines(sw) or nil
    r._hint = nil
  end
  -- all presets
  local open = ns.db and ns.db.specPresetsOpen == true
  r = Row(f, K)
  Put(r, 26)
  r.name:SetText((open and "- " or "+ ") .. L["All presets by class and spec"])
  r.mark:SetText("") r.info:SetText("")
  r.use:Hide() r.tip:Hide()
  r._lines = nil
  r:SetScript("OnClick", function()
    if ns.db then ns.db.specPresetsOpen = not (ns.db.specPresetsOpen == true) end
    local O = LibStub("DonCore-1.0"):Get("Options", 11)
    if O and O.Preview then pcall(O.Preview) end
  end)
  if open then
    local okL, _, classes = pcall(api6.GearSpecs)
    for _, cid in ipairs(okL and classes or {}) do
      local ch = Line(f, K, "group", K.C.txGold)
      local token = CLASS_TOKEN[cid]
      local col = token and K.ClassColor and K.ClassColor(token)
      ch:SetText(col and col.hex and ("|c" .. col.hex .. ClassName(cid) .. "|r") or ClassName(cid))
      Put(ch, 22, 4)
      local okS, list = pcall(api6.GearSpecs, cid)
      for _, e in ipairs(okS and list or {}) do
        r = Row(f, K)
        Put(r, 24, 12)
        r.name:SetText(ns.SpecName(cid, e.tree))
        r.mark:SetText("")
        r.use:Hide() r.tip:Hide()
        r.info:ClearAllPoints() r.info:SetPoint("RIGHT", r, "RIGHT", -4, 0)
        r.info:SetText(TopText(e))
        K.Fit(r.info, math.floor(w * 0.62))
        K.Fit(r.name, w - 12 - math.floor(w * 0.62) - 16)
        r._title = ClassName(cid) .. ": " .. ns.SpecName(cid, e.tree)
        r._lines = WeightLines(e)
        r._hint = cid == class and nil or L["Only to look at: a set of another class."]
        r:SetScript("OnClick", nil)
      end
    end
  end
  return y + 8
end
ns.DrawStatWeightSets = DrawSets

-- the options page (Options.lua puts it after "Upgrade arrow")
function ns.StatWeightPage()
  local blocked = function()
    if API() then return nil end
    return { reason = L["Needs DonData 1.7 or newer (comes with Questdon)."] }
  end
  -- (06.12.2026, Daniel's picture: in a narrow window the right side and with it the sets are gone; chosen "Auswahlfelder
  -- oben links") the same choices as the right side, in the list: they work at any size of the window
  local function NTrees()
    local c = Trees()
    local names = TREE_NAMES[tonumber(c) or -1]
    return c, names and #names or 3
  end
  local function TreeChoices(first)
    local c, n = NTrees()
    local out = { first }
    for t = 1, n do out[#out + 1] = ns.SpecName(c, t) end
    return out
  end
  local items = {
    { header = "Sets" },
    { key = "swMain", kind = "choice", name = "Weights in use", tip = "The set for the arrows, the percent and the boxes below. Automatic: the spec of your talents.",
      choices = function() return TreeChoices(L["Automatic"]) end, blockedBy = blocked, -- short: the dropdown is narrow
      get = function() local m = Choice(false).main return m == "auto" and 1 or (tonumber(m) or 0) + 1 end,
      set = function(i) i = tonumber(i) or 1 ns.SetMainSpec(i <= 1 and "auto" or i - 1) end },
    { key = "swSecond", kind = "choice", name = "Second line in the tooltip", tip = "Another set as its own line in the item tooltip, e.g. your other spec. Not shown while it is the set in use.",
      choices = function() return TreeChoices(L["None"]) end, blockedBy = blocked,
      get = function() return (tonumber(Choice(false).second) or 0) + 1 end,
      set = function(i)
        i = tonumber(i) or 1
        local cur = tonumber(Choice(false).second)
        if i <= 1 then if cur then ns.SetSecondSpec(cur) end
        elseif cur ~= i - 1 then ns.SetSecondSpec(i - 1) end
      end },
    { key = "swCompare", kind = "choice", name = "Second line compares with", tip = "The worn items or a set of the equipment manager: the second line says how much better an item is than that set's item in the slot.",
      choices = function()
        local out = { L["Worn items"] }
        for _, e in ipairs(ns.EquipSets()) do out[#out + 1] = e.name end
        return out
      end,
      blockedBy = function()
        local b = blocked()
        if b then return b end
        if not tonumber(Choice(false).second) then return { reason = L["Choose a second line first."] } end
        return nil
      end,
      get = function()
        local id = ns.CompareSetOf(Choice(false).second)
        for i, e in ipairs(ns.EquipSets()) do if e.id == id then return i + 1 end end
        return 1
      end,
      set = function(i)
        local t = tonumber(Choice(false).second)
        if not t then return end
        i = tonumber(i) or 1
        local e = ns.EquipSets()[i - 1]
        ns.SetCompareSet(t, e and e.id or -1)
      end },
    { header = "Weights" },
    { kind = "button", name = "Back to the guides' values", button = "Reset", tip = "Puts every weight of the spec you play back to the values from the WoW Forever guides (Icy Veins, Warcraft Tavern).",
      onClick = function() ns.ResetStatWeights() end },
  }
  for _, it in ipairs(ns.STAT_WEIGHT_ITEMS) do
    if it.header then
      items[#items + 1] = { header = it.header }
    else
      -- (06.12.2026) a box to type the number in (step and format: the slider of the game's settings without DonCore Options)
      items[#items + 1] = { key = "sw_" .. it.key, kind = "number", name = it.name, tip = it.tip, min = 0, max = it.max,
        decimals = DECIMALS, step = it.step, format = Fmt, blockedBy = blocked, onChange = function() ns.StatWeightChanged() end }
    end
  end
  return { title = "Stat weights", tip = "Your own stat weights for the spec you play, like Pawn's scales. They start at the values from the WoW Forever guides; the arrow, the percent in the tooltip and Questdon's reward advice use them.", items = items,
    previewTall = true, preview = function(f, w) local ok, h = pcall(DrawSets, f, w) return ok and h or 0 end }
end

for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "PLAYER_LEVEL_UP",
    "PLAYER_EQUIPMENT_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED" }) do -- (06.12.2026) second set, traits
  ns.On(e, function()
    -- the defaults of hit and crit move with your gear and level; the spec with your talents
    current = (e == "PLAYER_EQUIPMENT_CHANGED" or e == "PLAYER_LEVEL_UP") and current or nil
    if e == "PLAYER_EQUIPMENT_CHANGED" or e == "PLAYER_LEVEL_UP" then
      local api = API()
      if api then Defaults(api) end
    else
      ns.SyncStatWeights()
    end
  end)
end
