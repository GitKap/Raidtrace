-- RaidScribe consumables window: who in the group wears which flask, elixirs, food, protection potion, scroll and
-- world buff, now or at the last pull, and a plain-text export to paste into Discord. /rs cons
-- Lua 5.0 subset (1.12) that also runs on 1.14. Reads buffs through RaidScribeAPI (RaidScribe.lua); never targets.

-- id, aura name (exactly as the game names the buff), category, short label
local CATALOG = {
  { 17626, "Flask of the Titans", "Flask", "Titans" },
  { 17627, "Distilled Wisdom", "Flask", "Wisdom" },
  { 17628, "Supreme Power", "Flask", "Supreme Power" },
  { 17629, "Chromatic Resistance", "Flask", "Chromatic" },
  { 17538, "Elixir of the Mongoose", "Elixir", "Mongoose" },
  { 11405, "Elixir of the Giants", "Elixir", "Giants" },
  { 17537, "Elixir of Brute Force", "Elixir", "Brute Force" },
  { 11334, "Greater Agility", "Elixir", "Gr. Agility" },
  { 11348, "Greater Armor", "Elixir", "Sup. Defense" },
  { 3593, "Health II", "Elixir", "Fortitude" },
  { 24361, "Regeneration", "Elixir", "Troll's Blood" },
  { 17539, "Greater Arcane Elixir", "Elixir", "GAE" },
  { 11474, "Shadow Power", "Elixir", "Shadow Power" },
  { 26276, "Greater Firepower", "Elixir", "Firepower" },
  { 21920, "Frost Power", "Elixir", "Frost Power" },
  { 24363, "Mana Regeneration", "Elixir", "Mageblood" },
  { 17535, "Elixir of the Sages", "Elixir", "Sages" },
  { 11390, "Arcane Elixir", "Elixir", "Arcane El." },
  { 11396, "Greater Intellect", "Elixir", "Gr. Intellect" },
  { 10667, "Rage of Ages", "Elixir", "R.O.I.D.S." },
  { 10668, "Spirit of Boar", "Elixir", "Lung Juice" },
  { 10669, "Strike of the Scorpok", "Elixir", "Scorpok" },
  { 10692, "Infallible Mind", "Elixir", "Cortex" },
  { 10693, "Spiritual Domination", "Elixir", "Gizzard Gum" },
  { 16323, "Juju Power", "Elixir", "Juju Power" },
  { 16329, "Juju Might", "Elixir", "Juju Might" },
  { 16326, "Juju Ember", "Elixir", "Juju Ember" },
  { 16325, "Juju Chill", "Elixir", "Juju Chill" },
  { 16322, "Juju Flurry", "Elixir", "Juju Flurry" },
  { 16327, "Juju Guile", "Elixir", "Juju Guile" },
  { 16321, "Juju Escape", "Elixir", "Juju Escape" },
  { 17038, "Winterfall Firewater", "Elixir", "Firewater" },
  { 22789, "Gordok Green Grog", "Elixir", "Grog" },
  { 22790, "Kreeg's Stout Beatdown", "Elixir", "Kreeg's" },
  { 20875, "Rumsey Rum", "Elixir", "Rumsey" },
  { 24382, "Spirit of Zanza", "Elixir", "Zanza" },
  { 24383, "Swiftness of Zanza", "Elixir", "Swift Zanza" },
  { 24417, "Sheen of Zanza", "Elixir", "Sheen Zanza" },
  { 19710, "Well Fed", "Food", "Well Fed" },
  { 18194, "Mana Regeneration", "Food", "Nightfin" },
  { 18192, "Increased Agility", "Food", "Agi food" },
  { 18191, "Increased Stamina", "Food", "Stam food" },
  { 22730, "Increased Intellect", "Food", "Int food" },
  { 18141, "Blessed Sunfruit Juice", "Food", "Sunfruit Juice" },
  { 18125, "Blessed Sunfruit", "Food", "Sunfruit" },
  { 17543, "Fire Protection", "Prot", "Fire" },
  { 17549, "Arcane Protection", "Prot", "Arcane" },
  { 17548, "Shadow Protection", "Prot", "Shadow" },
  { 17544, "Frost Protection", "Prot", "Frost" },
  { 17546, "Nature Protection", "Prot", "Nature" },
  { 17545, "Holy Protection", "Prot", "Holy" },
  { 6615, "Free Action", "Prot", "Free Action" },
  { 4941, "Stoneshield", "Prot", "Stoneshield" },
  { 12179, "Strength", "Scroll", "Str" },
  { 12174, "Agility", "Scroll", "Agi" },
  { 12175, "Armor", "Scroll", "Armor" },
  { 12178, "Stamina", "Scroll", "Stam" },
  { 12176, "Intellect", "Scroll", "Int" },
  { 12177, "Spirit", "Scroll", "Spirit" },
  { 22888, "Rallying Cry of the Dragonslayer", "World", "Dragonslayer" },
  { 15366, "Songflower Serenade", "World", "Songflower" },
  { 24425, "Spirit of Zandalar", "World", "Zandalar" },
  { 16609, "Warchief's Blessing", "World", "Warchief" },
  { 22817, "Fengus' Ferocity", "World", "DM Ferocity" },
  { 22818, "Mol'dar's Moxie", "World", "DM Moxie" },
  { 22820, "Slip'kik's Savvy", "World", "DM Savvy" },
  { 23768, "Sayge's Dark Fortune of Damage", "World", "DMF Damage" },
  { 23769, "Sayge's Dark Fortune of Resistance", "World", "DMF Resist" },
  { 23766, "Sayge's Dark Fortune of Intelligence", "World", "DMF Int" },
  { 23767, "Sayge's Dark Fortune of Armor", "World", "DMF Armor" },
  { 23735, "Sayge's Dark Fortune of Strength", "World", "DMF Str" },
  { 23736, "Sayge's Dark Fortune of Agility", "World", "DMF Agi" },
  { 23737, "Sayge's Dark Fortune of Stamina", "World", "DMF Stam" },
  { 23738, "Sayge's Dark Fortune of Spirit", "World", "DMF Spirit" },
}
local CATS = { "Flask", "Elixir", "Food", "Prot", "Scroll", "World" }
local CAT_TITLE = { Flask = "Flask", Elixir = "Elixirs", Food = "Food", Prot = "Protection", Scroll = "Scrolls", World = "World buffs" }
local CAT_WIDTH = { Flask = 90, Elixir = 210, Food = 80, Prot = 80, Scroll = 70, World = 150 }
local NAME_WIDTH = 90
local ROWS = 40

