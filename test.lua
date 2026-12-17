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
function GetNumPartyMembers() return 0 end
function GetTime() return now end
function InCombatLockdown() return combat end
date = os.date
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) chat[#chat + 1] = t end }
function CreateFrame() return { RegisterEvent = function() end, SetScript = function(_, k, f) scripts[k] = f end } end
SlashCmdList, StaticPopupDialogs = {}, {}
function StaticPopup_Show(n) if n == "POTATO_VIEW" then popups = popups + 1 else tunePopup = true end end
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

-- a change is remembered for the place it was made in, and only there
cvars.extShadowQuality = "1"; run(3)
assert(chat[#chat]:find("Settings saved for Orgrimmar, Valley of Strength, solo. Shadows: Fair.", 1, true), chat[#chat])
go("The Drag"); zone = "Durotar"; go("Razor Hill")
assert(v("extShadowQuality") == 4, "baseline elsewhere")
zone = "Orgrimmar"; go("Valley of Strength"); assert(v("extShadowQuality") == 1, "loaded on arrival")
go("The Drag"); assert(v("extShadowQuality") == 1, "zone fallback")
cvars.extShadowQuality = "4"; run(3); go("Valley of Strength"); assert(v("extShadowQuality") == 1)
go("The Drag"); assert(v("extShadowQuality") == 4, "subzone set back to baseline overrides the zone")
-- a change made just before leaving is kept
cvars.environmentDetail = "0.75"; go("Valley of Honor"); go("The Drag"); assert(v("environmentDetail") == 0.75)
-- group size is part of the place
raid = 25; event("RAID_ROSTER_UPDATE"); run(3); assert(v("environmentDetail") == 1.25); raid = 0

-- in combat only particles drop, and they come back
slash("forget all"); fps = 30; fight(true); run(30)
assert(v("particleDensity") == 0.1 and v("extShadowQuality") == 4 and v("groundEffectDensity") == 56)
fight(false); run(3); assert(v("particleDensity") == 1 and next(PotatoDB.places) == nil, "not saved")
fps = 30; run(30); assert(v("particleDensity") == 1 and v("extShadowQuality") == 4, "nothing out of combat")

-- the combat bands do not follow /potato target
slash("target 100"); fps = 59; fight(true); run(10); assert(v("particleDensity") < 1, "59 is short in combat")
fight(false); run(3); slash("target 20"); fps = 59; fight(true); run(10); assert(v("particleDensity") < 1)
fight(false); run(3); slash("target 60")
-- under 30 in combat: straight to the lowest, at once; 60 and up: nothing
fps = 60; fight(true); run(30); assert(v("particleDensity") == 1)
fps = 29; run(1); assert(v("particleDensity") == 0.1)
fight(false); run(3); assert(v("particleDensity") == 1)

-- tune: gives up what buys FPS, keeps what does not, and saves it for the place
run(60)
fps = function() return 30 + (4 - v("extShadowQuality")) * 8 + (v("environmentDetail") < 1.25 and 12 or 0) end
slash("target 60"); slash("tune"); run(600)
assert(tunePopup and v("extShadowQuality") == 4 and not PotatoDB.places["Orgrimmar|The Drag|solo"], "only recommends")
StaticPopupDialogs.POTATO_TUNE.OnAccept()
local saved = PotatoDB.places["Orgrimmar|The Drag|solo"]
assert(fps() >= 60 and saved and saved.extShadowQuality, "holds the minimum")
assert(v("groundEffectDensity") == 56 and v("particleDensity") == 1, "worthless settings untouched")
-- tune with headroom raises until something costs too much
slash("forget"); cvars.extShadowQuality, cvars.environmentDetail = "1", "1"; run(3); slash("forget")
cvars.extShadowQuality, cvars.environmentDetail, cvars.groundEffectDensity = "1", "1", "24"
fps = function() return v("extShadowQuality") > 3 and 40 or 90 end
slash("tune"); run(1200); StaticPopupDialogs.POTATO_TUNE.OnAccept()
assert(v("extShadowQuality") == 2 and v("groundEffectDensity") == 64 and v("environmentDetail") == 1.5)
-- a fight stops tuning and restores
cvars.extShadowQuality = "1"; fps = 90; slash("tune"); run(20); fight(true); assert(v("extShadowQuality") == 1); fight(false)

-- view distance: lowered at once, raised only when accepted, asked again after a minute, never around combat
now = now + 100; fps = 100; slash("forget all"); cvars.farclip = "1277"; run(3); slash("snap"); popups = 0
cvars.farclip = "727"; run(3); go("Cleft of Shadow"); assert(v("farclip") == 727 and popups == 1, "baseline is higher: asks")
local view = StaticPopupDialogs.POTATO_VIEW
view.OnCancel(); run(55); assert(popups == 1); run(10); assert(popups == 2, "again after a minute")
view.OnCancel(); fight(true); run(200); assert(popups == 2, "never in combat")
fight(false); run(55); assert(popups == 2); run(10); assert(popups == 3)
view.OnAccept(); run(3); assert(v("farclip") == 1277 and popups == 3)
go("The Drag"); assert(v("farclip") == 727, "lowering needs no question")
chat = {}; slash(""); assert(chat[1]:find("Orgrimmar, The Drag, solo (saved for this spot)", 1, true), chat[1])
assert(chat[1]:find("View distance: Good", 1, true), chat[1])
-- tune viewdistance: only lowers, stops at the first level that holds the target, raises at most once
fight(false); now = now + 100; run(3); slash("forget all"); slash("target 60"); raises = 0
cvars.farclip = "1277"; run(3); slash("snap")
fps = function() local f = v("farclip"); return f >= 1057 and 40 or f >= 727 and 50 or f >= 507 and 70 or 90 end
tunePopup = false; slash("tune viewdistance"); run(400)
assert(v("farclip") == 507 and tunePopup and raises == 0, "lowered one level at a time, no raise")
StaticPopupDialogs.POTATO_TUNE.OnAccept(); run(3)
assert(PotatoDB.places["Orgrimmar|The Drag|solo"].farclip == 507 and raises == 0 and v("farclip") == 507, "saved")
-- declining raises it back, once
slash("forget"); cvars.farclip = "1277"; run(3); raises = 0
slash("tune viewdistance"); run(400); assert(v("farclip") == 507)
StaticPopupDialogs.POTATO_TUNE.OnCancel(); assert(v("farclip") == 1277 and raises == 1, "one raise to undo")
-- already fine: nothing is changed
fps = 90; slash("tune viewdistance"); run(100); assert(v("farclip") == 1277 and raises == 1)
-- a fight while the answer is open never raises it; the usual question follows
fps = function() return v("farclip") >= 727 and 50 or 90 end
cvars.farclip = "1277"; run(3); slash("tune viewdistance"); run(300); local lowered = v("farclip")
fight(true); assert(v("farclip") == lowered and raises == 1, "no raise in combat")
fps = 100; fight(false); now = now + 100; popups = 0; run(70); assert(popups >= 1, "asked later")
slash("off"); assert(v("farclip") == 1277)
slash("dump 2")
print("ok")
