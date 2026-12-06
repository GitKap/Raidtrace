-- Raidtrace options window (/rtrace) and minimap button. Everything the addon does can be switched here; the slash
-- commands stay for macros. Lua 5.0 subset (1.12) that also runs on 1.14.

local WIDTH, HEIGHT = 480, 525
local BACKDROP = { bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                   edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                   tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } }
local TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

-- option key, label, help line
local CHECKS = {
  { "heals", "Record every heal with its overheal", "For the healing window and overheal in LogForge, about 1 MB a night." },
  { "summary", "One chat line after each boss fight", "Healing and overheal of the fight, in your own chat only." },
  { "autosave", "Autosave after raid boss fights", "Reloads the UI after a boss fight, so a crash loses less." },
  { "chat", "Record raid warnings and raid-leader chat", "Also turns the chat log on. Tell your raid if you use it." },
  { "markers", "Pull and kill markers in the chat log", "Whispers [Raidtrace] PULL/END to yourself (raids only)." },
  { "minimap", "Minimap button", "Left click: this window. Right click: healing. Drag: move." },
}

local frame, statusText, checks, snapBtns, testBtn
local minimapBtn

local function API() return RaidtraceAPI end

local function checked(cb)
  local v = cb:GetChecked()
  return v and v ~= 0 and true or false
end

local function updateMinimap()
  if not minimapBtn then return end
  if API().get("minimap") then minimapBtn:Show() else minimapBtn:Hide() end
end

local function refresh()
  if not frame or not frame:IsShown() then return end
  statusText:SetText(API().status())
  for i = 1, table.getn(checks) do
    checks[i]:SetChecked(API().get(checks[i].key) and true or false)
  end
  local snap = API().get("snap")
  for i = 1, table.getn(snapBtns) do
    if snapBtns[i].value == snap then snapBtns[i]:LockHighlight() else snapBtns[i]:UnlockHighlight() end
  end
  testBtn:SetText(API().testMode() and "Test mode: on" or "Test mode: off")
end

local function label(parent, text, font, x, y, w)
  local fs = parent:CreateFontString(nil, "OVERLAY", font)
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  if w then fs:SetWidth(w) end
  fs:SetJustifyH("LEFT")
  fs:SetText(text)
  return fs
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetWidth(w); b:SetHeight(22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function build()
  frame = CreateFrame("Frame", "RaidtraceOptionsFrame", UIParent, TEMPLATE)
  frame:SetWidth(WIDTH); frame:SetHeight(HEIGHT)
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  frame:SetFrameStrata("DIALOG")
  frame:SetBackdrop(BACKDROP)
  frame:EnableMouse(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function() frame:StartMoving() end)
  frame:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
  table.insert(UISpecialFrames, "RaidtraceOptionsFrame")

  local title = label(frame, "Raidtrace", "GameFontNormalLarge", 22, -20)
  label(frame, "v" .. API().version, "GameFontDisableSmall", 22 + title:GetStringWidth() + 8, -24)
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)
  label(frame, "Records what the combat log misses, by itself, in every dungeon and raid. The data is written "
    .. "when you log out or press Save now.", "GameFontHighlightSmall", 22, -44, WIDTH - 44)
  statusText = label(frame, "", "GameFontGreenSmall", 22, -74, WIDTH - 44)

  label(frame, "Recording", "GameFontNormal", 22, -100)
  checks = {}
  local y = -118
  for i = 1, table.getn(CHECKS) do
    local c = CHECKS[i]
    local cb = CreateFrame("CheckButton", "RaidtraceOptCheck" .. i, frame, "UICheckButtonTemplate")
    cb:SetWidth(24); cb:SetHeight(24)
    cb:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, y)
    cb.key = c[1]
    cb:SetScript("OnClick", function()
      API().set(cb.key, checked(cb))
      if cb.key == "minimap" then updateMinimap() end
      refresh()
    end)
    local t = getglobal and getglobal("RaidtraceOptCheck" .. i .. "Text") or cb.Text
    if type(t) == "table" and t.SetText then t:SetText("") end
    label(frame, c[2], "GameFontHighlight", 46, y - 5)
    label(frame, c[3], "GameFontDisableSmall", 46, y - 20, WIDTH - 70)
    table.insert(checks, cb)
    y = y - 42
  end

  label(frame, "Raid health and mana in boss fights, every:", "GameFontHighlight", 22, y - 6)
  snapBtns = {}
  local choices = API().snapChoices
  local prev
  for i = 1, table.getn(choices) do
    local v = choices[i]
    local b = button(frame, v .. " s", 56, function() API().set("snap", v); refresh() end)
    b.value = v
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, y - 24) end
    table.insert(snapBtns, b)
    prev = b
  end
  label(frame, "0.5 s: finer charts, a bigger file.", "GameFontDisableSmall", 22 + 3 * 60 + 8, y - 29)

  y = y - 64
  label(frame, "Windows and tools", "GameFontNormal", 22, y)
  local b1 = button(frame, "Healing", 96, function() RaidtraceHeal_Toggle() end)
  b1:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, y - 18)
  local b2 = button(frame, "Consumables", 96, function() RaidtraceCons_Toggle() end)
  b2:SetPoint("LEFT", b1, "RIGHT", 6, 0)
  local b3 = button(frame, "Save now", 96, function() API().save() end)
  b3:SetPoint("LEFT", b2, "RIGHT", 6, 0)
  testBtn = button(frame, "Test mode: off", 110, function()
    API().setTest(not API().testMode())
    refresh()
  end)
  testBtn:SetPoint("TOPLEFT", b1, "BOTTOMLEFT", 0, -6)
  label(frame, "Test mode records anywhere and counts every mob as a boss.", "GameFontDisableSmall", 140, y - 52, WIDTH - 160)

  local since = 0
  frame:SetScript("OnUpdate", function(_, dt)
    since = since + (dt or arg1)
    if since >= 1 then since = 0; refresh() end
  end)
