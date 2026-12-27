local cvars = { groundEffectDensity = "56", groundEffectDist = "130", particleDensity = "1",
	extShadowQuality = "4", environmentDetail = "1.25", farclip = "1057" }
local scripts, chat, popups, now, combat = {}, {}, 0, 0, false
function CopyTable(t) local c = {}; for k, x in pairs(t) do c[k] = x end; return c end
function GetCVar(n) return cvars[n] end
local raises = 0
function SetCVar(n, v)
  if n == "particleDensity" and tonumber(v) <= 0.1 then return end -- as the client does
  if n == "farclip" and tonumber(v) > tonumber(cvars[n]) then raises = raises + 1 end
  cvars[n] = tostring(v)
end
local instance = "none"
function IsInInstance() return instance ~= "none", instance end
local dead = false
function UnitIsDeadOrGhost() return dead end
function GetTime() return now end
function InCombatLockdown() return combat end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) chat[#chat + 1] = t end }
function CreateFrame() return { RegisterEvent = function() end, SetScript = function(_, k, f) scripts[k] = f end } end
SlashCmdList, StaticPopupDialogs = {}, {}
local question, answer = nil, "OnAccept" -- the save question on screen, and what the test clicks
function StaticPopup_Show(name, what)
  if name == "POTATO_SAVE" then question = what else popups = popups + 1 end
end
function StaticPopup_Hide(name) if name == "POTATO_SAVE" then question = nil end end
dofile((arg[0]:match("^(.*/)") or "") .. "Potato.lua")

local function v(n) return tonumber(cvars[n]) end
local function run(s)
  for _ = 1, s do
    now = now + 1; scripts.OnUpdate(nil, 1)
    if question and answer then question = nil; StaticPopupDialogs.POTATO_SAVE[answer]() end
  end
end
local function event(e) scripts.OnEvent(nil, e) end
local function go(kind) instance = kind; event("PLAYER_ENTERING_WORLD"); run(3) end
local slash = SlashCmdList.POTATO
local function fight(on) combat = on; event(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED") end

-- an older version's baseline starts both profiles; its places go
PotatoDB = { baseline = { groundEffectDensity = 56, groundEffectDist = 130, particleDensity = 1,
	extShadowQuality = 4, environmentDetail = 1.25, farclip = 1057 }, places = {}, scope = "zone" }
event("PLAYER_LOGIN"); run(3)
local world, inRaid = PotatoDB.profiles.world, PotatoDB.profiles.instance
assert(world.extShadowQuality == 4 and inRaid.extShadowQuality == 4 and world ~= inRaid)
assert(PotatoDB.baseline == nil and PotatoDB.places == nil and PotatoDB.scope == nil)
-- a fresh install takes the current settings
PotatoDB = nil; event("PLAYER_LOGIN"); run(3)
assert(PotatoDB.profiles.instance.extShadowQuality == 4)

-- a change is saved for where you are, and the other profile keeps its own
go("raid"); cvars.extShadowQuality = "1"; run(3)
assert(chat[#chat]:find("Settings saved for instances.", 1, true), chat[#chat])
go("none"); assert(v("extShadowQuality") == 4, "open world")
go("raid"); assert(v("extShadowQuality") == 1, "raid")
-- dungeons and arenas count as the open world; battlegrounds as instances
for _, kind in ipairs({ "party", "arena" }) do go(kind); assert(v("extShadowQuality") == 4, kind); go("raid") end
go("none"); go("pvp"); assert(v("extShadowQuality") == 1, "battleground")
go("raid")
-- a change made just before leaving is kept
cvars.environmentDetail = "0.75"; go("none"); assert(v("environmentDetail") == 1.25)
go("raid"); assert(v("environmentDetail") == 0.75)
go("none")
-- puts both profiles back to the current open world settings
local function reset() PotatoDB.profiles = nil; event("PLAYER_LOGIN"); run(3) end

-- combat itself changes nothing
reset(); go("party"); fight(true); run(30); assert(v("particleDensity") == 1); fight(false); run(3)

-- a value that goes straight back after Potato sets it is not saved, whether at once or a moment later
cvars.particleDensity = "1"; reset(); run(10)
for _, delay in ipairs({ 0, 2 }) do
	cvars.particleDensity = "0.4"; chat = {}; slash("off"); slash("on"); run(delay); cvars.particleDensity = "0.4"; run(3)
	assert(PotatoDB.profiles.world.particleDensity == 1, "not saved")
	assert(chat[#chat]:find("went back", 1, true), chat[#chat])
	run(10); cvars.particleDensity = "1"; run(3)
end

-- nothing is saved without a yes, and the saved settings come back after a fight
cvars.extShadowQuality = "4"; reset(); run(70); answer = nil
cvars.extShadowQuality = "1"; run(3)
assert(question == "the open world", question)
run(100); assert(PotatoDB.profiles.world.extShadowQuality == 4 and v("extShadowQuality") == 1, "waits for the answer")
question = nil; StaticPopupDialogs.POTATO_SAVE.OnCancel(); run(200)
assert(PotatoDB.profiles.world.extShadowQuality == 4 and v("extShadowQuality") == 1, "declined: stays, no timed reload")
fight(true); fight(false); assert(v("extShadowQuality") == 4, "reloaded after combat"); run(3)
-- changed back before answering: nothing to ask
cvars.extShadowQuality = "1"; run(3); cvars.extShadowQuality = "4"; run(3); assert(question == nil)
-- not asked during a fight; asked afterwards, with the zone's settings loaded meanwhile
fight(true); cvars.extShadowQuality = "1"; run(3); assert(question == nil); fight(false)
assert(v("extShadowQuality") == 4, "loaded after combat"); run(1); assert(question)
answer = "OnAccept"; run(1); assert(v("extShadowQuality") == 1, "saved and applied")
cvars.extShadowQuality = "4"; run(3)

-- a saved 0.1 shows as 0.1 and is set just above it
cvars.particleDensity = "0.1"; reset(); chat = {}; slash(""); assert(chat[1]:find("Particles: 0.1,", 1, true), chat[1])
cvars.particleDensity = "1"; slash("off"); assert(v("particleDensity") == 0.1000001); slash("on")
cvars.particleDensity = "1"; run(3)

go("none")

-- view distance: lowered at once, raised only when accepted, asked again after a minute, never around combat
now = now + 100; go("raid"); cvars.farclip = "727"; run(3)
go("none"); cvars.farclip = "1277"; run(3); go("raid"); assert(v("farclip") == 727, "lowering needs no question")
popups = 0; go("none"); assert(v("farclip") == 727 and popups == 1, "open world is higher: asks")
local view = StaticPopupDialogs.POTATO_VIEW
view.OnCancel(); run(55); assert(popups == 1); run(10); assert(popups == 2, "again after a minute")
view.OnCancel(); fight(true); run(200); assert(popups == 2, "never in combat")
fight(false); run(55); assert(popups == 2); run(10); assert(popups == 3)
view.OnAccept(); run(3); assert(v("farclip") == 1277 and popups == 3)
go("raid"); assert(v("farclip") == 727)
chat = {}; slash(""); assert(chat[1]:find("Settings for instances.", 1, true), chat[1])
assert(chat[1]:find("View distance: 727", 1, true), chat[1])
slash("off"); assert(v("farclip") == 1277)
-- released to a graveyard after a wipe: asked five minutes later
slash("on"); popups = 0; dead = true; go("none"); dead = false
run(290); assert(popups == 0, "not right after a wipe"); run(10); assert(popups == 1)
print("ok")
