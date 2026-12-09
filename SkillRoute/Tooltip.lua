-- Disenchanting in item tooltips: what a weapon or piece of armour disenchants into
-- (Forever's own brackets), what that's worth at today's AH prices after the cut, and
-- SkillRoute's advice: disenchant, list it on the AH, or sell it to a vendor - counting
-- materials your Enchanting route still needs, and your Enchanting skill.
local _, ns = ...
local Core, UI, Data = ns.Core, ns.UI, SkillRouteData
local TT = {}
ns.Tooltip = TT

local CUT = 0.95
-- our total for what you have, labelled as ours: the game's own "Sell Price:" line can be
-- in the same tooltip
local SELL = "|cff33ccffSkillRoute|r Sell Price: "
local WORDS = { ah = "list it on the AH", de = "disenchant it", vendor = "sell it to a vendor" }
local MARK = "SkillRouteDE" -- set on a tooltip once our lines are in (until it's cleared)

local function enabled() return (SkillRouteDB.settings or {}).deTooltip ~= false end
local function needsEnabled() return (SkillRouteDB.settings or {}).needTooltip ~= false end
local function sellEnabled() return (SkillRouteDB.settings or {}).sellTooltip ~= false end

-- "Keep it": one of your routes still uses this item. nil if none does.
function TT.NeedLine(item)
  local list = Core.RouteNeeds()[item]
  if not list then return nil end
  local first = list[1]
  local rest = {}
  for i = 2, #list do rest[#rest + 1] = ("%s: %d"):format(list[i][1], list[i][2]) end
  return ("|cff33ccffSkillRoute:|r |cffff8040keep it.|r Your %s route needs %d%s"):format(first[1], first[2],
    #rest > 0 and (" (" .. table.concat(rest, ", ") .. ")") or "")
end

local function itemIDFromLink(link)
  if type(link) == "number" then return link end
  return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- The item a tooltip setter shows, from its own arguments.
local function C(name) return C_Container and C_Container[name] or _G[name] end
local LINK_OF = {
  SetBagItem = function(bag, slot) local f = C("GetContainerItemLink"); return f and f(bag, slot) end,
  SetInventoryItem = function(unit, slot) return GetInventoryItemLink and GetInventoryItemLink(unit, slot) end,
  SetHyperlink = function(link) return link end,
  SetItemByID = function(id) return id end,
  SetMerchantItem = function(i) return GetMerchantItemLink and GetMerchantItemLink(i) end,
  SetAuctionItem = function(kind, i) return GetAuctionItemLink and GetAuctionItemLink(kind, i) end,
  SetAuctionSellItem = function() return nil end, -- the tooltip knows it
}

-- Soulbound? Read from the tooltip's own lines (no API says it for any item).
local function isSoulbound(tt)
  local text = ITEM_SOULBOUND or "Soulbound"
  local name = tt.GetName and tt:GetName()
  if not name then return false end
  for i = 1, tt:NumLines() or 0 do
    local fs = _G[name .. "TextLeft" .. i]
    local t = fs and fs:GetText()
    if t == text then return true end
  end
  return false
end

-- An item's name in its quality colour (the game's colours: white, green, blue...).
local function qualityName(item)
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local q = info and select(3, info(item))
  local hex
  if q and C_Item and C_Item.GetItemQualityColor then
    local _, _, _, h = C_Item.GetItemQualityColor(q)
    hex = h
  elseif q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] then
    hex = ITEM_QUALITY_COLORS[q].hex and ITEM_QUALITY_COLORS[q].hex:gsub("^|c", "")
  end
  local name = UI.ItemName(item)
  if not hex then return name end
  if #hex == 6 then hex = "ff" .. hex end
  return "|c" .. hex .. name .. "|r"
end
TT._qualityName = qualityName

-- Per material: { item, chance, min, max, price (copper each, after the cut, or nil),
-- listed (copper each as the AH shows it, or nil) },
-- the expected value of one disenchant (sum over priced materials), and the names of
-- materials with no fresh price (the value is then a lower bound).
function TT.Value(key)
  local loot = Data.disenchant and Data.disenchant.loot[key]
  if not loot then return nil end
  local rows, total, missing = {}, 0, {}
  for i = 1, #loot, 4 do
    local mat, chance, lo, hi = loot[i], loot[i + 1], loot[i + 2], loot[i + 3]
    local p = Core.AHPrice(mat)
    if p and not Core.AHFresh(mat) then p = nil end
    local each = p and p * CUT or nil
    rows[#rows + 1] = { item = mat, chance = chance, min = lo, max = hi, price = each, listed = p }
    if each then total = total + chance / 100 * (lo + hi) / 2 * each
    else missing[#missing + 1] = UI.ItemName(mat) end
  end
  return rows, total, missing
end

-- The lines for one item, as { {left, right, r, g, b}, ... }; nil if it can't be
-- disenchanted. bound: soulbound (no AH option). link: the hovered item's (its version).
function TT.Lines(item, bound, vendorPrice, link, verKey)
  local key, skill, unverified = Core.DisenchantOf(item)
  if not key then
    if unverified then
      return { { "SkillRoute", "new Forever item: no disenchant data yet", 0.6, 0.6, 0.6 } }
    end
    return nil
  end
  local ench = Core.Skills()[333]
  local lines = {}
  -- only a note when it matters: without Enchanting you can't (no skill requirement in Forever)
  lines[#lines + 1] = { "|cff33ccffSkillRoute: disenchants into|r", not ench and "|cffff4040you don't have Enchanting|r" or "" }
  local rows, total, missing = TT.Value(key)
  for _, r in ipairs(rows) do
    -- left: icon, the name in its quality colour, the chance; right: how many x the price as the
    -- AH shows it (the total below is after the cut)
    local qty = r.min == r.max and tostring(r.min) or ("%d-%d"):format(r.min, r.max)
    local icon = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(r.item)) or (GetItemIcon and GetItemIcon(r.item))
    lines[#lines + 1] = { ("%s%s |cff999999(%d%%)|r"):format(icon and ("|T" .. icon .. ":0|t ") or "", qualityName(r.item),
                            math.floor(r.chance + 0.5)),
                          r.listed and ("%s x %s"):format(qty, UI.Money(r.listed)) or ("%s x |cff999999no price|r"):format(qty),
                          1, 1, 1 }
  end
  -- the advice, as on the route: counts what your Enchanting route needs, and soulbound
  local a = Core.ItemAdvice(item, ench and ench.rank, 1, ench and Core.EnchantingNeeds() or nil,
                            { bound = bound, vendor = vendorPrice, link = link, verKey = verKey })
  if a.de then
    -- the same value "Best" decides on
    local used = {}
    for _, u in ipairs(a.deUsed or {}) do used[#used + 1] = UI.ItemName(u.item) end
    lines[#lines + 1] = { "Disenchanting", "~" .. UI.Money(a.de) }
    lines[#lines + 1] = { #used > 0
      and ("|cff999999counts %s at buy price (your Enchanting route needs %s)|r"):format(table.concat(used, ", "),
        #used == 1 and "it" or "them")
      or "|cff999999after the AH cut|r", "", wrap = true }
  elseif #missing == #rows then
    lines[#lines + 1] = { "Disenchanting", "|cff999999no fresh AH prices: scan the AH|r" }
  else -- some materials unpriced: what's known, as a lower bound
    lines[#lines + 1] = { "Disenchanting", ("at least ~%s"):format(UI.Money(total)) .. " |cff999999after the AH cut|r" }
    lines[#lines + 1] = { "", "|cff999999no price: " .. table.concat(missing, ", ") .. "|r" }
  end
  local note = a.best == "ah" and Core.SourceNote(item, link, a)
  lines[#lines + 1] = { "|cffffd100Best: " .. WORDS[a.best] .. ", " .. UI.Money(a.bestValue) .. "|r"
    .. (a.best == "ah" and a.vendorUnknown and " |cff9d9d9d(vendor price not loaded yet)|r" or "")
    .. (note and (" |cff9d9d9d" .. note .. "|r") or ""), "" }
  -- what it beat (disenchanting is shown above)
  local compared = UI.Compared(a, item, true)
  if compared ~= "" then lines[#lines + 1] = { "|cff999999compared: " .. compared .. "|r", "", wrap = true } end
  return lines
end

-- Anything else you could list on the AH (cloth, meat, reagents you're done with, gear that
-- won't disenchant): list it or sell it to a vendor, whichever pays more. Only for items the
-- AH can take - not soulbound, not bind-on-pickup or quest items - and that SkillRoute's AH
-- prices have seen recently; nil otherwise.
local BIND_ON_PICKUP, BIND_QUEST = 1, 4
function TT.SellLines(item, bound, vendorPrice, link, verKey)
  local live = vendorPrice -- nil: the game hasn't sent it yet
  vendorPrice = Core.VendorValue(item, live) -- 0: no vendor buys it (or not known)
  -- gear the game won't disenchant still gets advice (other gear gets the disenchant
  -- comparison instead): the vendor when it's soulbound or has no AH price
  local noDE = Core.NeverDisenchant(item)
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local bindType = info and select(14, info(item))
  if bindType == BIND_ON_PICKUP or bindType == BIND_QUEST then bound = true end
  local have = math.max(1, Core.InBags and Core.InBags(item) or 1)
  -- one random-suffix version: its own price only
  local version = not bound and Core.IsVersionLink(item, link)
  local a = version and Core.ItemAdvice(item, nil, have, nil, { vendor = live, link = link, verKey = verKey }) or nil
  local fresh = not bound and (a and a.ah or not version and Core.AHPrice(item) and Core.AHFresh(item))
  if not fresh then
    if not (noDE and vendorPrice and vendorPrice > 0) then return nil end
    local t = { { "|cff33ccffSkillRoute:|r |cffffd100sell it to a vendor, " .. UI.Money(vendorPrice) .. " each|r"
                  .. (bound and "" or version and " |cff9d9d9d(no price for this version)|r"
                      or " |cff9d9d9d(no recent AH price)|r"), "" },
                { SELL .. UI.Money(vendorPrice * have), "" } } -- what all you have brings, as below
    return t
  end
  -- prices are each; how many you have in your bags is what you'd sell or list (and what a
  -- crowded market is measured against)
  a = a or Core.ItemAdvice(item, nil, have, nil, { vendor = live })
  if not a.ah then return nil end
  local each = UI.Money(a.bestValue) .. " each" .. (a.best == "ah" and " after the AH cut" or "")
    .. (a.best == "ah" and a.vendorUnknown and " |cff9d9d9d(vendor price not loaded yet)|r" or "")
  local note = a.best == "ah" and Core.SourceNote(item, link, a)
  if note then each = each .. " |cff9d9d9d" .. note .. "|r" end
  -- then what all you have brings, laid out like the game's own "Sell Price:" line, named as ours
  return {
    { "|cff33ccffSkillRoute:|r |cffffd100" .. (a.best == "ah" and "list it on the AH" or "sell it to a vendor") .. ", " .. each .. "|r", "" },
    { SELL .. UI.Money(a.bestValue * have), "" },
  }
end

-- A Waylaid Crate: the cheapest way to fill it at today's prices, what you already have,
-- what it pays in Merchant's Favor and where to hand it in. nil if it isn't a crate.
function TT.CrateLines(item)
  local a = Core.CrateAdvice(item)
  if not a then return nil end
  local lines = { { "|cff33ccffSkillRoute: cheapest way to fill it|r", "" } }
  local routeUse = {}
  for i, b in ipairs(a.bundles) do
    local tags = {}
    if i == 1 and b.cost then tags[#tags + 1] = "|cff40bf40(best)|r" end
    if b.have > 0 then tags[#tags + 1] = ("|cff33ccff(in bags: %d/%d)|r"):format(math.min(b.have, b.n), b.n) end
    if b.routeNeeds then routeUse[#routeUse + 1] = b.name end
    lines[#lines + 1] = { ("%d %s %s"):format(b.n, b.name, table.concat(tags, " ")),
                          b.cost and UI.Money(b.cost) or "|cff999999no price|r", 1, 1, 1 }
  end
  if a.favor then
    lines[#lines + 1] = { "|cffffd100Pays|r", ("|cffffd100%d Merchant's Favor|r"):format(a.favor) }
    if a.perFavor then lines[#lines + 1] = { "|cff999999  cheapest|r", "|cff999999~" .. UI.Money(a.perFavor) .. " per Favor|r" } end
  else
    lines[#lines + 1] = { "|cffffd100Pays|r", "|cff999999Merchant's Favor (amount not known yet)|r" }
  end
  if a.ready then
    lines[#lines + 1] = { "|cff999999  with what's in your bags|r", ("|cff40bf40%s: ready now|r"):format(a.ready.name) }
  end
  if #routeUse > 0 then
    lines[#lines + 1] = { ("|cffff8040A route of yours uses %s: filling a crate with it means buying more later.|r")
      :format(table.concat(routeUse, ", ")), "", wrap = true }
  end
  if not a.levelOK then
    lines[#lines + 1] = { ("|cffff4040Requires level %d (you're %d)|r"):format(a.level, UnitLevel("player")), "" }
  end
  if Core.FirstCrateDone() == false then
    lines[#lines + 1] = { "|cff40bf40Your first crate also gives +50 Favor and 2,000 reputation.|r", "", wrap = true }
  end
  if a.handIn then
    lines[#lines + 1] = { "|cff999999Hand in: " .. a.handIn.npc .. ", " .. (Core.Where(a.handIn) or "?") .. "|r", "", wrap = true }
  end
  return lines
end

-- Inside SkillRoute's own windows the step tooltips already give this advice.
local function fromSkillRoute(tt)
  local o = tt.GetOwner and tt:GetOwner()
  for _ = 1, 8 do
    if not o then return false end
    local n = o.GetName and o:GetName()
    if n and n:find("^SkillRoute") then return true end
    o = o.GetParent and o:GetParent()
  end
  return false
end

-- The game's "Cannot be disenchanted" line on this tooltip (the item has the flag the
-- data missed: a new item since the data was built)
local function saysNoDisenchant(tt)
  local want = ITEM_DISENCHANT_NOT_DISENCHANTABLE or "Cannot be disenchanted"
  local name = tt.GetName and tt:GetName()
  if not (name and tt.NumLines) then return false end
  for i = 2, tt:NumLines() or 0 do
    local fs = _G[name .. "TextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if t and not (issecretvalue and issecretvalue(t)) and t == want then return true end
  end
  return false
end
TT._saysNoDE = saysNoDisenchant

-- A recipe's tooltip shows the item it makes inside it ("Blueprint: Loom", then "Loom"), and
-- the item hooks can fire for that inner item (on some tooltips only for it). Its advice
-- doesn't belong there (the Loom sells for nothing, its blueprint for 12g): the lines are
-- the recipe's. The tooltip's title when it's another item's ending in this one's name.
local function insideRecipe(tt, link)
  local name = link:match("|h%[(.-)%]|h")
  local tn = name and tt.GetName and tt:GetName()
  local fs = tn and _G[tn .. "TextLeft1"]
  local title = fs and fs.GetText and fs:GetText()
  if type(title) ~= "string" or (issecretvalue and issecretvalue(title)) then return false end
  return #title > #name + 2 and title:sub(-#name - 2) == ": " .. name and title or nil
end
TT._insideRecipe = insideRecipe

-- link: from the setter's own arguments when known (some Forever tooltips don't fill in
-- GetItem on those paths); else asked from the tooltip.
-- A bag item's random-suffix version, as the AH keys it ("id:suffix"): from the slot the
-- tooltip is for (the game's own key, not a guess from the name). nil: not a bag slot, or
-- no version.
local function versionKeyOf(tt)
  local ok, owner = pcall(tt.GetOwner, tt)
  if not (ok and type(owner) == "table" and type(owner.GetBagID) == "function" and type(owner.GetID) == "function") then return nil end
  local AH = C_AuctionHouse
  if not (AH and AH.GetItemKeyFromItem and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
  local okk, key = pcall(function()
    return AH.GetItemKeyFromItem(ItemLocation:CreateFromBagAndSlot(owner:GetBagID(), owner:GetID()))
  end)
  return okk and ns.Prices.VersionKey(key) or nil
end

-- The tooltip showing an item, and how it was set, so new AH results for that item can
-- redo its lines (TT.Refresh).
local shown = { tt = nil, item = nil, setter = nil, args = nil }

local function addLines(tt, link)
  if tt[MARK] or fromSkillRoute(tt) or not (enabled() or needsEnabled() or sellEnabled()) then return end
  if not link then
    local ok, _, l = pcall(tt.GetItem, tt)
    link = ok and l or nil
  end
  if not link then return end
  if issecretvalue and issecretvalue(link) then return end
  local recipe = insideRecipe(tt, link)
  if recipe then -- the recipe itself, by its name (known: it's on the tooltip); else nothing
    local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local outer = info and select(2, info(recipe))
    if type(outer) ~= "string" or outer:match("|h%[(.-)%]|h") ~= recipe then return end
    link = outer
  end
  local item = itemIDFromLink(link)
  if not item then return end
  shown.tt, shown.item = tt, item
  local verKey = Core.IsVersionLink(item, link) and versionKeyOf(tt) or nil
  local need = needsEnabled() and TT.NeedLine(item) or nil
  local crate = TT.CrateLines(item)
  local lines
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local vendor = info and select(11, info(item)) or nil
  local bound = isSoulbound(tt)
  if Core.DisenchantOf(item) and saysNoDisenchant(tt) then Core.NoDisenchant(item) end
  if enabled() then lines = TT.Lines(item, bound, vendor, link, verKey) end
  -- not something to disenchant: list it or sell it to a vendor?
  -- your route needs it: "keep it" says what to do, so no advice to sell it as well
  if not lines and not need and sellEnabled() and not Core.DisenchantOf(item) then
    lines = TT.SellLines(item, bound, vendor, link, verKey)
  end
  if not (lines or need or crate) then return end
  tt[MARK] = true
  if need then tt:AddLine(need, 1, 1, 1, true) end
  if crate then
    tt:AddLine(" ")
    for _, l in ipairs(crate) do
      if l[2] and l[2] ~= "" then tt:AddDoubleLine(l[1], l[2], l[3] or 1, l[4] or 1, l[5] or 1, 1, 1, 1)
      else tt:AddLine(l[1], 1, 1, 1, l.wrap) end
    end
  end
  if not lines then tt:Show(); return end
  tt:AddLine(" ")
  for _, l in ipairs(lines) do
    if l[2] and l[2] ~= "" then tt:AddDoubleLine(l[1], l[2], l[3] or 1, l[4] or 1, l[5] or 1, 1, 1, 1)
    else tt:AddLine(l[1], l[3] or 1, l[4] or 1, l[5] or 1, l.wrap) end -- wrapped notes don't widen it
  end
  tt:Show() -- resize to fit
end
TT._add = addLines

-- Hooks, once: the game's item-tooltip callback, plus the older setters (some Forever
-- tooltips don't go through the callback). The mark stops lines being added twice.
local hooked = false
function TT.Install()
  if hooked then return end
  hooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tt) pcall(addLines, tt) end)
  end
  for _, tt in ipairs({ GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2 }) do
    if tt then
      pcall(tt.HookScript, tt, "OnTooltipCleared", function(self) self[MARK] = nil end)
      pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self) pcall(addLines, self) end)
      for setter, linkOf in pairs(LINK_OF) do
        if tt[setter] then
          pcall(hooksecurefunc, tt, setter, function(self, ...)
            shown.setter, shown.args = setter, { n = select("#", ...), ... }
            local ok, link = pcall(linkOf, ...)
            pcall(addLines, self, ok and link or nil)
          end)
        end
      end
    end
  end
end

-- New AH listings for the item a shown tooltip is about (the Sell tab's list for the item
-- you're posting): build the tooltip again, so its advice follows them at once.
function TT.Refresh(item)
  local tt = shown.tt
  if not (tt and item and shown.item == item and tt.IsShown and tt:IsShown()) then return end
  if type(tt.RefreshData) == "function" then
    pcall(tt.RefreshData, tt)
  elseif shown.setter and type(tt[shown.setter]) == "function" then
    local args = shown.args
    pcall(tt[shown.setter], tt, unpack(args, 1, args.n))
  end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function() TT.Install() end)
