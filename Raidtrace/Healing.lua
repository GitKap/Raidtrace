-- Raidtrace healing window: healing, effective healing and overheal per healer for the running fight, the last boss
-- fight or the whole session, with the spells behind each number and a text export for Discord. /rtrace heal
-- Overheal comes from Raidtrace.lua (1.12: the target's health before each heal; 1.14: the combat log).
-- Lua 5.0 subset (1.12) that also runs on 1.14. Never targets, never sends chat.

local ROWS = 25
local ROW_H = 16
local WIDTH = 470
local NAME_W, BAR_W = 100, 150
local BACKDROP = { bgFile = "Interface\\ChatFrame\\ChatFrameBackground", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                   tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } }
local TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local BAR = "Interface\\TargetingFrame\\UI-StatusBar"
local VIEWS = { "current", "last", "session" }
local VIEW_TITLE = { current = "This fight", last = "Last boss", session = "Whole session" }

local frame, rowsUI, titleText, summaryText, noteText, viewBtns, exportFrame
local view = "last"

local function say(m) if RaidtraceAPI then RaidtraceAPI.say(m) end end

local function short(v)
  if v >= 1000000 then return string.format("%.2fM", v / 1000000) end
  if v >= 10000 then return string.format("%.0fk", v / 1000) end
  if v >= 1000 then return string.format("%.1fk", v / 1000) end
  return tostring(math.floor(v))
end

local function mmss(s)
  s = math.floor((s or 0) + 0.5)
  return string.format("%d:%02d", math.floor(s / 60), s - 60 * math.floor(s / 60))
end

local function pct(a, b)
  if not b or b <= 0 then return 0 end
  return math.floor(100 * a / b + 0.5)
end

-- class of a group member by name (for colours)
local function classOf(name)
  local units = RaidtraceAPI.units()
  for i = 1, table.getn(units) do
    if UnitName(units[i]) == name then
      local _, c = UnitClass(units[i])
      return c
    end
  end
end

local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return c.r, c.g, c.b end
  return 0.8, 0.8, 0.8
end

-- rows: { name, amount, over, unknown, n, sp } sorted by effective healing; overheal share over the known part
local function rowsOf(t)
  local rows = {}
  if not t then return rows end
  for name, r in pairs(t) do
    if r[1] > 0 then
      table.insert(rows, { name = name, amount = r[1], over = r[2], unknown = r[3], n = r[4], sp = r.sp,
                           eff = r[1] - r[2] })
    end
  end
  table.sort(rows, function(a, b) return a.eff > b.eff end)
  return rows
end

local function totals(rows)
  local a, o, u = 0, 0, 0
  for i = 1, table.getn(rows) do a = a + rows[i].amount; o = o + rows[i].over; u = u + rows[i].unknown end
  return a, o, u
end

-- the data for a view: rows, title, seconds (for HPS) or nil
local function data(v)
  local h = RaidtraceAPI.heal()
  if v == "current" then
    if not h.current then return {}, "no fight running", nil end
    return rowsOf(h.current), (h.currentBoss or "trash fight") .. ", " .. mmss(h.currentLen), h.currentLen
  elseif v == "last" then
    local l = h.last
    if not l then
      local s = RaidtraceAPI.lastSession()
      l = s and s.lastFight
      if not l then return {}, "no boss fight recorded yet", nil end
    end
    return rowsOf(l.heal), l.boss .. " " .. (l.pct == 0 and "kill" or ((l.pct or "?") .. "%")) .. ", " .. mmss(l.len)
      .. (l.start and (" at " .. date("%H:%M", l.start)) or ""), l.len
  end
  local t, zone = h.session, h.sessionZone
  if not t then
    local s = RaidtraceAPI.lastSession()
    t, zone = s and s.heal, s and s.zone
  end
  if not t then return {}, "nothing recorded yet", nil end
  return rowsOf(t), (zone or "?") .. ", every fight", nil
end

local function overText(r)
  local known = r.amount - r.unknown
  if known <= 0 then return "?" end
  return pct(r.over, known) .. "%"
end

-- ---------- export ----------
local function pad(s, w)
  if string.len(s) >= w then return string.sub(s, 1, w - 1) .. " " end
  return s .. string.rep(" ", w - string.len(s))
end

