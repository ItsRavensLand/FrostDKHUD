--[[--------------------------------------------------------------------------
	FrostDKHUD - Frost Death Knight combat HUD, next-action alert and options.
	For ElvUI 6.09 on World of Warcraft 3.3.5a (Interface 30300), Lua 5.1.
--------------------------------------------------------------------------]]

local E, L, V, P, G = unpack(ElvUI)
local HUD = E:NewModule("FrostDKHUD", "AceEvent-3.0", "AceTimer-3.0")

E.FrostDKHUD = HUD

local format = string.format
local abs, ceil, floor, max, sin = math.abs, math.ceil, math.floor, math.max, math.sin
local GetTime = GetTime
local GetSpellInfo = GetSpellInfo
local GetSpellCooldown = GetSpellCooldown
local UnitAura = UnitAura
local UnitDebuff = UnitDebuff
local UnitPower = UnitPower
local UnitHealth = UnitHealth
local UnitHealthMax = UnitHealthMax
local UnitExists = UnitExists
local UnitIsDeadOrGhost = UnitIsDeadOrGhost
local UnitCanAttack = UnitCanAttack
local UnitAffectingCombat = UnitAffectingCombat
local IsSpellInRange = IsSpellInRange
local GetRuneCooldown = GetRuneCooldown
local GetRuneType = GetRuneType
local InCombatLockdown = InCombatLockdown
local PlaySound = PlaySound

local RUNIC_POWER = SPELL_POWER_RUNIC_POWER or 6
local RUNE_BLOOD, RUNE_UNHOLY, RUNE_FROST, RUNE_DEATH = 1, 2, 3, 4

local TICK_INTERVAL = 0.1
local SHAKE_SPEED = 14
local SHAKE_AMPLITUDE = 2.5
local DISEASE_ALERT_THRESHOLD = 3.0
local OBLITERATE_RP_LIMIT = 85

local AURAS = {
	{
		key = "killingMachine",
		name = "Killing Machine",
		aliases = { "Killing Machine" },
		spellID = 51128,
		maxDuration = 30,
		shake = true,
	},
	{
		key = "freezingFog",
		name = "Freezing Fog",
		aliases = { "Freezing Fog", "Rime" },
		spellID = 59052,
		maxDuration = 15,
		shake = true,
	},
	{
		key = "unbreakableArmor",
		name = "Unbreakable Armor",
		aliases = { "Unbreakable Armor" },
		spellID = 51271,
		maxDuration = 20,
		cooldown = true,
	},
	{
		key = "hornOfWinter",
		name = "Horn of Winter",
		aliases = { "Horn of Winter" },
		spellID = 57330,
		maxDuration = 120,
		cooldown = true,
		warnWhenMissing = true,
	},
}

local AURA_BY_KEY = {}
for _, def in ipairs(AURAS) do
	AURA_BY_KEY[def.key] = def
end

local DISEASES = {
	{
		key = "frostFever",
		name = "Frost Fever",
		aliases = { "Frost Fever" },
		spellID = 55095,
		maxDuration = 15,
	},
	{
		key = "bloodPlague",
		name = "Blood Plague",
		aliases = { "Blood Plague" },
		spellID = 55078,
		maxDuration = 15,
	},
}

local ALERTS = {
	icebound = { label = "USE ICEBOUND FORTITUDE", color = "icebound" },
	deathPact = { label = "DEATH PACT", color = "deathPact" },
	pestilence = { label = "REFRESH WITH PESTILENCE", color = "pestilence" },
	frostStrikeDump = { label = "DUMP: FROST STRIKE", color = "frostStrike" },
	killingMachine = { label = "KILLING MACHINE", color = "frostStrike" },
	howlingBlast = { label = "FREEZING FOG", color = "howlingBlast" },
	obliterate = { label = "OBLITERATE", color = "obliterate" },
	bloodStrike = { label = "BLOOD STRIKE", color = "bloodStrike" },
	hornOfWinter = { label = "HORN OF WINTER", color = "hornOfWinter" },
}

local SOUNDS = {
	["None"] = "None",
	["Raid Warning"] = "Raid Warning",
	["Tell Message"] = "Tell Message",
	["Ready Check"] = "Ready Check",
	["Map Ping"] = "Map Ping",
}

local SOUND_KEYS = {
	["Raid Warning"] = "RaidWarning",
	["Tell Message"] = "TellMessage",
	["Ready Check"] = "ReadyCheck",
	["Map Ping"] = "MapPing",
}

-- ElvUI profile defaults. These are merged into the profile before login.
P.FrostDKHUD = {
	general = {
		enabled = true,
		rangeCheck = true,
		lowHPThreshold = 35,
	},
	alert = {
		enabled = true,
		font = "PT Sans Narrow",
		fontSize = 26,
		outline = "OUTLINE",
		format = "[ %s ]",
		combatOnly = true,
		colors = {
			icebound = { r = 0.35, g = 0.75, b = 1.00 },
			deathPact = { r = 0.75, g = 0.45, b = 1.00 },
			pestilence = { r = 0.60, g = 1.00, b = 0.40 },
			frostStrike = { r = 0.30, g = 0.65, b = 1.00 },
			howlingBlast = { r = 0.55, g = 0.90, b = 1.00 },
			obliterate = { r = 0.90, g = 0.90, b = 0.90 },
			bloodStrike = { r = 1.00, g = 0.25, b = 0.25 },
			hornOfWinter = { r = 1.00, g = 0.82, b = 0.25 },
		},
	},
	hud = {
		enabled = true,
		backdrop = true,
		diseasePositionV = "BOTTOM",
		diseasePositionH = "LEFT",
		diseaseSize = 0,
		iconSize = 40,
		spacing = 4,
		iconsPerRow = 4,
		orientation = "HORIZONTAL",
		timerPosition = "ABOVE",
		icons = {
			killingMachine = true,
			freezingFog = true,
			unbreakableArmor = true,
			hornOfWinter = true,
		},
		order = { "killingMachine", "freezingFog", "unbreakableArmor", "hornOfWinter" },
		colors = {
			high = { r = 0.20, g = 1.00, b = 0.20 },
			mid = { r = 1.00, g = 0.90, b = 0.20 },
			low = { r = 1.00, g = 0.20, b = 0.20 },
		},
	},
	effects = {
		soundEnabled = false,
		sound = "Raid Warning",
		flash = true,
		wobble = true,
		wobbleThreshold = 3.5,
	},
	customSpells = {},
}

local function FormatTime(seconds)
	if seconds < 0 then seconds = 0 end

	if seconds >= 60 then
		local minutes = floor(seconds / 60)
		return format("%d:%02d", minutes, floor(seconds - minutes * 60))
	elseif seconds >= 10 then
		return format("%d", ceil(seconds))
	else
		return format("%.1f", seconds)
	end
end

local function DurationColor(remaining, total, colors)
	local percent = (total and total > 0) and (remaining / total) or 0
	local high, mid, low = colors.high, colors.mid, colors.low

	if percent >= 0.5 then
		local t = (1 - percent) * 2
		return high.r + (mid.r - high.r) * t, high.g + (mid.g - high.g) * t, high.b + (mid.b - high.b) * t
	elseif percent >= 0.25 then
		local t = (0.5 - percent) * 4
		return mid.r + (low.r - mid.r) * t, mid.g + (low.g - mid.g) * t, mid.b + (low.b - mid.b) * t
	end

	return low.r, low.g, low.b
end

local function FormatAlert(label, pattern)
	if type(pattern) ~= "string" or pattern == "" then
		pattern = "[ %s ]"
	end

	local ok, text = pcall(format, pattern, label)
	if not ok or type(text) ~= "string" then
		return "[ " .. label .. " ]"
	end
	return text
end

local function GetTexCoords()
	local coords = E.TexCoords
	if type(coords) == "table" and coords[1] then
		if coords[1] > 0 or coords[2] < 1 or coords[3] > 0 or coords[4] < 1 then
			return coords[1], coords[2], coords[3], coords[4]
		end
	elseif type(coords) == "function" then
		local ok, left, right, top, bottom = pcall(coords)
		if ok and left then
			return left, right, top, bottom
		end
	end

	return 0.08, 0.92, 0.08, 0.92
end

local function FetchFont(name)
	local lsm = E.Libs and E.Libs.LSM
	local path = lsm and lsm:Fetch("font", name, true)
	return path or "Fonts\\ARIALN.TTF"
end

local function GetFontValues()
	local lsm = E.Libs and E.Libs.LSM
	if lsm and lsm.HashTable then
		return lsm:HashTable("font")
	end

	return {
		["PT Sans Narrow"] = "PT Sans Narrow",
		["Homespun"] = "Homespun",
		["Arial Narrow"] = "Arial Narrow",
	}
end

