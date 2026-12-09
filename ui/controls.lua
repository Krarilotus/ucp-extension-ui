--ui/controls.lua
-- Controls drawn with the game's own button, list and scrollbar renderers.
-- A ControlGroup is one native interaction group: its members share one
-- action and one render callback, and the scrollbars of its panes follow them.
-- Runs inside a LuaJIT state, like ui/menu.lua.

local api = api or {}
api.ui = api.ui or {}

if remote ~= nil then
  _G.api = api
end

local game = game

---@type CFFIInterface
local ffi = ffi

local Edit = require("ui/text/edit")
local Layout = require("ui/text/layout")
local Encoding = require("ui/text/encoding")

ffi.cdef[[
short __stdcall GetKeyState(int);
unsigned long __stdcall GetTickCount(void);
]]

local R = game.Rendering
local S = R.ButtonState

local FONT = 0x12
local LIST_FONT = 0x13
local TEXT, TEXT_HOVER, TEXT_OFF, CARET = 0xC2F0EB, 0xCCFAFF, 0x808080, 0xFFFFFF
local CHECK_SIZE = 13
local SCROLLBAR_WIDTH, SCROLLBAR_GAP = 18, 4
-- A focused field that is no longer drawn (its menu closed) loses the keyboard.
local FOCUS_TIMEOUT = 250
-- Ahead of the other window message handlers (-110000 and later), so typed
-- keys reach the focused field first.
local WINPROC_PRIORITY = -120000

local MENU_ITEM_GROUP_START = 0x01000000
local MENU_ITEM_GROUP_BUTTON = 0x02000003
local MENU_ITEM_SCROLLBAR = 6

---@class Controls
local Controls = {}
api.ui.Controls = Controls

-- Text -----------------------------------------------------------------------

-- A soft hyphen marks where a word may break; it isn't drawn.
local SOFT_HYPHEN = "94{"

local codepage
local function encode(text)
  if codepage == nil then
    codepage = tonumber(ffi.cast("int32_t *", R.textManager)[4])
  end
  return Encoding.display((text:gsub(SOFT_HYPHEN, "")), codepage) or "?"
end

local measures = {}
local function measure(font)
  local m = measures[font]
  if m == nil then
    m = function(encoded) return tonumber(R.getTextWidth(R.textManager, encoded, font)) end
    measures[font] = m
  end
  return m
end

-- The encoded text cut to width with "...". Cached in `slot` until text or width change.
local function fitted(slot, text, width, font)
  if slot.text ~= text or slot.width ~= width then
    slot.text, slot.width = text, width
    if R.getTextWidth then
      slot.encoded = Layout.fit(text, width, measure(font), encode)
    else
      slot.encoded = encode(text)
    end
  end
  return slot.encoded
end

local function drawText(encoded, x, y, color, font, align)
  R.renderTextToScreenConst(R.textManager, encoded, x, y, align or 0, color, font or FONT, false, 0)
end

-- Drawing ----------------------------------------------------------------------

-- Points ButtonState at a rectangle for the native renderers; returns the old values.
local function setRect(x, y, width, height, interacting)
  local ox, oy, ow, oh, oi = S.x, S.y, S.width, S.height, S.interacting
  S.x, S.y, S.width, S.height, S.interacting = x, y, width, height, interacting
  return ox, oy, ow, oh, oi
end

-- style 0 is the game's button, -1 the recessed field of its text inputs.
local function background(x, y, width, height, style, hovered)
  local ox, oy, ow, oh, oi = setRect(x, y, width, height, hovered and 1 or 0)
  R.renderButtonBackground(R.alphaAndButtonSurface, style, -1)
  setRect(ox, oy, ow, oh, oi)
end

local function outline(x, y, width, height, inset)
  R.drawBorderBox(R.pencilRenderCore, x + inset, y + inset, x + width - 1 - inset, y + height - 1 - inset,
    R.Colors.pGreyishYellow[0])
end

local function mouseInside(x, y, width, height)
  return game.Input.isMouseInsideBox(game.Input.mouseState, x, y, width, height) ~= 0
end

local function textColor(disabled, hovered)
  if disabled then return TEXT_OFF end
  return hovered and TEXT_HOVER or TEXT
end

-- A button with a centred label and, for checkboxes, a box at the left.
-- Where a button's label starts: 8 in, or after the check box when it has one. 8 stay free at the right.
local function labelLeft(height, box)
  if box == nil then return 8 end
  return math.floor((height - CHECK_SIZE) / 2) + CHECK_SIZE + 4
end

