-- GildenPuls – Statistiken
-- Zählt pro Charakter: gelaufene Strecke, Zeit im Schlafsack, Würfe (/roll und Beute)
-- und die Wartezeit, bis ein ausgemachter Dungeon wirklich losgeht.
-- Jeder zählt nur für sich selbst und schickt seine Werte regelmäßig an die Gilde.

local ADDON, ns = ...

local YARD_M      = 0.9144   -- 1 Yard in Metern
local SAMPLE      = 0.5      -- Sekunden zwischen Positionsmessungen
local MAX_SPEED   = 60       -- Yards/s; schneller = Teleport/Ruhestein → nicht zählen
local SHARE_EVERY = 300      -- Sekunden zwischen Statistik-Updates an die Gilde
local ROLL_WINDOW = 12       -- Sekunden ohne neuen Wurf → Würfelrunde ist vorbei
local WALK_STEP_KM = 10      -- Pop-up alle 10 km zu Fuß
local SLEEP_STEP_H = 1       -- Pop-up jede volle Stunde im Schlafsack

local KEYS = { "walk", "ride", "taxi", "ghost", "sleep", "rolls", "rollWins", "lootRolls", "lootWins", "waitSec", "dungeons" }
ns.STAT_KEYS = KEYS

local dirty = false

---------------------------------------------------------------------------
-- Speicher
---------------------------------------------------------------------------
local function Mine()
  local k = ns.Key(ns.me)
  local s = ns.db.stats[k]
  if not s then s = {}; ns.db.stats[k] = s end
  for _, key in ipairs(KEYS) do s[key] = s[key] or 0 end
  return s
end
ns.MyStats = Mine

local function Km(yards) return (yards or 0) * YARD_M / 1000 end

local function FormatKm(yards)
  local km = Km(yards)
  if km < 10 then return ("%.1f km"):format(km) end
  return ("%d km"):format(math.floor(km + 0.5))
end

local function FormatTime(sec)
  sec = math.floor(sec or 0)
  local h, m = math.floor(sec / 3600), math.floor(sec % 3600 / 60)
  if h > 0 then return ("%d Std. %d Min."):format(h, m) end
  if m > 0 then return ("%d Min."):format(m) end
  return ("%d Sek."):format(sec)
end
ns.FormatTime = FormatTime
ns.FormatKm = FormatKm

---------------------------------------------------------------------------
-- Meilensteine (Pop-up bei einem selbst und bei allen in der Gilde)
---------------------------------------------------------------------------
local function Milestone(kind, before, after, step)
  local a, b = math.floor(before / step), math.floor(after / step)
  if b > a and b > 0 then
    local value = b * step
    local _, class = UnitClass("player")
    ns.Fire({ type = "STAT", kind = kind, value = value, name = ns.me, class = class })
    ns.Send(("MS;%s;%d;%s"):format(kind, value, ns.session))
    dirty = true
  end
end

function ns.OnMilestone(sender, p)
  local kind, value = p[2], tonumber(p[3])
  if (kind ~= "walk" and kind ~= "sleep") or not value then return end
  local id = "ms:" .. ns.Key(sender) .. ":" .. kind .. ":" .. value
  if ns.seenEvents[id] then return end
  ns.seenEvents[id] = true
  ns.Fire({ type = "STAT", kind = kind, value = value, name = sender, class = ns.classOf[ns.Key(sender)] })
end

---------------------------------------------------------------------------
-- 1) Strecke: zu Fuß, beritten, Flugroute, als Geist
---------------------------------------------------------------------------
local lastPos

local function SampleDistance()
  local cont, x, y = nil, nil, nil
  if ns.MyWorldPos then cont, x, y = ns.MyWorldPos() end
  if not cont then lastPos = nil; return end   -- z. B. im Dungeon: dort gibt WoW keine Position her
  local now = GetTime()
  if lastPos and lastPos.cont == cont then
    local dx, dy = x - lastPos.x, y - lastPos.y
    local d, dt = math.sqrt(dx * dx + dy * dy), now - lastPos.t
    if d > 0.05 and dt > 0 and d / dt <= MAX_SPEED then
      local kind
      if UnitOnTaxi and UnitOnTaxi("player") then kind = "taxi"
      elseif UnitIsDeadOrGhost("player") then kind = "ghost"
      elseif IsMounted and IsMounted() then kind = "ride"
      else kind = "walk" end
      local s = Mine()
      local before = s[kind]
      s[kind] = before + d
      if kind == "walk" then Milestone("walk", Km(before), Km(s.walk), WALK_STEP_KM) end
      dirty = true
    end
  end
  lastPos = { cont = cont, x = x, y = y, t = now }
