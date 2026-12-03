-- The game's own profession art for SkillRoute's windows (skill bar, card frames, the
-- profession's picture, the round icon, item frames), asked for by atlas name: nothing
-- is shipped with the addon. Anything the client lacks falls back to plain colours, and
-- /sr check lists what was found.
local _, ns = ...
local Look = {}
ns.Look = Look

-- profession -> the name used in its atlases
local KEY = { [171] = "alchemy", [164] = "blacksmithing", [333] = "enchanting", [202] = "engineering",
              [165] = "leatherworking", [197] = "tailoring", [186] = "mining", [182] = "herbalism",
              [393] = "skinning", [185] = "cooking", [129] = "firstaid", [356] = "fishing" }
local SECONDARY = { [185] = true, [129] = true, [356] = true }
Look.ICON = { [171] = "Trade_Alchemy", [164] = "Trade_BlackSmithing", [333] = "Trade_Engraving", [202] = "Trade_Engineering",
              [165] = "Trade_LeatherWorking", [197] = "Trade_Tailoring", [186] = "Trade_Mining", [182] = "Trade_Herbalism",
              [393] = "INV_Misc_Pelt_Wolf_01", [185] = "INV_Misc_Food_15", [129] = "Spell_Holy_SealOfSacrifice", [356] = "Trade_Fishing" }
for k, v in pairs(Look.ICON) do Look.ICON[k] = "Interface\\Icons\\" .. v end
Look.KEY = KEY

local CARD_BG = { 0.114, 0.090, 0.075 } -- the cards' own dark brown, under their art
Look.CARD_BG = CARD_BG

-- atlas -> { file, l, r, t, b, w, h } or false (cached)
local cache = {}
local function atlas(name)
  if cache[name] ~= nil then return cache[name] end
  local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)
  local file = info and (info.file or info.filename)
  cache[name] = (info and file and info.leftTexCoord) and {
    file = file, l = info.leftTexCoord, r = info.rightTexCoord, t = info.topTexCoord, b = info.bottomTexCoord,
    w = info.width or 1, h = info.height or 1 } or false
  return cache[name]
end
Look.Atlas = atlas

-- part of an atlas: fractions (0-1) of its own box
local function sub(tex, a, x0, x1, y0, y1)
  tex:SetTexture(a.file)
  tex:SetTexCoord(a.l + (a.r - a.l) * x0, a.l + (a.r - a.l) * x1, a.t + (a.b - a.t) * y0, a.t + (a.b - a.t) * y1)
end

-- the whole atlas, cropped (not stretched) to fill w x h
function Look.Cover(tex, name, w, h)
  local a = atlas(name)
  if not a or w <= 0 or h <= 0 then return false end
  local ar, want = a.w / a.h, w / h
  if want > ar then -- wider than the art: crop the top (the drawing sits low)
    local keep = ar / want
    sub(tex, a, 0, 1, 1 - keep, 1)
  else
    local keep = want / ar
    sub(tex, a, 1 - keep, 1, 0, 1) -- the art sits on the right: keep that side
  end
  return true
end

