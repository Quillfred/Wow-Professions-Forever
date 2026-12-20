-- The Professions window (/sr overview, or "Professions" on the route window):
--  * Overview: a card for each crafting profession you have: your skill, what the route
--    to your target costs, how many of its recipes you know. Click a card for its route.
--  * Recipes (/sr recipes): every recipe of one profession: known or not, how it is
--    learned and at what skill, and what one craft costs now. Click a recipe whose source
--    has a place (trainer, quest giver, pattern vendor) for a waypoint there.
local _, ns = ...
local Core, UI, Data = ns.Core, ns.UI, SkillRouteData
local Book = {}
ns.Book = Book

-- Data ------------------------------------------------------------------------------
-- Your crafting professions (by name); none: every crafting profession, to browse.
function Book.Lines()
  local mine, all = {}, {}
  local skills = Core.Skills()
  for line, p in pairs(Data.professions) do
    if not p.gather then
      all[#all + 1] = line
      if skills[line] then mine[#mine + 1] = line end
    end
  end
  local out = #mine > 0 and mine or all
  table.sort(out, function(a, b) return Data.professions[a].name < Data.professions[b].name end)
  return out
end

-- The skill a recipe is learned at (0: you start with it).
local function learnAt(r) return r.src == "a" and 0 or (r.learn or r.y or 0) end

-- How a recipe is learned, in a few words. short: only the first of several ways it
-- drops ("Drop, ..."), for the list's narrow column.
function Book.Source(r, short)
  if r.spec then
    local s = Data.specNames and Data.specNames[r.spec]
    return (s and (s .. " trainer") or "Specialisation trainer")
  end
  if r.src == "a" then return "Known from the start" end
  if r.src == "T" then return "Trainer" .. (r.tc and r.tc > 0 and (", " .. UI.Money(r.tc)) or "") end
  if r.src == "t" then return "Trainer (not confirmed)" end
  if r.src == "q" then return "Quest" end
  if r.src == "p" then
    local item = r.pat and r.pat[1]
    local sold = item and ((Data.vendorNpcs and Data.vendorNpcs[item]) or Core.Place("vendor", item))
    local pv = item and Data.patternVendors and Data.patternVendors[item]
    local side = pv and (pv[1] == "A" and "Alliance" or pv[1] == "H" and "Horde") or nil
    local from = r.from or "found in the world"
    if short and from:find("/", 1, true) then from = from:match("^[^/]+") .. ", ..." end
    local how = (sold or pv) and ((short and "Vendor" or "Vendor pattern") .. (side and (" (" .. side .. " only)") or ""))
      or ("Pattern: " .. from)
    return how .. (r.rep and (short and ", rep." or " (reputation)") or "")
  end
  return r.from or "Unknown"
end

-- What one craft costs now (the reagents at today's prices), est?, or nil if a reagent
-- has no price.
function Book.CraftCost(r)
  local total, est = 0, false
  for i = 1, #(r.r or {}), 2 do
    local p, e = Core.Price(r.r[i])
    if not p then return nil end
    total, est = total + p * r.r[i + 1], est or e or false
  end
  return total, est
end

-- Every recipe of a profession: { spell, name, known, learn, source, cost, est, r },
-- by learn skill then name. known: a set of spells (default: this character's).
function Book.Recipes(line, known)
  known = known or Core.KnownSet(line)
  local rows = {}
  for spell, r in pairs(Data.professions[line].recipes) do
    local c, est = Book.CraftCost(r)
    rows[#rows + 1] = { spell = spell, name = r.n, known = known[spell] or r.src == "a" or false,
                        learn = learnAt(r), source = Book.Source(r), short = Book.Source(r, true), cost = c, est = est, r = r }
  end
  table.sort(rows, function(a, b)
    if a.learn ~= b.learn then return a.learn < b.learn end
    return a.name < b.name
  end)
  return rows
end

-- Where to go to learn it: an NPC place for Core.Waypoint, or nil. Worked out on click
-- (finding the nearest NPC is too slow to do for every row).
function Book.SourcePlace(line, spell)
  local r = Data.professions[line].recipes[spell]
  if not r or r.spec then return nil end
  if r.src == "T" or r.src == "t" then return (Core.NearestRecipeTrainer(line, spell, learnAt(r))) end
  if r.src == "q" then local q = Core.RecipeQuest(spell); return q and q.loc end
  if r.src == "p" then
    local item = r.pat and r.pat[1]
    return item and (Core.Place("vendor", item) or Core.NearestVendor(item)) or nil
  end
end

-- One card's facts: { line, name, rank, max, known, total, target, cost (route to your
-- target, the same plan the route window shows), est }.
function Book.Overview()
  local skills, out = Core.Skills(), {}
  for _, line in ipairs(Book.Lines()) do
    local s = skills[line]
    if s then
      local known, total = Core.KnownSet(line), 0
      local n = 0
      for spell, r in pairs(Data.professions[line].recipes) do
        total = total + 1
        if known[spell] or r.src == "a" then n = n + 1 end
      end
      local target = Core.Char().targets[line] or 300
      local ok, plan = pcall(Core.Plan, line, target)
      out[#out + 1] = { line = line, name = Data.professions[line].name, rank = s.rank, max = s.max,
                        known = n, total = total, target = target, cost = ok and plan and plan.total or nil,
                        est = ok and plan and plan.estimated or nil }
    end
  end
  return out
end

-- Window ----------------------------------------------------------------------------
local W, H, ROW_H = 600, 520, 18
local frame, title, content, scroll, back, prevB, nextB, hideKnown, countText
local state = { view = "overview", line = nil, hideKnown = false }
local rows, cards = {}, {}

local function rowTip(self)
  local d = self.data
  if not d then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(d.name)
  GameTooltip:AddLine(d.known and "|cff40ff40You know it.|r" or "|cffff8040Not known yet.|r")
  GameTooltip:AddDoubleLine("Learn at skill", tostring(d.learn), 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine("From", d.source, 1, 0.82, 0, 1, 1, 1)
  local r = d.r
  for i = 1, #(r.r or {}), 2 do
    local p = Core.Price(r.r[i])
    GameTooltip:AddDoubleLine("  " .. r.r[i + 1] .. " " .. UI.ItemName(r.r[i]), p and UI.Money(p * r.r[i + 1]) or "no price",
      1, 1, 1, 1, 1, 1)
  end
  GameTooltip:AddDoubleLine("One craft", d.cost and ((d.est and "~" or "") .. UI.Money(d.cost)) or "no price", 1, 0.82, 0, 1, 1, 1)
  if not d.known and r.src ~= "a" and not r.spec and r.src ~= "x" then
    GameTooltip:AddLine("Click: waypoint to where you learn it.", 0.6, 0.6, 0.6, true)
  end
  GameTooltip:Show()
end

-- A click on a recipe with no place must not leave an earlier click's arrow up (it would
-- look like it points to this recipe): the arrow this window set is cleared; any other
-- arrow (the route's, TomTom's) is left alone and the chat line says where it still points.
local ourArrow -- the SkillRoute arrow target this window set last
local function rowClick(self)
  local d = self.data
  if not d then return end
  local loc = Book.SourcePlace(state.line, d.spell)
  local A = ns.Arrow
  if loc then
    Core.Waypoint(loc, loc.npc or d.name)
    ourArrow = A and A.Target() or nil
    return
  end
  local msg = ("no place known to learn %s (%s)."):format(d.name, d.source)
  local t = A and A.Target()
  if t and t == ourArrow then
    A.Clear()
    msg = msg .. (" Arrow to %s cleared."):format(t.title)
  elseif t then
    msg = msg .. (" The arrow still points to %s, set elsewhere."):format(t.title)
  end
  ourArrow = nil
  print("|cff33ccffSkillRoute:|r " .. msg)
end

local function getRow(i)
  local r = rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, content)
  r:SetHeight(ROW_H)
  r:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * ROW_H)
  r:SetPoint("RIGHT", content, "RIGHT", 0, 0)
  r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.08)
  r.learn = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.learn:SetPoint("LEFT", 4, 0); r.learn:SetWidth(30); r.learn:SetJustifyH("RIGHT")
  r.cost = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.cost:SetPoint("RIGHT", -4, 0); r.cost:SetWidth(90); r.cost:SetJustifyH("RIGHT")
  r.src = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  r.src:SetPoint("RIGHT", r.cost, "LEFT", -8, 0); r.src:SetWidth(170); r.src:SetJustifyH("LEFT")
  if r.src.SetWordWrap then r.src:SetWordWrap(false) end
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  r.name:SetPoint("LEFT", r.learn, "RIGHT", 10, 0); r.name:SetPoint("RIGHT", r.src, "LEFT", -8, 0); r.name:SetJustifyH("LEFT")
  if r.name.SetWordWrap then r.name:SetWordWrap(false) end
  r:SetScript("OnEnter", rowTip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnClick", rowClick)
  rows[i] = r
  return r
end

local function showRecipes()
  local list = Book.Recipes(state.line)
  local n, known = 0, 0
  for _, d in ipairs(list) do
    if d.known then known = known + 1 end
    if not (state.hideKnown and d.known) then
      n = n + 1
      local r = getRow(n)
      r.data = d
      r.learn:SetText(tostring(d.learn))
      r.name:SetText(d.name)
      if d.known then r.name:SetTextColor(1, 1, 1) else r.name:SetTextColor(0.6, 0.6, 0.6) end
      r.src:SetText(d.short)
      r.cost:SetText(d.cost and ((d.est and "~" or "") .. UI.Money(d.cost)) or "|cff808080no price|r")
      r:Show()
    end
  end
  for i = n + 1, #rows do rows[i]:Hide(); rows[i].data = nil end
  content:SetHeight(math.max(1, n * ROW_H))
  title:SetText("Recipes: " .. Data.professions[state.line].name)
  countText:SetText(("%d of %d known"):format(known, #list))
  return n
end

local CARD_W, CARD_H = 272, 128
local function getCard(i)
  local c = cards[i]
  if c then return c end
  c = CreateFrame("Button", nil, content)
  c:SetSize(CARD_W, CARD_H)
  c:SetPoint("TOPLEFT", content, "TOPLEFT", ((i - 1) % 2) * (CARD_W + 8), -math.floor((i - 1) / 2) * (CARD_H + 8))
  c.art = c:CreateTexture(nil, "BORDER", nil, -1)
  c.art:SetPoint("TOPLEFT", 3, -3); c.art:SetPoint("BOTTOMRIGHT", -3, 3)
  c.name = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  c.name:SetPoint("TOPLEFT", 12, -10)
  c.bar = ns.Look.SkillBar(c, CARD_W - 24, 16)
  c.bar:SetPoint("TOPLEFT", 12, -36)
  c.cost = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  c.cost:SetPoint("TOPLEFT", 12, -62); c.cost:SetPoint("RIGHT", -12, 0); c.cost:SetJustifyH("LEFT")
  c.known = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  c.known:SetPoint("TOPLEFT", 12, -82)
  c.recipes = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
  c.recipes:SetSize(80, 20); c.recipes:SetPoint("BOTTOMRIGHT", -10, 8); c.recipes:SetText("Recipes")
  c.recipes:SetScript("OnClick", function() Book.Open("recipes", c.line) end)
  c.route = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
  c.route:SetSize(70, 20); c.route:SetPoint("RIGHT", c.recipes, "LEFT", -4, 0); c.route:SetText("Route")
  c.route:SetScript("OnClick", function() UI.Toggle(c.line) end)
  c:SetScript("OnClick", function() UI.Toggle(c.line) end)
  cards[i] = c
  return c
end

local function showOverview()
  local list = Book.Overview()
  for i, d in ipairs(list) do
    local c = getCard(i)
    c.line = d.line
    ns.Look.Card(c, d.line); ns.Look.ShowCard(c, true)
    ns.Look.HeaderArt(c.art, d.line, CARD_W - 6, CARD_H - 6)
    c.name:SetText(d.name)
    c.bar:Set(d.line, d.rank, d.max)
    if d.rank >= d.target then c.cost:SetText(("|cff40ff40At %d: done.|r"):format(d.target))
    else c.cost:SetText(("Route to %d: "):format(d.target) .. (d.cost and ((d.est and "~" or "") .. UI.Money(d.cost)) or "|cff808080no price|r")) end
    c.known:SetText(("%d of %d recipes known"):format(d.known, d.total))
    c:Show()
  end
  for i = #list + 1, #cards do cards[i]:Hide() end
  content:SetHeight(math.max(1, math.ceil(#list / 2) * (CARD_H + 8)))
  title:SetText("Your professions")
  countText:SetText(#list == 0 and "No crafting profession yet." or "")
  return #list
end

function Book.Refresh()
  if not (frame and frame:IsShown()) then return end
  local overview = state.view == "overview"
  for _, r in ipairs(rows) do if overview then r:Hide() end end
  for _, c in ipairs(cards) do if not overview then c:Hide() end end
  for _, b in ipairs({ back, prevB, nextB, hideKnown }) do if overview then b:Hide() else b:Show() end end
  if scroll.SetVerticalScroll then scroll:SetVerticalScroll(0) end
  if overview then return showOverview() end
  return showRecipes()
end

local function cycle(d)
  local lines = Book.Lines()
  local idx = 1
  for i, l in ipairs(lines) do if l == state.line then idx = i end end
  state.line = lines[(idx - 1 + d) % #lines + 1]
  Book.Refresh()
end

local function build()
  frame = CreateFrame("Frame", "SkillRouteBook", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(W, H)
  UI.Draggable(frame, "bookPos", "CENTER", -40, 20)
  frame:SetClampedToScreen(true)
  UI.Window(frame)
  frame:SetScript("OnShow", function(self) self:Raise(); Book.Refresh() end)
  tinsert(UISpecialFrames, "SkillRouteBook") -- Escape closes it
  ns.Look.Inset(frame)
  title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOP", 0, -5)
  back = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  back:SetSize(90, 22); back:SetPoint("TOPLEFT", 12, -30); back:SetText("< Overview")
  back:SetScript("OnClick", function() Book.Open("overview") end)
  prevB = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  prevB:SetSize(24, 22); prevB:SetPoint("LEFT", back, "RIGHT", 8, 0); prevB:SetText("<")
  prevB:SetScript("OnClick", function() cycle(-1) end)
  nextB = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  nextB:SetSize(24, 22); nextB:SetPoint("LEFT", prevB, "RIGHT", 4, 0); nextB:SetText(">")
  nextB:SetScript("OnClick", function() cycle(1) end)
  hideKnown = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
  hideKnown:SetSize(22, 22); hideKnown:SetPoint("TOPRIGHT", -120, -30)
  hideKnown.label = hideKnown:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hideKnown.label:SetPoint("LEFT", hideKnown, "RIGHT", 2, 0); hideKnown.label:SetText("Not known only")
  hideKnown:SetScript("OnClick", function(self) state.hideKnown = self:GetChecked() and true or false; Book.Refresh() end)
  countText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  countText:SetPoint("BOTTOMLEFT", 14, 12)
  scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -60)
  scroll:SetPoint("BOTTOMRIGHT", -32, 32)
  content = CreateFrame("Frame", nil, scroll)
  content:SetSize(W - 44, 1)
  scroll:SetScrollChild(content)
  scroll:SetScript("OnSizeChanged", function(_, w) content:SetWidth(w) end)
  frame:Hide() -- new frames start shown; Open shows it (and refreshes via OnShow)
end

-- view: "overview" or "recipes"; line: the profession for recipes (default: the route
-- window's, else your first).
function Book.Open(view, line)
  if not frame then build() end
  state.view = view or "overview"
  if state.view == "recipes" then
    state.line = line or state.line or (UI.CurrentLine and UI.CurrentLine()) or Book.Lines()[1]
  end
  if frame:IsShown() then Book.Refresh() else frame:Show() end
end

function Book.Toggle(view, line)
  if frame and frame:IsShown() and (view or "overview") == state.view and not line then frame:Hide(); return end
  Book.Open(view, line)
end

function Book.IsShown() return frame and frame:IsShown() or false end
Book._state = state -- for the tests