end

---------------------------------------------------------------------------
-- 2) Schlafsack: erkannt über den Buff-Namen (anpassbar mit /gp schlaf add)
---------------------------------------------------------------------------
local function IsSecret(v) return issecretvalue and issecretvalue(v) or false end

local function BuffNames()
  local names = {}
  for i = 1, 40 do
    local name
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
      local ok, a = pcall(C_UnitAuras.GetBuffDataByIndex, "player", i)
      name = ok and a and a.name
    elseif UnitBuff then
      local ok, n = pcall(UnitBuff, "player", i)
      name = ok and n
    end
    if not name then break end
    if not IsSecret(name) then names[#names + 1] = name end
  end
  return names
end

local function Sleeping()
  local pats = ns.db.settings.sleepAuras
  for _, name in ipairs(BuffNames()) do
    local low = name:lower()
    for _, pat in ipairs(pats) do
      if low:find(pat, 1, true) then return true, name end
    end
  end
  return false
end

local lastSleepTick
local function SampleSleep()
  local now = GetTime()
  if Sleeping() then
    if lastSleepTick then
      local s = Mine()
      local before = s.sleep
      s.sleep = before + math.min(now - lastSleepTick, 5)
      Milestone("sleep", before / 3600, s.sleep / 3600, SLEEP_STEP_H)
      dirty = true
    end
    lastSleepTick = now
  else
    lastSleepTick = nil
  end
end

function ns.SleepCommand(arg)
  local add = arg and arg:match("^add%s+(.+)$")
  if add then
    table.insert(ns.db.settings.sleepAuras, add:lower())
    ns.Print(("Schlafsack wird jetzt auch an „%s“ erkannt."):format(add))
    return
  end
  if arg == "reset" then
    ns.db.settings.sleepAuras = { "schlafsack", "sleeping bag" }
    ns.Print("Schlafsack-Erkennung zurückgesetzt.")
    return
  end
  local on, which = Sleeping()
  ns.Print(on and ("Schlafsack erkannt (|cffffffff%s|r) – Zeit läuft."):format(which)
    or "Gerade kein Schlafsack erkannt.")
  local names = BuffNames()
  ns.Print("Deine Buffs: " .. (#names > 0 and table.concat(names, ", ") or "keine"))
  ns.Print("Gesucht wird nach: " .. table.concat(ns.db.settings.sleepAuras, ", ")
    .. " – falls der Schlafsack-Buff anders heißt: |cffffffff/gp schlaf add <Name>|r")
end

---------------------------------------------------------------------------
-- 3) Würfeln: /roll (inkl. gewonnener Runden) und Beute-Würfe (Bedarf/Gier)
---------------------------------------------------------------------------
-- Macht aus einem WoW-Text wie "%s würfelt. Ergebnis: %d (%d-%d)" ein Suchmuster
local function ToPattern(fmt)
  if not fmt then return nil end
  fmt = fmt:gsub("%%%d%$([sd])", "%%%1")                    -- "%1$s" → "%s"
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")   -- Sonderzeichen schützen
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end

local ROLL_PAT    = ToPattern(RANDOM_ROLL_RESULT)
local LOOT_WON    = ToPattern(LOOT_ROLL_YOU_WON)

local rounds = {}   -- [Bereich "1-100"] = { rolls = { [Name] = Zahl }, last = GetTime(), mine = Zahl }

local function OnSystemMessage(msg)
  if not ROLL_PAT or not msg then return end
  local who, roll, lo, hi = msg:match(ROLL_PAT)
  roll = tonumber(roll)
  if not who or not roll then return end
  local range = lo .. "-" .. hi
  local r = rounds[range]
  if not r then r = { rolls = {}, count = 0 }; rounds[range] = r end
  r.last = GetTime()
  if r.rolls[who] then return end                   -- nur der erste Wurf je Person zählt
  r.rolls[who] = roll
  r.count = r.count + 1
  if who == UnitName("player") then
    r.mine = roll
    local s = Mine()
    s.rolls = s.rolls + 1
    dirty = true
  end
end

local function CloseRounds()
  local now = GetTime()
  for range, r in pairs(rounds) do
    if now - r.last > ROLL_WINDOW then
      rounds[range] = nil
      if r.mine and r.count >= 2 then                -- gegen mindestens eine andere Person
        local best = true
        for name, v in pairs(r.rolls) do
          if name ~= UnitName("player") and v >= r.mine then best = false break end
        end
        if best then
          local s = Mine()
          s.rollWins = s.rollWins + 1
          dirty = true
        end
      end
    end
  end
end

local function OnLootMessage(msg)
  if LOOT_WON and msg and msg:match(LOOT_WON) then
    local s = Mine()
    s.lootWins = s.lootWins + 1
    dirty = true
  end
end

---------------------------------------------------------------------------
-- 4) Wartezeit beim Dungeon
--    /gp dungeon [Name] → Timer startet bei allen in der Gruppe mit GildenPuls.
--    Ohne Befehl startet er beim Betreten des Dungeons.
--    Er stoppt beim ersten Kampf im Dungeon.
---------------------------------------------------------------------------
local wait   -- { start, name, manual, inside, by }

local function InDungeon()
  local inInst, kind = IsInInstance()
  return inInst and (kind == "party" or kind == "raid")
end

local function StartWait(name, by)
  wait = { start = GetTime(), name = (name and name ~= "") and name or nil, manual = true, by = by }
  if InDungeon() then wait.inside = true end
  ns.Fire({ type = "DUNGEON", phase = "start", dungeon = wait.name, by = by })
end

function ns.CallDungeon(name)
  name = name and name:gsub(";", ","):sub(1, 40) or ""
  StartWait(name, ns.me)
  if IsInGroup() then
    local ch = (IsInRaid() and "RAID") or "PARTY"
    ns.Send(("DGN;%s;%s"):format(name, ns.session), ch, true)
    ns.Print("Dungeon ausgemacht – alle in der Gruppe mit GildenPuls sehen den Timer.")
  else
    ns.Print("Dungeon ausgemacht – Timer läuft (du bist in keiner Gruppe, also nur bei dir).")
  end
end

function ns.OnDungeonCall(sender, p)
  StartWait(p[2], sender)
end

local function CheckInstance()
  if InDungeon() then
    if not wait then wait = { start = GetTime() } end
    if not wait.inside then
      wait.inside = true
      if not wait.name then wait.name = GetRealZoneText() end
    end
  elseif wait and wait.inside then
    wait = nil                                       -- wieder draußen, ohne zu kämpfen
  end
end

local function FinishWait()
  if not (wait and wait.inside) then return end
  local secs = GetTime() - wait.start
  local w = wait
  wait = nil
  if secs < 15 or secs > 4 * 3600 then return end
  local s = Mine()
  s.waitSec = s.waitSec + secs
  s.dungeons = s.dungeons + 1
  dirty = true
  ns.Fire({ type = "DUNGEON", phase = "go", dungeon = w.name or GetRealZoneText(), wait = secs })
end

---------------------------------------------------------------------------
-- Teilen mit der Gilde
---------------------------------------------------------------------------
local function Share(force)
  if not IsInGuild() or not ns.session then return end
  if not dirty and not force then return end
  local s = Mine()
  local v = {}
  for _, key in ipairs(KEYS) do v[#v + 1] = math.floor(s[key] + 0.5) end
  ns.Send(("STAT;%s;%s"):format(table.concat(v, ";"), ns.session))
  dirty = false
end

-- STAT;walk;ride;taxi;ghost;sleep;rolls;rollWins;lootRolls;lootWins;waitSec;dungeons;session
function ns.OnStats(sender, p)
  local k = ns.Key(sender)
  if not k then return end
  local m = { name = sender, t = time() }
  for i, key in ipairs(KEYS) do m[key] = tonumber(p[i + 1]) or 0 end
  ns.db.members[k] = m
end

---------------------------------------------------------------------------
-- Anzeige im Chat
---------------------------------------------------------------------------
local function Lines(s)
  return {
    ("Strecke: |cffffffff%s|r zu Fuß · %s beritten · %s Flugroute · %s als Geist"):format(
      FormatKm(s.walk), FormatKm(s.ride), FormatKm(s.taxi), FormatKm(s.ghost)),
    ("Schlafsack: |cffffffff%s|r"):format(FormatTime(s.sleep)),
    ("Würfeln: |cffffffff%d|r× /roll (%d Runden gewonnen) · %d× Bedarf/Gier (%d× gewonnen)"):format(
      s.rolls, s.rollWins, s.lootRolls, s.lootWins),
    ("Wartezeit auf Dungeons: |cffffffff%s|r bei %d Dungeons%s"):format(
      FormatTime(s.waitSec), s.dungeons,
      s.dungeons > 0 and (" (Ø %s)"):format(FormatTime(s.waitSec / s.dungeons)) or ""),
  }
end

function ns.ShowStats(arg)
  local s, who
  if arg and arg ~= "" then
    for k, m in pairs(ns.db.members) do
      if ns.Short(m.name):lower() == arg:lower() then s, who = m, m.name break end
    end
    if not s then
      for k, m in pairs(ns.db.stats) do
        if k:match("^[^-]+") == arg:lower() then s, who = m, k break end
      end
    end
    if not s then ns.Print(("Keine Statistik von „%s“ – hat die Person GildenPuls ab v1.1?"):format(arg)) return end
  else
    s, who = Mine(), ns.me
  end
  ns.Print(("Statistik von |cffffffff%s|r:"):format(ns.Short(who)))
  for _, line in ipairs(Lines(s)) do print("  " .. line) end
end

local TOP = {
  laufen  = { key = "walk",     label = "zu Fuß gelaufen",        fmt = FormatKm },
  reiten  = { key = "ride",     label = "beritten",               fmt = FormatKm },
  geist   = { key = "ghost",    label = "als Geist gelaufen",     fmt = FormatKm },
  schlaf  = { key = "sleep",    label = "im Schlafsack",          fmt = FormatTime },
  wuerfel = { key = "rolls",    label = "mal /roll",              fmt = tostring },
  gewinne = { key = "rollWins", label = "Würfelrunden gewonnen",  fmt = tostring },
  beute   = { key = "lootWins", label = "Beute-Würfe gewonnen",   fmt = tostring },
  warten  = { key = "waitSec",  label = "auf Dungeons gewartet",  fmt = FormatTime },
}
TOP["würfel"] = TOP.wuerfel

function ns.ShowTop(arg)
  local t = TOP[(arg or ""):lower()]
  if not t then
    ns.Print("Bestenliste: |cffffffff/gp top laufen|r · reiten · geist · schlaf · wuerfel · gewinne · beute · warten")
    return
  end
  local list = {}
  local me = Mine()
  list[#list + 1] = { name = ns.me, v = me[t.key] }
  for k, m in pairs(ns.db.members) do
    if k ~= ns.Key(ns.me) then list[#list + 1] = { name = m.name, v = m[t.key] or 0 } end
  end
  table.sort(list, function(a, b) return a.v > b.v end)
  ns.Print(("Bestenliste – %s:"):format(t.label))
  for i = 1, math.min(10, #list) do
    print(("  %d. |cffffffff%s|r – %s"):format(i, ns.Short(list[i].name), t.fmt(list[i].v)))
  end
  if #list == 1 then print("  (Noch keine Werte von anderen – die kommen, sobald sie GildenPuls ab v1.1 nutzen.)") end
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------
function ns.InitStats()
  Mine()
  C_Timer.NewTicker(SAMPLE, SampleDistance)
  C_Timer.NewTicker(1, function() SampleSleep(); CloseRounds() end)
  C_Timer.NewTicker(SHARE_EVERY, function() Share(false) end)
  C_Timer.After(25, function() Share(true) end)
  CheckInstance()

  if hooksecurefunc and RollOnLoot then
    hooksecurefunc("RollOnLoot", function(_, rollType)
      if rollType == 1 or rollType == 2 then           -- 1 = Bedarf, 2 = Gier (0 = Passen)
        local s = Mine()
        s.lootRolls = s.lootRolls + 1
        dirty = true
      end
    end)
  end
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "CHAT_MSG_SYSTEM", "CHAT_MSG_LOOT", "PLAYER_ENTERING_WORLD",
                     "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_DISABLED" }) do
  f:RegisterEvent(e)
end
f:SetScript("OnEvent", function(_, event, msg)
  if not ns.db or not ns.me then return end
  if event == "CHAT_MSG_SYSTEM" then
    pcall(OnSystemMessage, msg)
  elseif event == "CHAT_MSG_LOOT" then
    pcall(OnLootMessage, msg)
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    C_Timer.After(1, CheckInstance)
  elseif event == "PLAYER_REGEN_DISABLED" then
    if InDungeon() then FinishWait() end
  end
end)
