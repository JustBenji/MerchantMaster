-- MerchantMaster Sounds.lua
-- WoW Classic Race Voice & UI Sound System (pure ASCII only).
-- Voice FileDataIDs extracted from verified WoW Classic 1.60.1.71139 catalog (non-guard civilian NPCs).

local ADDON, ns = ...
ns = ns or {}

if ns.Sounds then
	return
end

local Sounds = {}
ns.Sounds = Sounds

local floor = math.floor
local tonumber, tostring, type, ipairs, pairs, pcall = tonumber, tostring, type, ipairs, pairs, pcall
local tremove = table.remove

Sounds.PISSED_CHANCE_DENOM = 100
Sounds.DEFAULT_VOICE_COOLDOWN = 30
Sounds.CRAFT_PISSED_COOLDOWN = 15

Sounds.RACES = {
	{ key = "goblin", label = "Goblin" },
	{ key = "human", label = "Human" },
	{ key = "night_elf", label = "Night Elf" },
	{ key = "orc", label = "Orc" },
	{ key = "undead", label = "Undead" },
	{ key = "dwarf", label = "Dwarf" },
	{ key = "gnome", label = "Gnome" },
	{ key = "tauren", label = "Tauren" },
	{ key = "troll", label = "Troll" },
}

Sounds.RACE_LABELS = {
	goblin = "Goblin",
	human = "Human",
	night_elf = "Night Elf",
	orc = "Orc",
	undead = "Undead",
	dwarf = "Dwarf",
	gnome = "Gnome",
	tauren = "Tauren",
	troll = "Troll",
}

Sounds.THEME_TO_RACE = {
	goblin = "goblin",
	human = "human",
	night_elf = "night_elf",
	orc = "orc",
	undead = "undead",
	standard = "goblin",
}

Sounds.UI_SOUNDS = {
	tab = 567422,
	toggle = 567407,
	collect_done = 567428,
	craft_done = 567413,
	all_posted = 567413,
	clear_cart = 567501,
}

Sounds.PEON_CRAFT = {
	open = { 558147, 558135, 558137, 558143, 558141, 558134 },
	start = { 558140, 558139, 558136 },
	complete = 558132,
}