local function drawButton(control, x, y, width, height, hovered, disabled, box)
  background(x, y, width, height, disabled and -1 or 0, hovered and not disabled)
  local left = labelLeft(height, box)
  if box ~= nil then
    local inset = math.floor((height - CHECK_SIZE) / 2)
    local l, t, s = x + inset, y + inset, CHECK_SIZE
    local color = R.Colors.pGreyishYellow[0]
    R.drawColorBox(R.pencilRenderCore, l, t, l + s, t + 1, color)
    R.drawColorBox(R.pencilRenderCore, l, t + s - 1, l + s, t + s, color)
    R.drawColorBox(R.pencilRenderCore, l, t, l + 1, t + s, color)
    R.drawColorBox(R.pencilRenderCore, l + s - 1, t, l + s, t + s, color)
    if box then R.drawColorBox(R.pencilRenderCore, l + 3, t + 3, l + s - 3, t + s - 3, color) end
  end
  control.labelCache = control.labelCache or {}
  local encoded = fitted(control.labelCache, control.text, width - left - 8, FONT)
  drawText(encoded, x + left + math.floor((width - left - 8) / 2), y + math.floor((height - 16) / 2),
    textColor(disabled, hovered), FONT, 1)
end

-- Keyboard ----------------------------------------------------------------------

local WM_KEYDOWN, WM_KEYUP, WM_CHAR, WM_MOUSEWHEEL = 0x100, 0x101, 0x102, 0x20A
local WM_RBUTTONDOWN, WM_RBUTTONUP = 0x204, 0x205
local VK_TAB, VK_RETURN, VK_SHIFT, VK_CONTROL, VK_ESCAPE = 0x09, 0x0D, 0x10, 0x11, 0x1B

local keyboard = {
  focused = nil,
  -- The key that ended editing or closed a modal menu: its WM_CHAR and WM_KEYUP still follow.
  pending = nil,
  -- A right-click that closed a modal menu: its WM_RBUTTONUP still follows.
  rightUp = false,
}

local function held(vk) return ffi.C.GetKeyState(vk) < 0 end

-- Esc and a right-click go to the top modal menu with onCancel, which answers them in its next frame.
local function cancelModal(message, wparam)
  if message ~= WM_RBUTTONDOWN and not (message == WM_KEYDOWN and wparam == VK_ESCAPE) then return false end
  local modal = api.ui.ModalMenu.cancelTarget()
  if modal == nil then return false end
  modal.cancelled = true
  if message == WM_KEYDOWN then keyboard.pending = VK_ESCAPE else keyboard.rightUp = true end
  return true
end

local function handleMessage(message, wparam)
  if keyboard.pending ~= nil and (message == WM_CHAR or message == WM_KEYUP) and wparam == keyboard.pending then
    if message == WM_KEYUP then keyboard.pending = nil end
    return true
  end
  if keyboard.rightUp and message == WM_RBUTTONUP then
    keyboard.rightUp = false
    return true
  end
  local field = keyboard.focused
  if field == nil then return cancelModal(message, wparam) end
  if ffi.C.GetTickCount() - field.drawn > FOCUS_TIMEOUT then
    field:blur(true)
    return cancelModal(message, wparam)
  end
  if message == WM_CHAR then
    field:typeCharacter(wparam)
    return true
  elseif message == WM_KEYDOWN then
    field:pressKey(wparam, held(VK_SHIFT), held(VK_CONTROL))
    return true
  elseif message == WM_KEYUP then
    return true
  elseif message == WM_MOUSEWHEEL and field.numeric and mouseInside(field.x, field.y, field.width, field.height) then
    local delta = math.floor(wparam / 65536)
    if delta >= 32768 then delta = delta - 65536 end
    field:step((delta > 0 and 1 or -1) * (held(VK_SHIFT) and 10 or 1))
    return true
  end
  return cancelModal(message, wparam)
end

local CHAIN_SIGNATURE = "int32_t (__stdcall *)(int32_t, void *, uint32_t, uint32_t, int32_t)"