-- A card: the overview card's gold-brown frame drawn round any size, plain inside.
-- edge: how much of the art (fraction of its height) is the frame
local partsOf = setmetatable({}, { __mode = "k" }) -- frame -> its card textures
-- owner: whose textures they are (default the frame itself). A window's own text sits on
-- the window, so its cards are drawn by the window too, round a plain anchor frame:
-- a child frame's textures would cover the window's text.
local function card(frame, line, owner)
  local o = owner or frame
  local name = "profession-overview-card-" .. (KEY[line] or "tailoring") .. "-c60"
  local a = atlas(name) or atlas("profession-overview-card-tailoring-c60") or atlas("profession-overview-card-c60")
  local P = partsOf[frame]
  if not P then P = {}; partsOf[frame] = P end
  if not P.bg then
    P.bg = o:CreateTexture(nil, "BORDER", nil, -3) -- over the window's background, under the art
    P.bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3); P.bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -3, 3)
  end
  P.bg:SetColorTexture(CARD_BG[1], CARD_BG[2], CARD_BG[3], 0.96)
  if not a then -- no art: a thin gold-brown line round it
    for _, k in ipairs({ "t", "b", "l", "r" }) do
      if not P[k] then P[k] = o:CreateTexture(nil, "BORDER", nil, 2) end
      P[k]:SetColorTexture(0.54, 0.42, 0.23, 1)
      P[k]:ClearAllPoints()
    end
    P.t:SetPoint("TOPLEFT", frame); P.t:SetPoint("TOPRIGHT", frame); P.t:SetHeight(1)
    P.b:SetPoint("BOTTOMLEFT", frame); P.b:SetPoint("BOTTOMRIGHT", frame); P.b:SetHeight(1)
    P.l:SetPoint("TOPLEFT", frame); P.l:SetPoint("BOTTOMLEFT", frame); P.l:SetWidth(1)
    P.r:SetPoint("TOPRIGHT", frame); P.r:SetPoint("BOTTOMRIGHT", frame); P.r:SetWidth(1)
    return false
  end
  local E = 12              -- drawn size of the frame's edge
  local fx, fy = 13 / a.w, 13 / a.h -- the edge in the art (1x atlas: 13 px)
  local parts = {
    tl = { 0, fx, 0, fy }, tr = { 1 - fx, 1, 0, fy }, bl = { 0, fx, 1 - fy, 1 }, br = { 1 - fx, 1, 1 - fy, 1 },
    t = { fx, 1 - fx, 0, fy }, b = { fx, 1 - fx, 1 - fy, 1 }, l = { 0, fx, fy, 1 - fy }, r = { 1 - fx, 1, fy, 1 - fy } }
  for k, c in pairs(parts) do
    if not P[k] then P[k] = o:CreateTexture(nil, "BORDER", nil, 2) end
    local t = P[k]
    t:ClearAllPoints()
    if t.SetVertexColor then t:SetVertexColor(1, 1, 1, 1) end
    sub(t, a, c[1], c[2], c[3], c[4])
  end
  P.tl:SetPoint("TOPLEFT", frame); P.tl:SetSize(E, E)
  P.tr:SetPoint("TOPRIGHT", frame); P.tr:SetSize(E, E)
  P.bl:SetPoint("BOTTOMLEFT", frame); P.bl:SetSize(E, E)
  P.br:SetPoint("BOTTOMRIGHT", frame); P.br:SetSize(E, E)
  P.t:SetPoint("TOPLEFT", P.tl, "TOPRIGHT"); P.t:SetPoint("BOTTOMRIGHT", P.tr, "BOTTOMLEFT")
  P.b:SetPoint("TOPLEFT", P.bl, "TOPRIGHT"); P.b:SetPoint("BOTTOMRIGHT", P.br, "BOTTOMLEFT")
  P.l:SetPoint("TOPLEFT", P.tl, "BOTTOMLEFT"); P.l:SetPoint("BOTTOMRIGHT", P.bl, "TOPRIGHT")
  P.r:SetPoint("TOPLEFT", P.tr, "BOTTOMLEFT"); P.r:SetPoint("BOTTOMRIGHT", P.br, "TOPRIGHT")
  return true
end
Look.Card = card

-- show / hide a card drawn with an owner (its textures aren't the anchor's children)
function Look.ShowCard(frame, shown)
  for _, t in pairs(partsOf[frame] or {}) do if shown then t:Show() else t:Hide() end end
end

-- The window's inset in the professions window's brown instead of the template's black
-- marble (its own texture recoloured, so nothing is layered over the list)
local INSET = { 0.17, 0.125, 0.08 }
function Look.Inset(frame)
  local bg = rawget(frame, "InsetBg") -- the template's marble (parentKey), if it has one
  local inset = rawget(frame, "Inset")
  if type(bg) ~= "table" and type(inset) == "table" then bg = rawget(inset, "Bg") end
  if not (type(bg) == "table" and bg.SetColorTexture) then
    bg = frame:CreateTexture(nil, "BACKGROUND", nil, 7)
    bg:SetPoint("TOPLEFT", 4, -24); bg:SetPoint("BOTTOMRIGHT", -4, 4)
  end
  if bg.SetHorizTile then bg:SetHorizTile(false); bg:SetVertTile(false) end
  bg:SetColorTexture(INSET[1], INSET[2], INSET[3], 1)
  return bg
end

