-- WoW Classic Race Voice & UI Sound System Verification Suite (Pure Lua 5.1, Pure ASCII)
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local rootDir = testsDir .. "../"

---------------------------------------------------------------------------------------------------
-- 0. Global Audio API Stubs (installed BEFORE host_fixture boot to verify boot silence)
---------------------------------------------------------------------------------------------------
local playCalls = {}
local stopCalls = {}
local nextHandle = 100

_G.PlaySoundFile = function(fileID, channel)
	nextHandle = nextHandle + 1
	local handle = nextHandle
	playCalls[#playCalls + 1] = {
		id = fileID,
		channel = channel,
		handle = handle,
	}
	return true, handle
end

_G.StopSound = function(handle)
	stopCalls[#stopCalls + 1] = handle
end

local function clearAudioLog()
	playCalls = {}
	stopCalls = {}
end

local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local check = hostEnv.check
local app = ns.app
local Sounds = ns.Sounds
local Theme = ns.Theme
local UIConsole = ns.UIConsole

local assertions = 0
local function assertCheck(cond, msg)
	assertions = assertions + 1
	check(cond, msg)
end

local function readSource(relPath)
	local f = assert(io.open(rootDir .. relPath, "rb"), "cannot open " .. relPath)
	local src = f:read("*a")
	f:close()
	return src
end

local function toSet(list)
	local s = {}
	for _, v in ipairs(list or {}) do
		s[v] = true
	end
	return s
end

local function unionSet(a, b)
	local s = {}
	for _, v in ipairs(a or {}) do s[v] = true end
	for _, v in ipairs(b or {}) do s[v] = true end
	return s
end

local function clickCheck(cb, newVal)
	cb:SetChecked(newVal and true or false)
	cb:Click("LeftButton")
end

-- Deterministic clock and RNG helpers
local mockNow = 100
local origGetTime = Sounds._getTime
local origRandom = Sounds._random

local function setClock(t)
	mockNow = t
	Sounds._getTime = function() return mockNow end
end

local function setFixedRoll(rollVal)
	Sounds._random = function(lo, hi)
		if lo == 1 and hi == Sounds.PISSED_CHANCE_DENOM then
			return rollVal
		end
		return lo
	end
end

local function resetDefaults(keepReady)
	Sounds._ResetRuntimeState(keepReady)
	MerchantMasterDB.soundEnabled = true
	MerchantMasterDB.soundVoiceEnabled = true
	MerchantMasterDB.soundUiEnabled = true
	MerchantMasterDB.soundVoiceMode = "theme"
	MerchantMasterDB.soundRace = "goblin"
	MerchantMasterDB.soundGender = "mixed"
	MerchantMasterDB.soundChannel = "SFX"
	MerchantMasterDB.soundVoiceCooldown = 30
	if Theme and Theme.SetSkin then
		Theme.SetSkin("goblin")
	end
	setClock(100)
	setFixedRoll(50) -- no pissed trigger by default
	clearAudioLog()
end

---------------------------------------------------------------------------------------------------
-- Boot Silence Check (captured before Sounds.MarkReady fired on PLAYER_LOGIN)
---------------------------------------------------------------------------------------------------
assertCheck(type(Sounds) == "table", "ns.Sounds loaded")
assertCheck(#playCalls == 0, "Zero PlaySoundFile calls occurred during ADDON_LOADED/PLAYER_LOGIN boot, got " .. tostring(#playCalls))
assertCheck(Sounds.IsReady() == true, "PLAYER_LOGIN C_Timer.After marks Sounds ready after boot")

-- Pre-OnShow Blizzard optionsFrame verification: checks[1..10] & 2-col slash help initialized before Show()
do
	local optFrame = app.ui.optionsFrame
	assertCheck(optFrame ~= nil and optFrame:IsShown() == false,
		"optionsFrame exists and has not fired OnShow yet")
	local optChecks = {}
	for _, fr in ipairs(createdFrames) do
		if fr.GetParent and fr:GetParent() == optFrame and fr.GetObjectType and fr:GetObjectType() == "CheckButton" then
			optChecks[#optChecks + 1] = fr
		end
	end
	assertCheck(#optChecks == 10, "optionsFrame builds exactly 10 setting CheckButtons, got " .. tostring(#optChecks))
	for i = 1, #optChecks do
		local chk = optChecks[i]
		assertCheck(type(chk.get) == "function", "optionsFrame checks[" .. i .. "] has get() helper")
		assertCheck(type(chk:GetChecked()) == "boolean",
			"optionsFrame checks[" .. i .. "] has initialized boolean checked state before OnShow")
	end
	assertCheck(optChecks[1]:GetChecked() == true and optChecks[3]:GetChecked() == true
		and optChecks[8]:GetChecked() == true and optChecks[9]:GetChecked() == true,
		"optionsFrame default-true checks (1,3,8,9) initialize to true before OnShow")
	assertCheck(optChecks[10] == app.ui.optMasterSoundCheck and optChecks[10]:GetChecked() == true,
		"optionsFrame checks[10] is optMasterSoundCheck and checked before OnShow")
	local _, _, _, col2X = optChecks[6]:GetPoint(1)
	assertCheck(col2X == 395, "optionsFrame checks[6] starts column 2 at xOffset 395")
	assertCheck(app.ui.optSlashFs ~= nil and app.ui.optSlashRightFs ~= nil,
		"optionsFrame 2-column slash help FontStrings exist")
	local leftTxt = app.ui.optSlashFs:GetText() or ""
	local rightTxt = app.ui.optSlashRightFs:GetText() or ""
	assertCheck(leftTxt:find("/mm ", 1, true) ~= nil and leftTxt:find("/mm options", 1, true) ~= nil,
		"optSlashFs left column contains first-half slash commands before OnShow")
	assertCheck(rightTxt:find("/mm sounds", 1, true) ~= nil and rightTxt:find("Current UI Theme:", 1, true) ~= nil,
		"optSlashRightFs right column contains /mm sounds and theme status before OnShow")
end

---------------------------------------------------------------------------------------------------
-- 1. Data Pools, UI_SOUNDS Contract & Zero Bundled Audio Files
---------------------------------------------------------------------------------------------------
do
	local EXPECTED_RACES = {
		"goblin", "human", "night_elf", "orc", "undead",
		"dwarf", "gnome", "tauren", "troll",
	}
	assertCheck(type(Sounds.RACES) == "table" and #Sounds.RACES == 9, "Sounds.RACES defines all 9 Classic races")
	assertCheck(Sounds.PISSED_CHANCE_DENOM == 100, "PISSED_CHANCE_DENOM is exactly 100")
	assertCheck(Sounds.DEFAULT_VOICE_COOLDOWN == 30, "DEFAULT_VOICE_COOLDOWN is 30s")
	assertCheck(Sounds.CRAFT_PISSED_COOLDOWN == 15, "CRAFT_PISSED_COOLDOWN is 15s")

	local raceListKeys = {}
	for _, r in ipairs(Sounds.RACES) do
		raceListKeys[r.key] = r.label
	end

	local function validateIdArray(arr, label)
		assertCheck(type(arr) == "table" and #arr > 0, label .. " is a non-empty array")
		local seen = {}
		for i = 1, #arr do
			local id = arr[i]
			assertCheck(type(id) == "number" and id > 0 and math.floor(id) == id,
				label .. "[" .. i .. "] must be a positive integer FileDataID, got " .. tostring(id))
			assertCheck(not seen[id], label .. " has no duplicate FileDataID " .. tostring(id))
			seen[id] = true
		end
	end

	for _, raceKey in ipairs(EXPECTED_RACES) do
		assertCheck(raceListKeys[raceKey] ~= nil and type(Sounds.RACE_LABELS[raceKey]) == "string",
			"Race metadata registered for " .. raceKey)
		local rTbl = Sounds.VOICES[raceKey]
		assertCheck(type(rTbl) == "table", "Sounds.VOICES." .. raceKey .. " exists")
		for _, gender in ipairs({ "male", "female" }) do
			assertCheck(type(rTbl[gender]) == "table", raceKey .. "." .. gender .. " exists")
			validateIdArray(rTbl[gender].greeting, raceKey .. "." .. gender .. ".greeting")
			validateIdArray(rTbl[gender].farewell, raceKey .. "." .. gender .. ".farewell")
			if raceKey == "goblin" then
				validateIdArray(rTbl[gender].pissed, "goblin." .. gender .. ".pissed")
			else
				assertCheck(rTbl[gender].pissed == nil, raceKey .. "." .. gender .. " has no pissed pool (Goblin-only)")
			end
		end
	end

	local expectedUi = {
		tab = 567422,
		toggle = 567407,
		collect_done = 567428,
		craft_done = 567413,
		all_posted = 567413,
		clear_cart = 567501,
	}
	local uiCount = 0
	for k, expectedId in pairs(expectedUi) do
		assertCheck(Sounds.UI_SOUNDS[k] == expectedId,
			"UI_SOUNDS." .. k .. " == " .. tostring(expectedId) .. " (got " .. tostring(Sounds.UI_SOUNDS[k]) .. ")")
		uiCount = uiCount + 1
	end
	local actualUiCount = 0
	for _ in pairs(Sounds.UI_SOUNDS) do actualUiCount = actualUiCount + 1 end
	assertCheck(actualUiCount == uiCount, "UI_SOUNDS has exact expected key set (" .. uiCount .. " keys)")

	assertCheck(type(Sounds.PEON_CRAFT) == "table", "Sounds.PEON_CRAFT exists")
	validateIdArray(Sounds.PEON_CRAFT.open, "PEON_CRAFT.open")
	validateIdArray(Sounds.PEON_CRAFT.start, "PEON_CRAFT.start")
	assertCheck(#Sounds.PEON_CRAFT.open == 6, "PEON_CRAFT.open has 6 voice lines")
	assertCheck(#Sounds.PEON_CRAFT.start == 3, "PEON_CRAFT.start has 3 voice lines")
	assertCheck(Sounds.PEON_CRAFT.complete == 558132, "PEON_CRAFT.complete == 558132")

	-- Zero bundled audio files & pure ASCII Sounds.lua calling _G.PlaySoundFile
	local tocSrc = readSource("MerchantMaster.toc"):lower()
	local soundsSrc = readSource("Sounds.lua")
	local soundsLower = soundsSrc:lower()
	for _, ext in ipairs({ ".ogg", ".mp3", ".wav", ".flac" }) do
		assertCheck(tocSrc:find(ext, 1, true) == nil, "MerchantMaster.toc bundles zero " .. ext .. " audio files")
		assertCheck(soundsLower:find(ext, 1, true) == nil, "Sounds.lua references zero local " .. ext .. " audio files")
	end
	assertCheck(soundsSrc:find("_G.PlaySoundFile", 1, true) ~= nil, "Sounds.lua calls _G.PlaySoundFile")
	assertCheck(soundsSrc:find("_G.StopSound", 1, true) ~= nil, "Sounds.lua calls _G.StopSound")
	local nonAscii = 0
	for i = 1, #soundsSrc do
		if soundsSrc:byte(i) >= 128 then nonAscii = nonAscii + 1 end
	end
	assertCheck(nonAscii == 0, "Sounds.lua is strictly pure ASCII, got " .. tostring(nonAscii))
end

---------------------------------------------------------------------------------------------------
-- 2. Theme Alignment vs Fixed Race Override
---------------------------------------------------------------------------------------------------
do
	resetDefaults(true)

	local themeCases = {
		{ skin = "goblin",    expected = "goblin" },
		{ skin = "human",     expected = "human" },
		{ skin = "night_elf", expected = "night_elf" },
		{ skin = "orc",       expected = "orc" },
		{ skin = "undead",    expected = "undead" },
		{ skin = "standard",  expected = "goblin" },
	}
	for idx, tc in ipairs(themeCases) do
		Theme.SetSkin(tc.skin)
		Sounds.SetVoiceMode("theme")
		local resolved, mode, skinKey = Sounds.GetResolvedRace()
		assertCheck(resolved == tc.expected and mode == "theme" and skinKey == tc.skin,
			"Theme alignment for skin '" .. tc.skin .. "' resolves to '" .. tc.expected .. "', got " .. tostring(resolved))

		clearAudioLog()
		setClock(1000 + idx * 100)
		local ok, id, kind = Sounds.OnMainWindowOpen()
		local validPool = unionSet(Sounds.VOICES[tc.expected].male.greeting, Sounds.VOICES[tc.expected].female.greeting)
		assertCheck(ok == true and kind == "greeting" and validPool[id] == true,
			"OnMainWindowOpen under skin '" .. tc.skin .. "' plays " .. tc.expected .. " greeting ID")
		assertCheck(#playCalls == 1 and playCalls[1].id == id and playCalls[1].channel == "SFX",
			"PlaySoundFile called once with numeric FileDataID and SFX channel")
	end

	-- Fixed Race override ignores active UI theme
	Theme.SetSkin("human")
	Sounds.SetVoiceMode("fixed")
	for idx, fixedRace in ipairs({ "dwarf", "gnome", "tauren", "troll", "orc", "undead", "night_elf", "goblin" }) do
		Sounds.SetFixedRace(fixedRace)
		local resolved, mode, skinKey = Sounds.GetResolvedRace()
		assertCheck(resolved == fixedRace and mode == "fixed" and skinKey == "human",
			"Fixed race '" .. fixedRace .. "' overrides active 'human' skin")

		clearAudioLog()
		local okG, idG = Sounds.PreviewGreeting()
		local gPool = unionSet(Sounds.VOICES[fixedRace].male.greeting, Sounds.VOICES[fixedRace].female.greeting)
		assertCheck(okG == true and gPool[idG] == true, "Fixed race '" .. fixedRace .. "' PreviewGreeting uses its pool")

		local okF, idF = Sounds.PreviewFarewell()
		local fPool = unionSet(Sounds.VOICES[fixedRace].male.farewell, Sounds.VOICES[fixedRace].female.farewell)
		assertCheck(okF == true and fPool[idF] == true, "Fixed race '" .. fixedRace .. "' PreviewFarewell uses its pool")
	end

	-- Invalid fixed race falls back safely to goblin
	local fallback = Sounds.SetFixedRace("murloc_invalid")
	assertCheck(fallback == "goblin" and Sounds.GetFixedRace() == "goblin",
		"Invalid fixed race falls back cleanly to goblin")
end

---------------------------------------------------------------------------------------------------
-- 3. Gender Selection (male / female / mixed)
---------------------------------------------------------------------------------------------------
do
	resetDefaults(true)
	Sounds.SetVoiceMode("fixed")
	Sounds.SetFixedRace("dwarf")

	local maleG = toSet(Sounds.VOICES.dwarf.male.greeting)
	local femG = toSet(Sounds.VOICES.dwarf.female.greeting)
	local maleF = toSet(Sounds.VOICES.dwarf.male.farewell)
	local femF = toSet(Sounds.VOICES.dwarf.female.farewell)

	-- Male only
	Sounds.SetGender("male")
	for i = 1, (#Sounds.VOICES.dwarf.male.greeting + 4) do
		local okG, idG = Sounds.PreviewGreeting()
		assertCheck(okG == true and maleG[idG] == true and not femG[idG],
			"male mode greeting pick #" .. i .. " is strictly male")
		local okF, idF = Sounds.PreviewFarewell()
		assertCheck(okF == true and maleF[idF] == true and not femF[idF],
			"male mode farewell pick #" .. i .. " is strictly male")
	end

	-- Female only
	Sounds.SetGender("female")
	for i = 1, (#Sounds.VOICES.dwarf.female.greeting + 4) do
		local okG, idG = Sounds.PreviewGreeting()
		assertCheck(okG == true and femG[idG] == true and not maleG[idG],
			"female mode greeting pick #" .. i .. " is strictly female")
		local okF, idF = Sounds.PreviewFarewell()
		assertCheck(okF == true and femF[idF] == true and not maleF[idF],
			"female mode farewell pick #" .. i .. " is strictly female")
	end

	-- Mixed covers both male and female across one full cycle
	Sounds.SetGender("mixed")
	local sawMale, sawFemale = false, false
	local totalMixed = #Sounds.VOICES.dwarf.male.greeting + #Sounds.VOICES.dwarf.female.greeting
	for i = 1, totalMixed do
		local okG, idG = Sounds.PreviewGreeting()
		assertCheck(okG == true and (maleG[idG] == true or femG[idG] == true),
			"mixed mode pick #" .. i .. " belongs to male or female pool")
		if maleG[idG] then sawMale = true end
		if femG[idG] then sawFemale = true end
	end
	assertCheck(sawMale and sawFemale, "mixed gender mode plays across both male and female pools")

	-- Goblin pissed also respects male / female gender selection
	local gobMaleP = toSet(Sounds.VOICES.goblin.male.pissed)
	local gobFemP = toSet(Sounds.VOICES.goblin.female.pissed)
	Sounds.SetVoiceMode("theme")
	if Theme and Theme.SetSkin then Theme.SetSkin("goblin") end
	Sounds.MarkReady()
	setFixedRoll(1)
	setClock(100)
	Sounds.SetGender("male")
	local okPM, idPM, kPM = Sounds.OnMainWindowOpen()
	assertCheck(okPM == true and kPM == "pissed" and gobMaleP[idPM] == true and not gobFemP[idPM],
		"Goblin pissed respects male gender")
	setClock(200)
	Sounds.SetGender("female")
	local okPF, idPF, kPF = Sounds.OnMainWindowOpen()
	assertCheck(okPF == true and kPF == "pissed" and gobFemP[idPF] == true and not gobMaleP[idPF],
		"Goblin pissed respects female gender")
	setFixedRoll(50)
end

---------------------------------------------------------------------------------------------------
-- 4. Independent Toggle Matrix (Master, Voice, UI)
---------------------------------------------------------------------------------------------------
do
	-- 4A. Master = false silences EVERYTHING (including Preview*) and calls StopSound
	resetDefaults(true)
	local okStart, _ = Sounds.PreviewGreeting()
	assertCheck(okStart == true and #playCalls == 1, "Active voice started before Master mute")
	local activeHandle = playCalls[1].handle
	clearAudioLog()

	Sounds.SetEnabled(false)
	assertCheck(#stopCalls == 1 and stopCalls[1] == activeHandle,
		"Turning Master off calls StopSound on active voice handle")

	clearAudioLog()
	setFixedRoll(1) -- Goblin + roll 1
	assertCheck(Sounds.OnMainWindowOpen() == false, "Master=false blocks OnMainWindowOpen")
	assertCheck(Sounds.OnMainWindowClose() == false, "Master=false blocks OnMainWindowClose")
	assertCheck(Sounds.OnTabSwitch() == false, "Master=false blocks OnTabSwitch")
	assertCheck(Sounds.OnHelperOpen() == false, "Master=false blocks OnHelperOpen")
	assertCheck(Sounds.OnCollectRefresh() == false, "Master=false blocks OnCollectRefresh")
	assertCheck(Sounds.OnCartCleared() == false, "Master=false blocks OnCartCleared")
	assertCheck(Sounds.OnCollectAllDone(4) == false, "Master=false blocks OnCollectAllDone")
	assertCheck(Sounds.OnCraftTaskStep() == false, "Master=false blocks OnCraftTaskStep")
	assertCheck(Sounds.OnCraftTaskListOpen() == false, "Master=false blocks OnCraftTaskListOpen")
	assertCheck(Sounds.OnCraftTaskStart() == false, "Master=false blocks OnCraftTaskStart")
	assertCheck(Sounds.OnCraftCycleComplete() == false, "Master=false blocks OnCraftCycleComplete")
	assertCheck(Sounds.OnAllPosted() == false, "Master=false blocks OnAllPosted")
	local pOk1, _, pDesc1 = Sounds.PreviewGreeting()
	local pOk2, _, pDesc2 = Sounds.PreviewFarewell()
	local pOk4, _, pDesc4 = Sounds.PreviewUiClick()
	assertCheck(pOk1 == false and pDesc1 == "muted", "Master=false blocks PreviewGreeting with 'muted'")
	assertCheck(pOk2 == false and pDesc2 == "muted", "Master=false blocks PreviewFarewell with 'muted'")
	assertCheck(pOk4 == false and pDesc4 == "muted", "Master=false blocks PreviewUiClick with 'muted'")
	assertCheck(#playCalls == 0, "Master=false produces strictly 0 PlaySoundFile calls everywhere")

	-- 4B. Master = true, Voice = false, UI = true
	resetDefaults(true)
	local okV0 = Sounds.PreviewGreeting()
	assertCheck(okV0 == true, "Voice played before Voice=false toggle")
	local hVoice = playCalls[1].handle
	clearAudioLog()

	Sounds.SetVoiceEnabled(false)
	assertCheck(#stopCalls == 1 and stopCalls[1] == hVoice,
		"Turning Voice off calls StopSound on active voice handle")
	Sounds.SetUiEnabled(true)
	setFixedRoll(1) -- even with Goblin + roll==1, voices must stay silent

	clearAudioLog()
	assertCheck(Sounds.OnMainWindowOpen() == false, "Voice=false blocks OnMainWindowOpen")
	assertCheck(Sounds.OnMainWindowClose() == false, "Voice=false blocks OnMainWindowClose")
	assertCheck(Sounds.OnCraftTaskListOpen() == false, "Voice=false blocks OnCraftTaskListOpen")
	assertCheck(Sounds.OnCraftTaskStart() == false, "Voice=false blocks OnCraftTaskStart")
	assertCheck(Sounds.OnCraftTaskStep() == false, "Voice=false blocks OnCraftTaskStep pissed")
	assertCheck(#playCalls == 0, "Voice=false produces 0 voice calls")

	local okTab, idTab = Sounds.OnTabSwitch()
	local okHelp, idHelp = Sounds.OnHelperOpen()
	local okRef, idRef = Sounds.OnCollectRefresh()
	local okCol, idCol = Sounds.OnCollectAllDone(2)
	local okPost, idPost = Sounds.OnAllPosted()
	local okClr, idClr, kindClr = Sounds.OnCartCleared()
	local okCrDone, uiCrId, voiceCrId = Sounds.OnCraftCycleComplete()
	assertCheck(okTab and idTab == 567422, "Voice=false + UI=true plays OnTabSwitch (567422)")
	assertCheck(okHelp and idHelp == 567422, "Voice=false + UI=true plays OnHelperOpen (567422)")
	assertCheck(okRef and idRef == 567407, "Voice=false + UI=true plays OnCollectRefresh (567407)")
	assertCheck(okCol and idCol == 567428, "Voice=false + UI=true plays OnCollectAllDone (567428)")
	assertCheck(okPost and idPost == 567413, "Voice=false + UI=true plays OnAllPosted (567413)")
	assertCheck(okClr and idClr == 567501 and kindClr == "ui",
		"Voice=false + UI=true OnCartCleared skips Goblin pissed and plays 567501")
	assertCheck(okCrDone and uiCrId == 567413 and voiceCrId == nil,
		"Voice=false + UI=true OnCraftCycleComplete plays craft_done (567413) with no voice")
	assertCheck(#playCalls == 7, "Voice=false + UI=true fired exactly 7 UI sounds")

	-- 4C. Master = true, Voice = true, UI = false
	resetDefaults(true)
	Sounds.SetVoiceEnabled(true)
	Sounds.SetUiEnabled(false)
	clearAudioLog()

	assertCheck(Sounds.OnTabSwitch() == false, "UI=false blocks OnTabSwitch")
	assertCheck(Sounds.OnHelperOpen() == false, "UI=false blocks OnHelperOpen")
	assertCheck(Sounds.OnCollectRefresh() == false, "UI=false blocks OnCollectRefresh")
	assertCheck(Sounds.OnCollectAllDone(5) == false, "UI=false blocks OnCollectAllDone")
	assertCheck(Sounds.OnAllPosted() == false, "UI=false blocks OnAllPosted")
	setFixedRoll(2)
	assertCheck(Sounds.OnCartCleared() == false, "Voice=true + UI=false OnCartCleared falls silent when roll ~= 1")
	assertCheck(#playCalls == 0, "UI=false blocked all UI clicks before craft completion")

	-- Voices, Peon craft lines, and Goblin pissed (roll==1) still play when Voice=true, UI=false
	local gobPissed = unionSet(Sounds.VOICES.goblin.male.pissed, Sounds.VOICES.goblin.female.pissed)
	local peonOpenSet = toSet(Sounds.PEON_CRAFT.open)
	local peonStartSet = toSet(Sounds.PEON_CRAFT.start)
	local okO, idO, kindO = Sounds.OnMainWindowOpen()
	local okC, idC, kindC = Sounds.OnMainWindowClose()
	local okPO, idPO, kindPO = Sounds.OnCraftTaskListOpen()
	local okPS, idPS, kindPS = Sounds.OnCraftTaskStart()
	assertCheck(okO and kindO == "greeting", "Voice=true + UI=false plays OnMainWindowOpen greeting")
	assertCheck(okC and kindC == "farewell", "Voice=true + UI=false plays OnMainWindowClose farewell")
	assertCheck(okPO and kindPO == "peon_open" and peonOpenSet[idPO] == true,
		"Voice=true + UI=false plays OnCraftTaskListOpen Peon line")
	assertCheck(okPS and kindPS == "peon_start" and peonStartSet[idPS] == true,
		"Voice=true + UI=false plays OnCraftTaskStart Peon line")

	setFixedRoll(1)
	clearAudioLog()
	local okClrP, idClrP, kindClrP = Sounds.OnCartCleared()
	assertCheck(okClrP and kindClrP == "pissed" and gobPissed[idClrP] == true and #playCalls == 1,
		"Voice=true + UI=false OnCartCleared plays Goblin pissed when roll == 1")
	clearAudioLog()
	setClock(300)
	local okStepP, idStepP, kindStepP = Sounds.OnCraftTaskStep()
	assertCheck(okStepP and kindStepP == "pissed" and gobPissed[idStepP] == true and #playCalls == 1,
		"Voice=true + UI=false OnCraftTaskStep plays Goblin pissed when roll == 1")
	clearAudioLog()
	setClock(320)
	local okCycP, cycUiId, cycVoiceId = Sounds.OnCraftCycleComplete()
	assertCheck(okCycP and cycUiId == nil and cycVoiceId == 558132 and #playCalls == 1,
		"Voice=true + UI=false OnCraftCycleComplete plays Peon Work complete (558132) only (no UI chime)")
end

---------------------------------------------------------------------------------------------------
-- 5. Startup Silence Guard (before vs after MarkReady, Preview* bypass)
---------------------------------------------------------------------------------------------------
do
	resetDefaults(false) -- bootReady = false
	assertCheck(Sounds.IsReady() == false, "_ResetRuntimeState(false) clears bootReady")
	setFixedRoll(1)

	assertCheck(Sounds.OnMainWindowOpen() == false, "Pre-ready blocks OnMainWindowOpen")
	assertCheck(Sounds.OnMainWindowClose() == false, "Pre-ready blocks OnMainWindowClose")
	assertCheck(Sounds.OnTabSwitch() == false, "Pre-ready blocks OnTabSwitch")
	assertCheck(Sounds.OnHelperOpen() == false, "Pre-ready blocks OnHelperOpen")
	assertCheck(Sounds.OnCollectRefresh() == false, "Pre-ready blocks OnCollectRefresh")
	assertCheck(Sounds.OnCartCleared() == false, "Pre-ready blocks OnCartCleared")
	assertCheck(Sounds.OnCollectAllDone(2) == false, "Pre-ready blocks OnCollectAllDone")
	assertCheck(Sounds.OnCraftTaskStep() == false, "Pre-ready blocks OnCraftTaskStep")
	assertCheck(Sounds.OnCraftTaskListOpen() == false, "Pre-ready blocks OnCraftTaskListOpen")
	assertCheck(Sounds.OnCraftTaskStart() == false, "Pre-ready blocks OnCraftTaskStart")
	assertCheck(Sounds.OnCraftCycleComplete() == false, "Pre-ready blocks OnCraftCycleComplete")
	assertCheck(Sounds.OnAllPosted() == false, "Pre-ready blocks OnAllPosted")
	assertCheck(#playCalls == 0, "Zero runtime sounds played before Sounds.MarkReady()")

	-- Preview* bypasses bootReady guard
	local okPG, idPG = Sounds.PreviewGreeting()
	local okPF, idPF = Sounds.PreviewFarewell()
	local okPU, idPU = Sounds.PreviewUiClick()
	assertCheck(okPG and idPG ~= nil, "PreviewGreeting bypasses boot silence guard")
	assertCheck(okPF and idPF ~= nil, "PreviewFarewell bypasses boot silence guard")
	assertCheck(okPU and idPU == 567422, "PreviewUiClick bypasses boot silence guard")
	assertCheck(#playCalls == 3, "All 3 Preview* calls played while bootReady == false")

	-- After MarkReady(), runtime triggers play normally
	clearAudioLog()
	setFixedRoll(50)
	Sounds.MarkReady()
	assertCheck(Sounds.IsReady() == true, "Sounds.MarkReady() sets IsReady() == true")
	local okOpen, idOpen = Sounds.OnMainWindowOpen()
	local okTab, idTab = Sounds.OnTabSwitch()
	assertCheck(okOpen and idOpen ~= nil and okTab and idTab == 567422 and #playCalls == 2,
		"Runtime triggers play after Sounds.MarkReady()")
end

---------------------------------------------------------------------------------------------------
-- 6. Cooldowns (30s Independent Open/Exit) & Voice Overlap / StopSound
---------------------------------------------------------------------------------------------------
do
	resetDefaults(true)
	setFixedRoll(50)

	-- Exact timeline: t=100 open plays; t=110 open skipped; t=110 exit plays; t=120 exit skipped; t=131 open plays
	setClock(100)
	local ok1, id1, k1 = Sounds.OnMainWindowOpen()
	assertCheck(ok1 == true and k1 == "greeting" and #playCalls == 1, "t=100: OnMainWindowOpen plays")
	local h1 = playCalls[1].handle

	-- UI click while voice h1 is active must NOT call StopSound
	local okUi1 = Sounds.OnTabSwitch()
	assertCheck(okUi1 == true and #playCalls == 2 and #stopCalls == 0,
		"UI click does NOT call StopSound on active voice handle")

	-- t=110 open skipped (only 10s elapsed < 30s)
	setClock(110)
	local ok2 = Sounds.OnMainWindowOpen()
	assertCheck(ok2 == false and #playCalls == 2 and #stopCalls == 0,
		"t=110: OnMainWindowOpen skipped within 30s cooldown")

	-- Preview bypasses active cooldown
	local okPrev = Sounds.PreviewGreeting()
	assertCheck(okPrev == true and #playCalls == 3 and #stopCalls == 1 and stopCalls[1] == h1,
		"PreviewGreeting bypasses active open cooldown and stops prior voice handle h1")
	local hPrev = playCalls[3].handle

	-- t=110 exit plays independently of open cooldown, and stops prior voice handle hPrev
	local ok3, id3, k3 = Sounds.OnMainWindowClose()
	assertCheck(ok3 == true and k3 == "farewell" and #playCalls == 4,
		"t=110: OnMainWindowClose plays independently of open cooldown")
	assertCheck(#stopCalls == 2 and stopCalls[2] == hPrev,
		"Playing new voice stops prior voice handle via StopSound")
	local h3 = playCalls[4].handle

	-- Another UI click must NOT kill h3 or overwrite lastVoiceHandle
	local okUi2 = Sounds.OnCollectRefresh()
	assertCheck(okUi2 == true and #stopCalls == 2,
		"OnCollectRefresh UI sound does NOT kill voice handle h3")

	-- t=120 exit skipped (only 10s since exit at t=110)
	setClock(120)
	local ok4 = Sounds.OnMainWindowClose()
	assertCheck(ok4 == false and #playCalls == 5, "t=120: OnMainWindowClose skipped within 30s exit cooldown")

	-- t=131 open plays again (31s since open at t=100) and stops h3
	setClock(131)
	local ok5, id5, k5 = Sounds.OnMainWindowOpen()
	assertCheck(ok5 == true and k5 == "greeting" and #playCalls == 6,
		"t=131: OnMainWindowOpen plays again after 30s cooldown")
	assertCheck(#stopCalls == 3 and stopCalls[3] == h3,
		"t=131 open voice stops prior voice handle h3 (proving UI click preserved lastVoiceHandle)")

	-- t=140 exit plays again (exact 30s boundary after t=110)
	setClock(140)
	local ok6, _, k6 = Sounds.OnMainWindowClose()
	assertCheck(ok6 == true and k6 == "farewell",
		"t=140: OnMainWindowClose plays again at exact 30s cooldown boundary")
end

---------------------------------------------------------------------------------------------------
-- 7. Shuffle-Bag Anti-Repeat Across Consecutive Cycles
---------------------------------------------------------------------------------------------------
do
	resetDefaults(true)
	Sounds.SetVoiceMode("fixed")
	Sounds.SetFixedRace("goblin")
	Sounds.SetGender("male")

	-- Deterministic PRNG (LCG) across 4 complete cycles of goblin male farewell (6 items)
	local seed = 42
	Sounds._random = function(lo, hi)
		seed = (seed * 1103515245 + 12345) % 2147483648
		return lo + (seed % (hi - lo + 1))
	end

	local pool = Sounds.VOICES.goblin.male.farewell
	local poolSize = #pool
	local picks = {}
	for i = 1, poolSize * 4 do
		local ok, id = Sounds.PreviewFarewell()
		assertCheck(ok == true and id ~= nil, "Shuffle-bag farewell draw #" .. i .. " succeeded")
		picks[i] = id
		if i > 1 then
			assertCheck(picks[i] ~= picks[i - 1],
				"No back-to-back repeat at draw #" .. i .. " (" .. tostring(picks[i]) .. ")")
		end
	end

	-- Each full cycle of length poolSize must contain every item exactly once
	for cycle = 0, 3 do
		local seen = {}
		local distinct = 0
		for offset = 1, poolSize do
			local id = picks[cycle * poolSize + offset]
			if not seen[id] then
				seen[id] = true
				distinct = distinct + 1
			end
		end
		assertCheck(distinct == poolSize,
			"Shuffle-bag cycle #" .. (cycle + 1) .. " visits all " .. poolSize .. " unique lines without repeats")
	end

	-- Adversarial identity-shuffle RNG (always returns hi, so bag ends with last element):
	-- boundary swap MUST still prevent back-to-back repeat when bag refills!
	Sounds._ResetRuntimeState(true)
	Sounds._random = function(_, hi) return hi end
	local advPicks = {}
	for i = 1, poolSize * 3 do
		local ok, id = Sounds.PreviewFarewell()
		assertCheck(ok == true, "Adversarial shuffle-bag draw #" .. i .. " succeeded")
		advPicks[i] = id
		if i > 1 then
			assertCheck(advPicks[i] ~= advPicks[i - 1],
				"Boundary swap prevents back-to-back repeat under adversarial RNG at draw #" .. i)
		end
	end
end

---------------------------------------------------------------------------------------------------
-- 8. Exact 1-in-100 Goblin-Only Pissed Easter Egg
---------------------------------------------------------------------------------------------------
do
	resetDefaults(true)
	local gobPissed = unionSet(Sounds.VOICES.goblin.male.pissed, Sounds.VOICES.goblin.female.pissed)
	local gobGreet = unionSet(Sounds.VOICES.goblin.male.greeting, Sounds.VOICES.goblin.female.greeting)
	local gobFare = unionSet(Sounds.VOICES.goblin.male.farewell, Sounds.VOICES.goblin.female.farewell)

	-- Verify exact (1, 100) RNG bounds passed to Sounds._random
	local lastRollLo, lastRollHi = nil, nil
	local forcedRoll = 1
	Sounds._random = function(lo, hi)
		if hi == 100 then
			lastRollLo, lastRollHi = lo, hi
			return forcedRoll
		end
		return lo
	end

	-- 8A. Goblin + roll == 1 triggers Goblin pissed on Open, Exit, Clear Cart (skips 567501), Craft step (15s guard), Craft complete
	setClock(500)
	clearAudioLog()
	local okO, idO, kindO = Sounds.OnMainWindowOpen()
	assertCheck(lastRollLo == 1 and lastRollHi == 100, "Pissed roll uses exact (1, 100) bounds")
	assertCheck(okO and kindO == "pissed" and gobPissed[idO] == true and #playCalls == 1,
		"Goblin roll==1 triggers Goblin pissed on Open")

	clearAudioLog()
	local okE, idE, kindE = Sounds.OnMainWindowClose()
	assertCheck(okE and kindE == "pissed" and gobPissed[idE] == true and #playCalls == 1,
		"Goblin roll==1 triggers Goblin pissed on Exit")

	clearAudioLog()
	local okCC, idCC, kindCC = Sounds.OnCartCleared()
	assertCheck(okCC and kindCC == "pissed" and gobPissed[idCC] == true and #playCalls == 1 and playCalls[1].id ~= 567501,
		"Goblin roll==1 triggers Goblin pissed on Clear Cart and skips 567501 purse-close")

	-- Craft task step respects 15s guard
	clearAudioLog()
	setClock(600)
	local okCS1, idCS1, kindCS1 = Sounds.OnCraftTaskStep()
	assertCheck(okCS1 and kindCS1 == "pissed" and gobPissed[idCS1] == true and #playCalls == 1,
		"Goblin roll==1 triggers Goblin pissed on Craft task step at t=600")

	setClock(610) -- only 10s elapsed (< 15s guard)
	clearAudioLog()
	local okCS2 = Sounds.OnCraftTaskStep()
	assertCheck(okCS2 == false and #playCalls == 0,
		"Craft task step respects 15s guard at t=610 (silent even with roll==1)")

	-- Craft cycle complete during 15s craft-pissed guard still plays craft_done (567413) + Peon Work complete (558132), no Goblin pissed
	clearAudioLog()
	local okCycGuarded, uiGId, voiceGId = Sounds.OnCraftCycleComplete()
	assertCheck(okCycGuarded and uiGId == 567413 and voiceGId == 558132 and not gobPissed[voiceGId] and #playCalls == 2,
		"Craft cycle complete inside 15s guard plays 567413 + 558132 (Work complete)")

	-- After 15s guard expires (t=615), Craft task step triggers again
	setClock(615)
	clearAudioLog()
	local okCS3, idCS3, kindCS3 = Sounds.OnCraftTaskStep()
	assertCheck(okCS3 and kindCS3 == "pissed" and gobPissed[idCS3] == true and #playCalls == 1,
		"Craft task step triggers again at t=615 once 15s guard elapses")

	-- After 15s guard expires (t=630), Craft cycle complete still plays 567413 + Peon Work complete (558132)
	setClock(630)
	clearAudioLog()
	local okCyc, uiCycId, voiceCycId = Sounds.OnCraftCycleComplete()
	assertCheck(okCyc and uiCycId == 567413 and voiceCycId == 558132 and #playCalls == 2,
		"Craft cycle complete plays 567413 + 558132 (Work complete)")

	-- 8B. Goblin + roll == 2 does NOT trigger pissed; Clear Cart plays 567501
	forcedRoll = 2
	setClock(700)
	clearAudioLog()
	local okO2, idO2, kindO2 = Sounds.OnMainWindowOpen()
	assertCheck(okO2 and kindO2 == "greeting" and gobGreet[idO2] == true,
		"Goblin roll==2 on Open plays normal greeting")
	local okE2, idE2, kindE2 = Sounds.OnMainWindowClose()
	assertCheck(okE2 and kindE2 == "farewell" and gobFare[idE2] == true,
		"Goblin roll==2 on Exit plays normal farewell")
	clearAudioLog()
	local okCC2, idCC2, kindCC2 = Sounds.OnCartCleared()
	assertCheck(okCC2 and idCC2 == 567501 and kindCC2 == "ui" and #playCalls == 1 and playCalls[1].id == 567501,
		"Goblin roll==2 on Clear Cart plays 567501 purse-close")
	clearAudioLog()
	assertCheck(Sounds.OnCraftTaskStep() == false and #playCalls == 0,
		"Goblin roll==2 on Craft task step is silent")
	clearAudioLog()
	local okCyc2, uiCyc2, voiceCyc2 = Sounds.OnCraftCycleComplete()
	assertCheck(okCyc2 and uiCyc2 == 567413 and voiceCyc2 == 558132 and #playCalls == 2,
		"Goblin roll==2 on Craft cycle complete plays 567413 + 558132 (Work complete)")

	-- 8C. Non-Goblin resolved race + roll == 1 NEVER triggers Goblin pissed anywhere
	forcedRoll = 1
	for idx, nonGobRace in ipairs({ "orc", "human", "night_elf", "undead", "dwarf", "gnome", "tauren", "troll" }) do
		Sounds.SetVoiceMode("fixed")
		Sounds.SetFixedRace(nonGobRace)
		setClock(1000 + idx * 100)
		clearAudioLog()

		local raceG = unionSet(Sounds.VOICES[nonGobRace].male.greeting, Sounds.VOICES[nonGobRace].female.greeting)
		local raceF = unionSet(Sounds.VOICES[nonGobRace].male.farewell, Sounds.VOICES[nonGobRace].female.farewell)

		local okNO, idNO, kNO = Sounds.OnMainWindowOpen()
		assertCheck(okNO and kNO == "greeting" and raceG[idNO] == true and not gobPissed[idNO],
			nonGobRace .. " + roll==1 Open plays race greeting, never Goblin pissed")

		local okNE, idNE, kNE = Sounds.OnMainWindowClose()
		assertCheck(okNE and kNE == "farewell" and raceF[idNE] == true and not gobPissed[idNE],
			nonGobRace .. " + roll==1 Exit plays race farewell, never Goblin pissed")

		clearAudioLog()
		local okNCC, idNCC, kNCC = Sounds.OnCartCleared()
		assertCheck(okNCC and idNCC == 567501 and kNCC == "ui" and not gobPissed[idNCC],
			nonGobRace .. " + roll==1 Clear Cart plays 567501, never Goblin pissed")

		clearAudioLog()
		assertCheck(Sounds.OnCraftTaskStep() == false and #playCalls == 0,
			nonGobRace .. " + roll==1 Craft task step never plays Goblin pissed")

		clearAudioLog()
		local okNCyc, nUiId, nVoiceId = Sounds.OnCraftCycleComplete()
		assertCheck(okNCyc and nUiId == 567413 and nVoiceId == 558132 and #playCalls == 2,
			nonGobRace .. " + roll==1 Craft cycle complete plays 567413 + Work complete (558132), never Goblin pissed")
	end

	-- 8D. Hidden Easter egg has no user toggle/preview API and respects Voice toggle
	assertCheck(Sounds.IsPissedEnabled == nil and Sounds.SetPissedEnabled == nil and Sounds.PreviewGoblinPissed == nil,
		"Hidden Goblin Easter egg exposes no toggle or preview tester APIs")
	Sounds.SetVoiceMode("theme")
	Theme.SetSkin("goblin")
	MerchantMasterDB.soundPissedEnabled = false -- legacy SavedVariables flag ignored when hidden
	setClock(3000)
	clearAudioLog()
	local okLegO, idLegO, kLegO = Sounds.OnMainWindowOpen()
	assertCheck(okLegO and kLegO == "pissed" and gobPissed[idLegO] == true,
		"Legacy DB.soundPissedEnabled=false no longer blocks hidden Goblin Easter egg")

	Sounds.SetVoiceEnabled(false)
	setClock(3100)
	clearAudioLog()
	assertCheck(Sounds.OnMainWindowOpen() == false,
		"Voice disabled blocks hidden Goblin Easter egg on Open")
	clearAudioLog()
	local okOffCC, idOffCC, kOffCC = Sounds.OnCartCleared()
	assertCheck(okOffCC and idOffCC == 567501 and kOffCC == "ui",
		"Voice disabled on Goblin + roll==1 Clear Cart plays 567501")
	assertCheck(Sounds.OnCraftTaskStep() == false,
		"Voice disabled on Goblin + roll==1 Craft task step is silent")
	Sounds.SetVoiceEnabled(true)
	MerchantMasterDB.soundPissedEnabled = nil
end

---------------------------------------------------------------------------------------------------
-- 9. Specific Hooked Runtime Triggers
---------------------------------------------------------------------------------------------------
do
	resetDefaults(true)
	setFixedRoll(50)
	local OrderFlow = app.orderFlow
	assertCheck(type(OrderFlow) == "table", "app.orderFlow exists")

	-- 9A. Main Window Show / Hide hooks
	app.panel:Hide()
	clearAudioLog()
	setClock(4000)
	app.panel:Show()
	assertCheck(#playCalls == 1, "app.panel:Show() triggers OnMainWindowOpen voice")
	clearAudioLog()
	app.panel:Hide()
	assertCheck(#playCalls == 1, "app.panel:Hide() triggers OnMainWindowClose voice")

	-- 9B. Stage 2 Collect Refresh button -> 567407
	assertCheck(app.ui.cartBuyerModal and app.ui.cartBuyerModal.collectRefreshBtn,
		"cartBuyerModal.collectRefreshBtn exists")
	clearAudioLog()
	app.ui.cartBuyerModal.collectRefreshBtn:Click("LeftButton")
	assertCheck(#playCalls == 1 and playCalls[1].id == 567407,
		"Stage 2 Collect Refresh click plays 567407 (toggle)")

	-- 9C. OrderFlow.StopCollectAll("done") -> 567428 when count>0, silent when count==0
	local ofSt = OrderFlow.GetState()
	ofSt.stages.collect.collectAll = {
		active = true,
		mode = "all",
		source = "bank",
		collectedCount = 3,
	}
	clearAudioLog()
	OrderFlow.StopCollectAll("done")
	assertCheck(#playCalls == 1 and playCalls[1].id == 567428,
		"OrderFlow.StopCollectAll('done') with count=3 plays 567428 (collect_done)")

	ofSt.stages.collect.collectAll = {
		active = true,
		mode = "all",
		source = "bank",
		collectedCount = 0,
	}
	clearAudioLog()
	OrderFlow.StopCollectAll("done")
	assertCheck(#playCalls == 0,
		"OrderFlow.StopCollectAll('done') with count=0 is silent")

	ofSt.stages.collect.collectAll = {
		active = true,
		mode = "all",
		source = "bank",
		collectedCount = 4,
	}
	clearAudioLog()
	OrderFlow.StopCollectAll("user_stop")
	assertCheck(#playCalls == 0,
		"OrderFlow.StopCollectAll('user_stop') is silent")

	-- 9D. OrderFlow.OnSpellcastSucceeded & OrderFlow.MarkCraftDone -> 567413 on cycle completion
	local crSt = ofSt.stages.craft
	crSt.tasks = {
		{ taskKey = "t1", spellID = 77701, name = "Heavy Leather Ball", profKey = "Leatherworking", neededCrafts = 2, completedCrafts = 0, remainingCrafts = 2, status = "pending" },
		{ taskKey = "t2", spellID = 77702, name = "Rugged Armor Kit",   profKey = "Leatherworking", neededCrafts = 1, completedCrafts = 0, remainingCrafts = 1, status = "pending" },
	}
	crSt.activeIndex = 1
	crSt.activeCast = nil
	crSt.craftingBatch = nil

	-- Mid-task step (roll==2 -> silent; no craft_done yet)
	clearAudioLog()
	local matched1 = OrderFlow.OnSpellcastSucceeded("player", 77701)
	assertCheck(matched1 == true and #playCalls == 0,
		"OnSpellcastSucceeded mid-task with roll~=1 does not play craft_done")

	-- Mid-task step finishing task 1 with task 2 still pending (roll==1 on Goblin -> pissed step, NOT craft_done)
	setFixedRoll(1)
	setClock(4500)
	clearAudioLog()
	local gobPissed = unionSet(Sounds.VOICES.goblin.male.pissed, Sounds.VOICES.goblin.female.pissed)
	local matched2 = OrderFlow.OnSpellcastSucceeded("player", 77701)
	assertCheck(matched2 == true and #playCalls == 1 and gobPissed[playCalls[1].id] == true,
		"OnSpellcastSucceeded finishing non-final task triggers OnCraftTaskStep (Goblin pissed on roll==1)")

	-- Final task finishes via OnSpellcastSucceeded -> plays 567413 (craft_done) + 558132 ("Work complete.")
	setFixedRoll(50)
	clearAudioLog()
	local matched3 = OrderFlow.OnSpellcastSucceeded("player", 77702)
	assertCheck(matched3 == true and #playCalls == 2 and playCalls[1].id == 567413 and playCalls[2].id == 558132,
		"OnSpellcastSucceeded finishing final craft task plays 567413 (craft_done) + 558132 (Work complete)")

	-- MarkCraftDone completing last remaining task -> plays 567413 (craft_done) + 558132 ("Work complete.")
	crSt.tasks = {
		{ taskKey = "t3", spellID = 77703, name = "Mageweave Bag", profKey = "Tailoring", neededCrafts = 1, completedCrafts = 0, remainingCrafts = 1, status = "pending" },
	}
	crSt.activeIndex = 1
	clearAudioLog()
	local marked = OrderFlow.MarkCraftDone(1)
	assertCheck(marked == true and #playCalls == 2 and playCalls[1].id == 567413 and playCalls[2].id == 558132,
		"OrderFlow.MarkCraftDone finishing final task plays 567413 (craft_done) + 558132 (Work complete)")

	-- 9E. Sell postAllActive finish -> 567413 (all_posted)
	local sl = ofSt.stages.sell
	sl.items = {
		{ itemID = 2447, name = "Peacebloom", channel = "ah", totalQty = 5, soldQty = 0, remaining = 5, status = "pending", postQty = 5 },
	}
	sl.activeIndex = 1
	sl.postAllActive = true
	sl.pendingPost = {
		itemIndex = 1,
		itemID = 2447,
		name = "Peacebloom",
		kind = "commodity",
		qty = 5,
		unitPrice = 100,
		buyout = 500,
		startBid = 0,
		state = "posting",
	}
	clearAudioLog()
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 99001)
	assertCheck(sl.postAllActive == false and #playCalls == 1 and playCalls[1].id == 567413,
		"Sell postAllActive completion fires OnAllPosted -> 567413")

	-- Single manual post (postAllActive == false) does NOT fire all_posted
	sl.items = {
		{ itemID = 2447, name = "Peacebloom", channel = "ah", totalQty = 5, soldQty = 0, remaining = 5, status = "pending", postQty = 5 },
	}
	sl.activeIndex = 1
	sl.postAllActive = false
	sl.pendingPost = {
		itemIndex = 1,
		itemID = 2447,
		name = "Peacebloom",
		kind = "commodity",
		qty = 5,
		unitPrice = 100,
		buyout = 500,
		startBid = 0,
		state = "posting",
	}
	clearAudioLog()
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 99002)
	assertCheck(#playCalls == 0, "Single manual Sell post (postAllActive=false) does not play all_posted")

	-- 9F. Clear Cart user action hook -> 567501 (or Goblin pissed when roll==1)
	MerchantMasterDB.shoppingList = { { itemID = 2447, name = "Peacebloom", qty = 5 } }
	clearAudioLog()
	app.clearUnifiedShoppingList({ userAction = true })
	assertCheck(#playCalls == 1 and playCalls[1].id == 567501,
		"app.clearUnifiedShoppingList({ userAction = true }) plays 567501")

	-- 9G. Sidebar navBtns click -> 567422
	assertCheck(app.ui.navBtns and app.ui.navBtns.watchlist and app.ui.navBtns.dashboard,
		"Sidebar navBtns exist")
	app.panel:Show()
	clearAudioLog()
	app.ui.navBtns.watchlist:Click("LeftButton")
	assertCheck(#playCalls == 1 and playCalls[1].id == 567422,
		"Sidebar navBtns.watchlist click plays 567422 (tab)")
	clearAudioLog()
	app.ui.navBtns.dashboard:Click("LeftButton")
	assertCheck(#playCalls == 1 and playCalls[1].id == 567422,
		"Sidebar navBtns.dashboard click plays 567422 (tab)")

	-- 9H. toggleShoppingWindow hidden->shown -> 567422, silent when already shown or hiding
	app.toggleShoppingWindow(false)
	clearAudioLog()
	app.toggleShoppingWindow(true)
	assertCheck(#playCalls == 1 and playCalls[1].id == 567422,
		"toggleShoppingWindow(true) hidden->shown plays 567422")
	clearAudioLog()
	app.toggleShoppingWindow(true)
	assertCheck(#playCalls == 0,
		"toggleShoppingWindow(true) is silent when already shown")
	clearAudioLog()
	app.toggleShoppingWindow(false)
	assertCheck(#playCalls == 0,
		"toggleShoppingWindow(false) hiding is silent")
	clearAudioLog()
	app.toggleShoppingWindow()
	assertCheck(#playCalls == 1 and playCalls[1].id == 567422,
		"toggleShoppingWindow() toggle hidden->shown plays 567422")
	app.toggleShoppingWindow(false)

	-- 9I. DisenchantHelper.Show hidden->shown -> 567422, silent when already shown
	local DEH = ns.DisenchantHelper
	assertCheck(type(DEH) == "table" and type(DEH.Show) == "function", "ns.DisenchantHelper loaded")
	DEH.Hide()
	clearAudioLog()
	local showedDe = DEH.Show()
	assertCheck(showedDe == true and #playCalls == 1 and playCalls[1].id == 567422,
		"DisenchantHelper.Show() hidden->shown plays 567422")
	clearAudioLog()
	local showedDeAgain = DEH.Show()
	assertCheck(showedDeAgain == true and #playCalls == 0,
		"DisenchantHelper.Show() is silent when already shown")
	DEH.Hide()
end

---------------------------------------------------------------------------------------------------
-- 10. Explicitly Skipped Paths Produce 0 Sound Calls (MailHelper, Sniper, Price Outliers)
---------------------------------------------------------------------------------------------------
do
	resetDefaults(true)
	setFixedRoll(1) -- worst-case roll=1 on Goblin with all sounds enabled

	-- Static verification: skipped modules never invoke ns.Sounds or PlaySoundFile
	for _, rel in ipairs({ "MailHelper.lua", "UI_Sniper.lua", "SniperEngine.lua", "Calculators.lua", "Pricing.lua" }) do
		local src = readSource(rel)
		assertCheck(src:find("ns.Sounds", 1, true) == nil, rel .. " does not call ns.Sounds")
		assertCheck(src:find("PlaySoundFile", 1, true) == nil, rel .. " does not call PlaySoundFile")
	end

	-- Runtime verification: MailHelper operations produce 0 sound calls
	local MH = ns.MailHelper
	assertCheck(type(MH) == "table", "ns.MailHelper loaded")
	clearAudioLog()
	if MH.ScanInboxItems then MH.ScanInboxItems() end
	if MH.Start then MH.Start("all") end
	if MH.Step then MH.Step() end
	if MH.Stop then MH.Stop("done") end
	if MH.RequestRefresh then MH.RequestRefresh() end
	assertCheck(#playCalls == 0, "MailHelper runtime actions produce 0 sound calls")

	-- Runtime verification: SniperEngine & UI_Sniper operations produce 0 sound calls
	local SE = ns.SniperEngine
	local UISniper = ns.UISniper
	assertCheck(type(SE) == "table" and type(UISniper) == "table", "SniperEngine and UISniper loaded")
	clearAudioLog()
	if SE.IngestBrowseBatch then
		SE.IngestBrowseBatch({
			{ itemKey = { itemID = 2447, itemLevel = 1, itemSuffix = 0 }, totalQuantity = 20, minPrice = 5 },
		})
	end
	if SE.ScanSnapshotForGapDeals then SE.ScanSnapshotForGapDeals() end
	if SE.ScanSnapshotForVendorDeals then SE.ScanSnapshotForVendorDeals() end
	if SE.ScanSnapshotForDEDeals then SE.ScanSnapshotForDEDeals() end
	if UISniper.Show then UISniper.Show("sniper_gap") end
	if UISniper.Refresh then UISniper.Refresh("test_sound_silence") end
	if UISniper.Hide then UISniper.Hide() end
	assertCheck(#playCalls == 0, "SniperEngine and UI_Sniper runtime actions produce 0 sound calls")

	-- Runtime verification: Price Outliers / Monopolies calculations & view refresh produce 0 sound calls
	clearAudioLog()
	if ns.BuildOutlierRows then
		local outlierRows = ns.BuildOutlierRows({
			outlierScope = "monopoly",
			outlierQuality = "all",
			outlierPrices = { [2447] = 50000 },
		})
		assertCheck(type(outlierRows) == "table", "ns.BuildOutlierRows executed cleanly")
	end
	app.setTab("outliers")
	app.refresh()
	assertCheck(#playCalls == 0, "Price Outliers computation and view refresh produce 0 sound calls")
end

---------------------------------------------------------------------------------------------------
-- 11. 3-Way Master Toggle Sync, /mm sounds, and console_sounds Controls & Soundboard
---------------------------------------------------------------------------------------------------
do
	resetDefaults(true)
	setFixedRoll(50)

	-- /mm sounds (plus aliases) opens console_sounds
	app.panel:Hide()
	clearAudioLog()
	SlashCmdList.MERCHANTMASTER("sounds")
	assertCheck(app.activeTab == "console_sounds" and UIConsole.GetActiveSubTab() == "console_sounds" and UIConsole.IsShown(),
		"/mm sounds opens Console -> Sounds (console_sounds)")

	for _, alias in ipairs({ "sound", "audio", "voice" }) do
		app.setTab("dashboard")
		SlashCmdList.MERCHANTMASTER(alias)
		assertCheck(app.activeTab == "console_sounds" and UIConsole.GetActiveSubTab() == "console_sounds",
			"/mm " .. alias .. " alias opens console_sounds")
	end

	-- Ensure Blizzard Options frame OnShow ran so optMasterSoundCheck initializes cleanly
	local cBlizz = app.ui.optMasterSoundCheck
	assertCheck(cBlizz ~= nil, "app.ui.optMasterSoundCheck exists")
	if cBlizz:GetParent() and cBlizz:GetParent().Show then
		cBlizz:GetParent():Show()
	end
	for _, fr in ipairs(createdFrames) do
		if fr.GetParent and fr:GetParent() == app.ui.optionsFrame and fr.GetObjectType and fr:GetObjectType() == "CheckButton" then
			assertCheck(fr:GetChecked() == (fr.get() and true or false),
				"optionsFrame CheckButton matches live DB after OnShow")
		end
	end

	local cSettings = UIConsole._state.settingsControls and UIConsole._state.settingsControls.masterSoundCheck
	local snd = UIConsole._state.soundControls
	local cSounds = snd and snd.masterCheck
	assertCheck(cSettings ~= nil, "UIConsole._state.settingsControls.masterSoundCheck exists")
	assertCheck(cSounds ~= nil, "UIConsole._state.soundControls.masterCheck exists")

	local function assertAllThreeMaster(expected, label)
		assertCheck(Sounds.IsEnabled() == expected, label .. ": Sounds.IsEnabled() == " .. tostring(expected))
		assertCheck(MerchantMasterDB.soundEnabled == expected, label .. ": DB.soundEnabled == " .. tostring(expected))
		assertCheck(cBlizz:GetChecked() == expected, label .. ": optMasterSoundCheck == " .. tostring(expected))
		assertCheck(cSettings:GetChecked() == expected, label .. ": settingsControls.masterSoundCheck == " .. tostring(expected))
		assertCheck(cSounds:GetChecked() == expected, label .. ": soundControls.masterCheck == " .. tostring(expected))
	end

	assertAllThreeMaster(true, "Initial 3-way master sync")

	-- Toggle via Blizzard Options checkbox -> syncs all 3
	clickCheck(cBlizz, false)
	assertAllThreeMaster(false, "After optMasterSoundCheck -> false")

	-- Toggle via Console -> Settings checkbox -> syncs all 3
	clickCheck(cSettings, true)
	assertAllThreeMaster(true, "After settingsControls.masterSoundCheck -> true")

	-- Toggle via Console -> Sounds checkbox -> syncs all 3
	clickCheck(cSounds, false)
	assertAllThreeMaster(false, "After soundControls.masterCheck -> false")

	-- Preview while Master muted shows muted message and fires 0 PlaySoundFile calls
	clearAudioLog()
	snd.previewBtns.greeting:Click("LeftButton")
	assertCheck(#playCalls == 0, "Soundboard Test Greeting fires 0 calls when Master is muted")
	assertCheck((snd.previewStatusFs:GetText() or ""):lower():find("muted", 1, true) ~= nil,
		"Soundboard preview status reports muted state")

	-- Re-enable Master via Console -> Sounds checkbox
	clickCheck(cSounds, true)
	assertAllThreeMaster(true, "After soundControls.masterCheck -> true")

	-- Voice, UI, and Pissed checkboxes update DB
	clickCheck(snd.voiceCheck, false)
	assertCheck(MerchantMasterDB.soundVoiceEnabled == false and Sounds.IsVoiceEnabled() == false,
		"soundControls.voiceCheck updates DB.soundVoiceEnabled=false")
	clickCheck(snd.voiceCheck, true)
	assertCheck(MerchantMasterDB.soundVoiceEnabled == true and Sounds.IsVoiceEnabled() == true,
		"soundControls.voiceCheck updates DB.soundVoiceEnabled=true")

	clickCheck(snd.uiCheck, false)
	assertCheck(MerchantMasterDB.soundUiEnabled == false and Sounds.IsUiEnabled() == false,
		"soundControls.uiCheck updates DB.soundUiEnabled=false")
	clickCheck(snd.uiCheck, true)
	assertCheck(MerchantMasterDB.soundUiEnabled == true and Sounds.IsUiEnabled() == true,
		"soundControls.uiCheck updates DB.soundUiEnabled=true")
	assertCheck(snd.pissedCheck == nil, "Hidden Goblin Easter egg has no toggle checkbox in Console -> Sounds")

	-- Race Mode buttons (Fixed vs Theme) + Race Dropdown (left-click pick + right-click snap to theme)
	snd.modeBtns.fixed:Click("LeftButton")
	assertCheck(MerchantMasterDB.soundVoiceMode == "fixed" and Sounds.GetVoiceMode() == "fixed",
		"Fixed Race mode button sets DB.soundVoiceMode='fixed'")
	assertCheck((snd.activeVoiceFs:GetText() or ""):find("Fixed Race override", 1, true) ~= nil,
		"activeVoiceFs updates text for Fixed Race override")

	-- Intercept Theme.OpenDropDown to verify all 9 races are offered and simulate picking "tauren"
	local origOpenDD = Theme.OpenDropDown
	local offeredOpts = nil
	Theme.OpenDropDown = function(_, opts, _, onPick)
		offeredOpts = opts
		onPick("tauren")
	end
	snd.raceBtn:Click("LeftButton")
	Theme.OpenDropDown = origOpenDD
	assertCheck(type(offeredOpts) == "table" and #offeredOpts == 9,
		"raceBtn dropdown offers all 9 Classic races")
	assertCheck(MerchantMasterDB.soundRace == "tauren" and Sounds.GetResolvedRace() == "tauren",
		"Picking Tauren from raceBtn dropdown sets DB.soundRace='tauren' in fixed mode")
	assertCheck((snd.activeVoiceFs:GetText() or ""):find("Tauren", 1, true) ~= nil,
		"activeVoiceFs reflects Tauren selection")

	-- Gender controls
	snd.genderBtns.female:Click("LeftButton")
	assertCheck(MerchantMasterDB.soundGender == "female" and Sounds.GetGender() == "female",
		"genderBtns.female sets DB.soundGender='female'")

	-- Channel controls
	snd.channelBtns.Dialog:Click("LeftButton")
	assertCheck(MerchantMasterDB.soundChannel == "Dialog" and Sounds.GetChannel() == "Dialog",
		"channelBtns.Dialog sets DB.soundChannel='Dialog'")

	-- Soundboard Preview buttons: Test Greeting, Test Farewell, Test UI Click (Easter egg preview removed)
	local taurenFemG = toSet(Sounds.VOICES.tauren.female.greeting)
	local taurenFemF = toSet(Sounds.VOICES.tauren.female.farewell)
	assertCheck(snd.previewBtns.pissed == nil, "Hidden Goblin Easter egg has no Test Goblin Pissed preview button")

	clearAudioLog()
	snd.previewBtns.greeting:Click("LeftButton")
	assertCheck(#playCalls == 1 and taurenFemG[playCalls[1].id] == true and playCalls[1].channel == "Dialog",
		"Test Greeting button plays Tauren female greeting on Dialog channel")
	assertCheck((snd.previewStatusFs:GetText() or ""):find("Tauren Greeting", 1, true) ~= nil
		and (snd.previewStatusFs:GetText() or ""):find("Dialog", 1, true) ~= nil,
		"Test Greeting updates previewStatusFs with race and channel")

	clearAudioLog()
	snd.previewBtns.farewell:Click("LeftButton")
	assertCheck(#playCalls == 1 and taurenFemF[playCalls[1].id] == true and playCalls[1].channel == "Dialog",
		"Test Farewell button plays Tauren female farewell on Dialog channel")
	local handleBeforeUi = playCalls[1].handle

	-- Switch channel to Master and test UI Click
	snd.channelBtns.Master:Click("LeftButton")
	assertCheck(MerchantMasterDB.soundChannel == "Master" and Sounds.GetChannel() == "Master",
		"channelBtns.Master sets DB.soundChannel='Master'")
	clearAudioLog()
	snd.previewBtns.ui:Click("LeftButton")
	assertCheck(#playCalls == 1 and playCalls[1].id == 567422 and playCalls[1].channel == "Master",
		"Test UI Click button plays 567422 on Master channel")
	assertCheck(#stopCalls == 0, "Test UI Click does not stop active voice handle " .. tostring(handleBeforeUi))

	-- Right-clicking raceBtn snaps back to Align with Theme; restore SFX & mixed
	snd.raceBtn:Click("RightButton")
	assertCheck(MerchantMasterDB.soundVoiceMode == "theme" and Sounds.GetVoiceMode() == "theme",
		"Right-clicking raceBtn snaps back to Align with Theme")
	snd.genderBtns.mixed:Click("LeftButton")
	snd.channelBtns.SFX:Click("LeftButton")
	assertCheck(MerchantMasterDB.soundGender == "mixed" and MerchantMasterDB.soundChannel == "SFX",
		"genderBtns.mixed and channelBtns.SFX restore defaults cleanly")
end

---------------------------------------------------------------------------------------------------
-- 12. Wave 1 Regression Checks (PlaySoundFile nil, PostAll atAH=false, Compact OrderFlow, Craft & UI Sync)
---------------------------------------------------------------------------------------------------
do
	resetDefaults(true)
	setFixedRoll(50)
	local OrderFlow = app.orderFlow

	-- 12A. PlaySoundFile returning nil, nil treats playback as failed (no cooldown stamp, next valid call plays)
	local origPSF = _G.PlaySoundFile
	_G.PlaySoundFile = function()
		return nil, nil
	end
	setClock(5000)
	clearAudioLog()
	local okNilOpen, idNilOpen = Sounds.OnMainWindowOpen()
	assertCheck(okNilOpen == false and idNilOpen == nil,
		"OnMainWindowOpen returns ok=false when PlaySoundFile returns nil, nil")
	local okNilClose, idNilClose = Sounds.OnMainWindowClose()
	assertCheck(okNilClose == false and idNilClose == nil,
		"OnMainWindowClose returns ok=false when PlaySoundFile returns nil, nil")
	local okNilPrev, idNilPrev = Sounds.PreviewGreeting()
	assertCheck(okNilPrev == false and idNilPrev == nil,
		"PreviewGreeting returns ok=false when PlaySoundFile returns nil, nil")
	setFixedRoll(1)
	local okNilStep, idNilStep = Sounds.OnCraftTaskStep()
	assertCheck(okNilStep == false and idNilStep == nil,
		"OnCraftTaskStep returns ok=false when PlaySoundFile returns nil, nil")

	-- Restore valid PlaySoundFile at same timestamp (t=5000): cooldowns must NOT have been stamped
	_G.PlaySoundFile = origPSF
	setFixedRoll(50)
	clearAudioLog()
	local okRecOpen = Sounds.OnMainWindowOpen()
	local okRecClose = Sounds.OnMainWindowClose()
	setFixedRoll(1)
	local okRecStep = Sounds.OnCraftTaskStep()
	assertCheck(okRecOpen == true and okRecClose == true and okRecStep == true and #playCalls == 3,
		"Cooldowns were NOT stamped on nil, nil so subsequent valid calls play immediately")

	-- 12B. OrderFlow postAllActive finishing with atAH() == false and remaining stacks/items does NOT play 567413
	setFixedRoll(50)
	_G.AuctionHouseFrame:Hide()
	local ofSt = OrderFlow.GetState()
	local sl = ofSt.stages.sell

	-- Remaining stacks on current item (Peacebloom 2447 has 8 in bags per host_fixture -> stayOnItem == true)
	sl.items = {
		{ itemID = 2447, name = "Peacebloom", channel = "ah", totalQty = 10, soldQty = 0, remaining = 10, status = "pending", postQty = 5 },
	}
	sl.activeIndex = 1
	sl.postAllActive = true
	sl.pendingPost = {
		itemIndex = 1,
		itemID = 2447,
		name = "Peacebloom",
		kind = "commodity",
		qty = 5,
		unitPrice = 100,
		buyout = 500,
		startBid = 0,
		state = "posting",
	}
	clearAudioLog()
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 99101)
	assertCheck(sl.postAllActive == false and sl.items[1].remaining == 5 and #playCalls == 0,
		"postAllActive stopping with atAH()==false and remaining stacks does NOT play 567413")

	-- Remaining pending AH item (nextIdx ~= nil) with atAH() == false
	sl.items = {
		{ itemID = 2447, name = "Peacebloom", channel = "ah", totalQty = 5, soldQty = 0, remaining = 5, status = "pending", postQty = 5 },
		{ itemID = 248682, name = "Waylaid Crate", channel = "ah", totalQty = 1, soldQty = 0, remaining = 1, status = "pending", postQty = 1 },
	}
	sl.activeIndex = 1
	sl.postAllActive = true
	sl.pendingPost = {
		itemIndex = 1,
		itemID = 2447,
		name = "Peacebloom",
		kind = "commodity",
		qty = 5,
		unitPrice = 100,
		buyout = 500,
		startBid = 0,
		state = "posting",
	}
	clearAudioLog()
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 99102)
	assertCheck(sl.postAllActive == false and sl.items[1].status == "done" and #playCalls == 0,
		"postAllActive stopping with atAH()==false and remaining AH items does NOT play 567413")

	-- 12C. Compact OrderFlow (app._ahBuyingMode == true) hiding panel does NOT play Farewell voice; entering 'craft' plays Peon Open line
	setClock(6000)
	app.panel:Show()
	clearAudioLog()
	local peonOpenLookup = toSet(Sounds.PEON_CRAFT.open)
	local gobFarewellLookup = unionSet(Sounds.VOICES.goblin.male.farewell, Sounds.VOICES.goblin.female.farewell)
	local enteredCompact = app.enterOrderFlowMode("craft")
	assertCheck(enteredCompact == true and app._ahBuyingMode == true and not app.panel:IsShown(),
		"enterOrderFlowMode sets _ahBuyingMode=true and hides main panel")
	assertCheck(#playCalls == 1 and peonOpenLookup[playCalls[1].id] == true and not gobFarewellLookup[playCalls[1].id],
		"enterOrderFlowMode('craft') plays Peon crafting task list open line and does NOT play Farewell voice")
	clearAudioLog()
	app.exitAHBuyingMode(false)
	assertCheck(app._ahBuyingMode == false and #playCalls == 0,
		"exitAHBuyingMode resets _ahBuyingMode=false and plays no closing sound")

	setClock(6100)
	app.panel:Show()
	clearAudioLog()
	app.panel:Hide()
	assertCheck(#playCalls == 1, "Normal panel:Hide() outside Compact OrderFlow still plays Farewell voice")

	-- 12D. Craft completion while viewing a different row + MarkCraftDone on already-done task
	local crSt = ofSt.stages.craft
	crSt.tasks = {
		{ taskKey = "t_oof_1", spellID = 77711, name = "Heavy Leather Ball", profKey = "Leatherworking", neededCrafts = 1, completedCrafts = 0, remainingCrafts = 1, status = "pending" },
		{ taskKey = "t_oof_2", spellID = 77712, name = "Rugged Armor Kit",   profKey = "Leatherworking", neededCrafts = 1, completedCrafts = 1, remainingCrafts = 0, status = "done" },
	}
	crSt.activeIndex = 2 -- viewing already-done row 2 while finishing final pending task 1
	crSt.activeCast = nil
	crSt.craftingBatch = nil
	clearAudioLog()
	local matchedOofDone = OrderFlow.OnSpellcastSucceeded("player", 77711)
	assertCheck(matchedOofDone == true and crSt.tasks[1].status == "done" and crSt.activeIndex == 2
		and #playCalls == 2 and playCalls[1].id == 567413 and playCalls[2].id == 558132,
		"OnSpellcastSucceeded finishing final craft while viewing another row plays 567413 + 558132 without mutating activeIndex")

	-- Out-of-focus non-final craft does NOT play 567413
	crSt.tasks = {
		{ taskKey = "t_oof_3", spellID = 77713, name = "Heavy Leather Ball", profKey = "Leatherworking", neededCrafts = 1, completedCrafts = 0, remainingCrafts = 1, status = "pending" },
		{ taskKey = "t_oof_4", spellID = 77714, name = "Rugged Armor Kit",   profKey = "Leatherworking", neededCrafts = 1, completedCrafts = 0, remainingCrafts = 1, status = "pending" },
	}
	crSt.activeIndex = 2
	clearAudioLog()
	local matchedOofMid = OrderFlow.OnSpellcastSucceeded("player", 77713)
	assertCheck(matchedOofMid == true and crSt.tasks[1].status == "done" and crSt.tasks[2].status == "pending" and #playCalls == 0,
		"OnSpellcastSucceeded non-final craft while viewing another row does NOT play 567413")

	-- MarkCraftDone on an already-done task does NOT replay 567413
	crSt.tasks = {
		{ taskKey = "t_done_1", spellID = 77715, name = "Mageweave Bag", profKey = "Tailoring", neededCrafts = 1, completedCrafts = 1, remainingCrafts = 0, status = "done" },
	}
	crSt.activeIndex = 1
	clearAudioLog()
	local markedAlreadyDone = OrderFlow.MarkCraftDone(1)
	assertCheck(markedAlreadyDone == true and #playCalls == 0,
		"OrderFlow.MarkCraftDone on already-done task does NOT replay 567413")

	-- 12E. Settings Sounds-> shortcut, live theme voice update, snd.sync() muted status clear, and 5 trigger lines
	local settingsCtrls = UIConsole._state.settingsControls
	local snd = UIConsole._state.soundControls
	assertCheck(settingsCtrls and settingsCtrls.soundsShortcutBtn ~= nil,
		"settingsControls.soundsShortcutBtn exists")
	app.setTab("console_settings")
	clearAudioLog()
	settingsCtrls.soundsShortcutBtn:Click("LeftButton")
	assertCheck(app.activeTab == "console_sounds" and UIConsole.GetActiveSubTab() == "console_sounds" and UIConsole.IsShown(),
		"settingsControls.soundsShortcutBtn:Click('LeftButton') opens console_sounds")

	-- Live app.applyUiSkin('orc') updates snd.activeVoiceFs and optSlashRightFs while console_sounds is open
	Sounds.SetVoiceMode("theme")
	app.applyUiSkin("orc")
	local orcVoiceTxt = (snd.activeVoiceFs and snd.activeVoiceFs:GetText()) or ""
	assertCheck(orcVoiceTxt:find("Orc", 1, true) ~= nil and orcVoiceTxt:find("Orc theme", 1, true) ~= nil,
		"Live app.applyUiSkin('orc') updates snd.activeVoiceFs while console_sounds is open")
	local orcSlashRight = (app.ui.optSlashRightFs and app.ui.optSlashRightFs:GetText()) or ""
	assertCheck(orcSlashRight:find("Current UI Theme: orc", 1, true) ~= nil,
		"app.applyUiSkin('orc') updates optSlashRightFs theme label")
	app.applyUiSkin("goblin")
	local gobVoiceTxt = (snd.activeVoiceFs and snd.activeVoiceFs:GetText()) or ""
	assertCheck(gobVoiceTxt:find("Goblin", 1, true) ~= nil,
		"Restoring goblin skin updates snd.activeVoiceFs back to Goblin")

	-- Enabling Master clears stale 'Master sounds are muted' orange warning in snd.sync()
	clickCheck(snd.masterCheck, false)
	clearAudioLog()
	snd.previewBtns.greeting:Click("LeftButton")
	assertCheck((snd.previewStatusFs:GetText() or ""):find("Master sounds are muted", 1, true) ~= nil,
		"Preview while muted displays Master sounds are muted warning")
	clickCheck(snd.masterCheck, true)
	local clearedStatus = snd.previewStatusFs:GetText() or ""
	assertCheck(clearedStatus:find("Master sounds are muted", 1, true) == nil
		and clearedStatus == "Click any test button above to audition sounds immediately.",
		"Enabling Master clears stale muted warning in snd.sync()")

	-- 5 single-line trigger summary rows exposed on snd.triggerLines
	assertCheck(type(snd.triggerLines) == "table" and #snd.triggerLines == 5,
		"snd.triggerLines exposes 5 single-line trigger rows")
	for i = 1, 5 do
		local lineTxt = (snd.triggerLines[i] and snd.triggerLines[i]:GetText()) or ""
		assertCheck(lineTxt ~= "" and lineTxt:find("\n", 1, true) == nil,
			"snd.triggerLines[" .. i .. "] is non-empty and single-line")
	end

	-- 13. Orc Peon Crafting Task List Voicelines (Open pool, Start pool, Complete 558132, no double-play/repeat)
	resetDefaults(true)
	Sounds.SetVoiceMode("fixed")
	Sounds.SetFixedRace("human") -- Peon crafting lines apply directly regardless of greeting race

	local openSet = toSet(Sounds.PEON_CRAFT.open)
	local startSet = toSet(Sounds.PEON_CRAFT.start)
	for _, id in ipairs({ 558147, 558135, 558137, 558143, 558141, 558134 }) do
		assertCheck(openSet[id] == true, "PEON_CRAFT.open includes FileDataID " .. tostring(id))
	end
	for _, id in ipairs({ 558140, 558139, 558136 }) do
		assertCheck(startSet[id] == true, "PEON_CRAFT.start includes FileDataID " .. tostring(id))
	end

	-- Shuffle-bag cycles through all 6 open lines with no back-to-back boundary repeat
	local seenOpen = {}
	local prevOpen = nil
	for _ = 1, 12 do
		local okO, idO, kindO = Sounds.OnCraftTaskListOpen()
		assertCheck(okO == true and kindO == "peon_open" and openSet[idO] == true,
			"OnCraftTaskListOpen plays valid Peon open ID")
		if prevOpen ~= nil then
			assertCheck(idO ~= prevOpen, "OnCraftTaskListOpen never repeats same line consecutively")
		end
		prevOpen = idO
		seenOpen[idO] = true
	end
	local distinctOpen = 0
	for _ in pairs(seenOpen) do distinctOpen = distinctOpen + 1 end
	assertCheck(distinctOpen == 6, "OnCraftTaskListOpen cycles through all 6 Peon open lines")

	-- Shuffle-bag cycles through all 3 start lines with no back-to-back boundary repeat
	local seenStart = {}
	local prevStart = nil
	for _ = 1, 6 do
		local okS, idS, kindS = Sounds.OnCraftTaskStart()
		assertCheck(okS == true and kindS == "peon_start" and startSet[idS] == true,
			"OnCraftTaskStart plays valid Peon start ID")
		if prevStart ~= nil then
			assertCheck(idS ~= prevStart, "OnCraftTaskStart never repeats same line consecutively")
		end
		prevStart = idS
		seenStart[idS] = true
	end
	local distinctStart = 0
	for _ in pairs(seenStart) do distinctStart = distinctStart + 1 end
	assertCheck(distinctStart == 3, "OnCraftTaskStart cycles through all 3 Peon start lines")

	-- Stage-pill click into 'craft' triggers OnCraftTaskListOpen once; re-clicking 'craft' does not spam
	app.enterOrderFlowMode("ah")
	clearAudioLog()
	assertCheck(app.ui.cartBuyerModal and app.ui.cartBuyerModal.stageBtns and app.ui.cartBuyerModal.stageBtns.craft,
		"cartBuyerModal.stageBtns.craft exists")
	app.ui.cartBuyerModal.stageBtns.craft:Click("LeftButton")
	assertCheck(#playCalls == 1 and openSet[playCalls[1].id] == true,
		"Clicking craft stage pill switches to Crafting Task List and plays Peon open line")
	clearAudioLog()
	app.ui.cartBuyerModal.stageBtns.craft:Click("LeftButton")
	assertCheck(#playCalls == 0, "Clicking craft stage pill when already on craft does not replay open line")
	app.exitAHBuyingMode(false)

	-- CraftActiveTask -> OnSpellcastStart -> 2x OnSpellcastSucceeded plays 1 start line per batch, 0 mid-batch, and Work complete on final craft
	local ofSt2 = OrderFlow.GetState()
	local cr2 = ofSt2.stages.craft
	cr2.tasks = {
		{ taskKey = "peon_t1", spellID = 77801, name = "Arcanite Bar", profKey = "Alchemy", profName = "Alchemy", neededCrafts = 2, completedCrafts = 0, remainingCrafts = 2, status = "pending", reagents = {} },
	}
	cr2.activeIndex = 1
	cr2.activeCast = nil
	cr2.craftingBatch = nil
	cr2.pendingCraft = nil
	local origGetOpenProf = OrderFlow.GetOpenProfession
	local origFindRecipe = OrderFlow.FindRecipeIndexInOpenWindow
	local origComputeReadiness = OrderFlow.ComputeTaskReadiness
	local origSelectRecipe = OrderFlow.SelectCraftRecipe
	local origDoTradeSkill = _G.DoTradeSkill
	OrderFlow.GetOpenProfession = function() return "Alchemy", {} end
	OrderFlow.FindRecipeIndexInOpenWindow = function() return { api = "tradeskill", index = 1 } end
	OrderFlow.ComputeTaskReadiness = function() return { canCraftNow = 2, status = "ready" } end
	OrderFlow.SelectCraftRecipe = function() end
	_G.DoTradeSkill = function() end

	clearAudioLog()
	local okCraft, craftErr = OrderFlow.CraftActiveTask(1, 2)
	assertCheck(okCraft == true and craftErr == nil, "OrderFlow.CraftActiveTask succeeds with mock profession window")
	assertCheck(#playCalls == 1 and startSet[playCalls[1].id] == true,
		"OrderFlow.CraftActiveTask plays 1 Peon start line")

	clearAudioLog()
	OrderFlow.OnSpellcastStart("player", 77801)
	assertCheck(#playCalls == 0, "Immediate OnSpellcastStart after CraftActiveTask does not double-play start line")
	OrderFlow.OnSpellcastSucceeded("player", 77801)
	assertCheck(#playCalls == 0, "First craft of 2-craft batch stays silent mid-batch")
	OrderFlow.OnSpellcastStart("player", 77801)
	assertCheck(#playCalls == 0, "Second cast in same batch does not replay start line")
	OrderFlow.OnSpellcastSucceeded("player", 77801)
	assertCheck(#playCalls == 2 and playCalls[1].id == 567413 and playCalls[2].id == 558132,
		"Final craft in batch plays 567413 (craft_done) + 558132 (Work complete)")

	-- Native WoW profession button start (without CraftActiveTask) plays Peon start line once via OnSpellcastStart
	cr2.tasks = {
		{ taskKey = "peon_t2", spellID = 77802, name = "Arcanite Bar", profKey = "Alchemy", profName = "Alchemy", neededCrafts = 2, completedCrafts = 0, remainingCrafts = 2, status = "pending", reagents = {} },
	}
	cr2.activeIndex = 1
	cr2.activeCast = nil
	cr2.craftingBatch = nil
	cr2.pendingCraft = nil
	clearAudioLog()
	OrderFlow.OnSpellcastStart("player", 77802)
	assertCheck(#playCalls == 1 and startSet[playCalls[1].id] == true,
		"Native craft start plays Peon start line once via OnSpellcastStart")

	OrderFlow.GetOpenProfession = origGetOpenProf
	OrderFlow.FindRecipeIndexInOpenWindow = origFindRecipe
	OrderFlow.ComputeTaskReadiness = origComputeReadiness
	OrderFlow.SelectCraftRecipe = origSelectRecipe
	_G.DoTradeSkill = origDoTradeSkill

	-- Separate Peon timer / zero shared cooldown with 30s main-window greeting
	resetDefaults(true)
	setClock(1000)
	clearAudioLog()
	local okGreet1, _, kindGreet1 = Sounds.OnMainWindowOpen()
	assertCheck(okGreet1 == true and kindGreet1 == "greeting" and #playCalls == 1,
		"OnMainWindowOpen plays 1 greeting at mockNow=1000")
	local greetHandle = playCalls[1] and playCalls[1].handle

	setClock(1001)
	clearAudioLog()
	local okGreetCd, idGreetCd = Sounds.OnMainWindowOpen()
	assertCheck(okGreetCd == false and idGreetCd == nil and #playCalls == 0,
		"OnMainWindowOpen is blocked by 30s main-window cooldown at mockNow=1001")

	local okPeonOpen, idPeonOpen, kindPeonOpen = Sounds.OnCraftTaskListOpen()
	assertCheck(okPeonOpen == true and kindPeonOpen == "peon_open" and openSet[idPeonOpen] == true,
		"OnCraftTaskListOpen succeeds immediately inside 30s main-window cooldown at mockNow=1001")
	assertCheck(#stopCalls == 1 and stopCalls[1] == greetHandle,
		"OnCraftTaskListOpen StopSound stops prior greeting handle")

	setClock(1002)
	clearAudioLog()
	local okPeonStart, idPeonStart, kindPeonStart = Sounds.OnCraftTaskStart()
	assertCheck(okPeonStart == true and kindPeonStart == "peon_start" and startSet[idPeonStart] == true,
		"OnCraftTaskStart succeeds immediately at mockNow=1002")

	setClock(1003)
	clearAudioLog()
	local okPeonDone, uiDoneId, voiceDoneId = Sounds.OnCraftCycleComplete()
	assertCheck(okPeonDone == true and uiDoneId == 567413 and voiceDoneId == 558132
		and #playCalls == 2 and playCalls[1].id == 567413 and playCalls[2].id == 558132,
		"OnCraftCycleComplete succeeds immediately at mockNow=1003 (567413 + 558132)")

	setClock(1004)
	clearAudioLog()
	local okGreetStillCd = Sounds.OnMainWindowOpen()
	assertCheck(okGreetStillCd == false and #playCalls == 0,
		"OnMainWindowOpen still blocked at mockNow=1004 (Peon voicelines did not reset main cooldown)")

	setClock(1031)
	clearAudioLog()
	local okGreetAfter30 = Sounds.OnMainWindowOpen()
	assertCheck(okGreetAfter30 == true and #playCalls == 1,
		"OnMainWindowOpen succeeds again at mockNow=1031 after 30s elapsed")

	-- Pre-set active stage hint: enterOrderFlowMode("craft", "ah")
	app.enterOrderFlowMode("ah")
	OrderFlow.SetActiveStage("craft")
	clearAudioLog()
	app.enterOrderFlowMode("craft", "ah")
	assertCheck(#playCalls == 1 and openSet[playCalls[1].id] == true,
		"enterOrderFlowMode('craft', 'ah') plays Peon open line even when OrderFlow stage was pre-set to craft")
	clearAudioLog()
	app.enterOrderFlowMode("craft")
	assertCheck(#playCalls == 0,
		"enterOrderFlowMode('craft') while already shown on craft does not replay Peon open line")
	app.exitAHBuyingMode(false)

	-- cbNextStageBtn advancing from "ah" to "craft" triggers Peon open line once
	ofSt.stages.ah.items = {}
	ofSt.stages.collect.items = {}
	ofSt.stages.vendor.items = {}
	ofSt.stages.sell.items = {}
	ofSt.stages.craft.tasks = {
		{ taskKey = "peon_t3", spellID = 77803, name = "Arcanite Bar", profKey = "Alchemy", profName = "Alchemy", neededCrafts = 1, completedCrafts = 0, remainingCrafts = 1, status = "pending", reagents = {} },
	}
	ofSt.stages.craft.activeIndex = 1
	ofSt.stages.craft.activeCast = nil
	ofSt.stages.craft.craftingBatch = nil
	ofSt.stages.craft.pendingCraft = nil
	ofSt.stageCompletePrompt = nil

	app.enterOrderFlowMode("ah")
	clearAudioLog()
	assertCheck(app.ui.cartBuyerModal and app.ui.cartBuyerModal.nextStageBtn ~= nil,
		"cartBuyerModal.nextStageBtn exists")
	app.ui.cartBuyerModal.nextStageBtn:Click("LeftButton")
	assertCheck(OrderFlow.GetActiveStage() == "craft" and #playCalls == 1 and openSet[playCalls[1].id] == true,
		"Clicking cbNextStageBtn advancing to craft switches stage and plays 1 Peon open line")
	app.exitAHBuyingMode(false)
end

-- UI-009: OnCartCleared pissed cooldown (CRAFT_PISSED_COOLDOWN) & failure label return contracts
do
	resetDefaults(true)
	local gobPissed9 = unionSet(Sounds.VOICES.goblin.male.pissed, Sounds.VOICES.goblin.female.pissed)
	Sounds.SetVoiceMode("fixed")
	Sounds.SetFixedRace("goblin")
	setFixedRoll(1)
	setClock(6000)
	clearAudioLog()
	local ok1, id1, k1 = Sounds.OnCartCleared()
	assertCheck(ok1 == true and k1 == "pissed" and gobPissed9[id1] == true,
		"UI-009: First OnCartCleared with roll==1 plays Goblin pissed")
	setClock(6005)
	clearAudioLog()
	local ok2, id2, k2 = Sounds.OnCartCleared()
	assertCheck(ok2 == true and k2 == "ui" and id2 == 567501,
		"UI-009: Second OnCartCleared inside 15s cooldown skips pissed and plays normal clear_cart UI sound")
	setClock(6015)
	clearAudioLog()
	local ok3, id3, k3 = Sounds.OnCartCleared()
	assertCheck(ok3 == true and k3 == "pissed" and gobPissed9[id3] == true,
		"UI-009: OnCartCleared after 15s cooldown allows Goblin pissed again")

	-- Playback failure returns nil label on Open/Close and "playback_failed" on Preview*
	local origPSF9 = _G.PlaySoundFile
	_G.PlaySoundFile = function() return false, nil end
	setFixedRoll(50)
	setClock(7000)
	local okO9, idO9, kO9 = Sounds.OnMainWindowOpen()
	assertCheck(okO9 == false and idO9 == nil and kO9 == nil,
		"UI-009: OnMainWindowOpen returns nil 3rd value when PlaySoundFile fails")
	local okC9, idC9, kC9 = Sounds.OnMainWindowClose()
	assertCheck(okC9 == false and idC9 == nil and kC9 == nil,
		"UI-009: OnMainWindowClose returns nil 3rd value when PlaySoundFile fails")
	local okPG9, idPG9, kPG9 = Sounds.PreviewGreeting()
	local okPF9, idPF9, kPF9 = Sounds.PreviewFarewell()
	local okPU9, idPU9, kPU9 = Sounds.PreviewUiClick()
	assertCheck(okPG9 == false and idPG9 == nil and kPG9 == "playback_failed",
		"UI-009: PreviewGreeting returns 'playback_failed' when PlaySoundFile fails")
	assertCheck(okPF9 == false and idPF9 == nil and kPF9 == "playback_failed",
		"UI-009: PreviewFarewell returns 'playback_failed' when PlaySoundFile fails")
	assertCheck(okPU9 == false and idPU9 == nil and kPU9 == "playback_failed",
		"UI-009: PreviewUiClick returns 'playback_failed' when PlaySoundFile fails")
	_G.PlaySoundFile = origPSF9
end

-- Restore original hooks
Sounds._getTime = origGetTime
Sounds._random = origRandom

print(string.format("SOUNDS_TESTS: PASS (%d assertions)", assertions))
