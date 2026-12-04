-- GildenPuls – Übersichtsfenster und Minimap-Knopf
-- Reiter "Gilde": alle Mitglieder mit GildenPuls und ihre Statistiken (sortierbar per Klick auf die Spalte)
-- Reiter "Verlauf": die letzten Gilden-Events

local ADDON, ns = ...

local W, ROW_H, MAX_ROWS = 600, 20, 14
local GOLD = { 1, 0.82, 0 }
local frame
local tab = "gilde"
local sortKey, sortDesc = "walk", true
local offset = 0
local rows, heads = {}, {}

---------------------------------------------------------------------------
-- Spalten
---------------------------------------------------------------------------
local function Num(v) return tostring(math.floor((v or 0) + 0.5)) end

local COLS = {
  { key = "name",     title = "Name",        w = 120, left = true },
  { key = "walk",     title = "Zu Fuß",      w = 70,  fmt = function(m) return ns.FormatKm(m.walk) end },
  { key = "ride",     title = "Beritten",    w = 66,  fmt = function(m) return ns.FormatKm(m.ride) end },
  { key = "sleep",    title = "Schlafsack",  w = 76,  fmt = function(m) return ns.FormatTime(m.sleep) end },
  { key = "rolls",    title = "/roll",       w = 70,  fmt = function(m) return ("%s |cff7fff7f(%s)|r"):format(Num(m.rolls), Num(m.rollWins)) end,
    tip = "Wie oft /roll gewürfelt – in Klammern: gewonnene Runden" },
  { key = "lootWins", title = "Beute",       w = 70,  fmt = function(m) return ("%s |cff999999/ %s|r"):format(Num(m.lootWins), Num(m.lootRolls)) end,
    tip = "Gewonnene Beute-Würfe / alle Bedarf- und Gier-Würfe" },
  { key = "waitSec",  title = "Wartezeit",   w = 90,  fmt = function(m)
      if (m.dungeons or 0) == 0 then return "|cff999999–|r" end
      return ("%s |cff999999(%d)|r"):format(ns.FormatTime(m.waitSec), m.dungeons)
    end, tip = "Gesamte Wartezeit auf Dungeons – in Klammern: Anzahl Dungeons" },
}