Sounds.VOICES = {
	goblin = {
		male = {
			greeting = { 550772, 550773, 550778, 550781, 550782, 550784, 550785, 550786, 550805, 550806, 550809, 550813, 550817, 550818, 550819, 550820 },
			farewell = { 550776, 550783, 550788, 550807, 550808, 550812 },
			pissed = { 550774, 550775, 550777, 550780, 550810, 550811, 550816 },
		},
		female = {
			greeting = { 550641, 550642, 550644, 550646, 550647, 550651, 550655, 550656, 550661, 550664, 550666, 550667 },
			farewell = { 550638, 550645, 550648, 550649, 550650, 550653, 550662, 550663 },
			pissed = { 550640, 550643, 550654, 550657, 550659, 550660, 550665 },
		},
	},
	human = {
		male = {
			greeting = { 552176, 552177, 552179, 552182, 552185, 552187, 552188, 552190, 552191, 552194, 552195, 552196, 552197, 552198, 552200, 552202, 552204, 552210, 552211, 552213, 552215, 552217, 552219, 552222, 552224, 552228, 552229 },
			farewell = { 552175, 552180, 552183, 552189, 552199, 552205, 552208, 552209, 552214, 552218, 552220, 552221, 552223 },
		},
		female = {
			greeting = { 552112, 552115, 552117, 552119, 552122, 552124, 552125, 552127, 552128, 552129, 552131, 552133, 552135, 552136, 552137, 552140, 552141, 552142, 552144, 552146, 552148, 552149, 552150, 552151, 552152, 552153, 552155, 552160, 552162, 552163 },
			farewell = { 552114, 552118, 552120, 552121, 552126, 552130, 552132, 552138, 552145, 552147, 552154, 552158, 552159, 552161 },
		},
	},
	night_elf = {
		male = {
			greeting = { 556556, 556558, 556560, 556562, 556565, 556567, 556570, 556572, 556573, 556576, 556578, 556579, 556582, 556584, 556585, 556588, 556589, 556590, 556594, 556598, 556599, 556600, 556602, 556605, 556607, 556608 },
			farewell = { 556557, 556559, 556564, 556569, 556571, 556574, 556577, 556581, 556583, 556587, 556591, 556592, 556593, 556595, 556601 },
		},
		female = {
			greeting = { 556507, 556509, 556511, 556514, 556515, 556516, 556518, 556521, 556523, 556540, 556542, 556543, 556544, 556546, 556549, 556550, 556551 },
			farewell = { 556508, 556510, 556512, 556513, 556520, 556547, 556552, 556553, 556554, 556555 },
		},
	},
	orc = {
		male = {
			greeting = { 557827, 557830, 557832, 557834, 557835, 557836, 557839, 557840, 557843, 557846, 557847, 557848, 557852, 557853, 557854 },
			farewell = { 557828, 557831, 557833, 557838, 557841, 557849, 557850, 557851, 557855, 557857 },
		},
		female = {
			greeting = { 557750, 557752, 557753, 557755, 557759, 557760, 557761, 557764, 557765, 557767, 557768, 557769, 557770, 557774, 557776, 557786, 557788, 557789, 557794, 557795, 557797 },
			farewell = { 557754, 557758, 557762, 557763, 557771, 557773, 557775, 557778, 557779, 557783, 557784, 557785, 557787, 557793 },
		},
	},
	undead = {
		male = {
			greeting = { 563149, 563150, 563151, 563157, 563158, 563161, 563162, 563163, 563166, 563168, 563170, 563172, 563174, 563175, 563180, 563181, 563183, 563188, 563190, 563191, 563195, 563197, 563198, 563199, 563201 },
			farewell = { 563147, 563148, 563152, 563154, 563155, 563165, 563167, 563173, 563176, 563177, 563178, 563185, 563187, 563189, 563192, 563194, 563196, 563202, 563204, 563205 },
		},
		female = {
			greeting = { 563092, 563097, 563100, 563102, 563103, 563104, 563105, 563107, 563109, 563111, 563112, 563113, 563114, 563116, 563121, 563123, 563127, 563130, 563133, 563135, 563136, 563141, 563142, 563143 },
			farewell = { 563089, 563095, 563096, 563098, 563099, 563106, 563108, 563110, 563117, 563119, 563124, 563125, 563128, 563129, 563132, 563137, 563139, 563140, 563144, 563146 },
		},
	},
	dwarf = {
		male = {
			greeting = { 547863, 547865, 547868, 547870, 547871, 547873, 547874, 547875, 547893, 547895, 547899, 547900, 547901, 547902, 547905, 547907 },
			farewell = { 547864, 547867, 547872, 547896, 547897, 547898, 547903 },
		},
		female = {
			greeting = { 547835, 547837, 547838, 547842, 547843, 547846, 547847, 547849, 547852, 547853, 547854, 547856, 547858, 547860, 547861 },
			farewell = { 547836, 547840, 547844, 547845, 547857, 547859, 547862 },
		},
	},
	gnome = {
		male = {
			greeting = { 550435, 550437, 550438, 550442, 550445, 550446, 550447, 550449, 550451, 550453, 550454, 550457, 550459, 550460, 550463, 550477 },
			farewell = { 550434, 550439, 550443, 550444, 550448, 550450, 550455, 550456, 550461 },
		},
		female = {
			greeting = { 550372, 550373, 550376, 550378, 550381, 550386, 550387, 550388, 550391, 550394, 550396, 550399, 550401, 550404, 550405, 550406, 550407, 550408, 550409, 550411, 550417, 550419, 550421 },
			farewell = { 550374, 550377, 550382, 550384, 550389, 550390, 550395, 550398, 550400, 550403, 550410, 550414, 550415, 550418, 550420 },
		},
	},
	tauren = {
		male = {
			greeting = { 561534, 561539, 561542, 561545, 561548, 561549, 561550, 561553, 561554, 561558, 561559, 561560, 561561, 561562, 561570, 561572, 561573, 561576, 561578, 561579, 561583, 561585, 561586 },
			farewell = { 561537, 561540, 561543, 561546, 561547, 561551, 561555, 561556, 561564, 561565, 561568, 561571, 561577, 561581, 561582, 561587 },
		},
		female = {
			greeting = { 561486, 561493, 561495, 561496, 561498, 561499, 561500, 561502, 561508, 561509, 561510, 561512, 561513, 561514, 561516, 561521, 561523, 561524, 561525, 561526, 561531, 561533 },
			farewell = { 561487, 561489, 561491, 561494, 561497, 561507, 561511, 561517, 561518, 561520, 561528, 561529, 561530 },
		},
	},
	troll = {
		male = {
			greeting = { 562869, 562872, 562875, 562876, 562880, 562881, 562882, 562883, 562884, 562885, 562886, 562887, 562890, 562893, 562894, 562896, 562904, 562906, 562907, 562910, 562912, 562913, 562914, 562915 },
			farewell = { 562868, 562871, 562874, 562879, 562888, 562897, 562898, 562899, 562901, 562908, 562909, 562911 },
		},
		female = {
			greeting = { 562802, 562803, 562804, 562807, 562812, 562814, 562815, 562816, 562819, 562820, 562821, 562824, 562825, 562826, 562827, 562835, 562836, 562838, 562840, 562841, 562846, 562849 },
			farewell = { 562806, 562808, 562809, 562813, 562817, 562828, 562829, 562831, 562832, 562837, 562839, 562843, 562845, 562847 },
		},
	},
}

