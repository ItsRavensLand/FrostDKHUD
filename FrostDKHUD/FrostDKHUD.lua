--[[--------------------------------------------------------------------------
	FrostDKHUD - Frost Death Knight combat HUD, spell alert and options.
	For ElvUI 6.09 on World of Warcraft 3.3.5a (Interface 30300), Lua 5.1.
--------------------------------------------------------------------------]]

local E, L, V, P, G = unpack(ElvUI)
local HUD = E:NewModule("FrostDKHUD", "AceEvent-3.0", "AceTimer-3.0")

E.FrostDKHUD = HUD

local format = string.format
local abs, ceil, floor, max, sin = math.abs, math.ceil, math.floor, math.max, math.sin
local tinsert = table.insert
local GetTime = GetTime
local GetSpellInfo = GetSpellInfo
local GetSpellCooldown = GetSpellCooldown
local UnitAura = UnitAura
local UnitPower = UnitPower
local UnitAffectingCombat = UnitAffectingCombat
local GetRuneCooldown = GetRuneCooldown
local GetRuneType = GetRuneType
local InCombatLockdown = InCombatLockdown
local PlaySound = PlaySound

local RUNIC_POWER = SPELL_POWER_RUNIC_POWER or 6
local RUNE_BLOOD, RUNE_UNHOLY, RUNE_FROST, RUNE_DEATH = 1, 2, 3, 4

local TICK_INTERVAL = 0.1
local SHAKE_SPEED = 14
local SHAKE_AMPLITUDE = 2.5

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