local function NormalizeOrder(order)
	local result, seen = {}, {}

	for _, key in ipairs(order or {}) do
		if AURA_BY_KEY[key] and not seen[key] then
			result[#result + 1] = key
			seen[key] = true
		end
	end

	for _, def in ipairs(AURAS) do
		if not seen[def.key] then
			result[#result + 1] = def.key
		end
	end

	return result
end

local function MergeDefaults(target, defaults)
	for key, value in pairs(defaults) do
		if type(value) == "table" then
			local current = target[key]
			if type(current) ~= "table" then
				current = {}
				target[key] = current
			end
			MergeDefaults(current, value)
		elseif target[key] == nil then
			target[key] = value
		end
	end
end

local function AuraActive(aura, now)
	return aura.expiration and aura.expiration > (now or GetTime())
end

local function DebuffActive(debuff, now)
	return debuff.expiration and debuff.expiration > (now or GetTime())
end

function HUD:GetDB()
	if E.db then
		local db = E.db.FrostDKHUD
		if not db then
			db = E:CopyTable({}, P.FrostDKHUD)
			E.db.FrostDKHUD = db
		elseif self.dbTable ~= db then
			-- Profiles saved before a new option existed still receive new defaults.
			MergeDefaults(db, P.FrostDKHUD)
		end
		self.dbTable = db
		return db
	end
	return P.FrostDKHUD
end

function HUD:Initialize()
	if self.initialized then return end
	self.initialized = true

	self.db = self:GetDB()
	self.db.hud.order = NormalizeOrder(self.db.hud.order)
	if self.db.alert and self.db.alert.combatOnly == false then
		self.db.alert.combatOnly = true
	end

	if E.myclass ~= "DEATHKNIGHT" then
		return
	end

	self.font = FetchFont("PT Sans Narrow")
	self.auras = {}
	self.debuffs = {}
	self.customSlots = {}
	self.customStates = {}
	self.pendingCustom = { name = "", unit = "player", filter = "HELPFUL" }
	self.scannedOnce = false
	self.textElapsed = 0
	self.tickElapsed = 0
	self.alertKey = nil
	self.pulseTimer = 0
	self.flashAlpha = 0

	for _, def in ipairs(AURAS) do
		self.auras[def.key] = { expiration = nil, duration = nil, count = 0, active = false, wasActive = false }
	end
	for _, def in ipairs(DISEASES) do
		self.debuffs[def.key] = { expiration = nil, duration = nil, index = nil }
	end

	self:CreateHUD()
	self:CreateAlert()
	self:CreateFlash()

	local driver = CreateFrame("Frame", nil, E.UIParent)
	driver:SetSize(1, 1)
	driver:SetPoint("TOPLEFT", E.UIParent, "TOPLEFT", 0, 0)
	driver:SetAlpha(0)
	driver:EnableMouse(false)
	driver:SetScript("OnUpdate", function(_, elapsed)
		HUD:OnUpdate(elapsed)
	end)
	self.driver = driver

	self:RegisterEvent("PLAYER_ENTERING_WORLD", "Refresh")
	self:RegisterEvent("PLAYER_TARGET_CHANGED", "OnTargetChanged")
	self:RegisterEvent("UNIT_AURA", "OnUnitAura")
	self:RegisterEvent("UNIT_RUNIC_POWER", "OnUnitPower")
	self:RegisterEvent("UNIT_HEALTH", "OnUnitHealthChanged")
	self:RegisterEvent("RUNE_POWER_UPDATE", "OnRuneUpdate")
	self:RegisterEvent("RUNE_TYPE_UPDATE", "OnRuneUpdate")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnCombatChanged")
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnCombatChanged")
	self:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED", "OnCombatLogEvent")
	self:ScheduleRepeatingTimer("ScanAuras", 1)

	self:ApplyAll()
	self:ScanAuras()
	self:ScanTargetDebuffs()
	self:ScanCustomAuras()
	self:EvaluateRotation(true)
end

function HUD:CreateHUD()
	local frame = CreateFrame("Frame", nil, E.UIParent)
	frame:SetSize(200, 90)
	frame:SetPoint("CENTER", E.UIParent, "CENTER", 0, -200)
	frame:SetFrameStrata("MEDIUM")
	frame:EnableMouse(false)

	if frame.CreateBackdrop then
		frame:CreateBackdrop("Transparent")
	else
		frame:SetBackdrop({
			bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
			edgeFile = "Interface\\Buttons\\WHITE8X8",
			edgeSize = 1,
		})
		frame:SetBackdropColor(0, 0, 0, 0.7)
		frame:SetBackdropBorderColor(0, 0, 0, 1)
	end
	if type(frame.backdrop) == "table" then
		frame.backdrop:ClearAllPoints()
		frame.backdrop:SetPoint("TOPLEFT", frame, "TOPLEFT", -4, 4)
		frame.backdrop:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 4, -4)
	end

	self.frame = frame

	E:CreateMover(frame, "FrostDKHUDMover", "Frost DK HUD", nil, nil, nil, "ALL,GENERAL")

	for _, def in ipairs(AURAS) do
		self:CreateWidget(def)
	end
	for _, def in ipairs(DISEASES) do
		self:CreateDiseaseWidget(def)
	end
	self:CreatePestilenceBar()
end

function HUD:CreateWidget(def)
	local holder = CreateFrame("Frame", nil, self.frame)
	holder:SetSize(40, 40)
	holder:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 0, 0)
	holder:SetFrameLevel(self.frame:GetFrameLevel() + 1)
	holder:EnableMouse(false)
	holder:Hide()

	local icon = CreateFrame("Frame", nil, holder)
	icon:SetSize(40, 40)
	icon:SetPoint("CENTER", holder, "CENTER", 0, 0)
	icon:SetFrameLevel(holder:GetFrameLevel() + 1)
	icon:EnableMouse(true)

	if icon.CreateBackdrop then
		icon:CreateBackdrop("Default")
	else
		icon:SetBackdrop({
			bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
			edgeFile = "Interface\\Buttons\\WHITE8X8",
			edgeSize = 1,
		})
		icon:SetBackdropColor(0, 0, 0, 0.8)
		icon:SetBackdropBorderColor(0, 0, 0, 1)
	end

	local texture = icon:CreateTexture(nil, "ARTWORK")
	texture:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
	texture:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
	texture:SetDesaturated(false)
	texture:SetTexCoord(GetTexCoords())

	local timer = icon:CreateFontString(nil, "OVERLAY")
	timer:SetFont(self.font, 12, "OUTLINE")
	timer:SetPoint("BOTTOM", icon, "TOP", 0, 3)
	timer:SetJustifyH("CENTER")

	local stack = icon:CreateFontString(nil, "OVERLAY")
	stack:SetFont(self.font, 10, "OUTLINE")
	stack:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 1)
	stack:SetJustifyH("RIGHT")
	stack:Hide()

	icon:SetScript("OnEnter", function(owner)
		HUD:ShowTooltip(def, owner)
	end)
	icon:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	def.widget = {
		holder = holder,
		icon = icon,
		texture = texture,
		timer = timer,
		stack = stack,
		shakeOffset = 0,
	}

	local spellName, _, iconPath = GetSpellInfo(def.spellID)
	def.spellName = spellName or def.name
	def.iconPath = iconPath or "Interface\\Icons\\INV_Misc_QuestionMark"
	texture:SetTexture(def.iconPath)
end

function HUD:CreateDiseaseWidget(def)
	local holder = CreateFrame("Frame", nil, self.frame)
	holder:SetSize(22, 22)
	holder:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 0, 0)
	holder:SetFrameLevel(self.frame:GetFrameLevel() + 1)
	holder:EnableMouse(false)
	holder:Hide()

	local icon = CreateFrame("Frame", nil, holder)
	icon:SetSize(22, 22)
	icon:SetPoint("CENTER", holder, "CENTER", 0, 0)
	icon:SetFrameLevel(holder:GetFrameLevel() + 1)
	icon:EnableMouse(true)

	if icon.CreateBackdrop then
		icon:CreateBackdrop("Default")
	else
		icon:SetBackdrop({
			bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
			edgeFile = "Interface\\Buttons\\WHITE8X8",
			edgeSize = 1,
		})
		icon:SetBackdropColor(0, 0, 0, 0.8)
		icon:SetBackdropBorderColor(0, 0, 0, 1)
	end

	local texture = icon:CreateTexture(nil, "ARTWORK")
	texture:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
	texture:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
	texture:SetDesaturated(false)
	texture:SetTexCoord(GetTexCoords())

	local timer = icon:CreateFontString(nil, "OVERLAY")
	timer:SetFont(self.font, 8, "OUTLINE")
	timer:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
	timer:SetJustifyH("RIGHT")

	icon:SetScript("OnEnter", function(owner)
		HUD:ShowDebuffTooltip(def, owner)
	end)
	icon:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	def.widget = {
		holder = holder,
		icon = icon,
		texture = texture,
		timer = timer,
	}

	local spellName, _, iconPath = GetSpellInfo(def.spellID)
	def.spellName = spellName or def.name
	def.iconPath = iconPath or "Interface\\Icons\\INV_Misc_QuestionMark"
	texture:SetTexture(def.iconPath)
end

local PESTILENCE_SPELL_ID = 50842
local FROST_FEVER_SPELL_ID = 55095
local BLOOD_PLAGUE_SPELL_ID = 55078
local SPREAD_BAR_HEIGHT = 6
local SPREAD_BAR_GAP = 3
local SPREAD_WINDOW = 0.30
local SPREAD_DURATION = 21

local function CreateSingleSpreadBar(parent, label, key)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetSize(22, SPREAD_BAR_HEIGHT)
	bar:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
	bar:SetFrameLevel(parent:GetFrameLevel() + 2)
	bar:EnableMouse(true)

	bar:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	bar:SetBackdropColor(0, 0, 0, 0.85)
	bar:SetBackdropBorderColor(0, 0, 0, 1)

	local fill = bar:CreateTexture(nil, "ARTWORK")
	fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
	fill:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -1, 1)
	fill:SetTexture("Interface\\Buttons\\WHITE8X8")
	fill:SetVertexColor(0.42, 0.42, 0.46, 0.9)
	bar.fill = fill
	bar.label = label
	bar.diseaseKey = key

	bar:SetScript("OnEnter", function(owner)
		HUD:ShowPestilenceTooltip(owner)
	end)
	bar:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	return bar
end

function HUD:CreatePestilenceBar()
	if self.pestilenceBars then return end

	self.pestilenceBars = {
		ff = CreateSingleSpreadBar(self.frame, "Frost Fever", "ff"),
		bp = CreateSingleSpreadBar(self.frame, "Blood Plague", "bp"),
	}
	self.pestilenceState = {
		ffStatus = "none", -- "none" (gray), "green" (spread), "red" (not spread)
		bpStatus = "none",
		castTime = 0,
		pending = false,
		primaryGUID = nil,
		ffTargets = {},
		bpTargets = {},
		ffCount = 0,
		bpCount = 0,
	}
end

local function ApplyBarColor(bar, status)
	if not bar then return end
	if status == "green" then
		bar.fill:SetVertexColor(0.15, 0.88, 0.30, 1)
	elseif status == "red" then
		bar.fill:SetVertexColor(0.92, 0.18, 0.18, 1)
	else
		bar.fill:SetVertexColor(0.42, 0.42, 0.46, 0.9)
	end
end

function HUD:SetPestilenceBarState(ffStatus, bpStatus)
	if not self.pestilenceBars or not self.pestilenceState then return end
	local st = self.pestilenceState
	if ffStatus ~= nil then
		st.ffStatus = ffStatus
		ApplyBarColor(self.pestilenceBars.ff, ffStatus)
	end
	if bpStatus ~= nil then
		st.bpStatus = bpStatus
		ApplyBarColor(self.pestilenceBars.bp, bpStatus)
	end
end

function HUD:ResetPestilenceState()
	local st = self.pestilenceState
	if not st then return end
	st.castTime = 0
	st.pending = false
	st.primaryGUID = nil
	wipe(st.ffTargets)
	wipe(st.bpTargets)
	st.ffCount = 0
	st.bpCount = 0
	self:SetPestilenceBarState("none", "none")
end