local function exportText(v)
  local rows, title, secs = data(v)
  local a, o, u = totals(rows)
  local lines = { "Raidtrace healing: " .. title,
                  "Healing " .. short(a) .. ", effective " .. short(a - o) .. ", overheal " .. pct(o, a - u) .. "%", "",
                  "Name         Effective   Healing  Overheal" .. (secs and "   HPS" or "") }
  for i = 1, table.getn(rows) do
    local r = rows[i]
    table.insert(lines, pad(r.name, 13) .. pad(short(r.eff), 12) .. pad(short(r.amount), 9) .. pad(overText(r), 9)
      .. (secs and secs > 0 and tostring(math.floor(r.eff / secs + 0.5)) or ""))
  end
  return "```\n" .. table.concat(lines, "\n") .. "\n```"
end

local function showExport()
  if not exportFrame then
    exportFrame = CreateFrame("Frame", "RaidtraceHealExport", UIParent, TEMPLATE)
    exportFrame:SetWidth(520); exportFrame:SetHeight(380)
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
    local scroll = CreateFrame("ScrollFrame", "RaidtraceHealExportScroll", exportFrame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", exportFrame, "TOPLEFT", 12, -32)
    scroll:SetPoint("BOTTOMRIGHT", exportFrame, "BOTTOMRIGHT", -32, 12)
    local edit = CreateFrame("EditBox", "RaidtraceHealExportEdit", scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(true)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(460); edit:SetHeight(340)
    edit:SetScript("OnEscapePressed", function() exportFrame:Hide() end)
    scroll:SetScrollChild(edit)
    exportFrame.edit = edit
    table.insert(UISpecialFrames, "RaidtraceHealExport")
  end
  exportFrame.edit:SetText(exportText(view))
  exportFrame:Show()
  exportFrame.edit:SetFocus()
  exportFrame.edit:HighlightText()
end

-- ---------- window ----------
local function showSpells(ui)
  local r = ui.row
  if not r or not r.sp then return end
  GameTooltip:SetOwner(ui.frame, "ANCHOR_RIGHT")
  GameTooltip:AddLine(r.name .. ": " .. short(r.eff) .. " effective of " .. short(r.amount) .. ", " .. r.n .. " heals")
  local l = {}
  for name, s in pairs(r.sp) do table.insert(l, { name, s }) end
  table.sort(l, function(a, b) return a[2][1] > b[2][1] end)
  for i = 1, table.getn(l) do
    local s = l[i][2]
    local known = s[1] - s[3]
    GameTooltip:AddDoubleLine(l[i][1] .. " (" .. s[4] .. ")",
      short(s[1] - s[2]) .. " eff, " .. (known > 0 and (pct(s[2], known) .. "% over") or "over ?"), 1, 1, 1, 0.8, 0.8, 0.8)
  end
  GameTooltip:Show()
end

local function refresh()
  if not frame or not frame:IsShown() then return end
  local rows, title, secs = data(view)
  titleText:SetText("Raidtrace healing: " .. title)
  for i = 1, table.getn(VIEWS) do
    local b = viewBtns[VIEWS[i]]
    if VIEWS[i] == view then b:LockHighlight() else b:UnlockHighlight() end
  end
  local a, o, u = totals(rows)
  if a > 0 then
    summaryText:SetText("Healing " .. short(a) .. "   effective " .. short(a - o) .. "   overheal "
      .. pct(o, a - u) .. "%" .. (secs and secs > 0 and ("   " .. short((a - o) / secs) .. " eff. HPS") or ""))
  else
    summaryText:SetText("No healing recorded here yet.")
  end
  if u > 0 and a > 0 then
    noteText:SetText("Overheal unknown on " .. pct(u, a) .. "% of the healing (targets outside the group).")
  else
    noteText:SetText("")
  end
  local top = (rows[1] and rows[1].amount) or 1
  for i = 1, table.getn(rows) do if rows[i].amount > top then top = rows[i].amount end end
  local shown = 0
  for i = 1, ROWS do
    local ui, r = rowsUI[i], rows[i]
    ui.row = r
    if r then
      shown = i
      ui.name:SetText(r.name)
      ui.name:SetTextColor(classColor(classOf(r.name)))
      local w = BAR_W * r.amount / top
      local we = BAR_W * r.eff / top
      ui.eff:SetWidth(math.max(we, 1))
      ui.over:SetWidth(math.max(w - we, 1))
      if w - we < 1 then ui.over:Hide() else ui.over:Show() end
      ui.effText:SetText(short(r.eff))
      ui.amtText:SetText(short(r.amount))
      ui.overText:SetText(overText(r))
      ui.frame:Show()
    else
      ui.frame:Hide()
    end
  end
  frame:SetHeight(math.max(shown, 1) * ROW_H + 118)
end

local function build()
  frame = CreateFrame("Frame", "RaidtraceHealFrame", UIParent, TEMPLATE)
  frame:SetWidth(WIDTH); frame:SetHeight(ROWS * ROW_H + 118)
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  frame:SetFrameStrata("HIGH")
  frame:SetBackdrop(BACKDROP)
  frame:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
  frame:EnableMouse(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function() frame:StartMoving() end)
  frame:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
  table.insert(UISpecialFrames, "RaidtraceHealFrame")

  titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  titleText:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -10)
  titleText:SetWidth(WIDTH - 50); titleText:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)

  viewBtns = {}
  local prev
  for i = 1, table.getn(VIEWS) do
    local v = VIEWS[i]
    local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    b:SetWidth(100); b:SetHeight(20)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -30) end
    b:SetText(VIEW_TITLE[v])
    b:SetScript("OnClick", function() view = v; refresh() end)
    viewBtns[v] = b
    prev = b
  end
  local exp = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  exp:SetWidth(70); exp:SetHeight(20)
  exp:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -30)
  exp:SetText("Export")
  exp:SetScript("OnClick", showExport)

  summaryText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  summaryText:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -58)
  noteText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  noteText:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -72)

  local x = 12
  local heads = { { "Healer", NAME_W }, { "effective / overheal", BAR_W + 8 }, { "Effective", 64 }, { "Healing", 64 }, { "Over", 50 } }
  for i = 1, table.getn(heads) do
    local h = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -90)
    h:SetText(heads[i][1])
    x = x + heads[i][2]
  end

  rowsUI = {}
  for i = 1, ROWS do
    local rf = CreateFrame("Frame", nil, frame)
    rf:SetWidth(WIDTH - 24); rf:SetHeight(ROW_H)
    rf:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -104 - (i - 1) * ROW_H)
    rf:EnableMouse(true)
    local ui = { frame = rf }
    local name = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    name:SetPoint("LEFT", rf, "LEFT", 0, 0); name:SetWidth(NAME_W - 4); name:SetJustifyH("LEFT")
    ui.name = name
    local eff = rf:CreateTexture(nil, "ARTWORK")
    eff:SetTexture(BAR); eff:SetVertexColor(0.2, 0.75, 0.35)
    eff:SetHeight(ROW_H - 4); eff:SetPoint("LEFT", rf, "LEFT", NAME_W, 0)
    ui.eff = eff
    local over = rf:CreateTexture(nil, "ARTWORK")
    over:SetTexture(BAR); over:SetVertexColor(0.45, 0.45, 0.5)
    over:SetHeight(ROW_H - 4); over:SetPoint("LEFT", eff, "RIGHT", 0, 0)
    ui.over = over
    local cx = NAME_W + BAR_W + 8
    local cols = { "effText", "amtText", "overText" }
    local cw = { 64, 64, 50 }
    for c = 1, 3 do
      local fs = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetPoint("LEFT", rf, "LEFT", cx, 0); fs:SetWidth(cw[c] - 6); fs:SetJustifyH("LEFT")
      ui[cols[c]] = fs
      cx = cx + cw[c]
    end
    rf:SetScript("OnEnter", function() showSpells(ui) end)
    rf:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rowsUI[i] = ui
  end

  local since = 0
  frame:SetScript("OnUpdate", function(_, dt)
    since = since + (dt or arg1)
    if since >= 1 then since = 0; refresh() end
  end)
end

function RaidtraceHeal_Toggle(which)
  if not RaidtraceAPI then return end
  if not frame then build() end
  if which == "fight" or which == "current" then view = "current"
  elseif which == "last" then view = "last"
  elseif which == "session" then view = "session" end
  if which or not frame:IsShown() then
    frame:Show()
    refresh()
  else
    frame:Hide()
  end
end

-- one chat line after each boss fight (option "summary"): the raid's healing and overheal, no ranking
function RaidtraceHeal_FightSummary(l)
  local rows = rowsOf(l and l.heal)
  local a, o, u = totals(rows)
  if a <= 0 then return end
  say(l.boss .. " (" .. mmss(l.len) .. "): healing " .. short(a) .. ", effective " .. short(a - o) .. ", overheal "
    .. pct(o, a - u) .. "%. /rtrace heal for each healer.")
end

-- for tests: the pure parts
RaidtraceHeal = { rowsOf = rowsOf, data = data, exportText = exportText, totals = totals }
