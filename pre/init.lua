-- cache the right aob addresses for later use from inside LuaJIT
-- 
core.AOBScan("55 8B 6C 24 08 83 FD 17")
utils.AOBExtract("A3 I( ? ? ? ? ) 89 5C 24 1C")
utils.AOBExtract("B9 I( ? ? ? ? ) E8 ? ? ? ? 5E 5B E9 ? ? ? ?")
utils.AOBExtract("B9 I(? ? ? ?) E8 ? ? ? ? B9 ? ? ? ? 89 ? ? ? ? ? 89 ? ? ? ? ? 89 ? ? ? ? ?")
utils.AOBExtract("B9 I( ? ? ? ? ) E8 ? ? ? ? B9 ? ? ? ? E8 ? ? ? ? 8B ? ? ? ? ? 8B ? ? ? ? ? A1 ? ? ? ?")
core.AOBScan("53 55 33 ED 39 6C 24 10")
core.AOBScan("8B 54 24 08 8B C1 8B 4C 24 04 89 48 04")
core.AOBScan("51 53 8B D9")
core.AOBScan("8B 54 24 08 8B C1 8B 4C 24 04 89 08")
core.AOBScan("8B 54 24 08 56 8B 74 24 08 8B ? ? ? ? ? ? 69 F6 58 14 00 00")
core.AOBScan("8B 54 24 08 56 8B 74 24 08 8B ? ? ? ? ? ? 8D 44 10 FF ")
utils.AOBExtract("39 ? I( ? ? ? ? ) 74 05 83 C8 FF")
utils.AOBExtract("89 ? I( ? ? ? ? ) 7E 05")
core.AOBScan("83 7C 24 1C 00 53 56 8B F1 75 06 C7 06 00 00 00 00 8B 5C 24 0C 85 DB 74 7C")
utils.AOBExtract("@(E8 ? ? ? ?) BA ? ? ? ? 8A 08 88 0A 83 C0 01 83 C2 01 84 C9 75 F2 A1 ? ? ? ?")
utils.AOBExtract("8B ? I( ? ? ? ? ) 8D 44 38 65")
core.AOBScan("56 33 F6 39 ? ? ? ? ? 57 74 05")
utils.AOBExtract("8B ? I( ? ? ? ? ) 89 ? ? ? ? ? 8B ? ? ? ? ? D1 E2")
core.AOBScan("56 8B F1 E8 ? ? ? ? 8B 44 24 18 8B 4C 24 14 8B 54 24 10 50 8B 44 24 10 51 8B 4C 24 10 52 50 51 8B CE E8 ? ? ? ? 85 C0 74 1B ")
core.AOBScan("56 8B F1 E8 ? ? ? ? 8B 44 24 14 8B 4C 24 10 8B 54 24 0C 6A 00 50 8B 44 24 10 51 52 50 8B CE E8 ? ? ? ? 85 C0 74 1F")
core.AOBScan("56 8B F1 E8 ? ? ? ? 8B 44 24 18 8B 4C 24 14 8B 54 24 10 50 8B 44 24 10 51 8B 4C 24 10 52 50 51 8B CE E8 ? ? ? ? 85 C0 74 36")
utils.AOBExtract("B9 I( ? ? ? ? ) E8 ? ? ? ? 39 7E D8")
core.AOBScan("8B 44 24 04 56 50 8B F1 E8 ? ? ? ? 8B 4C 24 24")
utils.AOBExtract("66 ? I( ? ? ? ? ) E8 ? ? ? ? 6A 58")
utils.AOBExtract("66 ? I( ? ? ? ? ) E8 ? ? ? ? 6A 00 6A 00 68 8C 00 00 00")
utils.AOBExtract("0F ? ? I( ? ? ? ? ) 50 A1 ? ? ? ? 8D 88 48 02 00 00")
utils.AOBExtract("@(E8 ? ? ? ?) 85 C0 74 07 C6 ? ? ? ? ? ?")
utils.AOBExtract("B9 I(? ? ? ?) 74 06 6A 32")
utils.AOBExtract("B9 I( ? ? ? ? ) E8 ? ? ? ? 5E 5B E9 ? ? ? ?")

utils.AOBExtract("8B ? I( ? ? ? ? ) 8D 44 38 65")
core.AOBScan("57 8B 3E 81 ? ? ? ? ?")

utils.AOBExtract("68 I(? ? ? ?) B9 ? ? ? ? 89 ? ? ? ? ? E8 ? ? ? ? 68 04 02 00 00")
utils.AOBExtract("8B ? I(? ? ? ?) 89 50 24")
utils.AOBExtract("39 3D I( ? ? ? ? ) 75 08 39 3D ? ? ? ? 74 05 8B 4E 10 FF D1")

-- Controls: a missing match turns the named controls off.
for _, binding in ipairs({
  {"8B 44 24 10 8B 4C 24 14 8B 54 24 08 6A 00 50 A1 ? ? ? ? 51 8B 0D ? ? ? ? 52 8B 15 ? ? ? ? 50 51 52 B9 ? ? ? ? E8 ? ? ? ? C3 83 EC 24 A1 ? ? ? ?", "scrolling in lists and scroll panes"},
  {"8B 0D ? ? ? ? 56 57 0F BE 7C 24 10 83 E7 01 03 FF 83 CF 45 83 7C 24 0C 00", "the striped rows of lists"},
  {"56 8B 74 24 08 85 F6 75 ? 33 C0 5E C2 08 00 8B C6", "number and text fields, and shortening texts that don't fit"},
}) do
  if not pcall(core.AOBScan, binding[1]) then
    log(ERROR, string.format("%s: off, the game code was not found", binding[2]))
  end
end