function HUD:ShowPestilenceTooltip(owner)
	local st = self.pestilenceState
	if not st then return end

	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText("Pestilence Spread: " .. (owner.label or "Diseases"), 1, 1, 1)

	local function AddDiseaseLine(name, status, count, r, g, b)
		if status == "green" then
			GameTooltip:AddDoubleLine(name, "Spread (" .. count .. " target(s))", r, g, b, 0.15, 0.95, 0.35)
		elseif status == "red" then
			GameTooltip:AddDoubleLine(name, "Not spread", r, g, b, 1, 0.25, 0.25)
		else
			GameTooltip:AddDoubleLine(name, "Idle", r, g, b, 0.7, 0.7, 0.7)
		end
	end

	AddDiseaseLine("Frost Fever", st.ffStatus, st.ffCount, 0.6, 0.85, 1)
	AddDiseaseLine("Blood Plague", st.bpStatus, st.bpCount, 1, 0.55, 0.55)
	GameTooltip:Show()
end

function HUD:OnCombatLogEvent(_, timestamp, subEvent, sourceGUID, sourceName, sourceFlags, destGUID, destName, destFlags, spellId)
	local st = self.pestilenceState
	if not st then return end

	if subEvent == "UNIT_DIED" and destGUID then
		if st.ffTargets[destGUID] then
			st.ffTargets[destGUID] = nil
			st.ffCount = max(0, st.ffCount - 1)
			if st.ffCount == 0 and st.ffStatus == "green" and not st.pending then
				self:SetPestilenceBarState("none", nil)
			end
		end
		if st.bpTargets[destGUID] then
			st.bpTargets[destGUID] = nil
			st.bpCount = max(0, st.bpCount - 1)
			if st.bpCount == 0 and st.bpStatus == "green" and not st.pending then
				self:SetPestilenceBarState(nil, "none")
			end
		end
		return
	end

	if sourceGUID ~= UnitGUID("player") then return end

	if subEvent == "SPELL_CAST_SUCCESS" and spellId == PESTILENCE_SPELL_ID then
		st.castTime = GetTime()
		st.pending = true
		st.primaryGUID = destGUID
		wipe(st.ffTargets)
		wipe(st.bpTargets)
		st.ffCount = 0
		st.bpCount = 0
		return
	end

	if (subEvent == "SPELL_AURA_APPLIED" or subEvent == "SPELL_AURA_REFRESH") and st.castTime > 0 then
		local now = GetTime()
		if (now - st.castTime) <= SPREAD_WINDOW and destGUID and destGUID ~= st.primaryGUID then
			if spellId == FROST_FEVER_SPELL_ID then
				if not st.ffTargets[destGUID] then
					st.ffTargets[destGUID] = true
					st.ffCount = st.ffCount + 1
				end
				self:SetPestilenceBarState("green", nil)
			elseif spellId == BLOOD_PLAGUE_SPELL_ID then
				if not st.bpTargets[destGUID] then
					st.bpTargets[destGUID] = true
					st.bpCount = st.bpCount + 1
				end
				self:SetPestilenceBarState(nil, "green")
			end
		end
	elseif subEvent == "SPELL_AURA_REMOVED" and destGUID then
		if spellId == FROST_FEVER_SPELL_ID and st.ffTargets[destGUID] then
			st.ffTargets[destGUID] = nil
			st.ffCount = max(0, st.ffCount - 1)
			if st.ffCount == 0 and st.ffStatus == "green" and not st.pending then
				self:SetPestilenceBarState("none", nil)
			end
		elseif spellId == BLOOD_PLAGUE_SPELL_ID and st.bpTargets[destGUID] then
			st.bpTargets[destGUID] = nil
			st.bpCount = max(0, st.bpCount - 1)
			if st.bpCount == 0 and st.bpStatus == "green" and not st.pending then
				self:SetPestilenceBarState(nil, "none")
			end
		end
	end
end

function HUD:UpdatePestilenceBar(now)
	local st = self.pestilenceState
	if not st or st.castTime <= 0 then return end

	if st.pending and (now - st.castTime) >= SPREAD_WINDOW then
		st.pending = false
		local ff = st.ffCount > 0 and "green" or "red"
		local bp = st.bpCount > 0 and "green" or "red"
		self:SetPestilenceBarState(ff, bp)
	elseif not st.pending and (now - st.castTime) >= SPREAD_DURATION then
		self:ResetPestilenceState()
	end
end

function HUD:CreateCustomWidget()
	local holder = CreateFrame("Frame", nil, self.frame)
	holder:SetSize(40, 40)
	holder:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", 0, 0)
	holder:SetFrameLevel(self.frame:GetFrameLevel() + 1)
	holder:EnableMouse(false)
	holder:Hide()

	local icon = CreateFrame("Frame", nil, holder)
	icon:SetSize(40, 40)
	icon:SetPoint("CENTER", holder, "CENTER", 0, 0)
	icon:SetFrameLevel(holder:GetFrameLevel() + 1)
	icon:EnableMouse(true)

	if icon.CreateBackdrop then
		icon:CreateBackdrop("Default")
	else
		icon:SetBackdrop({
			bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
			edgeFile = "Interface\\Buttons\\WHITE8X8",
			edgeSize = 1,
		})
		icon:SetBackdropColor(0, 0, 0, 0.8)
		icon:SetBackdropBorderColor(0, 0, 0, 1)
	end

	local texture = icon:CreateTexture(nil, "ARTWORK")
	texture:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
	texture:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
	texture:SetDesaturated(false)
	texture:SetTexCoord(GetTexCoords())

	local timer = icon:CreateFontString(nil, "OVERLAY")
	timer:SetFont(self.font, 12, "OUTLINE")
	timer:SetPoint("BOTTOM", icon, "TOP", 0, 3)
	timer:SetJustifyH("CENTER")

	local stack = icon:CreateFontString(nil, "OVERLAY")
	stack:SetFont(self.font, 10, "OUTLINE")
	stack:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 1)
	stack:SetJustifyH("RIGHT")
	stack:Hide()

	local widget = {
		holder = holder,
		icon = icon,
		texture = texture,
		timer = timer,
		stack = stack,
		shakeOffset = 0,
	}

	icon:SetScript("OnEnter", function(owner)
		HUD:ShowCustomTooltip(widget, owner)
	end)
	icon:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	return widget
end