-- The profession's picture behind a header (the wide card; secondary professions only
-- have a tall one, cropped). glow: a second texture, the same art added on top, so the
-- drawing (dark brown on brown in the game's art) shows behind a header's buttons.
local function headerArt(tex, line, w, h)
  local key = KEY[line]
  local ok = key and ((not SECONDARY[line] and Look.Cover(tex, "profession-overview-card-" .. key .. "-c60", w, h))
             or Look.Cover(tex, "profession-overview-card-generic-" .. key .. "-c60", w, h)
             or Look.Cover(tex, "profession-background-card-" .. key .. "-c60", w, h))
  if ok then tex:Show() else tex:Hide() end
  return ok
end
function Look.HeaderArt(tex, line, w, h, glow)
  local ok = headerArt(tex, line, w, h)
  if glow then
    if ok and headerArt(glow, line, w, h) then
      if glow.SetBlendMode then glow:SetBlendMode("ADD") end
      glow:SetAlpha(0.7)
    else glow:Hide() end
  end
  return ok
end

-- Skill bar: the professions window's bar, filled with the profession's own art.
-- bar:Set(line, skill, cap, target). From your skill to your rank's cap the fill shows
-- faintly (what you can reach before training, like rested XP); the scale under it marks
-- your cap in white and your target in gold.
-- The frame art is a thin line inside a 451 x 29 image (with its shadow): the line runs
-- at x 5 and 445, y 3 and 20, so the art is drawn to put that opening on the bar.
local RANK_TICKS = { 75, 150, 225, 300 }
local FR = { w = 451, h = 29, l = 6, r = 445, t = 4, b = 20 } -- the opening, inside the line
function Look.SkillBar(parent, w, h, ticks)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, h)
  local sx, sy = w / (FR.r - FR.l), h / (FR.b - FR.t) -- art pixels -> screen
  local function onOpening(tex) -- the whole art, placed so its opening is the bar
    tex:SetPoint("TOPLEFT", f, "TOPLEFT", -FR.l * sx, FR.t * sy)
    tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", (FR.w - FR.r) * sx, -(FR.h - FR.b) * sy)
  end
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  local bga = atlas("professions-skillbar-bg")
  if bga then onOpening(f.bg); sub(f.bg, bga, 0, 1, 0, 1) else f.bg:SetAllPoints(); f.bg:SetColorTexture(0, 0, 0, 0.85) end
  f.fill = f:CreateTexture(nil, "ARTWORK")
  f.fill:SetPoint("TOPLEFT"); f.fill:SetPoint("BOTTOMLEFT")
  f.reach = f:CreateTexture(nil, "ARTWORK", nil, -1) -- skill to cap: the fill, faint
  f.reach:SetPoint("TOPLEFT", f.fill, "TOPRIGHT"); f.reach:SetPoint("BOTTOMLEFT", f.fill, "BOTTOMRIGHT")
  f.reach:SetAlpha(0.35)
  f.frame = f:CreateTexture(nil, "OVERLAY", nil, 1)
  local fra = atlas("professions-skillbar-frame")
  if fra then onOpening(f.frame); sub(f.frame, fra, 0, 1, 0, 1) else f.frame:Hide() end
  f.text = f:CreateFontString(nil, "OVERLAY", h >= 18 and "GameFontHighlight" or "GameFontHighlightSmall")
  f.text:SetPoint("CENTER", 0, 0)
  f.text:SetWidth(w - 8); f.text:SetWordWrap(false)
  f.ticks = {}
  if ticks then
    for i = 1, #RANK_TICKS + 1 do -- the ranks, and the target when it isn't one of them
      f.ticks[i] = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    end
  end
  function f:Set(line, skill, cap, target, label)
    local W = w
    local key = KEY[line]
    local fa = key and atlas("skillbar_fill_flipbook_" .. key) or atlas("skillbar_fill_flipbook_defaultblue")
    local scale = math.max(300, target or 0, cap or 0)
    local pct = math.max(0, math.min(1, (skill or 0) / scale))
    local fw = math.max(1, W * pct)
    self.fill:SetWidth(fw)
    if fa then
      -- a flipbook sheet: its first frame (4 across, 34 px rows); cropped to the filled
      -- width at the art's own proportions (stretched only when wider than one frame)
      local cols = fa.w > 1000 and math.floor(fa.w / 428 + 0.5) or 1
      local rows = fa.h > 60 and math.floor(fa.h / 34 + 0.5) or 1
      local natural = h * (fa.w / cols) / (fa.h / rows)
      sub(self.fill, fa, 0, (1 / cols) * math.min(1, fw / natural), 0, 1 / rows)
      sub(self.reach, fa, 0, 1 / cols, 0, 1 / rows)
    else
      self.fill:SetColorTexture(0.25, 0.5, 0.9, 1)
      self.reach:SetColorTexture(0.25, 0.5, 0.9, 1)
    end
    if pct <= 0 then self.fill:SetAlpha(0) else self.fill:SetAlpha(1) end -- (kept: the faint part hangs off it)
    local rw = W * (math.min(cap or 0, scale) - math.min(skill or 0, scale)) / scale
    if rw >= 1 then self.reach:SetWidth(rw); self.reach:Show() else self.reach:Hide() end
    -- the scale: 75 / 150 / 225 / 300 in grey, your cap in white, your target in gold
    if #self.ticks > 0 then
      local marks = {}
      for _, v in ipairs(RANK_TICKS) do marks[#marks + 1] = v end
      local onRank = false
      for _, v in ipairs(RANK_TICKS) do if v == target then onRank = true end end
      if target and not onRank then
        -- a target between ranks takes the place of a rank label too close to it
        for k = #marks, 1, -1 do if math.abs(marks[k] - target) < 20 then table.remove(marks, k) end end
        marks[#marks + 1] = target
      end
      for i, t in ipairs(self.ticks) do
        local v = marks[i]
        if v and v <= scale then
          t:ClearAllPoints()
          local x = W * v / scale
          if v == scale then t:SetPoint("TOPRIGHT", self, "BOTTOMLEFT", x, -3) else t:SetPoint("TOP", self, "BOTTOMLEFT", x, -3) end
          t:SetText(tostring(v))
          if v == target then t:SetTextColor(1, 0.82, 0) elseif v == cap then t:SetTextColor(1, 1, 1)
          else t:SetTextColor(0.6, 0.6, 0.6) end
          t:Show()
        else t:Hide() end
      end
    end
    self.text:SetText(label or ("%s %d / %d  ·  target %d"):format((SkillRouteData.professions[line] or {}).name or "",
      skill or 0, cap or 0, target or 300))
  end
  return f
end

-- Round profession icon in the window's top-left corner, in the game's portrait ring
function Look.Portrait(frame)
  local p = CreateFrame("Frame", nil, frame)
  p:SetSize(58, 58)
  p:SetPoint("TOPLEFT", -14, 14)
  if p.SetFrameLevel and frame.GetFrameLevel then p:SetFrameLevel((frame:GetFrameLevel() or 1) + 5) end
  p.icon = p:CreateTexture(nil, "ARTWORK")
  p.icon:SetPoint("TOPLEFT", 6, -6); p.icon:SetPoint("BOTTOMRIGHT", -6, 6)
  if p.CreateMaskTexture then
    local m = p:CreateMaskTexture()
    m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    m:SetAllPoints(p.icon)
    p.icon:AddMaskTexture(m)
  end
  p.ring = p:CreateTexture(nil, "OVERLAY")
  p.ring:SetPoint("CENTER", 0, 0); p.ring:SetSize(64, 64)
  local ra = atlas("UI-Frame-Portrait")
  if ra then sub(p.ring, ra, 0, 1, 0, 1) else p.ring:Hide() end
  function p:Set(icon)
    if icon then self.icon:SetTexture(icon); self:Show() else self:Hide() end
  end
  return p
end

-- Frame round a list icon: the item's quality colour (uncommon and up), else gold
local QUALITY = { [2] = "professions-slot-frame-green", [3] = "professions-slot-frame-blue", [4] = "professions-slot-frame-epic",
                  [5] = "professions-slot-frame-legendary" }
function Look.IconFrame(parent, icon)
  local b = parent:CreateTexture(nil, "OVERLAY")
  b:SetPoint("TOPLEFT", icon, "TOPLEFT", -3, 3); b:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 3, -3)
  function b:SetItem(item)
    local q = item and ((C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(item))
                        or (GetItemInfo and select(3, GetItemInfo(item))))
    local a = atlas(QUALITY[q or 0] or "professions-slot-frame-green")
    if not a then self:Hide(); return end
    sub(self, a, 0, 1, 0, 1)
    if QUALITY[q or 0] then
      if self.SetDesaturated then self:SetDesaturated(false) end
      self:SetVertexColor(1, 1, 1, 1)
    else -- no quality colour: the same frame in gold
      if self.SetDesaturated then self:SetDesaturated(true) end
      self:SetVertexColor(1, 0.8, 0.45, 1)
    end
    self:Show()
  end
  return b
end

-- for /sr check: which of the art this client has
function Look.Report()
  local names = { "professions-skillbar-bg", "professions-skillbar-frame", "skillbar_fill_flipbook_tailoring",
                  "skillbar_fill_flipbook_defaultblue", "profession-overview-card-tailoring-c60",
                  "profession-overview-card-generic-cooking-c60", "UI-Frame-Portrait", "professions-slot-frame-green" }
  local have = 0
  local missing = {}
  for _, n in ipairs(names) do if atlas(n) then have = have + 1 else missing[#missing + 1] = n end end
  return have, #names, missing
end
