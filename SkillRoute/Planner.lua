-- Route planner. Pure logic: no WoW API calls, so it can be tested outside the game
-- (tests/test_planner.lua). Core.lua supplies prices, known recipes and trainer data.
local ns = select(2, ...) or SkillRouteTestNS
local Planner = {}
ns.Planner = Planner

local floor, ceil, huge = math.floor, math.ceil, math.huge

-- How close (fraction) another recipe must be before we keep using the same recipe
-- instead of switching. Avoids routes that flip A,B,A,B over near-equal costs.
local STICKY_DEFAULT = 0.03
-- The step you're on (ctx.current: the first craft step shown last time) keeps its recipe
-- up to where it was shown ending unless another is this much cheaper per point; so does
-- the step shown after it (ctx.current.next), from there to where it was shown ending. Prices
-- seen while you browse or buy move a little; that shouldn't send you to a new recipe
-- after you've bought for this one.
local COMMIT = 0.10
local CAP_STEP = 75   -- Apprentice/Journeyman/Expert/Artisan caps: 75, 150, 225
local PER_CRAFT = 1   -- copper; all else equal, fewer crafts win
local QUEST_COST = 10000 -- copper (1g): what learning a recipe from a quest counts as
local GAP_COST = 1e9  -- per skill point with no usable recipe: filling a gap always wins