-- Joins winProcHandler's chain once per LuaJIT state, at the first focus or the first shown modal
-- menu with onCancel.
-- The callback stays registered: winProcHandler has no unregister.
local function joinChain()
  if keyboard.callback ~= nil then return true end
  if keyboard.unavailable then return false end
  local chain = remote ~= nil and remote.interface.winProc ~= nil and remote.interface.winProc()
  if not chain then
    keyboard.unavailable = true
    log(ERROR, "typing, Esc and right-click in ui menus: off, winProcHandler is not available in this state")
    return false
  end
  local nextProc = ffi.cast(CHAIN_SIGNATURE, chain.CallNextProc)
  local register = ffi.cast("int32_t (__stdcall *)(void *, int32_t)", chain.RegisterProc)
  keyboard.nextProc = nextProc
  keyboard.callback = ffi.cast(CHAIN_SIGNATURE, function(priority, hwnd, message, wparam, lparam)
    local ok, consumed = pcall(handleMessage, message, wparam)
    if not ok then
      log(ERROR, string.format("typing, Esc and right-click in ui menus: %s", tostring(consumed)))
      keyboard.focused, keyboard.pending = nil, nil
    elseif consumed then
      return 0
    end
    return nextProc(priority, hwnd, message, wparam, lparam)
  end)
  if register(keyboard.callback, WINPROC_PRIORITY) == -2147483648 then
    keyboard.unavailable = true
    log(ERROR, "typing, Esc and right-click in ui menus: off, winProcHandler refused the registration")
    return false
  end
  return true
end

---Takes Esc and right-clicks for modal menus with onCancel (ModalMenu). Call it in a LuaJIT state.
function Controls:listen()
  return joinChain()
end

-- Group ---------------------------------------------------------------------------

-- Activation shared by group members and pane targets: a click elsewhere ends editing.
local function activate(control)
  if keyboard.focused ~= nil and keyboard.focused ~= control and not control.container then
    keyboard.focused:blur(true)
  end
  if not control.disabled then control:activate() end
end

local function protected(control, method, ...)
  if control.failed then return end
  local ok, err = pcall(method, control, ...)
  if not ok then
    control.failed = true
    log(ERROR, string.format("a control failed and is off: %s", tostring(err)))
  end
end

---@class ControlGroup
local ControlGroup = {}
ControlGroup.__index = ControlGroup

---Creates one native interaction group. Add controls, then pass `group:menuItems()` to a Menu.
---@return ControlGroup
function Controls:createGroup()
  local o = setmetatable({members = {}, items = {}, scrollbars = {}, fields = {}}, ControlGroup)
  o.pAction = ffi.cast("void (__cdecl *)(int)", function(parameter)
    local control = o.members[parameter]
    if control ~= nil then protected(control, activate) end
  end)
  o.pRender = ffi.cast("void (__cdecl *)(int)", function(parameter)
    local control = o.members[parameter]
    if control ~= nil then
      protected(control, control.draw, S.x, S.y, S.width, S.height, S.interacting ~= 0)
    end
  end)
  registerObject(o)
  return o
end

---@class ControlRect
---@field x number relative to the menu
---@field y number
---@field width number
---@field height number

