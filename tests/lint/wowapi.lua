-- wowapi.lua: turns a client's API name lists into luacheck read_globals, so luacheck's
-- "undefined variable" (W113) and "undefined field" (W143) warnings mean "this name is
-- not in the client the addon targets".
--
--   local wowapi = loadfile("tests/lint/wowapi.lua")()
--   read_globals = wowapi.read_globals("tests/lint/<client>", { "UIParent", ... })
--
-- <client>/globals.txt   top-level names that exist in the client (functions and
--                        namespace roots), one per line; "#" lines are comments
-- <client>/functions.txt callable names; "C_X.member" lines give each C_ namespace's
--                        members (other tables, such as frames, take any field)
--
-- Only names the client really has go in: a function the docs list but the client's _G
-- doesn't have is left out on purpose. The lists hold functions and namespaces only, so
-- the caller passes the non-function globals the addon uses (frames, tables, constants):
-- a plain name, or { name, fields = {...} } / { name, other_fields = true }. Members a
-- C_ namespace lacks in the list but the addon reads anyway: { "C_X", add_fields = {...} }.

local M = {}

-- Lua's own libraries: luacheck's lua51 std describes them; WoW's additions to them
-- (strsplit etc.) are top-level globals and come from globals.txt.
local LUA_STD = { string = true, math = true, table = true, coroutine = true, os = true,
    io = true, debug = true, package = true, bit = true }

local function lines(path)
    local f = assert(io.open(path, "r"), "missing API list " .. path)
    local out = {}
    for l in f:lines() do
        l = l:gsub("\r$", ""):gsub("%s+$", "")
        if l ~= "" and l:sub(1, 1) ~= "#" then out[#out + 1] = l end
    end
    f:close()
    return out
end

function M.read_globals(dir, extra)
    local top, members, order = {}, {}, {}
    for _, name in ipairs(lines(dir .. "/globals.txt")) do
        if not top[name] then top[name] = true; order[#order + 1] = name end
    end
    for _, name in ipairs(lines(dir .. "/functions.txt")) do
        local ns, member = name:match("^([%w_]+)%.([%w_]+)$")
        if ns and top[ns] and ns:match("^C_") then
            members[ns] = members[ns] or {}
            members[ns][#members[ns] + 1] = member
        end
    end
    -- luacheck form: a plain name in the list part, name = { fields = ... } for a table
    local keyed = {}
    for _, name in ipairs(order) do
        if members[name] then
            keyed[name] = { fields = members[name] }
        elseif not LUA_STD[name] then
            keyed[#keyed + 1] = name
        end
    end
    for _, e in ipairs(extra or {}) do
        if type(e) == "table" and e.add_fields then
            -- names the list hasn't got in one of its C_ namespaces
            local def = assert(keyed[e[1]], "not a C_ namespace in the list: " .. e[1])
            for _, f in ipairs(e.add_fields) do def.fields[#def.fields + 1] = f end
        elseif type(e) == "table" then
            local def = {}
            for k, v in pairs(e) do if k ~= 1 then def[k] = v end end
            keyed[e[1]] = def
        else
            keyed[#keyed + 1] = e
        end
    end
    return keyed
end

return M