-- Classic skill-up chance: orange always, then falls linearly from yellow to grey.
-- bonus = extra chance on a failed roll (Forever's "Working Overtime" talent).
function Planner.Chance(r, s, bonus)
  if s >= r.g then return 0 end
  local p = 1
  if s >= r.y and r.g > r.y then p = (r.g - s) / (r.g - r.y) end
  return p + (1 - p) * (bonus or 0)
end

-- Colour of a recipe at skill s, using the same thresholds the game uses
-- (green starts halfway between yellow and grey).
function Planner.Color(r, s)
  if s >= r.g then return "grey" end
  if s < r.y then return "orange" end
  if s < floor((r.y + r.g) / 2) then return "yellow" end
  return "green"
end

-- Skill at which the recipe can first be used, or nil if not obtainable through
-- this plan. ctx.known: learned; ctx.trainer: seen in this client's trainer window
-- (wins over the data file); src "T": trainer recipe per Wowhead, with learn level;
-- a vendor pattern this plan buys (ctx.unlocked["p:<spell>"]).
function Planner.LearnAt(spell, r, ctx)
  if ctx.known[spell] or r.src == "a" then return 0, "known" end
  -- a specialisation recipe: only with that spec (ctx.hasSpec; none given = no spec)
  if r.spec and not (ctx.hasSpec and ctx.hasSpec(r.spec)) then return nil end
  local t = ctx.trainer[spell]
  if t then return t.req or 0, "trainer" end
  if r.src == "T" then return r.learn or r.y, "trainer" end
  if r.src == "t" then return r.y, "trainer?" end -- unconfirmed: never earlier than yellow
  -- taught by a quest whose giver serves your faction (ctx.questOK; all when not given)
  if r.src == "q" and (not ctx.questOK or ctx.questOK[spell]) then return r.learn or r.y, "quest" end
  if ctx.unlocked and ctx.unlocked["p:" .. spell] then return r.learn or r.y, "pattern" end
  return nil
end

-- Reputation: r.rep = {patternItem, factionID, rank, ...} for pattern items that
-- need it (rank 0-7: 4 Friendly, 5 Honored, 6 Revered, 7 Exalted).
-- ctx.standing(factionID) -> your rank 0-7, or nil if unknown.
function Planner.RepNeed(r, item)
  local rep = r.rep
  if not rep then return nil end
  for i = 1, #rep, 3 do
    if rep[i] == item then return rep[i + 1], rep[i + 2] end
  end
end

function Planner.RepOK(ctx, r, item)
  local faction, rank = Planner.RepNeed(r, item)
  if not faction then return true end
  local mine = ctx.standing and ctx.standing(faction)
  return mine ~= nil and mine >= rank, faction, rank
end

local function hasTool(ctx, key)
  if not ctx.tools then return true end -- no tool data: don't block anything
  return ctx.hasTool and ctx.hasTool(key) or false
end

-- A recipe of this profession, or one of your other professions' known recipes that
-- makes something this one uses (ctx.otherRecipes: Mining's bars, Tailoring's bolts...).
local function recipeOf(ctx, spell)
  return ctx.recipes[spell] or (ctx.otherRecipes and ctx.otherRecipes[spell])
end
Planner.RecipeOf = recipeOf

-- Unit prices. ctx.price(itemID) -> copper, estimated? (nil if unknown).
-- An item we can craft right now (e.g. bolts of cloth) costs min(buy, craft), also
-- with another profession you have (bars you can smelt).
local function makePricer(ctx)
  local memo, busy = {}, {}
  local producers = {}
  for spell, r in pairs(ctx.recipes) do
    if r.out and (ctx.known[spell] or r.src == "a") then
      producers[r.out] = producers[r.out] or {}
      table.insert(producers[r.out], spell)
    end
  end
  for spell, r in pairs(ctx.otherRecipes or {}) do -- already known: Core passes only those
    if r.out and r.r then
      producers[r.out] = producers[r.out] or {}
      table.insert(producers[r.out], spell)
    end
  end
  local unit
  local function craftCost(spell)
    local r = recipeOf(ctx, spell)
    local total, est = 0, false
    for i = 1, #r.r, 2 do
      local p, e = unit(r.r[i])
      if not p then return nil end
      total = total + p * r.r[i + 1]
      est = est or e
    end
    return total / (r.outN or 1), est
  end
  unit = function(item)
    local m = memo[item]
    if m then return m.p, m.est, m.via end
    if busy[item] then return nil end -- recipe cycle
    busy[item] = true
    local p, est = ctx.price(item)
    local via
    for _, spell in ipairs(producers[item] or {}) do
      local c, e = craftCost(spell)
      if c and (not p or c < p) then p, est, via = c, e, spell end
    end
    busy[item] = nil
    memo[item] = { p = p, est = est, via = via }
    return p, est, via
  end
  return unit
end

-- Reagent cost of one craft, or nil if a reagent has no price.
local function reagentCost(r, unit)
  local c, est = 0, false
  for i = 1, #r.r, 2 do
    local p, e = unit(r.r[i])
    if not p then return nil end
    c = c + p * r.r[i + 1]
    est = est or e
  end
  return c, est
end

-- What selling one craft's items on the AH brings back (only with the resale setting on):
-- the share you expect to sell, at the AH price after the house's cut (ctx.ahCut: 5% at
-- your faction's AH, 15% at a neutral one), minus the deposit lost on the share that doesn't
-- sell (ctx.deposit: a share of the item's vendor price, by house and listing time). The
-- deposit is an expected loss, not paid in full: a sold item gets it back. nil: nothing
-- back (no trusted price, or the deposit eats it: then you'd not list it).
local function resaleBack(ctx, r)
  if not (ctx.resale and ctx.resale > 0 and r.out) then return nil end
  local v, est = ctx.price(r.out)
  if not v or est then return nil end
  local n = r.outN or 1
  local back = ctx.resale * (1 - (ctx.ahCut or 0.05)) * v * n
  local it = ctx.items and ctx.items[r.out]
  if it and it[2] and ctx.deposit then back = back - (1 - ctx.resale) * ctx.deposit * it[2] * n end
  if back <= 0 then return nil end
  return back
end
Planner.ResaleBack = resaleBack

-- Cost of one craft = what you pay for its reagents. Vendor resale is NOT
-- subtracted: on Forever it often covers the mats, which made long grinds look
-- free. Only an intermediate the route consumes later (e.g. bolts of cloth) is
-- credited, at what it would otherwise cost, scaled by credit[item] (the share
-- of produced units the route really uses).
local function craftCostFn(ctx, unit, credit)
  local memo = {}
  return function(spell)
    local m = memo[spell]
    if m then return m.c, m.est end
    local r = ctx.recipes[spell]
    local c, est = reagentCost(r, unit)
    if not c then memo[spell] = {}; return nil end
    local share = r.out and credit[r.out]
    if share and share > 0 then
      local v = unit(r.out)
      if v then c = c - share * v * (r.outN or 1) end
    else
      local back = resaleBack(ctx, r) -- optional: sell the product on the AH
      if back then c = c - back end
    end
    -- floor: a recipe that pays for itself counts as nearly free, never as profit
    -- (profit per point would grow as the skill-up chance falls)
    if c < PER_CRAFT then c = PER_CRAFT end
    memo[spell] = { c = c, est = est }
    return c, est
  end
end

--[[ One-time unlocks: things bought once that make recipes usable.
  "p:<spell>"  a vendor pattern, no cooldown, reputation requirement met
  "t:<tool>"   a tool you keep in your bags (rod, hammer, spanner); bought, or
               crafted once by this profession from the skill its recipe allows ]]
local function findUnlocks(ctx, unit)
  local all = {}
  if not ctx.noPatterns then
    for spell, r in pairs(ctx.recipes) do
      -- Vendor patterns at their vendor price, and any pattern (drops too) that
      -- Auctionator has seen on the auction house. Never on an estimated price:
      -- untradeable patterns have no AH price, so they never show up here.
      if r.pat and not ctx.known[spell] and not r.cd
         and not (r.spec and not (ctx.hasSpec and ctx.hasSpec(r.spec))) then -- no spec: pattern useless
        local isVendor = r.from and r.from:find("Vendor")
        local best, bestItem, bestVia, bestInfo
        for _, it in ipairs(r.pat) do
          local own = ctx.ownedPatterns and ctx.ownedPatterns[it]
          local fav = ctx.favorOf and ctx.favorOf(it) -- { Favor, reputation rank needed }
          if own and Planner.RepOK(ctx, r, it) then
            -- you already have it (bags, bank or an alt): free, nothing to buy
            if not best or best > 0 then best, bestItem, bestVia, bestInfo = 0, it, "owned", { where = own } end
          elseif fav then
            -- Merchant's Favor only: never gold, never the AH (it binds when picked up).
            -- No gold cost; it spends Favor, and may need reputation with your side's
            -- trade faction. The unlock search keeps to your balance (see Planner.Plan).
            if not best then
              local repLow = fav[2] > 0 and (ctx.favorStanding or 0) < fav[2]
              best, bestItem, bestVia = 0, it, "favor"
              bestInfo = { favor = fav[1], rank = fav[2], repLow = repLow or nil }
            end
          elseif Planner.RepOK(ctx, r, it) then
            -- Can a vendor of YOUR faction sell it? A vendor you visited: yes. Else the
            -- vendor lists (Classic data): only if one serves your faction. Not listed
            -- (new in Forever): allowed, flagged unverified.
            local pv = ctx.patternVendors and ctx.patternVendors[it]
            local vendorOK, info = isVendor, nil
            if isVendor and not (ctx.vendorSeen and ctx.vendorSeen(it)) and ctx.faction then
              if pv then
                vendorOK = pv[1]:find(ctx.faction, 1, true) ~= nil
                info = { names = ctx.faction == "A" and pv[2] or pv[3] }
              else
                info = { unverified = true }
              end
            end
            local v = vendorOK and ctx.items[it] and ctx.items[it][3] or nil
            -- the AH price itself (ctx.ahPrice), not "cheaper of AH and vendor": a vendor
            -- price the faction check rejected mustn't come back as an AH sighting
            local ah, est
            if ctx.ahPrice then ah, est = ctx.ahPrice(it), false else ah, est = ctx.price(it) end
            -- a one-off listing: only trust a recent sighting (ctx.ahFresh), not an old price
            if ah and ctx.ahFresh and not ctx.ahFresh(it) then ah = nil end
            if est or ah == v then ah = nil end -- estimate, or just the vendor price echoed back
            local p, via
            if v and (not ah or v <= ah) then p, via = v, "vendor" elseif ah then p, via = ah, "ah" end
            if p and (not best or p < best) then
              best, bestItem, bestVia, bestInfo = p, it, via, via == "vendor" and info or nil
            end
          end
        end
        if best then
          all["p:" .. spell] = { kind = "pattern", spell = spell, price = best, item = bestItem, from = 0,
                                 name = r.n, via = bestVia, owned = bestInfo and bestInfo.where or nil,
                                 vendorNames = bestInfo and bestInfo.names ~= "" and bestInfo.names or nil,
                                 unverified = bestInfo and bestInfo.unverified or nil,
                                 favor = bestInfo and bestInfo.favor or nil, rank = bestInfo and bestInfo.rank or nil,
                                 repLow = bestInfo and bestInfo.repLow or nil }
        end
      end
    end
  end
  if ctx.tools then
    local needed = {}
    for _, r in pairs(ctx.recipes) do
      for _, t in ipairs(r.tool or {}) do needed[t] = true end
    end
    for t in pairs(needed) do
      local def = ctx.tools[t]
      if def and not hasTool(ctx, t) then
        local opt
        for _, it in ipairs(def[2]) do -- buy (vendor or AH)
          local p = ctx.price(it)
          if p and (not opt or p < opt.price) then opt = { price = p, item = it, from = 0 } end
        end
        local isTool = {}
        for _, it in ipairs(def[2]) do isTool[it] = true end
        for spell, r in pairs(ctx.recipes) do -- or craft it with this profession
          if r.out and isTool[r.out] and not r.cd then
            local learnAt, how = Planner.LearnAt(spell, r, { known = ctx.known, trainer = ctx.trainer })
            local ok = learnAt ~= nil
            for _, t2 in ipairs(r.tool or {}) do ok = ok and hasTool(ctx, t2) end
            local c = ok and reagentCost(r, unit)
            if c and (not opt or c < opt.price) then
              opt = { price = c, item = r.out, from = learnAt, craftSpell = spell,
                      learnHow = how ~= "known" and how or nil,
                      learnCost = (ctx.trainer[spell] and ctx.trainer[spell].cost) or r.tc }
            end
          end
        end
        if opt then
          opt.kind, opt.tool, opt.name = "tool", t, def[1]
          all["t:" .. t] = opt
        end
      end
    end
  end
  return all
end

-- Can this recipe be used under ctx.unlocked? Returns learnAt, how, missingKey:
-- missingKey = the unlock(s) still to buy, joined with "+" (e.g. a formula AND the
-- rod it needs: "p:20015+t:377"); nil = usable now. Returns nil if a requirement
-- can't be obtained at all.
local function requirements(spell, r, ctx, all)
  local learnAt, how = Planner.LearnAt(spell, r, ctx)
  local missing
  if not learnAt then
    local key = "p:" .. spell
    if not all[key] then return nil end
    learnAt, how, missing = r.learn or r.y, "pattern", { key }
  end
  for _, t in ipairs(r.tool or {}) do
    if not hasTool(ctx, t) then
      local key = "t:" .. t
      local u = ctx.unlocked[key] or all[key]
      if not u then return nil end
      if u.from > learnAt then learnAt = u.from end
      if not ctx.unlocked[key] then
        missing = missing or {}
        missing[#missing + 1] = key
      end
    end
  end
  if missing then
    table.sort(missing)
    missing = table.concat(missing, "+")
  end
  return learnAt, how, missing
end

-- Parts and total price of a (possibly combined) unlock key.
local function keyParts(key)
  local parts = {}
  for part in key:gmatch("[^+]+") do parts[#parts + 1] = part end
  return parts
end
local function keyPrice(all, key)
  local p = 0
  for _, part in ipairs(keyParts(key)) do p = p + all[part].price end
  return p
end

local function copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end

-- Plan, then lower the credit of any intermediate the route over-produces, and
-- plan again. Credits only go down, so this settles in a few passes.
local function creditPlan(ctx, credit)
  local plan
  for _ = 1, 4 do
    plan = Planner.PlanOnce(ctx, credit)
    local changed = false
    for item, made in pairs(plan.made) do
      local used = made - (plan.leftover[item] or 0)
      local share = made > 0 and used / made or 0
      if (credit[item] or 0) > share + 0.01 then credit[item] = share; changed = true end
    end
    if not changed then break end
  end
  return plan
end

local function routeTotal(plan, chosen)
  local t = plan.expected + plan.gapPoints * GAP_COST
  for _, u in pairs(chosen) do t = t + u.price end
  return t
end

--[[ ctx = {
  recipes, items, tools -- from Data.lua (tools optional)
  skill, target         -- current skill, wanted skill
  known   = {[spell]=true}
  trainer = {[spell]={req=, cost=}}
  price   = function(itemID) -> copper|nil, isEstimate
  have    = function(itemID) -> count       (optional)
  haveAlts = function(itemID) -> count on your other characters (optional)
  hasTool = function(toolKey) -> bool       (optional)
  craftValue = copper per craft for your time (optional; affects the choice, not the total)
  resale = 0..1, share of the AH price crafted items are expected to sell for (optional)
  z = safety margin in standard deviations for the shopping list (optional, 0 = expected)
  avoidMats = {[itemID]=true}               (optional; recipes using these are left out)
  skip = {[spell]=true}                     (optional; recipes you marked unavailable)
  ahFresh = function(item) -> bool          (optional; pattern seen on the AH recently?)
  faction = "A" | "H", patternVendors = Data.patternVendors, vendorSeen = function(item) -> bool
                                            (optional; vendor patterns only from your faction's vendors)
  maxSkill = current cap (e.g. 225)         (optional; steps split only at caps not yet trained)
  bonus   = 0..1                            (optional)
  fixedUnlocks = {[key]=true}  reuse an earlier choice instead of searching
} ]]
function Planner.Plan(ctx)
  local all = findUnlocks(ctx, makePricer(ctx))
  local credit = {}
  if ctx.noCredit then -- tests
    return Planner.PlanOnce(setmetatable({ unlocked = {}, all = all }, { __index = ctx }), credit)
  end
  -- Intermediates: items some usable or unlockable recipe uses as reagent.
  for spell, r in pairs(ctx.recipes) do
    local _, how = Planner.LearnAt(spell, r, ctx)
    -- quest recipes are a last resort (QUEST_COST): seeding their reagents would only
    -- steer the starting guess (Mooncloth Boots made Tailoring's route worse)
    if all["p:" .. spell] or (how and how ~= "quest") then
      for i = 1, #r.r, 2 do credit[r.r[i]] = 1 end
    end
  end
  -- Trainer fees of recipes you don't know yet are one-time costs. Spread each fee
  -- over the points the recipe can cover (first guess), then over the points the route
  -- really uses it for, re-planning twice: a 40s recipe isn't learned for 1 point.
  local surcharge, fees, questFee = {}, {}, {}
  if not ctx.ignoreFees then
    for spell, r in pairs(ctx.recipes) do
      local learnAt, how = Planner.LearnAt(spell, r, ctx)
      local fee = (ctx.trainer[spell] and ctx.trainer[spell].cost) or r.tc
      -- a quest isn't free: time, and sometimes materials the data doesn't list. It
      -- counts as QUEST_COST when choosing, never in what you spend.
      if how == "quest" then fee, questFee[spell] = QUEST_COST, true end
      if learnAt and how ~= "known" and how ~= "pattern" and fee and fee > 0 then
        fees[spell] = fee
        local span = math.min(r.g, ctx.target) - math.max(learnAt, ctx.skill)
        if span > 0 then surcharge[spell] = fee / span end
      end
    end
  end
  local function run(set, cr)
    return creditPlan(setmetatable({ unlocked = set, all = all, surcharge = surcharge }, { __index = ctx }), cr)
  end

  local chosen, plan = {}
  local favorWanted -- Favor patterns that would save gold but can't be had now (set below)
  if ctx.fixedUnlocks then
    for key in pairs(ctx.fixedUnlocks) do chosen[key] = all[key] end
    plan = run(chosen, credit)
    -- one the route no longer uses (its recipe went grey as you skilled up): off the list
    local pruned, dropped = {}, false
    for key, u in pairs(chosen) do
      if plan.usedUnlocks[key] then pruned[key] = u else dropped = true end
    end
    if dropped then chosen, plan = pruned, run(pruned, copy(credit)) end
  else
    -- Greedy: try the unlock whose estimated saving minus price is largest; keep it
    -- only if a full re-plan confirms the total (unlock prices included) drops.
    plan = run(chosen, credit)
    local rejected, tries = {}, 0
    -- Favor patterns: within your balance, and only with the reputation they need. One
    -- that would save gold but can't be had now is remembered (plan.favorWanted).
    favorWanted = {}
    local function favorSpent(set)
      local n = 0
      for key in pairs(set) do n = n + ((all[key] and all[key].favor) or 0) end
      return n
    end
    local function favorBlock(key)
      local need, rep = 0, false
      for _, part in ipairs(keyParts(key)) do
        local u = all[part]
        if u and u.favor then need = need + u.favor; rep = rep or u.repLow end
      end
      if need == 0 then return nil end
      if rep then return "rep" end
      if favorSpent(chosen) + need > (ctx.favorBudget or 0) then return "favor" end
    end
    while tries < 16 do
      local bestKey, bestGain
      for key, sav in pairs(plan.savings) do
        local gain = sav - keyPrice(all, key)
        if gain > 0 and not chosen[key] and not rejected[key] and (not bestGain or gain > bestGain) then
          local why = favorBlock(key)
          if why then
            rejected[key] = true
            for _, part in ipairs(keyParts(key)) do
              if all[part] and all[part].favor then favorWanted[part] = { why = why, saves = gain } end
            end
          else
            bestKey, bestGain = key, gain
          end
        end
      end
      if not bestKey then break end
      tries = tries + 1
      local trial = copy(chosen)
      local parts = keyParts(bestKey)
      for _, part in ipairs(parts) do trial[part] = all[part] end
      local cr = copy(credit)
      local tp = run(trial, cr)
      local before, after = routeTotal(plan, chosen), routeTotal(tp, trial)
      if after < before - 1 then
        for _, part in ipairs(parts) do all[part].saves = before - after end
        chosen, plan, credit = trial, tp, cr
      else
        rejected[bestKey] = true
      end
    end
    -- Drop unlocks a later purchase made unnecessary.
    local pruned, dropped = {}, false
    for key, u in pairs(chosen) do
      if plan.usedUnlocks[key] then pruned[key] = u else dropped = true end
    end
    if dropped then chosen, plan = pruned, run(pruned, copy(credit)) end
    -- Greedy order can lock in an unlock that a cheaper route makes worse (a pattern
    -- bought early pushed out a cheaper recipe). Try dropping each one; keep a drop
    -- when the full route (unlock prices included) gets cheaper. Bounded passes.
    -- Favor patterns cost no gold, so the greedy grabs them early; a set of them can
    -- leave the route dearer than none at all (dropping one alone doesn't help). Try
    -- without any of them, once.
    do
      local trial, any = copy(chosen), false
      for key, u in pairs(chosen) do if u.favor then trial[key] = nil; any = true end end
      if any then
        local cr = copy(credit)
        local tp = run(trial, cr)
        if routeTotal(tp, trial) < routeTotal(plan, chosen) - 1 then
          chosen, plan, credit = trial, tp, cr
          tries = tries + 1
        end
      end
    end
    for _ = 1, 3 do
      local improved = false
      local keys = {}
      for key in pairs(chosen) do keys[#keys + 1] = key end
      table.sort(keys) -- fixed order: same result every time
      for _, key in ipairs(keys) do
        local trial = copy(chosen)
        trial[key] = nil
        local cr = copy(credit)
        local tp = run(trial, cr)
        if routeTotal(tp, trial) < routeTotal(plan, chosen) - 1 then
          chosen, plan, credit, improved = trial, tp, cr, true
          tries = tries + 1
        end
      end
      if not improved then break end
    end
    plan.unlockTries = tries
  end

  -- refine the fee spreading on the route actually chosen
  if next(fees) then
    for _ = 1, 2 do
      local points = {}
      for _, st in ipairs(plan.steps) do
        if st.spell and fees[st.spell] then points[st.spell] = (points[st.spell] or 0) + (st.to - st.from) end
      end
      local changed = false
      for spell, n in pairs(points) do
        local v = fees[spell] / n
        if math.abs((surcharge[spell] or 0) - v) > 0.5 then surcharge[spell] = v; changed = true end
      end
      if not changed then break end
      plan = run(chosen, copy(credit))
    end
  end
  plan.fees = 0
  local seen = {}
  for _, st in ipairs(plan.steps) do
    if st.spell and fees[st.spell] and not seen[st.spell] and not questFee[st.spell] then
      seen[st.spell] = true
      plan.fees = plan.fees + fees[st.spell]
    end
  end

  -- Bought patterns and tools go on the shopping list and into the total; tools
  -- crafted by this profession are added to the crafts (Planner.Shopping).
  plan.unlocks = chosen
  plan.favorWanted = favorWanted -- after the last re-plan, which makes a new plan object
  for key, u in pairs(chosen) do
    if not u.craftSpell and u.via ~= "owned" then
      local it = ctx.items[u.item]
      table.insert(plan.shopping.buy, 1, { item = u.item, name = it and it[1] or u.name, need = 1, expected = 1, have = 0,
        buy = 1, price = u.price, vendor = u.via ~= "ah" and u.via ~= "favor" and it and it[3] ~= nil, pattern = u.kind == "pattern",
        ah = u.via == "ah", favor = u.via == "favor" and u.favor or nil,
        tool = u.kind == "tool" })
      plan.total = plan.total + u.price
    end
    if u.saves and u.saves < GAP_COST / 2 then u.savesShown = u.saves end
  end
  return plan
end

function Planner.PlanOnce(ctx, credit)
  local recipes, from, to, all = ctx.recipes, ctx.skill, ctx.target, ctx.all or {}
  local unit = makePricer(ctx)
  local costOf = craftCostFn(ctx, unit, credit)

  -- Candidates: usable recipes not grey at our skill. Probes: recipes one unlock
  -- away; never chosen here, we only measure what that unlock would save.
  local cands, probes, unpriced, unpricedItems = {}, {}, 0, {}
  local perCraft = ctx.craftValue or 0     -- your time per craft (copper), choice only
  local sur = ctx.surcharge or {}          -- trainer fee per point
  local avoid = ctx.avoidMats
  local function usesAvoided(r)
    if not avoid then return false end
    for i = 1, #r.r, 2 do if avoid[r.r[i]] then return true end end
    return false
  end
  for spell, r in pairs(recipes) do
    if r.g > from and not r.cd and not usesAvoided(r) and not (ctx.skip and ctx.skip[spell]) then
      -- cooldown recipes can't be ground; skipped = you marked it unavailable
      local learnAt, how, missing = requirements(spell, r, ctx, all)
      if learnAt and learnAt < to then
        local c, est = costOf(spell)
        if not c then
          if not missing then -- skipped, not guessed; which reagents had no price
            unpriced = unpriced + 1
            for i = 1, #r.r, 2 do
              if not unit(r.r[i]) then unpricedItems[r.r[i]] = true end
            end
          end
        elseif missing then
          probes[#probes + 1] = { key = missing, r = r, learnAt = learnAt, cost = c, spell = spell }
        else
          cands[#cands + 1] = { spell = spell, r = r, learnAt = learnAt, how = how, cost = c, est = est,
                                gross = reagentCost(r, unit) or c }
        end
      end
    end
  end

  -- Backward DP over skill points: best[s] = expected cost from s to target.
  -- Each point is independent, so the cheapest expected cost per point is optimal.
  local best, pick, alt, savings = {}, {}, {}, {}
  best[to] = 0
  local cur = ctx.current
  local curK, curOwnCost, nxtK
  local nxt = cur and cur.next
  if cur and cur.spell and cur.to then
    for k = 1, #cands do
      if cands[k].spell == cur.spell then curK = k end
      if nxt and nxt.to and cands[k].spell == nxt.spell then nxtK = k end
    end
  end
  -- the recipe held at skill s (the step you're on, then the one shown after it), or nil
  local function heldAt(s)
    if not cur or not cur.to then return nil end
    if s < cur.to then return curK end
    if nxt and nxt.to and s < nxt.to then return nxtK end
  end
  if curK and ctx.have then
    -- Materials you hold for the step you're on are already paid for: when deciding
    -- whether to leave the step, its cost per craft leaves out what your stock covers
    -- for the crafts left in it (you may have bought them for this step).
    local c = cands[curK]
    local crafts = 0
    for s = from, math.min(cur.to, to) - 1 do
      local p = Planner.Chance(c.r, s, ctx.bonus)
      if p > 0 then crafts = crafts + 1 / p end
    end
    if crafts > 0 then
      local paid = 0
      for i = 1, #c.r.r, 2 do
        local item, n = c.r.r[i], c.r.r[i + 1]
        local p = unit(item)
        local held = ctx.have(item) or 0
        if p and held > 0 then paid = paid + p * math.min(n, held / crafts) end
      end
      curOwnCost = math.max(PER_CRAFT, c.cost - paid)
    end
  end
  for s = to - 1, from, -1 do
    local bestC, bestK, secondC, secondK = huge, nil, huge, nil
    local nextK = pick[s + 1]
    local stickyC, curC, curCmp
    local holdK = heldAt(s)
    for k = 1, #cands do
      local c = cands[k]
      if c.learnAt <= s then
        local p = Planner.Chance(c.r, s, ctx.bonus)
        if p > 0 then
          local v = (c.cost + perCraft) / p + (sur[c.spell] or 0)
          if k == nextK then stickyC = v end
          if k == holdK then
            curC = v
            curCmp = (k == curK and s < cur.to and curOwnCost) and (curOwnCost + perCraft) / p + (sur[c.spell] or 0) or v
          end
          if v < bestC then
            secondC, secondK = bestC, bestK
            bestC, bestK = v, k
          elseif v < secondC then
            secondC, secondK = v, k
          end
        end
      end
    end
    if stickyC and bestK ~= nextK and stickyC <= bestC * (1 + (ctx.sticky or STICKY_DEFAULT)) then
      secondC, secondK = bestC, bestK
      bestC, bestK = stickyC, nextK
    end
    -- The challenger is weighed at the materials you'd pay for it now: an intermediate
    -- credited for a later recipe (Cured Heavy Hide for gloves 20 points on) counts as
    -- nearly free, which would beat the step you're on every time.
    local chalC = bestC
    if curC and bestK and bestK ~= holdK then
      local b = cands[bestK]
      if b.gross > b.cost then
        local p = Planner.Chance(b.r, s, ctx.bonus)
        chalC = math.max(bestC, (b.gross + perCraft) / p + (sur[b.spell] or 0))
      end
    end
    if curC and bestK ~= holdK and curCmp <= chalC * (1 + COMMIT) then
      secondC, secondK = bestC, bestK
      bestC, bestK = curC, holdK
    end
    if bestK then
      pick[s], best[s] = bestK, bestC + best[s + 1]
      alt[s] = secondK and { k = secondK, c = secondC } or nil
    else
      best[s] = best[s + 1] -- gap: no usable recipe at this skill
    end
    -- What each unlock would save at this point (exact for this DP).
    if #probes > 0 then
      local cur, low = bestK and bestC or GAP_COST, {}
      for _, pr in ipairs(probes) do
        if pr.learnAt <= s then
          local p = Planner.Chance(pr.r, s, ctx.bonus)
          if p > 0 then
            local v = (pr.cost + perCraft) / p
            if v < cur and (not low[pr.key] or v < low[pr.key]) then low[pr.key] = v end
          end
        end
      end
      for key, v in pairs(low) do savings[key] = (savings[key] or 0) + cur - v end
    end
  end

  -- Why this recipe beat the next best at the step's first point: the gold gap per point
  -- (materials after crediting/resale, plus trainer fees spread over the points), and what
  -- decided it when it wasn't simply cheaper materials:
  --   reliable: dearer per craft, but fewer crafts per point;  feeds: what it makes is used
  --   later (credited);  resale: your resale setting;  fee: the other needs a trainer fee;
  --   time: your craft's-time setting;  sticky: kept the next step's recipe (within 3%);
  --   started: the step you're on, kept (within 10%).
  local function whyThis(c, ca, s)
    local po, pa = Planner.Chance(c.r, s, ctx.bonus), Planner.Chance(ca.r, s, ctx.bonus)
    local gro, gra = reagentCost(c.r, unit) or c.cost, reagentCost(ca.r, unit) or ca.cost
    local go, ga = gro / po, gra / pa       -- materials per point, before credit/resale
    local no, na = c.cost / po, ca.cost / pa -- after credit/resale
    local so, sa = sur[c.spell] or 0, sur[ca.spell] or 0
    local to_ = (c.cost + perCraft) / po + so  -- what the planner compared
    local ta = (ca.cost + perCraft) / pa + sa
    local eps = 1e-9
    local because
    if to_ > ta + eps then
      local h = heldAt(s)
      because = (h and cands[h] and cands[h].spell == c.spell) and "started" -- the step you're on or the next shown, within 10%
                or "sticky"                   -- kept the next step's recipe, within 3%
    elseif no + so > na + sa + eps then
      because = "time"                        -- dearer in gold: your craft's-time setting won it
    elseif no > na + eps then
      because = "fee"                         -- dearer before fees: the other's trainer fee
    elseif go > ga + eps then
      because = (c.r.out and (credit[c.r.out] or 0) > 0) and "feeds" or (ctx.resale and ctx.resale > 0) and "resale" or nil
    elseif gro > gra + eps then
      because = "reliable"                    -- dearer per craft, fewer crafts per point
    end
    return { name = ca.r.n, perPoint = na + sa, gap = (na + sa) - (no + so), because = because,
             craftsOurs = 1 / po, craftsAlt = 1 / pa }
  end

  -- Group consecutive points into steps.
  local steps, gaps, gapPoints, usedUnlocks = {}, {}, 0, {}
  local s = from
  while s < to do
    local k = pick[s]
    if not k then
      local e = s
      while e < to and not pick[e] do e = e + 1 end
      gaps[#gaps + 1] = { from = s, to = e, patterns = Planner.PatternsFor(ctx, s) }
      gapPoints = gapPoints + (e - s)
      steps[#steps + 1] = { gap = true, from = s, to = e }
      s = e
    else
      local c = cands[k]
      local e, crafts, var = s, 0, 0
      repeat -- stop at rank caps still to train, so "train the next rank" falls between steps
        local p = Planner.Chance(c.r, e, ctx.bonus)
        crafts = crafts + 1 / p
        var = var + (1 - p) / (p * p) -- crafts for one point: geometric, variance (1-p)/p^2
        e = e + 1
      until e >= to or pick[e] ~= k or (e % CAP_STEP == 0 and e >= (ctx.maxSkill or 0))
      local a = alt[s]
      local pkey = "p:" .. c.spell
      if c.how == "pattern" then usedUnlocks[pkey] = true end
      local tools
      for _, t in ipairs(c.r.tool or {}) do
        local u = ctx.unlocked["t:" .. t]
        if u then
          usedUnlocks["t:" .. t] = true
          tools = tools or {}
          tools[#tools + 1] = u
        end
      end
      local learnCost
      if c.how == "pattern" then learnCost = ctx.unlocked[pkey].price
      else learnCost = (ctx.trainer[c.spell] and ctx.trainer[c.spell].cost) or c.r.tc end
      steps[#steps + 1] = {
        spell = c.spell, name = c.r.n, from = s, to = e, crafts = crafts, var = var,
        cost = ((ctx.resale and ctx.resale > 0) and (reagentCost(c.r, unit) or c.cost) or c.cost) * crafts,
        perCraft = c.cost, est = c.est,
        learn = (c.how ~= "known") and c.how or nil, learnCost = learnCost,
        unlock = c.how == "pattern" and ctx.unlocked[pkey] or nil, tools = tools,
        color = Planner.Color(c.r, s),
        vendorBack = c.r.out and ctx.items[c.r.out] and ctx.items[c.r.out][2] * (c.r.outN or 1) * crafts or 0,
        credited = c.r.out and (credit[c.r.out] or 0) > 0 or false,
        resale = (c.r.out and not ((credit[c.r.out] or 0) > 0)) and (function()
          local back = resaleBack(ctx, c.r)
          return back and back * crafts or nil
        end)() or nil,
        grossCost = (reagentCost(c.r, unit) or 0) * crafts, -- materials, before crediting
        alt = a and { name = cands[a.k].r.n, perPoint = a.c, ours = c.cost / Planner.Chance(c.r, s, ctx.bonus) },
        why = a and whyThis(c, cands[a.k], s) or nil,
        only = not a or nil, -- no other recipe you can get covers these points
      }
      s = e
    end
  end

  -- Tools crafted by this profession: one craft each, unless a step already makes one.
  local extra = {}
  for key in pairs(usedUnlocks) do
    local u = ctx.unlocked[key]
    if u and u.craftSpell then
      local madeBySteps = false
      for _, st in ipairs(steps) do if st.spell and recipes[st.spell].out == u.item then madeBySteps = true end end
      if not madeBySteps then extra[#extra + 1] = u.craftSpell end
    end
  end
  local shopping, total, anyEst, made, leftover = Planner.Shopping(ctx, steps, unit, extra)
  return { steps = steps, gaps = gaps, shopping = shopping, total = total, estimated = anyEst,
           expected = best[from], unpriced = unpriced, unpricedItems = unpricedItems, made = made, leftover = leftover,
           gapPoints = gapPoints, savings = savings, usedUnlocks = usedUnlocks }
end

-- Patterns that would cover a gap at skill s (not known yet), cheapest first.
function Planner.PatternsFor(ctx, s)
  local list = {}
  for spell, r in pairs(ctx.recipes) do
    if r.pat and not ctx.known[spell] and not r.cd and (r.learn or r.y) <= s and s < r.g then
      local bestP, bestItem
      for _, it in ipairs(r.pat) do
        local p = ctx.price(it)
        if p and (not bestP or p < bestP) then bestP, bestItem = p, it end
      end
      local item = bestItem or r.pat[1]
      local ok, faction, rank = Planner.RepOK(ctx, r, item)
      local pv = ctx.patternVendors and ctx.patternVendors[item]
      local otherSide = pv and ctx.faction and not pv[1]:find(ctx.faction, 1, true) and pv[1] or nil
      list[#list + 1] = { spell = spell, name = r.n, item = item, price = bestP, to = r.g,
                          from = r.from, where = r.where, repFaction = not ok and faction or nil, repRank = rank,
                          otherSide = otherSide }
    end
  end
  table.sort(list, function(a, b)
    if (a.price ~= nil) ~= (b.price ~= nil) then return a.price ~= nil end
    if a.price and a.price ~= b.price then return a.price < b.price end
    return a.to > b.to
  end)
  return list
end

-- What to buy. Expected reagent use per step; intermediates we craft cheaper than
-- buying (bolts) are expanded into their reagents; products of earlier steps
-- cover later needs; then what you own is subtracted. Rounded up once, at the end.
-- extra = recipes crafted once up front (tools such as enchanting rods).
-- ctx.z: safety margin. Skill-ups are random, so the crafts a step takes vary (orange
-- steps don't); buying the expected amount runs short about half the time. Each
-- reagent's need is mean + z * standard deviation (z = 1.28: enough 9 times in 10).
function Planner.Shopping(ctx, steps, unit, extra)
  local need, needVar, pool, crafts, made = {}, {}, {}, {}, {}
  -- what you already own of things you'd craft (bars, bolts) is used before making more
  local ownedLeft = {}
  local function owned(item)
    if ownedLeft[item] == nil then
      ownedLeft[item] = (ctx.have and ctx.have(item) or 0) + (ctx.haveAlts and ctx.haveAlts(item) or 0)
    end
    return ownedLeft[item]
  end
  local function add(item, n, depth, v)
    local _, _, via = unit(item)
    if via and depth < 4 then
      local use = math.min(n, owned(item))
      if use > 0 then -- listed as needed and had: nothing to buy or make for that part
        ownedLeft[item] = ownedLeft[item] - use
        need[item] = (need[item] or 0) + use
        if (v or 0) > 0 then v = v * ((n - use) / n) ^ 2 end
        n = n - use
        if n <= 1e-9 then return end
      end
      local r = recipeOf(ctx, via)
      local out = r.outN or 1
      local times, tv = n / out, (v or 0) / (out * out)
      crafts[via] = (crafts[via] or 0) + times
      for i = 1, #r.r, 2 do add(r.r[i], r.r[i + 1] * times, depth + 1, r.r[i + 1] ^ 2 * tv) end
    else
      need[item] = (need[item] or 0) + n
      needVar[item] = (needVar[item] or 0) + (v or 0)
    end
  end
  local toolCraft = {}
  for _, spell in ipairs(extra or {}) do
    local r = ctx.recipes[spell]
    crafts[spell] = (crafts[spell] or 0) + 1
    toolCraft[spell] = true
    for i = 1, #r.r, 2 do add(r.r[i], r.r[i + 1], 0) end
  end
  for _, st in ipairs(steps) do
    if st.spell then
      local r = ctx.recipes[st.spell]
      for i = 1, #r.r, 2 do
        local item, n = r.r[i], r.r[i + 1] * st.crafts
        local fromPool = math.min(pool[item] or 0, n)
        pool[item] = (pool[item] or 0) - fromPool
        if n - fromPool > 0 then add(item, n - fromPool, 0, r.r[i + 1] ^ 2 * (st.var or 0)) end
      end
      if r.out then
        local n = st.crafts * (r.outN or 1)
        pool[r.out] = (pool[r.out] or 0) + n
        made[r.out] = (made[r.out] or 0) + n
      end
    end
  end
  local list, total, anyEst = {}, 0, false
  local z = ctx.z or 0
  for item, n in pairs(need) do
    local expected = ceil(n - 1e-9)
    local want = ceil(n + z * math.sqrt(needVar[item] or 0) - 1e-9)
    local have = ctx.have and ctx.have(item) or 0
    local alts = ctx.haveAlts and ctx.haveAlts(item) or 0
    local buy = want - have - alts
    if buy < 0 then buy = 0 end
    local p, est, kind = ctx.price(item)
    local farm = kind == "farm"
    if p and not farm then total = total + p * buy end -- farmed: time, not gold
    anyEst = anyEst or (est and buy > 0) or false
    local it = ctx.items[item]
    list[#list + 1] = { item = item, name = it and it[1] or ("item " .. item), need = want, expected = expected, farm = farm,
                        have = have, alts = alts, buy = buy, price = p, est = est,
                        vendor = it and it[3] ~= nil }
  end
  table.sort(list, function(a, b)
    local ca, cb = (a.price or 0) * a.buy, (b.price or 0) * b.buy
    if ca ~= cb then return ca > cb end
    return a.name < b.name
  end)
  local craftList = {}
  for spell, n in pairs(crafts) do
    craftList[#craftList + 1] = { spell = spell, name = recipeOf(ctx, spell).n, n = ceil(n - 1e-9),
                                  tool = toolCraft[spell] or nil,
                                  line = ctx.otherLine and ctx.otherLine[spell] or nil } -- made with another profession
  end
  table.sort(craftList, function(a, b)
    if (a.tool or false) ~= (b.tool or false) then return a.tool or false end
    return a.name < b.name
  end)
  return { buy = list, craft = craftList }, total, anyEst, made, pool
end

-- Gathering (Mining, Herbalism, Skinning): a route of what to gather where.
-- A node needing skill R: orange (always a point) until R+25, then the chance falls
-- to nothing at R+100. Per skill point pick the node with the best chance, weighted
-- by how common it is (sqrt of its spawns), so a rare herb doesn't win on paper.
-- Skinning: a level L beast needs skill 1 (L<=10), (L-10)*10 (L<=20), else 5*L; the
-- route names the highest levels you can skin, which are orange.
local function nodeRule(req) return { y = req + 25, g = req + 100 } end

local function skinLevel(s)
  if s >= 100 then return math.floor(s / 5) end
  if s >= 10 then return math.floor(s / 10) + 10 end
  return 10
end
Planner.SkinLevel = skinLevel -- the highest beast level skill s can skin

-- Fishing (server rule, cMaNGOS): a catch gives a point always below 75, else with
-- chance 25 / (skill - 50); you hook nothing below a zone's level and lose fish until
-- level + 95. Route: the catches needed, and the highest zones where nothing escapes.
function Planner.FishChance(s)
  if s < 75 then return 1 end
  return math.min(1, 25 / (s - 50))
end

function Planner.GatherPlan(ctx)
  local from, to = ctx.skill, ctx.target
  local rank = ctx.zoneRank or function() return 0 end -- 0 your faction, 1 contested, 2 the other
  local steps, gaps, total = {}, {}, 0
  if ctx.fishing then
    local s = from
    while s < to do
      local e = math.min(to, (math.floor(s / 25) + 1) * 25)
      local n = 0
      for k = s, e - 1 do n = n + 1 / Planner.FishChance(k) end
      local safe = {}
      for _, z in ipairs(ctx.fishing) do if z[2] + 95 <= s then safe[#safe + 1] = z end end
      -- your faction's zones first, then contested, then the other faction's (ctx.zoneRank
      -- 0/1/2); within each the highest fishing level you lose nothing in
      table.sort(safe, function(a, b)
        local ra, rb = rank(a[1]), rank(b[1])
        if ra ~= rb then return ra < rb end
        if a[2] ~= b[2] then return a[2] > b[2] end
        return a[1] < b[1]
      end)
      local zones = {}
      for k = 1, math.min(3, #safe) do zones[#zones + 1] = safe[k][1]; zones[#zones + 1] = safe[k][2] end
      -- same waters as the range before, and no rank-up (75/150/225) in between: one step,
      -- with the per-25 breakdown kept for the tooltip
      local prev = steps[#steps]
      local same = prev and prev.fishing and prev.to == s and s % 75 ~= 0 and #prev.zones == #zones
      for k = 1, #zones, 2 do same = same and prev.zones[k] == zones[k] end
      if same then
        prev.to, prev.crafts = e, prev.crafts + n
        prev.parts[#prev.parts + 1] = { from = s, to = e, crafts = n }
      else
        steps[#steps + 1] = { gather = true, fishing = true, name = "fish", from = s, to = e, crafts = n,
                              zones = zones, color = Planner.FishChance(s) >= 1 and "orange" or "yellow",
                              parts = { { from = s, to = e, crafts = n } } }
      end
      total = total + n
      s = e
    end
  elseif ctx.skinning then
    local s = from
    while s < to do
      local e = math.min(to, s + 15 - (s % 15))
      if e % 75 == 0 or e <= s then e = math.min(to, s + 15) end
      local hi = skinLevel(s)
      local lo = math.max(1, hi - 3)
      -- zones with the most skinnable beasts of these levels: your faction's and
      -- contested first (ctx.zoneRank 0/1/2), then by spawns
      local found = {}
      for zone, v in pairs(ctx.skinZones or {}) do
        local n = 0
        for lv = lo, hi do n = n + (v[2 + lv - v[1]] or 0) end
        if n >= 1 then found[#found + 1] = { zone, n, rank(zone) } end
      end
      -- worth the trip: at least a fifth of the best zone's beasts (else a zone of yours
      -- with a handful would push out a contested one full of them). "Best" among the
      -- zones you can safely use, so the other faction's big zones don't hide yours.
      local best, bestAny = 0, 0
      for _, f in ipairs(found) do
        bestAny = math.max(bestAny, f[2])
        if f[3] < 2 then best = math.max(best, f[2]) end
      end
      if best == 0 then best = bestAny end
      for k = #found, 1, -1 do if found[k][2] < best / 5 then table.remove(found, k) end end
      table.sort(found, function(a, b)
        if a[3] ~= b[3] then return a[3] < b[3] end
        if a[2] ~= b[2] then return a[2] > b[2] end
        return a[1] < b[1]
      end)
      local zones = {}
      for k = 1, math.min(4, #found) do zones[#zones + 1] = found[k][1]; zones[#zones + 1] = math.floor(found[k][2] + 0.5) end
      steps[#steps + 1] = { gather = true, skinning = true, name = ("level %d-%d beasts"):format(lo, hi),
                            from = s, to = e, crafts = e - s, color = "orange", zones = zones }
      total = total + (e - s)
      s = e
    end
  else
    local avail = {}
    -- spawns you can reach: your faction's and contested zones; the other faction's
    -- only count for a node that grows nowhere else
    for i, nd in ipairs(ctx.nodes or {}) do
      local n, all = 0, 0
      for k = 2, #nd[3], 2 do
        all = all + nd[3][k]
        if rank(nd[3][k - 1]) < 2 then n = n + nd[3][k] end
      end
      avail[i] = math.sqrt(math.max(n > 0 and n or all, 1))
    end
    -- Mining: smelting the ore you mine gives skill too, while its recipe isn't grey
    -- (Forever: up to 140, then 155-185). ctx.smelt[node] = { ore, oreName, perVein
    -- (smelts per vein: average mines / ore per smelt), r = {y, g}, learn, spell, name }
    local function smeltChance(nd, s)
      local sm = ctx.smelt and ctx.smelt[nd[1]]
      if not sm or s < sm.learn then return 0, nil end
      return Planner.Chance(sm.r, s, ctx.bonus), sm
    end
    -- ore already in your bags first: smelt it ("Smelt 12 x Copper Ore")
    local s = from
    for _, b in ipairs(ctx.bagOre or {}) do -- { ore, count, sm }, best first
      local left, used, start, acc = b.count, 0, s, 0
      while left >= b.sm.perSmelt and s < to do
        local p = s >= b.sm.learn and Planner.Chance(b.sm.r, s, ctx.bonus) or 0
        if p <= 0 then break end
        acc, left, used = acc + p, left - b.sm.perSmelt, used + 1
        while acc >= 1 and s < to do acc, s = acc - 1, s + 1 end
      end
      if s > start then
        steps[#steps + 1] = { smeltStep = true, spell = b.sm.spell, name = b.sm.name, ore = b.sm.oreName, oreItem = b.sm.ore,
                              from = start, to = s, crafts = used, color = Planner.Color(b.sm.r, start) }
      end
    end
    -- Bronze (Copper Bar + Tin Bar), only for the bars another route of yours uses
    -- (ctx.bronze.smelts of them): bars you can make from your bags first, then smelted
    -- from the Tin Veins' ore (with bought Copper Ore)
    local bz = ctx.bronze
    local bzLeft = bz and bz.smelts or 0
    if bz and (bz.bag or 0) > 0 then
      local left, used, start, acc = math.min(bz.bag, bzLeft), 0, s, 0
      while left >= 1 and s < to do
        local p = s >= bz.learn and Planner.Chance(bz.r, s, ctx.bonus) or 0
        if p <= 0 then break end
        acc, left, used = acc + p, left - 1, used + 1
        while acc >= 1 and s < to do acc, s = acc - 1, s + 1 end
      end
      if s > start then
        bzLeft = bzLeft - used
        steps[#steps + 1] = { smeltStep = true, bronzeStep = true, spell = bz.spell, name = bz.name, ore = "Bronze",
                              from = start, to = s, crafts = used, color = Planner.Color(bz.r, start) }
      end
    end
    local first = s
    local pick, perVein, smelting, bronzeAt = {}, {}, {}, {}
    for s = first, to - 1 do
      local best, bestScore, bestV, bestP, bestB
      local pb = (bz and bzLeft > 0 and s >= bz.learn) and Planner.Chance(bz.r, s, ctx.bonus) or 0
      for i, nd in ipairs(ctx.nodes or {}) do
        if nd[2] <= s and not nd[4] and not (ctx.skip and ctx.skip[nd[1]]) then -- nd[4]: rare variant
          local p = Planner.Chance(nodeRule(nd[2]), s, ctx.bonus)
          local ps, sm = smeltChance(nd, s)
          local b = (pb > 0 and ctx.smelt and ctx.smelt[nd[1]] and ctx.smelt[nd[1]].ore == bz.tinOre) and bz.tinPerVein * pb or 0
          local v = p + (sm and sm.perVein * ps or 0) + b -- skill points per vein: mining, smelting, Bronze
          local score = v * avail[i]
          if p > 0 and (not bestScore or score > bestScore) then best, bestScore, bestV, bestP, bestB = i, score, v, ps, b end
        end
      end
      pick[s], perVein[s], smelting[s] = best, bestV, (bestP or 0) > 0
      if (bestB or 0) > 0 then
        local per = bz.tinPerVein / bestV -- Bronze smelts for this point
        if per > bzLeft then -- the last bars: only part of the ore goes to Bronze
          local frac = bzLeft / per
          perVein[s] = bestV - bestB * (1 - frac)
          per = bz.tinPerVein * frac / perVein[s]
        end
        bronzeAt[s] = per
        bzLeft = bzLeft - per
      end
    end
    s = first
    while s < to do
      local i = pick[s]
      if not i then
        local e = s
        while e < to and not pick[e] do e = e + 1 end
        steps[#steps + 1] = { gap = true, from = s, to = e }
        gaps[#gaps + 1] = { from = s, to = e, patterns = {} }
        s = e
      else
        local nd, e, n = ctx.nodes[i], s, 0
        local sm = ctx.smelt and ctx.smelt[nd[1]]
        local buyN, buyAll, bzN = 0, not bronzeAt[s], 0 -- smelts if you bought all the ore instead
        repeat
          n = n + 1 / perVein[e]
          bzN = bzN + (bronzeAt[e] or 0)
          local ps = smeltChance(nd, e)
          if ps > 0 then buyN = buyN + 1 / ps else buyAll = false end
          e = e + 1
        until e >= to or pick[e] ~= i or smelting[e] ~= smelting[s] or (not bronzeAt[e]) ~= (not bronzeAt[s])
              or (e % 75 == 0 and e >= (ctx.maxSkill or 0))
        -- rare ores that share these zones and give skill here: "mine when you see them"
        local also = {}
        for _, rn in ipairs(ctx.nodes) do
          if rn[4] and rn[2] <= s and Planner.Chance(nodeRule(rn[2]), s) > 0 then
            for k = 1, #rn[3], 2 do
              for q = 1, #nd[3], 2 do if rn[3][k] == nd[3][q] then also[rn[1]] = true end end
            end
          end
        end
        local alsoList = {}
        for name in pairs(also) do alsoList[#alsoList + 1] = name end
        table.sort(alsoList)
        -- other nodes needing the same skill: as good here, often where this one isn't
        -- (Forever's Poor Copper Vein in the starting zones), most spots first
        local alt = {}
        for j, on in ipairs(ctx.nodes) do
          if j ~= i and not on[4] and on[2] == nd[2] then alt[#alt + 1] = { name = on[1], n = avail[j] } end
        end
        table.sort(alt, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
        local altList = {}
        for _, a in ipairs(alt) do altList[#altList + 1] = a.name end
        local st = { gather = true, name = nd[1], from = s, to = e, crafts = n, zones = nd[3],
                     color = Planner.Color(nodeRule(nd[2]), s), also = alsoList, alt = altList }
        if smelting[s] and sm then
          -- smelt the ore as you go; or buy the ore and only smelt (where smelting covers it all)
          st.smelt = { name = sm.name, spell = sm.spell, ore = sm.oreName, oreItem = sm.ore,
                       n = math.floor(n * sm.perVein * sm.perSmelt + 0.5) }
          if buyAll then st.buy = { ore = sm.oreName, oreItem = sm.ore, n = math.ceil(buyN * sm.perSmelt - 1e-9) } end
        end
        if bzN > 0 then
          local k = math.max(1, math.floor(bzN + 0.5))
          st.bronze = { n = k, bars = k * bz.outN, copper = k, name = bz.name, spell = bz.spell, who = bz.who }
        end
        steps[#steps + 1] = st
        total = total + n
        s = e
      end
    end
  end
  return { steps = steps, gaps = gaps, gather = true, gathers = total, total = 0, fees = 0, unpriced = 0,
           shopping = { buy = {}, craft = {} }, unlocks = {}, expected = 0 }
end

return Planner
