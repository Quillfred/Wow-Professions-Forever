-- luacheck config: lint + Forever API check (tests/lint/README.md). Run from the repo root:
--   luacheck .
std = "lua51"
max_line_length = false
codes = true
exclude_files = { ".git/", "graphify-out/" }
ignore = {
    "212",        -- unused argument: handlers keep the game's full signature
    "213",        -- unused loop variable
    "42.", "43.", -- shadowing: style only
    "542",        -- empty if branch
    "581",        -- 'not (a > b)': style only
}

local wowapi = assert(loadfile("tests/lint/wowapi.lua"))()
read_globals = wowapi.read_globals("tests/lint/forever-71542", {
    -- Not in the API list (it holds functions and C_ namespaces only): frames, tables, constants.
    -- Some exist only once a Blizzard UI has loaded; the addon checks for them first.
    "ATTACHMENTS_MAX_RECEIVE", "AuctionFrame", "AuctionHouseFrame", "AuctionHouseFrameDisplayMode",
    "BANK_CONTAINER", "BankFrame", "ChatTypeInfo", "ClassTrainerFrame", "Constants", "Enum",
    "ERR_FISH_ESCAPED", "ERR_FISH_NOT_HOOKED", "GameTooltip", "ITEM_DISENCHANT_NOT_DISENCHANTABLE",
    "ITEM_QUALITY_COLORS", "ITEM_SOULBOUND", "ItemLocation", "ItemRefTooltip",
    "MapCanvasDataProviderMixin", "MapCanvasPinMixin", "Minimap", "NUM_BAG_SLOTS", "NUM_BANKBAGSLOTS",
    "ProfessionsFrame", "RaidWarningFrame", "SOUNDKIT", "ShoppingTooltip1", "ShoppingTooltip2",
    "TooltipDataProcessor", "TradeSkillFrame", "UIErrorsFrame", "UIPanelWindows", "UIParent",
    "UISpecialFrames", "UiMapPoint", "WorldMapFrame",
    -- Other addons' APIs: optional, each used only when that addon is loaded
    "Auctionator", "DataStore", "ForeverSniperAPI", "Syndicator", "TomTom", "TSM_API",
    -- The addon's own: a frame it creates by name, and the tests' namespace hook
    "SkillRouteBankButton", "SkillRouteTestNS",
    -- NOT on Forever 71542 (absent from the API list): old names read behind a nil check or as
    -- the fallback of a C_ function, so on Forever that branch never runs. Exception:
    -- Recorder.lua calls GetItemInfo without a check (disenchant log).
    -- Being confirmed in the client (hub inbox, 2026-12-20); don't add to this list.
    "GetAddOnMetadata", "GetAuctionItemLink", "GetContainerItemID", "GetContainerItemInfo",
    "GetContainerNumFreeSlots", "GetContainerNumSlots", "GetFactionInfoByID", "GetGossipText",
    "GetItemCooldown", "GetItemCount", "GetItemIcon", "GetItemInfo", "GetItemInfoInstant",
    "GetMerchantItemInfo", "GetNumSkillLines", "GetNumTrackingTypes", "GetNumTradeSkills",
    "GetSkillLineInfo", "GetSpellInfo", "GetSpellTexture", "GetTrackingInfo", "GetTrackingTexture",
    "GetTradeSkillInfo", "GetTradeSkillRecipeLink", "GetTradeSkillTools", "IsAddOnLoaded",
    "UseContainerItem",
    { "C_MerchantFrame", add_fields = { "GetNumItems" } },
    { "C_TradeSkillUI", add_fields = { "GetRecipeTools", "GetTradeSkillLine", "SetSelectedRecipeID" } },
})

-- Globals the addon writes
globals = {
    "SkillRouteAPI", "SkillRouteData", "SkillRouteDB", "SkillRouteMapPinMixin",
    "SLASH_SKILLROUTE1", "SLASH_SKILLROUTE2", "SlashCmdList",
}

-- Tests stand in for the game: they define its globals as stubs.
files["tests/"] = { ignore = { "1..", "411" } }
