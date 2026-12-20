-- "Buy route mats" at a vendor: when the vendor you talk to sells materials your crafting
-- routes still need (trade supplies: thread, dyes, vials, flux...), a button above the
-- vendor window buys them in one click: what the next steps of your routes need (as the
-- bank button takes), minus your bags and bank. Limited stock is respected, and the button shows the total
-- before you click. Items the AH sells cheaper are left to the shopping list.
local _, ns = ...
local Core, UI, Data = ns.Core, ns.UI, SkillRouteData
local V = {}
ns.Vendor = V

-- What the next steps of your routes still need of vendor-sold materials: { [item] = units }.
-- The same amounts as the bank button (the next steps of every crafting profession, with
-- your safety margin, minus your bags), minus what is in your bank too.
function V.RouteNeeds()
  local out = {}
  for item, n in pairs((ns.Helpers.BagNeeds())) do
    local it = Data.items[item]
    if it and it[3] then -- sold by vendors
      local short = n - (Core.Have(item) - Core.InBags(item))
      if short > 0 then out[item] = short end
    end
  end
  return out
end

-- What this vendor can sell of it: rows { item, slot, units, bundle, cost, limited },
-- sorted by name, and their total cost. A slot sells bundles of `bundle` units (5 vials);
-- limited stock caps the bundles. Bought with money only (no currency, no Favor).
function V.Offer(needs)
  local rows, total = {}, 0
  local num = GetMerchantNumItems or (C_MerchantFrame and C_MerchantFrame.GetNumItems)
  local count = num and num() or 0
  local left = {}
  for item, n in pairs(needs or {}) do left[item] = n end
  for i = 1, count do
    local id = GetMerchantItemID and GetMerchantItemID(i)
    local want = id and left[id]
    local info = want and want > 0 and C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(i)
    if type(info) == "table" and (info.price or 0) > 0 and not info.hasExtendedCost and info.isPurchasable ~= false then
      local bundle = math.max(1, info.stackCount or 1)
      local unit = info.price / bundle
      local ah = Core.AHPrice and Core.AHPrice(id)
      if not (ah and ah < unit) then -- cheaper on the AH: that's on the shopping list
        local bundles = math.ceil(want / bundle - 1e-9)
        local limited = info.numAvailable and info.numAvailable >= 0 and info.numAvailable or nil
        if limited then bundles = math.min(bundles, limited) end
        if bundles > 0 then
          rows[#rows + 1] = { item = id, slot = i, units = bundles * bundle, bundle = bundle,
                              cost = bundles * info.price, limited = limited }
          total = total + bundles * info.price
          left[id] = want - bundles * bundle
        end
      end
    end
  end
  table.sort(rows, function(a, b) return UI.ItemName(a.item) < UI.ItemName(b.item) end)
  return rows, total
end

-- Buy the rows you can pay for, in calls of at most the slot's largest stack (whole
-- bundles). A row you can't afford in full is bought as far as the money goes. What
-- arrived in your bags is reported once it is all counted (checked on each bag update; the
-- count can lag the loot messages), or after WAIT seconds with what was counted by then.
-- Until then a second click buys nothing: the old counts would buy it all again.
-- Returns the copper spent.
local WAIT = 5
local watch -- the purchase on its way: { before = {{item, count, units}}, money, short, gen }
local gen = 0