end

function RaidtraceOptions_Toggle()
  if not RaidtraceAPI then return end
  if not frame then build() end
  if frame:IsShown() then frame:Hide() else frame:Show(); refresh() end
end

-- ---------- minimap button ----------
local function placeMinimap()
  local a = math.rad(API().get("minimapAngle") or 200)
  minimapBtn:SetPoint("CENTER", Minimap, "CENTER", 80 * math.cos(a), 80 * math.sin(a))
end

local function buildMinimap()
  if not Minimap or minimapBtn then return end
  minimapBtn = CreateFrame("Button", "RaidtraceMinimapButton", Minimap)
  minimapBtn:SetWidth(31); minimapBtn:SetHeight(31)
  minimapBtn:SetFrameStrata("MEDIUM")
  minimapBtn:SetFrameLevel(8)
  local icon = minimapBtn:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
  icon:SetWidth(20); icon:SetHeight(20)
  icon:SetPoint("TOPLEFT", minimapBtn, "TOPLEFT", 6, -5)
  local border = minimapBtn:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetWidth(53); border:SetHeight(53)
  border:SetPoint("TOPLEFT", minimapBtn, "TOPLEFT", 0, 0)
  minimapBtn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  minimapBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  minimapBtn:RegisterForDrag("LeftButton")
  minimapBtn:SetScript("OnClick", function(_, b)
    if (b or arg1) == "RightButton" then RaidtraceHeal_Toggle() else RaidtraceOptions_Toggle() end
  end)
  minimapBtn:SetScript("OnDragStart", function()
    minimapBtn:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local s = Minimap:GetEffectiveScale()
      API().set("minimapAngle", math.deg(math.atan2(cy / s - my, cx / s - mx)))
      minimapBtn:ClearAllPoints()
      placeMinimap()
    end)
  end)
  minimapBtn:SetScript("OnDragStop", function() minimapBtn:SetScript("OnUpdate", nil) end)
  minimapBtn:SetScript("OnEnter", function()
    GameTooltip:SetOwner(minimapBtn, "ANCHOR_LEFT")
    GameTooltip:AddLine("Raidtrace")
    GameTooltip:AddLine(API().status(), 1, 1, 1, 1)
    GameTooltip:AddLine("Left click: options. Right click: healing. Drag: move.", 0.7, 0.7, 0.7, 1)
    GameTooltip:Show()
  end)
  minimapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  placeMinimap()
  updateMinimap()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:SetScript("OnEvent", function()
  if RaidtraceAPI and RaidtraceAPI.db() then buildMinimap() end
end)
