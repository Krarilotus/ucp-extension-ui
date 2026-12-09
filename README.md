# ucp-extension-ui
Extension for the game Stronghold Crusader to provide UI features using the Unofficial Crusader Patch

## Controls

`api.ui.Controls` adds controls to menus made with `api.ui.Menu` and `api.ui.ModalMenu`. They run in a LuaJIT state, for example in a file run with `ui:createMenuFromFile`, and draw with the game's own button, list and scrollbar renderers.

A **control group** is one native interaction group: its members share one action and one render callback. Add the controls, then add the group's menu items to a menu:

```lua
local C = api.ui.Controls
local group = C:createGroup()
local keep = group:add(C:createCheckbox({text = "Tick all Castle"}), {x = 20, y = 60, width = 200, height = 30})
group:add(C:createInfoLine({text = "Pick the structures that pay."}), {x = 20, y = 400, width = 560, height = 36})

local items = group:menuItems()
local menu = api.ui.Menu:createMenu({menuID = 2050, menuItemsCount = #items})
for _, item in ipairs(items) do menu:addMenuItem(item) end
local modal = api.ui.ModalMenu:createModalMenu({modalMenuID = 2050, menu = menu, width = 600, height = 450})
```

- `group:add(control, {x, y, width, height})` places a control, relative to the menu, and returns it.
- `group:addRow(controls, {x, y, width, height}, {gap = 4, captions = {[1] = "Mission"}})` places controls side by side, each as wide as its label (a checkbox with its box) and sharing the spare width (equally wide if the labels don't fit), with dim captions above them. It lays them out when drawn, when the game measures text, and again when a label changes; use it for a choice's options or a row of checkboxes.
- `group:menuItems()` returns the group's items in order: the group start, its members, then the scrollbars of its lists and panes.
- `group:showInfo(text)` shows a text on the group's info line in the next frame; call it while drawing, for example from a row renderer.

Every control takes `disabled` (drawn dimmed, ignores clicks) and `info` (shown on the info line while it is hovered or focused). Change their fields, such as `checked` or `value`, at any time; the next frame draws them.

A missing game function turns only the controls that need it off, with one ERROR in the log.

### Button

```lua
local save = C:createButton({text = "Save draft", onClick = function() end})
```

Draws a game button with a centred label. A click calls `onClick()`.

### Label

```lua
local sentence = C:createLabel({text = "You receive 50 % of the build cost.", lines = 2})
```

Draws `text` in the game's font, wrapped at spaces and soft hyphens (U+00AD, shown as "-" where a line breaks) onto `lines` lines; the last line is cut with "...". `align = 1` centres it, `dim = true` greys it. A label takes no clicks.

### Checkbox

```lua
local box = C:createCheckbox({text = "Tick all Castle", checked = false, onChange = function(checked) end})
```

Draws a game button with a box at its left, filled while `checked`. A click toggles `checked` and calls `onChange(checked)`.

With `picture = function(x, y, width, height) end`, the checkbox draws only that picture, for example a game image with `game.Rendering.renderGM`, and the chosen option's cream outline while `checked`.

### Choice

```lua
local state = C:createChoice({
  value = "off",
  options = {{text = "No pillage", value = "off"}, {text = "Set for this mission", value = "set"}},
  onChange = function(value) end,
})
for i, option in ipairs(state.options) do
  group:add(option, {x = 20 + (i - 1) * 190, y = 100, width = 180, height = 30})
end
```

Each option is a game button. The chosen one has the cream outline. A click on another option sets `value` and calls `onChange(value)`. `disabled` works on the whole choice and on single options.

### Slider

```lua
local share = C:createSlider({value = 50, min = 0, max = 100, onChange = function(value) end})
```

Draws the recessed input field with a bar filled up to `value`. A click sets the value under the mouse and calls `onChange(value)`. Pair it with a number field for typing.

### List

```lua
local missions = C:createList({
  rows = {{text = "Door 20", summary = "Pillage set"}, {text = "Door 21"}},
  rowHeight = 20,
  onSelect = function(index) end,
})
group:add(missions, {x = 20, y = 140, width = 300, height = 200})
```

Draws the game's striped Save/Load rows, the selected row highlighted, and the game's scrollbar in the right 18 pixels. A row shows `text` on the left and `summary` on the right. When a row is too narrow, the summary is cut with "..." first, and the name only once the summary is gone. A click selects the row and calls `onSelect(index)`. The wheel over the list and the scrollbar scroll it by whole rows. Replace `rows` at any time; `list:scrollTo(index)` brings a row into view.

### Number field and text field

```lua
local share = C:createNumberField({value = 50, min = 0, max = 100, digits = 3, onChange = function(value) end})
local name = C:createTextField({text = "Reinforce", limit = 120, onChange = function(text) end})
```

Draws the game's recessed input field. A click focuses it and selects its text; the focused field has a double outline and a caret. Typing uses the game window's keyboard input, so the keyboard layout and the game's text encoding apply.

- Enter and Tab keep the typed value, Esc drops it. Tab and Shift+Tab move to the next or previous field of the group.
- Left, Right, Home and End move the caret, with Shift they select; Ctrl+A selects all; Backspace and Delete delete.
- A number field takes digits, and a minus sign when `min` is below 0. Its value is clamped to `min` and `max`. Up and Down, or the wheel over the focused field, step it by 1, with Shift by 10.
- `onChange` runs when the value changes. Clicking another control of the group keeps the typed value. A menu that closes while a field is focused calls `field:blur(true)` to keep it, or `field:blur(false)` to drop it; otherwise the field lets go of the keyboard once it is no longer drawn.

### Info line

```lua
group:add(C:createInfoLine({text = "Pick the structures that pay.", lines = 2}), {x = 20, y = 400, width = 560, height = 36})
```

Shows the `info` of the hovered control, else the `info` of the focused field, else its own `text`. Text wraps at spaces onto `lines` lines; the last line is cut with "...". It must be added to the group whose controls it describes.

### Scroll pane

```lua
local pane = C:createScrollPane({
  rowHeight = 40,
  rowCount = 9,
  renderRow = function(pane, index, x, y, width, height, hovered)
    for column = 1, 6 do
      pane:target(tiles[(index - 1) * 6 + column], x + (column - 1) * 112, y, 108, height - 4)
    end
  end,
  onClick = function(index) end,
})
group:add(pane, {x = 20, y = 60, width = 714, height = 320})
```

A pane scrolls by whole rows, like the game's lists: `renderRow` draws each row that fits whole, at screen coordinates, so nothing is clipped. `pane:target(control, x, y, width, height)` draws a control inside a row and makes it clickable; a click elsewhere in a row calls `onClick(index)`. Set `rowCount` when the content changes. The pane has the game's scrollbar in its right 18 pixels, and the wheel over the pane scrolls it.

### Dialog

```lua
local dialog = api.ui.Dialog:create({width = 600})
dialog:show("The trail has unsaved changes.", {
  {text = "Save draft", onClick = function() end},
  {text = "Close without saving", onClick = function() end},
  {text = "Back", onClick = function() end, cancel = true},
})
```

A modal menu with a message of up to three lines and up to three buttons, on a solid background. Create it once, when the menus are made. Over a shown modal menu, `show` draws it on top; the menu beneath stays drawn and, in the frontend, gets no input. A button closes the dialog and calls its `onClick`. Esc and a right-click act as the button marked `cancel`, or just close the dialog. `dialog:isShown()` tells whether it is shown.

## Modal menus

`modal:show()` shows a modal menu made with `api.ui.ModalMenu:createModalMenu`: in the game's first modal composition, or, when a modal menu is shown there, over it in the second, which takes the input first. `modal:close()` closes it if it is shown and has the game draw the whole screen again in its next frame, as after its own modal menus, and `modal:isShown()` tells whether it is.

`borderStyle = api.ui.ModalMenu.SOLID` gives the game's frame over a solid fill in `backgroundColor` (default 0, black); the default style is the frame over half-darkened ground. With `onCancel`, Esc and a right-click run `onCancel` while the modal menu is the top one, in place of the game; a focused field takes Esc first.

## In-game texts

```lua
local texts = modules.ui:texts("scenario-events", "editor.")
```

`ui:texts(module, prefix)` gives the texts of a module's `locale/<language>.yml` whose keys start with `prefix`, by key without the prefix, in the game language (English, German, French, Italian, Spanish or Polish). A key the language's file lacks has its English text. Call it once the game has started; before that, the texts are English. From ui's LuaJIT state, call `remote.interface.modules.ui:texts(module, prefix)`.
