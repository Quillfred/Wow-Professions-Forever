-- SkillRouteAPI waypoints. Lets another addon point SkillRoute's arrow
-- somewhere, the same way a click on a vendor or trainer name in SkillRoute does (TomTom if
-- it's installed, else SkillRoute's arrow with its fastest-route line and the game's map
-- pin). The read-only answers are in Core.lua. The version stays 1: Forever Sniper accepts
-- only version 1, so new functions are found by checking they exist.
--
--   if SkillRouteAPI and SkillRouteAPI.WaypointNPC then
--     local how, why = SkillRouteAPI.WaypointNPC("Kendor Kabonka")
--   end
--
-- Every function returns nil plus a reason instead of raising an error, so a caller never
-- breaks because of SkillRoute.
local _, ns = ...
local Core = ns.Core

local API = SkillRouteAPI

-- A title shown on the arrow: plain text only (no escape codes from the caller), kept short.
local function cleanTitle(t)
  if type(t) ~= "string" then return nil end
  t = t:gsub("|", "/"):gsub("[%c]", " ")
  if #t > 60 then t = t:sub(1, 57) .. "..." end
  return t ~= "" and t or nil
end

-- NPC ids SkillRoute's data has for a name or an id.
local function npcIds(who)
  if type(who) == "number" then
    return SkillRouteData.npcs and SkillRouteData.npcs[who] and { who } or {}
  end
  if type(who) == "string" and who ~= "" then return Core.NPCsNamed(who) end
  return {}
end

-- Does SkillRoute know where this NPC (name or NPC id) is, for your faction?
function API.KnowsNPC(who)
  local ok, loc = pcall(function() return Core.NearestNPC(npcIds(who)) end)
  return ok and loc ~= nil
end

-- Point at the nearest NPC with this name (or this NPC id) that deals with your faction:
-- exactly what clicking a vendor's name in SkillRoute does. title: optional arrow title
-- (default: the NPC's name).
-- Returns "arrow", "pin" or "tomtom" (what showed the way), or nil and a reason:
-- "unknown npc" (not in SkillRoute's data, or none for your faction), "no coordinates",
-- or "error: ..." (a SkillRoute fault; nothing was changed for the caller).
function API.WaypointNPC(who, title)
  local ok, how, why = pcall(function()
    local loc = Core.NearestNPC(npcIds(who))
    if not loc then return nil, "unknown npc" end
    local how = Core.Waypoint(loc, cleanTitle(title))
    if not how then return nil, "no coordinates" end
    return how
  end)
  if not ok then return nil, "error: " .. tostring(how) end
  return how, why
end

-- Point at a spot on a map: uiMapID (the game's map id, e.g. from C_Map.GetBestMapForUnit),
-- x and y from 0 to 1 (as C_Map positions), and a title. Same returns as WaypointNPC.
function API.WaypointMap(uiMapID, x, y, title)
  if type(uiMapID) ~= "number" or type(x) ~= "number" or type(y) ~= "number"
     or x ~= x or y ~= y or x < 0 or x > 1 or y < 0 or y > 1 then
    return nil, "bad position"
  end
  local ok, how = pcall(Core.Waypoint, { ui = uiMapID, x = x * 100, y = y * 100 }, cleanTitle(title) or "Waypoint")
  if not ok then return nil, "error: " .. tostring(how) end
  if not how then return nil, "no coordinates" end
  return how
end

-- Take SkillRoute's arrow down (TomTom waypoints and the game's map pin are left alone).
function API.ClearWaypoint()
  if ns.Arrow then pcall(ns.Arrow.Clear) end
end