local gfind = string.gfind or string.gmatch   -- 1.12 has gfind, newer clients gmatch
local BY_ID, BY_NAME = {}, {}
for i = 1, table.getn(CATALOG) do
  local c = CATALOG[i]
  BY_ID[c[1]] = c
  if not BY_NAME[c[2]] then BY_NAME[c[2]] = c end   -- 1.12 has names only: the first entry wins
end
-- two consumables give a buff of this name; 1.12 cannot tell which (1.14 can, by spell id)
BY_NAME["Mana Regeneration"] = { 0, "Mana Regeneration", "Elixir", "Mageblood/Nightfin" }

local function trim(s) return (string.gsub(s, "^%s*(.-)%s*$", "%1")) end

-- "Name@id" (1.14) or "Name" (1.12) -> catalog entry or nil
local function lookup(aura)
  local _, _, name, id = string.find(aura, "^(.-)@(%d+)$")
  if id then return BY_ID[tonumber(id)] or BY_NAME[trim(name)] end
  return BY_NAME[trim(aura)]
end

-- one player: { name, class, state = "ok"|"away"|"dead"|"offline", has = { Flask = {labels...}, ... } }
local function sortRows(rows)
  table.sort(rows, function(a, b)
    if (a.class or "") ~= (b.class or "") then return (a.class or "") < (b.class or "") end
    return a.name < b.name
  end)
