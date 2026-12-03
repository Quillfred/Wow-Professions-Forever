-- Gathering loops: "Follow loop" on a Mining or Herbalism step sends you round the densest
-- 8-10 minute loop of that step's nodes in your zone (NodeLoops.lua), starting at the spot
-- nearest you. Its own arrow, apart from the NPC arrow (both can show at once, each moved
-- on its own, positions kept). One profession at a time: the one whose step you pressed it on.
local _, ns = ...
local Core = ns.Core
local L = {}
ns.Loop = L

local REACHED = 20      -- yards: at this spot, on to the next
local BEND_REACHED = 15 -- yards: at a corner of the walking path, on to the next point
local LOOKAHEAD = 3     -- gathered a spot or two further on: carry on from there
local INTERVAL = 0.1

-- state: { line, key, map, zoneName, nodeName, idx (the point the arrow points at), nstops,
--   pts = { {x, y, cont, wx, wy, stop = n (a spot) or nil (a corner of the walking path)} } }
local state
local frame, acc = nil, 0
local listeners = {}

-- The set of nodes a route step gathers: its node and the ones that count the same, as the
-- loops are keyed ("Copper Vein|Poor Copper Vein").
function L.KeyFor(st)
  if not (st and st.gather and st.name) then return nil end
  local names = { st.name }
  for _, a in ipairs(st.alt or {}) do names[#names + 1] = a end
  table.sort(names)
  return table.concat(names, "|")
end

-- the current gathering step of a profession's route
local function currentStep(line)
  local c = Core.Char()
  local ok, plan = pcall(Core.Plan, line, (c.targets and c.targets[line]) or 300)
  for _, st in ipairs(ok and plan and plan.steps or {}) do
    if st.gather then return st end
  end
end

function L.HasLoopsFor(st)
  local key = L.KeyFor(st)
  return key ~= nil and ns.NodeLoops ~= nil and ns.NodeLoops[key] ~= nil
end
function L.HasLoops(line)
  if line ~= 186 and line ~= 182 then return false end
  local key = L.KeyFor(currentStep(line))
  return key ~= nil and ns.NodeLoops ~= nil and ns.NodeLoops[key] ~= nil
end

local function decode(packed)
  local out = {}
  for i = 1, #packed, 6 do
    out[#out + 1] = { tonumber(packed:sub(i, i + 2)) / 1000, tonumber(packed:sub(i + 3, i + 5)) / 1000 }
  end
  return out
end

local function playerWorld()
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return nil end
  local x, y = pos.x, pos.y
  if pos.GetXY then x, y = pos:GetXY() end
  local cont, wx, wy = ns.Arrow._worldOf(map, x, y)
  return cont, wx, wy, map
end

local function mapName(m)
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
  return info and info.name or ("map " .. m)
end

-- Which zone's loop: yours if it has one; else on your continent, your side's zones first,
-- then the most spots a minute.
function L.PickZone(loops, here, cont)
  if here and loops[here] then return here end
  local best, bestRank, bestSpm
  for m, v in pairs(loops) do
    local c = ns.Arrow._worldOf(m, 0.5, 0.5)
    if not cont or c == cont then
      local rank = Core.ZoneRank and Core.ZoneRank(mapName(m)) or 1
      if not best or rank < bestRank or (rank == bestRank and v[2] > bestSpm) then
        best, bestRank, bestSpm = m, rank, v[2]
      end
    end
  end
  return best
end

local function worldMap() -- the loop's path and target on the world map
  if ns.MapPins and WorldMapFrame and WorldMapFrame:IsShown() then pcall(ns.MapPins.RefreshWorld) end
end
local function notify() -- the Follow loop / Stop loop buttons say what's on
  for _, f in ipairs(listeners) do pcall(f) end
  worldMap()
  if ns.Mini and ns.Mini.IsShown() then pcall(ns.Mini.Refresh) end
  if ns.Tracker and ns.Tracker.Refresh then pcall(ns.Tracker.Refresh) end
end
function L.OnChange(f) listeners[#listeners + 1] = f end

function L.Active(line) return state ~= nil and (line == nil or state.line == line) end
function L.State() return state end
function L._frame() return frame end -- (tests)

-- The arrow ------------------------------------------------------------------------------
local function S() SkillRouteDB.settings = SkillRouteDB.settings or {}; return SkillRouteDB.settings end
local function place()
  local p = S().loopArrowPos
  frame:ClearAllPoints()
  if p then frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", p[1], p[2])
  else frame:SetPoint("TOP", UIParent, "TOP", 0, -250) end -- below the NPC arrow's spot
end
local function build()
  frame = CreateFrame("Button", "SkillRouteLoopArrow", UIParent)
  frame:SetSize(110, 76)
  frame:SetMovable(true); frame:EnableMouse(true); frame:RegisterForDrag("LeftButton")
  frame:RegisterForClicks("RightButtonUp")
  frame:SetClampedToScreen(true)
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local x, y = self:GetCenter()
    if x and y then S().loopArrowPos = { math.floor(x), math.floor(y) } end
  end)
  frame:SetScript("OnClick", function(_, button)
    if button ~= "RightButton" then return end
    if IsShiftKeyDown and IsShiftKeyDown() then L.Skip() else L.Stop() end
  end)
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("SkillRoute gathering loop")
    if state then GameTooltip:AddLine(("%s, %s: %d spots, round and round"):format(state.nodeName, state.zoneName, state.nstops), 1, 1, 1, true) end
    ns.UI.Hint("Shift-right-click to skip this spot"); ns.UI.Hint("Right-click to stop the loop"); ns.UI.Hint("Drag to move")
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
  frame.arrow = frame:CreateTexture(nil, "ARTWORK")
  frame.arrow:SetSize(34, 34)
  frame.arrow:SetPoint("TOP", 0, -14)
  frame.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
  -- one colour per loop (L.Start: its resource's), not the NPC arrow's green/yellow/red
  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  frame.title:SetPoint("TOP", 0, 0)
  frame.dist = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.warn = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.warn:SetPoint("TOP", frame.dist, "BOTTOM", 0, -1)
  frame.warn:SetTextColor(1, 0.35, 0.29)
  frame.dist:SetPoint("TOP", frame.arrow, "BOTTOM", 0, -1)
  frame:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + elapsed
    if acc < INTERVAL then return end
    acc = 0
    L.Update()
  end)
  place()
  frame:Hide()
end

-- the spot (not a path corner) you're nearest to (nil: can't tell where you are)
local function nearest(pc, px, py)
  local best, bestD
  for i, p in ipairs(state.pts) do
    if p.stop and p.cont == pc then
      local d = (p.wx - px) ^ 2 + (p.wy - py) ^ 2
      if not bestD or d < bestD then best, bestD = i, d end
    end
  end
  return best
end

function L.Update()
  if not (frame and state) then return end
  local miss = ns.MapPins and ns.MapPins.TrackingMissing(state.line)
  frame.warn:SetText(miss and (miss .. " is off") or "")
  local pc, px, py, map = playerWorld()
  local facing = GetPlayerFacing and GetPlayerFacing()
  local ax = map and ns.Arrow._axes(map)
  local n = #state.pts
  if not pc or not facing or not ax then
    frame.arrow:Hide()
    frame.dist:SetText("|cff999999No position here|r")
    return
  end
  -- at this point, or a spot a few further on (you gathered ahead): on to the one after
  local spots, k = 0, 0
  while k < n and spots <= LOOKAHEAD do
    local i = (state.idx - 1 + k) % n + 1
    local p = state.pts[i]
    local r = p.stop and REACHED or BEND_REACHED
    if (k == 0 or p.stop) and p.cont == pc and (p.wx - px) ^ 2 + (p.wy - py) ^ 2 <= r * r then
      state.idx = i % n + 1
      worldMap()
      break
    end
    if p.stop then spots = spots + 1 end
    k = k + 1
  end
  local p = state.pts[state.idx]
  frame.title:SetText(("%s loop  |cffffffff%d of %d|r"):format(state.nodeName, L.NextStop(), state.nstops))
  local angle, dist = ns.Arrow.Bearing(pc, px, py, facing, p.cont, p.wx, p.wy, ax)
  if not angle then
    frame.arrow:Hide()
    frame.dist:SetText("|cffffd100On another continent|r")
    return
  end
  frame.arrow:Show()
  frame.arrow:SetRotation(angle)
  frame.dist:SetText(("%d yd%s%s"):format(math.floor(dist + 0.5), p.stop and "" or "  |cff999999around the rocks|r",
    (map ~= state.map and state.zoneName) and ("  |cff999999to " .. state.zoneName .. "|r") or ""))
end

-- Start the loop of a profession's current step: the zone you're in if it has one, starting at
-- the spot nearest you. Returns true, or false and why.
function L.Start(line)
  local st = currentStep(line)
  local key = L.KeyFor(st)
  local loops = key and ns.NodeLoops and ns.NodeLoops[key]
  if not loops then return false, "no gathering loop for this step" end
  local here = ns.MapPins and ns.MapPins.PlayerZone() or nil
  local pc, px, py = playerWorld()
  local m = L.PickZone(loops, here, pc)
  if not m then return false, "no loop for this step on this continent" end
  -- the spots in order, each followed by the corners of the walking path to the next one
  -- (where the zone's terrain is known)
  local legs = {}
  for leg in ((loops[m][3] or "") .. ","):gmatch("([^,]*),") do legs[#legs + 1] = leg end
  local pts, nstops = {}, 0
  for i, xy in ipairs(decode(loops[m][1])) do
    local cont, wx, wy = ns.Arrow._worldOf(m, xy[1], xy[2])
    if cont then
      nstops = nstops + 1
      pts[#pts + 1] = { xy[1], xy[2], cont = cont, wx = wx, wy = wy, stop = nstops }
      for _, b in ipairs(decode(legs[i] or "")) do
        local bc, bx, by = ns.Arrow._worldOf(m, b[1], b[2])
        if bc then pts[#pts + 1] = { b[1], b[2], cont = bc, wx = bx, wy = by } end
      end
    end
  end
  if nstops == 0 then return false, "the game gave no positions for this zone" end
  state = { line = line, key = key, map = m, zoneName = mapName(m), pts = pts, idx = 1, nodeName = st.name, nstops = nstops }
  state.idx = (pc and nearest(pc, px, py)) or 1
  if not frame then build() end
  -- the arrow in its resource's colour, as on the maps: green for herbs, light blue for ore
  if line == 182 then frame.arrow:SetVertexColor(0.35, 0.9, 0.3) else frame.arrow:SetVertexColor(0.4, 0.78, 1) end
  frame:Show()
  L.Update()
  notify()
  return true
end

-- the point index of the next spot (the arrow's point, or the spot its path corners lead to)
function L.NextStopIndex()
  if not state then return nil end
  local n = #state.pts
  for k = 0, n - 1 do
    local i = (state.idx - 1 + k) % n + 1
    if state.pts[i].stop then return i end
  end
end
function L.NextStop() local i = L.NextStopIndex(); return i and state.pts[i].stop end
-- point the arrow at spot number n (or its path from the one before)
function L.GoToStop(n)
  for i, p in ipairs(state.pts) do if p.stop == n then state.idx = i; return end end
end

-- on past the next spot without reaching it (blocked, taken, a mob camp)
function L.Skip()
  if not state then return end
  local i = L.NextStopIndex()
  state.idx = i % #state.pts + 1
  worldMap()
  L.Update()
end

function L.Stop()
  state = nil
  if frame then frame:Hide() end
  notify()
end

-- the button: start, or stop when it's this profession's loop that's running
function L.Toggle(line)
  if L.Active(line) then L.Stop(); return true end
  local ok, why = L.Start(line)
  if not ok then print("SkillRoute: " .. tostring(why) .. ".") end
  return ok
end
function L.ButtonText(line) return L.Active(line) and "Stop loop" or "Follow loop" end

-- the step changed (a skill-up past it): the new step's loop, in the same zone if it has one
do
  local f = CreateFrame("Frame")
  pcall(f.RegisterEvent, f, "CHAT_MSG_SKILL")
  pcall(f.RegisterEvent, f, "SKILL_LINES_CHANGED")
  f:SetScript("OnEvent", function()
    if not state then return end
    local key = L.KeyFor(currentStep(state.line))
    if key ~= state.key then
      local okCall, started = pcall(L.Start, state.line)
      if not (okCall and started) then L.Stop() end
    end
  end)
end