function HUD:EnsureCustomSlots()
	local list = self.db.customSpells or {}

	for i = 1, #list do
		local slot = self.customSlots[i]
		if not slot then
			slot = self:CreateCustomWidget()
			self.customSlots[i] = slot
		end

		local entry = list[i]
		slot.entry = entry
		slot.index = i
		slot.texture:SetTexture(entry.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		self.customStates[i] = self.customStates[i] or { expiration = nil, duration = nil, count = 0 }
	end

	for i = #list + 1, #self.customSlots do
		local slot = self.customSlots[i]
		slot.holder:Hide()
		slot.icon:Hide()
		slot.entry = nil
	end
end

function HUD:CreateAlert()
	local frame = CreateFrame("Frame", nil, E.UIParent)
	frame:SetSize(640, 50)
	frame:SetPoint("TOP", E.UIParent, "TOP", 0, -140)
	frame:SetFrameStrata("HIGH")
	frame:EnableMouse(false)
	frame:SetAlpha(1)

	local text = frame:CreateFontString(nil, "OVERLAY")
	text:SetPoint("CENTER")
	text:SetJustifyH("CENTER")
	text:SetWordWrap(false)
	frame.text = text

	self.alertFrame = frame
	E:CreateMover(frame, "FrostDKAlertMover", "Frost DK Spell Alert", nil, nil, nil, "ALL,GENERAL")
end

function HUD:CreateFlash()
	local frame = CreateFrame("Frame", nil, E.UIParent)
	frame:SetAllPoints(E.UIParent)
	frame:SetFrameStrata("FULLSCREEN")
	frame:EnableMouse(false)
	frame:SetAlpha(0)
	frame:Hide()

	local texture = frame:CreateTexture(nil, "OVERLAY")
	texture:SetAllPoints(frame)
	texture:SetTexture(E.media and E.media.blankTex or "Interface\\Buttons\\WHITE8X8")
	texture:SetBlendMode("ADD")
	frame.texture = texture

	self.flashFrame = frame
end

function HUD:NormalizeAuraLookup()
	self.auraLookup = self.auraLookup or {}
	for _, def in ipairs(AURAS) do
		self.auraLookup[def.spellName] = def
		for _, alias in ipairs(def.aliases) do
			self.auraLookup[alias] = def
		end
	end
end

function HUD:NormalizeDebuffLookup()
	self.debuffLookup = self.debuffLookup or {}
	for _, def in ipairs(DISEASES) do
		self.debuffLookup[def.spellName] = def
		for _, alias in ipairs(def.aliases) do
			self.debuffLookup[alias] = def
		end
	end
end

function HUD:ScanAuras()
	if not self.auras then return end

	if not self.auraLookup then
		self:NormalizeAuraLookup()
	end

	for _, def in ipairs(AURAS) do
		local aura = self.auras[def.key]
		aura.wasActive = aura.active or false
		aura.expiration = nil
		aura.duration = nil
		aura.count = 0
		aura.active = false
	end

	local now = GetTime()
	for i = 1, 40 do
		local name, _, _, count, _, duration, expirationTime = UnitAura("player", i, "HELPFUL")
		if not name then break end

		local def = self.auraLookup[name]
		if def then
			local aura = self.auras[def.key]
			aura.expiration = expirationTime
			aura.duration = duration
			aura.count = count or 1
			aura.active = (expirationTime and expirationTime > now) and true or false
		end
	end

	for _, def in ipairs(AURAS) do
		local aura = self.auras[def.key]
		if aura.active and not aura.wasActive and self.scannedOnce then
			if def.key == "killingMachine" or def.key == "freezingFog" then
				self:OnProcGained(def.key)
			end
		end
	end
	self.scannedOnce = true

	if self.customStates then
		self:ScanCustomAuras()
	end
end

function HUD:ScanTargetDebuffs()
	if not self.debuffs then return end

	if not self.debuffLookup then
		self:NormalizeDebuffLookup()
	end

	for _, def in ipairs(DISEASES) do
		local debuff = self.debuffs[def.key]
		debuff.expiration = nil
		debuff.duration = nil
		debuff.index = nil
	end

	if not UnitExists("target") then return end

	for i = 1, 40 do
		local name, _, _, _, _, duration, expirationTime, unitCaster = UnitDebuff("target", i)
		if not name then break end

		local def = self.debuffLookup[name]
		if def and unitCaster == "player" then
			local debuff = self.debuffs[def.key]
			debuff.expiration = expirationTime
			debuff.duration = duration
			debuff.index = i
		end
	end
end

function HUD:ScanCustomAuras()
	if not self.customStates then return end

	local db = self.db or self:GetDB()
	local list = db.customSpells or {}

	for i = 1, #list do
		local entry = list[i]
		local state = self.customStates[i]
		if not state then
			state = { expiration = nil, duration = nil, count = 0 }
			self.customStates[i] = state
		end

		state.expiration = nil
		state.duration = nil
		state.count = 0
		state.found = false

		if entry.enabled ~= false then
			for j = 1, 40 do
				local name, _, _, count, _, duration, expirationTime = UnitAura(entry.unit, j, entry.filter)
				if not name then break end
				if name == entry.name then
					state.expiration = expirationTime
					state.duration = duration
					state.count = count or 1
					state.found = true
					break
				end
			end
		end
	end
end

function HUD:FindCustomAuraIndex(entry)
	for i = 1, 40 do
		local name = UnitAura(entry.unit, i, entry.filter)
		if not name then return nil end
		if name == entry.name then
			return i
		end
	end
end

function HUD:ShowCustomTooltip(widget, owner)
	local entry = widget and widget.entry
	if not entry then return end

	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")

	local index = self:FindCustomAuraIndex(entry)
	if index then
		GameTooltip:SetUnitAura(entry.unit, index, entry.filter)
	else
		GameTooltip:SetText(entry.name, 1, 1, 1)
	end

	local state = self.customStates[widget.index]
	local now = GetTime()
	local status, r, g, b
	if state and state.found and (not state.expiration or state.expiration == 0 or state.expiration > now) then
		if state.expiration and state.expiration > 0 then
			status = format("Active - %s", FormatTime(state.expiration - now))
		else
			status = "Active"
		end
		r, g, b = 0, 1, 0
	else
		status = "Not found"
		r, g, b = 0.7, 0.7, 0.7
	end

	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Status", status, 1, 1, 1, r, g, b)
	GameTooltip:Show()
end

function HUD:AreDiseasesExpiring()
	if not self.debuffs then return false end

	local now = GetTime()
	for _, def in ipairs(DISEASES) do
		local debuff = self.debuffs[def.key]
		if DebuffActive(debuff, now) and (debuff.expiration - now) < DISEASE_ALERT_THRESHOLD then
			return true
		end
	end

	return false
end

function HUD:FindAuraIndex(def)
	for i = 1, 40 do
		local name = UnitAura("player", i, "HELPFUL")
		if not name then return nil end
		if name == def.spellName or self.auraLookup[name] == def then
			return i
		end
	end
end

function HUD:FindDebuffIndex(def)
	if not UnitExists("target") then return nil end

	for i = 1, 40 do
		local name, _, _, _, _, _, _, unitCaster = UnitDebuff("target", i)
		if not name then return nil end
		if (name == def.spellName or self.debuffLookup[name] == def) and unitCaster == "player" then
			return i
		end
	end
end

function HUD:ShowTooltip(def, owner)
	if not def then return end

	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")

	local index = self:FindAuraIndex(def)
	if index then
		GameTooltip:SetUnitAura("player", index, "HELPFUL")
	else
		GameTooltip:SetText(def.spellName or def.name, 1, 1, 1)
	end

	local now = GetTime()
	local aura = self.auras and self.auras[def.key]
	local status, r, g, b

	if aura and AuraActive(aura, now) then
		status = format("Active - %s", FormatTime(aura.expiration - now))
		r, g, b = 0, 1, 0
	elseif def.cooldown then
		local start, duration = GetSpellCooldown(def.spellName)
		if start and duration and duration > 0 and (start + duration - now) > 1.5 then
			status = format("Cooldown - %s", FormatTime(start + duration - now))
			r, g, b = 1, 0, 0
		elseif def.warnWhenMissing then
			status = "Missing buff"
			r, g, b = 1, 0, 0
		else
			status = "Ready"
			r, g, b = 0, 1, 0
		end
	else
		status = "Inactive"
		r, g, b = 0.7, 0.7, 0.7
	end

	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Status", status, 1, 1, 1, r, g, b)
	GameTooltip:Show()
end

function HUD:ShowDebuffTooltip(def, owner)
	if not def then return end

	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")

	local index = self:FindDebuffIndex(def)
	if index then
		GameTooltip:SetUnitDebuff("target", index)
	else
		GameTooltip:SetText(def.spellName or def.name, 1, 1, 1)
	end

	local now = GetTime()
	local debuff = self.debuffs and self.debuffs[def.key]
	local status, r, g, b

	if debuff and DebuffActive(debuff, now) then
		status = format("Active - %s", FormatTime(debuff.expiration - now))
		r, g, b = 0, 1, 0
	else
		status = "Missing on target"
		r, g, b = 1, 0, 0
	end

	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Status", status, 1, 1, 1, r, g, b)
	GameTooltip:Show()
end

function HUD:IsSpellReady(spellID)
	local name = GetSpellInfo(spellID)
	if not name then return false end

	local start, duration = GetSpellCooldown(name)
	if not start or not duration or duration <= 0 then
		return true
	end

	return start == 0 or (start + duration) <= GetTime()
end

function HUD:GetRunes()
	local blood, frost, unholy, death = 0, 0, 0, 0

	for i = 1, 6 do
		local _, _, ready = GetRuneCooldown(i)
		if ready then
			local runeType = GetRuneType(i)
			if runeType == RUNE_BLOOD then
				blood = blood + 1
			elseif runeType == RUNE_UNHOLY then
				unholy = unholy + 1
			elseif runeType == RUNE_FROST then
				frost = frost + 1
			elseif runeType == RUNE_DEATH then
				death = death + 1
			end
		end
	end

	return blood, frost, unholy, death
end

function HUD:IsInMeleeRange()
	if not UnitExists("target") then return false end

	self.frostStrikeName = self.frostStrikeName or GetSpellInfo(49143) or "Frost Strike"
	return IsSpellInRange(self.frostStrikeName, "target") == 1
end

function HUD:GetRecommendation()
	local auras = self.auras
	if not auras then return nil end

	local db = self.db
	local maxHealth = UnitHealthMax("player") or 0
	local runicPower = UnitPower("player", RUNIC_POWER) or 0

	-- 1. Emergency survival.
	if maxHealth > 0 and not UnitIsDeadOrGhost("player") then
		local healthPercent = UnitHealth("player") / maxHealth * 100
		if healthPercent < db.general.lowHPThreshold then
			if runicPower >= 20 and self:IsSpellReady(48792) then
				return "icebound"
			elseif runicPower >= 40 and UnitExists("pet") and self:IsSpellReady(48743) then
				return "deathPact"
			end
		end
	end

	-- 2. Proc priorities (Killing Machine & Freezing Fog only)
	if AuraActive(auras.killingMachine) then
		return "killingMachine"
	elseif AuraActive(auras.freezingFog) then
		return "howlingBlast"
	end

	return nil
end

function HUD:EvaluateRotation(force)
	if not self.alertFrame or not self.db then return end

	local general = self.db.general
	if not general.enabled or self.suppressedByUnholy then
		self.alertKey = nil
		if self.alertFrame:IsShown() then
			self.alertFrame:Hide()
		end
		return
	end

	local db = self.db.alert
	if not db or not db.enabled then
		self.alertKey = nil
		if self.alertFrame:IsShown() then
			self.alertFrame:Hide()
		end
		return
	end

	local inCombat = UnitAffectingCombat("player")
	local hasTarget = UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDeadOrGhost("target")

	local allowAlert = false
	if db.combatOnly then
		allowAlert = inCombat
	else
		allowAlert = inCombat or hasTarget
	end

	local key = allowAlert and self:GetRecommendation() or nil

	if not key then
		self.alertKey = nil
		if self.alertFrame:IsShown() then
			self.alertFrame:Hide()
		end
		return
	end

	local spell = ALERTS[key]
	local color = db.colors[spell.color] or db.colors.frostStrike
	local text = FormatAlert(spell.label, db.format)

	if force or key ~= self.alertKey then
		self.alertKey = key
		self.alertFrame.text:SetText(text)
		self.alertFrame.text:SetTextColor(color.r, color.g, color.b)
		self.alertFrame:SetScale(1)
		self.alertScaled = false
	end

	local alpha = 1
	if general.rangeCheck and key ~= "icebound" and key ~= "deathPact" then
		if not self:IsInMeleeRange() then
			alpha = 0.35
		end
	end
	self.alertFrame:SetAlpha(alpha)
	self.alertFrame:Show()
end

function HUD:ApplyAlert()
	if not self.alertFrame then return end

	self.db = self:GetDB()
	local db = self.db.alert
	local flags
	if db.outline == "OUTLINE" then
		flags = "OUTLINE"
	elseif db.outline == "THICK" then
		flags = "THICKOUTLINE"
	end

	local text = self.alertFrame.text
	text:SetFont(FetchFont(db.font), db.fontSize, flags)
	self.alertFrame:SetSize(660, ceil(db.fontSize * 1.7) + 10)

	self.alertKey = nil
	self:EvaluateRotation(true)
end

function HUD:ApplyHUD()
	if not self.frame then return end

	self.db = self:GetDB()
	local db = self.db.hud

	if not self.db.general.enabled or not db.enabled then
		self.frame:Hide()
		return
	end

	if db.backdrop ~= false then
		if type(self.frame.backdrop) == "table" then
			self.frame.backdrop:Show()
		end
	else
		if type(self.frame.backdrop) == "table" then
			self.frame.backdrop:Hide()
		end
	end

	db.order = NormalizeOrder(db.order)
	self:EnsureCustomSlots()

	local trackers = {}
	for _, key in ipairs(db.order) do
		local def = AURA_BY_KEY[key]
		if def and db.icons[key] ~= false then
			trackers[#trackers + 1] = { kind = "aura", def = def, size = db.iconSize }
		end
	end

	local customVisible = {}
	for i, entry in ipairs(self.db.customSpells or {}) do
		if entry.enabled ~= false then
			local slot = self.customSlots[i]
			local entrySize = entry.iconSize and entry.iconSize > 0 and entry.iconSize or db.iconSize
			trackers[#trackers + 1] = { kind = "custom", entry = entry, slot = slot, size = entrySize }
			customVisible[i] = true
		end
	end

	local size = db.iconSize
	local spacing = db.spacing
	local position = db.timerPosition
	local horizontal = db.orientation == "HORIZONTAL"
	local perRow = floor(tonumber(db.iconsPerRow) or 4)
	perRow = max(1, math.min(10, perRow))

	local maxSize = size
	for _, tracker in ipairs(trackers) do
		maxSize = max(maxSize, tracker.size)
	end

	local timerReserve = #trackers > 0 and position ~= "CENTER" and (max(10, floor(maxSize * 0.3)) + 6) or 0

	local diseaseSize = (db.diseaseSize and db.diseaseSize > 0) and db.diseaseSize or size
	local diseaseSpacing = spacing
	local diseaseWidth = #DISEASES * diseaseSize + (#DISEASES - 1) * diseaseSpacing
	local spreadBarReserve = SPREAD_BAR_HEIGHT + SPREAD_BAR_GAP
	local diseaseReserve = (#trackers > 0 and (diseaseSize + 4) or diseaseSize) + spreadBarReserve

	-- Build rows using the actual per-entry icon sizes, so custom size overrides
	-- still align. With a uniform size this reduces to the documented formulas.
	local rows = {}
	for i = 1, #trackers, perRow do
		local row = { items = {}, width = 0, height = 0 }
		for j = i, math.min(i + perRow - 1, #trackers) do
			local tracker = trackers[j]
			row.items[#row.items + 1] = tracker
			row.height = max(row.height, tracker.size)
		end
		for j, tracker in ipairs(row.items) do
			row.width = row.width + tracker.size
			if j > 1 then row.width = row.width + spacing end
		end
		rows[#rows + 1] = row
	end

	local gridWidth = 0
	local gridHeight = 0
	for r, row in ipairs(rows) do
		gridWidth = max(gridWidth, row.width)
		gridHeight = gridHeight + row.height
		if r > 1 then gridHeight = gridHeight + spacing end
	end

	local width = max(gridWidth, diseaseWidth)
	local height = gridHeight + timerReserve + diseaseReserve

	self.frame:SetSize(width, height)
	self.frame:Show()

	local diseaseV = db.diseasePositionV or "BOTTOM"
	local diseaseH = db.diseasePositionH or "LEFT"

	local diseaseStartX = 0
	if diseaseH == "RIGHT" then
		diseaseStartX = max(0, width - diseaseWidth)
	elseif diseaseH == "CENTER" then
		diseaseStartX = max(0, (width - diseaseWidth) / 2)
	end

	local yCursor
	if horizontal then
		if diseaseV == "TOP" then
			yCursor = (position == "BELOW" and timerReserve or 0)
		else
			yCursor = diseaseReserve + (position == "BELOW" and timerReserve or 0)
		end
	else
		if diseaseV == "TOP" then
			yCursor = diseaseReserve + (position == "ABOVE" and timerReserve or 0)
		else
			yCursor = position == "ABOVE" and timerReserve or 0
		end
	end

	for _, row in ipairs(rows) do
		local x = 0
		for _, tracker in ipairs(row.items) do
			local widget = tracker.kind == "aura" and tracker.def.widget or tracker.slot
			local centerOffset = (row.height - tracker.size) / 2

			widget.holder:SetSize(tracker.size, tracker.size)
			widget.holder:Show()
			widget.holder:ClearAllPoints()
			if horizontal then
				widget.holder:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", x, yCursor + centerOffset)
			else
				widget.holder:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -(yCursor + centerOffset))
			end

			widget.icon:SetSize(tracker.size, tracker.size)
			widget.icon:Show()

			local timerSize = max(9, floor(tracker.size * 0.3))
			local stackSize = max(8, floor(tracker.size * 0.24))

			widget.timer:SetFont(self.font, timerSize, "OUTLINE")
			widget.timer:ClearAllPoints()
			if position == "ABOVE" then
				widget.timer:SetPoint("BOTTOM", widget.icon, "TOP", 0, 3)
			elseif position == "BELOW" then
				widget.timer:SetPoint("TOP", widget.icon, "BOTTOM", 0, -3)
			else
				widget.timer:SetPoint("CENTER", widget.icon, "CENTER", 0, 0)
			end

			widget.stack:SetFont(self.font, stackSize, "OUTLINE")
			widget.stack:ClearAllPoints()
			widget.stack:SetPoint("BOTTOMRIGHT", widget.icon, "BOTTOMRIGHT", -2, 1)

			x = x + tracker.size + spacing
		end
		yCursor = yCursor + row.height + spacing
	end

	local visibleSet = {}
	for _, tracker in ipairs(trackers) do
		if tracker.kind == "aura" then
			visibleSet[tracker.def.key] = true
		end
	end

	for _, def in ipairs(AURAS) do
		if not visibleSet[def.key] then
			def.widget.holder:Hide()
			def.widget.icon:Hide()
		end
	end

	for i, slot in ipairs(self.customSlots) do
		if not customVisible[i] then
			slot.holder:Hide()
			slot.icon:Hide()
		end
	end

	local diseaseTimerSize = max(10, floor(diseaseSize * 0.34))
	for i, def in ipairs(DISEASES) do
		local widget = def.widget
		widget.holder:SetSize(diseaseSize, diseaseSize)
		widget.holder:Show()
		widget.holder:ClearAllPoints()
		local xPos = diseaseStartX + (i - 1) * (diseaseSize + diseaseSpacing)
		if diseaseV == "TOP" then
			widget.holder:SetPoint("TOPLEFT", self.frame, "TOPLEFT", xPos, -spreadBarReserve)
		else
			widget.holder:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", xPos, 0)
		end

		widget.icon:SetSize(diseaseSize, diseaseSize)
		widget.icon:Show()
		widget.timer:SetFont(self.font, diseaseTimerSize, "OUTLINE")
		widget.timer:ClearAllPoints()
		widget.timer:SetPoint("CENTER", widget.icon, "CENTER", 0, 0)
		widget.timer:SetJustifyH("CENTER")
	end

	if self.pestilenceBars then
		local barOrder = { self.pestilenceBars.ff, self.pestilenceBars.bp }
		for i, bar in ipairs(barOrder) do
			local xPos = diseaseStartX + (i - 1) * (diseaseSize + diseaseSpacing)
			bar:SetSize(diseaseSize, SPREAD_BAR_HEIGHT)
			bar:ClearAllPoints()
			if diseaseV == "TOP" then
				bar:SetPoint("TOPLEFT", self.frame, "TOPLEFT", xPos, 0)
			else
				bar:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", xPos, diseaseSize + SPREAD_BAR_GAP)
			end
			bar:Show()
		end
	end
end

function HUD:ApplyAll()
	self.db = self:GetDB()

	if not self.db.general.enabled or self.suppressedByUnholy then
		if self.frame then self.frame:Hide() end
		if self.alertFrame then self.alertFrame:Hide() end
		if self.flashFrame then
			self.flashFrame:Hide()
			self.flashAlpha = 0
		end
		self.alertKey = nil
		return
	end

	self:ApplyHUD()
	self:ApplyAlert()
end

function HUD:OnProcGained(key)
	local db = self.db
	if not db then return end

	if db.effects.flash then
		local colorKey = key == "killingMachine" and "frostStrike" or "howlingBlast"
		local color = db.alert.colors[colorKey] or db.alert.colors.frostStrike
		self:TriggerFlash(color)
		self.pulseTimer = 0.3
	end

	if db.effects.soundEnabled and db.effects.sound ~= "None" then
		local sound = SOUND_KEYS[db.effects.sound]
		if sound then
			PlaySound(sound)
		end
	end
end

function HUD:TriggerFlash(color)
	if not self.flashFrame then return end

	self.flashFrame.texture:SetVertexColor(color.r, color.g, color.b)
	self.flashAlpha = 0.22
	self.flashFrame:SetAlpha(self.flashAlpha)
	self.flashFrame:Show()
end

function HUD:OnUpdate(elapsed)
	if not self.initialized or self.suppressedByUnholy then return end

	self.db = self:GetDB()
	if not self.db.general.enabled then return end

	local now = GetTime()

	if self.flashAlpha > 0 then
		self.flashAlpha = self.flashAlpha - elapsed * 1.25
		if self.flashAlpha <= 0 then
			self.flashAlpha = 0
			self.flashFrame:Hide()
		else
			self.flashFrame:SetAlpha(self.flashAlpha)
		end
	end

	if self.pulseTimer > 0 then
		self.pulseTimer = max(0, self.pulseTimer - elapsed)
		local scale = 1 + 0.12 * (self.pulseTimer / 0.3)
		self.alertFrame:SetScale(scale)
		self.alertScaled = true
	elseif self.alertScaled then
		self.alertFrame:SetScale(1)
		self.alertScaled = false
	end

	local refresh = false
	self.textElapsed = self.textElapsed + elapsed
	if self.textElapsed >= TICK_INTERVAL then
		self.textElapsed = 0
		refresh = true
	end

	for _, def in ipairs(AURAS) do
		if def.widget and def.widget.holder:IsVisible() then
			self:UpdateWidget(def, now, refresh)
		end
	end

	for _, def in ipairs(DISEASES) do
		if def.widget and def.widget.holder:IsVisible() then
			self:UpdateDiseaseWidget(def, now, refresh)
		end
	end

	self:UpdatePestilenceBar(now)

	for i, slot in ipairs(self.customSlots) do
		if slot.entry and slot.holder:IsVisible() then
			self:UpdateCustomWidget(slot.entry, slot, self.customStates[i], now, refresh)
		end
	end

	self.tickElapsed = self.tickElapsed + elapsed
	if self.tickElapsed >= TICK_INTERVAL then
		self.tickElapsed = 0
		self:EvaluateRotation()
	end
end

function HUD:UpdateWidget(def, now, refresh)
	local aura = self.auras[def.key]
	local active = AuraActive(aura, now)
	local remaining, total

	if active then
		remaining = aura.expiration - now
		total = (aura.duration and aura.duration > 0) and aura.duration or def.maxDuration
	end

	local shakeOffset = 0
	if self.db.effects.wobble and def.shake and active and remaining < self.db.effects.wobbleThreshold and remaining > 0 then
		shakeOffset = sin(now * SHAKE_SPEED) * SHAKE_AMPLITUDE
	end

	local widget = def.widget
	if abs(shakeOffset - widget.shakeOffset) > 0.01 then
		widget.shakeOffset = shakeOffset
		widget.icon:ClearAllPoints()
		widget.icon:SetPoint("CENTER", widget.holder, "CENTER", shakeOffset, 0)
	end

	if not refresh then return end

	local text = ""
	local alpha = 0.35
	local r, g, b = 1, 1, 1
	local colors = self.db.hud.colors

	if active then
		r, g, b = DurationColor(remaining, total, colors)
		text = FormatTime(remaining)
		alpha = 1
	elseif def.cooldown then
		local start, duration = GetSpellCooldown(def.spellName)
		local cooldownRemaining
		if start and duration and duration > 0 then
			cooldownRemaining = start + duration - now
		end

		if cooldownRemaining and cooldownRemaining > 0 then
			r, g, b = DurationColor(cooldownRemaining, duration, colors)
			text = FormatTime(cooldownRemaining)
			alpha = 0.7
		elseif def.warnWhenMissing then
			r, g, b = colors.low.r, colors.low.g, colors.low.b
			text = "HORN"
			alpha = 0.6
		else
			r, g, b = colors.high.r, colors.high.g, colors.high.b
			text = "RDY"
			alpha = 0.5
		end
	end

	widget.timer:SetText(text)
	widget.timer:SetTextColor(r, g, b)
	widget.texture:SetAlpha(alpha)
	widget.texture:SetDesaturated(false)

	if aura.count > 1 then
		widget.stack:SetText(aura.count)
		widget.stack:Show()
	else
		widget.stack:Hide()
	end
end

function HUD:UpdateDiseaseWidget(def, now, refresh)
	if not refresh then return end

	local debuff = self.debuffs[def.key]
	local active = DebuffActive(debuff, now)
	local text = ""
	local alpha = 0.3
	local r, g, b = 1, 1, 1

	if active then
		local remaining = debuff.expiration - now
		local total = (debuff.duration and debuff.duration > 0) and debuff.duration or def.maxDuration
		r, g, b = DurationColor(remaining, total, self.db.hud.colors)
		text = FormatTime(remaining)
		alpha = 1
	end

	def.widget.timer:SetText(text)
	def.widget.timer:SetTextColor(r, g, b)
	def.widget.texture:SetAlpha(alpha)
	def.widget.texture:SetDesaturated(false)
end

function HUD:UpdateCustomWidget(entry, slot, state, now, refresh)
	local active = state and state.found
		and (not state.expiration or state.expiration == 0 or state.expiration > now)

	local remaining, total
	if active and state.expiration and state.expiration > 0 then
		remaining = state.expiration - now
		total = (state.duration and state.duration > 0) and state.duration or 15
	end

	local shakeOffset = 0
	if self.db.effects.wobble and remaining and remaining > 0 then
		local threshold = entry.wobbleThreshold or self.db.effects.wobbleThreshold
		if remaining < threshold then
			shakeOffset = sin(now * SHAKE_SPEED) * SHAKE_AMPLITUDE
		end
	end

	if abs(shakeOffset - slot.shakeOffset) > 0.01 then
		slot.shakeOffset = shakeOffset
		slot.icon:ClearAllPoints()
		slot.icon:SetPoint("CENTER", slot.holder, "CENTER", shakeOffset, 0)
	end

	if not refresh then return end

	local text = ""
	local alpha = active and 1 or 0.3
	local r, g, b = 1, 1, 1

	if remaining then
		r, g, b = DurationColor(remaining, total, self.db.hud.colors)
		text = FormatTime(remaining)
	end

	slot.timer:SetText(text)
	slot.timer:SetTextColor(r, g, b)
	slot.texture:SetAlpha(alpha)
	slot.texture:SetDesaturated(false)

	if state and state.count and state.count > 1 then
		slot.stack:SetText(state.count)
		slot.stack:Show()
	else
		slot.stack:Hide()
	end
end

function HUD:Refresh()
	self:ApplyAll()
	self:ScanAuras()
	self:ScanTargetDebuffs()
	self:ScanCustomAuras()
	self:EvaluateRotation(true)
end

function HUD:OnUnitAura(event, unit)
	if unit == "player" then
		self:ScanAuras()
	elseif unit == "target" then
		self:ScanTargetDebuffs()
	else
		return
	end
	self:ScanCustomAuras()
	self:EvaluateRotation()
end

function HUD:OnUnitPower(event, unit)
	if unit ~= "player" then return end
	self:EvaluateRotation()
end

function HUD:OnUnitHealthChanged(event, unit)
	if unit ~= "player" then return end
	self:EvaluateRotation()
end

function HUD:OnRuneUpdate()
	self:EvaluateRotation()
end

function HUD:OnCombatChanged()
	if not InCombatLockdown() then
		self:ResetPestilenceState()
	end
	self:EvaluateRotation(true)
end

function HUD:OnTargetChanged()
	self:ScanTargetDebuffs()
	self:ScanCustomAuras()
	self:EvaluateRotation(true)
end

function HUD:AddCustomSpell(raw, unit, filter)
	raw = tostring(raw or ""):match("^%s*(.-)%s*$")
	if raw == "" then
		E:Print("FrostDKHUD: enter a spell name or spell ID first.")
		return
	end

	unit = unit == "target" and "target" or "player"
	filter = filter == "HARMFUL" and "HARMFUL" or "HELPFUL"

	local spellID = tonumber(raw)
	local name, icon
	if spellID then
		name, _, icon = GetSpellInfo(spellID)
	else
		name, _, icon = GetSpellInfo(raw)
	end

	if not name or not icon then
		E:Print(format("FrostDKHUD: could not resolve '%s'. Use an exact spell name or spell ID.", raw))
		return
	end

	local db = self:GetDB()
	db.customSpells = db.customSpells or {}

	for _, entry in ipairs(db.customSpells) do
		if string.lower(entry.name or "") == string.lower(name)
			and entry.unit == unit and entry.filter == filter then
			E:Print(format("FrostDKHUD: %s is already tracked for %s.", name, unit))
			return
		end
	end

	db.customSpells[#db.customSpells + 1] = {
		name = name,
		icon = icon,
		spellID = spellID,
		unit = unit,
		filter = filter,
		enabled = true,
		iconSize = 0,
		wobbleThreshold = 3.5,
	}

	self.pendingCustom = self.pendingCustom or { name = "", unit = "player", filter = "HELPFUL" }
	self.pendingCustom.name = ""

	E:Print(format("FrostDKHUD: tracking %s on %s.", name, unit))
	self:RebuildCustomOptions()
	self:ApplyHUD()
	self:ScanCustomAuras()
end

function HUD:RemoveCustomSpell(index)
	local db = self:GetDB()
	local list = db.customSpells
	if not list or not list[index] then return end

	local removed = table.remove(list, index)
	E:Print(format("FrostDKHUD: stopped tracking %s.", removed and removed.name or "spell"))

	self:RebuildCustomOptions()
	self:ApplyHUD()
	self:ScanCustomAuras()
end

function HUD:BuildCustomSpellOptions()
	local pending = self.pendingCustom or { name = "", unit = "player", filter = "HELPFUL" }
	self.pendingCustom = pending

	local args = {
		addHeader = {
			order = 1,
			type = "header",
			name = "Add Custom Spell",
		},
		spellInput = {
			order = 2,
			type = "input",
			name = "Spell Name or Spell ID",
			desc = "Enter an exact localized spell name or its numeric spell ID.",
			width = "full",
			get = function() return pending.name or "" end,
			set = function(_, value) pending.name = value end,
		},
		unitSelect = {
			order = 3,
			type = "select",
			name = "Unit To Track",
			values = { player = "Player", target = "Target" },
			get = function() return pending.unit or "player" end,
			set = function(_, value) pending.unit = value end,
		},
		filterSelect = {
			order = 4,
			type = "select",
			name = "Aura Filter",
			values = { HELPFUL = "Buff (HELPFUL)", HARMFUL = "Debuff (HARMFUL)" },
			get = function() return pending.filter or "HELPFUL" end,
			set = function(_, value) pending.filter = value end,
		},
		addButton = {
			order = 5,
			type = "execute",
			name = "Add Spell",
			width = "full",
			func = function()
				HUD:AddCustomSpell(pending.name, pending.unit, pending.filter)
			end,
		},
		listHeader = {
			order = 6,
			type = "header",
			name = "Tracked Custom Spells",
		},
	}

	local list = self:GetDB().customSpells or {}
	if #list == 0 then
		args.empty = {
			order = 7,
			type = "description",
			name = "No custom spells added yet. Add any buff or debuff to track it on the HUD.",
		}
	end

	for i = 1, #list do
		local entry = list[i]
		local index = i
		local base = 100 + i * 10
		local unitLabel = entry.unit == "target" and "Target" or "Player"
		local filterLabel = entry.filter == "HARMFUL" and "Debuff" or "Buff"

		args["spell" .. i] = {
			order = base,
			type = "header",
			name = format("#%d  %s  (%s, %s)", i, entry.name or "Unknown", unitLabel, filterLabel),
		}

		args["enabled" .. i] = {
			order = base + 1,
			type = "toggle",
			name = "Enabled",
			get = function() return entry.enabled ~= false end,
			set = function(_, value)
				entry.enabled = value
				HUD:ApplyHUD()
				HUD:ScanCustomAuras()
			end,
		}

		args["inherit" .. i] = {
			order = base + 2,
			type = "toggle",
			name = "Inherit Global Icon Size",
			get = function() return not entry.iconSize or entry.iconSize <= 0 end,
			set = function(_, value)
				if value then
					entry.iconSize = 0
				else
					entry.iconSize = HUD:GetDB().hud.iconSize
				end
				HUD:ApplyHUD()
			end,
		}

		args["size" .. i] = {
			order = base + 3,
			type = "range",
			name = "Icon Size Override",
			min = 16,
			max = 64,
			step = 1,
			disabled = function() return not entry.iconSize or entry.iconSize <= 0 end,
			get = function()
				if entry.iconSize and entry.iconSize > 0 then return entry.iconSize end
				return HUD:GetDB().hud.iconSize
			end,
			set = function(_, value)
				entry.iconSize = value
				HUD:ApplyHUD()
			end,
		}

		args["wobble" .. i] = {
			order = base + 4,
			type = "range",
			name = "Wobble Threshold",
			desc = "Seconds remaining before this icon wobbles.",
			min = 1.0,
			max = 5.0,
			step = 0.5,
			get = function() return entry.wobbleThreshold or 3.5 end,
			set = function(_, value) entry.wobbleThreshold = value end,
		}

		args["delete" .. i] = {
			order = base + 5,
			type = "execute",
			name = "Remove Spell",
			width = "full",
			func = function() HUD:RemoveCustomSpell(index) end,
		}
	end

	return args
end

function HUD:RebuildCustomOptions()
	if not self.options or not self.options.args.customSpells then return end

	self.options.args.customSpells.args = self:BuildCustomSpellOptions()

	if E.RefreshGUI then
		E:RefreshGUI()
	elseif E.Libs and E.Libs.AceConfigRegistry then
		E.Libs.AceConfigRegistry:NotifyChange("ElvUI")
		if self.optionsRegistered then
			E.Libs.AceConfigRegistry:NotifyChange("FrostDKHUD")
		end
	end
end

function HUD:BuildOptions()
	if not E.Options then return end
	E.Options.args = E.Options.args or {}

	if self.options then
		E.Options.args.FrostDKHUD = self.options
		return
	end

	local function resetHUD() self:ApplyHUD() end

	local options = {
		type = "group",
		name = "FrostDKHUD",
		order = 60,
		args = {
			general = {
				order = 1,
				type = "group",
				name = "General",
				args = {
					enabled = {
						order = 1,
						type = "toggle",
						name = "Enable FrostDKHUD",
						get = function() return HUD:GetDB().general.enabled end,
						set = function(_, value)
							HUD:GetDB().general.enabled = value
							HUD:ApplyAll()
						end,
					},
					combatOnly = {
						order = 2,
						type = "toggle",
						name = "Show Alert In Combat Only",
						get = function() return HUD:GetDB().alert.combatOnly end,
						set = function(_, value)
							HUD:GetDB().alert.combatOnly = value
							HUD:EvaluateRotation(true)
						end,
					},
					rangeCheck = {
						order = 3,
						type = "toggle",
						name = "Dim Alert Out Of Melee Range",
						desc = "Dims the alert to 35% opacity when the target is outside 5-yard Frost Strike range.",
						get = function() return HUD:GetDB().general.rangeCheck end,
						set = function(_, value)
							HUD:GetDB().general.rangeCheck = value
							HUD:EvaluateRotation(true)
						end,
					},
				},
			},
			alert = {
				order = 2,
				type = "group",
				name = "Rotation Alert",
				args = {
					enabled = {
						order = 1,
						type = "toggle",
						name = "Enable Rotation Alert",
						get = function() return HUD:GetDB().alert.enabled end,
						set = function(_, value)
							HUD:GetDB().alert.enabled = value
							HUD:EvaluateRotation(true)
						end,
					},
					font = {
						order = 2,
						type = "select",
						name = "Font",
						values = GetFontValues,
						get = function() return HUD:GetDB().alert.font end,
						set = function(_, value)
							HUD:GetDB().alert.font = value
							HUD:ApplyAlert()
						end,
					},
					fontSize = {
						order = 3,
						type = "range",
						name = "Font Size",
						min = 16,
						max = 48,
						step = 1,
						get = function() return HUD:GetDB().alert.fontSize end,
						set = function(_, value)
							HUD:GetDB().alert.fontSize = value
							HUD:ApplyAlert()
						end,
					},
					outline = {
						order = 4,
						type = "select",
						name = "Font Outline",
						values = { NONE = "None", OUTLINE = "Outline", THICK = "Thick" },
						get = function() return HUD:GetDB().alert.outline end,
						set = function(_, value)
							HUD:GetDB().alert.outline = value
							HUD:ApplyAlert()
						end,
					},
					format = {
						order = 5,
						type = "input",
						name = "Text Format",
						desc = "Use %s where the recommended action should appear.",
						width = "full",
						get = function() return HUD:GetDB().alert.format end,
						set = function(_, value)
							if type(value) ~= "string" or value == "" then
								value = "[ %s ]"
							end
							HUD:GetDB().alert.format = value
							HUD:ApplyAlert()
						end,
					},
					colorsHeader = {
						order = 20,
						type = "header",
						name = "Spell Colors",
					},
				},
			},
			hud = {
				order = 3,
				type = "group",
				name = "HUD Icons",
				args = {
					enabled = {
						order = 1,
						type = "toggle",
						name = "Enable Icon Bar",
						get = function() return HUD:GetDB().hud.enabled end,
						set = function(_, value)
							HUD:GetDB().hud.enabled = value
							resetHUD()
						end,
					},
					backdrop = {
						order = 2,
						type = "toggle",
						name = "Show Panel Backdrop",
						desc = "Display an ElvUI dark background frame behind the entire HUD.",
						get = function() return HUD:GetDB().hud.backdrop ~= false end,
						set = function(_, value)
							HUD:GetDB().hud.backdrop = value
							HUD:ApplyHUD()
						end,
					},
					iconSize = {
						order = 2,
						type = "range",
						name = "Icon Size",
						min = 24,
						max = 64,
						step = 1,
						get = function() return HUD:GetDB().hud.iconSize end,
						set = function(_, value)
							HUD:GetDB().hud.iconSize = value
							resetHUD()
						end,
					},
					spacing = {
						order = 3,
						type = "range",
						name = "Spacing",
						min = 0,
						max = 16,
						step = 1,
						get = function() return HUD:GetDB().hud.spacing end,
						set = function(_, value)
							HUD:GetDB().hud.spacing = value
							resetHUD()
						end,
					},
					iconsPerRow = {
						order = 4,
						type = "range",
						name = "Icons Per Row",
						desc = "Number of icons per row before wrapping to a new row.",
						min = 1,
						max = 10,
						step = 1,
						get = function() return HUD:GetDB().hud.iconsPerRow end,
						set = function(_, value)
							HUD:GetDB().hud.iconsPerRow = value
							resetHUD()
						end,
					},
					orientation = {
						order = 5,
						type = "select",
						name = "Row Direction",
						desc = "Grow Up starts rows at the bottom; Grow Down starts rows at the top.",
						values = { HORIZONTAL = "Grow Up", VERTICAL = "Grow Down" },
						get = function() return HUD:GetDB().hud.orientation end,
						set = function(_, value)
							HUD:GetDB().hud.orientation = value
							resetHUD()
						end,
					},
					timerPosition = {
						order = 6,
						type = "select",
						name = "Timer Position",
						values = { ABOVE = "Above Icon", CENTER = "Center", BELOW = "Below Icon" },
						get = function() return HUD:GetDB().hud.timerPosition end,
						set = function(_, value)
							HUD:GetDB().hud.timerPosition = value
							resetHUD()
						end,
					},
					diseaseHeader = {
						order = 7,
						type = "header",
						name = "Disease Trackers",
					},
					diseaseSize = {
						order = 7.5,
						type = "range",
						name = "Disease Icon Size",
						desc = "Size of disease tracker icons (0 = match HUD icon size).",
						min = 0, max = 80, step = 1,
						get = function() return HUD:GetDB().hud.diseaseSize or 0 end,
						set = function(_, value)
							HUD:GetDB().hud.diseaseSize = value > 0 and value or nil
							HUD:ApplyHUD()
						end,
					},
					diseasePositionV = {
						order = 8,
						type = "select",
						name = "Disease Vertical Position",
						desc = "Place disease icons above or below the HUD icons.",
						values = {
							BOTTOM = "Bottom",
							TOP = "Top",
						},
						get = function() return HUD:GetDB().hud.diseasePositionV or "BOTTOM" end,
						set = function(_, value)
							HUD:GetDB().hud.diseasePositionV = value
							HUD:ApplyHUD()
						end,
					},
					diseasePositionH = {
						order = 9,
						type = "select",
						name = "Disease Alignment",
						desc = "Horizontal alignment of disease icons (Left, Center, or Right).",
						values = {
							LEFT = "Left",
							CENTER = "Center",
							RIGHT = "Right",
						},
						get = function() return HUD:GetDB().hud.diseasePositionH or "LEFT" end,
						set = function(_, value)
							HUD:GetDB().hud.diseasePositionH = value
							HUD:ApplyHUD()
						end,
					},
					iconsHeader = {
						order = 10,
						type = "header",
						name = "Visible Icons",
					},
					iconKillingMachine = {
						order = 11,
						type = "toggle",
						name = "Killing Machine",
						get = function() return HUD:GetDB().hud.icons.killingMachine end,
						set = function(_, value)
							HUD:GetDB().hud.icons.killingMachine = value
							resetHUD()
						end,
					},
					iconFreezingFog = {
						order = 12,
						type = "toggle",
						name = "Freezing Fog",
						get = function() return HUD:GetDB().hud.icons.freezingFog end,
						set = function(_, value)
							HUD:GetDB().hud.icons.freezingFog = value
							resetHUD()
						end,
					},
					iconUnbreakableArmor = {
						order = 13,
						type = "toggle",
						name = "Unbreakable Armor",
						get = function() return HUD:GetDB().hud.icons.unbreakableArmor end,
						set = function(_, value)
							HUD:GetDB().hud.icons.unbreakableArmor = value
							resetHUD()
						end,
					},
					iconHornOfWinter = {
						order = 14,
						type = "toggle",
						name = "Horn of Winter",
						get = function() return HUD:GetDB().hud.icons.hornOfWinter end,
						set = function(_, value)
							HUD:GetDB().hud.icons.hornOfWinter = value
							resetHUD()
						end,
					},
					orderHeader = {
						order = 20,
						type = "header",
						name = "Icon Order",
					},
					wobble = {
						order = 27,
						type = "toggle",
						name = "Wobble Animation",
						desc = "Shake proc icons shortly before they expire.",
						get = function() return HUD:GetDB().effects.wobble end,
						set = function(_, value)
							HUD:GetDB().effects.wobble = value
						end,
					},
					wobbleThreshold = {
						order = 28,
						type = "range",
						name = "Wobble Threshold",
						desc = "Seconds remaining before the wobble starts.",
						min = 1.0,
						max = 5.0,
						step = 0.5,
						get = function() return HUD:GetDB().effects.wobbleThreshold end,
						set = function(_, value)
							HUD:GetDB().effects.wobbleThreshold = value
						end,
					},
					colorsHeader = {
						order = 30,
						type = "header",
						name = "Duration Colors",
					},
					colorHigh = {
						order = 31,
						type = "color",
						name = "High",
						hasAlpha = false,
						get = function()
							local c = HUD:GetDB().hud.colors.high
							return c.r, c.g, c.b
						end,
						set = function(_, r, g, b)
							local c = HUD:GetDB().hud.colors.high
							c.r, c.g, c.b = r, g, b
						end,
					},
					colorMid = {
						order = 32,
						type = "color",
						name = "Mid",
						hasAlpha = false,
						get = function()
							local c = HUD:GetDB().hud.colors.mid
							return c.r, c.g, c.b
						end,
						set = function(_, r, g, b)
							local c = HUD:GetDB().hud.colors.mid
							c.r, c.g, c.b = r, g, b
						end,
					},
					colorLow = {
						order = 33,
						type = "color",
						name = "Low",
						hasAlpha = false,
						get = function()
							local c = HUD:GetDB().hud.colors.low
							return c.r, c.g, c.b
						end,
						set = function(_, r, g, b)
							local c = HUD:GetDB().hud.colors.low
							c.r, c.g, c.b = r, g, b
						end,
					},
				},
			},
			effects = {
				order = 4,
				type = "group",
				name = "Alerts & Sounds",
				args = {
					soundEnabled = {
						order = 1,
						type = "toggle",
						name = "Sound Alert",
						desc = "Play a sound when Killing Machine or Freezing Fog procs.",
						get = function() return HUD:GetDB().effects.soundEnabled end,
						set = function(_, value)
							HUD:GetDB().effects.soundEnabled = value
						end,
					},
					sound = {
						order = 2,
						type = "select",
						name = "Sound",
						values = SOUNDS,
						disabled = function() return not HUD:GetDB().effects.soundEnabled end,
						get = function() return HUD:GetDB().effects.sound end,
						set = function(_, value)
							HUD:GetDB().effects.sound = value
						end,
					},
					flash = {
						order = 3,
						type = "toggle",
						name = "Screen Pulse On Procs",
						desc = "Briefly flash the screen and pulse the alert text on Killing Machine and Freezing Fog procs.",
						get = function() return HUD:GetDB().effects.flash end,
						set = function(_, value)
							HUD:GetDB().effects.flash = value
						end,
					},
					lowHP = {
						order = 4,
						type = "range",
						name = "Low HP Alert Threshold",
						desc = "Health percentage below which Icebound Fortitude / Death Pact is recommended.",
						min = 10,
						max = 65,
						step = 5,
						get = function() return HUD:GetDB().general.lowHPThreshold end,
						set = function(_, value)
							HUD:GetDB().general.lowHPThreshold = value
							HUD:EvaluateRotation(true)
						end,
					},
				},
			},
			customSpells = {
				order = 5,
				type = "group",
				name = "Custom Spells",
				args = {},
			},
		},
	}

	for i = 1, #AURAS do
		options.args.hud.args["order" .. i] = {
			order = 20 + i,
			type = "select",
			name = "Slot " .. i,
			values = {
				killingMachine = "Killing Machine",
				freezingFog = "Freezing Fog",
				unbreakableArmor = "Unbreakable Armor",
				hornOfWinter = "Horn of Winter",
			},
			get = function()
				return HUD:GetDB().hud.order[i] or "killingMachine"
			end,
			set = function(_, value)
				local db = HUD:GetDB().hud
				local order = NormalizeOrder(db.order)
				local previous = order[i]

				if value == previous then return end

				for j = 1, #order do
					if order[j] == value then
						order[j] = previous
						break
					end
				end
				order[i] = value

				db.order = NormalizeOrder(order)
				resetHUD()
			end,
		}
	end

	local colorDefs = {
		{ key = "icebound", name = "Icebound Fortitude" },
		{ key = "deathPact", name = "Death Pact" },
		{ key = "pestilence", name = "Pestilence" },
		{ key = "frostStrike", name = "Frost Strike" },
		{ key = "howlingBlast", name = "Howling Blast" },
		{ key = "obliterate", name = "Obliterate" },
		{ key = "bloodStrike", name = "Blood Strike" },
		{ key = "hornOfWinter", name = "Horn of Winter" },
	}

	for i, def in ipairs(colorDefs) do
		options.args.alert.args["color" .. def.key] = {
			order = 20 + i,
			type = "color",
			name = def.name,
			hasAlpha = false,
			get = function()
				local c = HUD:GetDB().alert.colors[def.key]
				return c.r, c.g, c.b
			end,
			set = function(_, r, g, b)
				local c = HUD:GetDB().alert.colors[def.key]
				c.r, c.g, c.b = r, g, b
				HUD:EvaluateRotation(true)
			end,
		}
	end

	options.args.unholy = {
		order = 6,
		type = "group",
		name = "|cff33ff66Unholy PvP HUD|r",
		args = {
			header = {
				order = 1,
				type = "header",
				name = "Unholy Death Knight PvP HUD",
			},
			specMode = {
				order = 2,
				type = "select",
				name = "Spec Mode",
				desc = "Auto-detects Frost vs Unholy spec by learned spells/talents, or force a mode manually.",
				values = { AUTO = "Auto-Detect", FROST = "Force Frost HUD", UNHOLY = "Force Unholy PvP HUD" },
				get = function()
					local uh = E.UnholyDKHUD
					return (uh and uh.specOverride) or "AUTO"
				end,
				set = function(_, val)
					local uh = E.UnholyDKHUD
					if uh then
						uh.specOverride = (val == "AUTO") and nil or val
						uh:UpdateSpecMode(true)
					end
				end,
			},
			testFlash = {
				order = 3,
				type = "execute",
				name = "Test Cast Screen Blink",
				desc = "Preview the cyan fullscreen blink when an enemy target starts an interruptible cast.",
				func = function()
					local uh = E.UnholyDKHUD
					if uh and uh.TriggerFlash then
						uh:TriggerFlash(0.12, 0.85, 1.0)
					end
				end,
			},
			testGnaw = {
				order = 4,
				type = "execute",
				name = "Test Ghoul Gnaw Popup",
				desc = "Preview the center-screen animated Ghoul Gnaw stun popup.",
				func = function()
					local uh = E.UnholyDKHUD
					if uh and uh.ShowGnawPopup then
						uh:ShowGnawPopup("GNAW LANDED!", "Stunned: TestTarget", 0.20, 1.0, 0.35)
					end
				end,
			},
			hideElvPlayer = {
				order = 5,
				type = "toggle",
				name = "Hide ElvUI Player Frame",
				desc = "Automatically hide ElvUI's Player unitframe while the Unholy PvP HUD is active (restored when switching back to Frost).",
				get = function()
					return not E.UnholyDKHUD or E.UnholyDKHUD.hideElvPlayer ~= false
				end,
				set = function(_, val)
					local uh = E.UnholyDKHUD
					if uh then
						uh.hideElvPlayer = val and true or false
						if uh.SyncElvPlayerFrame then
							uh:SyncElvPlayerFrame()
						end
					end
				end,
			},
			debugToggle = {
				order = 6,
				type = "toggle",
				name = "Debug Chat Logs",
				desc = "Print target cast and Ghoul Gnaw events to chat for troubleshooting.",
				get = function()
					return E.UnholyDKHUD and E.UnholyDKHUD.debug == true
				end,
				set = function(_, val)
					if E.UnholyDKHUD then
						E.UnholyDKHUD.debug = val
					end
				end,
			},
		},
	}

	self.options = options
	E.Options.args.FrostDKHUD = options

	if E.Libs and E.Libs.AceConfig and not self.optionsRegistered then
		E.Libs.AceConfig:RegisterOptionsTable("FrostDKHUD", options)
		self.optionsRegistered = true
	end

	self:RebuildCustomOptions()
end

local function OpenOptions(msg)
	local arg = string.lower((tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", "")))
	if arg == "test" then
		local uh = E.UnholyDKHUD
		if uh then
			if uh.TriggerFlash then uh:TriggerFlash(0.12, 0.85, 1.0) end
			if uh.ShowGnawPopup then uh:ShowGnawPopup("GNAW LANDED!", "Stunned: TestTarget", 0.20, 1.0, 0.35) end
			E:Print("|cff69ccf0[DK HUD]|r Test fired: cyan screen blink + Gnaw popup (active=" .. tostring(uh.active) .. ", spec=" .. tostring(uh.currentSpec) .. ")")
		end
		return
	elseif arg == "gnaw" then
		local uh = E.UnholyDKHUD
		if uh and uh.ShowGnawPopup then
			uh:ShowGnawPopup("GNAW LANDED!", "Stunned: TestTarget", 0.20, 1.0, 0.35)
		end
		return
	elseif arg == "garg" or arg == "gargoyle" then
		local uh = E.UnholyDKHUD
		if uh and uh.ShowCenterPopup then
			local _, _, tex = GetSpellInfo(49206)
			uh:ShowCenterPopup(tex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE OUT!", "30s burst active", 0.25, 1.0, 0.35)
		end
		return
	elseif arg == "chains" then
		local uh = E.UnholyDKHUD
		if uh and uh.ShowCenterPopup then
			local _, _, tex = GetSpellInfo(45524)
			uh:ShowCenterPopup(tex or "Interface\\Icons\\Spell_Frost_ChainsOfIce", "CHAINS OF ICE!", "Slowed: TestTarget", 0.25, 0.85, 1.0)
		end
		return
	elseif arg == "plague" then
		local uh = E.UnholyDKHUD
		if uh and uh.ShowCenterPopup then
			local _, _, tex = GetSpellInfo(49921)
			uh:ShowCenterPopup(tex or "Interface\\Icons\\Spell_DeathKnight_EmpowerRuneBlade", "PLAGUED!", "Blood Plague -> TestTarget", 0.55, 1.0, 0.35)
		end
		return
	elseif arg == "pest" or arg == "pestilence" then
		local uh = E.UnholyDKHUD
		if uh and uh.ShowCenterPopup then
			local _, _, tex = GetSpellInfo(50842)
			uh:ShowCenterPopup(tex or "Interface\\Icons\\Spell_Shadow_PlagueCloud", "PESTILENCE!", "Diseases spread -> TestTarget", 0.78, 0.35, 1.0)
		end
		return
	elseif arg == "flash" then
		local uh = E.UnholyDKHUD
		if uh and uh.TriggerFlash then
			uh:TriggerFlash(0.12, 0.85, 1.0)
			E:Print("|cff69ccf0[DK HUD]|r Test screen blink fired (active=" .. tostring(uh.active) .. ", spec=" .. tostring(uh.currentSpec) .. ")")
		end
		return
	elseif arg == "debug" then
		local uh = E.UnholyDKHUD
		if uh then
			uh.debug = not uh.debug
			E:Print("|cff69ccf0[DK HUD]|r Unholy debug: " .. (uh.debug and "|cff33ff55ON|r" or "|cffff4444OFF|r") .. " (active=" .. tostring(uh.active) .. ", spec=" .. tostring(uh.currentSpec) .. ")")
		end
		return
	end

	if arg == "unholy" or arg == "frost" or arg == "auto" then
		local uh = E.UnholyDKHUD
		if uh then
			uh.specOverride = (arg == "auto") and nil or string.upper(arg)
			uh:UpdateSpecMode(true)
			E:Print("|cff69ccf0[DK HUD]|r Mode set to: |cffffff00" .. arg .. "|r")
		end
		return
	end

	if InCombatLockdown() then
		E:Print("FrostDKHUD: options cannot be opened in combat.")
		return
	end

	HUD:BuildOptions()

	if E.ToggleOptionsUI then
		E:ToggleOptionsUI("FrostDKHUD")
	elseif E.Libs and E.Libs.AceConfigDialog then
		E.Libs.AceConfigDialog:Open("FrostDKHUD")
	end
end

SLASH_FROSTDKHUD1 = "/frosthud"
SLASH_FROSTDKHUD2 = "/fdk"
SlashCmdList["FROSTDKHUD"] = OpenOptions

local EP = E.Libs and E.Libs.EP
if EP then
	EP:RegisterPlugin("FrostDKHUD", function()
		HUD:BuildOptions()
	end)
end

if E.initialized then
	HUD:Initialize()
else
	E:RegisterModule(HUD:GetName())
end
