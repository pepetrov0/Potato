local cvars = { maxFPSBk = "30", farclip = "1277", groundEffectDensity = "16" }
local scripts, fps, chat = {}, 100, {}
function GetCVar(n) return cvars[n] end
function SetCVar(n, v) cvars[n] = tostring(v) end
function GetFramerate() return fps end
function GetRealZoneText() return "Test" end
date = os.date
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) chat[#chat + 1] = t end }
function CreateFrame() return { RegisterEvent = function() end, SetScript = function(_, k, f) scripts[k] = f end } end
SlashCmdList = {}
StaticPopupDialogs = {}
local popups, shown = 0, false
function StaticPopup_Show() popups, shown = popups + 1, true end
function StaticPopup_Hide() shown = false end
dofile((arg[0]:match("^(.*/)") or "") .. "Potato.lua")
local now, combat = 0, false
function GetTime() return now end
function InCombatLockdown() return combat end
local function run(seconds) for _ = 1, seconds do now = now + 1; scripts.OnUpdate(nil, 1) end end

local function v(n) return tonumber(cvars[n]) end
local function event(e) scripts.OnEvent(nil, e) end
local function fight(on) combat = on; event(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED") end
local HIGH = { farclip = 1057, groundEffectDensity = 56, groundEffectDist = 130, particleDensity = 1, extShadowQuality = 4, environmentDetail = 1.25 }
local function login() event("PLAYER_LOGIN"); event("PLAYER_ENTERING_WORLD"); run(15) end
for n, x in pairs(HIGH) do cvars[n] = tostring(x) end
login() -- first run snaps what is there
assert(PotatoDB.baseline.farclip == 1057 and #chat == 1)
fps = 70; run(200); assert(#chat == 1, "dead band")
fps = 30; run(200); assert(#chat == 1, "background cap ignored out of combat")

-- slightly low waits the 30 s default, roaming sacrifices clutter first
fps = 50; run(29); assert(#chat == 1); run(1)
assert(v("groundEffectDensity") == 24 and v("groundEffectDist") == 105 and v("particleDensity") == 1)
assert(chat[2]:find("Potato|r Lowered (50 FPS). Clutter density: High -> Low", 1, true), chat[2])

-- a big drop as a fight starts acts within seconds, particles first
login(); fps = 30; fight(true); run(1); local n = #chat; run(1)
assert(#chat == n + 1 and v("particleDensity") == 0.4 and v("groundEffectDensity") == 40 and v("environmentDetail") == 1.25)
fps = 35; run(300)
assert(v("farclip") == 727 and v("environmentDetail") == 0.75 and v("extShadowQuality") == 1, "floor")

-- big headroom raises quickly; view distance waits out combat plus 60 s
fps = 100; run(300); assert(v("farclip") == 727, "no view distance raise in combat")
fight(false); run(59); assert(v("farclip") == 727)
run(300); assert(v("farclip") == 1277 and v("groundEffectDensity") == 64 and v("extShadowQuality") == 5, "top")

-- roaming: environment detail goes before particles
login(); fps = 50; run(30); run(15 + 30)
assert(v("environmentDetail") < 1.25 and v("particleDensity") == 1 and v("extShadowQuality") == 4)

-- load that depends on shadows settles instead of flipping
login()
local function rate() local q = v("extShadowQuality"); return q >= 4 and 50 or q == 3 and 70 or 100 end
for _ = 1, 2000 do fps = rate(); run(1) end
n = #chat
for _ = 1, 1000 do fps = rate(); run(1) end
assert(#chat == n and rate() == 70, "converged")

-- manual change: announced, time to snap, then restored
login(); fps = 100; run(1000); cvars.extShadowQuality = "1"; n = #chat
run(1); assert(chat[#chat]:find("You changed the settings", 1, true))
run(29); assert(v("extShadowQuality") == 1); run(30); assert(v("extShadowQuality") == 5)

-- custom baseline below the usual levels, and off
cvars.farclip, cvars.particleDensity = "177", "0.80000001192093"
SlashCmdList.POTATO("snap"); assert(PotatoDB.baseline.farclip == 177 and PotatoDB.baseline.particleDensity == 0.8)
login(); fps = 35; run(500); assert(v("farclip") == 177 and v("particleDensity") == 0.4)
fps = 100; run(1000); assert(v("farclip") == 1277)
fight(true); SlashCmdList.POTATO("off"); assert(v("farclip") == 177 and v("particleDensity") == 0.8)
cvars.farclip = "100"; SlashCmdList.POTATO("off"); assert(v("farclip") == 100, "no raise in combat")
fight(false); run(61); assert(v("farclip") == 177)
n = #chat; fps = 30; run(500); assert(#chat == n, "off")

SlashCmdList.POTATO("on"); SlashCmdList.POTATO("tolerance 10"); SlashCmdList.POTATO("fps 90"); SlashCmdList.POTATO("fps 5")
assert(PotatoDB.tolerance == 10 and PotatoDB.target == 90)
login(); n = #chat; fps = 100; run(100); assert(#chat == n, "90-110 is the band")
fps = 85; run(10); assert(chat[#chat]:find("Lowered", 1, true))
run(5000); assert(#PotatoDB.log <= 360, "log bounded")
-- at the background cap out of combat: ask once, silence means background
SlashCmdList.POTATO("fps 60"); login(); fps = 100; run(1000)
popups, n = 0, #chat; fps = 30; run(500)
assert(popups == 1 and #chat == n, "no answer, no change")
fps = 100; run(5); assert(not shown, "popup closed on return")
fps = 30; run(5); assert(popups == 2, "asks again after the window and a jump")
StaticPopupDialogs.POTATO_BACKGROUND.OnAccept(); run(5)
assert(#chat > n and chat[#chat]:find("Lowered", 1, true), "playing: lowers")
-- "playing" survives a brief jump, and is forgotten after the window
n = popups; fps = 100; run(1); fps = 30; run(20); assert(popups == n, "remembered")
run(500); fps = 100; run(1); fps = 30; run(5); assert(popups == n + 1, "forgotten")
print("ok")
