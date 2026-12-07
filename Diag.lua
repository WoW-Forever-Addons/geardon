local _, ns = ...
local L = ns.L

---------------------------------------------------------------------------
-- /gd diag: what Geardon found and did, for bug reports and the first
-- in-game tests (game functions, frames, item level sources, group).
---------------------------------------------------------------------------
local APIS = {
  "C_Item.GetDetailedItemLevelInfo", "C_Item.GetCurrentItemLevel", "C_Item.GetItemInfo", "C_Item.GetItemInfoInstant",
  "C_Item.GetItemQualityColor", "C_Item.RequestLoadItemDataByID", "C_PlayerInfo.CanUseItem",
  "C_PaperDollInfo.GetInspectItemLevel", "GetAverageItemLevel", "NotifyInspect", "CanInspect", "ClearInspectPlayer",
  "C_ChatInfo.SendAddonMessage", "TooltipDataProcessor.AddTooltipPostCall", "C_Container.GetContainerItemLink",
  "GetLootSlotLink", "GetQuestItemLink", "GetQuestLogItemLink", "ItemLocation.CreateFromEquipmentSlot",
  -- (1.2.0)
  "C_Item.GetItemStats", "GetItemStats", "C_Item.IsBound", "ItemLocation.CreateFromBagAndSlot", "C_TooltipInfo.GetBagItem",
  "C_TooltipInfo.GetInventoryItem", "C_EquipmentSet.GetEquipmentSetIDs", "C_EquipmentSet.GetItemIDs", "IsPlayerSpell",
  "C_Map.GetMapInfo", "C_Container.GetContainerNumSlots",
}

local function Lookup(path)
  local v = _G
  for part in path:gmatch("[^%.]+") do
    if type(v) ~= "table" then return nil end
    local ok, nv = pcall(function() return v[part] end)
    if not ok then return nil end
    v = nv
  end
  return v
end