-- Deterministic test hooks & runtime playback state
Sounds._random = math.random
Sounds._getTime = function()
	local gt = _G.GetTime
	return (type(gt) == "function" and tonumber(gt())) or 0
end

local state = {
	bootReady = false,
	lastVoiceHandle = nil,
	lastOpenVoiceAt = nil,
	lastExitVoiceAt = nil,
	lastCraftPissedAt = nil,
	lastCartPissedAt = nil,
	lastPlayedId = nil,
	bags = {},
	lastPoolPick = {},
}

local function getDB()
	local db = _G.MerchantMasterDB
	return type(db) == "table" and db or nil
end

local function ensureDB()
	if type(_G.MerchantMasterDB) ~= "table" then
		_G.MerchantMasterDB = {}
	end
	return _G.MerchantMasterDB
end

local function syncUI()
	local app = ns.app
	if app and app.ui and app.ui.optMasterSoundCheck and app.ui.optMasterSoundCheck.SetChecked then
		pcall(app.ui.optMasterSoundCheck.SetChecked, app.ui.optMasterSoundCheck, Sounds.IsEnabled())
	end
	if app and app.consoleProvider and type(app.consoleProvider.SyncSettings) == "function" then
		pcall(app.consoleProvider.SyncSettings)
	end
end

local function stopLastVoice()
	if state.lastVoiceHandle ~= nil and type(_G.StopSound) == "function" then
		pcall(_G.StopSound, state.lastVoiceHandle)
	end
	state.lastVoiceHandle = nil
end

function Sounds.MarkReady()
	state.bootReady = true
end

function Sounds.IsReady()
	return state.bootReady == true
end

function Sounds._ResetRuntimeState(keepReady)
	stopLastVoice()
	state.bootReady = (keepReady == true)
	state.lastOpenVoiceAt = nil
	state.lastExitVoiceAt = nil
	state.lastCraftPissedAt = nil
	state.lastCartPissedAt = nil
	state.lastPlayedId = nil
	state.bags = {}
	state.lastPoolPick = {}
end

function Sounds.IsEnabled()
	local db = getDB()
	return not (db and db.soundEnabled == false)
end

function Sounds.SetEnabled(on)
	local db = ensureDB()
	local flag = (on == true)
	db.soundEnabled = flag
	if not flag then
		stopLastVoice()
	end
	syncUI()
	return flag
end

function Sounds.IsVoiceEnabled()
	local db = getDB()
	return not (db and db.soundVoiceEnabled == false)
end

function Sounds.SetVoiceEnabled(on)
	local db = ensureDB()
	local flag = (on == true)
	db.soundVoiceEnabled = flag
	if not flag then
		stopLastVoice()
	end
	syncUI()
	return flag
end

function Sounds.IsUiEnabled()
	local db = getDB()
	return not (db and db.soundUiEnabled == false)
end

function Sounds.SetUiEnabled(on)
	local db = ensureDB()
	local flag = (on == true)
	db.soundUiEnabled = flag
	syncUI()
	return flag
end

function Sounds.GetVoiceMode()
	local db = getDB()
	if db and db.soundVoiceMode == "fixed" then
		return "fixed"
	end
	return "theme"
end

function Sounds.SetVoiceMode(mode)
	local db = ensureDB()
	local val = (mode == "fixed") and "fixed" or "theme"
	db.soundVoiceMode = val
	syncUI()
	return val
end

