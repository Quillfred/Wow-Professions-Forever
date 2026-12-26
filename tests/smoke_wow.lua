-- Loads the whole addon against a fake WoW API and drives the main paths, to catch
-- nil/typo errors outside the game. Run from the repo root: lua5.1 tests/smoke_wow.lua
local texts = {}
-- money text as words for comparing: colours stripped, the coin icons back to g / s / c
local function coins(t)
  t = t:gsub("|TInterface\\MoneyFrame\\UI%-GoldIcon[^|]*|t", "g"):gsub("|TInterface\\MoneyFrame\\UI%-SilverIcon[^|]*|t", "s")
       :gsub("|TInterface\\MoneyFrame\\UI%-CopperIcon[^|]*|t", "c")
  return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
-- Text fit: with the game font's widths (tools/font_metrics.py -> git-ignored .external),
-- every text the run sets is measured against the space it has. Skipped without the file.
local fit = { widths = nil, over = {}, wraps = {}, unsized = {} }
do
  local ok, w = pcall(dofile, ".external/fonts/friz_widths.lua")
  if ok then fit.widths = w end
end
local FONT = { GameFontNormal = 12, GameFontHighlight = 12, GameFontHighlightSmall = 10, GameFontNormalSmall = 10,
               GameFontDisableSmall = 10, GameFontNormalLarge = 16, GameFontHighlightLarge = 16, tooltip = 12, tipHeader = 14, GameTooltipText = 12 }
fit.FONT = FONT
-- width in UI units of text at a font size: colour codes dropped, |T..|t icons as drawn
function fit.width(text, size)
  if not fit.widths then return 0 end
  local w = 0
  text = tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  text = text:gsub("|T[^|]*|t", function(t)
    local h, iw, x = t:match("^|T[^:|]*:(%-?%d+):?(%-?%d*):?(%-?%d*)")
    h = tonumber(h) or 0; if h == 0 then h = size end
    iw = tonumber(iw) or 0; if iw == 0 then iw = h end
    w = w + iw + math.max(0, tonumber(x) or 0)
    return ""
  end)
  local longest = 0
  for line in (text .. "\n"):gmatch("(.-)\n") do
    local lw = 0
    for ch in line:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
      local c = ch:byte(1)
      if #ch == 2 then c = (ch:byte(1) % 32) * 64 + ch:byte(2) % 64
      elseif #ch == 3 then c = (ch:byte(1) % 16) * 4096 + (ch:byte(2) % 64) * 64 + ch:byte(3) % 64 end
      lw = lw + (fit.widths[c] or 0.6) * size
    end
    longest = math.max(longest, lw)
  end
  return w + longest
end
local function where(level)
  local i = debug.getinfo(level, "Sl")
  return i and (i.short_src:gsub("^.*SkillRoute/", "") .. ":" .. i.currentline) or "?"
end
-- horizontal layout from SetPoint/SetSize, for texts sized by their anchors
local H = { LEFT = 0, TOPLEFT = 0, BOTTOMLEFT = 0, RIGHT = 1, TOPRIGHT = 1, BOTTOMRIGHT = 1, CENTER = 0.5, TOP = 0.5, BOTTOM = 0.5 }
local function edges(o, depth)
  depth = (depth or 0) + 1
  if depth > 30 or type(o) ~= "table" then return nil end
  local pts, w = rawget(o, "pts") or {}, rawget(o, "width")
  local l, r
  for _, p in ipairs(pts) do
    local rel = p.rel or rawget(o, "parent")
    local rl, rr = edges(rel, depth)
    if rl then
      local x = rl + (rr - rl) * (H[p.relPoint] or 0) + p.x
      local side = H[p.point] or 0
      if side == 0 then l = x elseif side == 1 then r = x elseif w then l = x - w / 2; r = x + w / 2 end
    end
  end
  if #pts == 0 then
    local par = rawget(o, "parent")
    local pl = par and edges(par, depth)
    l = pl or 0
  end
  if l and not r and w then r = l + w end
  if r and not l and w then l = r - w end
  if l and r then return l, r end
  return nil
end
fit.edges = edges
-- the wrap setting changed after the text was set: judge the text again
function fit.recheck(o)
  local k = rawget(o, "fitKey")
  if k then fit.over[k] = nil; fit.wraps[k] = nil; fit.note(o, rawget(o, "text")) end
end
function fit.note(o, v)
  if not (fit.widths and type(v) == "string" and v ~= "") then return end
  local kind, tw = rawget(o, "fitKind"), rawget(o, "width")
  if kind and not tw then local l, r = edges(o); tw = l and r - l end
  if kind and (not tw or tw <= 0) and os.getenv("FIT_UNSIZED") then
    local site = rawget(o, "site") or "?"
    local w = fit.width(v, kind == "btn" and 12 or (FONT[rawget(o, "font") or ""] or 12))
    if w > (fit.unsized[site] or {0})[1] then fit.unsized[site] = { w, v } end
  end
  if not kind or not tw or tw <= 0 then return end
  local size = kind == "btn" and 12 or (FONT[rawget(o, "font") or ""] or 12)
  local w = fit.width(v, size)
  local room = kind == "btn" and tw - (tw < 40 and 6 or 14) or tw
  local key = rawget(o, "site") .. " | " .. v
  rawset(o, "fitKey", key)
  local maxl = rawget(o, "maxLines")
  if maxl and maxl > 1 and not rawget(o, "nowrap") then
    if w > room * maxl * 0.95 then fit.over[key] = ("%d-line text needs ~%d lines (width %d)"):format(maxl, math.ceil(w / room), room) end
    return
  end
  if kind == "btn" or rawget(o, "nowrap") then
    if w > room + 0.5 then fit.over[key] = ("%s needs %d, has %d"):format(kind == "btn" and "button" or "one-line text", w, room) end
  elseif w > room + 0.5 then
    fit.wraps[key] = ("wraps to ~%d lines (width %d)"):format(math.ceil(w / room), room)
  end
end
local function stubObj()
  local o = { shown = false, text = "" }
  return setmetatable(o, { __index = function(t, k)
    if k == "IsShown" then return function(self) return self.shown end end
    if k == "Show" then return function(self) self.shown = true; if self.onShow then self.onShow(self) end end end
    if k == "Hide" then return function(self) self.shown = false; if self.OnHide then self.OnHide(self) end end end
    if k == "SetText" then return function(self, v) self.text = v; fit.note(self, v) end end
    if k == "SetSize" then return function(self, w, h) rawset(self, "width", w); rawset(self, "height", h) end end
    if k == "SetPoint" then return function(self, point, a, b, c, d)
      local pts = rawget(self, "pts") or {}; rawset(self, "pts", pts)
      local rel, relPoint, x
      if type(a) == "table" then rel, relPoint, x = a, (type(b) == "string" and b or point), (type(b) == "string" and c or b)
      elseif type(a) == "string" then relPoint, x = a, b
      else relPoint, x = point, a end
      for i = #pts, 1, -1 do if pts[i].point == point then table.remove(pts, i) end end
      pts[#pts + 1] = { point = point, rel = rel, relPoint = relPoint, x = tonumber(x) or 0 }
      if rawget(self, "fitKey") then fit.recheck(self) end
    end end
    if k == "GetWidth" then return function(self) local l, r = fit.edges(self); return (l and r - l) or rawget(self, "width") or 0 end end
    if k == "GetStringWidth" then return function(self)
      return fit.width(rawget(self, "text") or "", FONT[rawget(self, "font") or ""] or 12) end end
    if k == "ClearAllPoints" then return function(self) rawset(self, "pts", {}) end end
    if k == "SetAllPoints" then return function(self, rel)
      rawset(self, "pts", { { point = "TOPLEFT", rel = rel, relPoint = "TOPLEFT", x = 0 }, { point = "BOTTOMRIGHT", rel = rel, relPoint = "BOTTOMRIGHT", x = 0 } }) end end
    if k == "SetWordWrap" then return function(self, on) rawset(self, "nowrap", not on); if on then fit.recheck(self) end end end
    if k == "SetMaxLines" then return function(self, n) rawset(self, "maxLines", n); if n == 1 then rawset(self, "nowrap", true) else fit.recheck(self) end end end
    if k == "GetText" then return function(self) return self.text end end
    if k == "RegisterForClicks" then return function() end end
    if k == "SetFrameStrata" then return function(self, v) rawset(self, "strata", v) end end
    if k == "SetToplevel" then return function(self, v) rawset(self, "toplevel", v) end end
    if k == "Raise" then return function(self) rawset(self, "raised", (rawget(self, "raised") or 0) + 1) end end
    if k == "GetFrameLevel" then return function(self) return rawget(self, "level") or 1 end end
    if k == "SetFrameLevel" then return function(self, v) rawset(self, "level", v) end end
    if k == "SetAlpha" then return function(self, a) rawset(self, "alpha", a) end end
    if k == "SetClampedToScreen" then return function(self, v) rawset(self, "clamped", v) end end
    if k == "SetWidth" then return function(self, w) rawset(self, "width", w) end end
    if k == "SetScript" then return function(self, n, f) if n == "OnShow" then self.onShow = f end; self[n] = f end end
    if k == "RegisterEvent" then return function(self, ev) local e = rawget(self, "events") or {}; rawset(self, "events", e); e[ev] = true end end
    if k == "CreateTexture" then return function(self) local o = stubObj(); rawset(o, "parent", self); return o end end
    if k == "CreateMaskTexture" then return function(self) local o = stubObj(); rawset(o, "parent", self); return o end end
    if k == "CreateFontString" then return function(t, _, _, font)
      local o = stubObj(); texts[#texts + 1] = o
      rawset(o, "parent", t); rawset(o, "fitKind", "fs"); rawset(o, "font", font); rawset(o, "site", where(3))
      return o end end
    return function() end
  end })
end
local frames = {}
_G.CreateFrame = function(kind, name, parent, template)
  local f = stubObj(); f.shown = true; frames[#frames + 1] = f -- WoW: new frames start shown
  if name then rawset(f, "name", name) end
  rawset(f, "parent", parent)
  if kind == "Button" and template == "UIPanelButtonTemplate" then rawset(f, "fitKind", "btn"); rawset(f, "site", where(3)) end
  return f
end -- WoW: new frames start shown
_G.UIParent, _G.UISpecialFrames, _G.SlashCmdList = stubObj(), {}, {}
rawset(UIParent, "width", 1920) -- the screen, for texts laid out from its edges
_G.tinsert = table.insert
_G.GameTooltip = stubObj()
-- every tooltip line the run shows: none names a website or another addon (checked at the end)
local tipText = {}
-- tooltip lines that don't wrap make the tooltip as wide as they are: none wider than this
local TIP_MAX = 400
for _, m in ipairs({ "SetText", "AddLine", "AddDoubleLine" }) do
  rawset(GameTooltip, m, function(_, a, b, ...)
    if type(a) == "string" then tipText[#tipText + 1] = a end
    if m == "AddDoubleLine" and type(b) == "string" then tipText[#tipText + 1] = b end
    if fit.widths and type(a) == "string" then
      local wrap = m == "AddLine" and select(3, ...) -- AddLine(text, r, g, b, wrap): b is r
      if m == "SetText" then wrap = select(4, ...) end
      local w = m == "AddDoubleLine" and fit.width(a, 12) + fit.width(b or "", 12) + 20
                or fit.width(a, m == "SetText" and 14 or 12)
      if not wrap and w > TIP_MAX then fit.over[where(3) .. " | tooltip: " .. a .. (m == "AddDoubleLine" and (" || " .. tostring(b)) or "")] =
        ("tooltip line %d wide"):format(w) end
    end
  end)
end
_G.C_Timer = { After = function(_, f) f() end }
local npcName = "Hgarth"
_G.UnitName = function(u) if u == "npc" then return npcName end return "Tester" end
_G.UnitFactionGroup = function() return "Horde" end
_G.GetRealZoneText = function() return "Stonetalon Mountains" end
_G.GetSubZoneText = function() return "Sun Rock Retreat" end
_G.time = os.time
_G.date = os.date
_G.C_Map = { GetBestMapForUnit = function() return 1442 end,
             GetPlayerMapPosition = function() return { GetXY = function() return 0.4723, 0.6181 end } end }
_G.GetRealmName = function() return "Forever" end
_G.debugprofilestop = function() return os.clock() * 1000 end
_G.GetProfessions = function() return 1, 2 end
_G.GetProfessionInfo = function(i)
  if i == 1 then return "Tailoring", 0, 110, 150, 0, 0, 197 end
  return "Herbalism", 0, 80, 150, 0, 0, 182
end
_G.IsPlayerSpell = function(id) return id == 3848 end
_G.GetItemCount = function(id) return id == 2592 and 40 or 0 end
_G.GetItemInfo = function() return nil end
_G.GetFactionInfoByID = function(f) if f == 609 then return "Cenarion Circle", "", 5 end end
local prices = {}
_G.Auctionator = { API = { v1 = {
  GetAuctionPriceByItemID = function(_, id) return prices[id] end,
  RegisterForDBUpdate = function() end } } }
-- trainer window with two services
_G.GetNumTrainerServices = function() return 3 end
_G.GetTrainerServiceInfo = function(i)
  if i == 3 then return "Tailoring", "Expert" end -- the rank-up service
  return i == 1 and "Earthen Vest" or "Robe of Power"
end
_G.GetTrainerServiceSkillReq = function(i) return "Tailoring", (i == 1 and 145) or (i == 2 and 160) or 125, true end
_G.GetTrainerServiceCost = function() return 1500 end
_G.GetTrainerServiceItemLink = function(i) return i == 1 and "|Hitem:7051::|h" or nil end
-- open profession window (modern API)
_G.C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionID = 197, skillLevel = 110, maxSkillLevel = 150 } end,
  GetAllRecipeIDs = function() return { 2963, 3848, 999999 } end,
  GetRecipeInfo = function(id) return { learned = true, relativeDifficulty = (id == 3848) and 1 or 3 } end,
}
_G.TradeSkillFrame = stubObj()

local ns = {}
_G.Minimap = setmetatable({ GetWidth = function() return 140 end, GetCenter = function() return 1000, 700 end,
  GetEffectiveScale = function() return 1 end }, { __index = function() return function() end end })
_G.GetCursorPosition = function() return 1000, 800 end -- straight above the minimap
-- every file the game loads, in the TOC's order (a new file can't be left out of the test)
local tocFiles = {}
for l in io.lines("SkillRoute/SkillRoute.toc") do
  local f = l:match("^([%w_]+)%.lua%s*$")
  if f then tocFiles[#tocFiles + 1] = f end
end
assert(#tocFiles >= 18, "files from the TOC")
for _, f in ipairs(tocFiles) do
  local chunk = assert(loadfile("SkillRoute/" .. f .. ".lua"))
  chunk("SkillRoute", ns)
end
-- fire events the way the client would
local Core, UI = ns.Core, ns.UI
SkillRouteDB = nil
Core.Char()
Core.ScanTrainer()
assert(SkillRouteDB.trainer[197][8764].req == 145, "Earthen Vest matched by created item -> classic version")
assert(SkillRouteDB.trainer[197][8764].cost == 1500)
-- no NPC GUID: nothing recorded about who teaches what
assert(not (SkillRouteDB.teaches and SkillRouteDB.teaches[197]), "no GUID, no teacher record")
do -- with a GUID the window's recipes are noted under that NPC id (made-up 999001)
  local savedGuid = _G.UnitGUID
  _G.UnitGUID = function(u) if u == "npc" then return "Creature-0-1-0-1-999001-0000ABCD" end end
  Core.ScanTrainer()
  assert(SkillRouteDB.teaches[197][999001][8764], "trainer window: Earthen Vest taught by NPC 999001")
  SkillRouteDB.teaches = nil
  _G.UnitGUID = savedGuid
end
local tr = SkillRouteDB.places.trainers[197].Hgarth
assert(tr and tr.ranks.Expert and tr.zone == "Stonetalon Mountains" and tr.x == 47.2 and tr.y == 61.8 and tr.faction == "Horde",
  "trainer name, rank, zone and coordinates recorded")
-- a vendor selling a pattern
local patItem = SkillRouteData.professions[197].recipes[1257487].pat[1] -- Runecloth Cuffs
npcName = "Kania"
_G.GetMerchantNumItems = function() return 1 end
_G.GetMerchantItemID = function() return patItem end
_G.GetMerchantItemInfo = function() return "Pattern", nil, 100000, 1, -1 end
Core.ScanMerchant()
local vp = Core.Place("vendor", patItem)
assert(vp and vp.npc == "Kania" and vp.price == 100000 and not vp.limited, "pattern vendor recorded")
assert(Core.FormatPlace(vp, true) == "Kania, Stonetalon Mountains, Sun Rock Retreat (47.2, 61.8)", Core.FormatPlace(vp, true))
-- Forever's client: no GetMerchantItemInfo / GetMerchantNumItems, only C_MerchantFrame
do
  local oldInfo, oldNum = _G.GetMerchantItemInfo, _G.GetMerchantNumItems
  _G.GetMerchantItemInfo, _G.GetMerchantNumItems = nil, nil
  _G.C_MerchantFrame = { GetNumItems = function() return 1 end,
                         GetItemInfo = function() return { name = "Pattern", price = 90000, stackCount = 1, numAvailable = 2 } end }
  npcName = "Kania2"
  local ok, err = pcall(Core.ScanMerchant)
  assert(ok, "vendor scan with the modern merchant API: " .. tostring(err))
  local e = SkillRouteDB.places.vendors[patItem].Kania2
  assert(e and e.price == 90000 and e.limited, "modern API: price and limited stock recorded")
  SkillRouteDB.places.vendors[patItem].Kania2 = nil
  _G.C_MerchantFrame, _G.GetMerchantItemInfo, _G.GetMerchantNumItems = nil, oldInfo, oldNum
  npcName = "Kania"
end
UnitFactionGroup = function() return "Alliance" end
assert(not Core.Place("vendor", patItem), "other faction's vendor not suggested")
UnitFactionGroup = function() return "Horde" end
npcName = "Hgarth"
Core.ScanRecipes()
assert(Core.Char().known[197][3848], "learned recipe recorded")
assert(Core.mismatch[197] == 0, "live colours match data at 110: got " .. tostring(Core.mismatch[197]))

-- no prices at all: plan must not invent any
local plan = Core.Plan(197, 300)
assert(plan.total == 0 and plan.unpriced > 0, "unpriced recipes skipped")
assert(next(plan.unpricedItems), "the reagents with no price are named")
-- prices for everything (3x vendor sell)
for id, it in pairs(SkillRouteData.items) do prices[id] = math.max(1, it[2]) * 3 end
plan = Core.Plan(197, 300)
assert(plan.skill == 110 and plan.unpriced == 0 and #plan.steps > 0)
local usedTrainer
for _, st in ipairs(plan.steps) do if st.spell == 8764 then usedTrainer = st end end
assert(not usedTrainer or (usedTrainer.from >= 145 and usedTrainer.learn == "trainer"), "scanned trainer level used")
print(("plan 110->300: %d steps, buy %d items, %.1f ms"):format(#plan.steps, #plan.shopping.buy, plan.ms))
local again = Core.Plan(197, 300) -- same inputs: cached pattern choice
assert(math.abs(again.total - plan.total) < 1, "cached pattern choice reproduces the plan")
print(("re-plan with cached patterns: %.1f ms"):format(again.ms))
Core.InvalidatePatterns()

-- UI: open, both modes, cycle, slash commands
SlashCmdList.SKILLROUTE("")
assert(UI.IsShown())
SlashCmdList.SKILLROUTE("overtime 10"); assert(ns.Core.Char().bonus == 0.1 and SkillRouteDB.settings.bonus == nil, "overtime is per character")
do -- the old account-wide value moves to the first character, others start at 0
  local me = ns.Core.Char(); local mine = me.bonus
  me.bonus = nil; SkillRouteDB.settings.bonus = 0.05
  assert(ns.Core.Bonus() == 0.05 and SkillRouteDB.settings.bonus == nil, "migrated to this character")
  local saved = _G.UnitName; _G.UnitName = function() return "Alt" end
  assert(ns.Core.Bonus() == 0, "an alt has its own (none)")
  _G.UnitName = saved; me.bonus = mine
end
SlashCmdList.SKILLROUTE("estimate on"); assert(SkillRouteDB.settings.estimate == true)
SlashCmdList.SKILLROUTE("help")
SlashCmdList.SKILLROUTE("cdmats on"); assert(SkillRouteDB.settings.cdmats == true)
SlashCmdList.SKILLROUTE("cdmats off"); assert(SkillRouteDB.settings.cdmats == false)
UI.Refresh()
UI._state.mode = "shopping"; UI.Refresh(); UI._state.mode = "route"
UI.AttachButton()
do
  local route
  for _, f in ipairs(frames) do if f.text == "Route" then route = f end end
  assert(route, "Route button on the profession window")
  assert(rawget(route, "strata") == nil and route.level == (ProfessionsFrame or TradeSkillFrame):GetFrameLevel() + 5,
    "Route button: the profession window's strata, a few levels above it")
end
-- the route window resizes: grip, bounds, saved size, reset; the skill bar follows the width
do
  local f
  for _, fr in ipairs(frames) do if rawget(fr, "name") == "SkillRouteFrame" then f = fr end end
  assert(f and f.resizeGrip, "route window has a resize grip")
  local savedUIP = _G.UIParent
  _G.UIParent = setmetatable({ GetWidth = function() return 1920 end, GetHeight = function() return 1080 end },
    { __index = savedUIP })
  local S = SkillRouteDB.settings
  local savedSize, savedPos = S.routeSize, S.routePos
  S.routeSize = nil
  assert(select(1, UI.RouteSize()) == 600 and select(2, UI.RouteSize()) == 590, "first size: 600 x 590")
  S.routeSize = { 900, 800 }
  assert(select(1, UI.RouteSize()) == 900 and select(2, UI.RouteSize()) == 800, "saved size comes back")
  S.routeSize = { 300, 200 }
  assert(select(1, UI.RouteSize()) == 600 and select(2, UI.RouteSize()) == 590, "never under the minimum")
  S.routeSize = { 5000, 5000 }
  assert(select(1, UI.RouteSize()) == 1920 and select(2, UI.RouteSize()) == 1080, "never over the screen")
  -- bounds: SetResizeBounds when the client has it, else SetMinResize/SetMaxResize, else none
  local got = {}
  UI.RouteBounds({ SetResizeBounds = function(_, a, b, c, d) got.rb = { a, b, c, d } end,
    GetWidth = function() return 700 end, GetHeight = function() return 600 end })
  assert(got.rb and got.rb[1] == 600 and got.rb[2] == 590 and got.rb[3] == 1920 and got.rb[4] == 1080, "SetResizeBounds used")
  got = {}
  UI.RouteBounds({ SetMinResize = function(_, a, b) got.min = { a, b } end, SetMaxResize = function(_, a, b) got.max = { a, b } end,
    GetWidth = function() return 700 end, GetHeight = function() return 600 end })
  assert(got.min and got.min[1] == 600 and got.max and got.max[1] == 1920, "older client: SetMinResize/SetMaxResize")
  local shrunk
  UI.RouteBounds({ GetWidth = function() return 2500 end, GetHeight = function() return 600 end,
    SetSize = function(_, w, h) shrunk = { w, h } end })
  assert(shrunk and shrunk[1] == 1920 and shrunk[2] == 600, "no bounds API: no error, still kept on screen")
  UI.Resizable({}) -- a client without sizing at all: nothing happens, no error
  -- drag the grip: the size and the place are saved, the window anchored again
  rawset(f, "StopMovingOrSizing", function() end)
  rawset(f, "GetWidth", function() return 812.4 end); rawset(f, "GetHeight", function() return 700 end)
  rawset(f, "GetLeft", function() return 100 end); rawset(f, "GetTop", function() return 900 end)
  f.resizeGrip.OnMouseDown(f.resizeGrip, "LeftButton")
  f.resizeGrip.OnMouseUp(f.resizeGrip)
  assert(S.routeSize[1] == 812 and S.routeSize[2] == 700, "grip: size saved")
  assert(S.routePos[1] == 100 and S.routePos[2] == 900, "grip: place saved")
  -- the skill bar follows the window's width (22 px each side)
  rawset(f, "GetWidth", nil); rawset(f, "GetHeight", nil)
  f.OnSizeChanged(f, 812, 700)
  local bar
  for _, fr in ipairs(frames) do if rawget(fr, "SetBarWidth") then bar = fr end end
  assert(bar and rawget(bar, "width") == 768, "skill bar: window width - 44")
  f.OnSizeChanged(f, 600, 590)
  assert(rawget(bar, "width") == 556, "skill bar back to 556 at the first size")
  SlashCmdList.SKILLROUTE("window reset")
  assert(S.routeSize == nil and S.routePos == nil, "/sr window reset clears size and place")
  assert(rawget(f, "width") == 600 and rawget(f, "height") == 590, "/sr window reset: first size")
  rawset(f, "StopMovingOrSizing", nil); rawset(f, "GetLeft", nil); rawset(f, "GetTop", nil)
  S.routeSize, S.routePos = savedSize, savedPos
  _G.UIParent = savedUIP
end
-- "Buy route mats" at a vendor: what the routes still need, limited stock, bundles, money
do
  local V = ns.Vendor
  do -- the next steps' needs (as the bank button), vendor-sold only, minus the bank too
    local H, items = ns.Helpers, SkillRouteData.items
    local sB, sHave, sBags = H.BagNeeds, Core.Have, Core.InBags
    items[900101], items[900102], items[900103] = { "Made-up Thread", 1, 10 }, { "Made-up Vial", 1, 4 }, { "Made-up Ore", 5, nil }
    H.BagNeeds = function() return { [900101] = 30, [900102] = 5, [900103] = 4 } end -- already minus bags
    Core.Have = function(item) return item == 900101 and 12 or item == 900102 and 9 or 0 end
    Core.InBags = function(item) return item == 900102 and 2 or 0 end
    local n = V.RouteNeeds()
    assert(n[900101] == 18 and n[900102] == nil and n[900103] == nil,
      "30 - 12 in the bank = 18; vials: 7 in the bank cover 5; ore isn't vendor-sold")
    H.BagNeeds, Core.Have, Core.InBags = sB, sHave, sBags
    items[900101], items[900102], items[900103] = nil, nil, nil
  end
  local saved = { V.RouteNeeds, Core.AHPrice, _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.C_MerchantFrame,
    _G.BuyMerchantItem, _G.GetMerchantItemMaxStack, _G.GetMoney, Core.InBags, _G.MerchantFrame }
  -- made-up vendor: slot 1 thread (1 per buy, 5c), 2 vials in bundles of 5 (20c a bundle),
  -- 3 a limited dye (2 left, 1s each), 4 a currency item, 5 something the routes don't use
  local goods = {
    { id = 900101, info = { price = 5, stackCount = 1, numAvailable = -1 } },
    { id = 900102, info = { price = 20, stackCount = 5, numAvailable = -1 } },
    { id = 900103, info = { price = 100, stackCount = 1, numAvailable = 2 } },
    { id = 900104, info = { price = 0, stackCount = 1, numAvailable = -1, hasExtendedCost = true } },
    { id = 900105, info = { price = 7, stackCount = 1, numAvailable = -1 } },
  }
  _G.GetMerchantNumItems = function() return #goods end
  _G.GetMerchantItemID = function(i) return goods[i].id end
  _G.C_MerchantFrame = { GetItemInfo = function(i) return goods[i].info end }
  _G.GetMerchantItemMaxStack = function(i) return i == 1 and 20 or 1 end
  local bought, bags, money = {}, {}, 100000
  _G.BuyMerchantItem = function(i, n) bought[#bought + 1] = { i, n }; bags[goods[i].id] = (bags[goods[i].id] or 0) + n end
  _G.GetMoney = function() return money end
  Core.InBags = function(item) return bags[item] or 0 end
  Core.AHPrice = function() return nil end
  V.RouteNeeds = function() return { [900101] = 45, [900102] = 12, [900103] = 5, [900104] = 3, [900199] = 9 } end
  local rows, total = V.Offer(V.RouteNeeds())
  local by = {}
  for _, r in ipairs(rows) do by[r.item] = r end
  assert(#rows == 3, "three of the needs are sold for money here: " .. #rows)
  assert(by[900101].units == 45 and by[900101].cost == 225, "thread: 45 at 5c")
  assert(by[900102].units == 15 and by[900102].cost == 60, "vials: whole bundles (3 x 5 for 12)")
  assert(by[900103].units == 2 and by[900103].cost == 200, "limited dye: only the 2 it has")
  assert(total == 485, "total shown before buying: " .. total)
  -- cheaper on the AH: left to the shopping list
  Core.AHPrice = function(item) return item == 900101 and 4 or nil end
  rows = V.Offer(V.RouteNeeds())
  assert(#rows == 2, "thread is cheaper on the AH: not bought here")
  Core.AHPrice = function() return nil end
  -- the click: calls of at most the slot's largest stack, whole bundles
  local queued = {}
  local savedAfter = C_Timer.After
  C_Timer.After = function(_, fn) queued[#queued + 1] = fn end
  local realPrint, said = print, {}
  _G.print = function(m) said[#said + 1] = m end
  assert(V.Buy() == 485, "spent the total")
  for _, fn in ipairs(queued) do fn() end
  local calls = {}
  for _, b in ipairs(bought) do calls[#calls + 1] = b[1] .. "x" .. b[2] end
  table.sort(calls)
  assert(table.concat(calls, " ") == "1x20 1x20 1x5 2x5 2x5 2x5 3x1 3x1", table.concat(calls, " "))
  assert(bags[900101] == 45 and bags[900102] == 15 and bags[900103] == 2, "all of it arrived")
  assert(said[#said]:find("bought"), tostring(said[#said]))
  -- not enough money: buys what it can, and says so
  bought, bags, money, said, queued = {}, {}, 100, {}, {}
  V.RouteNeeds = function() return { [900101] = 30 } end
  assert(V.Buy() == 100, "20 threads for 100c")
  for _, fn in ipairs(queued) do fn() end
  assert(bags[900101] == 20 and said[#said]:find("Not enough money"), tostring(said[#said]))
  -- the bag count lags the purchase (Forever): report once it's counted, never buy twice
  local lagging = {}
  _G.BuyMerchantItem = function(i, n) bought[#bought + 1] = { i, n }; lagging[goods[i].id] = (lagging[goods[i].id] or 0) + n; money = money - n * goods[i].info.price / goods[i].info.stackCount end
  bought, bags, money, said, queued = {}, {}, 100000, {}, {}
  V.RouteNeeds = function() return { [900103] = 2 } end
  assert(V.Buy() == 200 and #said == 0, "nothing said before the bags count it: " .. tostring(said[1]))
  local calls1 = #bought
  assert(V.Buy() == 0 and #bought == calls1 and said[#said]:find("still waiting"), "a second click buys nothing while it arrives")
  bags[900103] = 1; V.CheckArrivals()
  assert(not said[2], "half counted: still waiting")
  bags[900103] = 2; V.CheckArrivals()
  assert(said[2] and said[2]:find("bought 2 "), tostring(said[2]))
  for _, fn in ipairs(queued) do fn() end
  assert(#said == 2, "the timeout of a reported purchase says nothing")
  -- never counted: after the wait, paid but not in the bags (not "bags full")
  bought, bags, said, queued = {}, {}, {}, {}
  V.Buy(); for _, fn in ipairs(queued) do fn() end
  assert(said[1] and said[1]:find("paid") and not said[1]:find("bags full"), tostring(said[1]))
  -- nothing arrived and no money spent: bags full
  _G.BuyMerchantItem = function(i, n) bought[#bought + 1] = { i, n } end
  bought, bags, said, queued = {}, {}, {}, {}
  V.Buy(); for _, fn in ipairs(queued) do fn() end
  assert(said[1] and said[1]:find("bags full"), tostring(said[1]))
  -- nothing needed here: no button
  V.RouteNeeds = function() return {} end
  _G.MerchantFrame = setmetatable({ IsShown = function() return true end }, { __index = function() return function() end end })
  V.Update()
  assert(not (_G.SkillRouteVendorButton and _G.SkillRouteVendorButton.shown), "no button when the vendor has nothing for you")
  V.RouteNeeds = function() return { [900103] = 1 } end
  local made
  local savedCF = _G.CreateFrame
  _G.CreateFrame = function(...) local fr = savedCF(...); if select(2, ...) == "SkillRouteVendorButton" then made = fr end; return fr end
  V.Update()
  _G.CreateFrame = savedCF
  assert(made and rawget(made, "strata") == "MEDIUM" and rawget(made, "toplevel") == true and (rawget(made, "raised") or 0) > 0,
    "the button: MEDIUM, toplevel, raised when shown")
  assert(made.text:find("Buy route mats"), tostring(made.text))
  _G.print, C_Timer.After = realPrint, savedAfter
  V.RouteNeeds, Core.AHPrice, _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.C_MerchantFrame,
    _G.BuyMerchantItem, _G.GetMerchantItemMaxStack, _G.GetMoney, Core.InBags, _G.MerchantFrame = unpack(saved, 1, 10)
end
-- The Professions window: overview cards and the recipe collection
do
  local B, Data = ns.Book, SkillRouteData
  local saved = { Core.Skills, Core.Plan, Core.KnownSet, Core.Price, Core.NearestRecipeTrainer, Core.Waypoint }
  Core.Skills = function() return { [164] = { rank = 40, max = 75 } } end
  Core.KnownSet = function() return { [2661] = true } end
  Core.Price = function(item) return item == 2840 and 10 or nil end -- made-up: only one material priced
  local planned
  Core.Plan = function(line, target) planned = target; return { total = 12345, estimated = true } end
  local lines = B.Lines()
  assert(#lines == 1 and lines[1] == 164, "your crafting professions")
  local list = B.Recipes(164)
  local by, order = {}, {}
  for i, d in ipairs(list) do by[d.spell] = d; order[d.spell] = i end
  assert(by[2660].known and by[2660].learn == 0 and by[2660].source == "Known from the start", "a starting recipe")
  assert(by[2661].known and not by[2662].known, "known from the set")
  assert(by[2662].learn == 15 and by[2662].source:find("^Trainer"), "trainer recipe, learned at 15: " .. by[2662].source)
  assert(order[2660] < order[2662] and order[2662] < order[2661], "sorted by learn skill")
  assert(by[2662].cost == 40 and by[2661].cost == 60, "one craft at today's prices (4 and 6 at 10c)")
  local drop = Data.professions[171].recipes[2333]
  assert(B.Source(drop):find("Pattern: Drop"), B.Source(drop))
  assert(B.Source({ src = "p", pat = { 728 } }) == "Vendor pattern (Alliance only)", B.Source({ src = "p", pat = { 728 } }))
  assert(B.Source({ src = "q" }) == "Quest" and B.Source({ src = "x", from = "Quest" }) == "Quest")
  -- the waypoint: worked out on click, from the recipe's source
  local asked
  Core.NearestRecipeTrainer = function(line, spell, at) asked = { line, spell, at }; return { npc = "Made-up Smith", ui = 1, x = 50, y = 50 } end
  local loc = B.SourcePlace(164, 2662)
  assert(loc and loc.npc == "Made-up Smith" and asked[2] == 2662 and asked[3] == 15, "trainer place for a trainer recipe")
  assert(B.SourcePlace(164, 2660) == nil, "a starting recipe has no place")
  -- the overview: skill, known count, route cost to your target
  local ov = B.Overview()
  local total = 0
  for _ in pairs(Data.professions[164].recipes) do total = total + 1 end
  assert(#ov == 1 and ov[1].rank == 40 and ov[1].target == 300 and planned == 300, "planned to 300, like the route window")
  assert(ov[1].cost == 12345 and ov[1].est == true and ov[1].total == total, "cost and recipe count")
  local nStart = 0
  for _, r in pairs(Data.professions[164].recipes) do if r.src == "a" then nStart = nStart + 1 end end
  assert(ov[1].known == nStart + 1, "known: the set plus starting recipes")
  -- the window: overview, then recipes, the filter, a click
  B.Open("overview")
  assert(B.IsShown() and B.Refresh() == 1, "one card")
  B.Open("recipes", 164)
  assert(B.Refresh() == total, "every recipe listed")
  B._state.hideKnown = true
  assert(B.Refresh() == total - nStart - 1, "not known only")
  B._state.hideKnown = false
  local wp
  Core.Waypoint = function(l) wp = l end
  B.Refresh()
  local clicked = false
  for _, f in ipairs(frames) do
    local d = rawget(f, "data")
    if d and d.spell == 2662 and f.OnClick then f.OnClick(f); clicked = true end
  end
  assert(clicked and wp and wp.npc == "Made-up Smith", "click: waypoint to the trainer")
  do -- then a recipe with no place: the arrow this window set is cleared, another one is named
    local A = ns.Arrow
    local sT, sC = A.Target, A.Clear
    local target = { title = "Made-up Smith" }
    local cleared = false
    A.Target = function() return target end
    A.Clear = function() cleared = true; target = nil end
    local function click(spell)
      for _, f in ipairs(frames) do
        local d = rawget(f, "data")
        if d and d.spell == spell and f.OnClick then f.OnClick(f); return end
      end
    end
    local realPrint, said = print, {}
    _G.print = function(m) said[#said + 1] = m end
    click(2662) -- the trainer again: our arrow
    click(2660) -- starting recipe: no place
    assert(cleared and said[#said]:find("Arrow to Made%-up Smith cleared"), tostring(said[#said]))
    target, cleared = { title = "Route trainer" }, false -- an arrow set by the route window
    click(2660)
    assert(not cleared and said[#said]:find("still points to Route trainer"), tostring(said[#said]))
    _G.print, A.Target, A.Clear = realPrint, sT, sC
  end
  SlashCmdList.SKILLROUTE("overview")
  assert(B._state.view == "overview", "/sr overview")
  SlashCmdList.SKILLROUTE("overview")
  assert(not B.IsShown(), "/sr overview again closes it")
  Core.Skills, Core.Plan, Core.KnownSet, Core.Price, Core.NearestRecipeTrainer, Core.Waypoint = unpack(saved, 1, 6)
end
SlashCmdList.SKILLROUTE("") -- close
assert(not UI.IsShown())
assert(Core.Standing(609) == 4 and Core.Standing(576) == nil, "standing from GetFactionInfoByID (standingID - 1)")
-- tools: Enchanting without rods -> route rows tell you to craft them
do
  local Planner = ns.Planner
  local D = SkillRouteData
  local pl = Planner.Plan({ recipes = D.professions[333].recipes, items = D.items, tools = D.tools,
    skill = 130, target = 225, maxSkill = 225, known = {}, trainer = {},
    price = function(id) if id == 6339 or id == 11130 or id == 11145 or id == 16207 then return nil end return Core.Price(id) end,
    hasTool = function(k) return k == 373 or k == 374 end })
  local crafted = {}
  for k, u in pairs(pl.unlocks) do if u.kind == "tool" and u.craftSpell then crafted[#crafted + 1] = u.name end end
  table.sort(crafted)
  assert(#crafted >= 1, "rods crafted when they can't be bought")
  print("rods to craft 130->225: " .. table.concat(crafted, ", "))
end
-- and the window shows "Craft 1 x Runed ... Rod" as a route row
do
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Enchanting", 0, 130, 225, 0, 0, 333 end
  for _, id in ipairs({ 6339, 11130, 11145, 16207 }) do prices[id] = nil end
  SkillRouteDB.settings.estimate = false -- no guessed rod prices: they must be crafted
  UI.Toggle(333)
  local found
  for _, t in ipairs(texts) do
    if type(rawget(t, "text")) == "string" and t.text:find("Craft 1 x Runed ", 1, true) then found = t.text end
  end
  assert(found, "route shows a 'Craft 1 x Runed ... Rod' row")
  print("route row: " .. found:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  -- rank sections: a header per rank ("Expert" at 130 of 225), each drawn as a card
  local heads = {}
  for _, t in ipairs(texts) do
    local s = rawget(t, "text")
    if s == "Expert" or s == "Artisan" or s == "Journeyman" then heads[#heads + 1] = s end
  end
  assert(heads[1] == "Expert" and UI._body(), "route has rank sections, in the list's card")
  print(("rank sections: %s"):format(table.concat(heads, ", ")))
  -- every profession's header gets its picture: the wide card, or (First Aid, Cooking,
  -- Fishing: only a tall card) its drawing at its own proportions
  local box = CreateFrame("Frame")
  local tallOnes = {}
  for line in pairs(ns.Look.ICON) do
    local ok, tall = ns.Look.HeaderArt(box:CreateTexture(), line, 582, 104, box:CreateTexture(), box)
    assert(ok, "header art for " .. line)
    if tall then tallOnes[#tallOnes + 1] = line end
  end
  table.sort(tallOnes)
  assert(table.concat(tallOnes, ",") == "129,185,356", "tall art only for First Aid, Cooking, Fishing: " .. table.concat(tallOnes, ","))
  UI.Toggle() -- close
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
end

-- auto open/close with the profession window
local evf
for _, f in ipairs(frames) do local e = rawget(f, "events"); if e and e.TRADE_SKILL_SHOW and e.ADDON_LOADED then evf = f end end
assert(evf and evf.events.TRADE_SKILL_CLOSE, "events registered")
local function fire(ev, ...) evf.OnEvent(evf, ev, ...) end
-- an error saved by an older version is dropped on load; a current one is kept, with
-- its version, and /sr check shows it
_G.C_AddOns = { GetAddOnMetadata = function(_, k) if k == "Version" then return "9.9.9" end end }
SkillRouteDB.lastError, SkillRouteDB.lastErrorVersion = "MERCHANT_SHOW: old", "0.23.1"
fire("ADDON_LOADED", "SkillRoute")
assert(SkillRouteDB.lastError == nil, "an older version's error is cleared on load")
Core.ReportError("TEST", "boom")
assert(SkillRouteDB.lastErrorVersion == "9.9.9", "error tagged with the version")
fire("ADDON_LOADED", "SkillRoute")
assert(SkillRouteDB.lastError == "TEST: boom", "a current version's error is kept")
SkillRouteDB.lastError, SkillRouteDB.lastErrorVersion, SkillRouteDB.lastErrorTime = nil, nil, nil
_G.C_AddOns = nil
assert(not UI.IsShown())
-- the mini panel docks to the profession window by default, instead of the full window
do
  local M = ns.Mini
  fire("TRADE_SKILL_SHOW")
  assert(M.IsShown() and not UI.IsShown(), "mini panel, not the full window")
  local main, head
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" then
      if v:find("^Craft |cffffffff%d+ x|r") or v:find("^|cffffd100Train") or v:find("^|cffffd100Buy") then main = v end
      if v:find("steps? left$") then head = v end
    end
  end
  assert(main and head, "next step and steps left shown: " .. tostring(main) .. " / " .. tostring(head))
  local plan = Core.Plan(197, Core.Char().targets[197] or 300)
  local e = M.Entries(plan)
  assert(#e > 2 and e[1].text, "route entries")
  local kinds = {}
  for _, x in ipairs(e) do kinds[x.kind] = true end
  assert(kinds.craft and kinds.rank, "crafts and rank-ups in order")
  local rankE
  for _, x in ipairs(e) do if x.kind == "rank" then rankE = x; break end end
  assert(rankE.loc and rankE.loc.npc, "a rank-up step knows where to go (click: waypoint)")
  local ann = Core.NPCLocation(11073)
  ann.note = SkillRouteData.npcNotes[11073]
  local w = Core.Where(ann)
  assert(ann.cx and w and w:find("Uldaman entrance", 1, true), "Annora: placed at the Uldaman entrance: " .. tostring(w))
  -- an unlearned step: the mini panel says exactly what the full route says
  local learnStep
  for _, x in ipairs(e) do if x.kind == "craft" and x.st.learn then learnStep = x.st; break end end
  assert(learnStep, "the test route has a step to learn")
  local _, _, _, learnText = UI.StepTip(plan, learnStep)
  local note = M.LearnNote(plan, learnStep)
  assert(learnText ~= "" and note == UI.Plain(learnText) and not note:find("|c", 1, true),
    "mini matches the full route: " .. tostring(note) .. " vs " .. tostring(learnText))
  print("mini = full route: " .. note)
  M.Refresh() -- live update path runs
  do -- the step's recipe needs a station (Anvil, Forge): Craft buttons off, back on once you're at one (window open)
    local savedT, at, savedKnown, savedCN = _G.C_TradeSkillUI, false, Core.IsRecipeKnown, Core.CraftableNow
    Core.IsRecipeKnown = function() return true end
    Core.CraftableNow = function() return 5 end -- materials in your bags: only the station decides
    _G.C_TradeSkillUI = setmetatable({ GetRecipeRequirements = function()
      return { { name = "Blacksmith Hammer", met = true }, { name = "Forge", met = at } } end }, { __index = savedT })
    local craft1
    for _, f in ipairs(frames) do if rawget(f, "text") == "Craft 1" then craft1 = f end end
    assert(craft1, "the Craft 1 button")
    rawset(craft1, "Enable", function(self) self.enabled = true end)
    rawset(craft1, "Disable", function(self) self.enabled = false end)
    M.Refresh()
    assert(craft1.enabled == false, "away from the station: Craft 1 is off")
    local function needs()
      for _, t in ipairs(texts) do
        local v = rawget(t, "text")
        if type(v) == "string" and v:find("Needs: Forge", 1, true) then return true end
      end
    end
    assert(needs(), "a missing forge is named")
    local pf
    for _, f in ipairs(frames) do if rawget(f, "OnUpdate") and rawget(f, "onShow") then pf = f end end
    assert(pf, "the mini panel watches for a forge")
    for _, t in ipairs(texts) do if rawget(t, "text") and t.text:find("Needs: Forge", 1, true) then t.text = "" end end
    at = true
    pf.OnUpdate(pf, 0.2); assert(not needs(), "nothing redrawn yet")
    pf.OnUpdate(pf, 0.4)
    local cleared = not needs()
    assert(craft1.enabled == true, "at the station: Craft 1 is on")
    at = false
    pf.OnUpdate(pf, 0.6)
    assert(cleared and needs() and craft1.enabled == false, "redrawn when you walk up to a forge, and away again")
    -- no API to ask: the buttons stay on, and the panel says where to craft
    _G.C_TradeSkillUI = setmetatable({ GetRecipeRequirements = false }, { __index = savedT })
    local spell = ns.Mini.Entries(Core.Plan(197, Core.Char().targets[197] or 300))[1].st.spell
    local rec = SkillRouteData.professions[197].recipes[spell]
    local savedFo = rec.fo
    rec.fo = 2265 -- a Loom
    M.Refresh()
    local where
    for _, t in ipairs(texts) do if rawget(t, "text") and t.text:find("Craft at a Loom", 1, true) then where = true end end
    assert(where and craft1.enabled == true, "can't tell: Craft on, and 'Craft at a Loom'")
    rec.fo = savedFo
    _G.C_TradeSkillUI, Core.IsRecipeKnown, Core.CraftableNow = savedT, savedKnown, savedCN
    rawset(craft1, "Enable", nil); rawset(craft1, "Disable", nil)
    M.Refresh()
  end
  SkillRouteDB.lastError = nil
  local after, short
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find("Afterwards:", 1, true) then after = v end
    if type(v) == "string" and v:find("Buy %d+|r for ~") then short = v end
  end
  assert(after or e[1].kind ~= "craft", "Afterwards line on a craft step")
  -- the test data's first step is a craft you're short for: this must run, not skip
  assert(e[1].kind == "craft" and short and short:find("Buy %d+|r for ~"), "buy line on the step: " .. tostring(short))
  do
    local list = Core.StepShopping(Core.Plan(197, 300), e[1].st)
    local n = tonumber(short:match("Buy (%d+)|r for"))
    assert(#list == 1 and list[1].qty == n, "the panel's amount is what Buy sends: " .. n .. " vs " .. tostring(list[1] and list[1].qty))
    -- moving the safety margin slider changes it straight away
    ns.Options.Set("margin", 50)
    M.Refresh()
    local n50
    for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("Buy %d+|r for") and v:find("50%% sure") then n50 = tonumber(v:match("Buy (%d+)|r for")) end end
    assert(n50 and n50 < n, "50% sure buys less: " .. tostring(n50) .. " < " .. n)
    ns.Options.Set("margin", nil)
    print(("safety margin: 90%% sure -> buy %d, 50%% sure -> buy %d"):format(n, n50))
  end
  -- several things to buy: the price first, on one line, no dangling "buy"
  do
    local savedSS = Core.StepShopping
    Core.StepShopping = function() return { { item = 4306, qty = 188, name = "Silk Cloth" }, { item = 6260, qty = 20, name = "Blue Dye" } } end
    local savedCBH = Core.CanBuyHere
    local multi, fsAway, fsAH
    for _, atAH in ipairs({ false, true }) do
      Core.CanBuyHere = function() return atAH end
      M.Refresh()
      for _, t in ipairs(texts) do
        local v = rawget(t, "text")
        if type(v) == "string" and v:find("Buy|r for ~", 1, true) then multi = v; if atAH then fsAH = rawget(t, "width") else fsAway = rawget(t, "width") end end
      end
    end
    Core.CanBuyHere = savedCBH
    -- away from the AH (no Buy button) the line gets the whole width
    assert(fsAway == 246 and fsAH == 180, "width: " .. tostring(fsAway) .. " away, " .. tostring(fsAH) .. " at the AH")
    Core.StepShopping = savedSS
    M.Refresh()
    assert(multi and multi:find("Buy|r for ~", 1, true) and multi:find("(90% sure)", 1, true)
      and not multi:find("buy|r", 1, true), "multi-item line: " .. tostring(multi))
  end
  -- vendor or AH: a vendor item the AH sells cheaper is bought there, and its row says so
  do
    local vItem
    for id, x in pairs(SkillRouteData.items) do if x[3] and x[3] > 10 then vItem = id; break end end
    local savedP = prices[vItem]
    prices[vItem] = nil
    assert(Core.FromVendor(vItem), "no AH price: the vendor")
    prices[vItem] = SkillRouteData.items[vItem][3] - 5
    assert(not Core.FromVendor(vItem), "cheaper on the AH: the AH")
    prices[vItem] = SkillRouteData.items[vItem][3] + 5
    assert(Core.FromVendor(vItem), "dearer on the AH: the vendor")
    prices[vItem] = savedP
    assert(not Core.FromVendor(4306), "not sold by vendors: never the vendor")
  end
  -- hovering the step shows the full route's tooltip
  local ok, r, tip = pcall(UI.StepTip, Core.Plan(197, 300), (function() for _, x in ipairs(e) do if x.kind == "craft" then return x.st end end end)())
  assert(ok and tip and #tip > 3, "step tooltip builds for the mini panel: " .. tostring(r))
  assert(not SkillRouteDB.lastError, tostring(SkillRouteDB.lastError))
  print("mini panel extras: " .. (after or "?"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. (short and ("; " .. short:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) or ""))
  print(("mini panel: %s  |  %s  |  then: %s"):format(main:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), head, e[2].text))
  -- a tool two steps need shows once, and its Buy covers the tool's materials
  local R = SkillRouteData.professions[197].recipes
  local tspell, tr
  for id, x in pairs(R) do if x.r and x.out and #x.r >= 2 then tspell, tr = id, x; break end end
  local u = { craftSpell = tspell, item = tr.out, learnHow = "trainer" }
  local fake = { max = 300, line = 197, shopping = { craft = {} }, steps = {
    { from = 150, to = 155, spell = tspell, name = "a", crafts = 3, tools = { u } },
    { from = 155, to = 160, spell = tspell, name = "b", crafts = 3, tools = { u } } } }
  local te = M.Entries(fake)
  local tools = 0
  for _, x in ipairs(te) do if x.kind == "tool" then tools = tools + 1 end end
  assert(tools == 1 and te[1].kind == "tool" and te[1].buy and te[1].buy.crafts == 1, "tool once, with a Buy step")
  local tl = Core.StepShopping(fake, te[1].buy)
  assert(type(tl) == "table", "tool materials for Auctionator")
  -- a reagent two steps share: your stock goes to the earlier step first (made-up recipes and item)
  do
    local HERB, SA, SB = 990001, 990101, 990102
    R[SA], R[SB] = { r = { HERB, 1 } }, { r = { HERB, 2 } }
    local savedOwned, savedAlts, savedFV = Core.Owned, Core.HaveOnAlts, Core.FromVendor
    local stock = 80
    Core.Owned = function(i) return i == HERB and stock or 0 end
    Core.HaveOnAlts = function() return 0 end
    Core.FromVendor = function() return false end
    local p = { max = 300, line = 197, shopping = { craft = {} }, steps = {
      { from = 56, to = 80, spell = SA, name = "A", crafts = 22, var = 0 },
      { from = 80, to = 150, spell = SB, name = "B", crafts = 40, var = 0 } } }
    local function qty(st) local l = Core.StepShopping(p, st); return l[1] and l[1].item == HERB and l[1].qty or 0 end
    assert(qty(p.steps[1]) == 0, "first step: covered by your 80")
    assert(qty(p.steps[2]) == 22, "second step: 80 - 22 = 58 left for 80 needed -> buy 22, got " .. qty(p.steps[2]))
    -- the same step from another plan object (matched by spell and skill) gets the same answer
    assert(qty({ from = 80, to = 150, spell = SB, name = "B", crafts = 40, var = 0 }) == 22, "step matched by spell and skill")
    stock = 10
    assert(qty(p.steps[1]) == 12 and qty(p.steps[2]) == 80, "short for both: 12, then all 80 for the second")
    stock = 200
    assert(qty(p.steps[1]) == 0 and qty(p.steps[2]) == 0, "enough for both: nothing")
    -- a step not in the plan: nothing reserved (as before)
    stock = 80
    assert(qty({ from = 1, to = 2, spell = SB, crafts = 40, var = 0 }) == 0, "step not in the plan: whole stock")
    Core.Owned, Core.HaveOnAlts, Core.FromVendor = savedOwned, savedAlts, savedFV
    R[SA], R[SB] = nil, nil
  end
  -- the full window, opened with Full route, follows a switch of profession
  UI.Toggle(197); assert(UI.IsShown())
  UI.AutoOpen(182) -- the test character's other profession
  local follows
  for _, t in ipairs(texts) do if rawget(t, "text") == "Herbalism" then follows = true end end
  assert(follows, "full window switched to the profession you opened")
  UI.AutoOpen(197); UI.Toggle()
  fire("TRADE_SKILL_CLOSE")
  SkillRouteDB.settings.mini = false -- the rest checks the full window's auto-open
end
fire("TRADE_SKILL_SHOW"); assert(UI.IsShown(), "opens with the profession window")
fire("TRADE_SKILL_CLOSE"); assert(not UI.IsShown(), "closes with it when it opened itself")
SlashCmdList.SKILLROUTE("")            -- opened by hand
fire("TRADE_SKILL_SHOW"); fire("TRADE_SKILL_CLOSE")
assert(UI.IsShown(), "a window opened by hand stays open")
SlashCmdList.SKILLROUTE("")            -- close
C_TradeSkillUI.IsTradeSkillLinked = function() return true end
fire("TRADE_SKILL_SHOW"); assert(not UI.IsShown(), "another player's linked profession: no auto-open")
C_TradeSkillUI.IsTradeSkillLinked = nil
SlashCmdList.SKILLROUTE("auto off")
fire("TRADE_SKILL_SHOW"); assert(not UI.IsShown(), "auto off respected")
SlashCmdList.SKILLROUTE("auto on")
SkillRouteDB.settings.mini = nil
-- money is drawn like the game's: amounts with the game's coin icons
do
  local foot
  for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("^Buy for") then foot = v end end
  assert(foot and (foot:find("UI-GoldIcon", 1, true) or foot:find("UI-CopperIcon", 1, true)), "footer uses the coin icons")
  print("footer: " .. foot)
end
-- intermediate steps (bolts) show "counted later", not a near-zero cost
do
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Tailoring", 0, 117, 150, 0, 0, 197 end
  for id, it in pairs(SkillRouteData.items) do prices[id] = math.max(1, it[2]) * 3 end
  UI.Toggle(197)
  local later = false
  for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("counted later", 1, true) then later = true end end
  assert(later, "an intermediate step shows 'counted later'")
  UI.Toggle()
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
end
-- the "Train Expert" row names the trainer and where they are
do
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Tailoring", 0, 140, 150, 0, 0, 197 end
  UI.Toggle(197)
  local row
  for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("Train Expert", 1, true) then row = v end end
  assert(row and row:find("at Hgarth", 1, true), "train row names the trainer: " .. tostring(row))
  print("train row: " .. row:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  -- its tooltip: Trainer / Location / Travel / Requires, no explanation paragraph
  local tipRow
  for _, f in ipairs(frames) do if rawget(f, "tipTitle") == "Train Expert" and rawget(f, "tip") then tipRow = f end end
  assert(tipRow, "train row has a tooltip")
  local out, savedTT = {}, _G.GameTooltip
  _G.GameTooltip = { AddLine = function(_, t) out[#out + 1] = t end,
                     AddDoubleLine = function(_, a, b) out[#out + 1] = a .. " | " .. b end }
  UI.AddTipLines(tipRow.tip)
  _G.GameTooltip = savedTT
  local txt = table.concat(out, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  assert(txt:find("Trainer | Hgarth", 1, true) and txt:find("Location | ", 1, true) and txt:find("Requires | Skill 125, level 20", 1, true)
         and not txt:find("Forever trainers", 1, true) and txt:find("Click for a waypoint", 1, true), txt)
  print("train tip:\n" .. txt)
  -- a crafting step's tooltip: capitalised labels, click hints one per line, no explanation paragraphs
  local stepRow
  for _, f in ipairs(frames) do
    local tp = rawget(f, "tip")
    if rawget(f, "skipSpell") and tp then stepRow = stepRow or f end
  end
  assert(stepRow, "a crafting step row")
  out = {}
  _G.GameTooltip = { AddLine = function(_, t) out[#out + 1] = t end,
                     AddDoubleLine = function(_, a, b) out[#out + 1] = a .. " | " .. b end }
  UI.AddTipLines(stepRow.tip)
  _G.GameTooltip = savedTT
  txt = table.concat(out, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  assert(txt:find("Right-click to skip this recipe", 1, true) and not txt:find("Click:", 1, true)
         and not txt:find("\n  %l") and not txt:find("last skill-up at each colour", 1, true), txt)
  print("step tip:\n" .. txt:gsub("|T[^|]+|t", ""))
  UI.Toggle()
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
end
-- right-click skip + /sr unskip; AH age check
do
  assert(Core.ToggleSkip(197, 3848) == true and Core.Skips(197)[3848], "skip recorded")
  assert(Core.ToggleSkip(197, 3848) == nil, "toggle back")
  Core.ToggleSkip(197, 3848); SlashCmdList.SKILLROUTE("unskip")
  assert(next(Core.Skips(197)) == nil, "/sr unskip clears")
  prices[1], prices[2] = 100, 100
  Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return id == 1 and 0 or 5 end
  assert(Core.AHFresh(1) and not Core.AHFresh(2), "seen today: fresh; 5 days ago: not")
  Auctionator.API.v1.GetAuctionAgeByItemID = nil
  assert(Core.AHFresh(2), "no age API: don't block")
  assert(not Core.AHFresh(3), "no AH price at all: not on the AH")
  prices[1], prices[2] = nil, nil
end
-- trainers / vendors from the data: zone asked from the game, nearest, TomTom waypoint
do
  local D = SkillRouteData
  local wantSwap = false -- which axis order the fake game expects
  _G.CreateVector2D = function(x, y) return { x = x, y = y } end
  C_Map.GetMapInfo = function(m)
    if m == 1442 then return { mapType = 3, parentMapID = 1414, name = "Stonetalon Mountains" } end
    if m == 1414 or m == 1415 then return { mapType = 2, parentMapID = 946, name = m == 1414 and "Kalimdor" or "Eastern Kingdoms" } end
  end
  C_Map.GetMapPosFromWorldPos = function(map, vec, ui)
    for id, n in pairs(D.npcs) do
      local ok = wantSwap and (vec.x == n[5] and vec.y == n[4]) or (not wantSwap and vec.x == n[4] and vec.y == n[5])
      if ok and n[3] == map then
        if ui == n[6] then return ui, { x = n[7] / 100, y = n[8] / 100 } end
        return ui, { x = 0.708, y = 0.307 }
      end
    end
    return ui, { x = 0.99, y = 0.99 } -- wrong axis order: lands somewhere else
  end
  C_Map.GetMapInfoAtPosition = function() return { mapID = 1458, name = "Undercity" } end

  local loc = Core.NearestTrainer(197, 3) -- Expert Tailoring, Horde
  assert(loc and (loc.npc == "Josef Gregorian" or loc.npc == "Daryl Stack") and loc.zone == "Undercity" and loc.ui == 1458 and loc.x == 70.8,
    "nearest Horde Expert trainer, zone from the game: " .. tostring(loc and loc.npc))
  print("nearest Expert Tailoring trainer (Horde): " .. loc.npc .. ", " .. Core.Where(loc))
  -- the game wants the axes the other way round: detected via the continent check
  wantSwap = true
  for k in pairs(D.npcs) do end
  local classicId
  for id, n in pairs(D.npcs) do if id > 0 and not n[12] and n[6] then classicId = id; break end end
  local fresh = Core.NPCLocation(classicId) -- a Classic NPC, not resolved before
  assert(fresh and fresh.zone == "Undercity", "axis order detected")
  -- Alliance-only vendor never offered to Horde
  local v = Core.NearestVendor(SkillRouteData.professions[197].recipes[select(1, (function()
    for sp, r in pairs(SkillRouteData.professions[197].recipes) do if r.n == "Bright Yellow Shirt" then return sp end end end)())].pat[1])
  assert(v == nil, "Bright Yellow Shirt: no Horde vendor")
  -- recipe trainers: exact list for Silk Headband; rank fallback for a recipe not in it
  local t1 = Core.NearestRecipeTrainer(197, 8762, 125)
  assert(t1 and t1.side:find("H"), "Silk Headband: a Horde trainer")
  -- Forever: Magar <Expert Tailor> teaches Journeyman, not Expert; Expert comes from an Artisan/Master
  -- AllTheThings (exact): Magar teaches the Journeyman tier, Josef Expert, Daryl Stack Artisan
  local function maskOf(name)
    for id, m in pairs(SkillRouteData.trainers[197]) do if SkillRouteData.npcs[id][1] == name then return m, id end end
  end
  assert(maskOf("Magar") == 2 and maskOf("Josef Gregorian") == 4 and maskOf("Daryl Stack") == 8, "tiers from ATT")
  local _, jid = maskOf("Josef Gregorian")
  assert(jid < 0 and SkillRouteData.npcs[jid][12] == 1458, "ATT NPC carries its exact zone map")
  local ex = Core.NearestTrainer(197, 3)
  assert(ex and (ex.npc == "Josef Gregorian" or ex.npc == "Daryl Stack"), "Horde Expert Tailoring from an Artisan/Master: " .. tostring(ex and ex.npc))
  local jm = Core.NearestTrainer(197, 2)
  assert(jm and jm.npc ~= "Snang" and jm.npc ~= "Kil'hala", "Journeyman needs an Expert+ trainer: " .. tostring(jm and jm.npc))
  local t2, exact2 = Core.NearestRecipeTrainer(197, 999999, 160)
  assert(t2 and not exact2, "unknown recipe: nearest Expert+ trainer")
  print("Silk Headband trainer (Horde): " .. t1.npc)
  -- travel: from Orgrimmar, Expert (needs Artisan/Master) -> Josef Gregorian in Undercity
  -- via the zeppelin, not Daryl Stack (Hillsbrad); Artisan (needs Master) -> Daryl Stack
  local savedPos = C_Map.GetPlayerMapPosition
  C_Map.GetPlayerMapPosition = function(m) -- Orgrimmar on the Kalimdor map
    if m == 1414 then return { GetXY = function() return 0.588, 0.448 end } end
    return { GetXY = function() return 0.4723, 0.6181 end }
  end
  local e3 = Core.NearestTrainer(197, 3)
  assert(e3 and e3.npc == "Josef Gregorian" and e3.via and e3.via[1] == "boat/zeppelin: Orgrimmar and Undercity",
    "Expert from Orgrimmar: Josef via zeppelin, got " .. tostring(e3 and e3.npc))
  local e4 = Core.NearestTrainer(197, 4)
  assert(e4 and e4.npc == "Daryl Stack", "Artisan: Daryl Stack (Master)")
  print(("from Orgrimmar: Expert -> %s, %s; Artisan -> %s, %s"):format(e3.npc, Core.TravelText(e3), e4.npc, Core.TravelText(e4)))
  -- flight paths: none known -> zeppelin + run; after recording known flight points the
  -- Hillsbrad trip uses the Undercity -> Tarren Mill flight and gets shorter
  local before = e4.travel
  assert(e4.via and #e4.via == 1, "no flights known yet: zeppelin then run")
  local T = SkillRouteData.taxi.nodes
  local uc, tm
  for id, n in pairs(T) do
    if n[5]:find("^Undercity") then uc = id end
    if n[5]:find("^Tarren Mill") then tm = id end
  end
  _G.GetTaxiMapID = function() return 1415 end
  _G.C_TaxiMap = { GetAllTaxiNodes = function() return {
    { nodeID = uc, state = 1 }, { nodeID = tm, state = 1 }, { nodeID = 999999, state = 2 } } end }
  Core.RecordTaxi()
  assert(Core.KnownTaxi()[uc] and Core.KnownTaxi()[tm] and not Core.KnownTaxi()[999999], "known flight points recorded")
  local e4b = Core.NearestTrainer(197, 4)
  assert(e4b.npc == "Daryl Stack" and e4b.travel < before, "flight makes Hillsbrad faster")
  print(("Artisan with flights: %s, %s (was %.0f s, now %.0f s)"):format(e4b.npc, Core.TravelText(e4b), before, e4b.travel))
  local j2 = Core.NearestTrainer(197, 2)
  assert(j2 and j2.npc == "Magar", "Journeyman from Orgrimmar: Magar, got " .. tostring(j2 and j2.npc))
  C_Map.GetPlayerMapPosition = savedPos
  -- TomTom waypoint
  local got
  _G.TomTom = { AddWaypoint = function(self, ui, x, y, opts) got = { ui, x, y, opts.title } end }
  Core.Waypoint(loc)
  assert(got and got[1] == 1458 and math.abs(got[2] - 0.708) < 1e-9 and got[4] == loc.npc, "TomTom waypoint")
  _G.TomTom = nil
end
-- hearthstone (with its cooldown) and mage teleports
do
  local savedBest, savedInfo, savedPos, savedCount = C_Map.GetBestMapForUnit, C_Map.GetMapInfo, C_Map.GetPlayerMapPosition, GetItemCount
  -- stand in Undercity (Eastern Kingdoms), hearthstone bound to Orgrimmar
  C_Map.GetBestMapForUnit = function() return 1458 end
  C_Map.GetMapInfo = function(m)
    if m == 1458 then return { mapType = 3, parentMapID = 1415, name = "Undercity" } end
    return savedInfo(m)
  end
  C_Map.GetPlayerMapPosition = function(m)
    if m == 1415 then return { GetXY = function() return 0.449, 0.2465 end } end
    return { GetXY = function() return 0.5, 0.5 end }
  end
  _G.GetBindLocation = function() return "Orgrimmar" end
  _G.GetTime = function() return 10000 end
  local cdStart = 0
  _G.GetItemCooldown = function(item) if item == 6948 then return cdStart, 3600 end return 0, 0 end
  _G.GetItemCount = function(id) if id == 6948 then return 1 end return savedCount(id) end
  -- Journeyman (Magar, Orgrimmar): hearthstone ready -> hearth
  -- route to Magar (Orgrimmar) specifically; the nearest Journeyman trainer from Undercity
  -- is Rhiannon Davis right there, which needs no travel
  local magar
  for id, n in pairs(SkillRouteData.npcs) do if n[1] == "Magar" then magar = id end end
  local function toMagar() return Core.NearestNPC({ magar }) end
  local j = toMagar()
  assert(j and j.npc == "Magar" and j.via and j.via[1]:find("^hearthstone to Orgrimmar"), "ready hearthstone used: " .. tostring(j and j.via and j.via[1]))
  print("Journeyman from Undercity, hearth ready: " .. j.npc .. ", " .. Core.TravelText(j))
  -- hearthstone with 55 min left: the zeppelin is faster, so it's not used
  cdStart = 10000 - 300
  local j2 = toMagar()
  assert(j2 and j2.npc == "Magar" and not (j2.via[1]:find("^hearthstone")), "hearthstone on long cooldown not used")
  print("hearth 55 min left: " .. Core.TravelText(j2))
  -- 2 min left: waiting for it still beats the zeppelin
  cdStart = 10000 - 3600 + 120
  local j3 = toMagar()
  assert(j3.via[1]:find("^hearthstone to Orgrimmar %(ready in 2 min%)"), "short cooldown: wait for the hearth: " .. tostring(j3.via[1]))
  print("hearth 2 min left: " .. Core.TravelText(j3))
  -- an errand in town: hearth bound to Thunder Bluff and ready, standing in Undercity:
  -- Flint and Tinder from Undercity's own vendor, not "hearth to Thunder Bluff"
  cdStart = 0
  _G.GetBindLocation = function() return "Thunder Bluff" end
  local kuruk = SkillRouteData.npcs[8362] -- bound at the inn: you land right by Kuruk
  local savedBind = Core.Char().bind
  Core.Char().bind = { map = kuruk[3], x = kuruk[4] + 5, y = kuruk[5], name = "Thunder Bluff" }
  local fl = Core.NearestVendor(4471)
  Core.Char().bind = savedBind
  assert(fl and not (fl.via and fl.via[1] and fl.via[1]:find("^hearthstone")),
    "no hearthstone for a vendor in town: " .. tostring(fl and fl.npc) .. " " .. tostring(fl and fl.via and fl.via[1]))
  print("flint and tinder from Undercity, hearth to Thunder Bluff ready: " .. fl.npc .. ", " .. tostring(Core.TravelText(fl)))
  _G.GetBindLocation = function() return "Orgrimmar" end
  -- mage with Teleport: Orgrimmar and a rune
  _G.UnitClass = function() return "Mage", "MAGE" end
  _G.IsPlayerSpell = function(id) return id == 3567 or id == 3848 end
  _G.GetItemCount = function(id) if id == 17031 then return 5 end if id == 6948 then return 0 end return savedCount(id) end
  local m = toMagar()
  assert(m.via[1] == "teleport to Orgrimmar", "mage teleport used: " .. tostring(m.via[1]))
  print("mage: " .. Core.TravelText(m))
  _G.UnitClass = nil
  _G.IsPlayerSpell = function(id) return id == 3848 end
  C_Map.GetBestMapForUnit, C_Map.GetMapInfo, C_Map.GetPlayerMapPosition, _G.GetItemCount = savedBest, savedInfo, savedPos, savedCount
end

-- worst case timing: every flight point known, empty travel cache
do
  local known = Core.KnownTaxi()
  for id in pairs(SkillRouteData.taxi.nodes) do known[id] = true end
  _G.C_TaxiMap = { GetAllTaxiNodes = function() local t = {} for id in pairs(SkillRouteData.taxi.nodes) do t[#t + 1] = { nodeID = id, state = 1 } end return t end }
  Core.RecordTaxi() -- bumps the version: cache invalid
  local t0 = os.clock()
  local e = Core.NearestTrainer(197, 4)
  local first = (os.clock() - t0) * 1000
  t0 = os.clock()
  for _ = 1, 20 do Core.NearestTrainer(197, 3) end
  local cached = (os.clock() - t0) * 1000 / 20
  print(("travel graph, every flight point known (%d flights): first %.1f ms, cached %.2f ms per lookup (%s)"):format(
    #SkillRouteData.taxi.flights, first, cached, e and e.npc or "?"))
end
-- shopping list -> Auctionator shopping list (vendor items left out)
do
  local created
  Auctionator.API.v1.CreateShoppingList = function(caller, name, terms) created = { name = name, terms = terms } end
  Auctionator.API.v1.ConvertToSearchString = function(caller, t) return ('"%s";;;;;;;;;;;;;%d'):format(t.searchString, t.quantity or 0) end
  local plan = Core.Plan(197, 300)
  local realPrint = print; _G.print = function() end
  assert(Core.ExportToAuctionator(plan), "export succeeded")
  _G.print = realPrint
  assert(created and created.name == "SkillRoute Tailoring" and #created.terms > 0, "list created")
  for _, t in ipairs(created.terms) do
    assert(not t:find("Fine Thread", 1, true) and not t:find("Dye", 1, true), "vendor items left out: " .. t)
  end
  print(("Auctionator list '%s': %d items, e.g. %s"):format(created.name, #created.terms, created.terms[1]))
  Auctionator.API.v1.CreateShoppingList, Auctionator.API.v1.ConvertToSearchString = nil, nil
end

-- click a known recipe -> opens it; unknown -> waypoint
do
  local opened
  C_TradeSkillUI.OpenRecipe = function(id) opened = id end
  assert(Core.IsRecipeKnown(197, 3848), "Double-stitched Woolen Shoulders known (IsPlayerSpell stub)")
  assert(Core.OpenRecipe(3848) and opened == 3848, "OpenRecipe called")
  assert(not Core.IsRecipeKnown(197, 8762), "Silk Headband not known")
  C_TradeSkillUI.OpenRecipe = nil
  assert(not Core.OpenRecipe(3848), "no API: reports it couldn't")
end

-- materials on alts (Syndicator): subtracted from what to buy, shown separately
do
  _G.Syndicator = { API = { GetInventoryInfoByItemID = function(item)
    return { characters = { { character = "Tester", bags = 99 }, { character = "Altbank", bags = 3, bank = 7, mail = 1 } } }
  end } }
  local plan = Core.Plan(197, 300)
  local b = plan.shopping.buy[#plan.shopping.buy]
  for _, x in ipairs(plan.shopping.buy) do if not x.pattern and not x.tool then b = x break end end
  assert(b.alts == 11, "alts counted, own character excluded: " .. tostring(b.alts))
  assert(b.buy == math.max(0, b.need - b.have - 11), "alts reduce what to buy")
  SlashCmdList.SKILLROUTE("alts off")
  local plan2 = Core.Plan(197, 300)
  for _, x in ipairs(plan2.shopping.buy) do assert((x.alts or 0) == 0, "alts off") end
  SlashCmdList.SKILLROUTE("alts on")
  _G.Syndicator = nil
end

-- gathering: Mining shows a zone route, no shopping
do
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Mining", 0, 50, 75, 0, 0, 186 end
  UI.Toggle(186)
  local found, foot
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find("Copper Vein", 1, true) then found = v end
    if type(v) == "string" and v:find("^Gathering route") then foot = v end
  end
  assert(found and foot, "mining route rows + footer")
  -- its tooltip: "Mine Copper Vein", Best zones with the first zone on the same line
  local tipRow
  for _, f in ipairs(frames) do
    local tt = rawget(f, "tipTitle")
    if type(tt) == "string" and tt:find("^Mine ") and rawget(f, "tip") then tipRow = tipRow or f end
  end
  assert(tipRow, "mining row tooltip titled Mine ...")
  local out, savedTT = {}, _G.GameTooltip
  _G.GameTooltip = { AddLine = function(_, t) out[#out + 1] = t end,
                     AddDoubleLine = function(_, a, b) out[#out + 1] = a .. " | " .. b end }
  UI.AddTipLines(tipRow.tip)
  _G.GameTooltip = savedTT
  local txt = table.concat(out, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  assert(txt:find("Best zones | %a") and not txt:find("most spots", 1, true) and not txt:find("When you see", 1, true), txt)
  print(tipRow.tipTitle .. " tip:\n" .. txt)
  -- Horde: no Alliance zone listed before a Horde/contested one, in every gathering row
  for _, line in ipairs({ 186, 182, 356, 393 }) do
    local name = ({ [186] = "Mining", [182] = "Herbalism", [356] = "Fishing", [393] = "Skinning" })[line]
    GetProfessionInfo = function() return name, 0, 1, 300, 0, 0, line end
    local plan = Core.Plan(line, 300)
    local rows = 0
    for _, st in ipairs(plan.steps) do
      if st.gather and st.zones then
        local seenEnemy = false
        local shown = {}
        for k = 1, #st.zones, 2 do shown[#shown + 1] = { z = st.zones[k], i = k } end
        table.sort(shown, function(a, b)
          local ra, rb = Core.ZoneRank(a.z), Core.ZoneRank(b.z)
          if ra ~= rb then return ra < rb end return a.i < b.i end)
        for _, x in ipairs(shown) do
          local enemy = Core.ZoneRank(x.z) == 2
          assert(enemy or not seenEnemy, "Alliance zones last")
          assert(enemy == (Core.ZoneName(x.z) ~= x.z), "only Alliance zones marked")
          seenEnemy = seenEnemy or enemy
        end
        if line == 356 and #st.zones > 0 then
          -- fishing picks: no Alliance zone chosen while a Horde/contested one is safe
          local hasOk = false
          for _, z in ipairs(SkillRouteData.fishing) do
            if z[2] + 95 <= st.from and Core.ZoneRank(z[1]) < 2 then hasOk = true end
          end
          if hasOk then assert(Core.ZoneRank(st.zones[1]) < 2, "fishing: Horde or contested zone first at " .. st.from) end
        end
        rows = rows + 1
      end
    end
    assert(rows > 0, name .. " gather rows")
  end
  GetProfessionInfo = function() return "Mining", 0, 50, 75, 0, 0, 186 end
  UI.Toggle(); UI.Toggle(186)
  found = nil
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find("^Best zones") then found = found or v end
  end
  print("mining row: " .. found:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " | " .. foot:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  UI.Toggle()
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
end

-- ranks ATT says come from a quest: Horde First Aid at 225 gets "Triage" from its giver,
-- not a trainer; Skinning rows name zones (Horde first)
do
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "First Aid", 0, 225, 225, 0, 0, 129 end
  UI.Toggle(129)
  local quest
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find('Quest "Triage"', 1, true) then quest = v end
  end
  assert(quest, "Artisan First Aid shown as the Triage quest")
  local sub
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find("^Needs skill 225") then sub = v end
  end
  assert(sub and sub:find("Gregory Victor", 1, true), "Horde Triage giver: " .. tostring(sub))
  print("first aid 225 (Horde): " .. quest:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " | " .. sub)
  UI.Toggle()
  GetProfessionInfo = function() return "Skinning", 0, 100, 150, 0, 0, 393 end
  UI.Toggle(393)
  local skin
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find("^Best zones") then skin = skin or v end
  end
  assert(skin, "skinning rows list zones")
  print("skinning 100 (Horde): " .. skin)
  UI.Toggle()
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
end

-- a rank book you own: "in your bags" only when it's in your bags; bank-only says bank
do
  local saved = { GetProfessions, GetProfessionInfo, _G.GetItemCount }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "First Aid", 0, 150, 150, 0, 0, 129 end
  local function sub()
    UI.Toggle(129)
    local found
    for _, t in ipairs(texts) do
      local v = rawget(t, "text")
      if type(v) == "string" and v:find("^Teaches Expert") then found = v end
    end
    UI.Toggle()
    return found
  end
  _G.GetItemCount = function(id, bank) if id == 16084 then return bank and 1 or 0 end return saved[3](id, bank) end
  local s1 = sub()
  assert(s1 and s1:find("in your bank", 1, true), "bank-only book: " .. tostring(s1))
  _G.GetItemCount = function(id, bank) if id == 16084 then return 1 end return saved[3](id, bank) end
  local s2 = sub()
  assert(s2 and s2:find("in your bags", 1, true), "book in bags: " .. tostring(s2))
  _G.GetItemCount = function(id, bank) if id == 16084 then return 0 end return saved[3](id, bank) end
  local s3 = sub()
  assert(not s3 or not s3:find("in your", 1, true), "no book: not claimed owned: " .. tostring(s3))
  print("expert book rows: bank -> " .. s1 .. " | none -> " .. tostring(s3))
  GetProfessions, GetProfessionInfo, _G.GetItemCount = saved[1], saved[2], saved[3]
end

-- patterns you own (bank) are free: no AH purchase, nothing on the shopping list
do
  local saved = { GetProfessions, GetProfessionInfo, _G.GetItemCount }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "First Aid", 0, 180, 225, 0, 0, 129 end
  local manuals = { [16112] = true, [16113] = true } -- Heavy Silk, Mageweave Bandage
  local function stepFor(plan, spell) for _, st in ipairs(plan.steps) do if st.spell == spell then return st end end end
  _G.GetItemCount = function(id, bank) if manuals[id] then return 0 end return saved[3](id, bank) end
  local before = Core.Plan(129, 225)
  _G.GetItemCount = function(id, bank) if manuals[id] then return bank and 1 or 0 end return saved[3](id, bank) end
  local after = Core.Plan(129, 225)
  for _, b in ipairs(after.shopping.buy) do assert(not manuals[b.item], "owned manual not on the shopping list") end
  local mw = stepFor(after, 10840)
  assert(mw and mw.unlock and mw.unlock.via == "owned" and mw.unlock.owned == "in your bank", "Mageweave from the owned manual")
  assert(after.total <= before.total, "owning patterns never costs more")
  UI.Toggle(129)
  local row
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find("Learn from your", 1, true) then row = row or v end
  end
  UI.Toggle()
  assert(row and row:find("in your bank", 1, true), "row says where the manual is: " .. tostring(row))
  print(("owned manuals: total %d -> %d copper; row: %s"):format(before.total, after.total,
    row:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
  GetProfessions, GetProfessionInfo, _G.GetItemCount = saved[1], saved[2], saved[3]
end

-- shopping list: rank books (Expert Cookbook) are on it and in the total; patterns and
-- books name the vendor and set a waypoint, like the route
do
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Cooking", 0, 1, 75, 0, 0, 185 end
  local plan = Core.Plan(185, 300)
  local book
  for _, b in ipairs(plan.shopping.buy) do if b.book then book = b end end
  assert(book and book.item == 16072, "Expert Cookbook on the shopping list")
  local spent = 0
  for _, b in ipairs(plan.shopping.buy) do if not b.farm then spent = spent + (b.price or 0) * b.buy end end
  assert(math.abs(plan.total - spent) < 1, "Buy for includes the book")
  UI.Toggle(185)
  UI.SetMode("shopping")
  local bookRow, bookWp
  for _, r in ipairs(UI.Rows()) do
    local sub = r.sub and rawget(r.sub, "text")
    if type(sub) == "string" and sub:find("rank-up book, from ", 1, true) and not sub:find("a vendor", 1, true) then
      bookRow, bookWp = sub, rawget(r, "waypoint")
    end
  end
  UI.SetMode("route")
  UI.Toggle()
  assert(bookRow and type(bookWp) == "table" and bookWp.npc, "book row names its vendor and has a waypoint")
  -- vendor reagents and tools: nearest vendor named (Horde); Flint and Tinder has vendors
  assert(SkillRouteData.vendorNpcs[4471] and #SkillRouteData.vendorNpcs[4471] > 0, "Flint and Tinder vendors in the data")
  local fl = Core.NearestVendor(4471)
  assert(fl and fl.npc, "nearest Flint and Tinder vendor for Horde")
  print("flint and tinder: " .. fl.npc .. ", " .. tostring(Core.Where(fl)))
  print("shopping: " .. bookRow:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " (waypoint: " .. bookWp.npc .. ")")
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
end

-- a pattern bought on the AH says why: Cooked Crab Claw's (2698) only vendor is Alliance
do
  local why = UI.AhWhy(2698, true):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  assert(why:find("only Alliance vendors sell it: Kendor Kabonka", 1, true), why)
  local short = UI.AhWhy(2698):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  assert(short == " (only Alliance vendors sell it)", "row text stays short: " .. short)
  -- Goblin Deviled Clams (6500, learned at 125+): a Cooking trainer is named
  local loc = Core.NearestRecipeTrainer(185, 6500, 125)
  assert(loc and loc.npc, "a Cooking trainer for an Expert-level recipe")
  print("goblin deviled clams trainer: " .. loc.npc)
  -- the step you're on: promoted to the step shown next once it reaches its end
  local on = Core.StepOn({ spell = 1, to = 138, next = { spell = 2, to = 142 } }, 138)
  assert(on and on.spell == 2 and on.to == 142 and not on.next, "step end: the next shown step is the one you're on")
  assert(Core.StepOn({ spell = 1, to = 138, next = { spell = 2, to = 142 } }, 137).spell == 1, "before the end: unchanged")
  assert(Core.StepOn({ spell = 1, to = 138, next = { spell = 2, to = 142 } }, 142) == nil, "past both: none")
  assert(Core.StepOn({ spell = 1, to = 138 }, 138) == nil, "old save without next: none at its end")
  assert(Core.StepOn({ spell = 1, to = 138, next = { spell = 2, to = 130 } }, 120).next == nil, "a bad next is dropped")
  -- Iron Buckle / Golden Rod (Expert tier in ATT, learned at 125): the tier-below trainer
  -- teaches recipes under its 150 cap, so the Undercity's James Van Brunt (mask 2) counts
  local D2 = SkillRouteData
  assert(D2.trainers[164][4596] == 2 and D2.recipeTier[8768] == 3, "data as reported")
  local realNearest, got = Core.NearestNPC, nil
  Core.NearestNPC = function(ids) got = {}; for _, id in ipairs(ids) do got[id] = true end; return realNearest(ids) end
  Core.NearestRecipeTrainer(164, 8768, 125)
  assert(got[4596] and got[-33552], "Iron Buckle: James Van Brunt and Saru Steelfury both count")
  Core.NearestRecipeTrainer(164, 14379, 125)
  assert(got[4596], "Golden Rod: James Van Brunt counts")
  -- at or over the cap the tier-below trainer doesn't count
  Core.NearestRecipeTrainer(164, 8768, 150)
  assert(not got[4596] and got[-33552], "learn 150: Expert-tier trainers only")
  -- a trainer window that listed the recipe wins over the data: a made-up spell 9999901
  -- seen at James Van Brunt is routed there though no tier says so
  SkillRouteDB.teaches = { [164] = { [4596] = { [9999901] = true } } }
  local seen, exactSeen = Core.NearestRecipeTrainer(164, 9999901, 260)
  assert(got[4596] and seen and exactSeen, "recorded trainer for an unlisted recipe")
  -- stored by the game's NPC id (3355); the data keys Saru as -33552 (ATT, Horde)
  SkillRouteDB.teaches = { [164] = { [3355] = { [9999902] = true } } }
  local saru = Core.NearestRecipeTrainer(164, 9999902, 260)
  assert(got[-33552] and saru and saru.id == -33552, "game NPC id maps to the ATT data key")
  SkillRouteDB.teaches = nil
  Core.NearestNPC = realNearest
  -- Saru Steelfury where the game shows him (82.3, 23.0-23.3), not ATT's 76.4, 34.4
  local sr = D2.npcs[-33552]
  assert(sr[10] == 82.3 and sr[11] == 23.2 and sr[12] == 1454, "Saru's corrected spot")
  print("ah why (Horde, Cooked Crab Claw):" .. why)
  -- its 4s vendor price is Alliance-only: for Horde the price is the AH's 1g 50s, and
  -- an AH pattern step shows that, not "last seen 4s"
  assert(SkillRouteData.items[2698][3] == 400, "the recipe's vendor price is 4s")
  prices[2698] = 15000
  assert(Core.Price(2698) == 15000, "Horde: no Alliance vendor price, the AH price: " .. tostring(Core.Price(2698)))
  assert(Core.AHPrice(2698) == 15000, "AH price alone")
  local savedAge = Auctionator.API.v1.GetAuctionAgeByItemID
  Auctionator.API.v1.GetAuctionAgeByItemID = function() return 0 end
  local savedP = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Cooking", 0, 85, 150, 0, 0, 185 end
  local cp = Core.Plan(185, 100)
  for _, st in ipairs(cp.steps) do
    if st.unlock and st.unlock.item == 2698 then
      assert(st.unlock.price == 15000, "pattern bought at the AH price, not the vendor's: " .. tostring(st.unlock.price))
    end
  end
  for _, u in pairs(cp.unlocks or {}) do
    if u.item == 2698 then assert(u.via == "ah" and u.price == 15000, "Crab Claw pattern: AH at 1g 50s") end
  end
  GetProfessions, GetProfessionInfo = savedP[1], savedP[2]
  Auctionator.API.v1.GetAuctionAgeByItemID = savedAge
  prices[2698] = nil
end

-- recipes taught by a quest (ATT): learnable when your faction has a giver; the row
-- names the quest and giver; its 1g effort isn't added to training
do
  local P = ns.Planner
  local tailoring, firstAid = SkillRouteData.professions[197].recipes, SkillRouteData.professions[129].recipes
  local okH = Core.QuestsForFaction(firstAid)
  assert(okH[1230117], "First Aid Kit: Horde givers (Brakk, Kaga Wildhoof...)")
  assert(not Core.QuestsForFaction(tailoring)[1263425], "Faction Banner: Alliance givers only, not for Horde")
  local at, how = P.LearnAt(1230117, firstAid[1230117], { known = {}, trainer = {}, questOK = okH })
  assert(at == 20 and how == "quest", "quest recipe learnable at 20")
  assert(P.LearnAt(1263425, tailoring[1263425], { known = {}, trainer = {}, questOK = {} }) == nil, "no giver: not learnable")
  local q = Core.RecipeQuest(1230117)
  assert(q and q.title == "Camping 101: First Aid" and q.loc.npc, "nearest Horde giver")
  -- a plan using it (First Aid 1 -> 21): the quest's 1g never shows as training
  local plan = P.Plan({ recipes = firstAid, items = SkillRouteData.items, skill = 19, target = 21, maxSkill = 75,
    known = {}, trainer = {}, questOK = okH, price = function() return 100 end })
  assert((plan.fees or 0) == 0 or not plan.steps[1] or plan.steps[1].learn ~= "quest", "quest effort not in training fees")
  -- the row: stub one plan step through the window
  local saved = { GetProfessions, GetProfessionInfo, Core.Plan }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "First Aid", 0, 20, 75, 0, 0, 129 end
  Core.Plan = function(line, target)
    local p = saved[3](line, target)
    p.steps = { { spell = 1230117, name = "First Aid Kit", from = 20, to = 21, crafts = 1, cost = 100, perCraft = 100,
                  color = "orange", learn = "quest", var = 0, vendorBack = 0 } }
    return p
  end
  UI.Toggle(129)
  local row, wp
  for _, r in ipairs(UI.Rows()) do
    local sub = r.sub and rawget(r.sub, "text")
    if type(sub) == "string" and sub:find('Quest "Camping 101: First Aid" from', 1, true) then row, wp = sub, rawget(r, "waypoint") end
  end
  UI.Toggle()
  GetProfessions, GetProfessionInfo, Core.Plan = saved[1], saved[2], saved[3]
  assert(row and type(wp) == "table" and wp.npc == q.loc.npc, "quest row names the giver, with a waypoint")
  print("quest recipe row: " .. row:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- auction house open: each step gets a Buy button that puts its reagents (crafts x per
-- craft, with the margin, minus what you have) into an Auctionator list; clicking
-- twice doesn't double; right-click removes; closing the AH hides the buttons
do
  local lists, deleted = {}, 0
  local api = Auctionator.API.v1
  api.CreateShoppingList = function(_, name, terms) lists[name] = terms end
  api.DeleteShoppingList = function(_, name) lists[name] = nil; deleted = deleted + 1 end
  api.ConvertToSearchString = function(_, t) return ('"%s";;;;;;;;;;;;;%d'):format(t.searchString, t.quantity or 0) end
  local saved = { GetProfessions, GetProfessionInfo, print }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "First Aid", 0, 150, 225, 0, 0, 129 end
  fire("AUCTION_HOUSE_SHOW")
  assert(Core.ahOpen, "AH open recorded")
  UI.Toggle(129)
  local btnRow
  for _, r in ipairs(UI.Rows()) do
    local b = rawget(r, "buyBtn")
    if b and b.shown and rawget(r, "ahStep") then btnRow = btnRow or r end
  end
  assert(btnRow, "a step row has a Buy button while the AH is open")
  local st = rawget(btnRow, "ahStep")
  local expect = Core.StepShopping(UI._lastPlan(), st)
  assert(#expect > 0, "the step has something to buy")
  local said
  _G.print = function(m) said = m end
  local searchedFor, advFor
  api.MultiSearchExact = function(_, names) searchedFor = names end
  btnRow.buyBtn.OnClick(btnRow.buyBtn, "LeftButton")
  assert(searchedFor and #searchedFor == #expect, "no advanced search: names-only fallback")
  api.MultiSearchAdvanced = function(_, terms) advFor = terms end
  searchedFor = nil
  btnRow.buyBtn.OnClick(btnRow.buyBtn, "LeftButton")
  assert(advFor and #advFor == #expect and not searchedFor, "advanced search used when available")
  for i, t in ipairs(advFor) do
    assert(t.isExact and t.quantity == expect[i].qty and t.searchString == expect[i].name, "search term carries the quantity")
  end
  api.MultiSearchAdvanced = nil
  local name = "SkillRoute First Aid (steps)"
  assert(lists[name] and #lists[name] == #expect, "list created with the step's reagents")
  local qty1 = lists[name][1]
  btnRow.buyBtn.OnClick(btnRow.buyBtn, "LeftButton")
  assert(lists[name][1] == qty1, "clicking again updates, doesn't double: " .. tostring(lists[name][1]))
  local addedMsg = said
  btnRow.buyBtn.OnClick(btnRow.buyBtn, "RightButton")
  assert(lists[name] == nil, "right-click takes the step out (list empty, removed)")
  _G.print = saved[3]
  -- quantity check: per craft x (crafts + margin), rounded up, minus what you have
  local r = SkillRouteData.professions[129].recipes[st.spell]
  local z = Core.MarginZ(SkillRouteDB.settings.margin)
  local want = math.ceil(r.r[2] * (st.crafts + z * math.sqrt(st.var or 0)) - 1e-9)
  local got = tonumber(qty1:match(";(%d+)$"))
  assert(#expect ~= 1 or got == want - (Core.Have(r.r[1]) or 0) - (Core.HaveOnAlts(r.r[1]) or 0),
    ("quantity %s vs %d"):format(tostring(got), want))
  api.MultiSearchExact = nil
  fire("AUCTION_HOUSE_CLOSED")
  assert(not Core.ahOpen and not btnRow.buyBtn.shown, "buttons hidden once the AH closes")
  UI.Toggle()
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
  SkillRouteDB = SkillRouteDB -- keep
  print("ah step button: " .. addedMsg)
end

-- what to do with crafted items: AH / disenchant / vendor, fresh AH prices only
do
  local D = SkillRouteData
  local pick
  for _, r in pairs(D.professions[197].recipes) do
    local d = r.out and D.disenchant.of[r.out]
    if d and d[2] <= 100 and D.items[r.out] and D.items[r.out][2] > 0 then pick = pick or r.out end
  end
  assert(pick, "a disenchantable Tailoring item")
  local d = D.disenchant.of[pick]
  local loot = D.disenchant.loot[d[1]]
  local savedAge = Auctionator.API.v1.GetAuctionAgeByItemID
  Auctionator.API.v1.GetAuctionAgeByItemID = function() return 0 end -- everything fresh
  -- each result at its listed price: 10s minus 1c = 9s 99c (under 1g: to the copper); the
  -- average, to the copper while under 1g; then the 5% cut off that, the same way
  local function down(c) return c >= 10000 and math.floor(c / 100) * 100 or math.floor(c) end
  local ev = 0
  for i = 1, #loot, 4 do prices[loot[i]] = 1000; ev = ev + loot[i + 1] / 100 * (loot[i + 2] + loot[i + 3]) / 2 * 999 end
  prices[pick] = 1
  local a = Core.ItemAdvice(pick, 130)
  local expect = math.floor(down(ev) * 95 / 100) -- under 1g: to the copper
  assert(a.deList == down(ev) and a.de == expect and a.best == "de",
    ("disenchant wins: %s (%s listed) vs %d"):format(tostring(a.de), tostring(a.deList), expect))
  assert(Core.ListPrice(1000) == 999 and Core.ListPrice(7099994) == 7099900 and Core.ListPrice(50) == 49 and Core.ListPrice(1) == 1
    and Core.ListPrice(400) == 399 and Core.ListPrice(1056) == 1055,
    "listed: minus 1c; under 1g to the copper")
  -- the 1g boundary: 99s 99c stays as it is, from 1g up it goes down to the silver
  assert(Core.ListPrice(10000) == 9999 and Core.ListPrice(10001) == 10000 and Core.ListPrice(10100) == 10000
    and Core.ListPrice(10101) == 10100 and Core.ListPrice(9999) == 9998 and Core.ListPrice(10050) == 10000,
    "listed: below 1g to the copper, from 1g down to the silver")
  assert(Core.ListRound(9999) == 9999 and Core.ListRound(10000) == 10000 and Core.ListRound(10099) == 10000,
    "the rounding rule")
  assert(Core.AfterCut(7099900) == 6744900 and Core.AfterCut(76900) == 73000 and Core.AfterCut(3000) == 2850 and Core.AfterCut(1052700) == 1000000 and Core.AfterCut(40) == 38, "after the cut: from 1g down to the silver, below that to the copper")
  assert(Core.ItemAdvice(pick, 0).de == nil, "no disenchant without the skill")
  prices[pick] = 10000000
  local hi = Core.ItemAdvice(pick, 130)
  assert(hi.best == "ah" and hi.ahList == 9999900 and hi.ah == 9499900 and hi.bestList == 9999900, "a high AH price wins")
  -- your Enchanting route's needs no longer change the value (the old 4th argument is ignored)
  prices[pick] = 1
  assert(Core.ItemAdvice(pick, 130, 4, { [loot[1]] = 999 }).de == Core.ItemAdvice(pick, 130, 4).de, "no route-needs rule")
  Auctionator.API.v1.GetAuctionAgeByItemID = function() return 5 end -- stale
  local stale = Core.ItemAdvice(pick, 130)
  assert(not stale.ah and not stale.de and stale.best == "vendor", "stale prices: no AH or disenchant advice")
  -- bags: the item shows in the shopping list's crafted section (fresh prices)
  Auctionator.API.v1.GetAuctionAgeByItemID = function() return 0 end
  prices[pick] = 1
  local savedC, savedCount = _G.C_Container, _G.GetItemCount
  _G.C_Container = { GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end,
                     GetContainerItemID = function(b, s) if b == 0 and s == 1 then return pick end end }
  _G.GetItemCount = function(id, bank) if id == pick then return 3 end return savedCount(id, bank) end
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1, 2 end
  GetProfessionInfo = function(i)
    if i == 1 then return "Tailoring", 0, 110, 150, 0, 0, 197 end
    return "Enchanting", 0, 130, 150, 0, 0, 333
  end
  local list = Core.CraftedAdvice(Core.Plan(197, 150))
  assert(list[1] and list[1].item == pick and list[1].count == 3 and list[1].advice.best == "de", "crafted item advice from the bags")
  UI.Toggle(197); UI.SetMode("shopping")
  local row
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find("Disenchant|r 3 x", 1, true) then row = v end
  end
  UI.SetMode("route"); UI.Toggle()
  assert(row, "shopping list shows 'Disenchant 3 x ...'")
  print("crafted advice: " .. row:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  -- a listing's tooltip line is just how many are listed (no crowded rule)
  do
    local savedListed = ns.Prices.Listed
    ns.Prices.Listed = function() return 80 end
    local line
    UI.CraftedRows(Core.Plan(197, 150), function(o)
      for _, l in ipairs(o.tip or {}) do if l[1] == "listed" then line = l[2] end end
    end)
    ns.Prices.Listed = savedListed
    assert(line == "80 now", "listed: the count alone: " .. tostring(line))
  end
  _G.C_Container, _G.GetItemCount = savedC, savedCount
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
  Auctionator.API.v1.GetAuctionAgeByItemID = savedAge
  for i = 1, #loot, 4 do prices[loot[i]] = nil end
  prices[pick] = nil
end

-- first-time tips: printed once per account
do
  assert(SkillRouteDB.tipsShown, "first-run tips were shown when the window first opened")
  local said = 0
  local realPrint = print
  _G.print = function() said = said + 1 end
  UI.Toggle(197); UI.Toggle()
  _G.print = realPrint
  assert(said == 0, "tips only once")
end

-- step tooltips: what to do with what the step makes (same advice as the shopping list)
do
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Tailoring", 0, 135, 225, 0, 0, 197 end
  UI.Toggle(197)
  local tipRow, tipOf
  for _, r in ipairs(UI.Rows()) do
    for _, l in ipairs(rawget(r, "tip") or {}) do
      if type(l) == "table" and l[1] == "Afterwards" and not tipRow then tipRow, tipOf = l, rawget(r, "tip") end
    end
  end
  UI.Toggle()
  assert(tipRow and tipRow[2]:find("each", 1, true), "step tooltip: Afterwards row")
  -- the alternatives it was compared with: one per line (keeps the tooltip narrow)
  local nCompared = 0
  for _, l in ipairs(tipOf) do
    if type(l) == "table" and l.sub and (l[1] == "compared" or (nCompared > 0 and l[1] == "")) then
      assert(not tostring(l[2]):find(" · ", 1, true), "one alternative per line: " .. tostring(l[2]))
      nCompared = nCompared + 1
    end
  end
  assert(nCompared >= 2, "compared with two alternatives, on two lines: " .. nCompared)
  -- render it the way the game would: label | value lines
  local out = {}
  local savedTT = _G.GameTooltip
  _G.GameTooltip = { AddLine = function(_, t) out[#out + 1] = t end,
                     AddDoubleLine = function(_, a, b) out[#out + 1] = a .. "  |  " .. b end }
  UI.AddTipLines(tipOf)
  _G.GameTooltip = savedTT
  local strip = function(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local hasHeader, lastGap = false, false
  for i, t in ipairs(out) do
    if t == "SkillRoute" then hasHeader = true end
    assert(not (t == " " and lastGap), "no doubled blank lines")
    lastGap = t == " "
  end
  assert(hasHeader and out[#out] ~= " ", "header, and no blank line at the end")
  local bands = false
  for _, t in ipairs(out) do if strip(t):find("^Skill%-ups through  |  %d+ · %d+ · %d+") and t:find("|cffffff00%d+|r") then bands = true end end
  assert(bands, "Skill-ups shows the last level of each colour")
  print("step tooltip:\n    " .. table.concat((function() local t = {} for _, x in ipairs(out) do t[#t + 1] = strip(x) end return t end)(), "\n    "))
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
end

-- a rank the character is too low-level for: the row warns (Artisan needs level 35)
do
  local saved = { GetProfessions, GetProfessionInfo, _G.UnitLevel }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Tailoring", 0, 200, 225, 0, 0, 197 end
  _G.UnitLevel = function() return 29 end
  UI.Toggle(197)
  local warn
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find("needs character level 35 (you're 29)", 1, true) then warn = v end
  end
  UI.Toggle()
  assert(warn, "Artisan row warns about character level 35")
  local top, divider, foot
  for _, t in ipairs(texts) do
    local v = rawget(t, "text")
    if type(v) == "string" and v:find("You can level to 225 now; past it needs character level 35", 1, true) then top = v end
    if type(v) == "string" and v:find("After character level 35", 1, true) then divider = v end
    if type(v) == "string" and v:find("of it after level 35", 1, true) then foot = v end
  end
  assert(top and divider and foot, "header, divider row and footer split for the level stop")
  -- rows after the divider are faded, rows before aren't
  local seenDivider, fadedAfter, fadedBefore = false, 0, 0
  for _, r in ipairs(UI.Rows()) do
    if rawget(r, "shown") then
      local tx = r.text and rawget(r.text, "text") or ""
      if tostring(tx):find("After character level", 1, true) then seenDivider = true
      elseif rawget(r, "alpha") and rawget(r, "alpha") < 1 then
        if seenDivider then fadedAfter = fadedAfter + 1 else fadedBefore = fadedBefore + 1 end
      end
    end
  end
  assert(fadedAfter > 0 and fadedBefore == 0, ("faded after the divider only (%d after, %d before)"):format(fadedAfter, fadedBefore))
  print("level stop: " .. top:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " | " .. foot:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  print("rank level warning: " .. warn:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  GetProfessions, GetProfessionInfo, _G.UnitLevel = saved[1], saved[2], saved[3]
end

-- /sr log: records trainers, vendors, disenchants, fishing, boats; steps tick off
do
  local Rec = ns.Recorder
  local clock = 50000
  local savedTime, savedGuid, savedCount = _G.GetTime, _G.UnitGUID, _G.GetItemCount
  _G.GetTime = function() return clock end
  _G.UnitGUID = function() return "Creature-0-1-0-1-4576-0000" end
  _G.strsplit = _G.strsplit or function(sep, str)
    local t = {}
    for part in (str .. sep):gmatch("(.-)" .. sep:gsub("%-", "%%-")) do t[#t + 1] = part end
    return unpack(t)
  end
  _G.ERR_FISH_ESCAPED, _G.ERR_FISH_NOT_HOOKED = "Your fish got away!", "No fish are hooked."
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1, 2, 3 end
  GetProfessionInfo = function(i)
    if i == 1 then return "Tailoring", 0, 130, 150, 0, 0, 197 end
    if i == 2 then return "Enchanting", 0, 130, 150, 0, 0, 333 end
    return "Fishing", 0, 60, 75, 0, 0, 356
  end
  local said = {}
  local realPrint = print
  _G.print = function(m) said[#said + 1] = m end
  SlashCmdList.SKILLROUTE("log on")
  local rf
  for _, fr in ipairs(frames) do local e = rawget(fr, "events"); if e and e.LOOT_READY then rf = fr end end
  assert(rf and SkillRouteDB.log.on, "recorder on, events registered")
  local function fireR(ev, ...) rf.OnEvent(rf, ev, ...) end
  assert(Rec.Current().id == "trainer", "first step: the trainer")
  -- trainer window (Josef): services recorded
  do -- as on Forever: the list is empty at TRAINER_SHOW, filled by TRAINER_UPDATE (refills that entry, adds none)
    local realNum = _G.GetNumTrainerServices
    local n0 = #SkillRouteDB.log.entries
    fireR("TRAINER_UPDATE") -- no entry of this trainer yet: nothing
    assert(#SkillRouteDB.log.entries == n0, "an update before any show adds nothing")
    _G.GetNumTrainerServices = function() return 0 end
    fireR("TRAINER_SHOW")
    local e = SkillRouteDB.log.entries[#SkillRouteDB.log.entries]
    assert(#SkillRouteDB.log.entries == n0 + 1 and e.kind == "trainer" and e.count == 0 and #e.services == 0, "show: empty list")
    _G.GetNumTrainerServices = realNum
    fireR("TRAINER_UPDATE")
    assert(#SkillRouteDB.log.entries == n0 + 1 and e.count == 3 and #e.services == 3, "update: the same entry refilled: " .. tostring(e.count))
    local savedGuid2 = _G.UnitGUID
    _G.UnitGUID = function() return "Creature-0-1-0-1-9999-0000" end
    fireR("TRAINER_UPDATE")
    assert(#SkillRouteDB.log.entries == n0 + 1, "another trainer's update: nothing")
    _G.UnitGUID = savedGuid2
    table.remove(SkillRouteDB.log.entries)
    SkillRouteDB.log.done.trainer = nil
  end
  fireR("TRAINER_SHOW")
  -- second trainer
  fireR("TRAINER_SHOW")
  fireR("GOSSIP_SHOW")
  assert(SkillRouteDB.log.done.trainer and SkillRouteDB.log.done.trainer2, "trainer steps done")
  do -- entries keep both map coordinates (x and y)
    local e = SkillRouteDB.log.entries[#SkillRouteDB.log.entries]
    assert(e and e.x and e.y, "log entry has x and y: " .. tostring(e and e.x) .. ", " .. tostring(e and e.y))
  end
  -- vendor
  fireR("MERCHANT_SHOW")
  assert(SkillRouteDB.log.done.vendor, "vendor step done")
  -- disenchant: item 7051 leaves the bags, loot recorded
  local bag = { [1] = 7051 }
  local savedC = _G.C_Container
  _G.C_Container = { GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end,
                     GetContainerItemID = function(b, sl) return b == 0 and bag[sl] or nil end }
  local have = 1
  _G.GetItemCount = function(id, bank) if id == 7051 then return have end return savedCount(id, bank) end
  -- as on Forever: no GetItemInfo global (checked in game), only C_Item.GetItemInfo
  local savedCItem = _G.C_Item
  _G.GetItemInfo = nil
  _G.C_Item = { GetItemInfo = function(id) if id == 7051 then return "Earthen Vest", nil, 2, 22, 0, "Armor", "Cloth", 1, "", 0, 0, 4 end end }
  _G.GetNumLootItems = function() return 1 end
  _G.GetLootSlotLink = function() return "|Hitem:10940::|h" end
  _G.GetLootSlotInfo = function() return nil, "Strange Dust", 3 end
  _G.IsFishingLoot = function() return false end
  fireR("UNIT_SPELLCAST_SENT", "player", "Earthen Vest", "guid", 13262)
  fireR("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
  have = 0; bag[1] = nil
  fireR("LOOT_READY")
  local de
  for _, e in ipairs(SkillRouteDB.log.entries) do if e.kind == "disenchant" then de = e end end
  assert(de and de.item == 7051 and de.ilvl == 22 and de.loot[1][1] == 10940 and de.loot[1][2] == 3,
    "disenchant recorded: item, item level, results")
  assert(SkillRouteDB.log.done.disenchant, "disenchant step done")
  -- skill too low: the error text is kept
  clock = clock + 5
  fireR("UNIT_SPELLCAST_SENT", "player", "Big Vest", "g2", 13262)
  fireR("UI_ERROR_MESSAGE", 50, "Requires Enchanting (150)")
  assert(SkillRouteDB.log.done.deskill, "disenchant skill error recorded")
  -- fishing: a cast, a catch, a fish that got away
  local fishSpell = SkillRouteData.professions[356].spell
  _G.GetSpellInfo = function(id) if id == fishSpell or id == 7620 then return "Fishing" end end
  clock = clock + 5
  fireR("UNIT_SPELLCAST_CHANNEL_START", "player", "g3", 7620)
  _G.IsFishingLoot = function() return true end
  fireR("LOOT_READY")
  fireR("UNIT_SPELLCAST_CHANNEL_START", "player", "g4", 7620)
  fireR("UI_ERROR_MESSAGE", 51, "Your fish got away!")
  local fz
  for _, f in pairs(SkillRouteDB.log.fishing) do fz = f end
  assert(fz and fz.casts == 2 and fz.caught == 1 and fz.away == 1, "fishing counted per zone")
  -- disenchant5 / fish need more; skip them, then the boat
  SlashCmdList.SKILLROUTE("log skip") -- disenchant5
  SlashCmdList.SKILLROUTE("log skip") -- fish (20 casts)
  assert(Rec.Current().id == "boat", "next: boat (Felwood n/a without Herbalism): " .. tostring(Rec.Current() and Rec.Current().id))
  SlashCmdList.SKILLROUTE("log boat")
  clock = clock + 356
  SlashCmdList.SKILLROUTE("log boat")
  assert(SkillRouteDB.log.done.boat and Rec.Current() == nil, "boat done: all checks done")
  local allDone = false
  for _, m in ipairs(said) do if tostring(m):find("all checks done", 1, true) then allDone = true end end
  assert(allDone, "says what to send when everything's done")
  SlashCmdList.SKILLROUTE("log off")
  assert(not SkillRouteDB.log.on, "log off")
  _G.print = realPrint
  print(("recorder: %d entries, steps ticked in order; last message: %s"):format(#SkillRouteDB.log.entries,
    tostring(said[#said - 1]):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
  _G.C_Container, _G.GetItemCount, _G.GetTime, _G.UnitGUID = savedC, savedCount, savedTime, savedGuid
  _G.GetItemInfo, _G.C_Item = function() return nil end, savedCItem
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
  SkillRouteDB.log = nil
end

-- another language: German names still match (profession via its rank spell,
-- recipes via the item they make, rank-ups via the skill they need)
do
  local tailorSpell = SkillRouteData.professions[197].spell
  assert(tailorSpell, "profession rank spell in the data")
  _G.GetSpellInfo = function(id) if id == tailorSpell then return "Schneiderei" end end
  local saved = { GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceSkillReq, GetTrainerServiceItemLink, npcName }
  npcName = "Ausbilder"
  _G.GetNumTrainerServices = function() return 2 end
  _G.GetTrainerServiceInfo = function(i) if i == 1 then return "Erdene Weste" end return "Schneiderei", "Experte" end
  _G.GetTrainerServiceSkillReq = function(i) return "Schneiderei", i == 1 and 140 or 125, true end
  _G.GetTrainerServiceItemLink = function(i) if i == 1 then return "|Hitem:7051::|h" end end
  SkillRouteDB.trainer[197][8764] = nil
  Core.ScanTrainer()
  assert(SkillRouteDB.trainer[197][8764] and SkillRouteDB.trainer[197][8764].req == 140, "German recipe matched by its item")
  assert(SkillRouteDB.places.trainers[197].Ausbilder.ranks.Expert, "German rank-up recognised from its skill requirement")
  GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceSkillReq, GetTrainerServiceItemLink, npcName =
    saved[1], saved[2], saved[3], saved[4], saved[5]
  _G.GetSpellInfo = nil
end

-- minimap button and options window
do
  local O = ns.Options
  local b = O.CreateMinimapButton()
  assert(b, "minimap button created")
  local opened = 0
  local savedToggle = UI.Toggle
  UI.Toggle = function() opened = opened + 1 end
  b.OnClick(b, "LeftButton")
  assert(opened == 1, "left-click opens the window")
  UI.Toggle = savedToggle
  b.OnClick(b, "RightButton")
  assert(O.IsShown(), "right-click opens the options")
  -- dragging: cursor straight above the minimap centre -> 90 degrees, saved
  b.OnDragStart(b); local upd = rawget(b, "OnUpdate"); assert(upd, "drag follows the cursor"); upd(b)
  assert(math.abs(SkillRouteDB.settings.minimapAngle - 90) < 1e-6, "angle saved: " .. tostring(SkillRouteDB.settings.minimapAngle))
  -- a setting changed in the options re-plans with it
  O.Set("margin", 75)
  assert(SkillRouteDB.settings.margin == 75)
  O.Set("minimapHide", true); assert(not b:IsShown(), "minimap button hidden")
  O.Set("minimapHide", false); assert(b:IsShown(), "and shown again")
  SlashCmdList.SKILLROUTE("minimap off"); assert(not b:IsShown())
  SlashCmdList.SKILLROUTE("minimap on"); assert(b:IsShown())
  -- the two reworded sliders: their blue examples follow the slider and flip where the planner does
  assert(coins(O.FewerExample(0)):find("^Off"), coins(O.FewerExample(0)))
  assert(coins(O.FewerExample(5)):find("still") and coins(O.FewerExample(5)):find("10s to you"), coins(O.FewerExample(5)))
  assert(coins(O.FewerExample(10)):find("about even"), coins(O.FewerExample(10)))
  assert(coins(O.FewerExample(44)):find("orange 50s recipe") and coins(O.FewerExample(44)):find("88s to you"), coins(O.FewerExample(44)))
  assert(coins(O.FewerExample(100)):find("2g to you"), coins(O.FewerExample(100)))
  -- safety margin example: the same mean + z x sd the shopping list buys (20 crafts, sd sqrt 20)
  assert(O.MarginExample(50):find("enough for 20, the expected amount%. Runs short about half the time"), O.MarginExample(50))
  assert(O.MarginExample(75):find("enough for 24%. Runs short about 1 time in 4"), O.MarginExample(75))
  assert(O.MarginExample(90):find("enough for 26%. Runs short about 1 time in 10"), O.MarginExample(90))
  assert(O.MarginExample(99):find("enough for 31%. Runs short about 1 time in 100"), O.MarginExample(99))
  assert(O.MarginExample(93):find("7 times in 100"), O.MarginExample(93))
  assert(coins(O.ResaleExample(0)) == "Off: only what you spend counts.")
  assert(coins(O.ResaleExample(45)):find("counts as 15s %(30s minus 15s back%)"), coins(O.ResaleExample(45)))
  assert(coins(O.ResaleExample(80)):find("pays for itself"), coins(O.ResaleExample(80)))
  do -- where and how long you list: the AH's cut and the deposit (share of the vendor price)
    local st = SkillRouteDB.settings
    local n0, h0 = st.ahNeutral, st.ahHours
    st.ahNeutral, st.ahHours = nil, nil
    local cut, dep, h = Core.AHTerms()
    assert(cut == 0.05 and dep == 0.6 and h == 24, "default: your faction's AH, 24 h")
    st.ahNeutral, st.ahHours = true, 8
    cut, dep, h = Core.AHTerms()
    assert(cut == 0.15 and math.abs(dep - 1.0) < 1e-9 and h == 8, "neutral 8 h: 15% cut, 5 x 20% deposit")
    st.ahNeutral, st.ahHours = nil, 12
    assert(select(3, Core.AHTerms()) == 24, "an unknown listing time: 24 h")
    st.ahNeutral, st.ahHours = n0, h0
  end
  local moved = 0
  for _, f in ipairs(frames) do
    local h = rawget(f, "OnValueChanged")
    if h then
      h(f, 44)
      moved = moved + 1
    end
  end
  assert(moved >= 4, "sliders built: " .. moved)
  -- three tabs: General, Buying & selling, Map; one page at a time, the last one remembered
  local pg = O._pages
  assert(pg and #pg == 3, "three pages")
  O.ShowPage(2)
  assert(not pg[1].shown and pg[2].shown and SkillRouteDB.settings.optionsTab == 2, "Buying & selling shown")
  O.ShowPage(3)
  assert(not pg[2].shown and pg[3].shown, "Map shown")
  O.ShowPage(1)
  assert(pg[1].shown and not pg[2].shown and SkillRouteDB.settings.optionsTab == 1, "General shown")
  SkillRouteDB.settings.optionsTab = nil
  assert(SkillRouteDB.settings.crowded == nil, "no crowded slider any more")
  local seen88, seenOrange
  for _, fs in ipairs(texts) do
    if type(fs.text) == "string" and coins(fs.text):find("88s to you") then seen88 = true end
    if type(fs.text) == "string" and coins(fs.text) == "up to 44s" then seenOrange = true end
  end
  assert(seen88 and seenOrange, "dragging Prefer fewer crafts to 44s rewrites its value and example")
  SkillRouteDB.settings.craftValue, SkillRouteDB.settings.resale = nil, nil
  -- the full route window steps aside while the options are open, then comes back
  O.Toggle() -- close first
  UI.Toggle(197); assert(UI.IsShown())
  -- the shopping list says what "need" and "expected" mean, with your margin
  UI._state.mode = "shopping"; UI.Refresh()
  local legend
  for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("need: covers bad luck", 1, true) then legend = t end end
  local m = SkillRouteDB.settings.margin or 90
  assert(legend and legend.text:find(m .. "% sure", 1, true) and legend.shown, "shopping legend: " .. tostring(legend and legend.text))
  UI._state.mode = "route"; UI.Refresh()
  assert(not legend.shown, "route view: no legend")
  O.Toggle(); assert(O.IsShown() and not UI.IsShown(), "route window hidden while options are open")
  O.Toggle(); assert(not O.IsShown() and UI.IsShown(), "and back when they close")
  UI.Toggle(); assert(not UI.IsShown())
  O.Toggle(); O.Toggle(); assert(not UI.IsShown(), "a closed route window stays closed")
  SkillRouteDB.settings.mini = false
  fire("TRADE_SKILL_SHOW"); assert(UI.IsShown(), "opened with the profession window")
  O.Toggle(); fire("TRADE_SKILL_CLOSE"); O.Toggle()
  assert(not UI.IsShown(), "profession window closed meanwhile: the route window doesn't come back")
  SkillRouteDB.settings.mini = nil
  O.Toggle()
  O.Toggle(); assert(not O.IsShown(), "options close")
  SkillRouteDB.settings.margin = nil
end

-- First Aid: Expert from the book (Horde vendor), Artisan from the "Triage" quest
do
  assert(not Core.NearestTrainer(129, 3), "no trainer teaches Expert First Aid")
  local book = Core.RankBook(129, 3)
  assert(book and book.name == "Expert First Aid - Under Wraps" and book.loc and book.loc.npc == "Balai Lok'Wein",
    "Horde: book from Balai Lok'Wein, got " .. tostring(book and book.loc and book.loc.npc))
  local q = Core.RankQuest(129, 4)
  assert(q and q.title == "Triage" and q.loc.npc == "Doctor Gregory Victor" and q.skill == 225, "Horde: Triage from Doctor Gregory Victor")
  print(("First Aid (Horde): Expert -> buy %s from %s, %s; Artisan -> quest %s from %s"):format(
    book.name, book.loc.npc, Core.Where(book.loc), q.title, q.loc.npc))
  -- the window row
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "First Aid", 0, 150, 150, 0, 0, 129 end
  UI.Toggle(129)
  local row
  for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("Buy Expert First Aid", 1, true) then row = v end end
  assert(row, "window shows the book row")
  UI.Toggle()
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
end

-- Fishing: route + Expert book (Old Man Heming sells to both factions) + Artisan quest
do
  local book = Core.RankBook(356, 3)
  assert(book and book.name:find("Expert Fishing") and book.loc and book.loc.npc == "Old Man Heming", "fishing book vendor")
  local q = Core.RankQuest(356, 4)
  assert(q and q.title == "Nat Pagle, Angler Extreme", "fishing Artisan quest")
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Fishing", 0, 100, 150, 0, 0, 356 end
  UI.Toggle(356)
  local row
  for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("catches", 1, true) and v:find("~") then row = v end end
  assert(row, "fishing rows")
  local tipRow
  for _, f in ipairs(frames) do if rawget(f, "tipTitle") == "Fishing" and rawget(f, "tip") then tipRow = f end end
  assert(tipRow, "fishing row's tooltip is titled Fishing")
  -- an empty left text gives a tooltip line no height, so the rows overlap in game
  local gt, labels = GameTooltip, {}
  GameTooltip = { AddLine = function() end, AddDoubleLine = function(_, a) labels[#labels + 1] = a end }
  UI.AddTipLines(tipRow.tip)
  UI.AddTipLines({ { "Catches", "225-250: ~187" }, { "", "250-275: ~212" } })
  GameTooltip = gt
  assert(#labels >= 3, "fishing tooltip rows")
  for _, l in ipairs(labels) do assert(l ~= "", "tooltip row with an empty label") end
  UI.Toggle()
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
  print(("Fishing: Expert book from %s, Artisan quest '%s' from %s"):format(book.loc.npc, q.title, q.loc.npc))
end

-- Cooking with nothing on the AH: farmable ingredients make the route possible,
-- shown as "Farm ..." and not counted in what you spend
do
  local savedPrices = {}
  for k, v in pairs(prices) do savedPrices[k] = v; prices[k] = nil end
  local saved = { GetProfessions, GetProfessionInfo }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Cooking", 0, 1, 75, 0, 0, 185 end
  local plan = Core.Plan(185, 75)
  assert(#plan.steps > 0 and #plan.gaps == 0, "cooking planned from farmable ingredients")
  local farmRows, spent = 0, 0
  for _, b in ipairs(plan.shopping.buy) do
    if b.farm then farmRows = farmRows + 1 else spent = spent + (b.price or 0) * b.buy end
  end
  assert(farmRows > 0, "farm rows in the shopping list")
  assert(math.abs(plan.total - spent) < 1, "farmed items not counted in 'Buy for'")
  local first
  for _, b in ipairs(plan.shopping.buy) do if b.farm then first = b break end end
  print(("cooking 1-75 without AH prices: %d steps, %d farm rows, e.g. Farm %d x %s: %s"):format(
    #plan.steps, farmRows, first.buy, first.name, Core.FarmText(first.item)))
  GetProfessions, GetProfessionInfo = saved[1], saved[2]
  for k, v in pairs(savedPrices) do prices[k] = v end
end

local Data = SkillRouteData
-- Farm zones sorted by faction (harness player is Horde): Alliance land last and marked,
-- and it only sets the cost when no Horde or contested zone has the item
do
  local marked, checked = 0, 0
  for item, src in pairs(Data.farm) do
    local seenEnemy = false
    for line in (Core.FarmText(item, true) .. "\n"):gmatch("(.-)\n") do
      local enemy = line:find("(Alliance)", 1, true) ~= nil
      assert(not line:find("(Horde)", 1, true), "own faction is never marked")
      assert(enemy or not seenEnemy, "Alliance zones come after the others: " .. item)
      seenEnemy = seenEnemy or enemy
      if enemy then marked = marked + 1 end
    end
    local bestOk, bestAny = math.huge, math.huge
    for _, s in ipairs(src) do
      local z, c = s[1] == "m" and s[3] or s[2], s[1] == "m" and s[4] or s[3]
      if c > 0 then
        bestAny = math.min(bestAny, 100 / c)
        if Data.zoneSide[z] ~= "A" then bestOk = math.min(bestOk, 100 / c) end
      end
    end
    local want = (bestOk < math.huge and bestOk or bestAny) * 25
    assert(math.abs(Core.FarmCost(item) - want) < 1e-6, "farm cost uses Horde/contested zones first: " .. item)
    checked = checked + 1
  end
  local t = Core.FarmText(723)
  assert(not t:find("^Goretusk"), "Westfall (Alliance) isn't listed first for Horde: " .. t)
  print(("farm zones by faction: %d items, %d Alliance-zone sources marked and listed last; Horde sees 723 as: %s")
    :format(checked, marked, t))
end

-- SkillRoute's own AH scan, freshest price wins, and what you paid
do
  local P = ns.Prices
  local queue, savedAfter = {}, C_Timer.After
  C_Timer.After = function(_, f) queue[#queue + 1] = f end
  local function run() for _ = 1, 50 do local f = table.remove(queue, 1); if not f then return end; f() end end
  _G.hooksecurefunc = function(t, name, fn)
    local orig = t[name]
    t[name] = function(...) local r = orig(...); fn(...); return r end
  end
  local money = 100000
  _G.GetMoney = function() return money end
  local results = { { itemKey = { itemID = 2589 }, minPrice = 50, totalQuantity = 30 }, { itemKey = { itemID = 2589 }, minPrice = 40, totalQuantity = 12 },
                    { itemKey = { itemID = 4306 }, minPrice = 300, totalQuantity = 7 } }
  local full, sent = false, 0
  _G.C_AuctionHouse = {
    SendBrowseQuery = function() sent = sent + 1; full = false end,
    GetBrowseResults = function() return results end,
    RequestMoreBrowseResults = function() full = true end,
    HasFullBrowseResults = function() return full end,
    IsThrottledMessageSystemReady = function() return true end,
    StartCommoditiesPurchase = function() end,
    ConfirmCommoditiesPurchase = function() end,
  }
  local pf
  for _, f in ipairs(frames) do local e = rawget(f, "events"); if e and e.AUCTION_HOUSE_BROWSE_RESULTS_ADDED then pf = f end end
  assert(pf, "price events registered")
  local function fireP(ev, ...) pf.OnEvent(pf, ev, ...) end
  local realPrint = print; local said = {}
  _G.print = function(s) said[#said + 1] = tostring(s) end

  assert(not P.Scan(), "no scan with the AH closed")
  _G.AuctionHouseFrame = stubObj()
  fire("AUCTION_HOUSE_SHOW"); fireP("AUCTION_HOUSE_SHOW")
  local scanBtn
  for _, f in ipairs(frames) do if f.text == "SkillRoute: Scan AH" then scanBtn = f end end
  assert(scanBtn, "Scan button on the auction house window")
  assert(rawget(scanBtn, "strata") == nil and scanBtn.level == AuctionHouseFrame:GetFrameLevel() + 5,
    "Scan button: the AH window's strata, a few levels above it (a window in front covers it)")
  assert(P.Scan() and P.Scanning(), "scan starts at the AH")
  assert(scanBtn.text == "Scanning...", "button shows progress: " .. tostring(scanBtn.text))
  run(); assert(sent == 1, "one browse search for the whole AH")
  fireP("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- first page: asks for more
  assert(full, "asked for the next page")
  assert(scanBtn.text == "Scanning 3", "short progress label: " .. tostring(scanBtn.text))
  fireP("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")   -- all in: stored
  run()
  assert(not P.Scanning(), "scan finished")
  assert(scanBtn.text == "SkillRoute: Scan AH", "button back to Scan AH")
  local b = P.Book()
  assert(b.items[2589] == 40 and b.items[4306] == 300 and b.count == 2, "lowest price per item kept")
  assert(b.listed[2589] == 42 and P.Listed(4306) == 7, "how many are listed, all versions together")
  assert(Core.PriceSource():find("SkillRoute scan"), Core.PriceSource())

  -- freshest wins: same day and Auctionator's time unknown -> ours; older ours -> Auctionator
  assert(P.Freshest(2589, 99, 0) == 40)
  assert(P.Freshest(2589, 99, nil) == 40, "Auctionator age unknown: ours (exact time)")
  b.t = time() - 3 * 86400
  assert(P.Freshest(2589, 99, 0) == 99, "Auctionator's newer price wins")
  assert(P.Freshest(2589, nil, nil) == 40, "only ours")
  b.t = time()

  -- a search of your own mid-scan stops it; nothing saved
  results = { { itemKey = { itemID = 2589 }, minPrice = 1 } }
  assert(P.Scan()); run()
  C_AuctionHouse.SendBrowseQuery({ searchString = "linen" })
  assert(not P.Scanning(), "stopped by another search")
  assert(b.items[2589] == 40, "nothing saved from a stopped scan")
  -- an empty search (Auctionator's full scan) doesn't stop it; closing the AH does
  assert(P.Scan()); run()
  C_AuctionHouse.SendBrowseQuery({ searchString = "" })
  assert(P.Scanning(), "empty search carries on")
  fireP("AUCTION_HOUSE_CLOSED")
  assert(not P.Scanning() and b.items[2589] == 40, "closing the AH cancels")

  -- the AH's "ready" event sends the next page at once; then the second pass prices the
  -- amount your routes need along the price ladder
  local isReady, searched = true, nil
  C_AuctionHouse.IsThrottledMessageSystemReady = function() return isReady end
  C_AuctionHouse.MakeItemKey = function(id) return { itemID = id } end
  local looked = {}
  C_AuctionHouse.GetItemKeyInfo = function(k) looked[k.itemID] = true; return { isCommodity = true } end
  C_AuctionHouse.SendSearchQuery = function(key) assert(looked[key.itemID], "item info asked before searching"); searched = key.itemID end
  local ladder = { { unitPrice = 60, quantity = 50 }, { unitPrice = 40, quantity = 2 } }
  C_AuctionHouse.GetNumCommoditySearchResults = function() return #ladder end
  C_AuctionHouse.GetCommoditySearchResultInfo = function(_, i) return ladder[i] end
  local savedBuy = Core.BuyList
  Core.BuyList = function() return { [2589] = 10 } end
  results = { { itemKey = { itemID = 2589 }, minPrice = 40 } }
  fire("AUCTION_HOUSE_SHOW")
  said = {}
  local savedCItem, loaded = _G.C_Item, {}
  _G.C_Item = setmetatable({ RequestLoadItemDataByID = function(id) loaded[id] = true end,
                             IsItemDataCachedByID = function(id) return loaded[id] or false end }, { __index = savedCItem })
  assert(P.Scan()); run()
  assert(loaded[2589], "materials asked to load at the start of the scan")
  isReady = false
  fireP("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- wants the next page, AH not ready
  assert(not full, "waits for the AH")
  isReady = true
  fireP("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  assert(full, "sent as soon as the AH said it's ready")
  fireP("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
  do local q = queue; queue = {}; for _, f in ipairs(q) do f() end end -- the short pause (not the timeouts)
  assert(P.Scanning() and searched == 2589, "second pass searches the material")
  assert(scanBtn.text == "Pricing 1/1", "button: " .. tostring(scanBtn.text))
  fireP("COMMODITY_SEARCH_RESULTS_UPDATED", 2589); run()
  assert(not P.Scanning(), "done")
  assert(P.Own(2589) == 56, "10 priced along the ladder: 2 at 40s + 8 at 60s = 56 each: " .. tostring(P.Own(2589)))
  assert(P.CostFor({ { 10, 1 } }, 3) == 10, "beyond what's listed: at the dearest price")
  local line = said[#said] or ""
  assert(line:find("pages:") and line:find("1 of 1 materials priced for the amounts you need"), line)
  local pi2 = Core.PriceInfo(2589)
  assert(pi2.ah == 56 and pi2.cheapest == 40 and pi2.forN == 10, "tooltip shows the amount and the cheapest")
  -- re-planned with the ladder prices, the routes buy more of it and a new material: the
  -- kept ladder prices the new amount without a search, the new material is searched too
  do
    local calls = 0
    Core.BuyList = function()
      calls = calls + 1
      if calls == 1 then return { [2589] = 10 } end
      return { [2589] = 52, [4306] = 5 }
    end
    results = { { itemKey = { itemID = 2589 }, minPrice = 40 }, { itemKey = { itemID = 4306 }, minPrice = 300 } }
    local sent = {}
    C_AuctionHouse.SendSearchQuery = function(key) sent[#sent + 1] = key.itemID; searched = key.itemID end
    local ladders = { [2589] = ladder, [4306] = { { unitPrice = 300, quantity = 1 }, { unitPrice = 500, quantity = 9 } } }
    C_AuctionHouse.GetNumCommoditySearchResults = function(id) return #(ladders[id] or {}) end
    C_AuctionHouse.GetCommoditySearchResultInfo = function(id, i) return ladders[id][i] end
    queue = {}
    assert(P.Scan()); run()
    fireP("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fireP("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    do local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
    assert(sent[1] == 2589, "first round: the route's material")
    fireP("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
    do local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
    assert(sent[2] == 4306 and #sent == 2, "extra round: only the new material is searched")
    assert(P.Own(2589) == 59, -- 2 at 40 + 50 at 60, for 52
      "kept ladder priced for 52: " .. tostring(P.Own(2589)))
    fireP("COMMODITY_SEARCH_RESULTS_UPDATED", 4306); run()
    assert(P.Own(4306) == math.floor((300 + 4 * 500) / 5 + 0.5), "new material on its ladder: " .. tostring(P.Own(4306)))
    assert(not P.Scanning() and said[#said]:find("2 of 2 materials"), tostring(said[#said]))
    assert(calls <= 4, "at most two extra rounds: " .. calls)
    -- a ladder never stops: the rounds end after two even if the route keeps changing
    local n = 0
    Core.BuyList = function() n = n + 1; return { [10000 + n] = 1 } end
    results = {}
    for i = 1, 5 do results[i] = { itemKey = { itemID = 10000 + i }, minPrice = 10 } end
    ladders = setmetatable({}, { __index = function() return { { unitPrice = 10, quantity = 5 } } end })
    queue = {}
    assert(P.Scan()); run()
    fireP("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fireP("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    for _ = 1, 10 do
      do local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
      if not P.Scanning() then break end
      fireP("COMMODITY_SEARCH_RESULTS_UPDATED", searched)
    end
    assert(not P.Scanning() and said[#said]:find("3 of 3 materials"), "first list + two extra rounds: " .. tostring(said[#said]))
  end
  -- a dropped search is sent again; a material with no answer is retried once, and an
  -- answer that came without the event is read at the timeout
  Core.BuyList = function() return { [2589] = 10, [4306] = 5 } end
  results = { { itemKey = { itemID = 2589 }, minPrice = 40 }, { itemKey = { itemID = 4306 }, minPrice = 300 } }
  local sends = {}
  C_AuctionHouse.SendSearchQuery = function(key) sends[#sends + 1] = key.itemID end
  local silent = {} -- item -> ladder the AH holds without firing the event
  C_AuctionHouse.GetNumCommoditySearchResults = function(id) return silent[id] and #silent[id] or 0 end
  C_AuctionHouse.GetCommoditySearchResultInfo = function(id, i) return silent[id][i] end
  queue = {}
  assert(P.Scan()); run()
  fireP("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fireP("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
  do local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
  assert(sends[1] == 2589, "first material searched")
  fireP("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  assert(sends[2] == 2589, "dropped search sent again")
  silent[2589] = { { unitPrice = 45, quantity = 99 } }
  -- the timeouts: answer was there without the event -> used; next material no answer at all
  local function timeouts() local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
  local function until_(cond) for _ = 1, 30 do if cond() then return true end; timeouts() end return cond() end
  assert(until_(function() return sends[#sends] == 4306 end) and P.Own(2589) == 45,
    "answer read without its event, then the next material after a pause: " .. tostring(P.Own(2589)))
  assert(until_(function() return #sends == 4 end) and sends[4] == 4306, "no answer: retried once")
  assert(until_(function() return not P.Scanning() end), "then skipped and finished")
  assert(said[#said]:find("1 of 2 materials") and said[#said]:find("1 retried"), said[#said])
  -- an error inside the second pass stops it with a message (never stuck at "Pricing 1/N")
  Core.BuyList = function() return { [2589] = 10 } end
  results = { { itemKey = { itemID = 2589 }, minPrice = 40 } }
  local savedMake = C_AuctionHouse.MakeItemKey
  C_AuctionHouse.MakeItemKey = function() error("Usage: bad argument") end
  SkillRouteDB.lastError = nil
  assert(P.Scan()); run()
  fireP("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fireP("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
  do local q = queue; queue = {}; for _, f in ipairs(q) do f() end end -- the pause, then the failing search
  assert(not P.Scanning() and said[#said]:find("stopped on an error"), "error: scan stops: " .. tostring(said[#said]))
  assert(SkillRouteDB.lastError and SkillRouteDB.lastError:find("second pass"), "and /sr check has it")
  SkillRouteDB.lastError = nil
  C_AuctionHouse.MakeItemKey = savedMake
  -- a material that never answers and never times out: the watchdog stops it after 15 s
  local clock = 1000
  local savedGT = _G.GetTime
  _G.GetTime = function() return clock end
  C_AuctionHouse.SendSearchQuery = function() end
  silent = {}
  local savedAfter2 = C_Timer.After
  local slow = {}
  C_Timer.After = function(d, f) if d >= 1 and d < 5 then slow[#slow + 1] = f else queue[#queue + 1] = { d, f } end end
  queue = {}
  assert(P.Scan())
  local function step() local q = queue; queue = {}; for _, x in ipairs(q) do clock = clock + (x[1] or 0); x[2]() end end
  step()
  fireP("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fireP("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
  for _ = 1, 10 do if not P.Scanning() then break end; step() end
  assert(not P.Scanning() and said[#said]:find("stalled on material 1"), "watchdog: " .. tostring(said[#said]))
  C_Timer.After, _G.GetTime = savedAfter2, savedGT
  queue = {}
  C_Timer.After = function(_, f) queue[#queue + 1] = f end

  -- the diagnostic log: /sr scanlog sums it up
  local log = P.ScanLogLines()
  local joined = table.concat(log, "\n")
  assert(joined:find("by AH ready at send", 1, true) and joined:find("events after first tries that failed", 1, true)
    and #SkillRouteDB.scanLog.items >= 1, joined)
  realPrint("scanlog sample:\n  " .. table.concat(log, "\n  "))
  Core.BuyList = savedBuy
  _G.C_Item = savedCItem
  realPrint("scan summary: " .. line)

  -- what you paid: 5 at 1s each; used when the AH has none
  C_AuctionHouse.StartCommoditiesPurchase(999123, 5)
  C_AuctionHouse.ConfirmCommoditiesPurchase(999123, 5)
  fireP("COMMODITY_PRICE_UPDATED", 100, 500)
  money = money - 500
  fireP("COMMODITY_PURCHASE_SUCCEEDED")
  assert(P.LastPaid(999123) == 100, "paid 1s each")
  -- AH purchases arrive by mail: counted as owned until you collect them (no buying twice)
  assert(Core.InMail(999123) == 5 and Core.Owned(999123) >= 5, "5 bought: in the mail")
  assert(Core.Price(999123) == 100, "no AH price: what you paid")
  local pi = Core.PriceInfo(2589)
  assert(pi.ah == P.Own(2589) and pi.src == "SkillRoute scan" and pi.age == 0, "tooltip info (the amount-priced average)")

  _G.print = realPrint
  fire("AUCTION_HOUSE_CLOSED")
  C_Timer.After, _G.C_AuctionHouse, _G.AuctionHouseFrame = savedAfter, nil, nil
  SkillRouteDB.prices, SkillRouteDB.paid = nil, nil
  Core.InvalidatePatterns()
  print(("own AH scan: %d items in one search, freshest-price rules and paid prices OK"):format(b.count))
end

-- Working Overtime: the rank comes from your Legacy Tree talents, nothing to set
do
  local O = ns.Options
  local manual = Core.Bonus()
  assert(Core.OvertimeInfo().rank == nil and O.OvertimeText():find("Couldn't read"), "no C_Traits: manual value")
  local rank = 3
  _G.C_Traits = {
    GetConfigIDByTreeID = function(tree) return tree == 1187 and 77 or nil end,
    GetTreeNodes = function() return { 10, 11 } end,
    GetNodeInfo = function(_, node) return node == 11 and { activeEntry = { entryID = 501 }, entryIDs = { 501 }, activeRank = rank }
                                          or { entryIDs = { 500 }, activeRank = 1 } end,
    GetEntryInfo = function(_, e) return { definitionID = e + 1000 } end,
    GetDefinitionInfo = function(d) return { spellID = d == 1501 and 1225451 or 999 } end,
  }
  assert(Core.ReadOvertime() and math.abs(Core.Bonus() - 0.12) < 1e-9, "rank 3 = 12%: " .. Core.Bonus())
  assert(O.OvertimeText():find("Rank 3 of 5"), O.OvertimeText())
  rank = 9; Core.ReadOvertime(); assert(math.abs(Core.Bonus() - 0.20) < 1e-9, "capped at rank 5")
  rank = 0; Core.ReadOvertime(); assert(Core.Bonus() == 0 and O.OvertimeText():find("Not learned"), "not learned")
  _G.C_Traits.GetConfigIDByTreeID = function() return nil end
  assert(not Core.ReadOvertime() and Core.Bonus() == 0, "tree not loaded yet: keeps the last rank read")
  _G.C_Traits = nil
  print(("working overtime: read from the Legacy Tree (rank 3 = 12%%); manual value %d%% only without it"):format(manual * 100))
end

-- essence swap, rank-up reminder, bank grab, trainer panel
do
  -- essences: 3 lesser = 1 greater; the cheaper form prices both
  local savedP = { prices[10938], prices[10939] }
  prices[10938], prices[10939] = 500, 900        -- greater is cheaper per lesser (300)
  assert(Core.Price(10938) == 300, "lesser priced via greater: " .. tostring(Core.Price(10938)))
  assert(Core.Price(10939) == 900, "greater stays")
  local other, n2, _, how = Core.EssenceSwap(10938, 7)
  assert(other == 10939 and n2 == 3 and how == "split", "buy 3 greater for 7 lesser, split")
  prices[10938], prices[10939] = 200, 900         -- 3 lesser (600) beat a greater
  assert(Core.Price(10939) == 600 and select(4, Core.EssenceSwap(10939, 2)) == "combine")
  assert(Core.EssenceSwap(10938, 5) == nil, "lesser is fine as it is")
  prices[10938], prices[10939] = savedP[1], savedP[2]

  -- rank-up reminder: capped at 150 with a higher target -> one message, once
  local H = ns.Helpers
  local savedSkills = Core.Skills
  Core.Skills = function() return { [197] = { rank = 150, max = 150 } } end
  Core.Char().targets[197] = 300
  local msg = H.RankMessage(197, { rank = 150, max = 150 })
  assert(msg and msg:find("capped at 150") and msg:find("Expert"), tostring(msg))
  assert(not H.RankMessage(197, { rank = 149, max = 150 }), "not capped yet")
  local out, realPrint = {}, print
  _G.print = function(s) out[#out + 1] = s end
  H.CheckRanks(); H.CheckRanks()
  _G.print = realPrint
  assert(#out == 1, "reminded once per cap: " .. #out)
  Core.Skills = savedSkills

  -- bank: moves whole stacks of what the next steps need
  local plan = Core.Plan(197, 300)
  Core.Char().lastLine = 197
  local want, byLine = H.BagNeeds()
  local item = next(want)
  assert(item, "the next steps need something")
  local names = {}
  for _, p in ipairs(byLine) do names[#names + 1] = p.name end
  assert(#byLine >= 1 and table.concat(names, ","):find("Tailoring"), "every crafting profession you have: " .. table.concat(names, ","))
  -- the tooltip lists only what's in the bank: 12 of the item banked, one item not at all
  local other
  for it in pairs(want) do if it ~= item then other = it; break end end
  local savedHave, savedBags = Core.Have, Core.InBags
  Core.Have = function(it) return it == item and 12 or 0 end
  Core.InBags = function() return 0 end
  local shown, missing = H.BankRows({ { name = "Tailoring", items = { [item] = 40, [other or 1] = 5 } } })
  assert(#shown == 1 and #shown[1][2] == 1 and shown[1][2][1][2] == 12 and shown[1][2][1][3] == 40, "take 12 of 40")
  assert(missing == 1, "one material not in the bank")
  Core.Have, Core.InBags = savedHave, savedBags
  local moved, inBags, free, accepts = {}, 0, 5, true
  _G.C_Container = {
    GetContainerNumSlots = function(bag) return bag == -1 and 2 or 0 end,
    GetContainerItemInfo = function(bag, slot) if bag == -1 and slot == 1 then return { itemID = item, stackCount = 20 } end end,
    UseContainerItem = function(bag, slot) moved[#moved + 1] = bag .. ":" .. slot; if accepts then inBags = inBags + 20 end end,
    GetContainerNumFreeSlots = function(bag) return bag == 0 and free or 0, 0 end,
  }
  local savedIB = Core.InBags
  Core.InBags = function(id) return id == item and inBags or 0 end
  local said
  _G.print = function(x) said = x end
  -- room in the bags: moved, and what arrived is reported
  local n = H.TakeFromBank()
  assert(n == 1 and moved[1] == "-1:1", "took the stack from the bank")
  assert(said:find("took 20 ", 1, true) and not said:find("full"), "what arrived: " .. said)
  -- bags full: nothing moved, and it says so
  moved, inBags, free = {}, 0, 0
  n = H.TakeFromBank()
  assert(n == 0 and #moved == 0 and said:find("Your bags are full: 1 stack stayed in the bank"), "full: " .. said)
  -- the game refuses the move: not reported as taken
  moved, inBags, free, accepts = {}, 0, 3, false
  H.TakeFromBank()
  assert(said:find("nothing could be moved") and said:find("1 stack stayed"), "refused: " .. said)
  _G.print = realPrint
  Core.InBags = savedIB
  _G.C_Container = nil
  -- bank tabs (newer clients): only the tabs; a reagent bag you carry is never "the bank"
  _G.Enum = { BagIndex = { Backpack = 0, ReagentBag = 5, Bank = -1, CharacterBankTab_1 = 6, CharacterBankTab_2 = 7 } }
  local b = H.BankBags()
  assert(#b == 2 and b[1] == 6 and b[2] == 7, "bank tabs only")
  _G.Enum = { BagIndex = { Backpack = 0, ReagentBag = 5, Bank = -1 } }
  b = H.BankBags()
  for _, x in ipairs(b) do assert(x ~= 5 and x ~= 0, "never a carried bag: " .. x) end
  _G.Enum = nil
  -- a bag addon's bank window is found by name, the biggest visible one
  local function frameAt(name, l, b, w, h, alpha)
    return setmetatable({ GetName = function() return name end, IsVisible = function() return true end,
      GetWidth = function() return w end, GetHeight = function() return h end, GetEffectiveAlpha = function() return alpha or 1 end,
      GetLeft = function() return l end, GetRight = function() return l + w end, GetBottom = function() return b end,
      GetTop = function() return b + h end }, { __index = function() return function() end end })
  end
  local bagAddon = frameAt("Baganator_BankViewFrame", 400, 200, 600, 400)
  local offscreen = frameAt("OtherBankWindow", -5000, 200, 900, 900)
  local clear = frameAt("ClearBankWindow", 100, 100, 900, 900, 0)
  _G.BankFrame = frameAt("BankFrame", -3000, -3000, 400, 400) -- moved away by the bag addon
  local tiny = frameAt("SomeBankIcon", 500, 500, 20, 20)
  local savedUIP = _G.UIParent
  _G.UIParent = setmetatable({ GetChildren = function() return tiny, offscreen, clear, bagAddon end,
    GetWidth = function() return 1920 end, GetHeight = function() return 1080 end }, { __index = savedUIP })
  assert(H.BankWindow() == bagAddon, "the bag addon's on-screen bank window, not off-screen or transparent ones")
  local holder = frameAt("BagAddonBankHolder", 0, 0, 1920, 1080)
  -- a forbidden frame: touching it (even GetName) errors in game
  local forbidden = setmetatable({ IsForbidden = function() return true end },
    { __index = function() return function() error("Attempt to access forbidden object") end end })
  local kids = { forbidden, tiny, offscreen, clear, bagAddon, holder }
  _G.UIParent = setmetatable({ GetChildren = function() return unpack(kids) end,
    GetWidth = function() return 1920 end, GetHeight = function() return 1080 end }, { __index = savedUIP })
  assert(H.BankWindow() == bagAddon, "a full-screen holder frame isn't the bank window")
  local said = {}
  local rp = print; _G.print = function(x) said[#said + 1] = x end
  SlashCmdList.SKILLROUTE("bank")
  _G.print = rp
  assert(#said >= 3 and table.concat(said, "\n"):find("docks to: Baganator_BankViewFrame", 1, true), "/sr bank explains")
  _G.UIParent = setmetatable({ GetChildren = function() return tiny end,
    GetWidth = function() return 1920 end, GetHeight = function() return 1080 end }, { __index = savedUIP })
  assert(H.BankWindow() == nil, "Blizzard's bank moved off screen: not docked to it")
  _G.UIParent, _G.BankFrame = savedUIP, nil

  -- trainer panel: route recipes this trainer offers, with Learn buttons
  local TP = ns.TrainerPanel
  local st
  for _, s in ipairs(plan.steps) do if s.spell and s.learn == "trainer" then st = s; break end end
  if st then
    local saved = { GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceSkillReq, GetTrainerServiceItemLink, GetTrainerServiceCost }
    _G.GetNumTrainerServices = function() return 1 end
    _G.GetTrainerServiceInfo = function() return st.name, "", "AVAILABLE?" end -- odd type: skill decides
    _G.GetTrainerServiceSkillReq = function() return "Tailoring", 100, true end -- your skill is 110
    _G.GetTrainerServiceItemLink = nil
    _G.GetTrainerServiceCost = function() return 500 end
    local d = TP.Collect()
    assert(d and #d.items == 1 and d.items[1].spell == st.spell and d.items[1].now and d.totalNow == 500, "route recipe at this trainer")
    _G.ClassTrainerFrame = stubObj(); _G.wipe = function(t) for k in pairs(t) do t[k] = nil end end
    SkillRouteDB.lastError = nil
    TP.Refresh()
    assert(not SkillRouteDB.lastError, "trainer panel draws: " .. tostring(SkillRouteDB.lastError))
    local learnAll = false
    for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("^1 recipe your route uses") then learnAll = true end end
    assert(learnAll, "panel lists it")
    _G.ClassTrainerFrame = nil
    GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceSkillReq, GetTrainerServiceItemLink, GetTrainerServiceCost =
      saved[1], saved[2], saved[3], saved[4], saved[5]
    print(("trainer panel: %s (used %d-%d) at this trainer"):format(st.name, st.from, st.to))
  end
  -- a tool the route crafts (Runed Truesilver Rod) is listed too, before the step needing it
  do
    local saved = { Core.Plan, Core.TrainerService, Core.Skills, Core.IsRecipeKnown, GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceSkillReq }
    _G.GetNumTrainerServices = function() return 2 end
    _G.GetTrainerServiceInfo = function() return "x", "", "available" end
    _G.GetTrainerServiceSkillReq = function() return "Enchanting", 200, true end
    Core.TrainerService = function(i) if i == 1 then return 333, 13868, 210, 3960, "available" end return 333, 13702, 200, 3600, "available" end
    Core.Skills = function() return { [333] = { rank = 210, max = 225 } } end
    Core.IsRecipeKnown = function() return false end
    Core.Plan = function() return { line = 333, steps = { { spell = 13868, name = "Enchant Gloves - Agility", from = 210, to = 225,
      tools = { { item = 11145, craftSpell = 13702, from = 210 } } } } } end
    local d = TP.Collect()
    assert(d and #d.items == 2 and d.items[1].spell == 13702 and d.items[1].tool and d.items[2].spell == 13868,
      "the rod first, then the enchant: " .. tostring(d and #d.items))
    assert(d.items[1].name:find("(tool)", 1, true) and d.items[1].now and d.totalNow == 7560, "learnable now, in Learn all")
    Core.Plan, Core.TrainerService, Core.Skills, Core.IsRecipeKnown = saved[1], saved[2], saved[3], saved[4]
    GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceSkillReq = saved[5], saved[6], saved[7]
  end
  print("essence swap, rank reminder (" .. msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "), bank grab OK")
end

-- what the profession window says about a recipe wins: "not learned" un-knows it,
-- even if it was recorded before or the game's spell check says otherwise
do
  local T = C_TradeSkillUI
  local savedInfo, savedIPS = T.GetRecipeInfo, _G.IsPlayerSpell
  Core.ScanRecipes()
  assert(Core.IsRecipeKnown(197, 3848), "learned in the window")
  T.GetRecipeInfo = function(id) return { learned = id ~= 3848, relativeDifficulty = 3 } end
  _G.IsPlayerSpell = function() return true end
  Core.ScanRecipes()
  assert(Core.IsRecipeKnown(197, 3848) == false, "listed as not learned: not known")
  local savedIDs = T.GetAllRecipeIDs
  T.GetAllRecipeIDs = function() return { 2963 } end -- search box: shorter list
  Core.ScanRecipes()
  assert(Core.IsRecipeKnown(197, 3848) == false and Core.IsRecipeKnown(197, 2963), "unlisted recipes keep their state")
  T.GetAllRecipeIDs, T.GetRecipeInfo, _G.IsPlayerSpell = savedIDs, savedInfo, savedIPS
  Core.ScanRecipes()
  assert(Core.IsRecipeKnown(197, 3848), "learned again")
  print("known recipes: the window's learned / not learned wins; search-filtered lists don't forget")
end

-- clients with only C_Item.GetItemCount (no global GetItemCount): bag counts still work
do
  local savedG, savedC = _G.GetItemCount, _G.C_Item
  _G.GetItemCount = nil
  _G.C_Item = setmetatable({ GetItemCount = function(item, bank) return item == 4305 and (bank and 30 or 19) or 0 end },
                           { __index = savedC })
  assert(Core.InBags(4305) == 19 and Core.Have(4305) == 30, "C_Item counts: bags 19, with bank 30")
  local r = SkillRouteData.professions[197].recipes
  local spell
  for id, x in pairs(r) do if x.r and #x.r == 2 and x.r[1] == 4305 then spell = id; break end end
  if spell then assert(Core.CraftableNow(197, spell) == math.floor(19 / r[spell].r[2]), "Craft all counts bags via C_Item") end
  _G.GetItemCount, _G.C_Item = savedG, savedC
  print("bag counts via C_Item.GetItemCount OK")
end

-- a maxed profession (300/300) says so instead of looking for a route to 301
do
  local saved = Core.Skills
  Core.Skills = function() return { [129] = { rank = 300, max = 300 } } end
  local plan, err, why = Core.Plan(129, 300)
  assert(plan == nil and why == "maxed" and err:find("maxed %(300/300%)"), tostring(err))
  local bn = ns.Helpers.BagNeeds()
  assert(next(bn) == nil and next(Core.BuyList()) == nil, "nothing to buy or take for it")
  Core.Skills = saved
  print("maxed: " .. err)
end

-- Buy: Auctionator's shopping list when installed; else the AH's own search, one per click
do
  local plan = { line = 197, shopping = { craft = {} } }
  local st = { spell = 1, from = 140 }
  local savedSS, savedAdd, savedAuc = Core.StepShopping, Core.AddStepToAuctionator, _G.Auctionator
  Core.StepShopping = function() return { { item = 4338, name = "Mageweave Cloth", qty = 111 }, { item = 4291, name = "Silken Thread", qty = 6 } } end
  local added = 0
  Core.AddStepToAuctionator = function() added = added + 1; return true end
  local searched = {}
  _G.AuctionHouseFrame = { SearchBar = { SetSearchText = function(_, t) searched[#searched + 1] = t end, StartSearch = function() end } }
  fire("AUCTION_HOUSE_SHOW")
  _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() end, CreateShoppingList = function() end } } }
  assert(Core.CanBuyHere() and Core.BuyStep(plan, st) == "Buy" and added == 1 and #searched == 0, "Auctionator first")
  _G.Auctionator = nil
  local said = {}
  local rp = print; _G.print = function(x) said[#said + 1] = x end
  assert(Core.CanBuyHere(), "Buy still offered without Auctionator")
  assert(Core.BuyStep(plan, st) == "Next 2/2" and searched[1] == "Mageweave Cloth", "first material searched")
  assert(Core.BuyStep(plan, st) == "Buy" and searched[2] == "Silken Thread", "then the next")
  assert(Core.BuyStep(plan, st) == "Next 2/2" and searched[3] == "Mageweave Cloth", "and round again")
  _G.print = rp
  assert(said[1]:find("you need 111") and said[1]:find("1 of 2"), said[1])
  fire("AUCTION_HOUSE_CLOSED")
  assert(not Core.CanBuyHere(), "no Buy with the AH closed")
  Core.StepShopping, Core.AddStepToAuctionator, _G.Auctionator, _G.AuctionHouseFrame = savedSS, savedAdd, savedAuc, nil
  print("buy: Auctionator first; without it the AH search, one material per click")
end

-- another profession can make a material: a blacksmith who mines smelts the bars
do
  local savedSkills, savedIPS, savedCount = Core.Skills, _G.IsPlayerSpell, _G.GetItemCount
  Core.Skills = function() return { [164] = { rank = 200, max = 225 }, [186] = { rank = 200, max = 225 } } end
  _G.IsPlayerSpell = function(id) return id == 10097 end -- Smelt Mithril
  local savedP = {}
  -- everything dear except mithril ore, so the route's recipes use Mithril Bar
  for id in pairs(SkillRouteData.items) do savedP[id] = prices[id]; prices[id] = 1000000 end
  prices[3860], prices[3858] = 8000, 1000 -- Mithril Bar 80s, Mithril Ore 10s
  _G.GetItemCount = function(id, bank) return id == 3858 and 500 or 0 end -- plenty of ore in the bags
  Core.InvalidatePatterns()
  local other, from = Core.OtherMakers(164)
  assert(other[10097] and from[10097] == 186, "Smelt Mithril offered to Blacksmithing")
  local plan = Core.Plan(164, 225)
  local smelt, barBuy, oreBuy
  for _, c in ipairs(plan.shopping.craft) do if c.spell == 10097 then smelt = c end end
  for _, b in ipairs(plan.shopping.buy) do
    if b.item == 3860 then barBuy = b.buy end
    if b.item == 3858 then oreBuy = b.buy end
  end
  if smelt then
    assert(smelt.line == 186 and not barBuy and (oreBuy or 0) == 0, "smelt the bars from your ore, buy none: " .. tostring(barBuy) .. "/" .. tostring(oreBuy))
    print(("cross-profession: Blacksmithing 200-225 smelts %d Mithril Bar from ore you have (Mining)"):format(smelt.n))
    -- the shopping list says so
    SkillRouteDB.settings.mini = false
    UI.Toggle(164); UI.SetMode("shopping")
    local row
    for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("^Make %d+ x Mithril Bar") then row = v end end
    assert(row and row:find("Mining: Smelt Mithril", 1, true), "shopping row: " .. tostring(row))
    print("  shopping list: " .. row:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    UI.SetMode("route"); UI.Toggle()
    SkillRouteDB.settings.mini = nil
  else
    error("the test route should use Mithril Bar")
  end
  -- owned bars count first: with 40 bars, fewer are smelted
  if smelt then
    _G.GetItemCount = function(id) return (id == 3858 and 500) or (id == 3860 and 40) or 0 end
    Core.InvalidatePatterns()
    local plan2 = Core.Plan(164, 225)
    local s2 = 0
    for _, c in ipairs(plan2.shopping.craft) do if c.spell == 10097 then s2 = c.n end end
    assert(s2 <= math.max(0, smelt.n - 40) + 1, "owned bars used first: " .. s2 .. " vs " .. smelt.n)
  end
  for id, v in pairs(savedP) do prices[id] = v end
  Core.Skills, _G.IsPlayerSpell, _G.GetItemCount = savedSkills, savedIPS, savedCount
  Core.InvalidatePatterns()
end

-- the waypoint arrow points the right way whichever order the game gives world axes in
do
  local A = ns.Arrow
  local savedMap, savedV = _G.C_Map, _G.CreateVector2D
  _G.CreateVector2D = function(x, y) return { x = x, y = y } end
  local function check(northFirst)
    _G.C_Map = setmetatable({ GetWorldPosFromMapPos = function(map, v)
      local north, west = (1 - v.y) * 1000, (1 - v.x) * 1000
      return 1, northFirst and { x = north, y = west } or { x = west, y = north }
    end }, { __index = savedMap })
    local ax = A._axes(northFirst and 101 or 102)
    local function bearing(tx, ty, facing)
      local pc, pa, pb = A._worldOf(1, 0.5, 0.5)
      local tc, ta, tb = A._worldOf(1, tx, ty)
      return A.Bearing(pc, pa, pb, facing, tc, ta, tb, ax)
    end
    local near = function(a, b) return math.abs((a - b + math.pi) % (2 * math.pi) - math.pi) < 1e-6 end
    local a, d = bearing(0.5, 0.4, 0)
    assert(near(a, 0) and math.abs(d - 100) < 1e-6, "north while facing north: straight ahead, 100 yd")
    assert(near(bearing(0.6, 0.5, 0), -math.pi / 2), "east while facing north: to the right")
    assert(near(bearing(0.4, 0.5, 0), math.pi / 2), "west: to the left")
    assert(near(bearing(0.5, 0.6, 0), math.pi), "south: behind")
    assert(near(bearing(0.5, 0.4, math.pi / 2), -math.pi / 2), "north while facing west: to the right")
  end
  check(true); check(false)
  -- a waypoint click without TomTom opens SkillRoute's arrow
  local savedTT = _G.TomTom
  _G.TomTom = nil
  local rp = print; _G.print = function() end
  local how = Core.Waypoint({ npc = "Josef Gregorian", ui = 90, x = 70.8, y = 29.2, zone = "Undercity" })
  _G.print = rp
  assert(how == "arrow" and A.Target() and A.Target().title == "Josef Gregorian", "arrow set: " .. tostring(how))
  assert(A.Target().route and A.Target().route:find("Fastest", 1, true), "route line: " .. tostring(A.Target().route))
  -- a visited NPC (no route of its own) gets its route from the data
  local someone
  for id, n in pairs(SkillRouteData.npcs) do if n[12] then someone = n; break end end
  local named = Core.NPCsNamed(someone[1])
  assert(#named >= 1, "found by name")
  A.Clear(); assert(not A.Target())
  _G.TomTom = savedTT
  -- data world positions -> the game's, axis order worked out from an NPC known both ways
  local ref
  for _, n in pairs(SkillRouteData.npcs) do if n[12] and n[10] and n[3] == 1 then ref = n; break end end
  for _, swapped in ipairs({ false, true }) do
    A._resetOrders()
    _G.C_Map = setmetatable({ GetWorldPosFromMapPos = function(ui, v)
      if ui == ref[12] and math.abs(v.x - ref[10] / 100) < 1e-9 and math.abs(v.y - ref[11] / 100) < 1e-9 then
        return 1, swapped and { x = ref[5], y = ref[4] } or { x = ref[4], y = ref[5] }
      end
      return 1, { x = 0, y = 0 }
    end }, { __index = savedMap })
    local c, a, b = A.DataToWorld(1, 100, 200)
    assert(c == 1 and (swapped and (a == 200 and b == 100) or (a == 100 and b == 200)), "axis order: " .. tostring(swapped))
  end
  -- the arrow points at the route's first stop (a flight master), then the NPC
  local savedNearest = Core.NearestNPC
  Core.NearestNPC = function() return { via = { "flight to Orgrimmar", "boat/zeppelin: Orgrimmar and Undercity" },
    first = { map = 1, x = 100, y = 200, label = "Flight master, Thunder Bluff" } } end
  local rp2 = print; _G.print = function() end
  Core.Waypoint({ npc = "Josef Gregorian", ui = 90, x = 70.8, y = 29.2, zone = "Undercity", id = 1 })
  _G.print = rp2
  local t = A.Target()
  assert(t.leg and t.leg.label == "Flight master, Thunder Bluff" and t.leg.cont == 1, "first stop: the flight master")
  assert(t.route:find("flight to Orgrimmar, then boat/zeppelin", 1, true), t.route)
  -- the distance line names the first stop as such (the title is the destination)
  local savedMap, savedFacing, savedV2 = _G.C_Map, _G.GetPlayerFacing, _G.CreateVector2D
  _G.CreateVector2D = function(x, y) return { x = x, y = y } end
  _G.C_Map = setmetatable({ GetWorldPosFromMapPos = function(_, v) return 1, { x = v.x * 1000, y = v.y * 1000 } end },
    { __index = savedMap })
  _G.GetPlayerFacing = function() return 0 end
  A.Update()
  _G.C_Map, _G.GetPlayerFacing, _G.CreateVector2D = savedMap, savedFacing, savedV2
  local legText
  for _, x in ipairs(texts) do local v = rawget(x, "text"); if type(v) == "string" and v:find("Flight master, Thunder Bluff|r, ", 1, true) then legText = v end end
  assert(legText and legText:find("First:|r", 1, true), "leg line: " .. tostring(legText))
  Core.NearestNPC = function() return { first = { shortcut = "Hearthstone to Orgrimmar" } } end
  A.Reroute()
  assert(A.Target().leg.shortcut == "Hearthstone to Orgrimmar", "a hearthstone first")
  Core.NearestNPC = function() return {} end
  A.Reroute()
  assert(A.Target().leg == nil, "last leg: straight to the NPC")
  -- on a flight: not sent back to the flight master you left; rerouted on landing
  Core.NearestNPC = function() return { via = { "flight to Sun Rock Retreat" },
    first = { map = 1, x = 100, y = 200, label = "Flight master, Thunder Bluff" } } end
  _G.UnitOnTaxi = function() return true end
  A.Update()
  assert(A.Target().leg == nil and A.Target().route:find("On a flight", 1, true), "in flight: straight at the NPC")
  _G.UnitOnTaxi = function() return false end
  A.Update()
  assert(A.Target().leg and A.Target().leg.label == "Flight master, Thunder Bluff", "landed: rerouted at once")
  _G.UnitOnTaxi = nil
  A.Update()
  print("arrow in flight: " .. "On a flight -> rerouted on landing")
  Core.NearestNPC = savedNearest
  A.Clear()
  assert(A.Bearing(1, 0, 0, 0, 2, 5, 5, { 1, 0, 0, 1 }) == nil, "another continent: no arrow")
  _G.C_Map, _G.CreateVector2D = savedMap, savedV
  print("waypoint arrow: right direction and distance with either world-axis order")
end

-- SkillRoute's own buying (no Auctionator): price, then pay exactly that
do
  local BP = ns.BuyPanel
  local calls = {}
  local savedAH, savedGT, savedMoney, savedAuc = _G.C_AuctionHouse, _G.GetTime, _G.GetMoney, _G.Auctionator
  _G.Auctionator = nil
  _G.C_AuctionHouse = {
    StartCommoditiesPurchase = function(item, qty) calls[#calls + 1] = "start " .. item .. " " .. qty end,
    ConfirmCommoditiesPurchase = function(item, qty) calls[#calls + 1] = "confirm " .. item .. " " .. qty end,
    CancelCommoditiesPurchase = function() calls[#calls + 1] = "cancel" end,
    SendBrowseQuery = function() end, -- the AH window can be searched
  }
  local clock, gold = 100, 1000000
  _G.GetTime = function() return clock end
  _G.GetMoney = function() return gold end
  local bf
  for _, f in ipairs(frames) do local e = rawget(f, "events"); if e and e.COMMODITY_PRICE_UNAVAILABLE then bf = f end end
  local function ev(name, ...) bf.OnEvent(bf, name, ...) end
  assert(BP.CanUse())
  BP.Open({ { item = 4338, name = "Mageweave Cloth", qty = 111, expect = 407 }, { item = 9999, name = "Odd Thing", qty = 1 } }, "test")
  local it
  -- docking: right of the AH if the panel fits there, else left of it, else right + clamp
  assert(BP._side(100, 900, 440, 1920) == "right", "room on the right")
  assert(BP._side(1100, 1900, 440, 1920) == "left", "AH at the screen's right: dock left")
  assert(BP._side(300, 1700, 440, 1920) == nil, "neither side fits")
  assert(BP._side(1000, 1476, 440, 1920) == "right", "exactly fits on the right")
  do
    local bp
    for _, f in ipairs(frames) do if rawget(f, "name") == "SkillRouteBuy" then bp = f end end
    assert(bp and rawget(bp, "clamped"), "buy panel clamped to the screen")
    local function ah(l, r, s)
      return setmetatable({ GetLeft = function() return l end, GetRight = function() return r end,
        GetEffectiveScale = function() return s end }, { __index = function() return function() end end })
    end
    local savedTo, savedUIP = bp.dockTo, _G.UIParent
    _G.UIParent = setmetatable({ GetWidth = function() return 1920 end, GetEffectiveScale = function() return 1 end },
      { __index = function() return function() end end })
    local function anchor() local p = rawget(bp, "pts")[1]; return p.point, p.relPoint, p.x end
    for _, c in ipairs({ { 100, 900, 1, "TOPLEFT", "TOPRIGHT", 4 }, { 1100, 1900, 1, "TOPRIGHT", "TOPLEFT", -4 },
                         { 300, 1700, 1, "TOPLEFT", "TOPRIGHT", 4 },
                         { 900, 1500, 1.5, "TOPRIGHT", "TOPLEFT", -4 } }) do -- scaled: 1350..2250 on screen
      bp.dockTo = ah(c[1], c[2], c[3])
      BP.Open({ { item = 1, name = "x", qty = 1 } }, "t")
      local pt, rp, x = anchor()
      assert(#rawget(bp, "pts") == 1 and pt == c[4] and rp == c[5] and x == c[6],
        ("dock %d-%d x%s: %s %s %s"):format(c[1], c[2], c[3], tostring(pt), tostring(rp), tostring(x)))
    end
    -- the AH moved while the panel is open: docked again when the drag ends
    do
      local hooked, savedHook, savedAHF = {}, _G.hooksecurefunc, _G.AuctionHouseFrame
      local savedPanel = bp
      _G.hooksecurefunc = function(t, name, fn) hooked[name] = fn end
      local L, R = 100, 900
      local f = ah(0, 0, 1); f.GetLeft = function() return L end; f.GetRight = function() return R end
      f.StopMovingOrSizing = function() end
      _G.AuctionHouseFrame = f
      BP._reset()
      BP.Open({ { item = 1, name = "x", qty = 1 } }, "t")
      for _, g in ipairs(frames) do if rawget(g, "name") == "SkillRouteBuy" then bp = g end end
      assert(hooked.StopMovingOrSizing, "AH drag end hooked")
      local pt = anchor(); assert(pt == "TOPLEFT", "docked right first")
      L, R = 1100, 1900; hooked.StopMovingOrSizing()
      pt = anchor(); assert(pt == "TOPRIGHT" and #rawget(bp, "pts") == 1, "AH dragged right: panel moves to its left")
      bp:Hide(); L, R = 100, 900; hooked.StopMovingOrSizing()
      pt = anchor(); assert(pt == "TOPRIGHT", "hidden panel left alone")
      _G.hooksecurefunc, _G.AuctionHouseFrame = savedHook, savedAHF
      rawset(bp, "name", nil) -- the test's second panel: not counted with the real windows
      BP._reset(savedPanel); bp = savedPanel
    end
    bp.dockTo, _G.UIParent = savedTo, savedUIP
    BP.Open({ { item = 4338, name = "Mageweave Cloth", qty = 111, expect = 407 }, { item = 9999, name = "Odd Thing", qty = 1 } }, "test")
    it = BP.Items()
  end
  local searched, savedSearch, savedOpen = {}, Core.SearchAH, Core.ahOpen
  Core.SearchAH = function(name) searched[#searched + 1] = name; return true end
  Core.ahOpen = true
  BP._click(1)
  assert(calls[1] == "start 4338 111" and it[1].state == "quoting", "asked for a quote")
  assert(searched[1] == "Mageweave Cloth", "Price also searches the AH window for it: " .. tostring(searched[1]))
  ev("COMMODITY_PRICE_UPDATED", 407, 45177)
  assert(it[1].state == "quoted" and it[1].total == 45177, "quote shown")
  -- well above usual: the usual price shown with it, and it fits the row's one line
  for _, q in ipairs({ { 484, 290 }, { 16662, 11000 }, { 999999, 400000 } }) do -- the fit check measures each
    it[1].expect = q[2]
    ev("COMMODITY_PRICE_UPDATED", q[1], q[1]) -- a total you can pay: "each" (not "not enough gold")
    local info
    for _, t in ipairs(texts) do
      local v = rawget(t, "text")
      if type(v) == "string" and v:find("well above usual", 1, true) then info = v end
    end
    assert(info and info:find("well above usual|r (" .. UI.Money(q[2]) .. ")", 1, true), "usual price in brackets: " .. tostring(info))
    print("well above usual: " .. info:gsub("|T[^|]*|t", "@"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  end
  it[1].expect, it[1].warn = 407, nil
  ev("COMMODITY_PRICE_UPDATED", 407, 45177)
  BP._click(1)
  assert(#calls == 1, "a click the moment a quote arrives doesn't buy (it hasn't been seen)")
  clock = clock + 1
  ev("COMMODITY_PRICE_UPDATED", 450, 49950) -- the price moved
  clock = clock + 0.1
  BP._click(1)
  assert(#calls == 1 and it[1].total == 49950, "a changed quote needs a new click")
  clock = clock + 1
  BP._click(1)
  assert(calls[2] == "confirm 4338 111" and it[1].state == "buying", "bought at the quote shown")
  assert(#searched == 1, "Buy doesn't search again")
  Core.SearchAH, Core.ahOpen = savedSearch, savedOpen
  ev("COMMODITY_PURCHASE_SUCCEEDED")
  assert(it[1].state == "bought", "done")
  -- more than 10 materials: pages reach them all
  local many = {}
  for k = 1, 12 do many[k] = { item = 5000 + k, name = "Thing " .. k, qty = 1 } end
  BP.Open(many, "many")
  BP.Page(1)
  BP._click(11)
  assert(calls[#calls] == "start 5011 1", "item 11 reachable on page 2")
  -- a purchase made elsewhere (the AH's own window) while ours is only quoted: not ours
  ev("COMMODITY_PRICE_UPDATED", 10, 10)
  ev("COMMODITY_PURCHASE_SUCCEEDED")
  assert(BP.Items()[11].state == "quoted", "someone else's purchase isn't marked bought here")
  BP.Open({ { item = 4338, name = "Mageweave Cloth", qty = 111, expect = 407 }, { item = 9999, name = "Odd Thing", qty = 1 } }, "test")
  it = BP.Items()
  -- not a stackable item: Search instead
  BP._click(2)
  ev("COMMODITY_PRICE_UNAVAILABLE")
  assert(it[2].state == "search", "not stackable: search")
  -- its note is short enough for one line (the row is 200 wide; it used to wrap into the next row)
  local note
  for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("then buy from the list", 1, true) then note = v end end
  assert(note and #note:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") <= 34, "short note: " .. tostring(note))
  -- not enough gold: no Buy
  BP.Open({ { item = 4338, name = "Mageweave Cloth", qty = 999 } }, "test2")
  BP._click(1); ev("COMMODITY_PRICE_UPDATED", 407, 406593)
  gold = 1000
  clock = clock + 1
  local before = #calls
  BP.Refresh()
  BP._click(1)
  assert(#calls == before and BP.Items()[1].state == "quoted", "not enough gold: nothing bought")
  -- Buy without Auctionator opens the panel
  local savedSS = Core.StepShopping
  Core.StepShopping = function() return { { item = 4338, name = "Mageweave Cloth", qty = 5 } } end
  assert(Core.BuyStep({ line = 197, shopping = { craft = {} } }, { spell = 1, from = 1, name = "Bolt" }) == "Buy" and BP.IsShown()
    and BP.Items()[1].qty == 5, "step Buy opens the buying panel")
  -- "usual" isn't today's listing: a look at the AH (Price's own search, or another
  -- addon's) records today's lowest, which a quote would then be measured against
  do
    local PB = ns.Prices.Book()
    local saved = { PB.items, PB.t, PB.seen, PB.depth }
    PB.items, PB.t, PB.depth = { [4338] = 290 }, time() - 3 * 86400, {}
    PB.seen = { [4338] = { p = 484, listed = 500, t = time() } }
    assert(Core.AHPrice(4338) == 484, "today's look is the freshest price")
    Core.BuyStep({ line = 197, shopping = { craft = {} } }, { spell = 1, from = 1, name = "Bolt" })
    assert(BP.Items()[1].expect == 290, "usual = the scan's price, not today's look: " .. tostring(BP.Items()[1].expect))
    local all = Core.ShoppingToBuy({ shopping = { buy = { { item = 4338, name = "Mageweave Cloth", buy = 3, price = 484 } } } })
    assert(all[1].expect == 290, "the shopping list's Buy too: " .. tostring(all[1].expect))
    PB.items = {}
    assert(Core.UsualPrice(4338) == nil, "never scanned (and no TSM): no usual price, no warning")
    PB.items, PB.t, PB.seen, PB.depth = saved[1], saved[2], saved[3], saved[4]
  end
  Core.StepShopping = savedSS
  ev("AUCTION_HOUSE_CLOSED")
  _G.C_AuctionHouse, _G.GetTime, _G.GetMoney, _G.Auctionator = savedAH, savedGT, savedMoney, savedAuc
  print("buying panel: quote, pay the quote shown, re-confirm a changed price, search for non-stackables")
end

-- one-of-a-kind items (a rod, a pattern): Price finds the cheapest listing, Buy pays exactly it
do
  local BP = ns.BuyPanel
  local calls, listings = {}, {}
  local saved = { _G.C_AuctionHouse, _G.GetTime, _G.GetMoney, _G.C_Timer, _G.Auctionator }
  local queue = {}
  local function runTimers() local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
  _G.C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
  _G.Auctionator = nil
  local clock, gold = 100, 1000000
  _G.GetTime = function() return clock end
  _G.GetMoney = function() return gold end
  _G.C_AuctionHouse = {
    StartCommoditiesPurchase = function(item, qty) calls[#calls + 1] = "start " .. item end,
    ConfirmCommoditiesPurchase = function() end,
    CancelCommoditiesPurchase = function() end,
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) calls[#calls + 1] = "search " .. key.itemID end,
    GetNumItemSearchResults = function() return #listings end,
    GetItemSearchResultInfo = function(_, k) return listings[k] end,
    PlaceBid = function(id, amount) calls[#calls + 1] = "bid " .. id .. " " .. amount end,
  }
  local bf
  for _, f in ipairs(frames) do local e = rawget(f, "events"); if e and e.ITEM_SEARCH_RESULTS_UPDATED then bf = f end end
  assert(bf, "listing events registered")
  local function ev(name, ...) bf.OnEvent(bf, name, ...) end
  local c = Core.Char(); local savedMail = c.mail; c.mail = nil

  BP.Open({ { item = 7967, name = "Truesilver Rod", qty = 2, expect = 3500 } }, "rods")
  local x = BP.Items()[1]
  BP._click(1)
  ev("COMMODITY_PRICE_UNAVAILABLE") -- not stackable: look for listings instead of Search
  assert(calls[#calls] == "search 7967" and x.kind == "item" and x.state == "quoting", "searched its listings")
  -- yours is skipped; the cheapest other one is quoted, at exactly its buyout
  listings = { { auctionID = 11, buyoutAmount = 3000, quantity = 1, containsOwnerItem = true },
               { auctionID = 12, buyoutAmount = 3491, quantity = 1 },
               { auctionID = 13, buyoutAmount = 4000, quantity = 1 } }
  ev("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7967 })
  assert(x.state == "quoted" and x.total == 3491 and x.listing.id == 12, "cheapest listing not yours: " .. tostring(x.total))
  BP._click(1)
  assert(not calls[#calls]:find("^bid"), "a click the moment the price appears doesn't buy")
  clock = clock + 1
  BP._click(1)
  assert(calls[#calls] == "bid 12 3491" and x.state == "buying", "pays exactly that listing")
  gold = gold - 3491
  ev("AUCTION_HOUSE_PURCHASE_COMPLETED", 12)
  assert(x.got == 1 and Core.InMail(7967) == 1, "one bought, on its way by mail")
  assert(x.state == "quoting" and calls[#calls] == "search 7967", "two needed: looks for the next listing")
  listings = { { auctionID = 13, buyoutAmount = 4000, quantity = 1 } }
  runTimers() -- answer arrives without its event: found by looking
  assert(x.state == "quoted" and x.total == 4000, "next listing quoted")
  clock = clock + 1
  BP._click(1)
  assert(calls[#calls] == "bid 13 4000")
  -- no "completed" event: the gold leaving your bags says it was bought
  gold = gold - 4000
  runTimers()
  assert(x.state == "bought" and x.spent == 7491 and Core.InMail(7967) == 2, "both bought for 74s 91c")
  -- someone else bought it first: the AH refuses, nothing paid, try again
  BP.Open({ { item = 7967, name = "Truesilver Rod", qty = 1 } }, "rods")
  x = BP.Items()[1]
  BP._click(1); ev("COMMODITY_PRICE_UNAVAILABLE")
  listings = { { auctionID = 14, buyoutAmount = 3500, quantity = 1 } }
  ev("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7967 })
  clock = clock + 1
  BP._click(1)
  runTimers() -- 4 s later, no gold left your bags
  assert(x.state == "failed" and Core.InMail(7967) == 2, "not bought: says so, nothing counted")
  -- none listed: says so
  BP.Open({ { item = 7967, name = "Truesilver Rod", qty = 1 } }, "rods")
  x = BP.Items()[1]
  listings = {}
  BP._click(1); ev("COMMODITY_PRICE_UNAVAILABLE")
  clock = clock + 6
  runTimers()
  assert(x.state == "none", "none listed: " .. tostring(x.state))

  ev("AUCTION_HOUSE_CLOSED")
  c.mail = savedMail
  _G.C_AuctionHouse, _G.GetTime, _G.GetMoney, _G.C_Timer, _G.Auctionator = saved[1], saved[2], saved[3], saved[4], saved[5]
  Core.Changed()
  print("one-of-a-kind items: cheapest listing (not yours), exact buyout, next listing, counted in the mail")
end

-- how many are listed doesn't change the choice (no crowded rule): it's only shown
do
  local P = ns.Prices
  local item, it
  for id, x in pairs(SkillRouteData.items) do
    if x[2] and x[2] >= 100 and not (SkillRouteData.disenchant and SkillRouteData.disenchant.of and SkillRouteData.disenchant.of[id]) then item, it = id, x; break end
  end
  local savedP, savedListed = prices[item], P.Listed
  prices[item] = math.floor(it[2] * 1.3 / 0.95) -- the AH pays ~30% more than a vendor
  P.Listed = function() return 5 end
  local a = Core.ItemAdvice(item, nil, 1)
  assert(a.best == "ah", "few listed: list it on the AH")
  P.Listed = function() return 80 end
  a = Core.ItemAdvice(item, nil, 1)
  assert(a.best == "ah" and a.crowded == nil, "80 listed: still list it on the AH")
  local action = UI.AfterCrafting(item, 1)
  assert(action:find("(80 listed)", 1, true) and not action:find("crowded", 1, true), action)
  P.Listed, prices[item] = savedListed, savedP
  print("many listed: " .. action:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- disenchanting in item tooltips: any weapon or armour, by quality and item level
do
  local TT = ns.Tooltip
  local savedCItem = _G.C_Item
  local fake = {}
  _G.C_Item = setmetatable({ GetItemInfo = function(id)
    local f = fake[id]
    if f then return "x", "link", f.q, f.ilvl, 0, "", "", 1, "", 0, f.sell or 3218, f.cls, f.sub end
  end }, { __index = savedCItem })
  fake[900001] = { q = 2, ilvl = 38, cls = 4, sub = 2 }         -- green leather, ilvl 38 (Spirit Hunter Headdress-like)
  fake[11288] = { q = 2, ilvl = 30, cls = 2, sub = 19 }         -- a wand enchanters make: never
  fake[250001] = { q = 3, ilvl = 150, cls = 4, sub = 1 }        -- a new Forever rare no bracket covers
  fake[217287] = { q = 2, ilvl = 45, cls = 2, sub = 19 }        -- Forever's Greater Mystic Wand (game: can't)
  fake[900002] = { q = 2, ilvl = 38, cls = 4, sub = 2 }         -- a green the data misses; tooltip says can't
  local key, skill = Core.DisenchantOf(900001)
  local loot = SkillRouteData.disenchant.loot[key]
  local mats = {}
  for i = 1, #loot, 4 do mats[loot[i]] = loot[i + 1] end
  assert(mats[11137] == 75 and mats[11135] == 20 and mats[11139] == 5, "ilvl 36-40: Vision Dust 75%, Greater Mystic 20%, Large Glowing 5%")
  assert(skill == 1, "Forever: no skill requirement (checked in game): " .. tostring(skill))
  assert(Core.DisenchantOf(11288) == nil, "enchanters' wands can't be disenchanted")
  assert(Core.DisenchantOf(217287) == nil, "Forever's Greater Mystic Wand: the game's no-disenchant flag")
  local nNever = 0
  for _ in pairs(SkillRouteData.disenchant.never) do nNever = nNever + 1 end
  assert(nNever > 1000, "the no-disenchant list comes from the game's item flag: " .. nNever)
  assert(select(3, Core.DisenchantOf(250001)) == true, "a new Forever rare: no guess")
  -- value: priced materials add up; one unpriced -> a lower bound, named
  local saved = { prices[11137], prices[11135], prices[11139] }
  prices[11137], prices[11135], prices[11139] = 900, 3100, nil
  local rows, total, missing = TT.Value(key)
  -- each at its listed price (9s -> 8s 99c, 31s -> 30s 99c), the sum to the copper (under 1g)
  assert(#rows == 3 and #missing == 1 and rows[1].price == 899 and total == 1941, "partial value: " .. total)
  local lines = TT.Lines(900001, true, 3218)
  local text = {}
  for _, l in ipairs(lines) do text[#text + 1] = (l[1] or "") .. " | " .. (l[2] or "") end
  local joined = table.concat(text, "\n")
  assert(joined:find("at least", 1, true) and joined:find("no price:", 1, true) and joined:find("Best:", 1, true), joined)
  -- material names in their quality colour; chance by the name, amount x price on the right
  local savedCI2 = _G.C_Item
  _G.C_Item = setmetatable({ GetItemInfo = function(id) if id == 11135 then return "Greater Mystic Essence", "l", 2 end
    return savedCI2.GetItemInfo and savedCI2.GetItemInfo(id) end,
    GetItemQualityColor = function(q) return 0.1, 1, 0, q == 2 and "ff1eff00" or "ffffffff" end }, { __index = savedCI2 })
  local ql = TT.Lines(900001, false, 3218)
  local savedSk = Core.Skills
  Core.Skills = function() return { [333] = { rank = 170, max = 225 } } end
  assert(TT.Lines(900001, false, 3218)[1][2] == "", "with Enchanting: no note")
  Core.Skills = function() return {} end
  assert(TT.Lines(900001, false, 3218)[1][2]:find("ff4040you don't have Enchanting", 1, true), "without: a red note")
  -- all priced, with Enchanting: results at 8s, 30s, 49s listed -> average 20s (19s after the cut)
  prices[11139] = 5000
  Core.Skills = function() return { [333] = { rank = 170, max = 225 } } end
  local savedItemP = prices[900001]
  local function tip(bound, vendor)
    local out, ls = {}, TT.Lines(900001, bound, vendor)
    for _, l in ipairs(ls) do out[#out + 1] = coins(l[1] .. (l[2] ~= "" and (" | " .. l[2]) or "")) end
    return table.concat(out, "\n"), ls
  end
  -- disenchanting wins over a 15s listing (14s listed, 13s after the cut) and a 10s vendor
  prices[900001] = 1500
  local adv = Core.ItemAdvice(900001, 170, 1, nil, { bound = false, vendor = 1000 })
  assert(adv.best == "de" and adv.deList == 2191 and adv.de == 2081 and adv.ahList == 1499 and adv.ah == 1424, "values: " ..
    tostring(adv.best) .. " " .. tostring(adv.deList) .. " " .. tostring(adv.de) .. " " .. tostring(adv.ahList) .. " " .. tostring(adv.ah))
  local joined2, ls = tip(false, 1000)
  assert(joined2:find("Average DE return | ~21s 91c\nBest: disenchant it, 21s 91c (20s 81c after the 5% cut)\n" ..
    "Compared to AH listing: 14s 99c (14s 24c after the 5% cut)\nCompared to vendor: 10s\nChecked via ", 1, true), joined2)
  assert(not joined2:find("after the AH cut", 1, true) and not joined2:find("compared:", 1, true)
    and not joined2:find("Disenchanting", 1, true), "old lines gone: " .. joined2)
  assert(coins(ls[#ls][1]):find("^Checked via "), "Checked via is the last line")
  for _, l in ipairs(ls) do
    if l[1]:find("Compared to", 1, true) or l[1]:find("Checked via", 1, true) then assert(l.wrap, "long lines wrap: " .. l[1]) end
  end
  -- listing wins (50s: 49s listed, 46s after the cut): disenchanting and the vendor compared
  prices[900001] = 5000
  local joined3 = tip(false, 1000)
  assert(joined3:find("Best: list it on the AH, 49s 99c (47s 49c after the 5% cut)\nCompared to disenchant: ~21s 91c (20s 81c after the 5% cut)\n" ..
    "Compared to vendor: 10s\nChecked via ", 1, true), joined3)
  -- no line for what isn't possible: a vendor that won't buy it; soulbound (no AH)
  assert(not tip(false, 0):find("Compared to vendor", 1, true), "vendor won't buy it: no vendor line")
  local joinedB = tip(true, 1000)
  assert(not joinedB:find("AH listing", 1, true) and joinedB:find("Best: disenchant it", 1, true), "soulbound: no AH line: " .. joinedB)
  -- the vendor wins: AH and disenchant compared, the vendor's price exact
  prices[900001] = 1500
  local joinedV = tip(false, 3218)
  assert(joinedV:find("Best: sell it to a vendor, 32s 18c\nCompared to AH listing: 14s 99c (14s 24c after the 5% cut)\n" ..
    "Compared to disenchant: ~21s 91c (20s 81c after the 5% cut)\nChecked via ", 1, true), joinedV)
  -- no fresh listing but a market value (Daring Dirk: vendor 64s, market ~4g 75s): look at the
  -- AH first; the advice itself (a.best) still counts only fresh prices
  do
    local savedSM = ns.Prices.SniperMarket
    prices[900001] = nil
    ns.Prices.SniperMarket = function(x) if x == 900001 then return 47500, 20, 1.5, false end end
    local m = Core.ItemAdvice(900001, 170, 1, nil, { bound = false, vendor = 6405 })
    assert(m.best == "vendor" and m.checkAH and m.marketOnly == 47500 and not m.ah, "market only: " .. tostring(m.best) .. " " .. tostring(m.checkAH))
    local jm = tip(false, 6405)
    assert(jm:find("Best: check the AH first, market ~4g 75s (none listed fresh)\nCompared to disenchant: ~21s 91c (20s 81c after the 5% cut)\n" ..
      "Compared to vendor: 64s 5c\n", 1, true) and not jm:find("AH listing", 1, true), jm)
    -- a market value that doesn't beat the best choice: the advice stands, the AH line names it
    ns.Prices.SniperMarket = function(x) if x == 900001 then return 2000, 20, 1.5, false end end
    local jl = tip(false, 6405)
    assert(jl:find("Best: sell it to a vendor, 64s 5c\nCompared to AH listing: none listed fresh, market ~20s\n", 1, true), jl)
    assert(not tip(true, 6405):find("market", 1, true), "soulbound: no market lines")
    ns.Prices.SniperMarket = savedSM
  end
  prices[900001] = savedItemP
  prices[11139] = nil
  print("disenchant tooltip:\n  " .. joined2:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]*|t ", ""):gsub("\n", "\n  "))
  Core.Skills = savedSk
  local essence
  for _, l in ipairs(ql) do if l[1]:find("Greater Mystic Essence", 1, true) then essence = l end end
  assert(essence and essence[1]:find("|cff1eff00", 1, true) and essence[1]:find("(20%)", 1, true) and essence[2]:find("^1%-2 x "),
    "quality colour, chance by the name, amount x price: " .. tostring(essence and (essence[1] .. " | " .. essence[2])))
  _G.C_Item = savedCI2
  -- the hook adds the lines once, until the tooltip is cleared
  local post
  _G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end }
  _G.Enum = { TooltipDataType = { Item = 0 } }
  local added = 0
  local tt = { GetItem = function() return "x", "|Hitem:900001::|h[x]|h" end, NumLines = function() return 1 end,
    GetName = function() return "TestTip" end, AddLine = function() added = added + 1 end,
    AddDoubleLine = function() added = added + 1 end, Show = function() end, GetOwner = function() return nil end }
  TT.Install()
  post(tt); local once = added; post(tt)
  assert(once > 3 and added == once, "lines added once: " .. once .. "/" .. added)
  -- a setter path where the tooltip doesn't know its item: the link comes from the arguments
  added = 0
  local blind = { GetItem = function() return nil end, NumLines = function() return 1 end,
    GetName = function() return "BlindTip" end, AddLine = function() added = added + 1 end,
    AddDoubleLine = function() added = added + 1 end, Show = function() end, GetOwner = function() return nil end }
  TT._add(blind, "|Hitem:900001::|h[x]|h")
  assert(added > 3, "lines from the setter's link")
  -- a recipe's tooltip ("Blueprint: Loom") with the item it makes inside: no lines for the
  -- inner item, and the tooltip is left for the recipe's own call
  local title
  _G.RecipeTipTextLeft1 = { GetText = function() return title end }
  local function recipeTip() added = 0; return { GetItem = function() return nil end, NumLines = function() return 3 end,
    GetName = function() return "RecipeTip" end, AddLine = function() added = added + 1 end,
    AddDoubleLine = function() added = added + 1 end, Show = function() end, GetOwner = function() return nil end } end
  title = "Pattern: x"
  local rt = recipeTip(); TT._add(rt, "|Hitem:900001::|h[x]|h")
  assert(added == 0 and rt.SkillRouteDE == nil, "the inner item of a recipe: nothing added, not marked")
  for _, t in ipairs({ "x", "Currently Equipped", "Pattern of x", ": x" }) do
    title = t; TT._add(recipeTip(), "|Hitem:900001::|h[x]|h")
    assert(added > 3, "titled '" .. t .. "': its own lines")
  end
  -- the tooltip only reported the inner item: the recipe's lines, found by its name
  title = "Pattern: x"
  local savedGII = _G.C_Item.GetItemInfo
  _G.C_Item.GetItemInfo = function(id)
    if id == "Pattern: x" then return "Pattern: x", "|cff1eff00|Hitem:900001::|h[Pattern: x]|h|r" end
    return savedGII(id)
  end
  rt = recipeTip(); TT._add(rt, "|Hitem:12345::|h[x]|h")
  assert(added > 3 and rt.SkillRouteDE, "the recipe's own lines, by its name: " .. added)
  _G.C_Item.GetItemInfo = savedGII
  _G.RecipeTipTextLeft1 = nil
  -- the game's "Cannot be disenchanted" line wins over the data
  assert(Core.DisenchantOf(900002), "a green the data thinks disenchants")
  local said = {}
  _G.NoDETipTextLeft2 = { GetText = function() return "Cannot be disenchanted" end }
  local nodeTip = { GetItem = function() return "x", "|Hitem:900002::|h[x]|h" end, NumLines = function() return 2 end,
    GetName = function() return "NoDETip" end, AddLine = function(_, t) said[#said + 1] = t end,
    AddDoubleLine = function(_, t) said[#said + 1] = t end, Show = function() end, GetOwner = function() return nil end }
  TT._add(nodeTip)
  for _, t in ipairs(said) do assert(not tostring(t):find("disenchant", 1, true), "no disenchant advice: " .. tostring(t)) end
  assert(Core.DisenchantOf(900002) == nil, "remembered for the session")
  _G.NoDETipTextLeft2 = nil
  print(("no-disenchant: %d items from the game's flag; tooltip line honoured (%d other lines)"):format(nNever, #said))
  _G.TooltipDataProcessor, _G.Enum = nil, nil
  -- the value works from either price source: SkillRoute's own scan alone, or Auctionator alone
  local P, savedAuc = ns.Prices, _G.Auctionator
  _G.Auctionator = nil
  local book = P.Book()
  local savedItems, savedT = book.items, book.t
  book.items, book.t = { [11137] = 1000, [11135] = 3000, [11139] = 5000 }, time()
  local _, ownTotal, ownMissing = TT.Value(key)
  assert(#ownMissing == 0 and ownTotal == 2273, -- listed 9s 99c, 29s 99c, 49s 99c: 22s 73c (under 1g: to the copper)
    "own scan only: " .. ownTotal)
  book.items, book.t = savedItems, savedT
  _G.Auctionator = savedAuc
  prices[11137], prices[11135], prices[11139] = 1000, 3000, 5000
  local _, aucTotal, aucMissing = TT.Value(key)
  assert(#aucMissing == 0 and math.abs(aucTotal - ownTotal) < 1, "Auctionator only: " .. aucTotal)
  print(("disenchant value: own scan %d c = Auctionator %d c"):format(ownTotal, aucTotal))
  prices[11137], prices[11135], prices[11139] = saved[1], saved[2], saved[3]
  _G.C_Item = savedCItem
  print("tooltip disenchant: " .. text[#text]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- "Checked via": one age when they all read the same, else newest to oldest; each source once
do
  local T = time()
  local ST = Core.StampText
  assert(ST({}) == nil, "nothing: no line")
  assert(ST({ { label = "AH search", t = T - 5 } }) == "AH search, just now", ST({ { label = "AH search", t = T - 5 } }))
  assert(ST({ { label = "AH search", t = T - 5 }, { label = "AH search", t = T - 20 } }) == "AH search, just now", "same age: one")
  local r = ST({ { label = "AH search", t = T - 5 }, { label = "AH addon", t = T - 90000 } })
  assert(r == "AH search and AH addon, just now to 1 day old", r)
  r = ST({ { label = "AH addon", t = T - 90000 }, { label = "AH search", t = T - 5 } })
  assert(r == "AH addon and AH search, just now to 1 day old", "newest first whatever the order: " .. r)
  assert(ST({ { label = "AH addon", age = 0 } }) == "AH addon, today", "by days when no time is known")
end

-- "keep it": items your routes still use are marked in their tooltips
do
  local TT = ns.Tooltip
  Core.InvalidatePatterns()
  local needs = Core.RouteNeeds()
  local item, list = next(needs)
  assert(item and list[1][1] == "Tailoring" and list[1][2] > 0, "the Tailoring route needs something")
  local line = TT.NeedLine(item)
  assert(line and line:find("keep it", 1, true) and line:find("Your Tailoring route needs " .. list[1][2], 1, true), tostring(line))
  assert(TT.NeedLine(999999999) == nil, "nothing for an item no route uses")
  -- the same amounts as the shopping list (same safety margin, bolts expanded)
  local checked = 0
  for _, b in ipairs(Core.Plan(197, 300).shopping.buy) do
    if b.need > 0 then
      local n = needs[b.item]
      assert(n and n[1][2] >= b.need, ("keep it %s = shopping %d for %s"):format(tostring(n and n[1][2]), b.need, b.item))
      checked = checked + 1
    end
  end
  assert(checked > 0, "compared keep-it with the shopping list")

  -- shown on a tooltip even when the item can't be disenchanted
  local added = {}
  local tt = { GetItem = function() return "x", "|Hitem:" .. item .. "::|h[x]|h" end, NumLines = function() return 1 end,
    GetName = function() return "NeedTip" end, AddLine = function(_, t) added[#added + 1] = t end,
    AddDoubleLine = function(_, t) added[#added + 1] = t end, Show = function() end, GetOwner = function() return nil end }
  TT._add(tt)
  assert(added[1] and added[1]:find("keep it", 1, true), "tooltip line: " .. tostring(added[1]))
  print("keep it: " .. line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- Re-plans: events that change nothing a route reads don't re-plan; /sr replans lists them
do
  local saved = { Core.Skills, Core.Owned, Core.InBags, Core.FavorBalance, Core.Standing }
  Core.Skills = function() return { [164] = { rank = 40, max = 75 } } end
  local owned, bags = { [2840] = 10 }, { [2840] = 4 }
  Core.Owned = function(i) return owned[i] or 0 end
  Core.InBags = function(i) return bags[i] or 0 end
  Core.ResetWatch()
  assert(Core.BagsChanged(), "first look: changed")
  assert(not Core.BagsChanged(), "same counts: no re-plan")
  owned[900999] = 3 -- an item no recipe of yours uses
  assert(not Core.BagsChanged(), "an unrelated item: no re-plan")
  owned[2840] = 11
  assert(Core.BagsChanged(), "a reagent count changed")
  bags[2840] = 9 -- moved from the bank to the bags: same total
  assert(Core.BagsChanged(), "bank -> bags counts too (the mining route and rank books read bags)")
  local fav = 5
  Core.FavorBalance = function() return fav end
  Core.FavorChanged()
  assert(not Core.FavorChanged(), "same Favor: no re-plan")
  fav = 6
  assert(Core.FavorChanged(), "Favor changed")
  Core.StandingChanged()
  assert(not Core.StandingChanged(), "same standings: no re-plan")
  -- through the events, with the route window open
  local wasOpen = UI.IsShown() and UI.CurrentLine() or nil
  UI.Toggle(164)
  local before = Core._replans[#Core._replans]
  fire("CURRENCY_DISPLAY_UPDATE")
  local e = Core._replans[#Core._replans]
  assert(e ~= before and e.skipped == "no Favor change", "currency event, no Favor change: skipped")
  owned[2840] = 12
  fire("BAG_UPDATE_DELAYED"); fire("SKILL_LINES_CHANGED")
  e = Core._replans[#Core._replans]
  assert(not e.skipped and e.why.BAG_UPDATE_DELAYED == 1 and e.why.SKILL_LINES_CHANGED == 1, "two events, one re-plan")
  local realPrint, said = print, {}
  _G.print = function(m) said[#said + 1] = m end
  SlashCmdList.SKILLROUTE("replans")
  _G.print = realPrint
  local all = table.concat(said, "\n")
  assert(all:find("BAG_UPDATE_DELAYED, SKILL_LINES_CHANGED", 1, true) and all:find("skipped (no Favor change)", 1, true), all)
  Core.Skills, Core.Owned, Core.InBags, Core.FavorBalance, Core.Standing = unpack(saved, 1, 5)
  Core.ResetWatch()
  if wasOpen then UI.Toggle(wasOpen) elseif UI.IsShown() then UI.Toggle() end -- leave the window as it was
end
-- a long footer: the timing goes first; if it still wraps, the list ends above it
do
  local footer, scroll = ns.UI._footer()
  assert(footer and scroll, "route window built")
  local total = "Buy for 485g 38s 10c (~385g 30s 65c of it after level 35) + 3g 20s training"
  footer.GetFont = function() return "f", 12 end
  footer.GetStringHeight = function(self) return #(rawget(self, "text") or "") > 90 and 28 or 14 end
  footer:SetText(total .. "   |cff808080planned in 33.9 ms|r")
  assert(rawget(footer, "text") == total and scroll.bottom == 34, "timing dropped, one line: " .. tostring(rawget(footer, "text")))
  footer:SetText("Gathering route: about 120 gathers   |cff808080planned in 3.0 ms|r")
  assert(rawget(footer, "text"):find("planned in", 1, true), "room for it: timing kept")
  footer.GetStringHeight = function() return 28 end
  footer:SetText(total .. total)
  assert(scroll.bottom == 48, "still two lines: list ends above it: " .. tostring(scroll.bottom))
  footer.GetStringHeight = function() return 14 end
  ns.UI.FitFooter()
  assert(scroll.bottom == 34, "one line again: " .. tostring(scroll.bottom))
  -- the timing cut while the window was narrow comes back when it is made wider
  footer.GetStringHeight = function(self) return #(rawget(self, "text") or "") > 90 and 28 or 14 end
  footer:SetText(total .. "   |cff808080planned in 33.9 ms|r")
  assert(not rawget(footer, "text"):find("planned in", 1, true), "narrow: timing cut")
  footer.GetStringHeight = function() return 14 end -- the window was dragged wider
  local win
  for _, fr in ipairs(frames) do if rawget(fr, "name") == "SkillRouteFrame" then win = fr end end
  win.OnSizeChanged(win, 1000, 590)
  assert(rawget(footer, "text"):find("planned in 33.9 ms", 1, true), "wider: timing back: " .. tostring(rawget(footer, "text")))
  footer.GetStringHeight, footer.GetFont = nil, nil
  print("footer: timing dropped when long; list ends above a two-line footer")
end

-- recipes left out for unpriced reagents: "scan the AH" only before any scan; after one,
-- the reagents nobody is selling are named
do
  local savedPlan, savedSrc = Core.Plan, Core.PriceSource
  Core.Plan = function(...)
    local p = savedPlan(...)
    if not p then return p end
    local copy = setmetatable({ unpriced = 2, unpricedItems = { [4306] = true } }, { __index = p }) -- not the cached plan
    return copy
  end
  local wasShown = ns.UI.IsShown()
  if not wasShown then ns.UI.Toggle(197) end
  local function infoText()
    ns.UI.Refresh()
    for _, t in ipairs(texts) do
      local v = rawget(t, "text")
      if type(v) == "string" and v:find("recipes ", 1, true) and (v:find("left out", 1, true) or v:find("skipped:", 1, true)) then return v end
    end
  end
  Core.PriceSource = function() return nil end
  local before = infoText()
  assert(before and before:find("scan the AH", 1, true), "no scan yet: scan the AH: " .. tostring(before))
  Core.PriceSource = function() return "SkillRoute scan" end
  local after = infoText()
  assert(after and after:find("2 recipes left out: no ", 1, true) and after:find("on the AH right now", 1, true)
    and not after:find("scan the AH", 1, true), "scanned: names the reagent: " .. tostring(after))
  Core.Plan, Core.PriceSource = savedPlan, savedSrc
  if not wasShown then ns.UI.Toggle() else ns.UI.Refresh() end
  print("unpriced: " .. after:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- the mailbox: what's in it counts as owned; opening it replaces the estimate
do
  local c = Core.Char()
  local saved = c.mail
  c.mail = nil
  local plan = Core.Plan(197, 300)
  local st
  for _, x in ipairs(plan.steps) do if x.spell and #Core.StepShopping(plan, x) > 0 then st = x; break end end
  assert(st, "a step with something to buy")
  local first = Core.StepShopping(plan, st)[1]
  -- bought on the AH: still in the mail, so the step doesn't ask for it again
  Core.AddToMail(first.item, first.qty)
  for _, x in ipairs(Core.StepShopping(plan, st)) do
    assert(x.item ~= first.item, "bought and in the mail: not to buy again")
  end
  -- the mailbox opened: its real contents replace the estimate (you took some out)
  _G.GetInboxNumItems = function() return 1 end
  _G.GetInboxItem = function(i, a) if a == 1 then return "x", first.item, 0, 2 end end
  Core.ReadMailbox()
  assert(Core.InMail(first.item) == 2, "mailbox read: 2 left in it: " .. Core.InMail(first.item))
  _G.GetInboxNumItems = function() return 0 end
  Core.ReadMailbox()
  assert(Core.InMail(first.item) == 0, "collected: nothing in the mail")
  _G.GetInboxNumItems, _G.GetInboxItem = nil, nil
  -- a material the route crafts (bolts): its row points at what it's made from in the mail
  local boltSpell
  for spell, r in pairs(Data.professions[197].recipes) do
    if r.out == 4305 then boltSpell = spell end -- Bolt of Silk Cloth
  end
  assert(boltSpell, "the Bolt of Silk Cloth recipe")
  local plan = { line = 197, shopping = { craft = { { spell = boltSpell } } } }
  local bolt, raw = 4305, Data.professions[197].recipes[boltSpell].r[1]
  assert(not ns.Mini.MatTag(bolt, 0, 5, plan):find("mail"), "nothing in the mail: no mail tag")
  Core.AddToMail(raw, 78)
  local tag, long = ns.Mini.MatTag(bolt, 0, 5, plan)
  assert(long, "names another item: on its own line")
  assert(not select(2, ns.Mini.MatTag(raw, 0, 5, plan)), "its own mail: stays on the row")
  assert(tag:find("78 ") and tag:find(UI.ItemName(raw), 1, true) and tag:find("in the mail"),
    "bolts short, silk bought: " .. tag)
  assert(ns.Mini.MatTag(bolt, 5, 5, plan) == "", "enough bolts: no tag")
  assert(not ns.Mini.MatTag(bolt, 0, 5):find(UI.ItemName(raw), 1, true), "no plan: own mail only")
  -- what it's made from is in your bags (nothing left to buy): the row says to make it
  Core.Char().mail.items[raw] = nil -- collected
  local per, savedIB = Data.professions[197].recipes[boltSpell].r[2], Core.InBags
  local function plain(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  Core.InBags = function(it) return it == raw and per * 9 or 0 end -- enough for 9 bolts
  tag, long = ns.Mini.MatTag(bolt, 1, 6, plan)
  assert(long and plain(tag) == " make 5 from your " .. UI.ItemName(raw), "bolts short, the cloth in your bags: " .. plain(tag))
  Core.InBags = function(it) return it == raw and per * 2 or 0 end -- only enough for 2
  assert(plain(ns.Mini.MatTag(bolt, 1, 6, plan)) == " make 2 from your " .. UI.ItemName(raw), "only as many as you can make")
  Core.InBags = function(it) return it == raw and per - 1 or 0 end -- not enough for one
  assert(not ns.Mini.MatTag(bolt, 1, 6, plan):find("make", 1, true), "not enough for one bolt: no make tag")
  Core.InBags = savedIB
  print("crafted materials: the mail tag names what they're made from")
  -- the step you're on is saved for the next plan, and a bad saved entry is ignored
  do
    local pl = Core.Plan(197, 300)
    local st1
    for _, x in ipairs(pl.steps) do if x.spell then st1 = x; break end end
    local cur = Core.Char().current[197]
    assert(cur and cur.spell == st1.spell and cur.to == st1.to, "the first craft step is saved as the step in progress")
    local st2
    for _, x in ipairs(pl.steps) do if x.spell and x ~= st1 then st2 = x; break end end
    assert(not st2 or (cur.next and cur.next.spell == st2.spell and cur.next.to == st2.to), "the step shown next is saved with it")
    Core.Char().current[197] = { spell = "junk" }
    assert(Core.Plan(197, 300), "a bad saved step: plans anyway")
    assert(type(Core.Char().current[197].spell) == "number", "and saves a good one")
    print("step in progress: saved for the next plan")
    -- a skill-up on that step keeps the patterns and tools chosen (no new search)
    local savedSkills, savedPlan = Core.Skills, ns.Planner.Plan
    local reused
    ns.Planner.Plan = function(ctx) reused = ctx.fixedUnlocks ~= nil; return savedPlan(ctx) end
    local function at(rank) Core.Skills = function() return { [197] = { rank = rank, max = 300 } } end end
    at(120); Core.InvalidatePatterns()
    local a = Core.Plan(197, 300)
    local s1
    for _, x in ipairs(a.steps) do if x.spell then s1 = x; break end end
    assert(reused == false, "first plan searches unlocks")
    assert(s1.to > 121, "test needs a first step longer than one point")
    at(121); Core.Plan(197, 300)
    assert(reused == true, "skill-up on the step in progress: unlocks reused, not searched again")
    at(s1.to); Core.Plan(197, 300)
    assert(reused == false, "step done: unlocks searched again")
    ns.Planner.Plan, Core.Skills = savedPlan, savedSkills; Core.InvalidatePatterns()
    print("step in progress: a skill-up on it keeps the unlocks")
  end
  c.mail = saved
  Core.Changed()
  print("mail: bought items count as owned until collected")
end

-- TSM: fills in items neither SkillRoute's scan nor Auctionator has priced; never overrides
do
  local asked = {}
  _G.TSM_API = { GetCustomPriceValue = function(src, itemString)
    asked[#asked + 1] = src .. " " .. itemString
    if itemString == "i:880001" and src == "DBMinBuyout" then return 1234 end
    if itemString == "i:880002" and src == "DBMarket" then return 5678 end
    if itemString == "i:2589" then return 1 end
  end }
  local p1, age1, src1 = Core.PriceInfo(880001).ah, Core.PriceInfo(880001).age, Core.PriceInfo(880001).src
  assert(p1 == 1234 and src1 == "TSM" and age1 == nil, "unpriced elsewhere: TSM's latest lowest price")
  assert(asked[1] == "DBMinBuyout i:880001", "asked TSM by item string: " .. tostring(asked[1]))
  assert(Core.AHFresh(880001), "TSM's latest scan counts as current")
  assert(Core.AHPrice(880002) == 5678 and not Core.AHFresh(880002), "TSM's 14-day market value: a price, not 'for sale now'")
  local own = Core.AHPrice(2589)
  assert(own and own ~= 1, "SkillRoute's scan / Auctionator win over TSM: " .. tostring(own))
  assert(Core.PriceSource():find("AH addon", 1, true), "header counts TSM as an AH addon: " .. tostring(Core.PriceSource()))
  _G.TSM_API = nil
  assert(Core.AHPrice(880001) == nil, "without TSM: as before")
  print("TSM: fallback prices only (" .. Core.PriceSource() .. ")")
end

-- "Keep on screen": the next step like the quest list, away from the profession window
do
  local TR = ns.Tracker
  local st = SkillRouteDB.settings
  local c = Core.Char()
  c.lastLine = 197
  st.tracker, st.notify, st.trackerPos, st.trackerFolded = nil, false, nil, nil
  TR.Refresh()
  assert(not TR.IsShown(), "off by default")
  st.tracker = true
  TR.Refresh()
  assert(TR.IsShown(), "on: shown")
  local f, header, fold = TR._parts()
  local seen = {}
  -- (the harness starts text objects hidden; WoW's start visible: no filter on that)
  for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" then seen[#seen + 1] = v end end
  local all = table.concat(seen, "\n")
  assert(all:find("SkillRoute  |cffffffffTailoring", 1, true), "header: the profession and skill")
  assert(all:find("Craft %d+ x ") and all:find("%- |cff%x%x%x%x%x%x%d+/%d+|r "), "the step and its materials as objectives")
  -- the profession window takes over, and lets go
  _G.TradeSkillFrame = { IsShown = function() return true end }
  TR.Refresh()
  assert(not TR.IsShown(), "hidden while the profession window is open")
  _G.TradeSkillFrame = nil
  TR.Refresh()
  assert(TR.IsShown(), "back when it closes")
  -- drag: the spot is saved
  f.GetLeft, f.GetTop = function() return 812 end, function() return 640 end
  header.OnDragStop(header)
  assert(st.trackerPos and st.trackerPos[1] == 812 and st.trackerPos[2] == 640, "position saved")
  -- tooltips sit beside the tracker on the roomier side, not over it
  do
    local savedGT, savedUIP = _G.GameTooltip, _G.UIParent
    local pt
    _G.GameTooltip = setmetatable({ SetPoint = function(_, a, _, b) pt = a .. ">" .. b end }, { __index = savedGT })
    _G.UIParent = setmetatable({ GetWidth = function() return 1920 end }, { __index = savedUIP })
    f.GetCenter = function() return 1700, 500 end
    TR._tipBeside(header)
    assert(pt == "TOPRIGHT>TOPLEFT", "tracker on the right: tooltip to its left: " .. tostring(pt))
    f.GetCenter = function() return 200, 500 end
    TR._tipBeside(header)
    assert(pt == "TOPLEFT>TOPRIGHT", "tracker on the left: tooltip to its right: " .. tostring(pt))
    _G.GameTooltip, _G.UIParent = savedGT, savedUIP
  end
  -- fold to the header line, and back
  fold.OnClick(fold)
  assert(st.trackerFolded == true, "folded")
  fold.OnClick(fold)
  assert(st.trackerFolded == nil, "unfolded")
  -- notices: once, when a step's materials are all in your bags; at a rank cap
  st.notify = nil
  TR._reset(); TR.lastNotice = nil
  local plan = Core.Plan(197, 300)
  local e = ns.Mini.Entries(plan)[1]
  assert(e.kind == "craft", "a craft step first")
  local savedBags, savedSkills = Core.InBags, Core.Skills
  Core.InBags = function() return 0 end
  TR._check(197, plan, e)
  assert(TR.lastNotice == nil, "not ready: no notice")
  Core.InBags = function() return 9999 end
  TR._check(197, plan, e)
  assert(TR.lastNotice and TR.lastNotice:find("is ready to craft", 1, true), "ready: one notice")
  TR.lastNotice = nil
  TR._check(197, plan, e)
  assert(TR.lastNotice == nil, "once, not again")
  Core.Skills = function() return { [197] = { rank = 149, max = 150 } } end
  TR._check(197, plan, nil)
  Core.Skills = function() return { [197] = { rank = 150, max = 150 } } end
  TR._check(197, plan, { kind = "rank", text = "Train Artisan at Daryl Stack" })
  assert(TR.lastNotice and TR.lastNotice:find("Tailoring 150 reached", 1, true) and TR.lastNotice:find("Train Artisan", 1, true),
    "rank cap notice: " .. tostring(TR.lastNotice))
  -- off: no notice
  st.notify = false; TR.lastNotice = nil
  Core.Skills = function() return { [197] = { rank = 151, max = 225 } } end
  TR._check(197, plan, nil)
  Core.Skills = function() return { [197] = { rank = 300, max = 300 } } end
  TR._check(197, plan, nil)
  assert(TR.lastNotice == nil, "notices off: none")
  Core.InBags, Core.Skills = savedBags, savedSkills
  st.tracker, st.notify, st.trackerPos = nil, nil, nil
  TR.Refresh()
  assert(not TR.IsShown(), "turned off: hidden")
  -- bag changes don't re-plan (a plan takes ~30 ms); a skill or price change does
  st.notify = nil
  TR._reset()
  local savedPlan, planned = Core.Plan, 0
  Core.Plan = function(...) planned = planned + 1; return savedPlan(...) end
  TR.Refresh(); TR.Refresh(); TR.Refresh()
  assert(planned == 1, "one plan for three bag changes: " .. planned)
  Core.InvalidatePatterns()
  TR.Refresh()
  assert(planned == 2, "prices or recipes changed: re-planned")
  Core.Plan = savedPlan
  st.notify = nil
  print("tracker: shown away from the profession window, position saved, notices once, no re-plan on loot")
end

-- Merchant's Favor: Favor patterns cost Favor (never gold), within your balance and rep
do
  local F = SkillRouteData.favor
  assert(F and F.patterns[254028] and F.patterns[254028][1] == 60 and F.patterns[254028][2] == 4,
    "Black Handwraps: 60 Favor, Friendly")
  assert(F.patterns[249539][1] == 240 and F.patterns[249539][2] == 5, "Superior Deflection: 240, Honored")
  local silky = SkillRouteData.items[253892]
  assert(silky and silky[3] == nil, "Pattern: Silky Boots has no gold price any more")
  assert(Core.NearestVendor(253892) == nil or Core.NearestVendor(253892).npc, "vendor lookup works")
  local ids = SkillRouteData.vendorNpcs[253892]
  local names = {}
  for _, id in ipairs(ids) do names[#names + 1] = SkillRouteData.npcs[id][1] end
  table.sort(names)
  assert(table.concat(names, ",") == "Jim'bek,Mivin Shadowweave", "sold by Jim'bek / Mivin: " .. table.concat(names, ","))
  -- Cooking too: the Smoothies, at Aza'bek (Horde) and Kalsey Sanden (Alliance)
  assert(F.patterns[249885][1] == 30 and F.patterns[249890][1] == 90 and F.patterns[249890][2] == 5, "Smoothies: 30..90 Favor")
  local chefs = {}
  for _, id in ipairs(SkillRouteData.vendorNpcs[249885]) do chefs[#chefs + 1] = SkillRouteData.npcs[id][1] end
  table.sort(chefs)
  assert(table.concat(chefs, ",") == "Aza'bek,Kalsey Sanden", "Smoothies sold by: " .. table.concat(chefs, ","))

  local savedCI, savedRep = _G.C_CurrencyInfo, _G.C_Reputation
  local balance, reaction = 0, 4 -- Neutral
  _G.C_CurrencyInfo = { GetCurrencyInfo = function(id) if id == 3402 then return { quantity = balance } end end }
  _G.C_Reputation = setmetatable({ GetFactionDataByID = function(f) if f == 2587 then return { reaction = reaction } end end },
    { __index = savedRep })
  local function favorUsed(plan)
    local n, gated = 0, false
    for _, u in pairs(plan.unlocks or {}) do
      if u.via == "favor" then n = n + u.favor; if (u.rank or 0) > 3 then gated = true end end
      assert(u.via ~= "vendor" or not F.patterns[u.item], "a Favor pattern is never bought for gold: " .. tostring(u.name))
    end
    return n, gated
  end
  -- no Favor: none used
  Core.InvalidatePatterns()
  local p0 = Core.Plan(197, 300)
  assert(favorUsed(p0) == 0, "no Favor, no Favor patterns")
  -- plenty of Favor, Neutral: only patterns that need no reputation
  balance = 5000; Core.InvalidatePatterns()
  local p1 = Core.Plan(197, 300)
  local used1, gated1 = favorUsed(p1)
  assert(not gated1, "Neutral: no Friendly/Honored patterns")
  -- a small balance is kept to
  balance = 30; Core.InvalidatePatterns()
  local p2 = Core.Plan(197, 300)
  assert(favorUsed(p2) <= 30, "spends at most the balance: " .. favorUsed(p2))
  -- Honored: gated ones allowed too
  balance, reaction = 5000, 6; Core.InvalidatePatterns()
  local p3 = Core.Plan(197, 300)
  assert(p3.total <= p1.total + 1, "more patterns available: never dearer")
  -- the shopping list shows Favor, not gold, for them
  for _, b in ipairs(p3.shopping.buy) do
    if b.favor then assert(b.price == 0 and b.pattern, "Favor pattern on the list at 0 gold") end
  end
  print(("favor: used %d of 5000 at Neutral, %d of 30, route %s -> %s with Honored"):format(used1, favorUsed(p2),
    UI.Money(p1.total):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), UI.Money(p3.total):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
  -- a vendor visit: the Favor price seen there wins over the data
  local savedCount, savedLink, savedCI2, savedCII = _G.GetMerchantNumItems, _G.GetMerchantItemLink, _G.GetMerchantItemCostInfo, _G.GetMerchantItemCostItem
  local savedMID = _G.GetMerchantItemID
  _G.GetMerchantItemID = function() return 254028 end
  _G.GetMerchantNumItems = function() return 1 end
  _G.GetMerchantItemLink = function() return "|Hitem:254028::|h[Pattern: Black Handwraps]|h" end
  _G.GetMerchantItemCostInfo = function() return 1 end
  _G.GetMerchantItemCostItem = function() return 1, 55, "|Hcurrency:3402|h[Merchant's Favor]|h", "Merchant's Favor" end
  Core.ScanMerchant()
  assert(Core.FavorOf(254028)[1] == 55 and Core.FavorOf(254028)[2] == 4, "seen at the vendor: 55 Favor, still Friendly")
  _G.GetMerchantNumItems, _G.GetMerchantItemLink, _G.GetMerchantItemCostInfo, _G.GetMerchantItemCostItem = savedCount, savedLink, savedCI2, savedCII
  _G.GetMerchantItemID = savedMID
  _G.C_CurrencyInfo, _G.C_Reputation = savedCI, savedRep
  Core.InvalidatePatterns()
end

-- the route window and options open where you left them (saved, kept across reloads)
do
  local f = CreateFrame("Frame")
  local pts = {}
  f.ClearAllPoints = function() pts = {} end
  f.SetPoint = function(_, a, rel, b, x, y) pts[#pts + 1] = { a, b, x, y } end
  SkillRouteDB.settings.testPos = nil
  UI.Draggable(f, "testPos", "CENTER", 220, 0)
  assert(pts[1][1] == "CENTER" and pts[1][3] == 220, "first time: the default spot")
  f.GetLeft, f.GetTop = function() return 300.4 end, function() return 900.6 end
  f.OnDragStop(f)
  assert(SkillRouteDB.settings.testPos[1] == 300 and SkillRouteDB.settings.testPos[2] == 901, "dragged: saved")
  local g = CreateFrame("Frame") -- after a reload: a new frame
  local gp
  g.ClearAllPoints = function() end
  g.SetPoint = function(_, a, rel, b, x, y) gp = { a, b, x, y } end
  UI.Draggable(g, "testPos", "CENTER", 220, 0)
  assert(gp[1] == "TOPLEFT" and gp[2] == "BOTTOMLEFT" and gp[3] == 300 and gp[4] == 901, "reopens where you left it")
  SkillRouteDB.settings.testPos = nil
end

-- Waylaid Crates: the cheapest fill at today's prices, what you have, what it pays
do
  local TT = ns.Tooltip
  local F = SkillRouteData.favor
  assert(F.crates[248699] and F.crates[248699][1] == 20 and F.crates[248699][2] == 35, "Artisan Curiosities: 20 Favor, level 35")
  assert(F.crates[248711] and F.crates[248711][1] == 40, "Artisan Fabrics (crafted): 40 Favor")
  local savedP = { prices[11176], prices[11175], prices[14343], prices[14344], prices[11174] }
  prices[11176], prices[11175], prices[14343], prices[14344] = 1150, 5200, 1900, 7600 -- Dream Dust, GNE, small, large
  prices[11174] = 1800 -- Lesser Nether Essence (3 make a Greater: SkillRoute counts the cheaper)
  local savedBags, savedNeeds, savedLevel = Core.InBags, Core.RouteNeeds, _G.UnitLevel
  Core.InBags = function(it) return it == 11176 and 20 or 0 end -- 20 Dream Dust in the bags
  Core.RouteNeeds = function() return { [11176] = { { "Enchanting", 30 } } } end
  _G.UnitLevel = function() return 34 end
  local a = Core.CrateAdvice(248699)
  assert(a.best.item == 14343 and a.best.cost == 6 * 1900, "cheapest: 6 Small Brilliant Shard")
  assert(math.abs(a.perFavor - 6 * 1900 / 20) < 0.01, "per Favor")
  assert(a.ready and a.ready.item == 11176, "Dream Dust: ready now")
  assert(not a.levelOK, "level 34: too low for 35")
  local text = {}
  for _, l in ipairs(TT.CrateLines(248699)) do text[#text + 1] = l[1] .. " | " .. (l[2] or "") end
  local j = table.concat(text, "\n")
  assert(j:find("6 Small Brilliant Shard |cff40bf40(best)", 1, true), j)
  assert(j:find("(in bags: 20/20)", 1, true) and j:find("Dream Dust: ready now", 1, true), "bags shown")
  assert(j:find("20 Merchant's Favor", 1, true) and j:find("per Favor", 1, true), "pays")
  assert(j:find("A route of yours uses Dream Dust", 1, true), "route warning")
  assert(j:find("Requires level 35 (you're 34)", 1, true), "level warning")
  assert(j:find("Hand in: Dokimi", 1, true), "hand-in NPC (Horde): " .. j)
  assert(TT.CrateLines(2589) == nil, "not a crate: nothing")
  print("crate: " .. text[2]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. ", " .. text[#text - 3]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  local tiers = Core.CheapestFavor()
  assert(#tiers > 0 and tiers[1].per and tiers[1].tier, "cheapest Favor per crate tier")
  for _, t in ipairs(tiers) do assert(t.tier ~= "Artisan", "level 34: Artisan crates (level 35) not counted") end
  Core.InBags, Core.RouteNeeds, _G.UnitLevel = savedBags, savedNeeds, savedLevel
  prices[11176], prices[11175], prices[14343], prices[14344], prices[11174] = savedP[1], savedP[2], savedP[3], savedP[4], savedP[5]
  -- reputation still needed: Neutral 2,000 -> Honored (9,000) = 7,000
  local savedRep = _G.C_Reputation
  _G.C_Reputation = setmetatable({ GetFactionDataByID = function(f) if f == 2587 then return { reaction = 4, currentStanding = 2000 } end end },
    { __index = savedRep })
  assert(Core.RepToGo(5) == 7000 and Core.RepToGo(4) == 1000, "rep to go: " .. tostring(Core.RepToGo(5)))
  _G.C_Reputation = savedRep
end

-- the route header's Favor note: patterns that would save gold, rep to go, and a hover breakdown
do
  local savedPlan, savedRep, savedCI = Core.Plan, _G.C_Reputation, _G.C_CurrencyInfo
  _G.C_Reputation = setmetatable({ GetFactionDataByID = function(f) if f == 2587 then return { reaction = 4, currentStanding = 2000 } end end },
    { __index = savedRep })
  _G.C_CurrencyInfo = { GetCurrencyInfo = function() return { quantity = 60 } end }
  Core.Plan = function(...)
    local p = savedPlan(...)
    if not p then return p end
    return setmetatable({ favorWanted = { ["p:1257439"] = { why = "rep", saves = 5000 },
      ["p:1257450"] = { why = "rep", saves = 2.5e11 } } }, { __index = p }) -- a gap-sized estimate
  end
  local wasShown = ns.UI.IsShown()
  if not wasShown then ns.UI.Toggle(197) else ns.UI.Refresh() end
  local note
  for _, t in ipairs(texts) do local v = rawget(t, "text"); if type(v) == "string" and v:find("Would save gold with Merchant", 1, true) then note = v end end
  assert(note and note:find("Black Handwraps (needs Friendly, 1,000 rep)", 1, true), "note: " .. tostring(note))
  local tip = ns.UI._favorTip()
  local tj = table.concat(tip or {}, "\n")
  -- (an earlier test's vendor visit recorded 55 Favor for it: the price seen at the vendor wins)
  assert(tj:find(("Black Handwraps: %d Favor, needs Friendly (1,000 rep to go), saves"):format(Core.FavorOf(254028)[1]), 1, true)
    and tj:find("You have 60 Favor", 1, true) and not tj:find("2498", 1, true) and not tj:find("saves ~%d%d%d%d%d"),
    "hover: " .. tj)
  Core.Plan, _G.C_Reputation, _G.C_CurrencyInfo = savedPlan, savedRep, savedCI
  if not wasShown then ns.UI.Toggle() else ns.UI.Refresh() end
  assert(not SkillRouteDB.lastError, tostring(SkillRouteDB.lastError))
  print("favor note: " .. note:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- a gathering route (Mining at 2, like a new miner): alternatives, zones, no Craft buttons
do
  local savedSkills = Core.Skills
  Core.Skills = function() return { [186] = { rank = 2, max = 75 }, [197] = { rank = 110, max = 150 } } end
  local realHasTool = Core.HasTool
  Core.HasTool = function() return true end -- a miner with a pick (no pick: tested below)
  local plan = Core.Plan(186, 300)
  local st = plan.steps[1]
  assert(st.gather and st.name == "Copper Vein", "first: Copper Vein")
  local hasPoor = false
  for _, a in ipairs(st.alt or {}) do if a == "Poor Copper Vein" then hasPoor = true end end
  assert(hasPoor, "Poor Copper Vein named as the alternative: " .. table.concat(st.alt or {}, ","))
  local zones = UI.GatherZones(st)
  assert(#zones == 3 and zones[1]:find("%(%d+%)"), "three best zones with spot counts: " .. table.concat(zones, ", "))
  local e = ns.Mini.Entries(plan)[1]
  assert(e.kind == "gather" and e.st == st, "the mini panel gets the step")
  print("gathering: " .. st.name .. " (or " .. st.alt[1] .. "), " .. table.concat(zones, ", "))
  -- smelting: ore in your bags is smelted first; then mining with the ore smelted as you go
  local savedBags = Core.InBags
  Core.InBags = function(it) return it == 2770 and 12 or 0 end -- 12 Copper Ore
  local sp = Core.Plan(186, 300)
  local s1, s2 = sp.steps[1], sp.steps[2]
  assert(s1.smeltStep and s1.crafts == 12 and s1.ore == "Copper Ore" and s1.from == 2 and s1.to == 14,
    "smelt the 12 Copper Ore first: " .. tostring(s1.crafts) .. " " .. tostring(s1.to))
  assert(s2.gather and s2.name == "Copper Vein" and s2.smelt and s2.smelt.ore == "Copper Ore" and s2.buy and s2.buy.n > 0,
    "then Copper Vein, smelting as you go, or buy the ore")
  assert(sp.gathers < plan.gathers, ("the bagged ore saves veins: %d vs %d"):format(sp.gathers, plan.gathers))
  for _, x in ipairs(sp.steps) do
    if x.smelt then assert(x.from < 140 or (x.from >= 155 and x.to <= 185), "smelting only where it gives skill: " .. x.from) end
  end
  local e1 = ns.Mini.Entries(sp)[1]
  assert(e1.kind == "craft" and e1.text:find("^Smelt 12 x Copper Ore"), "mini panel: " .. tostring(e1.text))
  assert(#Core.StepShopping(sp, s1) == 0, "nothing to buy for smelting your own ore")
  -- no forge here: the vein step first, the smelt a reminder under it; at a forge, smelt first
  local all = ns.Mini.Entries(sp)
  local shown, remind = ns.Mini.DeferSmelt(all, false)
  assert(remind == all[1] and shown[1].kind == "gather" and #shown == #all - 1, "away from a forge: mine first")
  assert(ns.Mini.DeferSmelt(all, true) == all, "at a forge: smelt first")
  local rt = ns.Mini.SmeltReminder(sp, remind.st)
  assert(rt:find("Smelt 12 x Copper Ore at a forge", 1, true), "reminder: " .. rt)
  local cr = SkillRouteData.professions[186].recipes[s1.spell]
  assert(ns.Mini.SmeltReminder({ skill = cr.y - 2 }, remind.st):find("sure skill%-up each only until " .. cr.y), "smelt soon")
  -- which tools a recipe is missing: the modern list, the older pairs, the classic row
  local savedT = _G.C_TradeSkillUI
  _G.C_TradeSkillUI = { GetRecipeRequirements = function() return { { name = "Forge", met = false } } end }
  assert(Core.MissingTools(s1.spell)[1] == "Forge", "requirements API")
  _G.C_TradeSkillUI = { GetRecipeTools = function() return "Forge", true end }
  assert(#Core.MissingTools(s1.spell) == 0, "older tools API: at a forge")
  _G.C_TradeSkillUI = {}
  _G.GetNumTradeSkills, _G.GetTradeSkillInfo = function() return 2 end, function(i) return i == 2 and "Smelt Copper" or "Smelting" end
  _G.GetTradeSkillRecipeLink = function(i) return i == 2 and ("|Henchant:%d|h[Smelt Copper]|h"):format(s1.spell) or nil end
  _G.GetTradeSkillTools = function(i) assert(i == 2); return "Forge", false end
  assert(Core.MissingTools(s1.spell)[1] == "Forge", "classic row API")
  _G.GetNumTradeSkills, _G.GetTradeSkillInfo, _G.GetTradeSkillRecipeLink, _G.GetTradeSkillTools = nil, nil, nil, nil
  _G.C_TradeSkillUI = nil
  assert(Core.MissingTools(s1.spell) == nil, "no API: can't tell")
  _G.C_TradeSkillUI = savedT
  -- Bronze: only when another route of yours uses Bronze Bars
  for _, st in ipairs(sp.steps) do assert(not st.bronze and not st.bronzeStep, "no Bronze: no route wants it") end
  local savedNeeds = Core.RouteNeeds
  Core.RouteNeeds = function() return { [2841] = { { "Blacksmithing", 40 } } } end
  local bp = Core.Plan(186, 300)
  local bzN, bzStep = 0, nil
  for _, st in ipairs(bp.steps) do if st.bronze then bzN = bzN + st.bronze.n; bzStep = bzStep or st end end
  assert(bzN >= 20 and bzN <= 21 and bzStep.name == "Tin Vein" and bzStep.bronze.who[1] == "Blacksmithing",
    "40 bars for Blacksmithing: ~20 Bronze smelts on the Tin Veins, got " .. bzN)
  assert(bp.gathers < sp.gathers, "fewer veins with Bronze")
  UI.Toggle(186); UI.Toggle(186) -- the route draws with Bronze rows
  Core.RouteNeeds = savedNeeds
  Core.InBags = savedBags
  print(("bronze: %d -> %d veins, ~%d Bronze smelts on %s %d-%d"):format(sp.gathers, bp.gathers, bzN, bzStep.name, bzStep.from, bzStep.to))
  print(("smelting: %d -> %d veins; %s, then ~%d %s smelting ~%d ore (or buy ~%d)"):format(plan.gathers, sp.gathers, e1.text,
    math.ceil(s2.crafts), s2.name, s2.smelt.n, s2.buy.n))
  -- no Mining Pick: buying one is the first step (the full route, the mini panel and the
  -- shopping list); with one, nothing
  local savedHas = Core.HasTool
  Core.HasTool = function() return false end
  local tp = Core.Plan(186, 300)
  local te = ns.Mini.Entries(tp)[1]
  assert(te.kind == "tool" and te.text == "Buy 1 x Mining Pick (tool)" and tp.tool.item == 2901, "a pick first: " .. tostring(te.text))
  assert(tp.shopping.buy[1].tool and tp.shopping.buy[1].item == 2901, "the pick is on the shopping list")
  -- Fishing and Skinning the same way: a pole, a knife
  local skills2 = Core.Skills
  Core.Skills = function() return { [356] = { rank = 1, max = 75 }, [393] = { rank = 1, max = 75 } } end
  local fe = ns.Mini.Entries(Core.Plan(356, 300))[1]
  assert(fe.kind == "tool" and fe.text == "Buy 1 x Fishing Pole (tool)" and fe.loc, "a pole first, with a vendor: " .. tostring(fe.text))
  local ke = ns.Mini.Entries(Core.Plan(393, 300))[1]
  assert(ke.kind == "tool" and ke.text == "Buy 1 x Skinning Knife (tool)", "a knife first: " .. tostring(ke.text))
  Core.Skills = skills2
  Core.HasTool = function() return true end
  for _, x in ipairs(ns.Mini.Entries(Core.Plan(186, 300))) do assert(x.kind ~= "tool", "you have a pick: no tool step") end
  Core.HasTool = savedHas
  -- stations: most Blacksmithing recipes at an anvil, some at a forge; Engineering at an anvil too
  local st164 = {}
  for _, r in pairs(SkillRouteData.professions[164].recipes) do
    local w = UI.Station(r); if w then st164[w] = (st164[w] or 0) + 1 end
  end
  assert((st164["an Anvil"] or 0) > 200 and (st164["a Master Forge"] or 0) > 0, "Blacksmithing stations")
  local GT = SkillRouteData.gatherTools
  assert(SkillRouteData.tools[GT[393]][1] == "Skinning Knife" and SkillRouteData.tools[GT[356]][1] == "Fishing Pole"
    and SkillRouteData.tools[GT[356]][3] and not GT[182], "Skinning: a knife, Fishing: a pole (equipped), Herbalism: nothing")
  Core.HasTool = realHasTool
  Core.Skills = savedSkills
end

-- /sr check runs and reports; errors are caught, not thrown
do
  local out = {}
  local realPrint = print
  _G.print = function(s) out[#out + 1] = tostring(s) end
  SlashCmdList.SKILLROUTE("check")
  _G.print = realPrint
  assert(#out > 20, "check printed a report")
  local joined = table.concat(out, "\n")
  assert(joined:find("AH price addon", 1, true) and not joined:find("Auctionator", 1, true) and joined:find("plan Tailoring", 1, true), "report covers APIs and a live plan")
  -- a failing refresh shows a message instead of erroring
  local savedPlan = Core.Plan
  Core.Plan = function() error("boom") end
  local realPrint2 = print
  _G.print = function() end
  UI.Toggle(197)
  _G.print = realPrint2
  Core.Plan = savedPlan
  assert(SkillRouteDB.lastError and SkillRouteDB.lastError:find("boom"), "error recorded")
  UI.Toggle()
  SkillRouteDB.lastError = nil
  realPrint(("check: %d lines, e.g. %s"):format(#out, out[2]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
end
-- map pins: spots of the current steps' nodes, your finds, world map and minimap
do
  local P = ns.MapPins
  assert(#P.Spots("Copper Vein", 1411) / 2 == 174, "Durotar's Copper Vein spots: " .. #P.Spots("Copper Vein", 1411) / 2)
  assert(#P.Spots("Copper Vein", 1438) > 0 and P.Canonical("Large Chunk of Amber") == "Copper Vein", "Amber is Copper Vein (Teldrassil)")
  local savedSkills = Core.Skills
  -- Mining on the Tin step, and Herbalism: both routes' nodes
  -- right after login the game may report Mining before Herbalism: that first answer can't stick
  Core.Skills = function() return { [186] = { rank = 75, max = 150 } } end
  P.Invalidate()
  local early = P.Wanted()
  assert(not early["Peacebloom"] and not early["Silverleaf"], "Mining only: no herbs yet")
  Core.Skills = function() return { [186] = { rank = 75, max = 150 }, [182] = { rank = 1, max = 75 } } end
  local w = P.Wanted() -- no event, no Invalidate: the ranks changed
  assert(w["Peacebloom"] or w["Silverleaf"], "Herbalism reported later: its nodes appear")
  assert(w["Tin Vein"] == "step" and w["Silver Vein"] == "rare" and w["Incendicite Mineral Vein"] == "rare", "Tin step (75) + its rare veins, as on its tooltip")
  assert(w["Peacebloom"] == "step" or w["Silverleaf"] == "step", "and Herbalism's step")
  -- finds: a gather near a known spot isn't saved; elsewhere it is, once
  local savedC, savedV = _G.C_Map, _G.CreateVector2D
  _G.CreateVector2D = function(x, y) return { x = x, y = y } end
  _G.C_Map = setmetatable({ GetWorldPosFromMapPos = function(_, v) -- a 5000 x 3000 yard zone
    return 1, { GetXY = function() return v.y * 3000, v.x * 5000 end } end }, { __index = savedC })
  SkillRouteDB.finds, SkillRouteDB.findCount, SkillRouteDB.findKind = nil, nil, nil
  local sp = P.Spots("Tin Vein", 1413)
  local x0, y0 = sp[1], sp[2]
  assert(not P.Record("Tin Vein", 1413, x0 + 6 / 5000, y0), "6 yd from a known spot: the same spot")
  assert(P.Record("Tin Vein", 1413, 0.995, 0.995, "ore") and P.FindCount() == 1, "nowhere near one: saved")
  assert(not P.Record("Tin Vein", 1413, 0.995 + 3 / 5000, 0.995), "3 yd from your find: the same spot")
  assert(P.Record("Large Chunk of Amber", 1411, 0.001, 0.001, "ore") and #P.Finds("Copper Vein", 1411) == 2, "saved as Copper Vein")
  -- spots of one kind within 15 yards are one spot (the step's node in front, the others named)
  do
    local realSpots, realWanted, realKind = P.Spots, P.Wanted, P.Kind
    P.Spots = function(name, map)
      if map ~= 9999 then return {} end
      return ({ Rare = { 0.5, 0.5 }, Step = { 0.5 + 10 / 5000, 0.5, 0.5 + 30 / 5000, 0.5 }, Herb = { 0.5, 0.5 } })[name] or {}
    end
    P.Wanted = function() return { Step = "step", Rare = "rare", Herb = "step" } end
    P.Kind = function(n) return n == "Herb" and "herb" or "ore" end
    P.Invalidate()
    local pins = P.PinsFor(9999)
    local byName = {}
    for _, q in ipairs(pins) do byName[#byName + 1] = q[3] .. (q.also and ("+" .. table.concat(q.also, ",")) or "") end
    table.sort(byName)
    assert(#pins == 3 and table.concat(byName, " ") == "Herb Step Step+Rare",
      "10 yd: one spot (Step, also Rare); 30 yd: its own; a herb beside an ore stays: " .. table.concat(byName, " "))
    P.Spots, P.Wanted, P.Kind = realSpots, realWanted, realKind
    P.Invalidate()
  end
  -- the gather events: the cast's target is the node
  local realZone, realGSI = P.PlayerZone, _G.GetSpellInfo
  _G.GetSpellInfo = function(id) return ({ [2575] = "Mining", [2366] = "Herb Gathering" })[id] end
  P.PlayerZone = function() return 1413, 0.5, 0.001 end
  P.OnEvent("UNIT_SPELLCAST_SENT", "player", "Tin Vein", "cast-1", 2575)
  P.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 2575)
  assert(P.FindCount() == 3, "a mined vein with no spot nearby is saved: " .. P.FindCount())
  P.OnEvent("UNIT_SPELLCAST_SENT", "player", "Tin Vein", "cast-2", 2575)
  P.OnEvent("UNIT_SPELLCAST_FAILED", "player", "cast-2", 2575)
  P.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", 133) -- another spell
  assert(P.FindCount() == 3, "a failed cast or another spell saves nothing")
  -- minimap placement: north is up; turned to face west, west is up; out of range: nothing
  local x, y = P.MinimapOffset(0, -100, 233, 70)
  assert(math.abs(x) < 1e-9 and math.abs(y - 100 / 233 * 70) < 1e-9, "north of you: straight up")
  x, y = P.MinimapOffset(-100, 0, 233, 70, math.pi / 2)
  assert(math.abs(x) < 1e-9 and y > 0, "facing west, a spot to the west is up")
  assert(P.MinimapOffset(300, 0, 233, 70) == nil, "beyond the minimap's range")
  -- drawing: the world map's zone, and the minimap around you
  local canvas = stubObj()
  canvas.GetSize = function() return 1000, 667 end
  _G.WorldMapFrame = setmetatable({ ScrollContainer = { Child = canvas, GetCanvasScale = function() return 1 end },
    GetMapID = function() return 1413 end, IsShown = function() return true end }, { __index = stubObj() })
  local nWorld = P.RefreshWorld()
  assert(nWorld == #P.PinsFor(1413) and nWorld > 147, "the Barrens: every Tin Vein spot and the rest: " .. nWorld)
  -- Veins/Deposits and Herbs each on or off (both maps)
  local function kinds()
    local o, h = 0, 0
    for _, q in ipairs(P.PinsFor(1413)) do if P.Kind(q[3]) == "herb" then h = h + 1 else o = o + 1 end end
    return o, h
  end
  local o0, h0 = kinds()
  assert(o0 > 0 and h0 > 0, "both by default")
  SkillRouteDB.settings.mapHerbs = false; P.Invalidate()
  local o1, h1 = kinds()
  assert(o1 == o0 and h1 == 0, "Herbs off: ores only")
  SkillRouteDB.settings.mapHerbs, SkillRouteDB.settings.mapOres = nil, false; P.Invalidate()
  local o2, h2 = kinds()
  assert(o2 == 0 and h2 == h0, "Veins/Deposits off: herbs only")
  SkillRouteDB.settings.mapOres = nil; P.Invalidate()
  -- a gathering map addon loaded: it shows the nodes, ours hide (both maps)
  local savedAddOns = _G.C_AddOns
  _G.C_AddOns = { IsAddOnLoaded = function(a) return a == "GatherMate2" end }
  assert(P.OtherMapAddon() and not P.MapOn() and not P.MiniOn(), "the other addon takes over")
  _G.C_AddOns = savedAddOns
  assert(not P.OtherMapAddon() and P.MapOn(), "without it: ours")
  SkillRouteDB.settings.mapPins = false
  assert(P.RefreshWorld() == 0, "map spots off")
  SkillRouteDB.settings.mapPins = nil
  -- the map's own pins (as the game's quest icons): placed by the map at each spot's map coordinates
  do
    local acquired, removed, provider = {}, 0, nil
    _G.MapCanvasPinMixin = { SetPosition = function(self, x, y) self.x, self.y = x, y end }
    _G.MapCanvasDataProviderMixin = { GetMap = function(self) return self.map end }
    _G.CreateFromMixins = function(...) local t = {}; for _, m in ipairs({ ... }) do for k, v in pairs(m) do t[k] = v end end; return t end
    _G.WorldMapFrame.AddDataProvider = function(self, pr) provider = pr; pr.map = self end
    _G.WorldMapFrame.RemoveAllPinsByTemplate = function() removed = removed + 1; acquired = {} end
    _G.WorldMapFrame.AcquirePin = function(_, tmpl, ...)
      assert(tmpl == "SkillRouteMapPinTemplate", "our template")
      local pin = setmetatable({}, { __index = function(_, k) return _G.SkillRouteMapPinMixin[k] or stubObj()[k] end })
      for _, e in ipairs({ "rim", "dot" }) do
        pin[e] = setmetatable({}, { __index = stubObj() })
        rawset(pin[e], "SetVertexColor", function(t, r, g, b) t.rgb = { r, g, b } end)
        rawset(pin[e], "SetTexture", function(t, f) t.file = f end)
      end
      pin:OnLoad(); pin:OnAcquired(...)
      acquired[#acquired + 1] = pin
    end
    -- the map sets a pin's OnEnter/OnLeave itself and asserts the template didn't (Blizzard_MapCanvas)
    local xml = io.open("SkillRoute/MapPins.xml"):read("*a")
    assert(not xml:find("<OnEnter") and not xml:find("<OnLeave"), "the pin template leaves OnEnter/OnLeave to the map")
    assert(P.UseProvider() and provider, "registered with the world map")
    local n = P.RefreshWorld()
    local want = P.PinsFor(1413)
    assert(n == #want and #acquired == #want, "every spot, as the map's own pins: " .. #acquired .. "/" .. #want)
    assert(acquired[1].x == want[1][1] and acquired[1].y == want[1][2], "placed at the spot's own map coordinates")
    local herb, ore
    for _, a in ipairs(acquired) do
      if P.Kind(a.pin[3]) == "herb" then herb = a.dot.rgb else ore = a.dot.rgb end
    end
    assert(herb and ore and herb[2] > herb[1] and ore[1] > ore[2], "dots: green for herbs, copper for ores")
    assert(acquired[1].dot.file and acquired[1].dot.file == acquired[1].rim.file, "every dot drawn the same way: one round texture")
    -- the world map tooltip: just what's there
    local tipLines = {}
    local savedTT = _G.GameTooltip
    _G.GameTooltip = setmetatable({ SetText = function(_, t) tipLines[#tipLines + 1] = t end,
      AddLine = function(_, t) tipLines[#tipLines + 1] = t end }, { __index = savedTT })
    local withAlso
    for _, a in ipairs(acquired) do local al = rawget(a, "also"); if al and #al > 0 then withAlso = a; break end end
    withAlso = withAlso or acquired[1]
    withAlso:OnMouseEnter()
    _G.GameTooltip = savedTT
    assert(#tipLines == 1 and tipLines[1]:find(withAlso.pin[3], 1, true), "one line, the node(s): " .. tostring(tipLines[1]))
    P.RefreshWorld()
    assert(removed == 2 and #acquired == #want, "a redraw replaces them, no duplicates")
    _G.MapCanvasPinMixin, _G.MapCanvasDataProviderMixin, _G.CreateFromMixins = nil, nil, nil
  end
  local mm = rawget(_G.Minimap, "IsShown")
  rawset(_G.Minimap, "IsShown", function() return true end)
  P.PlayerZone = function() return 1413, sp[1], sp[2] end -- standing on a Tin Vein spot
  assert(P.RefreshMinimap() >= 1, "the spot you stand on shows on the minimap")
  local ring
  for _, f in ipairs(frames) do if rawget(f, "edges") and rawget(f, "pin") and f.shown then ring = f end end
  assert(ring and #ring.edges >= 4 and not rawget(ring, "tex"), "on the minimap: a hollow ring (a square without lines), so the game's blip shows through")
  -- two spots of the same kind a few yards apart: one square, both named in its tooltip
  local twoPins = { { sp[1], sp[2], "Tin Vein", "step" }, { sp[1] + 3 / 5000, sp[2], "Silver Vein", "rare" },
                    { sp[1] + 2 / 5000, sp[2] + 1 / 3000, "Tin Vein", "step" } }
  local realPins = P.MiniPinsFor
  P.MiniPinsFor = function() return twoPins end
  assert(P.RefreshMinimap() == 1, "close spots merge into one square")
  local merged
  for _, f in ipairs(frames) do if rawget(f, "edges") and f.shown and rawget(f, "also") then merged = f end end
  assert(merged and #merged.also == 1 and merged.also[1] == "Silver Vein", "its tooltip names the other node once")
  local mmLines, savedTT2 = {}, _G.GameTooltip
  _G.GameTooltip = setmetatable({ SetText = function(_, t) mmLines[#mmLines + 1] = t end,
    AddLine = function(_, t) mmLines[#mmLines + 1] = t end }, { __index = savedTT2 })
  rawget(merged, "OnEnter")(merged)
  _G.GameTooltip = savedTT2
  assert(#mmLines == 1 and mmLines[1] == "Tin Vein, Silver Vein", "minimap tooltip: just the nodes: " .. tostring(mmLines[1]))
  P.MiniPinsFor = realPins
  local t0 = os.clock()
  for k = 1, 200 do P.PlayerZone = function() return 1413, sp[1] + k / 1e6, sp[2] end; P.RefreshMinimap() end
  local moving = (os.clock() - t0) / 200 * 1000
  local shownMoving = P.RefreshMinimap()
  t0 = os.clock()
  for _ = 1, 200 do assert(P.RefreshMinimap() == shownMoving, "standing still: same marks") end
  print(("minimap pins: %.3f ms per update while moving, %.4f ms standing still (%d spots in the zone, 5 updates a second)"):format(
    moving, (os.clock() - t0) / 200 * 1000, #P.PinsFor(1413)))
  -- standing still, but the transparency changes: redrawn
  local savedAlpha = P.Alpha
  P.Alpha = function() return 0.9 end
  local redrawn = false
  local savedNew = P.MinimapOffset
  P.MinimapOffset = function(...) redrawn = true; return savedNew(...) end
  P.RefreshMinimap()
  P.Alpha, P.MinimapOffset = savedAlpha, savedNew
  assert(redrawn, "a setting change redraws even standing still")
  t0 = os.clock()
  for _ = 1, 20 do P.Invalidate(); P.PinsFor(1413) end
  print(("zone spots, merged: %.2f ms to build (only when your skill or route changes)"):format((os.clock() - t0) / 20 * 1000))
  rawset(_G.Minimap, "IsShown", mm)
  _G.WorldMapFrame = nil
  P.PlayerZone, _G.GetSpellInfo, _G.C_Map, _G.CreateVector2D = realZone, realGSI, savedC, savedV
  Core.Skills = savedSkills
  P.Invalidate()
  SkillRouteDB.finds, SkillRouteDB.findCount, SkillRouteDB.findKind = nil, nil, nil
  print(("map pins: Tin step + Herbalism = %d nodes, %d spots in the Barrens"):format((function()
    local n = 0; for _ in pairs(w) do n = n + 1 end; return n end)(), nWorld))
end

-- minimap marks: every node of your gathering professions; a square if it can raise your skill,
-- a red X if not (too low, or outgrown); Farming mode: outgrown ones get squares too
do
  local P = ns.MapPins
  local savedSkills = Core.Skills
  local function kinds(list)
    local k = {}
    for _, q in ipairs(list) do
      local key = q[3] .. "=" .. tostring(q[6] ~= false)
      k[key] = true -- (the node each mark stands for; merged names are only listed in its tooltip)
    end
    return k
  end
  -- Mining only, Herbs ticked: no herb marks at all
  SkillRouteDB.settings.mapHerbs, SkillRouteDB.settings.farming = true, nil
  Core.Skills = function() return { [186] = { rank = 75, max = 150 } } end
  P.Invalidate()
  local list = P.MiniPinsFor(1413)
  for _, q in ipairs(list) do assert(P.Kind(q[3]) ~= "herb", "no Herbalism: no herb marks, whatever Options says: " .. q[3]) end
  local k = kinds(list)
  assert(k["Copper Vein=true"] and k["Tin Vein=true"], "Mining 75: Copper and Tin can raise your skill")
  local kd = kinds(P.MiniPinsFor(1443)) -- Desolace: Iron and Mithril
  assert(kd["Iron Deposit=false"], "Mining 75: Iron (125) too low, an X")
  -- Mining 150: Copper is outgrown (X); Farming mode: a square again; Mithril (175) stays an X
  Core.Skills = function() return { [186] = { rank = 150, max = 225 } } end
  P.Invalidate()
  k = kinds(P.MiniPinsFor(1413))
  kd = kinds(P.MiniPinsFor(1443))
  assert(k["Copper Vein=false"] and kd["Iron Deposit=true"], "Mining 150: Copper outgrown (X), Iron a square")
  SkillRouteDB.settings.farming = true; P.Invalidate()
  k = kinds(P.MiniPinsFor(1413))
  assert(k["Copper Vein=true"] and not k["Copper Vein=false"], "Farming mode: Copper you can gather gets its square")
  local mith = false
  for _, q in ipairs(P.MiniPinsFor(1443)) do if q[3] == "Mithril Deposit" then mith = q[6] end end
  assert(mith == false, "Farming mode: Mithril (175) at 150 keeps its X")
  SkillRouteDB.settings.farming = nil
  -- Herbalism only: no ore marks
  Core.Skills = function() return { [182] = { rank = 50, max = 75 } } end
  P.Invalidate()
  for _, q in ipairs(P.MiniPinsFor(1413)) do assert(P.Kind(q[3]) == "herb", "no Mining: no ore marks: " .. q[3]) end
  -- drawn: a light blue square for an ore you can use, a red X (no square) for one you can't
  local savedMM = rawget(_G.Minimap, "IsShown")
  rawset(_G.Minimap, "IsShown", function() return true end)
  Core.Skills = function() return { [186] = { rank = 75, max = 150 } } end
  P.Invalidate()
  local realZone, realList = P.PlayerZone, P.MiniPinsFor
  P.PlayerZone = function() return 1413, 0.5, 0.5 end
  P.MiniPinsFor = function() return { { 0.5, 0.5, "Tin Vein", "node", nil, true }, { 0.52, 0.5, "Iron Deposit", "node", nil, false } } end
  for _, f in ipairs(frames) do
    for _, t in ipairs(rawget(f, "edges") or {}) do
      if not rawget(t, "SetColorTexture") then rawset(t, "SetColorTexture", function(tt, r, g, b) tt.rgb = { r, g, b } end) end
    end
  end
  assert(P.RefreshMinimap() == 2, "two marks")
  local sq, x
  for _, f in ipairs(frames) do
    if rawget(f, "pin") and f.shown and rawget(f, "edges") then
      if f.pin[3] == "Tin Vein" then sq = f elseif f.pin[3] == "Iron Deposit" then x = f end
    end
  end
  assert(sq and not sq.useless and x and x.useless and x.cross and #x.cross >= 1, "a square and an X")
  for _, t in ipairs(x.edges) do assert(not t.shown, "the X has no square around it") end
  P.PlayerZone, P.MiniPinsFor = realZone, realList
  rawset(_G.Minimap, "IsShown", savedMM)
  Core.Skills = savedSkills
  SkillRouteDB.settings.mapHerbs = nil
  P.Invalidate()
end

-- gathering loops: the step's loop, from the spot nearest you, round and round; its own arrow
do
  local Lp, P = ns.Loop, ns.MapPins
  local savedSkills, savedC, savedV, savedFacing = Core.Skills, _G.C_Map, _G.CreateVector2D, _G.GetPlayerFacing
  Core.Skills = function() return { [186] = { rank = 2, max = 75 }, [182] = { rank = 1, max = 75 } } end
  local st
  for _, x in ipairs(Core.Plan(186, 300).steps) do if x.gather then st = x; break end end
  assert(Lp.KeyFor(st) == "Copper Vein|Poor Copper Vein" and Lp.HasLoopsFor(st), "Copper's loop key: " .. tostring(Lp.KeyFor(st)))
  local loop = ns.NodeLoops["Copper Vein|Poor Copper Vein"][1411]
  local n = #loop[1] / 6
  assert(n >= 20 and loop[2] > 3, ("Durotar: %d stops, %.1f spots a minute"):format(n, loop[2]))
  -- a fake world: Durotar 5287 x 3525 yards, one continent; you stand where the map says
  local px, py, pmap = 0, 0, 1411
  _G.CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
  _G.C_Map = setmetatable({
    GetBestMapForUnit = function() return pmap end,
    GetPlayerMapPosition = function() return _G.CreateVector2D(px, py) end,
    GetMapInfo = function(m) return { mapType = 3, name = m == 1411 and "Durotar" or "Zone " .. m, parentMapID = 1414 } end,
    GetWorldPosFromMapPos = function(m, v)
      local ox = m == 1411 and 0 or 20000 -- other zones somewhere else on the continent
      return 1, _G.CreateVector2D(ox + v.x * 5287, v.y * 3525)
    end }, { __index = savedC })
  _G.GetPlayerFacing = function() return 0 end
  local function spot(i) local k = (i - 1) * 6; return tonumber(loop[1]:sub(k + 1, k + 3)) / 1000, tonumber(loop[1]:sub(k + 4, k + 6)) / 1000 end
  -- start: at the spot nearest you (spot 7 here, 3 yards off it: you're at it, so the next)
  px, py = spot(7); px = px + 3 / 5287
  assert(Lp.Start(186) and Lp.NextStop() == 8 and Lp.State().map == 1411, "starts from the nearest spot: " .. tostring(Lp.NextStop()))
  assert(Lp.ButtonText(186) == "Stop loop" and Lp.ButtonText(182) == "Follow loop", "the button says Stop loop")
  -- at spot 7: on to 8; at the last spot: back to 1; gathered two ahead: carry on after it
  px, py = spot(8); Lp.Update(); assert(Lp.NextStop() == 9, "reached a spot: the next one")
  Lp.GoToStop(n); px, py = spot(n); Lp.Update(); assert(Lp.NextStop() == 1, "round again after the last")
  Lp.GoToStop(3); px, py = spot(5); Lp.Update(); assert(Lp.NextStop() == 6, "gathered ahead: carries on from there")
  -- the walking path's corners: the arrow points at each on the way, and counts only spots
  do
    local st, corner = Lp.State(), nil
    for i, q in ipairs(st.pts) do if not q.stop then corner = i; break end end
    assert(corner and st.nstops == n and #st.pts > n, "Durotar's loop has path corners: " .. (#st.pts - n))
    st.idx = corner
    local nextSpot = Lp.NextStop()
    px, py = st.pts[corner][1], st.pts[corner][2]; Lp.Update()
    assert(st.idx == corner % #st.pts + 1 and Lp.NextStop() == nextSpot, "a corner reached: on along the path, same spot ahead")
    Lp.GoToStop(1)
  end
  -- walls: no shipped Durotar loop crosses the ridge north of the Valley of Trials (42-45, 51.6)
  for key, zones in pairs(ns.NodeLoops) do
    local z = zones[1411]
    if z then
      local pts = {}
      for i = 1, #z[1], 6 do pts[#pts + 1] = { tonumber(z[1]:sub(i, i + 2)) / 10, tonumber(z[1]:sub(i + 3, i + 5)) / 10 } end
      for i = 1, #pts do
        local a, b = pts[i], pts[i % #pts + 1]
        if (a[2] - 51.6) * (b[2] - 51.6) < 0 then
          local x = a[1] + (b[1] - a[1]) * (51.6 - a[2]) / (b[2] - a[2])
          assert(x < 42.0 or x > 45.0, ("%s: leg %d crosses the ridge at %.1f"):format(key, i, x))
        end
      end
    end
  end
  -- Shift-right-click skips this spot; plain right-click stops the loop
  do
    local la = Lp._frame()
    px, py = 0.01, 0.01 -- standing nowhere near the loop
    local before = Lp.NextStop()
    local realShift = _G.IsShiftKeyDown
    _G.IsShiftKeyDown = function() return true end
    la.OnClick(la, "RightButton")
    assert(Lp.Active(186) and Lp.NextStop() == before % Lp.State().nstops + 1, "skipped to the next spot")
    _G.IsShiftKeyDown = realShift
  end
  -- two arrows: an NPC waypoint doesn't touch the loop, and clearing it leaves the loop
  assert(ns.Arrow.Set(1411, 0.52, 0.43, "Krunn") and ns.Arrow.Target() and Lp.Active(186), "both arrows at once")
  ns.Arrow.Clear()
  assert(not ns.Arrow.Target() and Lp.Active(186) and Lp._frame().shown, "clearing the NPC arrow keeps the loop")
  ns.Arrow.Set(1411, 0.52, 0.43, "Krunn")
  -- each arrow keeps its own place
  local la = Lp._frame()
  rawset(la, "GetCenter", function() return 300, 400 end)
  rawset(la, "StopMovingOrSizing", function() end)
  la.OnDragStop(la)
  assert(SkillRouteDB.settings.loopArrowPos[1] == 300 and SkillRouteDB.settings.arrowPos ~= SkillRouteDB.settings.loopArrowPos, "the loop arrow's own saved place")
  -- one profession at a time: Herbalism's loop replaces Mining's; the arrow turns green
  local arrowTex = Lp._frame().arrow
  rawset(arrowTex, "SetVertexColor", function(t, r, g, b) t.rgb = { r, g, b } end)
  Lp.Start(186); assert(arrowTex.rgb[3] > arrowTex.rgb[1], "Mining loop: a light blue arrow")
  assert(Lp.Start(182) and Lp.Active(182) and not Lp.Active(186), "one loop at a time")
  assert(arrowTex.rgb[2] > arrowTex.rgb[3], "Herbalism loop: a green arrow")
  -- Stop loop: the loop and its arrow go, the NPC arrow stays
  assert(Lp.Toggle(182) and not Lp.Active() and not la.shown and ns.Arrow.Target(), "Stop loop clears only the loop")
  ns.Arrow.Clear()
  -- on the world map: the loop's path dashed and its target ringed, in its own zone only
  do
    local P2 = ns.MapPins
    pmap, px, py = 1411, spot(20)
    assert(Lp.Start(186), "a loop running for these checks")
    local marks = P2.LoopMarks(1411)
    local dashes, target = 0, nil
    for _, mk in ipairs(marks) do if mk.mode == "dash" then dashes = dashes + 1 elseif mk.mode == "target" then target = mk end end
    local st = Lp.State()
    local ns_ = st.pts[Lp.NextStopIndex()] -- the target ring: the next spot, not a path corner
    assert(dashes > 100 and target and target.p[1] == ns_[1] and target.p[2] == ns_[2], "dashed path and the target: " .. dashes)
    assert(#P2.LoopMarks(1413) == 0, "no marks in another zone")
  end
  -- tracking: off -> a warning on the loop arrow (and above the Follow loop button)
  do
    local P2, savedCM, savedGSI = ns.MapPins, _G.C_Minimap, _G.GetSpellInfo
    _G.GetSpellInfo = function(id) return ({ [2580] = "Find Minerals", [2383] = "Find Herbs" })[id] end
    local herbsOn = { { name = "Find Herbs", active = true }, { name = "Find Minerals", active = false } }
    _G.C_Minimap = { GetNumTrackingTypes = function() return #herbsOn end, GetTrackingInfo = function(i) return herbsOn[i] end }
    assert(P2.TrackingMissing(186) == "Find Minerals" and P2.TrackingMissing(182) == nil, "Find Herbs on, Mining step: Find Minerals is off")
    Lp.Update()
    assert(Lp._frame().warn.text == "Find Minerals is off", "the loop arrow says so: " .. tostring(Lp._frame().warn.text))
    herbsOn[2].active = true
    Lp.Update()
    assert(P2.TrackingMissing(186) == nil and Lp._frame().warn.text == "", "turned on: the warning goes")
    -- the older list form (name, texture, active) and a client that can't tell
    _G.C_Minimap = { GetNumTrackingTypes = function() return 1 end, GetTrackingInfo = function() return "Find Minerals", "tex", false end }
    assert(P2.TrackingMissing(186) == "Find Minerals", "older list form")
    _G.C_Minimap = { GetNumTrackingTypes = function() return 0 end, GetTrackingInfo = function() end }
    assert(P2.TrackingMissing(186) == nil, "not in the list: can't tell, no warning")
    _G.C_Minimap, _G.GetSpellInfo = savedCM, savedGSI
    Lp.Stop()
  end
  -- in a zone with no loop for the step: the loop of another zone on your continent
  pmap, px, py = 1999, 0.5, 0.5
  local realZone = P.PlayerZone
  P.PlayerZone = function() return 1999, 0.5, 0.5 end
  assert(Lp.Start(186) and Lp.State().map ~= 1999, "no loop here: another zone's")
  Lp.Stop()
  P.PlayerZone = realZone
  _G.C_Map, _G.CreateVector2D, _G.GetPlayerFacing, Core.Skills = savedC, savedV, savedFacing, savedSkills
  print(("loops: %d node sets; Durotar Copper %d stops, %.1f spots a minute"):format((function()
    local k = 0; for _ in pairs(ns.NodeLoops) do k = k + 1 end; return k end)(), n, loop[2]))
end

-- a pattern bought on the AH: on the step's buy list, by the name the AH knows it by; the
-- route names it when that isn't the recipe's ("Mithril Headed Trout" is cooked from
-- "Recipe: Mithril Head Trout")
do
  local plan = { line = 185, shopping = { buy = {}, craft = {} } }
  local st = { spell = 20916, name = "Mithril Headed Trout", crafts = 5, var = 0, from = 175, to = 180,
               learn = "pattern", learnCost = 2000, unlock = { via = "ah", item = 17062 } }
  local savedOwned = Core.Owned
  Core.Owned = function() return 0 end
  local list = Core.StepShopping(plan, st)
  assert(list[1] and list[1].item == 17062 and list[1].name == "Recipe: Mithril Head Trout" and list[1].qty == 1,
    "the pattern first on the step's buy list: " .. tostring(list[1] and list[1].name))
  Core.Owned = function(it) return it == 17062 and 1 or 0 end
  for _, x in ipairs(Core.StepShopping(plan, st)) do assert(x.item ~= 17062, "you have it: not bought again") end
  Core.Owned = savedOwned
  local _, _, _, learnText = UI.StepTip(plan, st)
  assert(learnText:find('Buy "Recipe: Mithril Head Trout" on the AH', 1, true), "named on the route: " .. learnText)
end

-- Expert books can be bought at their own requirement (125), before the 150 cap
do
  assert(SkillRouteData.rankBookSkill[16083] == 125 and SkillRouteData.rankBookSkill[16072] == 125, "Expert Fishing/Cooking books: 125")
  local H, savedHow, savedSkills = ns.Helpers, Core.RankHow, Core.Skills
  Core.RankHow = function() return { book = { item = 16083, name = "Expert Fishing - The Bass and You", skill = 125, owned = false } } end
  Core.Char().targets[356] = 300
  assert(not H.RankMessage(356, { rank = 124, max = 150 }), "before 125: nothing yet")
  local msg = H.RankMessage(356, { rank = 125, max = 150 })
  assert(msg and msg:find("can learn Expert now, before the 150 cap: buy Expert Fishing", 1, true), tostring(msg))
  Core.RankHow = function() return { book = { item = 16083, name = "Expert Fishing - The Bass and You", skill = 125, owned = true } } end
  assert(not H.RankMessage(356, { rank = 130, max = 150 }), "already have it: wait for the cap as before")
  Core.RankHow, Core.Skills = savedHow, savedSkills
end

-- your own AH lookups update the price (newer than the last scan), and a new scan replaces them
do
  local P = ns.Prices
  local b = P.Book()
  local savedItems, savedT, savedSeen, savedListed = b.items, b.t, b.seen, b.listed
  b.items, b.t, b.listed, b.seen = { [12184] = 308 }, os.time() - 3600, { [12184] = 900 }, nil
  assert(P.Own(12184) == 308 and P.Listed(12184) == 900, "from the scan")
  P.Saw(12184, { { 250, 21 }, { 298, 52 }, { 300, 60 } }) -- the Sell tab's list: 2s 50c is the lowest
  local p, age = P.Own(12184)
  assert(p == 250 and age == 0 and P.Listed(12184) == 133, "your look wins: " .. tostring(p))
  b.t = os.time() + 5 -- a newer scan: it wins again
  assert(P.Own(12184) == 308, "a newer scan beats your earlier look")
  b.items, b.t, b.seen, b.listed = savedItems, savedT, savedSeen, savedListed
end

-- list or sell, for anything the AH takes that won't disenchant (Raptor Flesh, cloth...)
do
  local TT = ns.Tooltip
  local savedAH, savedFresh, savedListed, savedInfo = Core.AHPrice, Core.AHFresh, ns.Prices.Listed, _G.GetItemInfo
  local ahp, bind = 325, 0
  local savedBags = Core.InBags
  Core.InBags = function() return 11 end
  Core.AHPrice = function() return ahp end
  Core.AHFresh = function() return true end
  ns.Prices.Listed = function() return 3 end
  _G.GetItemInfo = function() return "Raptor Flesh", nil, 1, nil, nil, nil, nil, nil, nil, nil, 87, nil, nil, bind end
  local plain = coins
  -- 87c each at a vendor, 3s 25c on the AH (listed at 3s 24c: 3s 7c after the cut); 11 in your bags
  local function sellLine(ls) for _, x in ipairs(ls) do if plain(x[1]):find("^SkillRoute Sell Price: ") then return plain(x[1]) end end end
  local l = TT.SellLines(12184, false, 87)
  assert(l and plain(l[1][1]) == "SkillRoute: list it on the AH, 3s 24c (3s 7c after the 5% cut)", tostring(l and plain(l[1][1])))
  assert(plain(l[2][1]) == "Compared to vendor: 87c", "the other choice: " .. plain(l[2][1]))
  assert(plain(l[3][1]) == "SkillRoute Sell Price: 33s 77c", "the total for what you have: " .. plain(l[3][1]))
  assert(#l == 3 or plain(l[4][1]):find("^Checked via "), "then only where the price is from, last")
  ahp = 60 -- listed at 59c: 56c after the cut: the vendor pays more
  l = TT.SellLines(12184, false, 87)
  assert(plain(l[1][1]) == "SkillRoute: sell it to a vendor, 87c each" and plain(l[2][1]) == "Compared to AH listing: 59c (56c after the 5% cut)"
    and sellLine(l) == "SkillRoute Sell Price: 9s 57c", "the game's own figure for your 11: " .. tostring(sellLine(l)))
  Core.InBags = function() return 1 end
  l = TT.SellLines(12184, false, 87)
  assert(sellLine(l) == "SkillRoute Sell Price: 87c", "just one: its own price")
  Core.InBags = function() return 11 end
  assert(TT.SellLines(12184, true, 87) == nil, "soulbound: nothing")
  bind = 1; assert(TT.SellLines(12184, false, 87) == nil, "bind on pickup: nothing"); bind = 4
  assert(TT.SellLines(12184, false, 87) == nil, "quest item: nothing"); bind = 0
  Core.AHFresh = function() return false end
  assert(TT.SellLines(12184, false, 87) == nil, "no recent AH price: nothing (can't tell)")
  -- an item a vendor won't buy (Blinding Powder): the game's item info still gives a sell
  -- price (125c), but the item has no vendor value, so the vendor is never the advice
  Core.AHFresh, ahp = function() return true end, 120
  l = TT.SellLines(5530, false, 125)
  assert(l and plain(l[1][1]):find("list it on the AH", 1, true), "Blinding Powder: not to a vendor: " .. tostring(l and plain(l[1][1])))
  for _, x in ipairs(l) do assert(not plain(x[1]):find("Compared to vendor", 1, true), "a vendor won't buy it: no vendor line") end
  assert(Core.ItemAdvice(5530, nil, 1, nil, { vendor = 125 }).vendor == 0, "no vendor value: worth 0 at a vendor")
  Core.AHFresh = function() return false end
  assert(TT.SellLines(5530, false, 125) == nil, "and no AH price: no advice at all")
  assert(SkillRouteData.noVendorValue and not SkillRouteData.noVendorValue[5140], "Flash Powder sells to a vendor as usual")
  -- gear the game won't disenchant (Greater Mystic Wand): the vendor, even soulbound
  Core.InBags = function() return 1 end
  l = TT.SellLines(217287, true, 600)
  assert(l and #l == 2 and plain(l[1][1]) == "SkillRoute: sell it to a vendor, 6s each"
    and plain(l[2][1]) == "SkillRoute Sell Price: 6s", "soulbound wand: " .. tostring(l and plain(l[1][1])))
  Core.InBags = function() return 3 end
  assert(plain(TT.SellLines(217287, true, 600)[2][1]) == "SkillRoute Sell Price: 18s", "the total for what you have")
  Core.InBags = function() return 1 end
  l = TT.SellLines(217287, false, 600)
  assert(l and plain(l[1][1]) == "SkillRoute: sell it to a vendor, 6s each (no recent AH price)", "unbound, no AH price")
  Core.AHFresh = function() return true end; ahp = 3000
  l = TT.SellLines(217287, false, 600)
  assert(l and plain(l[1][1]):find("list it on the AH", 1, true), "an AH price: the usual comparison")
  assert(TT.SellLines(217287, true, 0) == nil, "no vendor price either: nothing")
  print("can't disenchant: " .. plain(TT.SellLines(217287, true, 600)[1][1]))
  -- the vendor price not sent yet (an item the data hasn't): the AH isn't said to beat it
  Core.AHFresh, ahp, bind = function() return true end, 325, 0
  local unknown = 990001
  assert(not SkillRouteData.items[unknown], "an item the data hasn't")
  l = TT.SellLines(unknown, false, nil)
  assert(l and plain(l[1][1]):find("list it on the AH, 3s 24c (3s 7c after the 5% cut) (vendor price not loaded yet)", 1, true),
    "unknown vendor price: said so: " .. tostring(l and plain(l[1][1])))
  l = TT.SellLines(unknown, false, 50)
  assert(not plain(l[1][1]):find("not loaded", 1, true), "known (50c): no note")
  -- an AH price under the vendor's: the vendor, the AH flagged
  ahp = 60
  local a = Core.ItemAdvice(12184, nil, 1, nil, { vendor = 87 })
  local compared = UI.Compared(a, 12184)
  assert(a.best == "vendor" and plain(compared):find("AH 56c (3 listed, below vendor)", 1, true), "AH under vendor flagged: " .. compared)
  ahp = 325
  assert(not UI.Compared(Core.ItemAdvice(12184, nil, 1, nil, { vendor = 87 }), 12184):find("below vendor", 1, true),
    "AH above: no flag")
  -- your route needs it: "keep it" and no advice to sell it
  local savedNeeds = Core.RouteNeeds
  Core.RouteNeeds = function() return { [12184] = { { "Cooking", 20 } } } end
  local said = {}
  local tip = { GetItem = function() return "x", "|Hitem:12184::|h[Raptor Flesh]|h" end, NumLines = function() return 1 end,
    GetName = function() return "KeepTip" end, AddLine = function(_, t) said[#said + 1] = plain(tostring(t)) end,
    AddDoubleLine = function(_, t) said[#said + 1] = plain(tostring(t)) end, Show = function() end,
    GetOwner = function() return nil end }
  TT._add(tip)
  local all = table.concat(said, "\n")
  assert(all:find("keep it.", 1, true) and not all:find("list it", 1, true) and not all:find("Sell Price", 1, true),
    "keep it, and nothing about selling: " .. all)
  Core.RouteNeeds = function() return {} end
  said = {}; TT._add({ GetItem = tip.GetItem, NumLines = tip.NumLines, GetName = function() return "SellTip" end,
    AddLine = tip.AddLine, AddDoubleLine = tip.AddDoubleLine, Show = tip.Show, GetOwner = tip.GetOwner })
  assert(table.concat(said, "\n"):find("list it on the AH", 1, true), "not needed: the sell advice as before")
  Core.RouteNeeds = savedNeeds
  Core.AHPrice, Core.AHFresh, ns.Prices.Listed, _G.GetItemInfo, Core.InBags = savedAH, savedFresh, savedListed, savedInfo, savedBags
end

-- the step's buy line fits beside the Buy button: from a gold up, gold and silver only
do
  local plain = coins
  assert(plain(UI.MoneyShort(27156)) == "2g 72s", plain(UI.MoneyShort(27156)))
  assert(plain(UI.MoneyShort(4053)) == "40s 53c", "under a gold: as before")
  -- trailing zeros dropped: no 0c, and no 0s when copper is 0 too; a 0s between gold and copper stays
  for c, want in pairs({ [974800] = "97g 48s", [120000] = "12g", [30005] = "3g 0s 5c", [974839] = "97g 48s 39c",
                         [500] = "5s", [5] = "5c", [0] = "0c", [3639] = "36s 39c" }) do
    assert(plain(UI.Money(c)) == want, c .. ": " .. plain(UI.Money(c)))
  end
  assert(plain(UI.MoneyShort(120049)) == "12g", "short, whole gold: " .. plain(UI.MoneyShort(120049)))
  local savedSS, savedPrice = Core.StepShopping, Core.Price
  Core.StepShopping = function() return { { item = 4305, qty = 146, name = "Bolt of Silk Cloth" } } end
  Core.Price = function() return 186 end
  local line = plain(ns.Mini.BuyText({}, {}))
  assert(line == "Buy 146 for ~2g 72s (90% sure)", line)
  Core.StepShopping, Core.Price = savedSS, savedPrice
end

-- no gathering spots in the capital cities (nothing grows or is mined there), nor in their zone counts
do
  local CAPITALS = { [1453] = "Stormwind City", [1454] = "Orgrimmar", [1455] = "Ironforge", [1456] = "Thunder Bluff",
                     [1457] = "Darnassus", [1458] = "Undercity" }
  local n = 0
  for name, maps in pairs(ns.NodeSpots.spots) do
    n = n + 1
    for m in pairs(maps) do assert(not CAPITALS[m], name .. " has spots in " .. tostring(CAPITALS[m])) end
  end
  assert(n > 50, "node spots loaded: " .. n)
  local names = {}
  for _, c in pairs(CAPITALS) do names[c] = true end
  for line, rows in pairs(Data.gather or {}) do
    for _, row in ipairs(rows) do
      for i = 1, #(row[3] or {}), 2 do assert(not names[row[3][i]], row[1] .. " counted in " .. tostring(row[3][i])) end
    end
  end
  print("capital cities: no gathering spots")
end

do
  local BANNED = { "wowhead", "auctionator", "tsm", "tradeskillmaster", "syndicator", "datastore", "tomtom",
                   "gathermate", "allthethings", "cmangos", "wago", "umbral", "umbralmarket" }
  -- hover everything that has a tooltip: the Tailoring route (shopping list, steps), then Mining
  local function hoverAll()
    for _, f in ipairs(frames) do
      local enter = rawget(f, "OnEnter")
      if enter then pcall(enter, f) end
    end
  end
  hoverAll()
  if not UI.IsShown() then UI.Toggle(186) end
  hoverAll()
  assert(#tipText > 50, "tooltips were shown: " .. #tipText)
  -- and what's on screen now: window text, the header, button labels
  local nTip = #tipText
  for _, t in ipairs(texts) do if type(rawget(t, "text")) == "string" then tipText[#tipText + 1] = t.text end end
  for _, f in ipairs(frames) do if type(rawget(f, "text")) == "string" then tipText[#tipText + 1] = f.text end end
  for _, t in ipairs(tipText) do
    local low = t:lower()
    for _, w in ipairs(BANNED) do
      assert(not low:find("%f[%a]" .. w .. "%f[%A]"), ("a tooltip names %s: %s"):format(w, t))
    end
  end
  print(("tooltips: %d lines, screen: %d texts; none naming a website or another addon"):format(nTip, #tipText - nTip))
end

-- text fit report (with the game font's widths)
if fit.widths then
  local n = 0
  local keys = {}
  for k in pairs(fit.over) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do n = n + 1; print("TEXT FIT: " .. coins(k):gsub("\n", " / ") .. "  -> " .. fit.over[k]) end
  if os.getenv("FIT_WRAPS") then
    local wk = {}
    for k in pairs(fit.wraps) do wk[#wk + 1] = k end
    table.sort(wk)
    for _, k in ipairs(wk) do print("WRAPS: " .. coins(k):gsub("\n", " / ") .. "  -> " .. fit.wraps[k]) end
  end
  if os.getenv("FIT_UNSIZED") then
    for site, x in pairs(fit.unsized) do print(("UNSIZED %s  %d  %s"):format(site, x[1], coins(x[2]):gsub("\n", " / "))) end
  end
  print(("text fit: %d texts overflow"):format(n))
  assert(n == 0, "texts overflow their space (see TEXT FIT lines)")
else
  print("text fit: skipped (run tools/font_metrics.py for the game font's widths)")
end
-- Searches in quick succession (a sniping addon's, every second or two) re-plan at most
-- once per few seconds: the first at once, the rest together at the end, with the
-- latest prices. Each price is recorded the moment it arrives.
do
  local pf
  for _, f in ipairs(frames) do local e = rawget(f, "events"); if e and e.AUCTION_HOUSE_BROWSE_RESULTS_ADDED then pf = f end end
  local clock, timers = 50000, {}
  local saved = { C_Timer.After, _G.GetTime, _G.C_AuctionHouse, Core.InvalidatePatterns }
  _G.GetTime = function() return clock end
  C_Timer.After = function(d, f) timers[#timers + 1] = { clock + d, f } end
  local res = {}
  _G.C_AuctionHouse = { GetBrowseResults = function() return res end }
  pf.OnEvent(pf, "PLAYER_LOGIN") -- Prices picks up this AH
  local replans = 0
  Core.InvalidatePatterns = function(...) replans = replans + 1; return saved[4](...) end
  local function look(p) res = { { itemKey = { itemID = 4338 }, minPrice = p, totalQuantity = 9 } }; pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
  local function tick(dt)
    clock = clock + dt
    local due = {}
    for i = #timers, 1, -1 do if timers[i][1] <= clock then due[#due + 1] = table.remove(timers, i) end end
    for _, t in ipairs(due) do t[2]() end
  end
  look(400)
  assert(replans == 1, "the first look re-plans at once: " .. replans)
  for k = 1, 10 do tick(0.4); look(400 + k) end -- ten more within 4 seconds
  assert(replans == 1, "looks within a few seconds wait: " .. replans)
  local seen = ns.Prices.Book().seen[4338]
  assert(seen and seen.p == 410, "each price recorded as it arrives: " .. tostring(seen and seen.p))
  tick(5)
  assert(replans == 2, "then one re-plan for all of them: " .. replans)
  tick(10); look(420)
  assert(replans == 3, "after a quiet spell, at once again: " .. replans)
  C_Timer.After, _G.GetTime, _G.C_AuctionHouse, Core.InvalidatePatterns = saved[1], saved[2], saved[3], saved[4]
  pf.OnEvent(pf, "PLAYER_LOGIN")
  print("AH looks in quick succession: 11 looks, 2 re-plans")
end
-- ForeverSniper's prices (its read-only ForeverSniperAPI) as a third source
do
  local P = ns.Prices
  local PB = P.Book()
  local saved = { PB.items, PB.t, PB.seen, PB.depth, _G.ForeverSniperAPI, Auctionator, C_Timer.After, _G.GetTime }
  _G.Auctionator = nil
  local T = time()
  local sn -- what the sniper answers: { p, t, listed }
  local updated = 1
  _G.ForeverSniperAPI = { version = 1,
    Price = function() if sn then return sn[1], sn[2], sn[3] end end,
    Updated = function() return updated end }
  local function scan(p, ago, depth) PB.items, PB.t, PB.seen, PB.depth = { [4338] = p }, T - ago, nil, depth or {} end
  -- newest wins, by exact time
  scan(400, 3600); sn = { 380, T - 60 }
  local p, age, src = P.Freshest(4338)
  assert(p == 380 and src == "ForeverSniper" and age == 0, "sniper newer than our scan: " .. tostring(src))
  sn = { 380, T - 7200 }
  p, _, src = P.Freshest(4338)
  assert(p == 400 and src == "SkillRoute scan", "our scan newer: ours")
  sn = { 380, T - 2 * 86400 }; scan(400, 86400 * 5)
  assert(select(3, P.Freshest(4338)) == "ForeverSniper", "fewer days wins")
  -- Auctionator's age is in days: a newer day wins; on the same day the exact newer time
  sn = { 380, T - 3 * 86400 }
  assert(select(3, P.Freshest(4338, 390, 1)) == "Auctionator", "Auctionator a day old beats the sniper's 3 days")
  sn = { 380, T - 60 }
  assert(select(3, P.Freshest(4338, 390, 0)) == "ForeverSniper", "same day: the sniper's exact time beats an unknown scan time")
  assert(select(3, P.Freshest(4338, 390, nil)) == "ForeverSniper", "Auctionator's unknown age loses to a known one")
  -- each missing
  PB.items = {}
  assert(select(3, P.Freshest(4338)) == "ForeverSniper", "only the sniper")
  sn = nil
  assert(P.Freshest(4338) == nil, "none")
  scan(400, 3600)
  assert(select(3, P.Freshest(4338)) == "SkillRoute scan", "no sniper reading: ours")
  _G.ForeverSniperAPI = nil
  assert(select(3, P.Freshest(4338)) == "SkillRoute scan", "no sniper loaded: as before")
  _G.ForeverSniperAPI = { version = 2, Price = function() return 380, T - 60 end }
  assert(select(3, P.Freshest(4338)) == "ForeverSniper", "a later API version: read (Price is unchanged)")
  for _, v in ipairs({ 0, "1", nil }) do
    _G.ForeverSniperAPI = { version = v, Price = function() return 380, T - 60 end }
    assert(select(3, P.Freshest(4338)) == "SkillRoute scan", "no or an unknown API version: not read")
  end
  -- garbage answers are ignored
  for _, bad in ipairs({ { 0 / 0, T }, { -5, T }, { 0, T }, { 1 / 0, T }, { 380, T + 3600 }, { 380, 0 / 0 }, { "380", T },
                         { 380, nil } }) do
    _G.ForeverSniperAPI = { version = 1, Price = function() return bad[1], bad[2] end }
    assert(select(3, P.Freshest(4338)) == "SkillRoute scan", "garbage ignored: " .. tostring(bad[1]) .. " @ " .. tostring(bad[2]))
  end
  _G.ForeverSniperAPI = { version = 1, Price = function() error("boom") end }
  assert(select(3, P.Freshest(4338)) == "SkillRoute scan", "an error inside it: ignored")
  _G.ForeverSniperAPI = { version = 1, Price = function() if sn then return sn[1], sn[2], sn[3] end end,
                          Updated = function() return updated end }
  -- the amount your routes need, priced along today's listings: kept over a single reading
  -- unless that reading has enough listed
  scan(400, 3600, { [4338] = { p = 450, n = 40 } })
  sn = { 380, T - 60 }
  assert(P.Freshest(4338) == 450, "ladder for 40 kept over one listing's price")
  sn = { 380, T - 60, 12 }
  assert(P.Freshest(4338) == 450, "12 listed at that price: still not enough for 40")
  sn = { 380, T - 60, 60 }
  assert(P.Freshest(4338) == 380, "60 listed: enough, the sniper's price")
  scan(400, 86400 + 3600, { [4338] = { p = 450, n = 40 } }); sn = { 380, T - 60 }
  assert(P.Freshest(4338) == 380, "yesterday's ladder: the sniper's today wins")
  -- the loop guard: ForeverSniper asking SkillRoute never gets its own reading back
  scan(400, 3600); sn = { 380, T - 60 }
  assert(Core.AHPrice(4338) == 380, "SkillRoute itself uses it")
  assert(SkillRouteAPI.AHPrice(4338, { noSniper = true }) == 400, "noSniper: every other source")
  PB.items = {}
  assert(SkillRouteAPI.AHPrice(4338, { noSniper = true }) == nil, "noSniper and nothing else: nil")
  assert(SkillRouteAPI.AHPrice(4338) == 380, "without it: the freshest, as before")
  -- off switch
  scan(400, 3600)
  SkillRouteDB.settings.sniper = false
  assert(select(3, P.Freshest(4338)) == "SkillRoute scan" and not P.SniperOn(), "/sr sniper off: not used")
  SkillRouteDB.settings.sniper = nil
  assert(Core.PriceSource():find("AH addon", 1, true), "the header counts it as an AH addon: " .. Core.PriceSource())
  -- re-plans: polled, at most one per 3 minutes, the newest prices still picked up later
  local clock, replans = 1000, 0
  _G.GetTime = function() return clock end
  local savedInv = Core.InvalidatePatterns
  Core.InvalidatePatterns = function(...) replans = replans + 1; return savedInv(...) end
  P.SniperPoll()                               -- first poll: what plans already used
  assert(replans == 0, "first poll: nothing new")
  updated = 2; clock = clock + 30; P.SniperPoll()
  assert(replans == 1, "its prices changed: re-plan")
  updated = 3; clock = clock + 30; P.SniperPoll()
  assert(replans == 1, "changed again 30 s later: waits")
  clock = clock + 180; P.SniperPoll()
  assert(replans == 2, "after the gap: the newest prices")
  clock = clock + 30; P.SniperPoll()
  assert(replans == 2, "no change: no re-plan")
  Core.InvalidatePatterns = savedInv
  PB.items, PB.t, PB.seen, PB.depth, _G.ForeverSniperAPI, _G.Auctionator, C_Timer.After, _G.GetTime =
    saved[1], saved[2], saved[3], saved[4], saved[5], saved[6], saved[7], saved[8]
  print("sniper prices: newest of three by time, garbage ignored, loop guard, 2 re-plans for 3 updates")
end
-- Random-suffix gear ("of the Monkey"): each version priced on its own, never as the
-- item's cheapest version (a browse list, the full scan, Auctionator and TSM pool them)
do
  local P, TT = ns.Prices, ns.Tooltip
  local PB = P.Book()
  local pf
  for _, f in ipairs(frames) do local e = rawget(f, "events"); if e and e.AUCTION_HOUSE_BROWSE_RESULTS_ADDED then pf = f end end
  local GEAR, PLAIN, CLOTH, PATTERN = 900001, 900004, 4338, 7092
  local saved = { PB.items, PB.t, PB.seen, PB.depth, PB.versions, PB.listed, _G.ForeverSniperAPI, _G.Auctionator,
                  _G.C_AuctionHouse, _G.C_Item, C_Timer.After, Core.Skills, Core.InBags }
  C_Timer.After = function() end
  local class = { [GEAR] = 4, [PLAIN] = 4, [CLOTH] = 7, [PATTERN] = 9 }
  _G.C_Item = setmetatable({
    GetItemInfoInstant = function(id) if class[id] then return id, "", "", "", 0, class[id], 1 end end,
    GetItemInfo = function(id)
      if id == GEAR then return "Bandit Cloak", "l", 2, 38, 0, "", "", 1, "", 0, 3218, 4, 1 end
      if id == PLAIN then return "Plain Cloak", "l", 2, 38, 0, "", "", 1, "", 0, 3218, 4, 1 end
      if id == PATTERN then return "Pattern", "l", 2, 30, 0, "", "", 1, "", 0, 500, 9, 0 end
    end }, { __index = saved[10] })
  -- B: a browse list (another addon's rounds every few seconds): goods only, the lowest row
  local res = {}
  _G.C_AuctionHouse = { GetBrowseResults = function() return res end,
    GetNumItemSearchResults = function() return 1 end,
    GetItemSearchResultInfo = function(key) return { buyoutAmount = 4000, quantity = 1, itemKey = key } end }
  pf.OnEvent(pf, "PLAYER_LOGIN") -- Prices picks up this AH
  PB.seen = nil
  res = { { itemKey = { itemID = GEAR, itemSuffix = 7 }, minPrice = 5000, totalQuantity = 1 },
          { itemKey = { itemID = GEAR, itemSuffix = 12 }, minPrice = 900, totalQuantity = 1 },
          { itemKey = { itemID = CLOTH }, minPrice = 410, totalQuantity = 20 },
          { itemKey = { itemID = CLOTH }, minPrice = 380, totalQuantity = 5 },
          { itemKey = { itemID = PATTERN }, minPrice = 700, totalQuantity = 1 } }
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  assert(not (PB.seen and PB.seen[GEAR]), "two versions of one gear item in a browse list: no price")
  assert(PB.seen[CLOTH].p == 380 and PB.seen[CLOTH].listed == 25, "goods: the lowest row kept, all counted: "
    .. PB.seen[CLOTH].p)
  assert(not PB.seen[PATTERN], "one per auction (a pattern): a browse row may be a bid, not kept")
  -- a search's own reading stands against browse rows for a while
  P.Saw(CLOTH, { { 360, 5 }, { 400, 30 } })
  res = { { itemKey = { itemID = CLOTH }, minPrice = 410, totalQuantity = 35 } }
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  assert(PB.seen[CLOTH].p == 360, "a newer browse row doesn't replace a search's reading")
  PB.seen[CLOTH].t = PB.seen[CLOTH].t - 3600
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  assert(PB.seen[CLOTH].p == 410, "an hour later it does")
  -- one version's own listings (an item search by its key): not the item's price
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = GEAR, itemSuffix = 7 })
  assert(not PB.seen[GEAR], "one version's search: not recorded as the item's")
  assert(P.SeenVersion("900001:7").p == 4000 and P.SeenVersion("900001:7").at == 1, "but as that version's own")
  PB.seenVer = nil
  -- C: the full scan keeps no pooled price for gear in versions; one row keeps its price
  local items, listed, versions = P._tally({
    { itemKey = { itemID = GEAR, itemSuffix = 7 }, minPrice = 5000, totalQuantity = 1 },
    { itemKey = { itemID = GEAR, itemSuffix = 12 }, minPrice = 900, totalQuantity = 2 },
    { itemKey = { itemID = PLAIN }, minPrice = 2500, totalQuantity = 1 },
    { itemKey = { itemID = CLOTH }, minPrice = 380, totalQuantity = 25 } })
  assert(items[GEAR] == nil and versions[GEAR] == 2 and listed[GEAR] == 3, "versions: no price, their count kept")
  assert(items[PLAIN] == 2500 and versions[PLAIN] == nil, "single-row gear: its price")
  assert(items[CLOTH] == 380, "goods as before")
  -- A, D: tooltips price the hovered version by its link, from the AH addon only
  local T = time()
  local linkP -- what the AH addon has for the hovered version
  _G.ForeverSniperAPI = { version = 2, Updated = function() return 1 end,
    Price = function(id) if id == GEAR then return 2000, T - 60 end end, -- plain versions only
    PriceLink = function(link) if linkP and link:find("item:" .. GEAR, 1, true) then return linkP, T - 60, 1, "scan" end end,
    IsVersioned = function(id) return id == GEAR end }
  local ap = { [GEAR] = 2000, [PLAIN] = 6000, [11137] = 900, [11135] = 3100, [11139] = 2000 }
  _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return ap[id] end } } }
  PB.items, PB.t, PB.seen, PB.depth, PB.versions, PB.listed = {}, T - 3600, nil, {}, nil, { [GEAR] = 40, [PLAIN] = 3 }
  Core.Skills = function() return {} end -- no Enchanting: vendor or AH only
  Core.InBags = function() return 1 end
  local monkey = "|cff1eff00|Hitem:900001::::::7::::::|h[Bandit Cloak of the Monkey]|h|r"
  local bear = "|cff1eff00|Hitem:900001::::::::::::|h[Bandit Cloak of the Bear]|h|r" -- no suffix number: by the name
  local function text(lines)
    local t = {}
    for _, l in ipairs(lines or {}) do t[#t + 1] = (l[1] or "") .. " | " .. (l[2] or "") end
    return coins(table.concat(t, "\n"))
  end
  assert(Core.IsVersionLink(GEAR, monkey) and Core.IsVersionLink(GEAR, bear), "versions found by number and by name")
  assert(not Core.IsVersionLink(GEAR, "|cff1eff00|Hitem:900001::::::::::::|h[Bandit Cloak]|h|r"), "the plain one isn't")
  assert(not Core.IsVersionLink(CLOTH, "|Hitem:4338::::::7::|h[Mageweave Cloth of x]|h"), "not gear: never")
  linkP = nil
  local a = Core.ItemAdvice(GEAR, nil, 1, nil, { vendor = 3218, link = monkey })
  assert(a.ah == nil and a.noVersionPrice and a.best == "vendor" and a.bestValue == 3218 and a.listed == nil,
    "no price for this version: the vendor, not the cheapest version's 2000 or 40 listed")
  local joined = text(TT.Lines(GEAR, false, 3218, monkey))
  assert(joined:find("Compared to AH listing: no price for this version", 1, true) and joined:find("Best: sell it to a vendor", 1, true), joined)
  linkP = 9000
  a = Core.ItemAdvice(GEAR, nil, 1, nil, { vendor = 3218, link = bear })
  assert(a.ahList == 8999 and a.ah == 8549 and a.best == "ah", "its own price, used for Best: " .. tostring(a.ah))
  joined = text(TT.Lines(GEAR, false, 3218, monkey))
  assert(joined:find("Best: list it on the AH, 89s 99c (85s 49c after the 5% cut)", 1, true), joined)
  -- the pooled id price is left out everywhere: Auctionator's 2000 isn't the item's price
  assert(Core.AHPrice(GEAR) == 2000 and select(3, ns.Prices.Freshest(GEAR)) == "ForeverSniper",
    "by id: only the AH addon's plain-version price")
  _G.ForeverSniperAPI.Price = function() end
  assert(Core.AHPrice(GEAR) == nil, "and nothing from Auctionator")
  -- a version with no number in its link and no price: vendor advice says so
  linkP = nil
  _G.C_Item.GetItemInfo = function(id)
    if id == GEAR then return "Bandit Cloak", "l", 2, 38, 0, "", "", 1, "", 0, 3218, 4, 1, 0 end end
  local savedNever = Core.NeverDisenchant
  Core.NeverDisenchant = function() return true end
  local sl = TT.SellLines(GEAR, false, 3218, bear)
  assert(sl and coins(sl[1][1]):find("(no price for this version)", 1, true), text(sl))
  Core.NeverDisenchant = savedNever
  -- a plain item's tooltip is unchanged by its link
  local plainLink = "|cff1eff00|Hitem:900004::::::::::::|h[Plain Cloak]|h|r"
  _G.C_Item.GetItemInfo = function(id)
    if id == PLAIN then return "Plain Cloak", "l", 2, 38, 0, "", "", 1, "", 0, 3218, 4, 1 end end
  local withLink, without = text(TT.Lines(PLAIN, false, 3218, plainLink)), text(TT.Lines(PLAIN, false, 3218))
  assert(withLink == without and withLink:find("Best: list it on the AH, 59s", 1, true), withLink)
  PB.items, PB.t, PB.seen, PB.depth, PB.versions, PB.listed, _G.ForeverSniperAPI, _G.Auctionator, _G.C_AuctionHouse,
    _G.C_Item, C_Timer.After, Core.Skills, Core.InBags = unpack(saved, 1, 13)
  pf.OnEvent(pf, "PLAYER_LOGIN")
  print("random-suffix gear: browse skips gear and keeps the lowest goods row, scan keeps no pooled price, tooltips by version")
end
-- Browse lists while not scanning: a new list is read once, each page after it from the
-- event's own rows; a sniping addon's rounds aren't read at all (its prices come from it),
-- a search in the AH window still is
do
  local P = ns.Prices
  local PB = P.Book()
  local pf
  for _, f in ipairs(frames) do local e = rawget(f, "events"); if e and e.AUCTION_HOUSE_BROWSE_RESULTS_ADDED then pf = f end end
  local saved = { PB.seen, _G.ForeverSniperAPI, _G.C_AuctionHouse, _G.AuctionHouseFrame, C_Timer.After, P.hooked }
  C_Timer.After = function() end
  local reads, list = 0, {}
  _G.C_AuctionHouse = { GetBrowseResults = function() reads = reads + 1; return list end,
                        SendBrowseQuery = function() end }
  _G.ForeverSniperAPI = nil
  P.hooked = nil
  pf.OnEvent(pf, "PLAYER_LOGIN") -- hooks this AH
  local function row(id, p, q) return { itemKey = { itemID = id }, minPrice = p, totalQuantity = q } end
  PB.seen = nil
  list = { row(4338, 410, 20) }
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { row(4338, 380, 5), row(4306, 900, 3) })
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { row(4338, 500, 7) })
  assert(reads == 1, "the whole list read once, for the new list: " .. reads)
  assert(PB.seen[4338].p == 380 and PB.seen[4338].listed == 32, "lowest over all its pages, every unit counted: "
    .. PB.seen[4338].p .. " / " .. PB.seen[4338].listed)
  assert(PB.seen[4306].p == 900, "a later page's item")
  -- a new list starts over
  list = { row(4338, 450, 4) }
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  assert(PB.seen[4338].p == 450 and PB.seen[4338].listed == 4, "a new list: its own prices")
  -- with a sniping addon sharing its prices: its rounds aren't read
  _G.ForeverSniperAPI = { version = 2, Price = function() end }
  _G.AuctionHouseFrame = { SendBrowseQuery = function() C_AuctionHouse.SendBrowseQuery({ searchString = "cloth" }) end }
  pf.OnEvent(pf, "AUCTION_HOUSE_SHOW") -- hooks the window's own search
  PB.seen, reads = nil, 0
  C_AuctionHouse.SendBrowseQuery({ searchString = "" }) -- a round
  list = { row(4338, 300, 9) }
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { row(4338, 290, 1) })
  assert(reads == 0 and not PB.seen, "the sniping addon's round: nothing read, nothing noted")
  -- you search in the AH window: noted, read once
  AuctionHouseFrame:SendBrowseQuery("cloth")
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  assert(reads == 1 and PB.seen and PB.seen[4338].p == 300, "your own search: noted")
  -- the next round replaces your list: not read again
  C_AuctionHouse.SendBrowseQuery({ searchString = "" })
  pf.OnEvent(pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  assert(reads == 1, "a round after your search: not read")
  _G.AuctionHouseFrame = saved[4]
  pf.OnEvent(pf, "AUCTION_HOUSE_SHOW") -- (the window hook stays on the fake; harmless)
  PB.seen, _G.ForeverSniperAPI, _G.C_AuctionHouse, C_Timer.After, P.hooked = saved[1], saved[2], saved[3], saved[5], saved[6]
  pf.OnEvent(pf, "PLAYER_LOGIN")
  print("browse lists: read once per list, pages from the event, a sniping addon's rounds skipped, your searches kept")
end
-- Sell advice: the AH must beat the vendor by 10% or 1s (whichever is more); where the price
-- is from and how old; a full scan's browse price for a one-per-auction item (may be a bid)
-- never decides it alone; /sr price lists it all
do
  local P = ns.Prices
  local PB = P.Book()
  local X, BP = 990010, 990011 -- a stackable good, a blueprint (one per auction)
  local saved = { PB.items, PB.t, PB.seen, PB.depth, PB.versions, PB.listed, PB.mayBid, _G.ForeverSniperAPI,
                  _G.Auctionator, _G.TSM_API, _G.C_Item, Core.Skills }
  local T = time()
  _G.ForeverSniperAPI, _G.Auctionator, _G.TSM_API = nil, nil, nil
  Core.Skills = function() return {} end
  local class = { [X] = 7, [BP] = 9 }
  _G.C_Item = setmetatable({
    GetItemInfoInstant = function(id) if class[id] then return id, "", "", "", 0, class[id], 0 end end,
    GetItemInfo = function(id)
      if id == X or id == "Test Good" then return "Test Good", "|Hitem:990010::|h[Test Good]|h", 1, 1, 0, "", "", 20, "", 0, 400, 7, 0 end
      if id == BP then return "Blueprint: Test", "|Hitem:990011::|h[Blueprint: Test]|h", 2, 30, 0, "", "", 1, "", 0, 4000, 9, 0 end
    end }, { __index = saved[11] })
  local function scan(prices, ago) PB.items, PB.t, PB.seen, PB.depth, PB.versions, PB.listed, PB.mayBid = prices, T - (ago or 240), nil, {}, nil, {}, nil end
  local function advise(item, vendor) return Core.ItemAdvice(item, nil, 1, nil, { vendor = vendor }) end
  -- 1. the margin: 10% or 1s, whichever is more; no margin against a vendor that pays nothing
  scan({ [X] = 4316 })                                  -- listed 43s: 40s 85c after the cut, on 4s
  assert(advise(X, 400).best == "ah", "40s 85c against 4s: the AH")
  scan({ [X] = 501 })                                   -- listed 5s: 4s 75c after the cut
  local a = advise(X, 450)
  assert(a.best == "vendor" and a.closeToVendor, "4s 75c against 4s 50c (not 1s more): the vendor")
  assert(UI.Compared(a, X):find("(too close to vendor)", 1, true), UI.Compared(a, X))
  scan({ [X] = 62 })
  assert(advise(X, 6).best == "vendor", "62c against 6c: under the 1s margin, the vendor")
  scan({ [X] = 5000 })                                  -- listed 49s 99c: 47s 49c: beats 42s (by more than 10%), not 43s 20c
  assert(advise(X, 4200).best == "ah" and advise(X, 4320).best == "vendor", "10% of the vendor's price when that's more")
  assert(advise(X, 0).best == "ah", "a vendor that pays nothing: the AH")
  -- cheap items undercut to the copper: lowest 4s on the AH is listed at 3s 99c, not 3s
  scan({ [X] = 400 })
  a = advise(X, 300)
  assert(a.ahList == 399 and a.ah == 379 and a.best == "vendor" and a.closeToVendor,
    "4s lowest, 3s vendor: listed 3s 99c (3s 79c after the cut), still under the vendor's 3s + 1s margin: " .. tostring(a.ahList))
  scan({ [X] = 500 })
  a = advise(X, 300)
  assert(a.ahList == 499 and a.ah == 474 and a.best == "ah", "5s lowest, 3s vendor: the AH (it was the vendor at 4s 00c listed, 3s 80c after the cut)")
  -- 2. where from and how old; each source alone gives the same advice
  local function note(item) local x = advise(item, 400); return x.best, Core.SourceNote(item, nil, x) end
  scan({ [X] = 5000 })
  local best, n = note(X)
  assert(best == "ah" and n == "(SkillRoute scan, 4 min ago)", "own scan: " .. tostring(n))
  P.Saw(X, { { 5000, 3 } })
  assert(select(2, note(X)) == "(AH search, just now)", "your search: " .. tostring(select(2, note(X))))
  scan({})
  _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return id == X and 5000 or nil end,
                                    GetAuctionAgeByItemID = function() return 2 end } } }
  best, n = note(X)
  assert(best == "vendor" and n == nil, "AH addon 2 days old: not fresh, no advice to list: " .. tostring(best))
  _G.Auctionator.API.v1.GetAuctionAgeByItemID = function() return 0 end
  best, n = note(X)
  assert(best == "ah" and n == "(AH addon, today)", "AH addon: " .. tostring(n))
  _G.Auctionator = nil
  _G.TSM_API = { GetCustomPriceValue = function(src, key) if key == "i:" .. X then return src == "DBMinBuyout" and 5000 or 5200 end end }
  best, n = note(X)
  assert(best == "ah" and n == "(AH addon)", "pricing addon: " .. tostring(n))
  _G.TSM_API = { GetCustomPriceValue = function(src, key) if key == "i:" .. X and src == "DBMarket" then return 5000 end end }
  best, n = note(X)
  assert(best == "vendor" and n == nil, "a market value alone is no price for sale now: " .. tostring(n))
  _G.TSM_API = nil
  _G.ForeverSniperAPI = { version = 2, Price = function(id) if id == X then return 5000, T - 240 end end }
  best, n = note(X)
  assert(best == "ah" and n == "(AH addon, 4 min ago)", "sniping addon: " .. tostring(n))
  -- sources more than 2x apart
  _G.TSM_API = { GetCustomPriceValue = function(src, key) if key == "i:" .. X and src == "DBMarket" then return 20000 end end }
  assert(select(2, note(X)) == "(AH addon, 4 min ago, sources disagree)", select(2, note(X)))
  _G.TSM_API, _G.ForeverSniperAPI = nil, nil
  -- the tooltip line carries it
  scan({ [X] = 5000 })
  local l = TT and TT.SellLines(X, false, 400) or ns.Tooltip.SellLines(X, false, 400)
  assert(coins(l[#l][1]) == "Checked via SkillRoute scan, 4 min ago", "last line: " .. coins(l[#l][1]))
  -- 4. a blueprint priced only by the full scan's browse row: shown, not counted
  local items, _, _, mayBid = P._tally({ { itemKey = { itemID = BP }, minPrice = 30000, totalQuantity = 1 },
                                         { itemKey = { itemID = X }, minPrice = 5000, totalQuantity = 20 } })
  assert(mayBid[BP] and not mayBid[X] and items[BP] == 30000, "the scan flags one-per-auction items (price kept)")
  scan({ [BP] = 30000 }); PB.mayBid = { [BP] = true }
  a = advise(BP, 4000)
  assert(a.ah == nil and a.mayBid == 29900 and a.best == "vendor", "may be a bid: vendor, not the listing (29s 99c, shown as listed: 29s)")
  assert(UI.Compared(a, BP):find("lowest listing", 1, true) and UI.Compared(a, BP):find("(may be a bid)", 1, true), UI.Compared(a, BP))
  assert(Core.AHPrice(BP) == 30000, "still the price for buying and planning")
  _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return id == BP and 26000 or nil end,
                                    GetAuctionAgeByItemID = function() return 0 end } } }
  a = advise(BP, 4000)
  assert(a.ah == 24600 and a.ahList == 25900 and a.best == "ah" and Core.SourceNote(BP, nil, a) == "(AH addon, today)",
    "another source's real buyout: used, and named: " .. tostring(a.ah))
  _G.Auctionator = nil
  P.Saw(BP, { { 29000, 1 } }) -- an item search's buyout
  a = advise(BP, 4000)
  assert(a.ah == 27400 and not a.mayBid, "after an item search: a real buyout (listed 2g 89s: 2g 74s after the cut)")
  -- /sr price
  scan({ [BP] = 30000 }); PB.mayBid = { [BP] = true }
  local rep = coins(table.concat(UI.PriceReport(BP), "\n"))
  for _, want in ipairs({ "Blueprint: Test (item 990011)", "SkillRoute scan (lowest listing, may be a bid): 3g (4 min ago)",
                          "vendor: 40s (the game's item info)", "AH used: none (only the scan's lowest listing",
                          "advice: sell it to a vendor, 40s each" }) do
    assert(rep:find(want, 1, true), "report has '" .. want .. "':\n" .. rep)
  end
  for _, bad in ipairs({ "auctionator", "tsm", "tradeskillmaster" }) do assert(not rep:lower():find(bad, 1, true), "no addon names") end
  local said = {}
  local realPrint = print
  _G.print = function(t) said[#said + 1] = coins(tostring(t)) end
  SlashCmdList.SKILLROUTE("price |cff1eff00|Hitem:990011::|h[Blueprint: Test]|h|r")
  SlashCmdList.SKILLROUTE("price Test Good")
  SlashCmdList.SKILLROUTE("price")
  _G.print = realPrint
  local all = table.concat(said, "\n")
  assert(said[1]:find("SkillRoute price: Blueprint: Test", 1, true) and all:find("SkillRoute price: Test Good", 1, true)
    and said[#said]:find("/sr price <item>", 1, true), all)
  PB.items, PB.t, PB.seen, PB.depth, PB.versions, PB.listed, PB.mayBid, _G.ForeverSniperAPI, _G.Auctionator, _G.TSM_API,
    _G.C_Item, Core.Skills = unpack(saved, 1, 12)
  print("sell advice: 10%/1s margin, source and age, sources disagree, may-be-a-bid not counted, /sr price")
  realPrint(rep:gsub("\n", " | "))
end
-- The market value (the AH addon's, API version 3; else the pricing addon's): sell advice
-- never counts more than it, and a few units dumped far below it aren't the price
do
  local P = ns.Prices
  local PB = P.Book()
  local X = 990012
  local saved = { PB.items, PB.t, PB.seen, PB.depth, PB.versions, PB.listed, PB.mayBid, _G.ForeverSniperAPI,
                  _G.Auctionator, _G.TSM_API, Core.Skills }
  local T = time()
  _G.Auctionator, _G.TSM_API = nil, nil
  Core.Skills = function() return {} end
  PB.items, PB.t, PB.seen, PB.depth, PB.versions, PB.listed, PB.mayBid = {}, T - 600, nil, {}, nil, { [X] = 40 }, nil
  local q, mk -- the AH addon's price { p, units } and market { value, days, rate, trusted, seen, resale }
  _G.ForeverSniperAPI = { version = 3, Updated = function() return 1 end,
    Price = function(id) if id == X and q then return q[1], T - 120, q[2] end end,
    Market = function(x) if x == X and mk then return unpack(mk, 1, 6) end end }
  local function advise() return Core.ItemAdvice(X, nil, 1, nil, { vendor = 100 }) end
  -- X is sold one per auction (a recipe, class 9); Y stacks (a trade good, class 7)
  local Y = 990013
  local savedCI = _G.C_Item
  _G.C_Item = setmetatable({ GetItemInfoInstant = function(id)
    if id == X then return id, "", "", "", 0, 9, 0 elseif id == Y then return id, "", "", "", 0, 7, 0 end
    return savedCI.GetItemInfoInstant and savedCI.GetItemInfoInstant(id) end }, { __index = savedCI })
  -- a stackable good's lowest listing is the going rate, whatever its market value says
  -- (Large Glimmering Shard: 489 listed from 1g 45s 19c, market value 77s -> it said "list at 74s")
  do
    local sp = _G.ForeverSniperAPI.Price
    _G.ForeverSniperAPI.Price = function(id) if id == Y then return 14519, T - 120, 1 end return sp(id) end
    _G.ForeverSniperAPI.Market = function(x) if x == Y then return 7700, 9, 3.0, true, T, 7700 end end
    PB.listed[Y] = 489
    local s = Core.ItemAdvice(Y, nil, 1, nil, { vendor = 100 })
    assert(not s.capped and s.ahList == 14500 and s.ah == 13700,
      "a stackable good isn't capped at its market value: " .. tostring(s.ahList) .. " " .. tostring(s.capped))
    _G.ForeverSniperAPI.Price, PB.listed[Y] = sp, nil
    _G.ForeverSniperAPI.Market = function(x) if x == X and mk then return unpack(mk, 1, 6) end end
  end
  -- capped: one high ask over the market isn't what yours would fetch
  q, mk = { 12000, 1 }, { 10000, 9, 3.0, true, T, 9000 }
  local a = advise()
  assert(a.ah == 8549 and a.capped and Core.SourceNote(X, nil, a) == "(market value: the lowest listing is above it)",
    "capped at the trusted resale value: " .. tostring(a.ah))
  a.best = "de" -- another choice won: the compared line says the AH figure is the market value, and the listing
  assert(coins(UI.Compared(a, X, true)):find(", market value, lowest listing 1g 20s)", 1, true), coins(UI.Compared(a, X, true)))
  mk = { 10000, 2, nil, false, T, 9000 }
  assert(advise().ah == 9499, "an early (untrusted) value: its 14-day value, not the resale one")
  -- under the market: the listing, as before
  q, mk = { 8000, 3 }, { 10000, 9, 3.0, true, T, 10000 }
  a = advise()
  assert(a.ah == 7599 and not a.capped and not a.dumpSkipped, "under the market: the listing's price")
  -- a dump: 2 far below the market, of 40 listed
  q = { 3000, 2 }
  a = advise()
  assert(a.ah == 9499 and a.dumpSkipped and Core.SourceNote(X, nil, a):find("a few listed far below it skipped", 1, true),
    "two dumped at 30% of the market: skipped: " .. tostring(a.ah))
  q = { 3000, 10 }
  assert(advise().ah == 2849, "ten that cheap: that's the price now")
  PB.listed = {}
  q = { 3000, 2 }
  assert(advise().ah == 2849, "how many are listed not known: not skipped (can't tell)")
  PB.listed = { [X] = 40 }
  -- garbage from the market call: ignored
  for _, bad in ipairs({ { 0 / 0 }, { -5 }, { "10000" }, { 1 / 0 } }) do
    mk = bad
    assert(advise().ah == 2849 and not P.SniperMarket(X), "garbage market ignored: " .. tostring(bad[1]))
  end
  _G.ForeverSniperAPI.Market = function() error("boom") end
  assert(advise().ah == 2849, "an error inside it: ignored")
  -- API version 2: no market call; the pricing addon's market value instead
  _G.ForeverSniperAPI = { version = 2, Price = function(id) if id == X then return 12000, T - 120, 1 end end }
  _G.TSM_API = { GetCustomPriceValue = function(src, key) if key == "i:" .. X and src == "DBMarket" then return 10000 end end }
  a = advise()
  assert(a.ah == 9499 and a.capped, "pricing addon's market value caps it: " .. tostring(a.ah))
  _G.TSM_API = nil
  assert(advise().ah == 11300, "no market value anywhere: the listing, as before")
  -- /sr price shows the market value and its basis
  _G.ForeverSniperAPI = { version = 3, Price = function(id) if id == X then return 12000, T - 120, 1 end end,
    Market = function(x) if x == X then return 10000, 9, 3, true, T, 9000 end end }
  local rep = coins(table.concat(UI.PriceReport(X), "\n"))
  assert(rep:find("AH addon (sniping), 14-day market value (9 days of data, 3.0 sold a day, trusted): 1g", 1, true)
    and rep:find("what units sold for: 90s", 1, true) and rep:find("market value: the lowest listing is above it", 1, true), rep)
  -- many listed changes nothing (no crowded rule): 24,352 Runecloth listed at 5s 20c
  -- (listed at 5s 19c: 4s 93c after the cut) is just under the vendor margin, and that's the reason
  PB.listed = { [X] = 24352 }
  _G.ForeverSniperAPI = { version = 3, Price = function(id) if id == X then return 520, T - 120, 500 end end,
    Market = function(x) if x == X then return 530, 5, 58833.7, true, T end end }
  a = Core.ItemAdvice(X, nil, 1, nil, { vendor = 400 })
  assert(a.crowded == nil and a.best == "vendor" and a.ah == 493, "many listed: no crowded rule; the margin decides")
  local savedCI = _G.C_Item
  _G.C_Item = setmetatable({ GetItemInfo = function(id) if id == X then return "Runecloth", "l", 1, 1, 0, "", "", 20, "", 0, 400 end end },
    { __index = savedCI })
  rep = coins(table.concat(UI.PriceReport(X), "\n"))
  _G.C_Item = savedCI
  assert(rep:find("(the AH's 4s 93c isn't 10% or 1s more than the vendor's)", 1, true) and not rep:find("crowded", 1, true), rep)
  -- API version 4: where the market value came from. Imported market data (made-up numbers):
  -- days listed of 30 and sales across the region, never trusted; named nowhere but options
  _G.ForeverSniperAPI = { version = 4, Price = function(id) if id == X then return 12000, T - 120, 1 end end,
    Market = function(x) if x == X then return 10000, 12, 3, false, T, nil, "umbral" end end }
  rep = coins(table.concat(UI.PriceReport(X), "\n"))
  assert(rep:find("AH addon (sniping), imported market value (listed 12 of 30 days, 3.0 sold a day across the region, early): 1g", 1, true)
    and not rep:lower():find("umbral", 1, true), "imported market value, not named: " .. rep)
  a = advise()
  assert(a.capped and a.market == 10000, "an imported market value caps a listing above it too")
  _G.ForeverSniperAPI.Market = function(x) if x == X then return 10000, 3, 3, true, T, 9000, "own+umbral" end end
  rep = coins(table.concat(UI.PriceReport(X), "\n"))
  assert(rep:find("AH addon (sniping), 14-day market value (3 days of data, 3.0 sold a day, trusted): 1g", 1, true)
    and rep:find("what units sold for (or the imported market value, if lower): 90s", 1, true), "own+umbral: " .. rep)
  _G.ForeverSniperAPI.Market = function(x) if x == X then return 10000, 9, 3, true, T, 9000, "bogus" end end
  assert(select(6, P.SniperMarket(X)) == "own", "an unknown source counts as its own")
  -- the options panel: the imported data's credit only when it's loaded, and when it's old
  local function credit()
    if ns.Options.IsShown() then ns.Options.Toggle() end
    ns.Options.Toggle()
    for _, t in ipairs(texts) do
      local v = rawget(t, "text")
      if type(v) == "string" and v:find("Umbral", 1, true) then return t:IsShown() and v or nil end
    end
  end
  assert(credit() == nil, "no imported data: no credit")
  _G.ForeverMarketData = { version = 1, snapshot = time() - 3600 }
  assert(credit() == "Market data by Umbral Market (umbralmarket.com/forever)", "loaded: the credit: " .. tostring(credit()))
  _G.ForeverMarketData.snapshot = time() - 4 * 86400
  assert(credit() == "Market data by Umbral Market (umbralmarket.com/forever). Over 3 days old, so not used.", "old: " .. tostring(credit()))
  _G.ForeverMarketData = nil
  assert(credit() == nil, "unloaded again: gone")
  ns.Options.Toggle()
  assert(not ns.Options.IsShown(), "options closed again")
  PB.items, PB.t, PB.seen, PB.depth, PB.versions, PB.listed, PB.mayBid, _G.ForeverSniperAPI, _G.Auctionator, _G.TSM_API,
    Core.Skills = unpack(saved, 1, 11)
  _G.C_Item = savedCI
  print("market value: caps the sell price, skips a dump of a few, early values and the pricing addon's as fallbacks")
end
-- One random-suffix version's own listings (the Sell tab lists the version you post):
-- recorded under that version, your own auctions left out, the newest of them and the AH
-- addon's reading wins, and a shown tooltip for it is built again
do
  local P, TT = ns.Prices, ns.Tooltip
  local PB = P.Book()
  local pf
  for _, f in ipairs(frames) do local e = rawget(f, "events"); if e and e.AUCTION_HOUSE_BROWSE_RESULTS_ADDED then pf = f end end
  local G = 990020
  local saved = { PB.seenVer, PB.seen, _G.ForeverSniperAPI, _G.Auctionator, _G.TSM_API, _G.C_AuctionHouse, _G.C_Item,
                  Core.Skills, C_Timer.After, _G.ItemLocation, Core.InBags }
  local T = time()
  _G.Auctionator, _G.TSM_API, PB.seenVer = nil, nil, nil
  Core.Skills = function() return {} end
  Core.InBags = function() return 1 end
  C_Timer.After = function() end
  _G.C_Item = setmetatable({
    GetItemInfoInstant = function(id) if id == G then return id, "", "", "", 0, 4, 2 end end,
    GetItemInfo = function(id) if id == G then return "Twilight Gloves", "l", 2, 30, 0, "", "", 1, "", 0, 1684, 4, 2 end end },
    { __index = saved[7] })
  local rows = {}
  _G.C_AuctionHouse = { GetItemSearchResultInfo = function(_, i) return rows[i] end,
    GetNumItemSearchResults = function() return #rows end,
    GetItemKeyFromItem = function(loc) return { itemID = G, itemSuffix = loc.slot == 3 and -55 or -60 } end }
  _G.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
  pf.OnEvent(pf, "PLAYER_LOGIN")
  local function row(p, q, own, sfx)
    return { buyoutAmount = p * q, quantity = q, containsOwnerItem = own or nil, itemKey = { itemID = G, itemSuffix = sfx or -55 } }
  end
  local function linkRow(p, sfx) -- a row that says its version only by its link
    return { buyoutAmount = p, quantity = 1, itemLink = "|cff1eff00|Hitem:990020::::::" .. sfx .. "::::::|h[x]|h|r" }
  end
  -- the Sell tab's list of "of the Eagle": yours at 15s is left out; 20 at 17s 98c, more above
  rows = { row(1500, 1, true), row(1798, 20), row(2266, 40) }
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = G, itemSuffix = -55 })
  local x = P.SeenVersion(G .. ":-55")
  assert(x and x.p == 1798 and x.at == 20 and x.listed == 60, "lowest not yours, 20 at it, 60 listed: " .. tostring(x and x.p))
  assert(not (PB.seen and PB.seen[G]), "not the item's price")
  -- Forever's Sell tab lists every version together: the cheaper "of the Monkey" (-60)
  -- rows are left out, by the row's key or its link
  PB.seenVer = nil
  rows = { row(470, 3, nil, -60), linkRow(480, -60), row(1798, 20), linkRow(1900, -55), row(2266, 40) }
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = G, itemSuffix = -55 })
  x = P.SeenVersion(G .. ":-55")
  assert(x and x.p == 1798 and x.at == 20 and x.listed == 61, "other versions left out: " .. tostring(x and x.p) .. " " .. tostring(x and x.listed))
  -- the key decides: a Forever gear link (empty suffix field, the version in a bonus ID)
  -- doesn't drop the row
  rows = { { buyoutAmount = 470, quantity = 1, itemKey = { itemID = G, itemSuffix = -55 },
             itemLink = "|cff1eff00|Hitem:990020:::::::::48:1490::1:1:12745:1:28:5243:::::|h[x]|h|r" }, row(1798, 20) }
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = G, itemSuffix = -55 })
  assert(P.SeenVersion(G .. ":-55").p == 470, "key says this version: counted whatever the link says")
  -- no key suffix: the link says, and another version's link is left out
  rows = { { buyoutAmount = 470, quantity = 1, itemLink = "|cff1eff00|Hitem:990020::::::-60::::::|h[x]|h|r" },
           { buyoutAmount = 1798 * 20, quantity = 20, itemLink = "|cff1eff00|Hitem:990020::::::-55::::::|h[x]|h|r" } }
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = G, itemSuffix = -55 })
  assert(P.SeenVersion(G .. ":-55").p == 1798, "link of another version: left out")
  -- a row that doesn't say its version: the list may be pooled, so nothing is recorded
  PB.seenVer = nil
  rows = { row(1798, 20), { buyoutAmount = 470, quantity = 1 } }
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = G, itemSuffix = -55 })
  assert(not P.SeenVersion(G .. ":-55"), "unknown version in the list: not recorded as this version's price")
  assert(PB.seenVerSkip and PB.seenVerSkip.key == G .. ":-55" and PB.seenVerSkip.why:find("row 2"), "why nothing was saved, for /dump")
  rows = { row(1500, 1, true), row(1798, 20), row(2266, 40) }
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = G, itemSuffix = -55 })
  -- another version's list doesn't touch it
  rows = { row(9000, 1, nil, -60) }
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_ADDED", { itemID = G, itemSuffix = -60 })
  assert(P.SeenVersion(G .. ":-55").p == 1798 and P.SeenVersion(G .. ":-60").p == 9000, "each version its own")
  -- a plain item's list of 175 single listings: all of them counted, not the first 100
  rows = {}
  for i = 1, 175 do rows[i] = row(10103 + (i > 2 and 1 or 0), 1) end
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = G + 1 })
  assert(P.Listed(G + 1) == 175 and PB.seen[G + 1].p == 10103, "175 listed at 1g 1s 3c: " .. tostring(P.Listed(G + 1)))
  -- newer than the AH addon's reading an hour ago (74s 10c): the list's price (listed at 17s 97c: 17s 7c after the cut), the vendor
  _G.ForeverSniperAPI = { version = 2, Price = function() end, IsVersioned = function(id) return id == G end,
    PriceLink = function() return 7410, T - 3600, 1 end }
  local link = "|cff1eff00|Hitem:990020::::::-55::::::|h[Twilight Gloves of the Eagle]|h|r"
  local a = Core.ItemAdvice(G, nil, 1, nil, { vendor = 1684, link = link, verKey = G .. ":-55" })
  assert(a.ah == 1707 and a.listed == 20 and a.best == "vendor",
    "17s 98c (20 at it) beats the hour-old 74s 10c; under the vendor's 16s 84c: " .. tostring(a.ah) .. " " .. tostring(a.best))
  assert(Core.SourceNote(G, link, a) == "(AH search, just now, sources disagree)", tostring(Core.SourceNote(G, link, a)))
  -- its market value far above the list (78s): 20 of 60 at 17s 98c is the going price, not a dump
  _G.ForeverSniperAPI.version = 3
  _G.ForeverSniperAPI.Market = function(x) if type(x) == "string" then return 7800, 5, 2, true, T, 7800 end end
  local savedListed, savedT = PB.listed, PB.t
  PB.listed, PB.t = { [G] = 300 }, T - 600 -- all versions together, from the full scan
  a = Core.ItemAdvice(G, nil, 1, nil, { vendor = 1684, link = link, verKey = G .. ":-55" })
  assert(a.ah == 1707 and not a.dumpSkipped and a.best == "vendor", "not a dump: " .. tostring(a.ah))
  -- 2 of 60 at 17s 98c with the rest far above: a dump, skipped
  P.SeenVersion(G .. ":-55").at = 2
  a = Core.ItemAdvice(G, nil, 1, nil, { vendor = 1684, link = link, verKey = G .. ":-55" })
  assert(a.dumpSkipped and a.ah == 7409, "2 of 60: a dump (the 78s market value, listed at 77s 99c): " .. tostring(a.ah))
  P.SeenVersion(G .. ":-55").at = 20
  -- the AH addon's own reading of a version has no total listed: never called a dump
  PB.seenVer = nil
  assert(not Core.ItemAdvice(G, nil, 1, nil, { vendor = 1684, link = link }).dumpSkipped, "no total: no dump")
  rows = { row(1500, 1, true), row(1798, 20), row(2266, 40) }
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = G, itemSuffix = -55 })
  _G.ForeverSniperAPI.version, _G.ForeverSniperAPI.Market = 2, nil
  PB.listed, PB.t = savedListed, savedT
  -- an AH addon reading newer than the list: it wins
  P.SeenVersion(G .. ":-55").t = T - 7200
  assert(Core.ItemAdvice(G, nil, 1, nil, { vendor = 1684, link = link, verKey = G .. ":-55" }).ah == 7038, "newer reading wins")
  P.SeenVersion(G .. ":-55").t = T
  -- the version's key from the bag slot (the game's own), over the link's number
  local said = {}
  local owner = { GetBagID = function() return 0 end, GetID = function() return 3 end }
  local refreshed = 0
  local tip = { GetItem = function() return "x", "|cff1eff00|Hitem:990020::::::-99::::::|h[Twilight Gloves of the Eagle]|h|r" end,
    NumLines = function() return 1 end, GetName = function() return "VerTip" end, GetOwner = function() return owner end,
    AddLine = function(_, t) said[#said + 1] = coins(tostring(t)) end, AddDoubleLine = function(_, t) said[#said + 1] = coins(tostring(t)) end,
    Show = function() end, IsShown = function() return true end, RefreshData = function() refreshed = refreshed + 1 end }
  TT._add(tip)
  local all = table.concat(said, "\n")
  assert(all:find("Compared to AH listing: 17s 97c (17s 7c after the 5% cut; too close to the vendor's)", 1, true), "priced by the slot's key (-55), not the link's (-99): " .. all)
  -- new listings for the shown item: the tooltip is built again; for another item: not
  rows = { row(1700, 2) }
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = G, itemSuffix = -55 })
  assert(refreshed == 1, "its listings: rebuilt")
  pf.OnEvent(pf, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4338 })
  assert(refreshed == 1, "another item's: not")
  PB.seenVer, PB.seen, _G.ForeverSniperAPI, _G.Auctionator, _G.TSM_API, _G.C_AuctionHouse, _G.C_Item, Core.Skills,
    C_Timer.After, _G.ItemLocation, Core.InBags = unpack(saved, 1, 11)
  pf.OnEvent(pf, "PLAYER_LOGIN")
  print("version listings: own auctions left out, each version its own, newest wins, by the slot's key, tooltip rebuilt")
end
-- SkillRouteAPI: read-only answers for other addons
do
  local A = SkillRouteAPI
  assert(A and A.version == 1, "SkillRouteAPI present, still version 1 (Forever Sniper accepts only 1)")
  assert(type(A.WaypointNPC) == "function" and type(A.WaypointMap) == "function", "with the waypoint functions")
  local loot = A.DisenchantLoot(1)
  assert(loot and loot[1][1] == 10940 and loot[1][2] == 0.8 and loot[1][3] == 1 and loot[1][4] == 2, "API loot shape")
  loot[1][1] = 0
  assert(SkillRouteData.disenchant.loot[1][1] == 10940, "API loot is a copy")
  assert(A.DisenchantLoot(-5) == nil, "API unknown key")
  local never = next(SkillRouteData.disenchant.never)
  assert(A.NeverDisenchant(never) == true and A.DisenchantOf(never) == nil, "API never-disenchant item")
end
-- SkillRouteAPI waypoints: another addon points the arrow, the same as a vendor-name click
do
  local A, Ar = SkillRouteAPI, ns.Arrow
  local savedTT, rp = _G.TomTom, print
  _G.TomTom = nil; _G.print = function() end
  -- an NPC of your faction with exact coordinates in the data
  local me = (UnitFactionGroup and UnitFactionGroup("player") or "Horde"):sub(1, 1)
  local id, n
  for i, v in pairs(SkillRouteData.npcs) do if v[12] and v[2]:find(me, 1, true) then id, n = i, v; break end end
  assert(id, "an NPC for the test")
  assert(A.KnowsNPC(n[1]) and A.KnowsNPC(id), "knows it by name and by id")
  local how, why = A.WaypointNPC(n[1])
  assert(how == "arrow" and Ar.Target() and Ar.Target().title == n[1], "arrow to the NPC by name: " .. tostring(how) .. " " .. tostring(why))
  Ar.Clear()
  how = A.WaypointNPC(id, "Buy |cffff0000patterns|r |TInterface\\Icons\\x:0|t here")
  assert(how == "arrow" and not Ar.Target().title:find("|", 1, true), "by id, with a cleaned title: " .. tostring(Ar.Target().title))
  how, why = A.WaypointNPC("Nobody Atall")
  assert(how == nil and why == "unknown npc" and not A.KnowsNPC("Nobody Atall"), "unknown name: " .. tostring(why))
  assert(select(2, A.WaypointNPC(nil)) == "unknown npc" and select(2, A.WaypointNPC({})) == "unknown npc", "bad input: no error")
  how = A.WaypointMap(n[12], n[10] / 100, n[11] / 100, "Somewhere")
  assert(how == "arrow" and Ar.Target().title == "Somewhere", "a map spot: " .. tostring(how))
  assert(select(2, A.WaypointMap(n[12], 50, 50)) == "bad position" and select(2, A.WaypointMap("x", 0.5, 0.5)) == "bad position",
    "positions are 0-1 on a numeric map")
  A.ClearWaypoint()
  assert(not Ar.Target(), "cleared")
  -- TomTom installed: the waypoint goes there, as with a click
  local got
  _G.TomTom = { AddWaypoint = function(_, ui, x, y, o) got = { ui, x, y, o.title } end }
  assert(A.WaypointNPC(n[1]) == "tomtom" and got and got[4] == n[1], "TomTom when it's installed")
  -- a SkillRoute fault never reaches the caller
  local savedWP = Core.Waypoint
  Core.Waypoint = function() error("boom") end
  how, why = A.WaypointNPC(n[1])
  assert(how == nil and why:find("^error: "), "a fault comes back as a reason: " .. tostring(why))
  Core.Waypoint = savedWP
  _G.TomTom, _G.print = savedTT, rp
  print("API waypoints: by name, id or map spot; TomTom when installed; bad input and faults return a reason")
end
do -- every window on MEDIUM (the game's panels), toplevel, and raised when shown: the one
   -- clicked or opened last comes to the front, ours and the game's alike
  local seen = {}
  for _, f in ipairs(frames) do
    local n = rawget(f, "name")
    if n == "SkillRouteFrame" or n == "SkillRouteOptions" or n == "SkillRouteBuy" or n == "SkillRouteMini"
       or n == "SkillRouteTrainer" then
      seen[#seen + 1] = n
      assert(rawget(f, "strata") == "MEDIUM", n .. " on MEDIUM, not " .. tostring(rawget(f, "strata")))
      assert(rawget(f, "toplevel") == true, n .. " is toplevel")
      assert(ns.UI.Front.ours[f], n .. ": a game window clicked over it comes in front")
      assert((rawget(f, "level") or 1) >= ns.UI.Front.FLOOR, n .. " at least at frame level 50 (over unit frames): " .. tostring(rawget(f, "level")))
      f:Hide(); local before = rawget(f, "raised") or 0; f:Show()
      assert((rawget(f, "raised") or 0) == before + 1, n .. " is raised when shown")
      f:Hide()
    end
  end
  table.sort(seen)
  assert(#seen == 5, "all five windows were checked: " .. table.concat(seen, ", "))
  print("windows: all five on MEDIUM, toplevel, raised when shown")
end
do -- a click on a game or addon window over ours brings it to the front (ns.UI.OnClick)
  local Fr = ns.UI.Front
  local function frame(o)
    o.raised = 0
    return {
      GetParent = function() return o.parent end, GetRect = function() return o.l, o.b, o.w, o.h end,
      GetEffectiveScale = function() return o.scale or 1 end, IsVisible = function() return o.visible ~= false end,
      GetFrameStrata = function() return o.strata or "MEDIUM" end, IsProtected = function() return o.protected or false end,
      GetName = function() return o.name end, IsToplevel = function() return o.top or false end,
      IsMovable = function() return o.movable or false end, IsForbidden = function() return o.forbidden or false end,
      Raise = function() o.raised = o.raised + 1 end, o = o }
  end
  local savedFoci, savedOurs, savedSF, savedPW = _G.GetMouseFoci, Fr.ours, _G.UISpecialFrames, _G.UIPanelWindows
  local mine = frame({ parent = UIParent, l = 100, b = 100, w = 300, h = 300 })
  Fr.ours = { [mine] = true }
  local clicked
  _G.GetMouseFoci = function() return { clicked } end
  local function click(on) clicked = on; Fr.OnClick() end
  local bag = frame({ parent = UIParent, l = 250, b = 250, w = 200, h = 200, movable = true })
  local slot = frame({ parent = bag })
  click(slot)
  assert(bag.o.raised == 1, "a click inside a movable addon window over ours raises it")
  bag.o.movable, bag.o.top = false, true; click(bag)
  assert(bag.o.raised == 2, "a toplevel game window is raised too")
  bag.o.top, bag.o.name = false, "SomeBagFrame"
  _G.UISpecialFrames = { "Other", "SomeBagFrame" }; click(bag)
  assert(bag.o.raised == 3, "a window closed by Escape is raised")
  _G.UISpecialFrames, _G.UIPanelWindows = {}, { SomeBagFrame = {} }; click(bag)
  assert(bag.o.raised == 4, "a game panel is raised")
  _G.UIPanelWindows = {}; click(bag)
  assert(bag.o.raised == 4, "not window-like (a bar or a meter): left where it is")
  bag.o.movable = true; bag.o.protected = true; click(bag)
  assert(bag.o.raised == 4, "protected (action bars, unit frames): never raised")
  bag.o.protected, bag.o.strata = false, "HIGH"; click(bag)
  assert(bag.o.raised == 4, "on another strata: left alone")
  bag.o.strata, bag.o.l = "MEDIUM", 400; click(bag)
  assert(bag.o.raised == 4, "not over a window of ours: left alone")
  bag.o.l, bag.o.scale = 400, 0.5; click(bag)
  assert(bag.o.raised == 5, "overlap judged on screen (scale 0.5: it reaches back over ours)")
  bag.o.scale = 1; bag.o.l = 250
  local inner = frame({ parent = mine }); click(inner)
  assert(bag.o.raised == 5 and mine.o.raised == 0, "a click in a window of ours raises nothing")
  local docked = frame({ parent = bag }); Fr.ours[docked] = true
  local dockedRow = frame({ parent = docked })
  bag.o.l = 900 -- not over a window of ours: the docked case doesn't need that
  click(dockedRow)
  assert(bag.o.raised == 6, "a click in a panel of ours docked to a game window raises that window")
  bag.o.protected = true; click(docked)
  assert(bag.o.raised == 7, "docked to a protected window, out of combat: raised")
  local savedLock = _G.InCombatLockdown
  _G.InCombatLockdown = function() return true end; click(docked)
  assert(bag.o.raised == 7, "docked to a protected window, in combat: left alone (Raise is blocked)")
  bag.o.protected = false; click(docked)
  assert(bag.o.raised == 8, "docked to an unprotected window, in combat: raised")
  _G.InCombatLockdown = savedLock
  bag.o.l = 250
  Fr.ours[docked] = nil
  slot.o.forbidden = true; click(slot)
  assert(bag.o.raised == 8, "a forbidden frame: nothing")
  slot.o.forbidden = false
  local world = frame({}); click(world)
  assert(bag.o.raised == 8, "a click in the world: nothing")
  mine.o.visible = false
  local asked = false
  _G.GetMouseFoci = function() asked = true; return { slot } end
  Fr.OnClick()
  assert(bag.o.raised == 8 and not asked, "no window of ours shown: nothing looked up")
  mine.o.visible = true; _G.GetMouseFoci = nil; Fr.OnClick()
  assert(bag.o.raised == 8, "a client without GetMouseFoci: nothing")
  _G.GetMouseFoci = function() return { slot } end
  local n, t0 = 20000, os.clock()
  for _ = 1, n do Fr.OnClick() end
  print(("window click: %.2f us a click over a window of ours (Lua 5.1)"):format((os.clock() - t0) / n * 1e6))
  _G.GetMouseFoci, Fr.ours, _G.UISpecialFrames, _G.UIPanelWindows = savedFoci, savedOurs, savedSF, savedPW
end
print("SMOKE TEST PASSED")
