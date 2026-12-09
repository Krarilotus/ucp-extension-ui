require("pre")

local pSwitchToMenuView = core.exposeCode(core.AOBScan("55 8B 6C 24 08 83 FD 17"), 3, 1)
local _, pThis = utils.AOBExtract("A3 I( ? ? ? ? ) 89 5C 24 1C")

---@type luajit
local luajit = modules.luajit

---@type LuaJITState
local state

local manager = require("manager")
manager.initialize()

local patches = require("patches")

---@class Module_UI
local ui = {}

local function initialize(options)
  local options = options or {
    headers = 'latest',
  }
  local state = luajit:createState({
    name = "ui",
    requireHandler = function(self, path)
      local handle, err = io.open(string.format("ucp/modules/ui/%s.lua", path))
      if not handle then
        handle, err = io.open(string.format("ucp/modules/ui/%s/init.lua", path))
      end
    
      if not handle then
        error( err)
      end
    
      local contents = handle:read("*all")
      handle:close()

      return contents
    end,
    globals = {},
    interface = {
      env = _ENV,
      extra = {
        manager = manager,
        -- Window message chain for typing into fields, registered at the first focus.
        winProc = function()
          local chain = modules.winProcHandler:cinterface()
          return {RegisterProc = chain.RegisterProc, CallNextProc = chain.CallNextProc}
        end,
      }
    }
  })

  state:importHeaderFile(string.format("ucp/modules/ui/ui/headers/%s/ui.h", options.headers))
  state:executeString([[ui = require("ui")]])

  state:registerRequireHandler(function(self, path)
    local err2
    local handle, err1 = io.open(string.format("%s.lua", path))
    if not handle then
      handle, err2 = io.open(string.format("%s/init.lua", path))
    end
  
    if not handle then
      error( string.format("%s\n%s", err1, err2))
    end
  
    local contents = handle:read("*all")
    handle:close()

    return contents
  end)

  return state
end

function ui:enable()

  state = initialize()

  patches.setButtonPropertiesPatch()
end

function ui:disable()

end


function ui:registerMenu(menuAddress, preferredID)
  return manager.registerMenu(menuAddress, preferredID)
end

function ui:switchToMenu(menuID, delay)
  pSwitchToMenuView(pThis, menuID or 41, delay or 0)
end

local _, mmc1 = utils.AOBExtract("B9 I( ? ? ? ? ) E8 ? ? ? ? 5E 5B E9 ? ? ? ?")
local _, mmc2 = utils.AOBExtract("B9 I(? ? ? ?) E8 ? ? ? ? B9 ? ? ? ? 89 ? ? ? ? ? 89 ? ? ? ? ? 89 ? ? ? ? ?")
local _, mmc3 = utils.AOBExtract("B9 I( ? ? ? ? ) E8 ? ? ? ? B9 ? ? ? ? E8 ? ? ? ? 8B ? ? ? ? ? 8B ? ? ? ? ? A1 ? ? ? ?")
local mmcNonpersistent = mmc1
local mmcPersistent = mmc2
local _activateModalDialog = core.exposeCode(core.AOBScan("53 55 33 ED 39 6C 24 10"), 3, 1)

function ui:activateModalMenu(menuID, slot, delay)
  if slot == 1 then
    _activateModalDialog(mmcNonpersistent, menuID or -1, delay or 0)
  else
    _activateModalDialog(mmcPersistent, menuID or -1, delay or 0)
  end
end

function ui:createMenuFromFile(path, convert, cleanup)
  return state:executeFile(path, convert, cleanup)
end

function ui:registerEventHandler(key, func)
  state:registerEventHandler(key, func)
end

function ui:sendEvent(key, obj)
  state:sendEvent(key, obj)
end

function ui:registerRequireHandler(func)
  state:registerRequireHandler(func)
end

---@return LuaJITState
function ui:getState()
  return state
end

-- The locale file of each game language.
local LOCALES = { english = "en", american = "en", german = "de", french = "fr", italian = "it", spanish = "es",
  polish = "pl" }
local texts = {}

local function readTexts(module, code, prefix)
  local result = {}
  local file = io.open(string.format("ucp/modules/%s/locale/%s.yml", module, code), "rb")
  if file == nil then return result end
  local ok, parsed = pcall(yaml.eval, file:read("a"))
  file:close()
  if not ok or type(parsed) ~= "table" then
    log(WARNING, string.format("%s: locale/%s.yml can't be read: %s", module, code, tostring(parsed)))
    return result
  end
  for key, text in pairs(parsed) do
    if type(key) == "string" and key:sub(1, #prefix) == prefix then result[key:sub(#prefix + 1)] = tostring(text) end
  end
  return result
end

---The in-game texts of module `module`: the keys of its `locale/<language>.yml` that start with `prefix`,
---without the prefix, in the game language. A key that language's file lacks has its English text.
---@param module string
---@param prefix string|nil
---@return table<string, string>
function ui:texts(module, prefix)
  prefix = prefix or ""
  local cacheKey = module .. "\n" .. prefix
  if texts[cacheKey] ~= nil then return texts[cacheKey] end
  local result = readTexts(module, "en", prefix)
  -- nil until the game has started
  local language = data.version.getGameLanguage()
  local code = language and LOCALES[language:lower()]
  if code ~= nil and code ~= "en" then
    for key, text in pairs(readTexts(module, code, prefix)) do result[key] = text end
  end
  if language ~= nil then texts[cacheKey] = result end
  return result
end

function ui:access()
  return {
    game = require("ui.game"),
    api = require("ui.menu"),
    manager = manager,
  }
end

--- Bad idea for now:
-- ---Creates a basic UI state from scratch
-- ---Only useful if you don't want to use the global UI state of this module
-- ---@return LuaJITState
-- function ui:createState()
--   return initialize()
-- end


return ui, {
  proxy = {
    ignored = {
      "getState",
      "createState",
      "createMenuFromFile",
      "registerMenu",
      "access",
      "texts",
    }
  }
}