local SPELLS = {
	frostStrike = { label = "FROST STRIKE", color = "frostStrike" },
	howlingBlast = { label = "HOWLING BLAST", color = "howlingBlast" },
	obliterate = { label = "OBLITERATE", color = "obliterate" },
	bloodStrike = { label = "BLOOD STRIKE", color = "bloodStrike" },
	hornOfWinter = { label = "HORN OF WINTER", color = "hornOfWinter" },
	unbreakableArmor = { label = "UNBREAKABLE ARMOR", color = "unbreakableArmor" },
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
	alert = {
		enabled = true,
		font = "PT Sans Narrow",
		fontSize = 26,
		outline = "OUTLINE",
		style = "ARROWS",
		combatOnly = true,
		colors = {
			frostStrike = { r = 0.30, g = 0.65, b = 1.00 },
			howlingBlast = { r = 0.55, g = 0.90, b = 1.00 },
			obliterate = { r = 0.90, g = 0.90, b = 0.90 },
			bloodStrike = { r = 1.00, g = 0.25, b = 0.25 },
			hornOfWinter = { r = 1.00, g = 0.82, b = 0.25 },
			unbreakableArmor = { r = 1.00, g = 0.55, b = 0.15 },
		},
	},
	hud = {
		enabled = true,
		iconSize = 40,
		spacing = 4,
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

local function FormatAlert(label, style)
	if style == "ARROWS" then
		return ">> " .. label .. " <<"
	elseif style == "BRACKETS" then
		return "[ " .. label .. " ]"
	end
	return label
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

local function AuraActive(aura, now)
	return aura.expiration and aura.expiration > (now or GetTime())
end

function HUD:GetDB()
	if E.db then
		if not E.db.FrostDKHUD then
			E.db.FrostDKHUD = E:CopyTable({}, P.FrostDKHUD)
		end
		return E.db.FrostDKHUD
	end
	return P.FrostDKHUD
end

function HUD:Initialize()
	if self.initialized then return end
	self.initialized = true

	self.db = self:GetDB()
	self.db.hud.order = NormalizeOrder(self.db.hud.order)

	if E.myclass ~= "DEATHKNIGHT" then
		return
	end

	self.font = FetchFont("PT Sans Narrow")
	self.auras = {}
	self.scannedOnce = false
	self.textElapsed = 0
	self.tickElapsed = 0
	self.alertKey = nil
	self.pulseTimer = 0
	self.flashAlpha = 0

	for _, def in ipairs(AURAS) do
		self.auras[def.key] = { expiration = nil, duration = nil, count = 0, active = false, wasActive = false }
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
	self:RegisterEvent("UNIT_AURA", "OnUnitAura")
	self:RegisterEvent("UNIT_RUNIC_POWER", "OnUnitPower")
	self:RegisterEvent("RUNE_POWER_UPDATE", "OnRuneUpdate")
	self:RegisterEvent("RUNE_TYPE_UPDATE", "OnRuneUpdate")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnCombatChanged")
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnCombatChanged")
	self:ScheduleRepeatingTimer("ScanAuras", 1)

	self:ApplyHUD()
	self:ApplyAlert()
	self:ScanAuras()
	self:EvaluateRotation(true)
end

function HUD:CreateHUD()
	local frame = CreateFrame("Frame", nil, E.UIParent)
	frame:SetSize(200, 60)
	frame:SetPoint("CENTER", E.UIParent, "CENTER", 0, -200)
	frame:SetFrameStrata("MEDIUM")
	frame:EnableMouse(false)
	self.frame = frame

	E:CreateMover(frame, "FrostDKHUDMover", "Frost DK HUD", nil, nil, nil, "ALL,GENERAL")

	for _, def in ipairs(AURAS) do
		self:CreateWidget(def)
	end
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

function HUD:CreateAlert()
	local frame = CreateFrame("Frame", nil, E.UIParent)
	frame:SetSize(640, 50)
	frame:SetPoint("TOP", E.UIParent, "TOP", 0, -140)
	frame:SetFrameStrata("HIGH")
	frame:EnableMouse(false)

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

function HUD:GetRecommendation()
	local auras = self.auras
	if not auras then return nil end

	local runicPower = UnitPower("player", RUNIC_POWER) or 0
	local blood, frost, unholy, death = self:GetRunes()

	-- Death runes can substitute for either a frost or an unholy rune.
	local canObliterate = (frost > 0 and unholy > 0)
		or (death >= 2)
		or (death >= 1 and (frost > 0 or unholy > 0))

	if AuraActive(auras.killingMachine) then
		return "frostStrike"
	elseif runicPower >= 100 then
		-- Never waste runic power at the cap.
		return "frostStrike"
	elseif AuraActive(auras.freezingFog) then
		return "howlingBlast"
	elseif canObliterate then
		return "obliterate"
	elseif blood > 0 and death < 2 then
		-- Blood Strike burns blood runes into death runes via Blood of the North.
		return "bloodStrike"
	elseif runicPower >= 40 then
		-- Low-priority runic power dump so the bar does not stall.
		return "frostStrike"
	elseif not AuraActive(auras.hornOfWinter) then
		return "hornOfWinter"
	elseif UnitAffectingCombat("player")
		and not AuraActive(auras.unbreakableArmor)
		and self:IsSpellReady(51271) then
		return "unbreakableArmor"
	end
end

function HUD:EvaluateRotation(force)
	if not self.alertFrame or not self.db then return end

	local db = self.db.alert
	local key = db.enabled and self:GetRecommendation() or nil
	local visible = key and (not db.combatOnly or UnitAffectingCombat("player"))

	if not visible then
		self.alertKey = nil
		if self.alertFrame:IsShown() then
			self.alertFrame:Hide()
		end
		return
	end

	local spell = SPELLS[key]
	local color = db.colors[spell.color] or db.colors.frostStrike
	local text = FormatAlert(spell.label, db.style)

	if force or key ~= self.alertKey then
		self.alertKey = key
		self.alertFrame.text:SetText(text)
		self.alertFrame.text:SetTextColor(color.r, color.g, color.b)
		self.alertFrame.text:SetScale(1)
	end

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
	db.order = NormalizeOrder(db.order)

	if not db.enabled then
		self.frame:Hide()
		return
	end

	local visible = {}
	for _, key in ipairs(db.order) do
		local def = AURA_BY_KEY[key]
		if def and db.icons[key] ~= false then
			visible[#visible + 1] = def
		end
	end

	if #visible == 0 then
		self.frame:Hide()
		return
	end

	local size = db.iconSize
	local spacing = db.spacing
	local position = db.timerPosition
	local horizontal = db.orientation == "HORIZONTAL"
	local timerReserve = position ~= "CENTER" and (max(10, floor(size * 0.3)) + 6) or 0

	local width, height, startY
	if horizontal then
		width = #visible * size + (#visible - 1) * spacing
		height = size + timerReserve
		startY = position == "BELOW" and timerReserve or 0
	else
		width = size
		height = #visible * size + (#visible - 1) * spacing + timerReserve
		startY = position == "ABOVE" and timerReserve or 0
	end

	self.frame:SetSize(width, height)
	self.frame:Show()

	local visibleSet = {}
	for i, def in ipairs(visible) do
		visibleSet[def.key] = true
		local widget = def.widget
		widget.holder:SetSize(size, size)
		widget.holder:Show()
		widget.holder:ClearAllPoints()

		if horizontal then
			widget.holder:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", (i - 1) * (size + spacing), startY)
		else
			widget.holder:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -(startY + (i - 1) * (size + spacing)))
		end

		widget.icon:SetSize(size, size)
		widget.icon:Show()

		local timerSize = max(9, floor(size * 0.3))
		local stackSize = max(8, floor(size * 0.24))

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
	end

	for _, def in ipairs(AURAS) do
		if not visibleSet[def.key] then
			def.widget.holder:Hide()
			def.widget.icon:Hide()
		end
	end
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
	if not self.initialized then return end

	self.db = self:GetDB()
	local now = GetTime()
	local db = self.db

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
		self.alertFrame.text:SetScale(scale)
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

function HUD:Refresh()
	self:ApplyHUD()
	self:ScanAuras()
	self:ApplyAlert()
end

function HUD:OnUnitAura(event, unit)
	if unit ~= "player" then return end
	self:ScanAuras()
	self:EvaluateRotation()
end

function HUD:OnUnitPower(event, unit)
	if unit ~= "player" then return end
	self:EvaluateRotation()
end

function HUD:OnRuneUpdate()
	self:EvaluateRotation()
end

function HUD:OnCombatChanged()
	self:EvaluateRotation(true)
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
			alert = {
				order = 1,
				type = "group",
				name = "Spell Alert",
				args = {
					enabled = {
						order = 1,
						type = "toggle",
						name = "Enable Spell Alert",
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
						min = 14,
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
					style = {
						order = 5,
						type = "select",
						name = "Text Style",
						values = { ARROWS = ">> SPELL <<", BRACKETS = "[ SPELL ]", PLAIN = "SPELL" },
						get = function() return HUD:GetDB().alert.style end,
						set = function(_, value)
							HUD:GetDB().alert.style = value
							HUD:ApplyAlert()
						end,
					},
					combatOnly = {
						order = 6,
						type = "toggle",
						name = "Show In Combat Only",
						get = function() return HUD:GetDB().alert.combatOnly end,
						set = function(_, value)
							HUD:GetDB().alert.combatOnly = value
							HUD:EvaluateRotation(true)
						end,
					},
					colorsHeader = {
						order = 20,
						type = "header",
						name = "Spell Colors",
					},
					colorFrostStrike = {
						order = 21,
						type = "color",
						name = "Frost Strike",
						hasAlpha = false,
						get = function()
							local c = HUD:GetDB().alert.colors.frostStrike
							return c.r, c.g, c.b
						end,
						set = function(_, r, g, b)
							local c = HUD:GetDB().alert.colors.frostStrike
							c.r, c.g, c.b = r, g, b
							if HUD.alertKey == "frostStrike" then HUD:ApplyAlert() end
						end,
					},
					colorHowlingBlast = {
						order = 22,
						type = "color",
						name = "Howling Blast",
						hasAlpha = false,
						get = function()
							local c = HUD:GetDB().alert.colors.howlingBlast
							return c.r, c.g, c.b
						end,
						set = function(_, r, g, b)
							local c = HUD:GetDB().alert.colors.howlingBlast
							c.r, c.g, c.b = r, g, b
							if HUD.alertKey == "howlingBlast" then HUD:ApplyAlert() end
						end,
					},
					colorObliterate = {
						order = 23,
						type = "color",
						name = "Obliterate",
						hasAlpha = false,
						get = function()
							local c = HUD:GetDB().alert.colors.obliterate
							return c.r, c.g, c.b
						end,
						set = function(_, r, g, b)
							local c = HUD:GetDB().alert.colors.obliterate
							c.r, c.g, c.b = r, g, b
							if HUD.alertKey == "obliterate" then HUD:ApplyAlert() end
						end,
					},
					colorBloodStrike = {
						order = 24,
						type = "color",
						name = "Blood Strike",
						hasAlpha = false,
						get = function()
							local c = HUD:GetDB().alert.colors.bloodStrike
							return c.r, c.g, c.b
						end,
						set = function(_, r, g, b)
							local c = HUD:GetDB().alert.colors.bloodStrike
							c.r, c.g, c.b = r, g, b
							if HUD.alertKey == "bloodStrike" then HUD:ApplyAlert() end
						end,
					},
					colorHorn = {
						order = 25,
						type = "color",
						name = "Horn of Winter",
						hasAlpha = false,
						get = function()
							local c = HUD:GetDB().alert.colors.hornOfWinter
							return c.r, c.g, c.b
						end,
						set = function(_, r, g, b)
							local c = HUD:GetDB().alert.colors.hornOfWinter
							c.r, c.g, c.b = r, g, b
							if HUD.alertKey == "hornOfWinter" then HUD:ApplyAlert() end
						end,
					},
					colorUnbreakable = {
						order = 26,
						type = "color",
						name = "Unbreakable Armor",
						hasAlpha = false,
						get = function()
							local c = HUD:GetDB().alert.colors.unbreakableArmor
							return c.r, c.g, c.b
						end,
						set = function(_, r, g, b)
							local c = HUD:GetDB().alert.colors.unbreakableArmor
							c.r, c.g, c.b = r, g, b
							if HUD.alertKey == "unbreakableArmor" then HUD:ApplyAlert() end
						end,
					},
				},
			},
			hud = {
				order = 2,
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
					iconSize = {
						order = 2,
						type = "range",
						name = "Icon Size",
						min = 20,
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
					orientation = {
						order = 4,
						type = "select",
						name = "Orientation",
						values = { HORIZONTAL = "Horizontal", VERTICAL = "Vertical" },
						get = function() return HUD:GetDB().hud.orientation end,
						set = function(_, value)
							HUD:GetDB().hud.orientation = value
							resetHUD()
						end,
					},
					timerPosition = {
						order = 5,
						type = "select",
						name = "Timer Position",
						values = { ABOVE = "Above Icon", CENTER = "Center", BELOW = "Below Icon" },
						get = function() return HUD:GetDB().hud.timerPosition end,
						set = function(_, value)
							HUD:GetDB().hud.timerPosition = value
							resetHUD()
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
				order = 3,
				type = "group",
				name = "Alarms & Effects",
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
						name = "Screen Flash / Pulse",
						desc = "Briefly flash the screen and pulse the alert text on Killing Machine and Freezing Fog procs.",
						get = function() return HUD:GetDB().effects.flash end,
						set = function(_, value)
							HUD:GetDB().effects.flash = value
						end,
					},
					wobble = {
						order = 4,
						type = "toggle",
						name = "Wobble Animation",
						desc = "Shake proc icons shortly before they expire.",
						get = function() return HUD:GetDB().effects.wobble end,
						set = function(_, value)
							HUD:GetDB().effects.wobble = value
						end,
					},
					wobbleThreshold = {
						order = 5,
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
				},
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

	self.options = options
	E.Options.args.FrostDKHUD = options

	if E.Libs and E.Libs.AceConfig and not self.optionsRegistered then
		E.Libs.AceConfig:RegisterOptionsTable("FrostDKHUD", options)
		self.optionsRegistered = true
	end
end

local function OpenOptions()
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