end

local function addAuras(row, list)
  row.has = {}
  for i = 1, table.getn(list) do
    local c = lookup(list[i])
    if c then
      row.has[c[3]] = row.has[c[3]] or {}
      table.insert(row.has[c[3]], c[4])
    end
  end
end

local cache = {}   -- name -> RaidScribe's buff-read state (1.12 tooltip cache)
local function rowsNow()
  local API = RaidScribeAPI
  local rows = {}
  local units = API.units()
  for i = 1, table.getn(units) do
    local u = units[i]
    local name = UnitName(u)
    if name then
      local _, class = UnitClass(u)
      local row = { name = name, class = class, has = {} }
      if not UnitIsConnected(u) then row.state = "offline"
      elseif UnitIsDeadOrGhost(u) then row.state = "dead"
      elseif not UnitIsVisible(u) then row.state = "away"
      else
        row.state = "ok"
        cache[name] = cache[name] or {}
        addAuras(row, API.buffs(u, cache[name]))
      end
      table.insert(rows, row)
    end
  end
  sortRows(rows)
  return rows
end

-- the last pull recorded: { boss, time, rows } from the AURAS ...|pull lines after the last PULL
local function rowsLastPull()
  local db = RaidScribeAPI.db()
  local sessions = db and db.sessions
  if not sessions then return nil end
  for s = table.getn(sessions), 1, -1 do
    local ev = sessions[s].ev
    for i = table.getn(ev), 1, -1 do
      local _, _, t, boss = string.find(ev[i], "^([%d.]+)|PULL|([^|]*)")
      if t then
        local rows, classes = {}, {}
        for j = i - 1, 1, -1 do   -- classes from the ROSTER line written at the pull
          local _, _, list = string.find(ev[j], "^[%d.]+|ROSTER|[^|]*|(.*)$")
          if list then
            for n, c in gfind(list, "([^:;]+):(%a+)") do classes[n] = string.upper(c) end
            break
          end
        end
        for j = i + 1, table.getn(ev) do
          local _, _, n, list, why = string.find(ev[j], "^[%d.]+|AURAS|([^|]*)|([^|]*)|(%a+)$")
          if not n then
            if not string.find(ev[j], "^[%d.]+|AURAS|") then break end
          elseif why == "pull" then
            local row = { name = n, class = classes[n], has = {} }
            if list == "?" then row.state = "away"
            else
              row.state = "ok"
              local l = {}
              for a in gfind(list, "[^;]+") do table.insert(l, a) end
              addAuras(row, l)
            end
            table.insert(rows, row)
          end
        end
        sortRows(rows)
        return { boss = boss, time = tonumber(t), rows = rows }
      end
    end
  end
  return nil
end

-- ---------- text ----------
local function cell(row, cat)
  if row.state ~= "ok" then return "" end
  local l = row.has[cat]
  if not l then return "-" end
  return table.concat(l, ", ")
end

local function stateText(row)
  if row.state == "away" then return "out of sight" end
  if row.state == "dead" then return "dead" end
  if row.state == "offline" then return "offline" end
  return nil
end

local function summary(rows)
  local seen, n = 0, {}
  for i = 1, table.getn(rows) do
    if rows[i].state == "ok" then
      seen = seen + 1
      for c = 1, table.getn(CATS) do
        if rows[i].has[CATS[c]] then n[CATS[c]] = (n[CATS[c]] or 0) + 1 end
      end
    end
  end
  local parts = {}
  for c = 1, table.getn(CATS) do
    table.insert(parts, CAT_TITLE[CATS[c]] .. " " .. (n[CATS[c]] or 0) .. "/" .. seen)
  end
  return table.concat(parts, "  "), seen
