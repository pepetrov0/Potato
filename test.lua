local cvars = { maxFPSBk = "30", farclip = "1277", groundEffectDensity = "16" }
local scripts, fps, chat = {}, 100, {}
function GetCVar(n) return cvars[n] end
function SetCVar(n, v) cvars[n] = tostring(v) end
function GetFramerate() return fps end
local zone, sub, raid, party = "Test", "", 0, 0
function GetRealZoneText() return zone end
function GetSubZoneText() return sub end
function GetNumRaidMembers() return raid end
function GetNumPartyMembers() return party end
date = os.date
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) chat[#chat + 1] = t end }
function CreateFrame() return { RegisterEvent = function() end, SetScript = function(_, k, f) scripts[k] = f end } end
SlashCmdList = {}
StaticPopupDialogs = {}
local popups, shown = 0, false
local views = 0
function StaticPopup_Show(name) if name == "POTATO_VIEW" then views = views + 1 else popups, shown = popups + 1, true end end
function StaticPopup_Hide(name) if name == "POTATO_BACKGROUND" then shown = false end end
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

-- slightly low acts once 70% of the 30 s window is bad, roaming sacrifices clutter first
fps = 50; run(20); assert(#chat == 1); run(1)
assert(v("groundEffectDensity") == 24 and v("groundEffectDist") == 130 and v("particleDensity") == 1)
assert(chat[2]:find("Potato|r Lowered (50 FPS). Clutter density: High -> Low", 1, true), chat[2])

-- a big drop as a fight starts acts within seconds, particles first
login(); fps = 30; fight(true); run(1); local n = #chat; run(1)
assert(#chat == n + 1 and v("particleDensity") == 0.4 and v("groundEffectDensity") == 56 and v("environmentDetail") == 1.25)
fps = 35; run(300)
assert(v("farclip") == 727 and v("environmentDetail") == 0.75 and v("extShadowQuality") == 1, "floor")

-- view distance is never raised unasked, and not offered during combat
fps = 100; run(300); assert(v("farclip") == 727 and views == 0)
fight(false); run(59); assert(views == 0)
run(300); assert(v("farclip") == 727 and views == 1, "asked once")
local view = StaticPopupDialogs.POTATO_VIEW
view.OnCancel(nil, nil, "timeout"); run(299); assert(views == 1); run(30); assert(views == 2, "ignored: asks again in 5 min")
view.OnCancel(nil, nil, "clicked"); run(2000); assert(views == 2, "no: quiet until the zone changes")
event("ZONE_CHANGED_NEW_AREA"); run(100); assert(views == 3)
view.OnAccept(); assert(v("farclip") == 1057, "back to the baseline in one go")
event("ZONE_CHANGED_NEW_AREA"); run(300); assert(views == 4); view.OnAccept(); assert(v("farclip") > 1057, "then above it")

-- a quick reaction never touches view distance
login(); PotatoDB.learned = { combat = {}, calm = {} }; fps = 20; fight(true)
for _ = 1, 40 do run(1) end
assert(v("farclip") == 1057 or v("groundEffectDensity") == 24, "view last")
fight(false); run(100)

-- roaming: environment detail goes before particles
login(); PotatoDB.learned = { combat = {}, calm = {} }; fps = 50; run(30); run(15 + 30); run(15 + 30)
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
fps = 100; run(1000); assert(v("farclip") == 177, "not raised unasked")
event("ZONE_CHANGED_NEW_AREA"); run(100); view.OnAccept(); assert(v("farclip") > 177)
fight(true); SlashCmdList.POTATO("off"); assert(v("farclip") == 177 and v("particleDensity") == 0.8)
cvars.farclip = "100"; SlashCmdList.POTATO("off"); assert(v("farclip") == 100, "no raise in combat")
fight(false); run(61); assert(v("farclip") == 177)
n = #chat; fps = 30; run(500); assert(#chat == n, "off")

SlashCmdList.POTATO("on"); SlashCmdList.POTATO("tolerance 10"); SlashCmdList.POTATO("cap 200"); SlashCmdList.POTATO("min 90"); SlashCmdList.POTATO("min 5")
assert(PotatoDB.tolerance == 10 and PotatoDB.target == 90)
login(); n = #chat; fps = 100; run(100); assert(#chat == n, "90-110 is the band")
fps = 85; run(10); assert(chat[#chat]:find("Lowered", 1, true))
run(5000); assert(#PotatoDB.log <= 360, "log bounded")
-- at the background cap out of combat: ask once, silence means background
SlashCmdList.POTATO("min 60"); login(); fps = 100; run(1000)
popups, n = 0, #chat; fps = 30; run(500)
assert(popups == 1 and #chat == n, "no answer, no change")
fps = 100; run(5); assert(not shown, "popup closed on return")
fps = 30; run(5); assert(popups == 2, "asks again after the window and a jump")
StaticPopupDialogs.POTATO_BACKGROUND.OnAccept(); run(5)
assert(#chat > n and chat[#chat]:find("Lowered", 1, true), "playing: lowers")
-- "playing" survives a brief jump, and is forgotten after the window
n = popups; fps = 100; run(1); fps = 30; run(20); assert(popups == n, "remembered")
run(500); fps = 100; run(1); fps = 30; run(5); assert(popups == n + 1, "forgotten")
-- learning: what actually buys FPS moves to the front, view distance stays last
login(); SlashCmdList.POTATO("forget"); SlashCmdList.POTATO("min 60"); SlashCmdList.POTATO("tolerance 30")
for _ = 1, 40 do
  login(); run(200)
  for _ = 1, 200 do fps = 36 + (5 - v("extShadowQuality")) * 8 + (v("environmentDetail") < 1.25 and 1 or 0); run(1) end
end
local learned = PotatoDB.learned.calm
assert(learned.extShadowQuality and learned.extShadowQuality.gain > 0.05, "shadows measured as valuable")
chat = {}; SlashCmdList.POTATO("")
local line; for _, c in ipairs(chat) do if c:find("(calm)", 1, true) then line = c end end
assert(line:find("view distance.", 1, true), line)
print(line)
-- mostly-bad window lowers despite single good seconds
SlashCmdList.POTATO("min 60"); SlashCmdList.POTATO("cap 100"); SlashCmdList.POTATO("forget")
login(); n = #chat
for i = 1, 40 do fps = i % 8 == 0 and 70 or 50; run(1) end
assert(#chat > n and chat[n + 1]:find("Lowered", 1, true), "one good second does not restart")
-- a learned cheap notch is raised without waiting for minimum + 20
login(); PotatoDB.learned = { calm = {} }
for _, k in ipairs({ "groundEffectDensity", "groundEffectDist", "particleDensity", "extShadowQuality", "environmentDetail" }) do PotatoDB.learned.calm[k] = { n = 9, gain = 0.02 } end
n = #chat; fps = 70; run(100); assert(#chat > n and chat[n + 1]:find("Raised", 1, true), "70 clears 65 * 1.02")
-- and an expensive one is not
login(); for _, e in pairs(PotatoDB.learned.calm) do e.gain = 0.5 end
n = #chat; fps = 85; run(100); assert(#chat == n, "85 is below 65 * 1.5")
fps = 99; run(100); assert(#chat > n, "at the cap is always spare")
-- measurements are kept from broad to specific, and the most specific trusted one wins
SlashCmdList.POTATO("forget"); zone, sub, raid = "Icecrown Citadel", "The Spire", 25
login(); fps = 40; run(30)
assert(PotatoDB.learned["calm"] and PotatoDB.learned["calm|raid25"] and PotatoDB.learned["calm|raid25|Icecrown Citadel|The Spire"], "four levels")
local function entry(g) return { n = 9, gain = g } end
PotatoDB.learned = { calm = { extShadowQuality = entry(0.5), particleDensity = entry(0.1) },
  ["calm|raid25"] = { particleDensity = entry(0.9) } }
local function before(a, b)
  chat = {}; SlashCmdList.POTATO("")
  for _, c in ipairs(chat) do
    local list = c:match("%(calm%): (.*)")
    if list then return list:find(a, 1, true) < list:find(b, 1, true) end
  end
end
assert(before("particles", "shadows"), "25-man knowledge applies in a 25-man")
raid = 0
assert(before("shadows", "particles"), "solo falls back to the general knowledge")
print("ok")