local function Members()
  local list = {}
  local meKey = ns.Key(ns.me)
  local mine = ns.MyStats and ns.MyStats()
  if mine then
    local m = { name = ns.me, me = true, t = time() }
    for k, v in pairs(mine) do m[k] = v end
    list[#list + 1] = m
  end
  for k, m in pairs(ns.db.members or {}) do
    if k ~= meKey then list[#list + 1] = m end
  end
  table.sort(list, function(a, b)
    if sortKey == "name" then
      local x, y = ns.Short(a.name):lower(), ns.Short(b.name):lower()
      if sortDesc then return x > y else return x < y end
    end
    local x, y = a[sortKey] or 0, b[sortKey] or 0
    if x == y then return ns.Short(a.name) < ns.Short(b.name) end
    if sortDesc then return x > y else return x < y end
  end)
  return list
end

local function Ago(t)
  local d = time() - (t or time())
  if d < 120 then return "gerade eben" end
  if d < 7200 then return ("vor %d Min."):format(d / 60) end
  if d < 172800 then return ("vor %d Std."):format(d / 3600) end
  return ("vor %d Tagen"):format(d / 86400)
end

---------------------------------------------------------------------------
-- Zeilen
---------------------------------------------------------------------------
local function Row(i)
  if rows[i] then return rows[i] end
  local r = CreateFrame("Button", nil, frame)
  r:SetHeight(ROW_H)
  r:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -70 - (i - 1) * ROW_H)
  r:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -70 - (i - 1) * ROW_H)
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints()
  r.bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.04 or 0)
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(1, 0.82, 0, 0.12)
  r.cells = {}
  local x = 4
  for c, col in ipairs(COLS) do
    local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", r, "LEFT", x, 0)
    fs:SetWidth(col.w - 6)
    fs:SetJustifyH(col.left and "LEFT" or "RIGHT")
    fs:SetWordWrap(false)
    r.cells[c] = fs
    x = x + col.w
  end
  -- Verlauf: eine Textzeile über die ganze Breite
  r.line = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.line:SetPoint("LEFT", 4, 0)
  r.line:SetPoint("RIGHT", -4, 0)
  r.line:SetJustifyH("LEFT")
  r.line:SetWordWrap(false)
  r:SetScript("OnEnter", function(self)
    local m = self.member
    if not m then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ns.Short(m.name), unpack(GOLD))
    GameTooltip:AddDoubleLine("Zu Fuß", ns.FormatKm(m.walk), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Beritten", ns.FormatKm(m.ride), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Flugroute", ns.FormatKm(m.taxi), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Als Geist", ns.FormatKm(m.ghost), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Schlafsack", ns.FormatTime(m.sleep), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("/roll (gewonnen)", ("%s (%s)"):format(Num(m.rolls), Num(m.rollWins)), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Bedarf/Gier (gewonnen)", ("%s (%s)"):format(Num(m.lootRolls), Num(m.lootWins)), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Dungeon-Wartezeit", ("%s bei %d"):format(ns.FormatTime(m.waitSec), m.dungeons or 0), 0.8, 0.8, 0.8, 1, 1, 1)
    if (m.dungeons or 0) > 0 then
      GameTooltip:AddDoubleLine("Ø pro Dungeon", ns.FormatTime((m.waitSec or 0) / m.dungeons), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    GameTooltip:AddLine(m.me and "Das bist du" or ("Stand: " .. Ago(m.t)), 0.5, 0.5, 0.5)
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  rows[i] = r
  return r
end

function ns.RefreshWindow()
  if not frame or not frame:IsShown() then return end
  for _, h in ipairs(heads) do h:SetShown(tab == "gilde") end
  frame.tabGilde:SetAlpha(tab == "gilde" and 1 or 0.55)
  frame.tabVerlauf:SetAlpha(tab == "verlauf" and 1 or 0.55)

  local shown = 0
  if tab == "gilde" then
    for c, h in ipairs(heads) do
      local col = COLS[c]
      local arrow = (col.key == sortKey) and (sortDesc and " ▼" or " ▲") or ""
      h.text:SetText(col.title .. arrow)
      h.text:SetTextColor(col.key == sortKey and 1 or 0.85, col.key == sortKey and 0.82 or 0.85, col.key == sortKey and 0 or 0.85)
    end
    local list = Members()
    offset = math.max(0, math.min(offset, #list - MAX_ROWS))
    for i = 1, MAX_ROWS do
      local m = list[i + offset]
      local r = Row(i)
      r.line:Hide()
      if m then
        r.member = m
        for c, col in ipairs(COLS) do
          local txt = col.key == "name" and ((m.me and "|cffffd100" or "") .. ns.Short(m.name) .. (m.me and "|r" or "")) or col.fmt(m)
          r.cells[c]:SetText(txt); r.cells[c]:Show()
        end
        r:Show(); shown = shown + 1
      else
        r:Hide()
      end
    end
    local others = #list - 1
    frame.footer:SetText(others > 0
      and ("%d Gildenmitglieder mit Statistik · Spalte anklicken zum Sortieren · Mausrad zum Blättern"):format(#list)
      or "Noch keine Werte von anderen – die kommen, sobald sie GildenPuls ab v1.1 nutzen.")
  else
    local ev = ns.db.events
    local total = #ev
    offset = math.max(0, math.min(offset, total - MAX_ROWS))
    for i = 1, MAX_ROWS do
      local e = ev[total - offset - i + 1]
      local r = Row(i)
      r.member = nil
      for _, fs in ipairs(r.cells) do fs:Hide() end
      if e then
        r.line:SetText(("|cff999999%s|r  %s"):format(date("%d.%m. %H:%M", e.t), ns.Describe(e)))
        r.line:Show(); r:Show(); shown = shown + 1
      else
        r:Hide()
      end
    end
    frame.footer:SetText(total > 0 and ("%d Events gespeichert · Mausrad zum Blättern"):format(total) or "Noch keine Events gespeichert.")
  end
  frame:SetHeight(70 + MAX_ROWS * ROW_H + 30)
end

---------------------------------------------------------------------------
-- Fenster
---------------------------------------------------------------------------
local function TabButton(text, x, key)
  local b = CreateFrame("Button", nil, frame)
  b:SetSize(90, 20)
  b:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -30)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bg:SetColorTexture(1, 0.82, 0, 0.18)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  b.text:SetPoint("CENTER")
  b.text:SetText(text)
  b:SetScript("OnClick", function() tab = key; offset = 0; ns.RefreshWindow() end)
  return b
end

local function Create()
  frame = CreateFrame("Frame", "GildenPulsWindow", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  frame:SetSize(W, 400)
  frame:SetFrameStrata("DIALOG")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:EnableMouseWheel(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    ns.db.settings.windowPoint = { p, rp, x, y }
  end)
  frame:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3; ns.RefreshWindow() end)
  if frame.SetBackdrop then
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
    frame:SetBackdropColor(0.04, 0.04, 0.06, 0.94)
    frame:SetBackdropBorderColor(1, 0.82, 0, 0.9)
  end
  local p = ns.db.settings.windowPoint
  if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("CENTER") end
  if UISpecialFrames then table.insert(UISpecialFrames, "GildenPulsWindow") end   -- mit Esc schließen

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -9)
  title:SetText("|cffffd100GildenPuls|r  |cffffffff" .. (ns.db.guild or "") .. "|r")

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)

  frame.tabGilde = TabButton("Gilde", 12, "gilde")
  frame.tabVerlauf = TabButton("Verlauf", 106, "verlauf")

  local x = 12 + 4
  for c, col in ipairs(COLS) do
    local h = CreateFrame("Button", nil, frame)
    h:SetSize(col.w, 16)
    h:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -52)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h.text:SetPoint(col.left and "LEFT" or "RIGHT", 0, 0)
    if not col.left then h.text:SetPoint("RIGHT", -6, 0) end
    h:SetScript("OnClick", function()
      if sortKey == col.key then sortDesc = not sortDesc else sortKey, sortDesc = col.key, col.key ~= "name" end
      ns.RefreshWindow()
    end)
    if col.tip then
      h:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(col.tip, 1, 1, 1, true); GameTooltip:Show()
      end)
      h:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    heads[c] = h
    x = x + col.w
  end

  frame.footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.footer:SetPoint("BOTTOMLEFT", 12, 10)

  frame:SetScript("OnShow", function() offset = 0; ns.RefreshWindow() end)
  frame:Hide()
