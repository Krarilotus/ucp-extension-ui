# Changelog

## 1.1.0

- Add `api.ui.Controls`: control groups with button, label, checkbox, choice, slider, list, number field, text field, info line and scroll pane, drawn with the game's own renderers. Fields type through winProcHandler, now a dependency.
- Add `api.ui.Dialog`, a message with up to three buttons, and `show`, `close` and `isShown` on modal menus.
- Checkboxes can draw a picture with the chosen outline instead of a box and label.
- Add `ui:texts(module, prefix)`: a module's in-game texts from its locale files, in the game language.
- `Menu:fromID` and `Menu:insertMenuItem` work in a LuaJIT state; the manager's `lookupMenuAddress` gives a menu's address as a number.

## 1.0.1

- Keep menu-array initialization and diagnostic reads within their allocation. The extra sentinel is already included in the requested size; writing index `newSize` corrupted the heap when UI-dependent modules such as Automarket loaded.
- Reject invalid array growth sizes before copying entries.