end

local function pad(s, w)
  if string.len(s) >= w then return string.sub(s, 1, w - 1) .. " " end
  return s .. string.rep(" ", w - string.len(s))
end

local function exportText(view, rows, title)
  local lines = { "RaidScribe consumables: " .. title, (summary(rows)), "",
                  "Name         Flask | Elixirs | Food | Protection | Scrolls | World buffs" }
  local noFlask = {}
  for i = 1, table.getn(rows) do
    local r = rows[i]
    local line = pad(r.name, 13)
    if r.state ~= "ok" then
      line = line .. stateText(r)
    else
      local parts = {}
      for c = 1, table.getn(CATS) do table.insert(parts, cell(r, CATS[c])) end
      line = line .. table.concat(parts, " | ")
      if not r.has.Flask then table.insert(noFlask, r.name) end
    end
    table.insert(lines, line)
  end
  table.insert(lines, "")
  table.insert(lines, "No flask: " .. (table.getn(noFlask) > 0 and table.concat(noFlask, ", ") or "nobody"))
  return "```\n" .. table.concat(lines, "\n") .. "\n```"
end

-- ---------- frames ----------
local frame, rowsUI, header, titleText, viewBtn, exportFrame
local view = "now"
local BACKDROP = { bgFile = "Interface\\ChatFrame\\ChatFrameBackground", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                   tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } }
local TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

local function current()
  if view == "pull" then
    local p = rowsLastPull()
    if not p then return {}, "no pull recorded yet" end
    return p.rows, "last pull: " .. p.boss .. " at " .. date("%H:%M", p.time)
  end
  return rowsNow(), "now (" .. date("%H:%M") .. ")"
end

local function refresh()
  if not frame or not frame:IsShown() then return end
  local rows, title = current()
  titleText:SetText("RaidScribe consumables - " .. title)
  frame:SetHeight(math.max(table.getn(rows), 1) * 13 + 76)
  header:SetText((summary(rows)))
  for i = 1, ROWS do
    local ui, r = rowsUI[i], rows[i]
    if r then
      ui.name:SetText(r.name)
      ui.name:SetTextColor(classColor(r.class))
      local st = stateText(r)
      for c = 1, table.getn(CATS) do
        local cat = CATS[c]
        local fs = ui[cat]
        if st then
          fs:SetText(c == 1 and st or "")
          fs:SetTextColor(0.6, 0.6, 0.6)
        else
          fs:SetText(cell(r, cat))
          if r.has[cat] then fs:SetTextColor(1, 1, 1)
          elseif cat == "Flask" or cat == "Food" then fs:SetTextColor(1, 0.3, 0.3)
          else fs:SetTextColor(0.5, 0.5, 0.5) end
        end
      end
      ui.frame:Show()
    else
      ui.frame:Hide()
    end
  end
end

