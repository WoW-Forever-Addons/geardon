local _, ns = ...
local L = ns.L

---------------------------------------------------------------------------
-- Tooltips through Blizzard's tooltip data callbacks (the same way Questdon
-- adds its unit lines):
-- items: "Item level 18" when the game's tooltip has no item level line,
--        plus the difference to what you wear in that slot;
-- players: their average item level, when Geardon knows it.
---------------------------------------------------------------------------
local stats = { items = 0, levelAdded = 0, gameLevel = 0, compare = 0, units = 0 }
ns.tooltipStats = stats

local ITEM_TOOLTIPS = { GameTooltip = "full", ItemRefTooltip = "full", ShoppingTooltip1 = "level", ShoppingTooltip2 = "level" }

local function Kind(tooltip)
  for name, kind in pairs(ITEM_TOOLTIPS) do
    if rawget(_G, name) == tooltip then return kind end
  end
  return nil
end

local function LineType()
  local e = Enum and Enum.TooltipDataLineType
  return e and ns.Num(e.ItemLevel) or 31
end

-- (D16, 31.10.2026) The pattern from the game's ITEM_LEVEL text, built once
-- (it was built anew for every item tooltip). false: the text is missing.
local levelPattern
local function LevelPattern()
  if levelPattern == nil then
    local text = ns.Str(rawget(_G, "ITEM_LEVEL"))
    levelPattern = text and ("^" .. text:gsub("%%d", "(%%d+)"):gsub("%%s", "(.+)")) or false
  end
  return levelPattern or nil
end

-- Does the game's tooltip already show the item level?
local function HasLevelLine(data, level)
  local lines = type(data) == "table" and data.lines
  if type(lines) ~= "table" then return false end
  local t = LineType()
  local pattern = LevelPattern()
  for _, line in ipairs(lines) do
    if type(line) == "table" then
      if line.type == t then return true end
      local text = ns.Str(line.leftText)
      if text and pattern and text:match(pattern) then return true end
    end
  end
  return false
end

local function Rgb(key)
  local c = ns.Style and ns.Style.COLORS and ns.Style.COLORS[key]
  if c then return c[1], c[2], c[3] end
  return 1, 1, 1
end

-- (24.11.2026, Fenstercheck, Daniel: "nicht so eindeutig, was was ist") the comparison as a verdict on top
-- ("Worse than [Bonebiter] (Main Hand)   -25%"), then this item's values on the left and the worn item's on the right
local GOOD, BAD, SAME = { 0.4, 0.8, 0.45 }, { 0.92, 0.35, 0.32 }, { 0.62, 0.64, 0.68 }

-- rings and trinkets: the slot with its number (the game calls both slots "Finger" or "Trinket")
local PAIR_NO = { Finger0Slot = 1, Finger1Slot = 2, Trinket0Slot = 1, Trinket1Slot = 2 }
local function SlotText(slot)
  local label = ns.SlotLabel(slot)
  local n = PAIR_NO[slot]
  if n and not label:find("%d") then label = label .. " " .. n end
  return label
end

-- the item's name in its quality colour, from its link
local function ItemName(e)
  local link = e and ns.Str(e.link)
  local name = link and link:match("%[(.-)%]")
  if not name then return nil end
  local color = link:match("^(|c%x%x%x%x%x%x%x%x)")
  return color and (color .. name .. "|r") or name
end