local function finish(final)
  local w = watch
  if not w then return end
  local parts, all = {}, true
  for _, b in ipairs(w.before) do
    local got = Core.InBags(b[1]) - b[2]
    if got < b[3] then all = false end
    if got > 0 then parts[#parts + 1] = math.min(got, b[3]) .. " " .. UI.ItemName(b[1]) end
  end
  if not (all or final) then return end
  watch = nil
  local msg
  if #parts > 0 then
    msg = ("bought %s."):format(table.concat(parts, ", "))
  elseif GetMoney and GetMoney() < w.money then
    msg = ("paid %s, but nothing is counted in your bags yet."):format(UI.Money(w.money - GetMoney()))
  else
    msg = "nothing could be bought (bags full?)."
  end
  if w.short then msg = msg .. " |cffff8040Not enough money for all of it.|r" end
  print("|cff33ccffSkillRoute:|r " .. msg)
end
V.CheckArrivals = function() finish(false) end

function V.Buy()
  if watch then
    print("|cff33ccffSkillRoute:|r still waiting for your last purchase to reach your bags.")
    return 0
  end
  local rows = V.Offer(V.RouteNeeds())
  if #rows == 0 then
    print("|cff33ccffSkillRoute:|r this vendor sells nothing your routes still need.")
    return 0
  end
  local money = GetMoney and GetMoney() or 0
  local spent, before, short = 0, {}, false
  for _, r in ipairs(rows) do
    local per = r.cost / (r.units / r.bundle) -- one bundle
    local bundles = math.min(r.units / r.bundle, math.floor((money - spent) / per))
    if bundles < r.units / r.bundle then short = true end
    if bundles > 0 then
      before[#before + 1] = { r.item, Core.InBags(r.item), bundles * r.bundle }
      local maxStack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(r.slot)) or r.bundle
      local perCall = math.max(1, math.floor(math.max(maxStack, r.bundle) / r.bundle)) -- bundles per call
      local left = bundles
      while left > 0 do
        local n = math.min(left, perCall)
        BuyMerchantItem(r.slot, n * r.bundle)
        left = left - n
      end
      spent = spent + bundles * per
    end
  end
  gen = gen + 1
  watch = { before = before, money = money, short = short, gen = gen }
  if spent > 0 then
    local mine = gen
    C_Timer.After(WAIT, function() if watch and watch.gen == mine then finish(true) end end)
    finish(false) -- already counted (some clients update at once)
  else
    finish(true)
  end
  return spent
end

-- The button --------------------------------------------------------------------------
local btn
local function tooltip(self)
  local rows, total = V.Offer(V.RouteNeeds())
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:SetText("Buy route materials")
  GameTooltip:AddLine("What the next steps of your routes still need from this vendor (minus your bags and bank):", 1, 1, 1, true)
  for _, r in ipairs(rows) do
    local all = r.limited and r.units / r.bundle >= r.limited
    local name = UI.ItemName(r.item) .. (all and " |cff999999(all the vendor has)|r" or "")
    GameTooltip:AddDoubleLine("  " .. r.units .. " " .. name, UI.Money(r.cost), 1, 1, 1, 1, 1, 1)
  end
  GameTooltip:AddDoubleLine("Total", UI.Money(total), 1, 0.82, 0, 1, 0.82, 0)
  if GetMoney and GetMoney() < total then
    GameTooltip:AddLine("You don't have enough money: it buys what it can, in this order.", 1, 0.5, 0.25, true)
  end
  GameTooltip:Show()
end

function V.Update()
  local open = MerchantFrame and MerchantFrame:IsShown()
  local rows, total = {}, 0
  if open then rows, total = V.Offer(V.RouteNeeds()) end
  if #rows == 0 then
    if btn then btn:Hide() end
    return
  end
  if not btn then
    btn = CreateFrame("Button", "SkillRouteVendorButton", UIParent, "UIPanelButtonTemplate")
    btn:SetSize(210, 24)
    btn:SetFrameStrata("MEDIUM"); btn:SetToplevel(true) -- free-standing: same rules as our windows
    btn:SetScript("OnClick", function() V.Buy() end)
    btn:SetScript("OnEnter", tooltip)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    btn:Hide() -- new frames start shown: shown (and raised) below
  end
  btn:ClearAllPoints()
  btn:SetPoint("BOTTOMRIGHT", MerchantFrame, "TOPRIGHT", 0, 2) -- docked above the vendor window
  btn:SetText("Buy route mats: " .. UI.Money(total))
  if not btn:IsShown() then btn:Show(); btn:Raise() end
end

local f = CreateFrame("Frame")
for _, ev in ipairs({ "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED", "BAG_UPDATE_DELAYED" }) do
  pcall(f.RegisterEvent, f, ev)
end
local pending = false
f:SetScript("OnEvent", function(_, ev)
  if ev == "MERCHANT_CLOSED" then
    if btn then btn:Hide() end
    return
  end
  if ev == "BAG_UPDATE_DELAYED" and watch then V.CheckArrivals() end
  if ev == "BAG_UPDATE_DELAYED" and not (btn and btn:IsShown()) then return end
  if pending then return end
  pending = true -- updates come in bursts (a purchase fires several): once, a moment later
  C_Timer.After(0.2, function()
    pending = false
    local ok, err = pcall(V.Update)
    if not ok then Core.ReportError("vendor button", err) end
  end)
end)
