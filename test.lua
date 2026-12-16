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
dofile((arg[0]:match("^(.*/)") or "") .. "Potato.lua")
local now, combat = 0, false
function GetTime() return now end
function InCombatLockdown() return combat end
local function run(seconds) for _ = 1, seconds do now = now + 1; scripts.OnUpdate(nil, 1) end end

local function v(n) return tonumber(cvars[n]) end
local function event(e) scripts.OnEvent(nil, e) end
for n, x in pairs({ farclip = 1057, groundEffectDensity = 56, groundEffectDist = 130, particleDensity = 1, extShadowQuality = 4, environmentDetail = 1.25 }) do cvars[n] = tostring(x) end
event("PLAYER_LOGIN") -- first run snaps what is there
assert(PotatoDB.baseline.farclip == 1057 and #chat == 1 and v("farclip") == 1057)
run(15); fps = 70; run(100); assert(#chat == 1, "dead band")

-- heavy scene: first jump halves the scale, clutter and particles go before view distance
fps = 40; run(5)
assert(v("groundEffectDensity") == 24 and v("particleDensity") == 0.4 and v("extShadowQuality") == 3 and v("farclip") == 1057)
assert(chat[2]:find("Potato|r Lowered (40 FPS). Clutter density: High -> Low", 1, true), chat[2])
run(200); assert(v("farclip") == 727 and v("environmentDetail") == 0.75 and v("extShadowQuality") == 1, "floor")

-- light scene after combat: climbs to the top in a few jumps
event("PLAYER_REGEN_ENABLED"); local n = #chat; fps = 100; run(200)
assert(v("farclip") == 1277 and v("groundEffectDensity") == 64 and v("extShadowQuality") == 5, "top")
assert(#chat - n <= 6, "binary, not notch by notch")

-- FPS depends on shadows: must settle, not flip forever
event("ZONE_CHANGED_NEW_AREA")
local function frameRate() local s = v("extShadowQuality"); return s >= 4 and 50 or s == 3 and 70 or 100 end
for _ = 1, 600 do fps = frameRate(); run(1) end
n = #chat
for _ = 1, 600 do fps = frameRate(); run(1) end
assert(#chat == n and frameRate() == 70, "converged in the band")

fps = 30; run(100); assert(#chat == n, "background cap ignored")
run(5000); assert(#PotatoDB.log == 360, "log bounded")
-- custom, off-level baseline below the usual floor
cvars.farclip, cvars.particleDensity = "177", "0.80000001192093"
SlashCmdList.POTATO("snap")
assert(PotatoDB.baseline.farclip == 177 and PotatoDB.baseline.particleDensity == 0.8)
cvars.farclip = "1277"; event("PLAYER_LOGIN"); assert(v("farclip") == 177, "login restores baseline")
fps = 40; run(2000); assert(v("farclip") == 177 and v("particleDensity") == 0.4, "never above baseline when slow")
fps = 100; run(2000); assert(v("farclip") == 1277 and v("particleDensity") == 1, "upgrades above baseline")
SlashCmdList.POTATO("")
-- off restores the baseline and stops tweaking, across logins too
SlashCmdList.POTATO("off")
assert(v("farclip") == 177)
cvars.farclip = "1057"; event("PLAYER_LOGIN"); fps = 40; run(500)
assert(v("farclip") == 1057, "off means hands off")
SlashCmdList.POTATO(" ON "); SlashCmdList.POTATO("tolerance 30"); SlashCmdList.POTATO("tolerance 0")
assert(PotatoDB.tolerance == 30)
event("PLAYER_LOGIN"); run(15); n = #chat
fps = 100; run(59); assert(#chat == n); run(1); assert(#chat == n + 1, "raise waits twice the tolerance")
run(15); fps = 40; run(29); assert(#chat == n + 1); run(1); assert(#chat == n + 2, "lower waits the tolerance")
-- manual lowering with spare FPS: announced, then restored
SlashCmdList.POTATO("tolerance 5")
event("PLAYER_LOGIN"); run(15); fps = 100; run(100)
cvars.farclip, cvars.extShadowQuality = "177", "1"; n = #chat
run(1); assert(#chat == n + 1 and chat[#chat]:find("You changed the settings", 1, true))
run(30); assert(v("farclip") == 177, "time to snap")
run(20); assert(v("farclip") == 1277 and v("extShadowQuality") == 5, "restored")
SlashCmdList.POTATO("fps 90"); SlashCmdList.POTATO("fps 5")
assert(PotatoDB.target == 90)
run(15); n = #chat; fps = 100; run(100); assert(#chat == n, "90-110 is the band")
fps = 85; run(5); assert(#chat == n + 1 and v("farclip") < 1277, "below target lowers")
-- view distance drops any time, but never rises in combat or for 60s after
SlashCmdList.POTATO("fps 60"); event("PLAYER_LOGIN"); run(15)
fps = 100; run(200); assert(v("farclip") == 1277)
combat, fps = true, 40; run(300)
assert(v("farclip") == 177 and v("groundEffectDensity") == 24, "lowering works in combat")
fps = 100; run(300); assert(v("farclip") == 177 and v("extShadowQuality") == 5, "only view distance waits")
combat = false; event("PLAYER_REGEN_ENABLED"); run(59); assert(v("farclip") == 177, "pause after combat")
run(30); assert(v("farclip") == 1277, "rises after the pause")
combat = true; SlashCmdList.POTATO("off"); assert(v("farclip") == 177, "off may lower at once")
cvars.farclip = "100"; SlashCmdList.POTATO("off"); assert(v("farclip") == 100, "but not raise")
combat = false; event("PLAYER_REGEN_ENABLED"); run(61); assert(v("farclip") == 177, "raised later")
print("ok")