-- what the item is compared with, e.g. "[Bonebiter] (Main Hand)"; a two-hand weapon against both hands names both;
-- nil: the slot is empty
local function WornText(info, slot)
  local eq, setName = ns.Equipped(), nil
  if ns.CompareGear then eq, setName = ns.CompareGear() end
  local names = {}
  names[#names + 1] = ItemName(eq[slot])
  if info.equipLoc == "INVTYPE_2HWEAPON" and slot == "MainHandSlot" then
    local mh = eq.MainHandSlot
    if not (mh and mh.equipLoc == "INVTYPE_2HWEAPON") then names[#names + 1] = ItemName(eq.SecondaryHandSlot) end
  end
  if #names == 0 then return nil end
  -- (07.12.2026) against an equipment set: its name after the slot
  return table.concat(names, " + ") .. " (" .. SlotText(slot) .. (setName and (", " .. setName) or "") .. ")"
end

local function DiffText(diff)
  local r = math.floor(diff * 10 + 0.5) / 10
  if r > 0 then return "|cff66cc73+" .. ns.FormatLevel(r) .. "|r" end
  if r < 0 then return "|cffeb5952-" .. ns.FormatLevel(-r) .. "|r" end
  return "|cff9ea3ad=|r"
end

local function Signed(x)
  local r = math.floor(math.abs(x) * 10 + 0.5) / 10
  if r == 0 then return nil end
  return (x > 0 and "+" or "-") .. ns.FormatLevel(r)
end

-- The verdict: by the value for your class when the arrow goes by it, else by the item level (weapons without
-- DonData, the option "By stat value" off; a one-hand weapon against your two-hand weapon counts alone). Returns the left text,
-- the right text and the colour.
local function Verdict(info, v, worth, worthOld)
  local worn = WornText(info, v.slot)
  if not worn then return L["Better: your %s slot is empty"]:format(SlotText(v.slot)), nil, GOOD end
  local sign, right = 0, nil
  if worth and worthOld and (worth > 0 or worthOld > 0) and not v.byLevel then
    if worthOld > 0 then
      local p = math.floor((worth - worthOld) / worthOld * 100 + 0.5)
      sign = p > 0 and 1 or (p < 0 and -1 or 0)
      if p ~= 0 then right = ("%+d%%"):format(p) end
    else
      sign = 1
    end
  else
    local d = Signed(v.diff or 0)
    sign = (d and v.diff > 0 and 1) or (d and -1) or 0
    if d then right = L["Item level %s"]:format(d) end
  end
  if sign > 0 then return L["Better than %s"]:format(worn), right, GOOD end
  if sign < 0 then return L["Worse than %s"]:format(worn), right, BAD end
  return L["As good as %s"]:format(worn), right, SAME
end

-- (1.2.0, Daniel 10.10.) Why an item that is higher than yours has no arrow,
-- and why an arrow is the yellow "check" one.
-- (06.12.2026, Daniel: "ich bin jetzt prot, möchte aber retri gear auch sammeln. dann sollte im tooltip eine zweite
-- spalte für geardon kommen"; gewählt "Eigene Zeile") the second set of the page "Stat weights": left the tree's name in
-- blue, right the arrow and the percent against the same worn item as the verdict above; none when the second set is the
-- one in use or a value is unknown
local SECOND = { 0.16, 0.71, 0.96 }
local UP = "|A:bags-greenarrow:14:14|a "
local function SecondLine(info, slot)
  local tree = ns.SecondSpecTree and ns.SecondSpecTree()
  if not (tree and slot and ns.StatValuesFor) then return nil end
  -- (06.12.2026, Daniel: "die sachen, die ich in dem blizzard Ausrüstungsmanager hinterlegt habe") against the tree's set
  local setID, setName
  if ns.CompareSetOf then setID, setName = ns.CompareSetOf(tree) end
  local eq = setID and ns.SetGear and ns.SetGear(setID) or nil
  if eq then
    slot = ns.SlotFor(info, eq, tree)
    if not slot then return nil end
  elseif ns.CompareGear and select(2, ns.CompareGear()) then
    -- (07.12.2026) the active set compares with its equipment set, this one with the worn gear: its own slot there
    eq = ns.Equipped()
    slot = ns.SlotFor(info, eq, tree) or slot
  end
  local worth, old = ns.StatValuesFor(info, slot, tree, eq)
  if not (worth and old) or (worth <= 0 and old <= 0) then return nil end
  local class = ns.SpecTrees and ns.SpecTrees()
  local name = ns.SpecName and ns.SpecName(class, tree) or tostring(tree)
  if eq and setName then name = name .. " (" .. setName .. ")" end
  if old <= 0 then return name, UP .. L["better"], GOOD end
  local p = math.floor((worth - old) / old * 100 + 0.5)
  if p > 0 then return name, UP .. ("%+d%%"):format(p), GOOD end
  if p < 0 then return name, ("%+d%%"):format(p), BAD end
  return name, "=", SAME
end
ns.TooltipSecondLine = SecondLine -- (tests)

local BLOCK_TEXT = {
  level = "No arrow: you cannot wear it yet.",
  wear = "Your character cannot use it.",
  twohand = "No arrow: it would take your two-hand weapon away.",
  unique = "No arrow: unique, and you wear it already.",
  weapon = "No arrow: not a weapon type you use.",
  armor = "No arrow: not your best armor type.",
  stats = "No arrow: none of your class's main stats.",
  statvalue = "No arrow: its stats are worth less to your class than yours.",
}
local CHECK_TEXT = {
  quality = "Lower quality than yours: compare the stats.",
  set = "Replaces a piece of your set: you may lose the set bonus.",
}

local function OnItem(tooltip, data)
  local kind = Kind(tooltip)
  if not kind then return end
  local ok, _, link = pcall(tooltip.GetItem, tooltip)
  link = ok and ns.Str(link)
  if not link then return end
  local info = ns.ItemInfo(link)
  if not ns.IsGear(info) then return end
  stats.items = stats.items + 1
  local hasLine = HasLevelLine(data, info.level)
  if hasLine then stats.gameLevel = stats.gameLevel + 1 end
  local showLevel = ns.db.tooltipLevel and not hasLine
  local v
  if kind == "full" and ns.db.tooltipCompare then
    v = ns.Judge(info)
    -- an item you wear (either ring, trinket or weapon slot) is not compared
    for _, name in ipairs(ns.TargetSlots(info.equipLoc) or {}) do
      local eq = (ns.CompareGear and ns.CompareGear() or ns.Equipped())[name]
      if eq and eq.link == link then v = nil end
    end
  end
  local diff, slot, eqLevel = v and v.diff, v and v.slot, v and v.eqLevel
  local split = kind == "full" and ns.db.tooltipStatSplit and ns.StatSplitText(ns.ItemStats(info, type(data) == "table" and data.lines))
  -- (1.2.2) the stat value for your class against your item in that slot (24.11.2026: also without the stat split line,
  -- the verdict uses it)
  local worth, worthOld
  if slot and ns.db.arrowStatValue ~= false and ns.StatValues then worth, worthOld = ns.StatValues(info, slot) end
  if not showLevel and not diff and not split then return end
  local nr, ng, nb = 1, 0.82, 0 -- Blizzard's yellow for item level
  local sr, sg, sb = Rgb("textSecondary")
  local worn = diff and WornText(info, slot)
  if diff then
    local left, right, c = Verdict(info, v, worth, worthOld)
    if right then
      tooltip:AddDoubleLine(left, right, c[1], c[2], c[3], c[1], c[2], c[3])
    else
      tooltip:AddLine(left, c[1], c[2], c[3], true)
    end
    stats.compare = stats.compare + 1
    local sl, sr2, sc = SecondLine(info, slot)
    if sl then
      tooltip:AddDoubleLine(sl, sr2, SECOND[1], SECOND[2], SECOND[3], sc[1], sc[2], sc[3])
      stats.second = (stats.second or 0) + 1
    end
  end
  if showLevel or worn then
    local left = showLevel and L["Item level %s"]:format(ns.FormatLevel(info.level)) or L["Item level"]
    if worn then
      tooltip:AddDoubleLine(left, L["worn %s"]:format(ns.FormatLevel(eqLevel or 0)), nr, ng, nb, sr, sg, sb)
    else
      tooltip:AddLine(left, nr, ng, nb)
    end
    if showLevel then stats.levelAdded = stats.levelAdded + 1 end
  end
  if worth and (worth > 0 or worthOld > 0) then
    tooltip:AddDoubleLine(L["Stat value for you"] .. " " .. ns.FormatLevel(worth),
      worn and L["worn %s"]:format(ns.FormatLevel(worthOld)) or " ", sr, sg, sb, sr, sg, sb)
    -- (10.12.2026, Daniel: Deathbone Chestplate, "Ja, Setboni einrechnen") the sets that change: pieces after the
    -- change, the points (in the value above) and whether a bonus without points comes or goes
    for _, c in ipairs(ns.SetChange and ns.SetChange(info, slot) or {}) do
      local col = c.to > c.from and GOOD or BAD
      local right = math.abs(c.points or 0) >= 0.05 and DiffText(c.points) or ""
      if c.hint then right = right .. (right ~= "" and ", " or "") .. L["effect not counted"] end
      tooltip:AddDoubleLine(L["Set %s: %d/%d"]:format(tostring(c.name or "?"), c.to, c.pieces or c.to), right,
        col[1], col[2], col[3], sr, sg, sb)
      stats.setLines = (stats.setLines or 0) + 1
    end
  end
  if split then
    tooltip:AddLine(split, sr, sg, sb)
    stats.split = (stats.split or 0) + 1
  end
  if v then
    local wr, wg, wb = Rgb("warning")
    if v.soon then
      local gr, gg, gb = Rgb("textSecondary")
      tooltip:AddLine(L["An upgrade from level %d."]:format(v.soon), gr, gg, gb, true)
    elseif v.check then
      for key in v.check:gmatch("[^+]+") do
        if CHECK_TEXT[key] then tooltip:AddLine(L[CHECK_TEXT[key]], wr, wg, wb, true) end
      end
      if v.partner then
        tooltip:AddLine(L["Together with %s: both hands %s over your two-hand weapon."]:format(v.partner,
          DiffText(v.pairGain or 0)), wr, wg, wb, true)
      end
    elseif v.note == "statvalue" then
      local gr, gg, gb = Rgb("textSecondary")
      tooltip:AddLine(L["Its stats are worth more to your class than yours."], gr, gg, gb, true)
    elseif v.note == "quality" then
      tooltip:AddLine(L["Higher quality than yours: compare the stats."], wr, wg, wb, true)
    elseif v.block and BLOCK_TEXT[v.block] and diff and diff > 0 then
      local hr, hg, hb = Rgb("textHint")
      tooltip:AddLine(L[BLOCK_TEXT[v.block]], hr, hg, hb, true)
    end
  end
end

-- (1.2.0, Daniel 10.10.) What our post-call saw on the player tooltip last:
-- the player's GUID and whether the item level line is in it. A result that
-- arrives while that tooltip is still open goes in right away, once.
local unitShown = { guid = nil, line = false }

local function AddUnitLine(tooltip, level)
  -- Blizzard's yellow for the label (like the item level in item tooltips
  -- and on the character frame), the value in white
  tooltip:AddDoubleLine(L["Item level"], ns.FormatAverage(level), 1, 0.82, 0, 1, 1, 1)
  unitShown.line = true
end

local function OnUnit(tooltip, data)
  if not ns.db.unitTooltip or tooltip ~= rawget(_G, "GameTooltip") then return end
  unitShown.guid, unitShown.line = nil, false
  local guid = type(data) == "table" and data.guid or nil
  if not (type(guid) == "string" and ns.Usable(guid)) then return end
  if not guid:find("^Player%-") then return end
  unitShown.guid = guid
  -- known value (also in combat, where nothing new is asked); else the line
  -- comes when the inspect answers (ns.UnitTooltipLevelArrived), no placeholder
  local level = ns.LevelOf and ns.LevelOf(guid)
  if not level then return end
  stats.units = stats.units + 1
  AddUnitLine(tooltip, level)
end

-- The open player tooltip still shows this player (same GUID) and has no
-- line yet: add it and let the tooltip resize (Show on the shown tooltip).
function ns.UnitTooltipLevelArrived(guid)
  local tt = rawget(_G, "GameTooltip")
  if not (tt and ns.db.unitTooltip and guid and unitShown.guid == guid and not unitShown.line) then return end
  if ns.Method(tt, "IsShown") ~= true then return end
  local _, unit = ns.Results(tt.GetUnit, tt)
  if type(unit) ~= "string" or not ns.Usable(unit) or ns.Value(UnitGUID, unit) ~= guid then return end
  local level = ns.LevelOf and ns.LevelOf(guid)
  if not level then return end
  AddUnitLine(tt, level)
  pcall(tt.Show, tt)
  stats.live = (stats.live or 0) + 1
end

ns.OnInit(function()
  local T = TooltipDataProcessor
  local E = Enum and Enum.TooltipDataType
  if not (T and T.AddTooltipPostCall and E) then stats.hooked = "missing" return end
  local ok1 = pcall(T.AddTooltipPostCall, E.Item, ns.Guard("tooltip:item", OnItem))
  local ok2 = pcall(T.AddTooltipPostCall, E.Unit, ns.Guard("tooltip:unit", OnUnit))
  stats.hooked = (ok1 and "item " or "") .. (ok2 and "unit" or "")
end)