---Adds a control as a member of this group at `rect`. A scroll pane or list
---also gets the native scrollbar at its right edge.
---@param control table
---@param rect ControlRect
function ControlGroup:add(control, rect)
  control.group = self
  local width = rect.width
  if control.container then
    width = width - SCROLLBAR_WIDTH - SCROLLBAR_GAP
    if R.renderScrollbar ~= nil then
      self.scrollbars[#self.scrollbars + 1] = {
        menuItemType = MENU_ITEM_SCROLLBAR,
        position = {position = {x = rect.x + rect.width - SCROLLBAR_WIDTH, y = rect.y}},
        itemWidth = SCROLLBAR_WIDTH,
        itemHeight = rect.height,
        menuItemActionHandler = {scrollbar = control.pScroll},
        callbackParameter = {parameter = 0},
        menuItemRenderFunction = {scrollbar = R.renderScrollbar},
        -- As on the game's Save/Load list.
        firstItemTypeData = {itemsToSkip = 20},
        menuItemRenderFunctionType = 4,
      }
    end
  end
  if control.numeric ~= nil then self.fields[#self.fields + 1] = control end
  self.members[#self.members + 1] = control
  -- The game calls each item's own action and render. Its Menu constructor copies the group's into
  -- the items, but Menu:addMenuItem and insertMenuItem add them after it.
  self.items[#self.items + 1] = {
    menuItemType = MENU_ITEM_GROUP_BUTTON,
    menuItemRenderFunctionType = 1,
    position = {position = {x = rect.x, y = rect.y}},
    itemWidth = width,
    itemHeight = rect.height,
    menuItemActionHandler = {simple = self.pAction},
    callbackParameter = {parameter = #self.members},
    menuItemRenderFunction = {simple = self.pRender},
  }
  return control
end

---The menu items of this group, in order, for `Menu:addMenuItem`. The caller adds
---them to a menu created with `menuItemsCount` of at least `#items`.
---@return table
function ControlGroup:menuItems()
  local items = {{
    menuItemType = MENU_ITEM_GROUP_START,
    menuItemActionHandler = {simple = self.pAction},
    menuItemRenderFunction = {simple = self.pRender},
  }}
  for _, item in ipairs(self.items) do items[#items + 1] = item end
  for _, item in ipairs(self.scrollbars) do items[#items + 1] = item end
  return items
end

---Shows `text` on this group's info line in the next frame. Call it while drawing.
function ControlGroup:showInfo(text)
  self.info = text
end

local function hover(control, hovered)
  if hovered and control.info ~= nil and control.group ~= nil then control.group.info = control.info end
end

-- Row ----------------------------------------------------------------------------

-- Controls side by side, each as wide as its label plus the button padding (and a checkbox's box),
-- sharing the spare width; equally wide when the labels don't fit. Laid out when drawn, when the
-- game measures text, and again when a label changes.
local Row = {}
Row.__index = Row

function Row:draw(x, y, width, height, hovered)
  local count = #self.controls
  local changed = self.width ~= width
  for i, control in ipairs(self.controls) do
    if self.texts[i] ~= control.text then self.texts[i], changed = control.text, true end
  end
  if changed then
    local widths, total = {}, (count - 1) * self.gap
    for i, control in ipairs(self.controls) do
      -- a checkbox (it has `checked`) draws its box ahead of the label, unless it shows a picture
      local box = (control.picture == nil and control.checked ~= nil) or nil
      widths[i] = R.getTextWidth and measure(FONT)(encode(control.text)) + labelLeft(height, box) + 10 or 0
      total = total + widths[i]
    end
    for i = 1, count do
      widths[i] = total <= width and widths[i] + math.floor((width - total) / count)
        or math.floor((width - (count - 1) * self.gap) / count)
    end
    self.width, self.widths = width, widths
  end
  local left = x
  for i, control in ipairs(self.controls) do
    local w = self.widths[i]
    self.rects[i] = {left, y, w, height}
    if self.captions[i] ~= nil then drawText(encode(self.captions[i]), left, y - 18, TEXT_OFF, FONT) end
    protected(control, control.draw, left, y, w, height, hovered and mouseInside(left, y, w, height))
    left = left + w + self.gap
  end
end

function Row:activate()
  for i, control in ipairs(self.controls) do
    local r = self.rects[i]
    if r ~= nil and mouseInside(r[1], r[2], r[3], r[4]) then return protected(control, activate) end
  end
end

---Adds `controls` side by side in `rect` as one member (see Row), `params.gap` apart (default 4),
---with `params.captions[i]` drawn dim above control i.
---@param controls table
---@param rect ControlRect
---@param params {gap:number|nil, captions:table|nil}|nil
function ControlGroup:addRow(controls, rect, params)
  for _, control in ipairs(controls) do control.group = self end
  return self:add(setmetatable({controls = controls, gap = params and params.gap or 4,
    captions = params and params.captions or {}, rects = {}, texts = {}}, Row), rect)
end

-- Checkbox ------------------------------------------------------------------------

---@class Checkbox
---@field text string
---@field checked boolean
---@field disabled boolean
---@field info string|nil
---@field onChange fun(checked:boolean)|nil
---@field picture (fun(x:number, y:number, width:number, height:number))|nil
local Checkbox = {}
Checkbox.__index = Checkbox

---@param params {text:string, checked:boolean|nil, disabled:boolean|nil, info:string|nil, picture:(fun(x:number, y:number, width:number, height:number))|nil, onChange:fun(checked:boolean)|nil}
---@return Checkbox
function Controls:createCheckbox(params)
  return setmetatable({text = params.text or "", checked = params.checked == true,
    disabled = params.disabled == true, info = params.info, picture = params.picture,
    onChange = params.onChange}, Checkbox)
end

function Checkbox:draw(x, y, width, height, hovered)
  if self.picture ~= nil then
    self.picture(x, y, width, height)
    if self.checked then outline(x, y, width, height, 0) end
  else
    drawButton(self, x, y, width, height, hovered, self.disabled, self.checked)
  end
  hover(self, hovered)
end

function Checkbox:activate()
  self.checked = not self.checked
  if self.onChange then self.onChange(self.checked) end
end

-- Button --------------------------------------------------------------------------

---@class Button
---@field text string
---@field disabled boolean
---@field info string|nil
---@field onClick fun()|nil
local Button = {}
Button.__index = Button

---@param params {text:string, disabled:boolean|nil, info:string|nil, onClick:fun()|nil}
---@return Button
function Controls:createButton(params)
  return setmetatable({text = params.text or "", disabled = params.disabled == true,
    info = params.info, onClick = params.onClick}, Button)
end

function Button:draw(x, y, width, height, hovered)
  drawButton(self, x, y, width, height, hovered, self.disabled)
  hover(self, hovered)
end

function Button:activate()
  if self.onClick then self.onClick() end
end

-- Label ---------------------------------------------------------------------------

---@class Label
---@field text string
---@field lines number
---@field align number 0 left, 1 centred
local Label = {}
Label.__index = Label

local wrap

---@param params {text:string|nil, lines:number|nil, align:number|nil, dim:boolean|nil}
---@return Label
function Controls:createLabel(params)
  return setmetatable({text = params.text or "", lines = params.lines or 1, align = params.align or 0,
    dim = params.dim == true, cache = {}}, Label)
end

function Label:draw(x, y, width, height)
  local cache = self.cache
  if cache.text ~= self.text or cache.width ~= width then
    cache.text, cache.width = self.text, width
    cache.lines = R.getTextWidth and wrap(self.text, width, self.lines) or {encode(self.text)}
  end
  local left = self.align == 1 and x + math.floor(width / 2) or x
  for i, line in ipairs(cache.lines) do
    drawText(line, left, y + (i - 1) * 18, self.dim and TEXT_OFF or TEXT, FONT, self.align)
  end
end

function Label:activate() end

-- Slider --------------------------------------------------------------------------

---@class Slider
---@field value number
---@field min number
---@field max number
---@field disabled boolean
---@field info string|nil
---@field onChange fun(value:number)|nil
local Slider = {}
Slider.__index = Slider

---@param params {value:number, min:number, max:number, disabled:boolean|nil, info:string|nil, onChange:fun(value:number)|nil}
---@return Slider
function Controls:createSlider(params)
  local min, max = params.min or 0, params.max or 100
  return setmetatable({value = math.max(min, math.min(max, params.value or min)), min = min, max = max,
    disabled = params.disabled == true, info = params.info, onChange = params.onChange}, Slider)
end

function Slider:draw(x, y, width, height, hovered)
  self.x, self.y, self.width, self.height = x, y, width, height
  background(x, y, width, height, -1, false)
  local span = self.max - self.min
  local fill = span > 0 and math.floor((width - 8) * (self.value - self.min) / span) or 0
  if fill > 0 then
    local color = self.disabled and R.Colors.pBlack[0] or R.Colors.pGreyishYellow[0]
    R.drawColorBox(R.pencilRenderCore, x + 4, y + 4, x + 4 + fill, y + height - 4, color)
  end
  hover(self, hovered)
end

-- The value under the mouse: the widest share of the bar that still holds the mouse.
function Slider:activate()
  if self.x == nil then return end
  local low, high = self.min, self.max
  while low < high do
    local middle = math.floor((low + high + 1) / 2)
    local edge = math.floor((self.width - 8) * (middle - self.min) / (self.max - self.min))
    if mouseInside(self.x + 4 + edge, self.y, self.width - 4 - edge, self.height) then
      low = middle
    else
      high = middle - 1
    end
  end
  if low ~= self.value then
    self.value = low
    if self.onChange then self.onChange(low) end
  end
end

-- Choice --------------------------------------------------------------------------

---@class Choice
---@field value any
---@field options table<number, ChoiceOption>
---@field disabled boolean
---@field onChange fun(value:any)|nil
local Choice = {}
Choice.__index = Choice

---@class ChoiceOption
local ChoiceOption = {}
ChoiceOption.__index = ChoiceOption

---@param params {options:table, value:any, disabled:boolean|nil, onChange:fun(value:any)|nil}
---@return Choice
function Controls:createChoice(params)
  local choice = setmetatable({value = params.value, disabled = params.disabled == true,
    onChange = params.onChange, options = {}}, Choice)
  for i, option in ipairs(params.options) do
    choice.options[i] = setmetatable({choice = choice, text = option.text or "", value = option.value,
      info = option.info, disabled = option.disabled == true}, ChoiceOption)
  end
  return choice
end

function ChoiceOption:draw(x, y, width, height, hovered)
  drawButton(self, x, y, width, height, hovered, self.disabled or self.choice.disabled)
  if self.choice.value == self.value then
    outline(x, y, width, height, 1)
  end
  hover(self, hovered)
end

function ChoiceOption:activate()
  local choice = self.choice
  if choice.disabled or choice.value == self.value then return end
  choice.value = self.value
  if choice.onChange then choice.onChange(self.value) end
end

-- Fields --------------------------------------------------------------------------

---@class Field
---@field numeric boolean
---@field value number|nil number fields
---@field text string|nil text fields
---@field disabled boolean
---@field info string|nil
local Field = {}
Field.__index = Field

---@param params {value:number, min:number, max:number, digits:number|nil, disabled:boolean|nil, info:string|nil, onChange:fun(value:number)|nil}
---@return Field
function Controls:createNumberField(params)
  local min, max = params.min or 0, params.max or 999999
  local value = math.max(min, math.min(max, params.value or min))
  return setmetatable({numeric = true, value = value, min = min, max = max,
    limit = (params.digits or 6) + (min < 0 and 1 or 0), disabled = params.disabled == true,
    info = params.info, onChange = params.onChange, shown = {}, layout = {}}, Field)
end

---@param params {text:string|nil, limit:number|nil, disabled:boolean|nil, info:string|nil, onChange:fun(text:string)|nil}
---@return Field
function Controls:createTextField(params)
  return setmetatable({numeric = false, text = params.text or "", limit = params.limit or 120,
    disabled = params.disabled == true, info = params.info, onChange = params.onChange,
    shown = {}, layout = {}}, Field)
end

function Field:current()
  if self.numeric then return tostring(self.value) end
  return self.text
end

function Field:focused()
  return keyboard.focused == self
end

function Field:draw(x, y, width, height, hovered)
  if R.getTextWidth == nil then return end
  self.x, self.y, self.width, self.height = x, y, width, height
  local focused = keyboard.focused == self
  if focused then self.drawn = ffi.C.GetTickCount() end
  background(x, y, width, height, -1, false)
  local color = textColor(self.disabled, hovered or focused)
  local textY = y + math.floor((height - 16) / 2)
  if focused then
    local edit, cache = self.edit, self.layout
    local value = edit:value()
    if cache.value ~= value or cache.caret ~= edit.caret or cache.anchor ~= edit.anchor or cache.width ~= width then
      cache.value, cache.caret, cache.anchor, cache.width = value, edit.caret, edit.anchor, width
      cache.result = Layout.field(value, edit.caret, edit.anchor, width - 16, measure(FONT), encode)
    end
    local result = cache.result
    if result.selectionEnd then
      R.drawBorderBox(R.pencilRenderCore, x + 8 + result.selectionStart, textY,
        x + 8 + result.selectionEnd, y + height - 4, R.Colors.pGreyishYellow[0])
    end
    drawText(result.text, x + 8, textY, color, FONT)
    drawText("|", x + 8 + result.caret, textY, CARET, FONT)
    outline(x, y, width, height, 0)
    outline(x, y, width, height, 2)
  else
    drawText(fitted(self.shown, self:current(), width - 16, FONT), x + 8, textY, color, FONT)
  end
  hover(self, hovered)
end

function Field:activate()
  if keyboard.focused == self or R.getTextWidth == nil or not joinChain() then return end
  self.edit = Edit.new(self:current(), self.limit)
  self.edit:selectAll()
  self.drawn = ffi.C.GetTickCount()
  keyboard.focused = self
end

-- Ends editing; `accept` keeps the typed value, otherwise it is dropped.
function Field:blur(accept)
  if keyboard.focused ~= self then return end
  keyboard.focused = nil
  local typed = self.edit:value()
  self.edit = nil
  if accept then self:set(typed) end
end

function Field:set(typed)
  if self.numeric then
    local number = tonumber(typed)
    if number == nil then return end
    number = math.max(self.min, math.min(self.max, math.floor(number)))
    if number ~= self.value then
      self.value = number
      if self.onChange then self.onChange(number) end
    end
  elseif typed ~= self.text then
    self.text = typed
    if self.onChange then self.onChange(typed) end
  end
end

function Field:step(delta)
  if not self.numeric then return end
  self:set(tostring((tonumber(self.edit:value()) or self.value) + delta))
  self.edit = Edit.new(self:current(), self.limit)
  self.edit:move(#self.edit.chars)
end

function Field:typeCharacter(code)
  local character = Encoding.character(code)
  if character == nil then return end
  if self.numeric and not (character:match("^%d$") or (character == "-" and self.min < 0 and self.edit.caret == 0)) then
    return
  end
  self.edit:insert(character)
end

function Field:pressKey(vk, shift, ctrl)
  local edit = self.edit
  if vk == VK_RETURN or vk == VK_ESCAPE or vk == VK_TAB then
    keyboard.pending = vk
    self:blur(vk ~= VK_ESCAPE)
    if vk == VK_TAB and self.group ~= nil then self.group:focusNext(self, shift) end
  elseif vk == 0x08 then edit:delete(true)
  elseif vk == 0x2E then edit:delete(false)
  elseif vk == 0x25 then edit:move(edit.caret - 1, shift)
  elseif vk == 0x27 then edit:move(edit.caret + 1, shift)
  elseif vk == 0x24 then edit:move(0, shift)
  elseif vk == 0x23 then edit:move(#edit.chars, shift)
  elseif vk == 0x41 and ctrl then edit:selectAll()
  elseif vk == 0x26 then self:step(shift and 10 or 1)
  elseif vk == 0x28 then self:step(shift and -10 or -1)
  end
end

-- Tab moves to the next field of the group, in the order they were added.
function ControlGroup:focusNext(field, backwards)
  local count = #self.fields
  for i, f in ipairs(self.fields) do
    if f == field then
      for step = 1, count - 1 do
        local nextField = self.fields[(i - 1 + (backwards and -step or step)) % count + 1]
        if not nextField.disabled and nextField.x ~= nil then
          nextField:activate()
          return
        end
      end
      return
    end
  end
end

-- Info line -----------------------------------------------------------------------

---@class InfoLine
---@field text string shown when no control is hovered or focused
---@field lines number
local InfoLine = {}
InfoLine.__index = InfoLine

---@param params {text:string|nil, lines:number|nil}
---@return InfoLine
function Controls:createInfoLine(params)
  params = params or {}
  return setmetatable({text = params.text or "", lines = params.lines or 2, cache = {}}, InfoLine)
end

-- Wraps at spaces and soft hyphens, where it adds "-"; the last line is cut with "...".
function wrap(text, width, lines)
  local m = measure(FONT)
  local result, line = {}, nil
  for word in text:gmatch("%S+") do
    local first = true
    for part in (word .. SOFT_HYPHEN):gmatch("(.-)" .. SOFT_HYPHEN) do
      local candidate = line and (line .. (first and " " or "") .. part) or part
      if line ~= nil and #result < lines - 1 and m(encode(candidate)) > width then
        result[#result + 1] = encode(first and line or line .. "-")
        line = part
      else
        line = candidate
      end
      first = false
    end
  end
  if line ~= nil then result[#result + 1] = Layout.fit(line, width, m, encode) end
  return result
end

function InfoLine:draw(x, y, width, height)
  local group = self.group
  local focused = keyboard.focused
  local text = group.info or (focused ~= nil and focused.group == group and focused.info) or self.text
  group.info = nil
  local cache = self.cache
  if cache.text ~= text or cache.width ~= width then
    cache.text, cache.width = text, width
    cache.lines = R.getTextWidth and wrap(text, width, self.lines) or {encode(text)}
  end
  for i, line in ipairs(cache.lines) do
    drawText(line, x, y + (i - 1) * 18, TEXT, FONT)
  end
end

function InfoLine:activate() end

-- Scroll pane -----------------------------------------------------------------------

---@class ScrollPane
---@field rowCount number
---@field rowHeight number
---@field first number rows scrolled out at the top
local ScrollPane = {container = true}
ScrollPane.__index = ScrollPane

local function initPane(o, params)
  o.rowHeight = params.rowHeight or 20
  o.rowCount = params.rowCount or 0
  o.first, o.visible = 0, 0
  o.info = params.info
  o.pScroll = ffi.cast("void (__cdecl *)(int, int, int *, int *, int *)", function(_, operation, minimum, maximum, current)
    local ok, err = pcall(o.scroll, o, operation, minimum, maximum, current)
    if not ok then
      minimum[0], maximum[0], current[0] = 0, 0, 0
      log(ERROR, string.format("a scroll pane failed: %s", tostring(err)))
    end
  end)
  registerObject(o)
  return o
end

---@param params {rowHeight:number, rowCount:number|nil, renderRow:fun(pane:ScrollPane, index:number, x:number, y:number, width:number, height:number, hovered:boolean), onClick:fun(index:number)|nil, info:string|nil}
---@return ScrollPane
function Controls:createScrollPane(params)
  return initPane(setmetatable({renderRow = params.renderRow, onClick = params.onClick}, ScrollPane), params)
end

function ScrollPane:clamp()
  self.first = math.max(0, math.min(self.first, self.rowCount - self.visible))
end

function ScrollPane:scroll(operation, minimum, maximum, current)
  if operation == 2 or operation == 3 then
    self.first = tonumber(current[0])
  elseif (operation == 5 or operation == 6) and self.x ~= nil
      and mouseInside(self.x, self.y, self.width + SCROLLBAR_GAP + SCROLLBAR_WIDTH, self.height) then
    self.first = self.first + (operation == 5 and -1 or 1)
  end
  self:clamp()
  if operation == 7 then
    minimum[0], maximum[0], current[0] = 0, math.max(0, self.rowCount - self.visible), math.max(1, self.visible - 1)
  else
    minimum[0], maximum[0], current[0] = 0, math.max(0, self.rowCount - self.visible), self.first
  end
end

---Scrolls the least needed to show row `index` whole.
function ScrollPane:scrollTo(index)
  if index - 1 < self.first then
    self.first = index - 1
  elseif index > self.first + self.visible then
    self.first = index - self.visible
  end
  self:clamp()
end

function ScrollPane:draw(x, y, width, height)
  self.x, self.y, self.width, self.height = x, y, width, height
  self.visible = math.floor(height / self.rowHeight)
  self:clamp()
  self.hit, self.hitRow = nil, nil
  for i = 1, math.min(self.visible, self.rowCount - self.first) do
    local index = self.first + i
    local rowY = y + (i - 1) * self.rowHeight
    local hovered = mouseInside(x, rowY, width, self.rowHeight)
    if hovered then self.hitRow = index end
    self.renderRow(self, index, x, rowY, width, self.rowHeight, hovered)
  end
  hover(self, self.hitRow ~= nil and self.hit == nil)
end

---Draws `control` inside a row and makes it clickable. Call it from `renderRow`.
---@return boolean hovered
function ScrollPane:target(control, x, y, width, height)
  control.group = control.group or self.group
  local hovered = mouseInside(x, y, width, height)
  if hovered then self.hit = control end
  protected(control, control.draw, x, y, width, height, hovered)
  return hovered
end

function ScrollPane:activate()
  if self.hit ~= nil then
    protected(self.hit, activate)
    return
  end
  if keyboard.focused ~= nil then keyboard.focused:blur(true) end
  if self.hitRow ~= nil and self.onClick then self.onClick(self.hitRow) end
end

-- List --------------------------------------------------------------------------------

---@class List: ScrollPane
---@field rows table<number, {text:string, summary:string|nil}>
---@field selected number|nil
local List = setmetatable({}, {__index = ScrollPane})
List.__index = List

local function drawListRow(list, index, x, y, width, height, hovered)
  local row = list.rows[index]
  local selected = list.selected == index
  if R.renderTableCell ~= nil then
    local ox, oy, ow, oh, oi = setRect(x, y, width, height, 0)
    R.renderTableCell(R.pencilRenderCore, selected and 1 or 0, index - 1, 0)
    setRect(ox, oy, ow, oh, oi)
  end
  local slots = list.slots
  local slot = slots[index - list.first]
  if slot == nil then
    slot = {name = {}, summary = {}}
    slots[index - list.first] = slot
  end
  local color = (selected or hovered) and TEXT_HOVER or TEXT
  local textY = y + math.floor((height - 14) / 2)
  local available = width - 16
  local summary = row.summary
  local nameWidth = 0
  if summary ~= nil and summary ~= "" and R.getTextWidth ~= nil then
    local m = measure(LIST_FONT)
    local name = fitted(slot.name, row.text, available, LIST_FONT)
    nameWidth = m(name)
    -- The summary is cut first, the name only once the summary is gone.
    local room = available - nameWidth - 12
    if room > m("...") then
      local encoded = fitted(slot.summary, summary, room, LIST_FONT)
      drawText(encoded, x + 8 + available - m(encoded), textY, color, LIST_FONT)
    end
    drawText(name, x + 8, textY, color, LIST_FONT)
  else
    drawText(fitted(slot.name, row.text, available, LIST_FONT), x + 8, textY, color, LIST_FONT)
  end
end

---@param params {rows:table|nil, rowHeight:number|nil, selected:number|nil, onSelect:fun(index:number)|nil, info:string|nil}
---@return List
function Controls:createList(params)
  local list = setmetatable({rows = params.rows or {}, selected = params.selected,
    onSelect = params.onSelect, renderRow = drawListRow, slots = {}}, List)
  list.onClick = function(index)
    list.selected = index
    if list.onSelect then list.onSelect(index) end
  end
  return initPane(list, params)
end

function List:draw(x, y, width, height)
  self.rowCount = #self.rows
  ScrollPane.draw(self, x, y, width, height)
end

if not remote then
  return api
end
