local cvars = { groundEffectDensity = "56", groundEffectDist = "130", particleDensity = "1",
	extShadowQuality = "4", environmentDetail = "1.25", farclip = "1057" }
local scripts, fps, chat, popups, now, combat = {}, 100, {}, 0, 0, false
local zone, sub, raid = "Orgrimmar", "Valley of Strength", 0
function GetCVar(n) return cvars[n] end
local raises = 0
function SetCVar(n, v)
  if n == "farclip" and tonumber(v) > tonumber(cvars[n]) then raises = raises + 1 end
  cvars[n] = tostring(v)
end
function GetFramerate() return type(fps) == "function" and fps() or fps end
function GetRealZoneText() return zone end
function GetSubZoneText() return sub end
function GetNumRaidMembers() return raid end
local instance = false
function IsInInstance() return instance end
function GetNumPartyMembers() return 0 end
function GetTime() return now end
function InCombatLockdown() return combat end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) chat[#chat + 1] = t end }
function CreateFrame() return { RegisterEvent = function() end, SetScript = function(_, k, f) scripts[k] = f end } end
SlashCmdList, StaticPopupDialogs = {}, {}
function StaticPopup_Show() popups = popups + 1 end
function StaticPopup_Hide() end
dofile((arg[0]:match("^(.*/)") or "") .. "Potato.lua")

local function v(n) return tonumber(cvars[n]) end
local function run(s) for _ = 1, s do now = now + 1; scripts.OnUpdate(nil, 1) end end
local function event(e) scripts.OnEvent(nil, e) end
local function go(s) sub = s; event("ZONE_CHANGED"); run(3) end
local slash = SlashCmdList.POTATO
local function fight(on) combat = on; event(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED") end

event("PLAYER_LOGIN"); run(3)
assert(PotatoDB.baseline.extShadowQuality == 4, "first login takes the baseline")

-- by default a change is for the whole zone: its other subzones get it, other zones keep the baseline
cvars.extShadowQuality = "1"; run(3)
assert(chat[#chat]:find("Settings saved for all of Orgrimmar.", 1, true), chat[#chat])
go("The Drag"); assert(v("extShadowQuality") == 1, "the zone has it")
assert(PotatoDB.places["Orgrimmar|Valley of Strength|solo"] == nil, "subzones dropped")
zone = "Durotar"; go("Razor Hill"); assert(v("extShadowQuality") == 4, "baseline elsewhere")
zone = "Orgrimmar"; go("Valley of Strength"); assert(v("extShadowQuality") == 1, "loaded on arrival")
-- a change made just before leaving is kept
cvars.environmentDetail = "0.75"; go("Valley of Honor"); go("The Drag"); assert(v("environmentDetail") == 0.75)
-- group size is part of the place, but only in an instance
raid = 25; event("RAID_ROSTER_UPDATE"); run(3); assert(v("environmentDetail") == 0.75, "outside an instance the group does not matter")
instance = true; event("PLAYER_ENTERING_WORLD"); run(3); assert(v("environmentDetail") == 1.25); instance, raid = false, 0
event("PLAYER_ENTERING_WORLD"); run(3); assert(v("environmentDetail") == 0.75)

-- /potato scope subzone: a change stays where it was made
slash("forget all"); slash("scope subzone"); assert(PotatoDB.scope == "subzone"); go("The Drag")
cvars.extShadowQuality = "1"; run(3); cvars.environmentDetail = "0.75"; run(3)
go("Valley of Honor"); assert(v("extShadowQuality") == 4 and v("environmentDetail") == 1.25, "other subzones keep the baseline")
go("The Drag"); assert(v("extShadowQuality") == 1 and v("environmentDetail") == 0.75)
-- back to the zone: the subzone's settings become the zone's, other subzones go
slash("scope zone"); cvars.extShadowQuality = "2"; run(3)
go("Valley of Honor"); assert(v("extShadowQuality") == 2 and v("environmentDetail") == 0.75, "the subzone's settings became the zone's")
slash("forget all"); go("The Drag")

-- outdoors combat changes nothing
slash("forget all"); fps = 20; fight(true); run(30); assert(v("particleDensity") == 1, "only in instances"); fight(false); run(3)

-- in an instance only particles drop, and they come back
instance = true; event("PLAYER_ENTERING_WORLD"); run(3)
fps = 30; fight(true); run(30)
assert(v("particleDensity") == 0.1 and v("extShadowQuality") == 4 and v("groundEffectDensity") == 56)
fight(false); run(3); assert(v("particleDensity") == 1 and next(PotatoDB.places) == nil, "not saved")
fps = 30; run(30); assert(v("particleDensity") == 1 and v("extShadowQuality") == 4, "nothing out of combat")

-- out and straight back in saves nothing, even if the client drops the restore
fps = 29; fight(true); run(3); fight(false); fight(true); run(3); fight(false); fight(true); fps = 100; run(3)
fight(false); cvars.particleDensity = "0.1"; run(5)
assert(v("particleDensity") == 1 and next(PotatoDB.places) == nil, "combat value not saved")
-- snap mid-fight takes the value from before the fight
fps = 29; fight(true); run(1); slash("snap"); assert(PotatoDB.baseline.particleDensity == 1); fight(false); run(3)

-- off mid-fight forgets the combat value
fps = 29; fight(true); run(1); slash("off"); fight(false); cvars.particleDensity = "0.6"; slash("snap")
assert(PotatoDB.baseline.particleDensity == 0.6); cvars.particleDensity = "1"; slash("snap"); slash("on")

fps = 59; fight(true); run(10); assert(v("particleDensity") < 1, "59 is short in combat"); fight(false); run(3)
-- under 30 in combat: straight to the lowest, at once; 60 and up: nothing
fps = 60; fight(true); run(30); assert(v("particleDensity") == 1)
fps = 29; run(1); assert(v("particleDensity") == 0.1)
fight(false); run(3); assert(v("particleDensity") == 1)

instance = false; event("PLAYER_ENTERING_WORLD"); run(3)

-- view distance: lowered at once, raised only when accepted, asked again after a minute, never around combat
now = now + 100; fps = 100; slash("forget all"); cvars.farclip = "1277"; run(3); slash("snap"); popups = 0
cvars.farclip = "727"; run(3); zone = "Durotar"; go("Razor Hill"); assert(v("farclip") == 727 and popups == 1, "baseline is higher: asks")
local view = StaticPopupDialogs.POTATO_VIEW
view.OnCancel(); run(55); assert(popups == 1); run(10); assert(popups == 2, "again after a minute")
view.OnCancel(); fight(true); run(200); assert(popups == 2, "never in combat")
fight(false); run(55); assert(popups == 2); run(10); assert(popups == 3)
view.OnAccept(); run(3); assert(v("farclip") == 1277 and popups == 3)
zone = "Orgrimmar"; go("The Drag"); assert(v("farclip") == 727, "lowering needs no question")
chat = {}; slash(""); assert(chat[1]:find("Orgrimmar, The Drag, solo (from this zone)", 1, true), chat[1])
assert(chat[1]:find("View distance: Good", 1, true), chat[1])
slash("off"); assert(v("farclip") == 1277)
print("ok")