end

function ns.ToggleWindow(which)
  if not frame then Create() end
  if which then tab = which end
  if frame:IsShown() and not which then frame:Hide() else frame:Show(); ns.RefreshWindow() end
end

---------------------------------------------------------------------------
-- Minimap-Knopf: Links = Fenster · Rechts = Verlauf · Shift-Klick = Pop-ups verschieben · Ziehen = verschieben
---------------------------------------------------------------------------
local button

local function Place()
  local angle = math.rad(ns.db.settings.minimapAngle or 190)
  local r = (Minimap:GetWidth() / 2) + 10
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function OnDragUpdate()
  local mx, my = Minimap:GetCenter()
  local cx, cy = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  ns.db.settings.minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
  Place()
end

function ns.InitWindow()
  if not Minimap then return end
  button = CreateFrame("Button", "GildenPulsMinimapButton", Minimap)
  button:SetSize(31, 31)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local bg = button:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetSize(20, 20)
  bg:SetPoint("TOPLEFT", 7, -5)

  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetTexture("Interface\\AddOns\\GildenPuls\\icon")
  icon:SetSize(19, 19)
  icon:SetPoint("TOPLEFT", 6, -6)
  if button.CreateMaskTexture then
    local mask = button:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(icon)
    icon:AddMaskTexture(mask)
  end

  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")

  button:SetScript("OnClick", function(_, mouse)
    if mouse == "LeftButton" and IsShiftKeyDown() then
      local locked = not ns.db.settings.locked
      ns.SetLocked(locked)
      ns.Print(locked and "Position gespeichert." or "Entsperrt – Pop-up-Rahmen verschieben, dann nochmal Shift-Klick.")
    elseif mouse == "RightButton" then
      ns.ToggleWindow("verlauf")
    else
      ns.ToggleWindow()
    end
  end)
  button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", OnDragUpdate) end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("GildenPuls", unpack(GOLD))
    GameTooltip:AddLine("Linksklick: Gilden-Statistiken", 1, 1, 1)
    GameTooltip:AddLine("Rechtsklick: Verlauf", 1, 1, 1)
    GameTooltip:AddLine("Shift-Klick: Pop-ups verschieben", 1, 1, 1)
    GameTooltip:AddLine("Ziehen: Knopf verschieben", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)

  Place()
  button:SetShown(not ns.db.settings.minimapHidden)
end

function ns.ToggleMinimapButton()
  if not button then return end
  ns.db.settings.minimapHidden = not ns.db.settings.minimapHidden
  button:SetShown(not ns.db.settings.minimapHidden)
  ns.Print(ns.db.settings.minimapHidden and "Minimap-Knopf ausgeblendet (|cffffffff/gp minimap|r holt ihn zurück)." or "Minimap-Knopf eingeblendet.")
end

-- Addon-Sammelmenü neuerer Clients (falls vorhanden)
function GildenPuls_OnCompartmentClick(_, mouse)
  ns.ToggleWindow(mouse == "RightButton" and "verlauf" or nil)
end
