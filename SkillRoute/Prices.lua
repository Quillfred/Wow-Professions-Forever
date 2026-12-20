-- Prices: SkillRoute's own auction house scan, the freshest of it and Auctionator per
-- item, and what you actually paid on the AH. Works without Auctionator.
--
-- Scan: one empty browse search reads the whole AH (the lowest price of every item
-- listed, a page at a time), so a full scan is one query instead of one per item. Only
-- the modern AH (C_AuctionHouse) is supported; on anything else the button explains.
local _, ns = ...
local Core = ns.Core
local Prices = {}
ns.Prices = Prices

local CHUNK = 1500        -- results stored per frame, so the game never stalls
local PAGE_TIMEOUT = 15   -- seconds without an answer before the scan gives up
local KEEP_PAID = 10      -- purchases kept per item
local PAID_DAYS = 30      -- a purchase older than this is no longer used as a price

local function now() return time() end

-- Prices are per realm and faction (the AH you can use).
local cachedKey -- realm and faction don't change in a session; prices are looked up a lot
local function bookKey()
  if cachedKey then return cachedKey end
  local realm = GetRealmName and GetRealmName()
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  local k = (realm or "?") .. "-" .. (faction or "?")
  if realm and faction then cachedKey = k end
  return k
end
local function root(kind)
  SkillRouteDB = SkillRouteDB or {}
  SkillRouteDB[kind] = SkillRouteDB[kind] or {}
  local k = bookKey()
  SkillRouteDB[kind][k] = SkillRouteDB[kind][k] or {}
  return SkillRouteDB[kind][k]
end
-- { t = time of the scan, items = { [itemID] = lowest unit price } }
function Prices.Book() return root("prices") end
-- { [itemID] = { { q = qty, c = copper, t = time }, ... newest first } }
function Prices.Paid() return root("paid") end