function Sounds.GetFixedRace()
	local db = getDB()
	local key = db and db.soundRace
	if type(key) == "string" and Sounds.VOICES[key] then
		return key
	end
	return "goblin"
end

function Sounds.SetFixedRace(raceKey)
	local db = ensureDB()
	local key = (type(raceKey) == "string" and Sounds.VOICES[raceKey]) and raceKey or "goblin"
	db.soundRace = key
	syncUI()
	return key
end

function Sounds.GetRaceLabel(raceKey)
	return Sounds.RACE_LABELS[raceKey] or tostring(raceKey or "Goblin")
end

function Sounds.GetResolvedRace()
	local mode = Sounds.GetVoiceMode()
	local skinKey = (ns.Theme and type(ns.Theme.GetSkin) == "function" and ns.Theme.GetSkin())
		or (getDB() and getDB().uiSkin)
		or "goblin"
	if mode == "fixed" then
		return Sounds.GetFixedRace(), "fixed", skinKey
	end
	local mapped = Sounds.THEME_TO_RACE[skinKey] or "goblin"
	return mapped, "theme", skinKey
end

function Sounds.GetGender()
	local db = getDB()
	local g = db and db.soundGender
	if g == "male" or g == "female" then
		return g
	end
	return "mixed"
end

function Sounds.SetGender(gender)
	local db = ensureDB()
	local g = (gender == "male" or gender == "female") and gender or "mixed"
	db.soundGender = g
	syncUI()
	return g
end

function Sounds.GetChannel()
	local db = getDB()
	local ch = db and db.soundChannel
	if ch == "Master" or ch == "Dialog" or ch == "SFX" then
		return ch
	end
	return "SFX"
end

function Sounds.SetChannel(channel)
	local db = ensureDB()
	local ch = (channel == "Master" or channel == "Dialog" or channel == "SFX") and channel or "SFX"
	db.soundChannel = ch
	syncUI()
	return ch
end

function Sounds.GetVoiceCooldown()
	local db = getDB()
	local cd = db and tonumber(db.soundVoiceCooldown)
	if cd == nil or cd ~= cd or cd < 0 or cd == math.huge then
		return Sounds.DEFAULT_VOICE_COOLDOWN
	end
	return floor(cd + 0.5)
end

local function getRand(maxVal)
	if maxVal <= 1 then return 1 end
	local fn = Sounds._random or math.random
	local r = tonumber(fn(1, maxVal))
	if r == nil or r ~= r or r < 1 then r = 1 elseif r > maxVal then r = maxVal end
	return floor(r)
end

local function getNow()
	local fn = Sounds._getTime
	return (type(fn) == "function" and tonumber(fn())) or 0
end

local function buildFlatPool(raceKey, genderMode, kind)
	local raceTbl = Sounds.VOICES[raceKey]
	if not raceTbl then return nil end
	local out = {}
	if genderMode == "male" or genderMode == "mixed" then
		local list = raceTbl.male and raceTbl.male[kind]
		if type(list) == "table" then
			for i = 1, #list do out[#out + 1] = list[i] end
		end
	end
	if genderMode == "female" or genderMode == "mixed" then
		local list = raceTbl.female and raceTbl.female[kind]
		if type(list) == "table" then
			for i = 1, #list do out[#out + 1] = list[i] end
		end
	end
	if #out == 0 then return nil end
	return out
end