local function showExport()
  local rows, title = current()
  if not exportFrame then
    exportFrame = CreateFrame("Frame", "RaidScribeConsExport", UIParent, TEMPLATE)
    exportFrame:SetWidth(560); exportFrame:SetHeight(400)
    exportFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    exportFrame:SetFrameStrata("DIALOG")
    exportFrame:SetBackdrop(BACKDROP)
    exportFrame:SetBackdropColor(0.05, 0.05, 0.05, 0.97)
    exportFrame:EnableMouse(true)
    local close = CreateFrame("Button", nil, exportFrame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", exportFrame, "TOPRIGHT", -2, -2)
    local hint = exportFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", exportFrame, "TOPLEFT", 12, -12)
    hint:SetText("Ctrl+A, Ctrl+C, then paste into Discord. Escape closes.")
    local scroll = CreateFrame("ScrollFrame", "RaidScribeConsExportScroll", exportFrame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", exportFrame, "TOPLEFT", 12, -32)
    scroll:SetPoint("BOTTOMRIGHT", exportFrame, "BOTTOMRIGHT", -32, 12)
    local edit = CreateFrame("EditBox", "RaidScribeConsExportEdit", scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(true)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(500); edit:SetHeight(360)
    edit:SetScript("OnEscapePressed", function() exportFrame:Hide() end)
    scroll:SetScrollChild(edit)
    exportFrame.edit = edit
  end
  exportFrame.edit:SetText(exportText(view, rows, title))
  exportFrame:Show()
  exportFrame.edit:SetFocus()
  exportFrame.edit:HighlightText()
end

local function build()
  local width = NAME_WIDTH + 24
  for c = 1, table.getn(CATS) do width = width + CAT_WIDTH[CATS[c]] end
  frame = CreateFrame("Frame", "RaidScribeConsFrame", UIParent, TEMPLATE)
  frame:SetWidth(width); frame:SetHeight(ROWS * 13 + 92)
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  frame:SetFrameStrata("HIGH")
  frame:SetBackdrop(BACKDROP)
  frame:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
  frame:EnableMouse(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function() frame:StartMoving() end)
  frame:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
  table.insert(UISpecialFrames, "RaidScribeConsFrame")   -- Escape closes it

  titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  titleText:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -10)
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)

  viewBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  viewBtn:SetWidth(90); viewBtn:SetHeight(20)
  viewBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -36, -8)
  viewBtn:SetText("Last pull")
  viewBtn:SetScript("OnClick", function()
    view = (view == "now") and "pull" or "now"
    viewBtn:SetText(view == "now" and "Last pull" or "Now")
    refresh()
  end)
  local exp = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  exp:SetWidth(70); exp:SetHeight(20)
  exp:SetPoint("RIGHT", viewBtn, "LEFT", -6, 0)
  exp:SetText("Export")
  exp:SetScript("OnClick", showExport)

  header = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  header:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -32)

  local x = 12
  local cols = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  cols:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -50); cols:SetText("Name")
  x = x + NAME_WIDTH
  for c = 1, table.getn(CATS) do
    local h = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -50)
    h:SetText(CAT_TITLE[CATS[c]])
    x = x + CAT_WIDTH[CATS[c]]
  end

  rowsUI = {}
  for i = 1, ROWS do
    local rf = CreateFrame("Frame", nil, frame)
    rf:SetWidth(width - 24); rf:SetHeight(13)
    rf:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -64 - (i - 1) * 13)
    local ui = { frame = rf }
    local nx = 0
    local fs = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", rf, "LEFT", nx, 0); fs:SetWidth(NAME_WIDTH - 4); fs:SetHeight(13); fs:SetJustifyH("LEFT")
    ui.name = fs
    nx = nx + NAME_WIDTH
    for c = 1, table.getn(CATS) do
      local cat = CATS[c]
      local f2 = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      f2:SetPoint("LEFT", rf, "LEFT", nx, 0); f2:SetWidth(CAT_WIDTH[cat] - 6); f2:SetHeight(13); f2:SetJustifyH("LEFT")
      ui[cat] = f2
      nx = nx + CAT_WIDTH[cat]
    end
    rowsUI[i] = ui
  end

  local since = 0
  frame:SetScript("OnUpdate", function(_, dt)
    since = since + (dt or arg1)
    if since >= 1 then since = 0; refresh() end
  end)
end

function RaidScribeCons_Toggle(which)
  if not RaidScribeAPI then return end
  if not frame then build() end
  if which == "pull" then view = "pull" elseif which == "now" then view = "now" end
  if which or not frame:IsShown() then
    viewBtn:SetText(view == "now" and "Last pull" or "Now")
    frame:Show()
    refresh()
  else
    frame:Hide()
  end
end

-- for tests: the pure parts
RaidScribeCons = { lookup = lookup, rowsNow = rowsNow, rowsLastPull = rowsLastPull, exportText = exportText,
                   summary = summary }