local function Kv(t)
  local keys = {}
  for k in pairs(t or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = k .. " " .. tostring(t[k]) end
  return table.concat(out, ", ")
end

function ns.DiagLines()
  local out = {}
  local build, _, _, iface = ns.Results(GetBuildInfo)
  out[#out + 1] = ("Geardon %s, client %s, interface %s, locale %s"):format(ns.Version(), tostring(build), tostring(iface),
    tostring(ns.Value(GetLocale)))
  local missing = {}
  for _, path in ipairs(APIS) do
    if type(Lookup(path)) ~= "function" then missing[#missing + 1] = path end
  end
  out[#out + 1] = "missing functions: " .. (#missing > 0 and table.concat(missing, ", ") or "none")

  -- own average: the game's number next to Geardon's formula
  local game1, game2 = ns.Results(GetAverageItemLevel)
  local own, have, weakest = ns.Average(ns.Equipped())
  local withRanged
  do
    local eq, sum, n = ns.Equipped(), 0, 0
    for _, name in ipairs(ns.AVG_SLOTS) do if eq[name] and eq[name].level then sum, n = sum + eq[name].level, n + 1 end end
    if eq.RangedSlot and eq.RangedSlot.level then sum = sum + eq.RangedSlot.level end
    withRanged = sum / (ns.AVG_COUNT + 1)
  end
  out[#out + 1] = ("average: game %s / %s, Geardon %s (%d slots, weakest %s), with ranged /17 %s"):format(
    tostring(ns.Num(game1) and ns.FormatLevel(game1)), tostring(ns.Num(game2) and ns.FormatLevel(game2)),
    tostring(own and ns.FormatLevel(own)), have or 0, tostring(weakest), ns.FormatLevel(withRanged))
  local eqParts = {}
  for _, name in ipairs(ns.SLOT_ORDER) do
    local e = ns.Equipped()[name]
    if e then eqParts[#eqParts + 1] = ("%s=%s%s"):format(name:gsub("Slot", ""), tostring(e.level), e.pending and "?" or "") end
  end
  out[#out + 1] = "equipped: " .. (#eqParts > 0 and table.concat(eqParts, " ") or "nothing")
  out[#out + 1] = "slot ids: ranged " .. tostring(ns.SLOT.RangedSlot) .. ", tabard " .. tostring(ns.SLOT.TabardSlot)
  -- (26.11.2026) DonData's gear value: spec, damage, hit as the game counts it against the worn items' hit, caps
  local dd = rawget(_G, "DonDataAPI")
  if type(dd) == "table" and type(dd.GearDiag) == "function" then
    local ok, lines = pcall(dd.GearDiag)
    if ok and type(lines) == "table" then for _, l in ipairs(lines) do out[#out + 1] = tostring(l) end end
  end
  local spec = ns.StatWeightsSpecText and ns.StatWeightsSpecText()
  if spec then out[#out + 1] = spec end
  -- (06.12.2026) the sets chosen on the page "Stat weights" for this character
  if ns.SpecChoice then
    local c = ns.SpecChoice()
    local cmp = {}
    for t, id in pairs(type(c.sets) == "table" and c.sets or {}) do cmp[#cmp + 1] = tostring(t) .. "=" .. tostring(id) end
    table.sort(cmp)
    out[#out + 1] = ("sets: use %s, tooltip %s (shown %s), lines %d, compare with %s, equipment sets %d"):format(
      tostring(c.main), tostring(c.second), tostring(ns.SecondSpecTree and ns.SecondSpecTree()),
      ns.tooltipStats and ns.tooltipStats.second or 0, #cmp > 0 and table.concat(cmp, " ") or "worn",
      ns.EquipSets and #ns.EquipSets() or 0)
  end

  local n, on = ns.CountOverlays()
  out[#out + 1] = ("overlays: %d, showing %d; %s"):format(n, on, Kv(ns.overlayStats))
  out[#out + 1] = "character: " .. Kv(ns.characterStats)
  out[#out + 1] = "inspect: " .. Kv(ns.inspectStats)
  out[#out + 1] = "bags: " .. Kv(ns.bagStats)
  out[#out + 1] = "loot: " .. Kv(ns.lootStats)
  out[#out + 1] = "flyout, merchant: " .. Kv(ns.flyoutStats)
  out[#out + 1] = "tooltip: " .. Kv(ns.tooltipStats)
  out[#out + 1] = "items: " .. Kv(ns.itemStats)
  out[#out + 1] = "group: " .. (ns.GroupDiag and ns.GroupDiag() or "?")
  -- (1.2.0)
  out[#out + 1] = ("upgrade: class %s, best armour %s; %s"):format(tostring(ns.PlayerClass and ns.PlayerClass()),
    tostring(ns.BestArmorSubclass and ns.BestArmorSubclass()), Kv(ns.upgradeStats))
  out[#out + 1] = "bag addons: " .. Kv(ns.bagAddonStats)
  -- (1.3.0)
  local db = ns.db or {}
  out[#out + 1] = ("1.3.0: soon %s (%s levels), pair %s, chat upgrade %s, inspect mine %s"):format(tostring(db.arrowSoon),
    tostring(db.soonLevels), tostring(db.arrowPair), tostring(db.chatUpgrade), tostring(db.inspectMine))
  out[#out + 1] = ("gear check: %s; dungeons %s; chat %s"):format(Kv(ns.checkStats), Kv(ns.dungeonStats), Kv(ns.changeStats))
  -- (16.11.2026) the windows' look: the option, what the gear check was built as (and why), the group window, the options
  local Opt = LibStub("DonCore-1.0"):Get("Options", 8)
  out[#out + 1] = ("window look: option %s, gear check %s, group window %s, options %s"):format(tostring(db.blizzLook),
    tostring(ns.CheckLook and ns.CheckLook()), tostring(ns.GroupLook and ns.GroupLook()), tostring(Opt and Opt.Look and Opt.Look()))
  -- (Leistungsrunde 6) kept judgements: computed, taken from the memo, not kept (data missing), DonData notices
  out[#out + 1] = ("judge: %s; kept now %s; DonData notices %s"):format(Kv(ns.judgeStats), tostring(ns.JudgeMemoOK and ns.JudgeMemoOK()),
    tostring(ns.donDataNotices or 0))
  local watchers = {}
  for key in pairs(ns.Watchers()) do watchers[#watchers + 1] = key end
  table.sort(watchers)
  out[#out + 1] = "watching: " .. table.concat(watchers, ", ")

  local errors = ns.Errors()
  if #errors == 0 then
    out[#out + 1] = "errors: none"
  else
    for _, e in ipairs(errors) do out[#out + 1] = ("error [%s] x%d: %s"):format(e.context, e.count, e.msg) end
    if ns.droppedErrors then out[#out + 1] = ("more errors not listed: %d"):format(ns.droppedErrors) end
  end
  return out
end

function ns.PrintDiag()
  ns.Print(L["Diagnostics:"])
  for _, line in ipairs(ns.DiagLines()) do print("  " .. line) end
end

-- (06.12.2026, Daniel: "ob das Auslesen zum Beispiel von Defensive Skill oder Hit oder Spell Hit auch richtig
-- funktioniert") /gd item <link>, or the item under the mouse: the game's raw stats next to what DonData reads
function ns.ItemDiag(link)
  if not link then
    local tip = rawget(_G, "GameTooltip")
    local ok, _, l = pcall(function() return tip:GetItem() end)
    link = ok and l or nil
  end
  local dd = rawget(_G, "DonDataAPI")
  if type(dd) ~= "table" or type(dd.GearItemDiag) ~= "function" then
    ns.Print(L["Needs DonData 1.7 or newer (comes with Questdon)."])
    return
  end
  if not link then
    ns.Print(L["Link an item after /gd item, or hover it and type /gd item."])
    return
  end
  local ok, lines = pcall(dd.GearItemDiag, link)
  for _, line in ipairs(ok and type(lines) == "table" and lines or {}) do print("  " .. tostring(line)) end
end

---------------------------------------------------------------------------
-- Window with a report to copy (Ctrl+A, Ctrl+C)
-- (02.11.2026, StyleKit 2 step 4, docs/layout_2026-11-02/geardon/) DonCore's one copy window (Kit.ShowCopy, the same as
-- Leveldon's export) instead of a panel with an edit box of our own.
---------------------------------------------------------------------------
-- (16.11.2026, Blizzard look) with the option blizzLook the game's dialog (DonCore Blizz ShowCopy); should it fail, the Kit's
function ns.ShowDiag()
  local Kit = LibStub("DonCore-1.0"):Get("Kit", 4)
  if not (Kit and Kit.ShowCopy) then return ns.PrintDiag() end
  local title, hint = "Geardon · " .. L["Diagnostics"], L["Ctrl+A, Ctrl+C copies the report."]
  local text, words = table.concat(ns.DiagLines(), "\n"), { selectAll = L["Select all"], close = L["Close"] }
  local UI, blizz = ns.LookKit()
  if blizz and UI.ShowCopy then
    local ok, d = pcall(UI.ShowCopy, title, hint, text, words)
    if ok and d then return d end
    ns.RecordError("diag blizz look", d)
  end
  return Kit.ShowCopy(title, hint, text, words)
end

ns.OnInit(function()
  -- the kit is shared (DonCore): keep the handler of an addon loaded earlier and call it as well
  if ns.Style then
    local before = ns.Style.onError
    ns.Style.onError = function(where, err)
      ns.RecordError("kit:" .. tostring(where), err)
      if before then pcall(before, where, err) end
    end
  end
  -- (02.11.2026) the Kit's windows (gear check, copy window) report their errors the same way
  local Kit = LibStub("DonCore-1.0"):Get("Kit", 4)
  if Kit then
    local before = Kit.onError
    Kit.onError = function(where, err)
      ns.RecordError("kit:" .. tostring(where), err)
      if before then pcall(before, where, err) end
    end
  end
end)
