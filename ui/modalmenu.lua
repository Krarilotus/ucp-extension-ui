--ui/modalmenu.lua

local api = api or {}
api.ui = api.ui or {}

if remote ~= nil then
  _G.api = api
end

local game = game

if not remote then 
  game = require("ui.game")
end

---@type CFFIInterface
local ffi = ffi
if not remote then
  ffi = modules.cffi:cffi()
end

local manager = _G.manager
if remote ~= nil then
   manager = remote.interface.manager
end

---@class ModalMenu
local ModalMenu = {}

---@type ModalMenu
api.ui.ModalMenu = ModalMenu

---@class ModalMenuParams
---@field modalMenuID number
---@field pointerToMenu number|nil
---@field menu Menu|nil
---@field width number
---@field height number
---@field x number
---@field y number
---@field pMenuModalRenderFunction number|nil
---@field menuModalRenderFunction (fun(x:number, y:number, width:number, height:number):void)|nil
---@field borderStyle number|nil
---@field backgroundColor number|nil
---@field onCancel (fun():void)|nil run on Esc or a right-click while this is the top modal menu; needs ui's render function

-- The modal menus with onCancel.
ModalMenu.cancellable = {}

-- borderStyle: the game's stone frame (0x200), which darkens what lies beneath to half, over a
-- solid fill in backgroundColor (1).
ModalMenu.SOLID = 0x201

---@param params ModalMenuParams
function ModalMenu:createModalMenu(params)
  local o = {}

  if params.modalMenuID == nil then
    error("no menu id")
  else
    o.modalMenuID = params.modalMenuID
  end

  if params.pointerToMenu == nil and params.menu == nil then
    error("no menu specified")
  else
    if o.pointerToMenu ~= nil then
      o.pointerToMenu = params.pointerToMenu  
    elseif params.menu ~= nil then
      o.pointerToMenu = params.menu.pMenu
      o.menu = params.menu -- to prevent garbage collection
    else
      error("no menu specified")
    end
  end

  if params.width == nil then
    error("no width specified")
  else
    o.width = params.width
  end

  if params.height == nil then
    error("no height specified")
  else
    o.height = params.height
  end

  -- if params.menuModalRenderFunction == nil then
  --   error("no render function specified")
  -- end
  if params.pMenuModalRenderFunction ~= nil then
    if type(params.pMenuModalRenderFunction) == "number" then
      o.pMenuModalRenderFunction = ffi.cast("void (__cdecl *)(int, int, int, int)", params.pMenuModalRenderFunction)
    else
      o.pMenuModalRenderFunction = params.pMenuModalRenderFunction
    end
  else
    local draw = params.menuModalRenderFunction or function(x, y, width, height) end
    -- Esc and a right-click are taken from the window messages and answered here, in the game's frame.
    o.menuModalRenderFunction = function(x, y, width, height)
      if o.cancelled then
        o.cancelled = false
        local ok, err = pcall(o.onCancel)
        if not ok then log(ERROR, string.format("closing the modal menu %d failed: %s", o.modalMenuID, tostring(err))) end
      end
      draw(x, y, width, height)
    end
    o.pMenuModalRenderFunction = ffi.cast("void (__cdecl *)(int, int, int, int)", o.menuModalRenderFunction)
    if params.onCancel ~= nil then
      o.onCancel = params.onCancel
      ModalMenu.cancellable[#ModalMenu.cancellable + 1] = o
    end
  end

  o.borderStyle = params.borderStyle or 512
  o.backgroundColor = params.backgroundColor or 0 -- TODO: is 0 illegal?

  o.x = params.x or -1
  o.y = params.y or -1

  o.modalMenuID = params.modalMenuID
  o.pModalMenu = ffi.new("struct MenuModal[1]", {})
  o.modalMenu = o.pModalMenu[0]

  game.UI.MenuModal(
    o.modalMenu, 
    o.modalMenuID,
    o.x,
    o.y,
    o.width,
    o.height,
    o.borderStyle,
    o.backgroundColor,
    o.pMenuModalRenderFunction,
    o.pointerToMenu
  )

  -- TODO: adjust from here to modal menus
 
  o = setmetatable(o, self)
  
  self.__index = self
  
  o:register()

  return o
end

function ModalMenu:register()
  -- This function is a dummy as creating a ModalMenu means automatically registering it as well
  registerObject(self)
end

-- The game shows one modal menu per composition; its id is at offset 0x2C, -1 for none.
local ACTIVE_MODAL = 11
local compositions

local function shown()
  compositions = compositions or {ffi.cast("int32_t *", game.UI.MenuModalComposition2),
    ffi.cast("int32_t *", game.UI.MenuModalComposition1)}
  return compositions[1][ACTIVE_MODAL], compositions[2][ACTIVE_MODAL]
end

---Shows this modal menu. Over another modal menu it goes into the game's composition 2, which is
---drawn over composition 1 and takes the input; composition 1 is kept and drawn beneath.
function ModalMenu:show()
  local top, first = shown()
  if top == self.modalMenuID or first == self.modalMenuID then return end
  local composition = first ~= -1 and game.UI.MenuModalComposition2 or game.UI.MenuModalComposition1
  game.UI.activateModalMenu(composition, self.modalMenuID, false)
  if self.onCancel ~= nil then api.ui.Controls:listen() end
end

---Closes this modal menu if it is shown, and has the screen drawn again beneath it.
function ModalMenu:close()
  local top, first = shown()
  if top == self.modalMenuID then
    game.UI.activateModalMenu(game.UI.MenuModalComposition2, -1, false)
  elseif first == self.modalMenuID then
    game.UI.activateModalMenu(game.UI.MenuModalComposition1, -1, false)
  else
    return
  end
  game.UI.redrawMenuView[0] = 1
end

---Whether this modal menu is shown.
---@return boolean
function ModalMenu:isShown()
  local top, first = shown()
  return top == self.modalMenuID or first == self.modalMenuID
end

---The shown modal menu on top, if it has onCancel; nil otherwise.
---@return ModalMenu|nil
function ModalMenu.cancelTarget()
  local top, first = shown()
  local id = top ~= -1 and top or first
  for _, modal in ipairs(ModalMenu.cancellable) do
    if modal.modalMenuID == id then return modal end
  end
end