-- Our own price: copper, age in whole days, time of the scan.
-- Our own price: copper, age in whole days, time of the scan. For materials the second
-- pass priced, the average cost of the amount your routes need (not the cheapest one).
-- An item you looked up yourself since the last scan (the AH's search, its Sell tab): its
-- lowest price and how many are listed then. Newer than the scan, so it wins.
local function seen(item)
  local b = Prices.Book()
  local x = b.seen and b.seen[item]
  if x and x.t and x.t > (b.t or 0) then return x end
end
function Prices.Own(item)
  local b = Prices.Book()
  local x = seen(item)
  if x then return x.p, math.floor((now() - x.t) / 86400), x.t end
  local p = b.items and b.items[item]
  if not p then return nil end
  local d = b.depth and b.depth[item]
  return d and d.p or p, math.floor((now() - (b.t or 0)) / 86400), b.t
end

-- SkillRoute's own prices apart: a search's (yours: item or commodity search; or a browse
-- list's goods) and its time; the full scan's (its ladder price when the second pass
-- priced the amount) and time; and whether that scan price may be a bid (MayBid).
function Prices.OwnParts(item)
  local b = Prices.Book()
  local x = seen(item)
  local p = b.items and b.items[item]
  local d = p and b.depth and b.depth[item]
  return x and x.p, x and x.t, d and d.p or p, p and b.t, p and Prices.MayBid(item) or nil
end
-- The full scan's price is a browse row's for an item sold one per auction (patterns,
-- blueprints, gear): it may be a bid, not a buyout, and no item search priced it since.
-- Fine for buying (the buy re-reads the real listings) and route planning; not for
-- advice to sell.
function Prices.MayBid(item)
  local b = Prices.Book()
  return b.mayBid ~= nil and b.mayBid[item] == true and not seen(item) and not (b.depth and b.depth[item])
end

-- The last full scan's price, ignoring anything looked at since (a search in the AH
-- window, yours or another addon's, records today's lowest listing). nil: never scanned.
function Prices.ScanPrice(item)
  local b = Prices.Book()
  local p = b.items and b.items[item]
  if not p then return nil end
  local d = b.depth and b.depth[item]
  return d and d.p or p
end

-- How many of an item are listed, from a scan (or your own look) of today or yesterday.
function Prices.Listed(item)
  local x = seen(item)
  if x and now() - x.t <= 2 * 86400 then return x.listed end
  local b = Prices.Book()
  if not (b.listed and b.t) or now() - b.t > 2 * 86400 then return nil end
  return b.listed[item]
end

-- For tooltips: the cheapest listing and, if priced, the amount and its average.
function Prices.Detail(item)
  local x = seen(item)
  if x then return x.p, nil end
  local b = Prices.Book()
  return b.items and b.items[item], b.depth and b.depth[item]
end

-- Weapons and armour (item classes 2 and 4): some come in random-suffix versions ("of the
-- Monkey"), each with its own price, that the AH lists as separate rows of one item id.
local function itemClass(id)
  local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  return instant and select(6, instant(id)) or nil
end
local function isGear(id)
  local c = itemClass(id)
  return c == 2 or c == 4
end
Prices.IsGear = isGear
-- Goods a browse row prices right: trade goods (class 7) and anything that stacks. Not gear
-- (a row is one of its versions, and for items sold one per auction its minPrice can be a
-- bid) nor other one-per-auction items. Can't tell (the game's item API missing): yes.
local function browsePriced(id)
  local c = itemClass(id)
  if c == 7 then return true end
  if c == 2 or c == 4 then return false end
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local stack = info and select(8, info(id))
  if type(stack) == "number" then return stack > 1 end
  return c == nil
end
Prices._browsePriced = browsePriced
-- Sold one per auction (patterns, blueprints, gear, anything that doesn't stack): a browse
-- row's minPrice may be a bid. Not known (not cached, no class): no.
local function onePerAuction(id)
  local c = itemClass(id)
  if c == 2 or c == 4 or c == 9 then return true end
  if c == 7 then return false end
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local stack = info and select(8, info(id))
  return stack == 1
end
Prices.OnePerAuction = onePerAuction

-- Note what a search of your own showed: tiers = { {unit price, quantity}, ... }.
-- browse: from a browse list (the AH's, or another addon's rounds): one row's cheapest
-- listing, without the search's ladder. It doesn't replace a search's own reading from the
-- last SEARCH_HOLD seconds (the search read every listing).
local SEARCH_HOLD = 600
function Prices.Saw(item, tiers, browse)
  if not (item and tiers and #tiers > 0) then return end
  local low, q = nil, 0
  for _, t in ipairs(tiers) do
    if t[1] and t[1] > 0 and (not low or t[1] < low) then low = t[1] end
    q = q + (t[2] or 0)
  end
  if not low then return end
  local b = Prices.Book()
  b.seen = b.seen or {}
  local x = b.seen[item]
  if browse and x and not x.browse and now() - x.t < SEARCH_HOLD then return end
  b.seen[item] = { p = math.floor(low + 0.5), listed = q, t = now(), browse = browse or nil }
end
-- after a search's results are noted: re-plan, as after a scan. At most once per SAW_GAP
-- seconds: another addon may search every second or two (a sniper), and each re-plan
-- takes 50-180 ms. The first look re-plans at once; looks within the gap wait and re-plan
-- together at its end, with the latest prices (each is recorded as it arrives).
local SAW_GAP = 5
local sawLast, sawQueued = nil, false
local function replanSaw()
  sawLast = GetTime and GetTime() or 0
  Core.InvalidatePatterns(); Core.Changed("AH search seen")
end
local function sawSome()
  if sawQueued then return end
  local wait = sawLast and (sawLast + SAW_GAP - (GetTime and GetTime() or 0)) or 0
  if wait <= 0 or not (C_Timer and C_Timer.After) then return replanSaw() end
  sawQueued = true
  C_Timer.After(wait, function() sawQueued = false; replanSaw() end)
end

-- When Auctionator last scanned (its saved state, or the last update it told us of).
local aucUpdated = 0
function Prices.NoteAuctionatorUpdate() aucUpdated = now() end
local function auctionatorScanTime()
  local s = Auctionator and Auctionator.SavedState
  local t = aucUpdated
  if type(s) == "table" then
    for _, k in ipairs({ "TimeOfLastReplicateScan", "TimeOfLastGetAllScan" }) do
      if type(s[k]) == "number" and s[k] > t then t = s[k] end
    end
  end
  return t
end

-- ForeverSniper's newest reading of an item (its read-only ForeverSniperAPI, version 1 or
-- later): copper each, the exact time it was seen, and how many were listed at that price or
-- less (nil = unknown). nil when it isn't loaded, is turned off (/sr sniper off), or answers
-- anything that isn't a sane price and time.
local function sniperAnswer(ok, p, t, listed)
  if not ok or type(p) ~= "number" or p ~= p or p <= 0 or p == math.huge then return nil end
  if type(t) ~= "number" or t ~= t or t <= 0 or t > now() + 300 then return nil end -- not from the future
  if type(listed) ~= "number" or listed ~= listed or listed <= 0 or listed == math.huge then listed = nil end
  return math.floor(p + 0.5), t, listed
end
function Prices.SniperQuote(item)
  if not Prices.SniperOn() then return nil end
  return sniperAnswer(pcall(ForeverSniperAPI.Price, item))
end

function Prices.SniperOn()
  local settings = SkillRouteDB and SkillRouteDB.settings
  local A = ForeverSniperAPI
  return not (settings and settings.sniper == false) and type(A) == "table" and type(A.version) == "number"
    and A.version >= 1 and type(A.Price) == "function"
end
-- version 2 and later: one random-suffix version's own price, by the item's link
local function sniperV2(fn)
  return Prices.SniperOn() and ForeverSniperAPI.version >= 2 and type(ForeverSniperAPI[fn]) == "function"
end
function Prices.SniperLinkQuote(link)
  if type(link) ~= "string" or not sniperV2("PriceLink") then return nil end
  return sniperAnswer(pcall(ForeverSniperAPI.PriceLink, link))
end

-- version 3 and later: the 14-day market value of an item, or of one version by its link
-- (only that version's own history): value, days of history, units sold a day (nil:
-- unknown), trusted (it would resell on it), the value a resale is judged at (when trusted),
-- and (version 4) where it came from: "own" (its scans), "own+umbral" (its own history,
-- still warming up: the resale value may be capped by imported market data) or "umbral"
-- (imported market data only: days listed of 30, sold a day across the region, never
-- trusted). nil: no history, or anything that isn't a sane answer.
local function sane(x) return type(x) == "number" and x == x and x > 0 and x ~= math.huge end
function Prices.SniperMarket(itemOrLink)
  if not (Prices.SniperOn() and ForeverSniperAPI.version >= 3 and type(ForeverSniperAPI.Market) == "function") then return nil end
  local ok, value, days, rate, trusted, _, resale, source = pcall(ForeverSniperAPI.Market, itemOrLink)
  if not ok or not sane(value) then return nil end
  if source ~= "own+umbral" and source ~= "umbral" then source = "own" end -- v3: its own
  return math.floor(value + 0.5), sane(days) and days or nil, sane(rate) and rate or nil, trusted == true,
    trusted == true and sane(resale) and math.floor(resale + 0.5) or nil, source
end

-- Imported market data (a local data addon only the owner has; read through the AH addon).
-- Its credit shows in the options panel only. nil: not loaded; else whether it's over the
-- AH addon's 3 days, when it stops being used.
function Prices.MarketDataOld()
  local d = rawget(_G, "ForeverMarketData")
  if type(d) ~= "table" then return nil end
  local t = d.snapshot
  return type(t) == "number" and t == t and now() - t > 3 * 86400
end

-- Does the item come in random-suffix versions? Then a price by its id is the cheapest
-- version's (Auctionator, TSM and a browse list pool them), not this one's. From the last
-- full scan (gear listed as more than one row) or ForeverSniper.
function Prices.Versioned(item)
  local b = Prices.Book()
  if b.versions and b.versions[item] then return true end
  if not sniperV2("IsVersioned") then return false end
  local ok, v = pcall(ForeverSniperAPI.IsVersioned, item)
  return ok and v == true
end

-- Re-plan when ForeverSniper's prices change: its Updated() returns a new value after each
-- full scan and goods round. Polled every SNIPER_POLL seconds; at most one re-plan per
-- SNIPER_GAP (it updates every few seconds; a re-plan takes 50-180 ms). A change seen
-- inside the gap waits for a later poll, so the newest prices still get used.
local SNIPER_POLL, SNIPER_GAP = 30, 180
local sniperSeen, sniperLast
function Prices.SniperPoll()
  if not (Prices.SniperOn() and type(ForeverSniperAPI.Updated) == "function") then return end
  local ok, v = pcall(ForeverSniperAPI.Updated)
  if not ok or v == nil or v ~= v then return end
  if sniperSeen == nil then sniperSeen = v; return end -- first poll: what plans already used
  if v == sniperSeen then return end
  local t = GetTime and GetTime() or 0
  if sniperLast and t - sniperLast < SNIPER_GAP then return end
  sniperSeen, sniperLast = v, t
  Core.InvalidatePatterns(); Core.Changed("ForeverSniper prices")
end

-- The freshest AH price for an item: copper, age in days (nil = unknown), source.
-- aucPrice/aucAge come from Auctionator (nil if it isn't installed or has none).
-- Fewer days wins; on the same day, the later scan wins (ours when Auctionator's time
-- is unknown: ours is exact).
-- aucAge may be a function (asked only when needed: it's a second Auctionator call).
local function ownOrAuc(item, aucPrice, aucAge)
  local own, ownAge, ownT = Prices.Own(item)
  if not own then
    if type(aucAge) == "function" then aucAge = nil end -- not asked for: nothing to compare
    return aucPrice, aucAge, aucPrice and "Auctionator" or nil
  end
  if type(aucAge) == "function" then aucAge = aucPrice and aucAge() or nil end
  if not aucPrice then return own, ownAge, "SkillRoute scan", ownT end
  if aucAge and aucAge < ownAge then return aucPrice, aucAge, "Auctionator" end
  if aucAge and aucAge == ownAge and auctionatorScanTime() > ownT then return aucPrice, aucAge, "Auctionator" end
  return own, ownAge, "SkillRoute scan", ownT
end
-- Then ForeverSniper's reading, when it's newer: by exact time where both have one
-- (Auctionator's own scan time on the same day). One exception: SkillRoute's second-pass
-- price for the amount your routes need (a ladder of listings) is kept over a single
-- reading from the same day unless that reading has enough listed to cover the amount.
-- noSniper: leave it out (what ForeverSniper itself asks for, so it never gets its own
-- reading back).
function Prices.Freshest(item, aucPrice, aucAge, noSniper)
  local lazyAge = type(aucAge) == "function" and aucAge or nil
  local p, age, src, t = ownOrAuc(item, aucPrice, aucAge)
  if noSniper then return p, age, src, t end
  local sp, st, listed = Prices.SniperQuote(item)
  if not sp then return p, age, src, t end
  local sAge = math.max(0, math.floor((now() - st) / 86400))
  if not p then return sp, sAge, "ForeverSniper", st end
  if src == "Auctionator" and age == nil and lazyAge then age = lazyAge() end -- needed now
  if age == nil or sAge < age then return sp, sAge, "ForeverSniper", st end -- unknown age loses to a known one
  if sAge > age then return p, age, src, t end
  local otherT = t or auctionatorScanTime()
  if st <= otherT then return p, age, src, t end
  if src == "SkillRoute scan" then
    local d = Prices.Book().depth and Prices.Book().depth[item]
    if d and d.n and d.n > 1 and not (listed and listed >= d.n) and Prices.Own(item) == d.p then
      return p, age, src, t -- the amount you need, from a ladder of today's listings
    end
  end
  return sp, sAge, "ForeverSniper", st
end

-- What you last paid per unit on the AH, if within PAID_DAYS: copper, days ago.
function Prices.LastPaid(item)
  local lots = Prices.Paid()[item]
  local l = lots and lots[1]
  if not l or l.q <= 0 then return nil end
  local days = math.floor((now() - l.t) / 86400)
  if days > PAID_DAYS then return nil end
  return math.floor(l.c / l.q + 0.5), days
end

function Prices.RecordPaid(item, qty, copper)
  if not (item and qty and qty > 0 and copper and copper > 0) then return end
  local paid = Prices.Paid()
  local lots = paid[item] or {}
  paid[item] = lots
  table.insert(lots, 1, { q = qty, c = copper, t = now() })
  for i = #lots, KEEP_PAID + 1, -1 do lots[i] = nil end
  Core.Changed()
end

-- Scan ---------------------------------------------------------------------------------
local AH = C_AuctionHouse
function Prices.CanScan()
  AH = C_AuctionHouse
  return AH ~= nil and AH.SendBrowseQuery ~= nil and AH.GetBrowseResults ~= nil
    and AH.RequestMoreBrowseResults ~= nil and AH.HasFullBrowseResults ~= nil
end

local scan          -- nil, or { started, lastPage, phase = "read"|"store" }
local ours = false  -- true while we send our own query (so our hook ignores it)
local listeners = {}
function Prices.OnStatus(f) listeners[#listeners + 1] = f end
local function status(text)
  Prices.statusText = text
  for _, f in ipairs(listeners) do pcall(f, text) end
end
function Prices.Scanning() return scan ~= nil end

local function stop(msg)
  scan = nil
  status(nil)
  if msg then print("SkillRoute: " .. msg) end
end

local function ready()
  return not AH.IsThrottledMessageSystemReady or AH.IsThrottledMessageSystemReady()
end

-- Send fn() as soon as the AH accepts messages: on its "ready" event, with a check every
-- 0.3 s as a backup. Time spent waiting is added to scan.tWait (shown at the end).
local waiting -- { fn, since }
local function fire()
  local w = waiting
  if not (w and scan) then waiting = nil; return end
  if not ready() then return end
  waiting = nil
  scan.tWait = (scan.tWait or 0) + (GetTime() - w.since)
  w.fn()
end
local function poll() if waiting then fire(); if waiting then C_Timer.After(0.3, poll) end end end
local function whenReady(fn)
  if not scan then return end
  if ready() then fn(); return end
  local first = waiting == nil
  waiting = { fn = fn, since = GetTime() }
  if first then C_Timer.After(0.3, poll) end
end
Prices._fireReady = fire -- for the event handler below

local function watchdog()
  if not scan or scan.phase ~= "read" then return end
  if GetTime() - scan.lastPage > PAGE_TIMEOUT then
    stop("the auction house stopped answering; scan cancelled, nothing saved. Try again.")
  else
    C_Timer.After(5, watchdog)
  end
end

-- Store the results a chunk per frame, then replace the book in one go: an item not in
-- this complete read isn't listed any more, so its old price goes too.
-- A scan's rows into acc = { items, listed, rows } (cheapest price, units and rows per item).
local function tally(acc, results, from, to)
  for k = from, to do
    local r = results[k]
    local id = r and r.itemKey and r.itemKey.itemID
    if id then
      local p = r.minPrice
      if p and p > 0 and (not acc.items[id] or p < acc.items[id]) then acc.items[id] = p end
      if r.totalQuantity then acc.listed[id] = (acc.listed[id] or 0) + r.totalQuantity end
      if not acc.rows[id] and onePerAuction(id) then acc.mayBid[id] = true end -- once per item
      acc.rows[id] = (acc.rows[id] or 0) + 1
    end
  end
end
-- Gear listed as more than one row comes in versions: no one price fits them all (the
-- cheapest is one version's), so none is kept. Returns { [id] = rows }.
local function versionsOf(acc)
  local versions = {}
  for id, n in pairs(acc.rows) do
    if n > 1 and isGear(id) then acc.items[id], acc.mayBid[id], versions[id] = nil, nil, n end
  end
  return versions
end
function Prices._tally(results)
  local acc = { items = {}, listed = {}, rows = {}, mayBid = {} }
  tally(acc, results, 1, #results)
  local versions = versionsOf(acc)
  return acc.items, acc.listed, versions, acc.mayBid
end

local function store()
  scan.phase = "store"
  local results = AH.GetBrowseResults() or {}
  local acc, i, n = { items = {}, listed = {}, rows = {}, mayBid = {} }, 1, #results
  local function step()
    if not scan then return end
    local last = math.min(n, i + CHUNK - 1)
    tally(acc, results, i, last)
    i = last + 1
    if i <= n then
      status(("Saving prices... %d%%"):format(math.floor(100 * i / n)))
      C_Timer.After(0, step)
      return
    end
    local b = Prices.Book()
    local items, versions, count = acc.items, versionsOf(acc), 0
    for _ in pairs(items) do count = count + 1 end
    b.items, b.t, b.count, b.depth, b.listed, b.seen = items, now(), count, {}, acc.listed, nil
    b.versions = next(versions) and versions or nil
    b.mayBid = next(acc.mayBid) and acc.mayBid or nil
    scan.count, scan.readTime = count, GetTime() - scan.started
    Core.InvalidatePatterns()
    Core.Changed()
    Prices.DepthPass()
  end
  step()
end

-- The end-of-scan line, with where the time went.
local function summary(extra)
  return ("auction house scanned: %d items priced in %.0f s (%d pages: %.0f s waiting for the AH to allow the next one, %.0f s for pages to arrive)%s.")
    :format(scan.count or 0, scan.readTime or 0, scan.pages or 0, scan.tWaitRead or scan.tWait or 0, scan.tPage or 0, extra or "")
end

-- Second pass: the materials your routes will buy, one search each, to price the amount
-- you need along the price ladder (the full read only has each item's cheapest listing).
-- Results are kept item by item, so closing the AH partway keeps what was priced.
local DEPTH_TIMEOUT = 4    -- second try: give it time
local FIRST_TIMEOUT = 1.5  -- answers normally come within a second; retry sooner
-- A short pause between searches. What made searches stop being ignored was asking the
-- AH for the item's info (GetItemKeyInfo) before searching it (tested: 21/22 first
-- tries worked, whatever the pause). Everything is logged to SkillRouteDB.scanLog
-- (last scan only); /sr scanlog sums it up.
local GAP = 0.1
local sendDepth -- below

-- Log ------------------------------------------------------------------------------
local function logTry(d)
  local t = { sent = nil, events = {}, outcome = nil }
  d.log.tries[#d.log.tries + 1] = t
  return t
end
local function logEvent(ev, arg)
  local d = scan and scan.phase == "depth" and scan.current
  local t = d and d.log and d.log.tries[#d.log.tries]
  if not t then return end
  local id = type(arg) == "table" and arg.itemID or arg
  t.events[#t.events + 1] = { ev:gsub("^AUCTION_HOUSE_THROTTLED_", "T_"):gsub("_SEARCH_RESULTS_", "_RESULTS_"),
    t.sent and math.floor((GetTime() - t.sent) * 1000) or -1, type(id) == "number" and id or nil }
end
Prices._logEvent = logEvent
function Prices.DepthPass()
  local want = (SkillRouteDB.settings or {}).depth ~= false and Core.BuyList and Core.BuyList() or {}
  local list = {}
  local queued = {}
  for item, n in pairs(want) do if Prices.Book().items[item] then list[#list + 1] = { item = item, n = n }; queued[item] = true end end
  table.sort(list, function(a, b) return a.item < b.item end)
  if #list == 0 or not (AH.SendSearchQuery and AH.MakeItemKey) then stop(summary()); return end
  scan.tWaitRead = scan.tWait or 0
  scan.phase, scan.depthList, scan.depthI, scan.depthStart, scan.priced = "depth", list, 0, GetTime(), 0
  scan.queued, scan.rounds = queued, 0
  SkillRouteDB.scanLog = { at = now(), version = Core.Version(), items = {} }
  Prices.NextDepth()
end

-- Any error in the second pass stops it cleanly (prices so far kept), never a stuck scan.
local function depthFailed(err)
  Core.ReportError("AH second pass", err)
  if scan then
    stop(summary((" + %d materials priced, then it stopped on an error (/sr check)"):format(scan.priced or 0)))
    Core.InvalidatePatterns(); Core.Changed()
  end
end
local function guarded(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then depthFailed(err) end
  end
end
Prices._guarded = guarded

-- Watchdog: no progress for 15 s -> stop and say so.
local function depthWatch(i, since)
  since = since or GetTime()
  C_Timer.After(5, function()
    if not (scan and scan.phase == "depth" and scan.depthI == i) then return end
    if GetTime() - since < 15 then depthWatch(i, since); return end
    stop(summary((" + %d materials priced; it stalled on material %d (/sr scanlog)"):format(scan.priced or 0, i)))
    Core.InvalidatePatterns(); Core.Changed()
  end)
end

-- Priced along the ladder, a material can cost more than its cheapest listing said, and
-- the route then picks another recipe whose materials were priced at their cheapest
-- listing only (a recipe needing many of a thin item won that way). So once the list is
-- done the routes are planned again with the new prices: materials they now buy that have
-- no ladder yet are searched too, at most EXTRA_ROUNDS times. A material whose ladder is
-- kept is priced again for a new amount without a search.
local EXTRA_ROUNDS = 2
function Prices.MoreDepth()
  if not scan or (scan.rounds or 0) >= EXTRA_ROUNDS then return false end
  scan.rounds = (scan.rounds or 0) + 1
  Core.InvalidatePatterns()
  local b = Prices.Book()
  local add = {}
  for item, n in pairs(Core.BuyList()) do
    local d = b.depth[item]
    if d and d.tiers and d.n ~= n then
      d.p, d.n = math.floor(Prices.CostFor(d.tiers, n) + 0.5), n
    elseif not scan.queued[item] and b.items[item] then
      add[#add + 1] = { item = item, n = n }
      scan.queued[item] = true
    end
  end
  table.sort(add, function(a, c) return a.item < c.item end)
  for _, x in ipairs(add) do scan.depthList[#scan.depthList + 1] = x end
  return #add > 0
end

local nextDepth
function Prices.NextDepth() guarded(nextDepth)() end
function nextDepth()
  if not scan or scan.phase ~= "depth" then return end
  scan.depthI = scan.depthI + 1
  local d = scan.depthList[scan.depthI]
  if not d and Prices.MoreDepth() then d = scan.depthList[scan.depthI] end
  if not d then
    local how = {}
    if (scan.byPoll or 0) > 0 then how[#how + 1] = scan.byPoll .. " without the AH's event" end
    if (scan.retries or 0) > 0 then
      how[#how + 1] = scan.retries .. " retried" .. (C_Item and C_Item.IsItemDataCachedByID
        and (" (%d weren't loaded yet)"):format(scan.notLoaded or 0) or "")
    end
    stop(summary((" + %d of %d materials priced for the amounts you need (%.0f s%s)")
      :format(scan.priced, #scan.depthList, GetTime() - scan.depthStart, #how > 0 and (": " .. table.concat(how, ", ")) or "")))
    Core.InvalidatePatterns(); Core.Changed()
    return
  end
  status(("Pricing the amounts you need... %d/%d"):format(scan.depthI, #scan.depthList))
  scan.current = d
  depthWatch(scan.depthI)
  local gap = GAP
  local kind = "?"
  if AH.GetItemKeyInfo then
    local ok, info = pcall(AH.GetItemKeyInfo, AH.MakeItemKey(d.item))
    if ok and type(info) == "table" and info.isCommodity ~= nil then kind = info.isCommodity and "commodity" or "item" end
  end
  local cached = C_Item and C_Item.IsItemDataCachedByID
  d.log = { item = d.item, name = Core.ItemInfo(d.item) or ("item " .. d.item), n = d.n, gap = gap,
            commodity = kind,
            loaded = (not cached) and "?" or (cached(d.item) and "yes" or "no"), tries = {} }
  SkillRouteDB.scanLog.items[#SkillRouteDB.scanLog.items + 1] = d.log
  if gap > 0 then C_Timer.After(gap, function() if scan and scan.current == d then sendDepth(d) end end)
  else sendDepth(d) end
end

-- Average price per unit of buying n from listings { {price, qty}, ... } (cheapest
-- first); beyond what's listed, at the dearest price seen.
function Prices.CostFor(tiers, n)
  local left, total, last = n, 0, nil
  for _, t in ipairs(tiers) do
    local take = math.min(left, t[2])
    total, left, last = total + take * t[1], left - take, t[1]
    if left <= 0 then break end
  end
  if left > 0 and last then total = total + left * last end
  return n > 0 and total / n or nil
end

-- The price ladder the AH holds for an item after a search (commodity or not), or nil.
local function readCommodity(item)
  if not AH.GetNumCommoditySearchResults then return nil end
  local n = AH.GetNumCommoditySearchResults(item) or 0
  if n == 0 then return nil end
  local tiers = {}
  for i = 1, math.min(100, n) do
    local r = AH.GetCommoditySearchResultInfo(item, i)
    if r and r.unitPrice and r.quantity then tiers[#tiers + 1] = { r.unitPrice, r.quantity } end
  end
  return tiers
end
-- A result row's random-suffix version, as far as the row itself says: true if it is
-- version sfx, false if it is another one, nil if the row doesn't say. The row's own
-- itemKey decides (the AH's numbering, the same as the key searched); the link is read only
-- when the key doesn't say. On Forever a gear link's suffix field is empty (the version is a
-- bonus ID, e.g. 12745, while the key says 14299 and up): read as 0, it dropped every row,
-- so from 12-17 no Buy-tab search was saved. An empty or 0 field says nothing.
local LINK_SUFFIX = "item:%-?%d+:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:(%-?%d*)"
local function rowIsVersion(r, sfx)
  local k = type(r.itemKey) == "table" and r.itemKey.itemSuffix
  if k and k ~= 0 then return k == sfx end
  local l = type(r.itemLink) == "string" and tonumber(r.itemLink:match(LINK_SUFFIX) or "")
  if l and l ~= 0 then return l == sfx end
  return nil
end

-- skipOwn: leave out your own auctions (you can't sell against yourself, nor buy them)
-- sfx: keep only rows that show they are that random-suffix version. The AH's list for one
-- version can hold every version of the item (Forever's Sell tab does), so if any row
-- doesn't say which version it is, the list can't be trusted for one version: nil.
local function readItems(key, skipOwn, sfx)
  if not AH.GetNumItemSearchResults then return nil end
  local n = AH.GetNumItemSearchResults(key) or 0
  if n == 0 then return nil end
  local tiers = {}
  for i = 1, n do -- every row the AH has sent: the count of listed is the total, not the first 100
    local r = AH.GetItemSearchResultInfo(key, i)
    if r and r.buyoutAmount and r.quantity and r.quantity > 0 and not (skipOwn and r.containsOwnerItem) then
      local mine = true
      if sfx then
        mine = rowIsVersion(r, sfx)
        if mine == nil then return nil, "row " .. i .. " doesn't say its version" end
      end
      if mine then tiers[#tiers + 1] = { r.buyoutAmount / r.quantity, r.quantity } end
    end
  end
  return tiers
end

-- One random-suffix version's listings as the AH showed them, only the rows that show they
-- are that version (the Sell tab can list every version together): { ["id:suffix"] =
-- { p = lowest buyout, at = units at it, listed = all units, t } }. Entries over 2 days
-- old are dropped as new ones come.
function Prices.VersionKey(itemKey)
  local sfx = type(itemKey) == "table" and itemKey.itemSuffix
  return sfx and sfx ~= 0 and itemKey.itemID and (itemKey.itemID .. ":" .. sfx) or nil
end
function Prices.SawVersion(key, tiers)
  if not (key and tiers and #tiers > 0) then return end
  local low, at, q = nil, 0, 0
  for _, t in ipairs(tiers) do
    if not low or t[1] < low then low = t[1] end
    q = q + t[2]
  end
  for _, t in ipairs(tiers) do if t[1] == low then at = at + t[2] end end
  local b = Prices.Book()
  b.seenVer = b.seenVer or {}
  for k, x in pairs(b.seenVer) do if now() - x.t > 2 * 86400 then b.seenVer[k] = nil end end
  b.seenVer[key] = { p = math.floor(low + 0.5), at = at, listed = q, t = now() }
end
function Prices.SeenVersion(key)
  local b = Prices.Book()
  return key and b.seenVer and b.seenVer[key] or nil
end
Prices._readCommodity, Prices._readItems = readCommodity, readItems

-- Send the search for the material being priced.
function sendDepth(d)
  whenReady(guarded(function()
    if not (scan and scan.current == d) then return end
    -- never send while the AH says it isn't ready (the item-info lookup can use up its
    -- allowance): wait for its "ready" event instead
    if not ready() then sendDepth(d); return end
    if (d.tries or 0) == 0 then
      local cached = C_Item and C_Item.IsItemDataCachedByID
      d.wasLoaded = not cached or cached(d.item) and true or false
    end
    local lt = logTry(d)
    lt.ready = (not AH.IsThrottledMessageSystemReady or AH.IsThrottledMessageSystemReady()) and true or false
    lt.before = (readCommodity(d.item) or readItems(AH.MakeItemKey(d.item))) and true or false
    lt.sent = GetTime()
    ours = true
    pcall(AH.SendSearchQuery, AH.MakeItemKey(d.item),
      { { sortOrder = (Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price) or 0, reverseSort = false } }, false)
    ours = false
    d.sentAt = GetTime()
    local tries = d.tries or 0
    local limit = tries == 0 and FIRST_TIMEOUT or DEPTH_TIMEOUT
    -- check every 0.25 s whether the answer is in (it can come without its event)
    local function check()
      if not (scan and scan.current == d and (d.tries or 0) == tries) then return end
      if GetTime() - d.sentAt >= limit - 0.01 then return end
      local tiers = readCommodity(d.item) or readItems(AH.MakeItemKey(d.item))
      if tiers then scan.byPoll = (scan.byPoll or 0) + 1; Prices.DepthResult(d.item, tiers, "poll")
      else C_Timer.After(0.25, check) end
    end
    C_Timer.After(0.25, check)
    C_Timer.After(limit, function()
      if not (scan and scan.current == d and (d.tries or 0) == tries) then return end
      -- no "results" event: the answer may be there anyway; else retry once, then skip
      local tiers = readCommodity(d.item) or readItems(AH.MakeItemKey(d.item))
      if tiers then Prices.DepthResult(d.item, tiers, "timeout-read")
      elseif tries < 1 then
        d.log.tries[#d.log.tries].outcome = "no answer"
        d.tries = tries + 1
        scan.retries = (scan.retries or 0) + 1
        if not d.wasLoaded then scan.notLoaded = (scan.notLoaded or 0) + 1 end
        C_Timer.After(GAP, function() if scan and scan.current == d then sendDepth(d) end end)
      else
        d.log.tries[#d.log.tries].outcome = "no answer"
        scan.current = nil; C_Timer.After(GAP, Prices.NextDepth)
      end
    end)
  end))
end
Prices._resendDepth = function() if scan and scan.current then sendDepth(scan.current) end end

-- A search answer for the material being priced: store its price for the amount needed.
function Prices.DepthResult(item, tiers, via)
  local d = scan and scan.phase == "depth" and scan.current
  if not d or d.item ~= item then return end
  local lt = d.log and d.log.tries[#d.log.tries]
  if lt then lt.outcome = (via or "event") .. (lt.sent and (" +%dms"):format((GetTime() - lt.sent) * 1000) or "") .. ((#tiers == 0) and " (empty)" or "") end
  scan.current = nil
  table.sort(tiers, function(a, b) return a[1] < b[1] end)
  local avg = #tiers > 0 and Prices.CostFor(tiers, d.n)
  if avg then
    local keep, q = {}, 0 -- the ladder (cheapest 40 prices), to price another amount later
    for i, t in ipairs(tiers) do q = q + t[2]; if i <= 40 then keep[i] = { math.floor(t[1] + 0.5), t[2] } end end
    Prices.Book().depth[item] = { p = math.floor(avg + 0.5), n = d.n, listed = q, tiers = keep }
    scan.priced = scan.priced + 1
  end
  Prices.NextDepth() -- (the next material's pause is applied there)
end

local function nextPage()
  if not scan or scan.phase ~= "read" then return end
  local t = GetTime()
  scan.lastPage = t
  scan.pages = (scan.pages or 0) + 1
  if scan.sentAt then scan.tPage = (scan.tPage or 0) + (t - scan.sentAt); scan.sentAt = nil end
  if AH.HasFullBrowseResults() then store(); return end
  status(("Scanning the auction house... %d items"):format(#(AH.GetBrowseResults() or {})))
  whenReady(function() scan.sentAt = GetTime(); AH.RequestMoreBrowseResults() end)
end

function Prices.Scan()
  if scan then print("SkillRoute: a scan is already running."); return false end
  if not Core.ahOpen then print("SkillRoute: open the auction house first, then scan."); return false end
  if not Prices.CanScan() then
    print("SkillRoute: this client's auction house can't be scanned by SkillRoute. An AH addon's scan still works.")
    return false
  end
  scan = { started = GetTime(), lastPage = GetTime(), phase = "read" }
  status("Scanning the auction house...")
  -- the second pass's searches seem to be ignored for items the client hasn't loaded:
  -- ask for them now, while the full read runs
  if (SkillRouteDB.settings or {}).depth ~= false and Core.BuyList then
    local load = C_Item and C_Item.RequestLoadItemDataByID
    for item in pairs(Core.BuyList()) do
      if load then pcall(load, item) elseif GetItemInfo then GetItemInfo(item) end
    end
  end
  whenReady(function()
    ours = true
    scan.sentAt = GetTime()
    local ok, err = pcall(AH.SendBrowseQuery, { searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
    ours = false
    if not ok then stop("the scan couldn't start: " .. tostring(err)); return end
    C_Timer.After(5, watchdog)
  end)
  return true
end

-- Someone else searching mid-scan replaces the browse results: stop rather than save a
-- mix. An empty search with no filters (e.g. Auctionator's own full scan) reads the same
-- listings, so the scan carries on.
local function foreignSearch(query)
  if not scan or scan.phase ~= "read" or ours then return end
  local q = type(query) == "table" and query or {}
  local empty = (q.searchString or "") == "" and not (q.filters and #q.filters > 0)
    and not (q.itemClassFilters and #q.itemClassFilters > 0) and not q.minLevel and not q.maxLevel
  if not empty then stop("scan stopped because another search started; nothing saved. Scan again when you're done.") end
end

-- /sr scanlog: the second pass's log, summed up -------------------------------------
function Prices.ScanLogLines()
  local L = SkillRouteDB.scanLog
  if not (L and L.items and #L.items > 0) then return { "no scan log yet: scan the AH with SkillRoute first." } end
  local out = { ("scan of %s (v%s): %d materials"):format(date("%H:%M", L.at), L.version or "?", #L.items) }
  local function firstOK(x) local t = x.tries[1]; return t and t.outcome and t.outcome ~= "no answer" end
  local function group(label, key)
    local g, order = {}, {}
    for _, x in ipairs(L.items) do
      local k = key(x)
      if not g[k] then g[k] = { 0, 0 }; order[#order + 1] = k end
      g[k][2] = g[k][2] + 1
      if firstOK(x) then g[k][1] = g[k][1] + 1 end
    end
    table.sort(order, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, k in ipairs(order) do parts[#parts + 1] = ("%s %d/%d"):format(tostring(k), g[k][1], g[k][2]) end
    out[#out + 1] = label .. ": " .. table.concat(parts, ", ")
  end
  group("by loaded", function(x) return "loaded " .. x.loaded end)
  group("by type", function(x) return x.commodity end)
  group("by AH ready at send", function(x) return "ready " .. tostring(x.tries[1] and x.tries[1].ready) end)
  -- what the AH said after first tries that failed vs worked
  local seen = { fail = {}, ok = {} }
  for _, x in ipairs(L.items) do
    local t = x.tries[1]
    if t then
      local s = firstOK(x) and seen.ok or seen.fail
      for _, e in ipairs(t.events) do s[e[1]] = (s[e[1]] or 0) + 1 end
    end
  end
  for _, k in ipairs({ "fail", "ok" }) do
    local parts = {}
    for ev, n in pairs(seen[k]) do parts[#parts + 1] = ev .. " " .. n end
    table.sort(parts)
    out[#out + 1] = ("events after first tries that %s: %s"):format(k == "fail" and "failed" or "worked",
      #parts > 0 and table.concat(parts, ", ") or "none")
  end
  local shown = 0
  for _, x in ipairs(L.items) do
    if not firstOK(x) and shown < 6 then
      shown = shown + 1
      local evs = {}
      for _, e in ipairs(x.tries[1].events) do evs[#evs + 1] = e[1] .. "+" .. e[2] end
      out[#out + 1] = ("  %s (pause %ss, loaded %s, %s): %s -> retry %s"):format(x.name, x.gap, x.loaded, x.commodity,
        #evs > 0 and table.concat(evs, " ") or "nothing", x.tries[2] and (x.tries[2].outcome or "?") or "-")
    end
  end
  out[#out + 1] = "Full log: SkillRouteDB.scanLog in SavedVariables\\SkillRoute.lua (after /reload or logout)."
  return out
end

-- What you pay on the AH (stackable goods: cloth, herbs, meat...) ---------------------
local pending -- { item, qty, total, money }
-- One browse list's rows, a page at a time: each item's lowest row so far in the list,
-- with the units of all its rows. Goods only (browsePriced). true: something was noted.
local listLow, listUnits = {}, {}
local function sawBrowse(rows)
  local changed
  for _, r in ipairs(rows) do
    local id = r.itemKey and r.itemKey.itemID
    local p = r.minPrice
    if id and p and p > 0 then
      local low = listLow[id]
      if low == nil then low = browsePriced(id) and math.huge or false; listLow[id] = low end -- once per item
      if low then
        listUnits[id] = (listUnits[id] or 0) + (r.totalQuantity or 0)
        if p < low then listLow[id] = p end
        changed = changed or {}
        changed[id] = true
      end
    end
  end
  for id in pairs(changed or {}) do Prices.Saw(id, { { listLow[id], listUnits[id] } }, true) end
  return changed ~= nil
end

-- Whose browse list the AH holds: the AH window's own search (yours) or another addon's
-- (a sniper's rounds, every few seconds). Every new list starts with
-- C_AuctionHouse.SendBrowseQuery; the window's goes through AuctionHouseFrame:SendBrowseQuery,
-- which marks it as yours just after.
local windowBrowse, hookedWindow = false, nil
local function hookWindow()
  local w = AuctionHouseFrame
  if not w or hookedWindow == w or type(w.SendBrowseQuery) ~= "function" then return end
  hookedWindow = w
  hooksecurefunc(w, "SendBrowseQuery", function() windowBrowse = true end)
end

local function hookAH()
  AH = C_AuctionHouse
  if not AH or Prices.hooked then return end
  Prices.hooked = true
  if AH.SendBrowseQuery then
    hooksecurefunc(AH, "SendBrowseQuery", function(q) windowBrowse = false; foreignSearch(q) end)
  end
  if AH.SendSearchQuery then hooksecurefunc(AH, "SendSearchQuery", function() foreignSearch({ searchString = "x" }) end) end
  if AH.StartCommoditiesPurchase then
    hooksecurefunc(AH, "StartCommoditiesPurchase", function(item, qty)
      pending = { item = item, qty = qty }
    end)
  end
  if AH.ConfirmCommoditiesPurchase then
    hooksecurefunc(AH, "ConfirmCommoditiesPurchase", function(item, qty)
      if pending and pending.item == item then pending.money = GetMoney(); pending.qty = qty or pending.qty end
    end)
  end
end

-- A Scan button on the auction house window itself (title bar, top left), so it's there
-- whichever SkillRoute window is open. Its label shows the scan's progress.
local ahBtn
local function attachButton()
  local parent = AuctionHouseFrame or AuctionFrame
  if not parent or ahBtn then return end
  ahBtn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  ahBtn:SetSize(150, 20)
  ahBtn:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -1)
  ahBtn:SetFrameLevel(parent:GetFrameLevel() + 5) -- parent's strata, so a window in front covers it
  ahBtn:SetScript("OnClick", function() Prices.Scan() end)
  ahBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetText("SkillRoute: scan the auction house")
    GameTooltip:AddLine("Reads the lowest price of everything listed, in one search. SkillRoute uses the freshest price it has for each item.", 1, 1, 1, true)
    local b = Prices.Book()
    if b.t then GameTooltip:AddLine(("Last scan: %s, %d items."):format(date("%b %d %H:%M", b.t), b.count or 0), 0.6, 0.6, 0.6, true) end
    GameTooltip:Show()
  end)
  ahBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  Prices.OnStatus(function(text)
    if not ahBtn then return end
    -- short labels: the button is narrow ("Scanning 28000", "Saving 60%")
    local label = text and (text:match("(%d+/%d+)") and ("Pricing " .. text:match("(%d+/%d+)"))
                            or text:match("(%d+) items") and ("Scanning " .. text:match("(%d+) items"))
                            or text:match("(%d+%%)") and ("Saving " .. text:match("(%d+%%)"))
                            or "Scanning...")
    ahBtn:SetText(label or "SkillRoute: Scan AH")
    if text then ahBtn:Disable() else ahBtn:Enable() end
  end)
  ahBtn:SetText("SkillRoute: Scan AH")
end

local f = CreateFrame("Frame")
for _, ev in ipairs({ "PLAYER_LOGIN", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
  "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE",
  "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
  "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED",
  "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED",
  "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED" }) do
  pcall(f.RegisterEvent, f, ev) -- an event this client doesn't have is just skipped
end
f:SetScript("OnEvent", function(_, ev, a, b)
  if scan and scan.phase == "depth" and ev ~= "AUCTION_HOUSE_SHOW" then logEvent(ev, a) end
  if ev == "PLAYER_LOGIN" or ev == "AUCTION_HOUSE_SHOW" then
    hookAH()
    if ev == "PLAYER_LOGIN" and not Prices.sniperTicker and C_Timer and C_Timer.NewTicker then
      Prices.sniperTicker = C_Timer.NewTicker(SNIPER_POLL, function() pcall(Prices.SniperPoll) end)
    end
    if ev == "AUCTION_HOUSE_SHOW" then
      local ok, err = pcall(attachButton)
      if not ok then Core.ReportError("AH scan button", err) end
      hookWindow()
    end
  elseif ev == "AUCTION_HOUSE_CLOSED" then
    if scan and scan.phase == "depth" then
      stop(summary((" + %d materials priced for the amounts you need before the AH closed"):format(scan.priced)))
      Core.InvalidatePatterns(); Core.Changed()
    elseif scan then stop("auction house closed; scan cancelled, nothing saved.") end
    pending = nil
  elseif ev == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or ev == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    if scan then nextPage()
    -- A search (yours, or another addon's when no sniping addon shares its prices: then its
    -- rounds' prices come from it, buyouts only): goods it lists, at today's price. A new
    -- list is read once; each page after it from the event's own rows (the whole list
    -- is a new table per row each time: thousands in a gear round).
    elseif not Prices.SniperOn() or windowBrowse then
      local rows
      if ev == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" and type(a) == "table" then rows = a
      elseif AH.GetBrowseResults then
        rows = AH.GetBrowseResults()
        if ev == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then listLow, listUnits = {}, {} end
      end
      if rows and sawBrowse(rows) then sawSome() end
    end
  elseif ev == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
    fire()
  elseif ev == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
    -- the AH dropped a request (sent too soon): send it again when it allows
    if scan and scan.phase == "depth" then Prices._resendDepth()
    elseif scan and scan.phase == "read" and scan.sentAt then
      whenReady(function()
        scan.sentAt = GetTime()
        if (scan.pages or 0) == 0 then -- the first search itself was dropped
          ours = true
          pcall(AH.SendBrowseQuery, { searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
          ours = false
        else AH.RequestMoreBrowseResults() end
      end)
    end
  elseif ev == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    local item = a
    if scan and scan.current and scan.current.item == item then Prices.DepthResult(item, readCommodity(item) or {})
    elseif item then Prices.Saw(item, readCommodity(item)); sawSome() end -- your own look at its listings
  elseif ev == "ITEM_SEARCH_RESULTS_UPDATED" or ev == "ITEM_SEARCH_RESULTS_ADDED" then
    local key = a
    local item = type(key) == "table" and key.itemID
    local vkey = Prices.VersionKey(key)
    if vkey then -- one version's listings: kept under that version, not as the item's price
      if not scan then
        local tiers, why = readItems(key, true, key.itemSuffix)
        if not (tiers and #tiers > 0) then -- nothing saved: why, for /dump (the newest only)
          Prices.Book().seenVerSkip = { key = vkey, why = why or "no listings of this version but yours", t = now() }
        end
        Prices.SawVersion(vkey, tiers)
        if ns.Tooltip and ns.Tooltip.Refresh then ns.Tooltip.Refresh(item) end
      end
    elseif item and scan and scan.current and scan.current.item == item then
      if ev == "ITEM_SEARCH_RESULTS_UPDATED" then Prices.DepthResult(item, readItems(key) or {}) end
    elseif item then
      Prices.Saw(item, readItems(key, true)); sawSome()
      if ns.Tooltip and ns.Tooltip.Refresh then ns.Tooltip.Refresh(item) end
    end
  elseif ev == "AUCTION_HOUSE_BROWSE_FAILURE" then
    if scan and scan.phase == "read" then stop("the auction house refused the scan; nothing saved. Try again in a moment.") end
  elseif ev == "COMMODITY_PRICE_UPDATED" then
    if pending then pending.total = b end -- (unitPrice, totalPrice)
  elseif ev == "COMMODITY_PURCHASE_SUCCEEDED" then
    if pending then
      local spent = pending.money and (pending.money - GetMoney()) or nil
      local total = pending.total or (spent and spent > 0 and spent) or nil
      Prices.RecordPaid(pending.item, pending.qty, total)
      Core.AddToMail(pending.item, pending.qty) -- AH purchases arrive by mail: don't buy them again
    end
    pending = nil
  elseif ev == "COMMODITY_PURCHASE_FAILED" then
    pending = nil
  end
end)
