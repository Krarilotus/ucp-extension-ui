--ui/dialog.lua
-- A modal dialog with a message and up to three buttons, made of a ModalMenu and Controls.
-- It is drawn over a shown modal menu, which keeps its place; a button closes it and runs its action.

local api = api or {}
api.ui = api.ui or {}

if remote ~= nil then
  _G.api = api
end

local manager = _G.manager
if remote ~= nil then
  manager = remote.interface.manager
end

local C = api.ui.Controls

local BUTTONS = 3
local PAD, GAP, LINE, ROW = 20, 8, 18, 30
local LINES = 3
local HEIGHT = PAD + LINES * LINE + PAD + ROW + PAD

---@class Dialog
local Dialog = {}
Dialog.__index = Dialog
api.ui.Dialog = Dialog

-- A button place of the dialog; it draws and acts only while the shown dialog has a button there.
local Slot = {}
Slot.__index = Slot

function Slot:draw(x, y, width, height, hovered)
  if self.index <= #self.dialog.actions then self.button:draw(x, y, width, height, hovered) end
end

function Slot:activate()
  local action = self.dialog.actions[self.index]
  if action == nil then return end
  self.dialog.modal:close()
  if action.onClick then action.onClick() end
end

---Creates a dialog, `params.width` wide (default 600). Create it once, when the menus are made.
---@param params {width:number|nil}|nil
---@return Dialog
function Dialog:create(params)
  local width = params and params.width or 600
  local o = setmetatable({actions = {}}, Dialog)
  local group = C:createGroup()
  o.message = group:add(C:createLabel({text = "", lines = LINES, align = 1}),
    {x = PAD, y = PAD, width = width - 2 * PAD, height = LINES * LINE})
  local buttonWidth = math.floor((width - 2 * PAD - (BUTTONS - 1) * GAP) / BUTTONS)
  o.buttons = {}
  for index = 1, BUTTONS do
    local slot = setmetatable({dialog = o, index = index, button = C:createButton({text = ""})}, Slot)
    o.buttons[index] = slot.button
    group:add(slot, {x = PAD + (index - 1) * (buttonWidth + GAP), y = HEIGHT - PAD - ROW,
      width = buttonWidth, height = ROW})
  end
  local items = group:menuItems()
  local menu = api.ui.Menu:createMenu({menuID = manager.getAvailableMenuID(2190), menuItemsCount = #items})
  for _, item in ipairs(items) do menu:addMenuItem(item) end
  o.modal = api.ui.ModalMenu:createModalMenu({modalMenuID = manager.getAvailableModalMenuID(2190), menu = menu,
    width = width, height = HEIGHT, x = -1, y = -1, borderStyle = api.ui.ModalMenu.SOLID,
    onCancel = function() o:cancel() end})
  return o
end

-- Esc and a right-click answer with the button marked `cancel`, or close the dialog.
function Dialog:cancel()
  for index, action in ipairs(self.actions) do
    if action.cancel then return Slot.activate({dialog = self, index = index}) end
  end
  self.modal:close()
end

---Shows `message` (wrapped onto three lines) and `buttons`, a list of up to three
---`{text = ..., onClick = function() end, cancel = true|nil}` from left to right. Over a shown
---modal menu, the dialog is drawn over it.
---@param message string
---@param buttons table
function Dialog:show(message, buttons)
  self.message.text = message
  self.actions = buttons
  for index, button in ipairs(self.buttons) do
    button.text = buttons[index] and buttons[index].text or ""
  end
  self.modal:show()
end

---Whether the dialog is shown. It is not after a button closed it, or the game did (Esc, a right-click).
---@return boolean
function Dialog:isShown()
  return self.modal:isShown()
end

if not remote then
  return api
end