local function pickFromList(bagKey, flat)
	local bag = state.bags[bagKey]
	if type(bag) ~= "table" or #bag == 0 then
		if type(flat) ~= "table" or #flat == 0 then return nil end
		bag = {}
		for i = 1, #flat do bag[i] = flat[i] end
		for i = #bag, 2, -1 do
			local j = getRand(i)
			bag[i], bag[j] = bag[j], bag[i]
		end
		local lastId = state.lastPoolPick[bagKey]
		if lastId ~= nil and #bag > 1 and bag[#bag] == lastId then
			bag[#bag], bag[1] = bag[1], bag[#bag]
		end
		state.bags[bagKey] = bag
	end
	local picked = tremove(bag)
	state.lastPoolPick[bagKey] = picked
	return picked
end

local function pickFromPool(raceKey, genderMode, kind)
	local bagKey = raceKey .. ":" .. genderMode .. ":" .. kind
	local bag = state.bags[bagKey]
	local flat = (type(bag) ~= "table" or #bag == 0) and buildFlatPool(raceKey, genderMode, kind) or nil
	return pickFromList(bagKey, flat)
end

local function playFile(fileID, isVoice)
	if _G.issecretvalue and _G.issecretvalue(fileID) then
		return false, nil
	end
	local id = tonumber(fileID)
	if not id or id ~= id or id <= 0 or id == math.huge or not Sounds.IsEnabled() then
		return false, nil
	end
	local psf = _G.PlaySoundFile
	if type(psf) ~= "function" then
		return false, nil
	end
	if isVoice then
		stopLastVoice()
	end
	local okCall, r1, r2 = pcall(psf, id, Sounds.GetChannel())
	if not okCall or not r1 then
		return false, nil
	end
	if isVoice and r2 ~= nil then
		state.lastVoiceHandle = r2
	end
	state.lastPlayedId = id
	return true, id
end

local function tryRollGoblinPissed()
	if not Sounds.IsEnabled() or not Sounds.IsVoiceEnabled() then
		return false, nil
	end
	if Sounds.GetResolvedRace() ~= "goblin" then
		return false, nil
	end
	if getRand(Sounds.PISSED_CHANCE_DENOM) ~= 1 then
		return false, nil
	end
	local id = pickFromPool("goblin", Sounds.GetGender(), "pissed")
	if not id then return false, nil end
	return playFile(id, true)
end

-- Runtime Event Triggers (gated by _bootReady startup silence guard)

function Sounds.OnMainWindowOpen()
	if not state.bootReady then return false, nil end
	if not Sounds.IsEnabled() or not Sounds.IsVoiceEnabled() then return false, nil end
	local cd = Sounds.GetVoiceCooldown()
	local now = getNow()
	if state.lastOpenVoiceAt ~= nil then
		local dt = now - state.lastOpenVoiceAt
		if dt >= 0 and dt < cd then
			return false, nil
		end
	end
	local pissedOk, pissedId = tryRollGoblinPissed()
	if pissedOk then
		state.lastOpenVoiceAt = now
		return true, pissedId, "pissed"
	end
	local raceKey = Sounds.GetResolvedRace()
	local id = pickFromPool(raceKey, Sounds.GetGender(), "greeting")
	if not id then return false, nil end
	local ok, playedId = playFile(id, true)
	if ok then state.lastOpenVoiceAt = now end
	return ok, playedId, ok and "greeting" or nil
end

function Sounds.OnMainWindowClose()
	if not state.bootReady then return false, nil end
	if not Sounds.IsEnabled() or not Sounds.IsVoiceEnabled() then return false, nil end
	local cd = Sounds.GetVoiceCooldown()
	local now = getNow()
	if state.lastExitVoiceAt ~= nil then
		local dt = now - state.lastExitVoiceAt
		if dt >= 0 and dt < cd then
			return false, nil
		end
	end
	local pissedOk, pissedId = tryRollGoblinPissed()
	if pissedOk then
		state.lastExitVoiceAt = now
		return true, pissedId, "pissed"
	end
	local raceKey = Sounds.GetResolvedRace()
	local id = pickFromPool(raceKey, Sounds.GetGender(), "farewell")
	if not id then return false, nil end
	local ok, playedId = playFile(id, true)
	if ok then state.lastExitVoiceAt = now end
	return ok, playedId, ok and "farewell" or nil
end

function Sounds.OnTabSwitch()
	if not state.bootReady or not Sounds.IsEnabled() or not Sounds.IsUiEnabled() then
		return false, nil
	end
	return playFile(Sounds.UI_SOUNDS.tab, false)
end

function Sounds.OnHelperOpen()
	if not state.bootReady or not Sounds.IsEnabled() or not Sounds.IsUiEnabled() then
		return false, nil
	end
	return playFile(Sounds.UI_SOUNDS.tab, false)
end

function Sounds.OnCollectRefresh()
	if not state.bootReady or not Sounds.IsEnabled() or not Sounds.IsUiEnabled() then
		return false, nil
	end
	return playFile(Sounds.UI_SOUNDS.toggle, false)
end

function Sounds.OnCartCleared()
	if not state.bootReady or not Sounds.IsEnabled() then
		return false, nil
	end
	local now = getNow()
	local canPissed = true
	if state.lastCartPissedAt ~= nil then
		local dt = now - state.lastCartPissedAt
		if dt >= 0 and dt < Sounds.CRAFT_PISSED_COOLDOWN then
			canPissed = false
		end
	end
	if canPissed then
		local pissedOk, pissedId = tryRollGoblinPissed()
		if pissedOk then
			state.lastCartPissedAt = now
			return true, pissedId, "pissed"
		end
	end
	if not Sounds.IsUiEnabled() then
		return false, nil
	end
	local ok, playedId = playFile(Sounds.UI_SOUNDS.clear_cart, false)
	return ok, playedId, ok and "ui" or nil
end

function Sounds.OnCollectAllDone(count)
	if not state.bootReady or not Sounds.IsEnabled() or not Sounds.IsUiEnabled() then
		return false, nil
	end
	if count ~= nil and (tonumber(count) or 0) <= 0 then
		return false, nil
	end
	return playFile(Sounds.UI_SOUNDS.collect_done, false)
end

function Sounds.OnCraftTaskListOpen()
	if not state.bootReady or not Sounds.IsEnabled() or not Sounds.IsVoiceEnabled() then
		return false, nil
	end
	local id = pickFromList("peon_craft:open", Sounds.PEON_CRAFT.open)
	if not id then return false, nil end
	local ok, playedId = playFile(id, true)
	return ok, playedId, ok and "peon_open" or nil
end

function Sounds.OnCraftTaskStart()
	if not state.bootReady or not Sounds.IsEnabled() or not Sounds.IsVoiceEnabled() then
		return false, nil
	end
	local id = pickFromList("peon_craft:start", Sounds.PEON_CRAFT.start)
	if not id then return false, nil end
	local ok, playedId = playFile(id, true)
	return ok, playedId, ok and "peon_start" or nil
end

function Sounds.OnCraftTaskStep()
	if not state.bootReady or not Sounds.IsEnabled() or not Sounds.IsVoiceEnabled() then
		return false, nil
	end
	local now = getNow()
	if state.lastCraftPissedAt ~= nil then
		local dt = now - state.lastCraftPissedAt
		if dt >= 0 and dt < Sounds.CRAFT_PISSED_COOLDOWN then
			return false, nil
		end
	end
	local ok, playedId = tryRollGoblinPissed()
	if ok then state.lastCraftPissedAt = now end
	return ok, playedId, ok and "pissed" or nil
end

function Sounds.OnCraftCycleComplete()
	if not state.bootReady or not Sounds.IsEnabled() then
		return false, nil, nil
	end
	local uiId, voiceId = nil, nil
	if Sounds.IsUiEnabled() then
		local okUi, idUi = playFile(Sounds.UI_SOUNDS.craft_done, false)
		if okUi then uiId = idUi end
	end
	if Sounds.IsVoiceEnabled() then
		local okV, idV = playFile(Sounds.PEON_CRAFT.complete, true)
		if okV then voiceId = idV end
	end
	return (uiId ~= nil or voiceId ~= nil), uiId, voiceId
end

function Sounds.OnAllPosted()
	if not state.bootReady or not Sounds.IsEnabled() or not Sounds.IsUiEnabled() then
		return false, nil
	end
	return playFile(Sounds.UI_SOUNDS.all_posted, false)
end

-- Live Soundboard Preview APIs (bypass cooldown & bootReady; still respect Master mute)

function Sounds.PreviewGreeting()
	if not Sounds.IsEnabled() then return false, nil, "muted" end
	local raceKey = Sounds.GetResolvedRace()
	local id = pickFromPool(raceKey, Sounds.GetGender(), "greeting")
	if not id then return false, nil, "empty" end
	local ok, playedId = playFile(id, true)
	return ok, playedId, ok and (Sounds.GetRaceLabel(raceKey) .. " Greeting") or "playback_failed"
end

function Sounds.PreviewFarewell()
	if not Sounds.IsEnabled() then return false, nil, "muted" end
	local raceKey = Sounds.GetResolvedRace()
	local id = pickFromPool(raceKey, Sounds.GetGender(), "farewell")
	if not id then return false, nil, "empty" end
	local ok, playedId = playFile(id, true)
	return ok, playedId, ok and (Sounds.GetRaceLabel(raceKey) .. " Farewell") or "playback_failed"
end

function Sounds.PreviewUiClick()
	if not Sounds.IsEnabled() then return false, nil, "muted" end
	local ok, playedId = playFile(Sounds.UI_SOUNDS.tab, false)
	return ok, playedId, ok and "UI Tab Click" or "playback_failed"
end
