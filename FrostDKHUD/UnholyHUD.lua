--[[--------------------------------------------------------------------------
	UnholyHUD - Unholy Death Knight PvP HUD (WotLK 3.3.5a / ElvUI 6.09 / Lua 5.1)
	Auto-activates when Unholy spec is detected (Summon Gargoyle / Bone Shield /
	Unholy talent tree), leaving FrostDKHUD untouched when in Frost spec.
--------------------------------------------------------------------------]]

local E, L, V, P, G = unpack(ElvUI)
local UHUD = E:NewModule("UnholyDKHUD", "AceEvent-3.0")
E.UnholyDKHUD = UHUD

local floor, ceil, max, min, sin = math.floor, math.ceil, math.max, math.min, math.sin
local format = string.format

local RUNIC_POWER = SPELL_POWER_RUNIC_POWER or 6
local GARGOYLE_SPELL_ID = 49206
local GARGOYLE_DURATION = 30
local BONE_SHIELD_ID = 49222
local FROST_FEVER_ID = 55095
local BLOOD_PLAGUE_ID = 55078
local MIND_FREEZE_ID = 47528
local STRANGULATE_ID = 47476
local GNAW_ID = 47481
local CHAINS_OF_ICE_ID = 45524
local PLAGUE_STRIKE_ID = 49921
local PESTILENCE_ID = 50842

local RUNE_COLORS = {
	[1] = { 0.88, 0.16, 0.22 }, -- Blood
	[2] = { 0.22, 0.86, 0.28 }, -- Unholy
	[3] = { 0.22, 0.74, 1.00 }, -- Frost
	[4] = { 0.78, 0.34, 0.96 }, -- Death
}

local DISARM_DEBUFFS = {
	["Dismantle"] = true,
	["Disarm"] = true,
	["Psychic Horror"] = true,
	["Chimera Shot - Scorpid"] = true,
	["Snatch"] = true,
}

local STUN_DEBUFFS = {
	["Kidney Shot"] = true,
	["Cheap Shot"] = true,
	["Hammer of Justice"] = true,
	["Intercept"] = true,
	["Charge Stun"] = true,
	["Shockwave"] = true,
	["Concussion Blow"] = true,
	["Deep Freeze"] = true,
	["Bash"] = true,
	["Pounce"] = true,
	["Maim"] = true,
	["Gnaw"] = true,
	["Shadowfury"] = true,
	["War Stomp"] = true,
}

local COOLDOWNS = {
	{ key = "gargoyle",    spellID = 49206, name = "Summon Gargoyle",    isGargoyle = true },
	{ key = "ams",         spellID = 48707, name = "Anti-Magic Shell",   buffName = "Anti-Magic Shell" },
	{ key = "amz",         spellID = 51052, name = "Anti-Magic Zone",    optional = true },
	{ key = "ibf",         spellID = 48792, name = "Icebound Fortitude", buffName = "Icebound Fortitude" },
	{ key = "lichborne",   spellID = 49039, name = "Lichborne",          buffName = "Lichborne", optional = true },
	{ key = "deathPact",   spellID = 48743, name = "Death Pact",         isPact = true },
	{ key = "gnaw",        spellID = 47481, name = "Gnaw",               isPet = true },
	{ key = "strangulate", spellID = 47476, name = "Strangulate" },
	{ key = "mindFreeze",  spellID = 47528, name = "Mind Freeze" },
}

local HUD_WIDTH = 340
local BAR_H_HP = 24
local BAR_H_PET = 7
local BAR_H_RUNE = 12
local BAR_H_RP = 18
local TOP_ICON_SIZE = 44
local CD_ICON_SIZE = 34
local CD_GAP = 4
local DISEASE_WARN_SEC = 3.5

local function FormatHP(n)
	n = tonumber(n) or 0
	if n >= 10000 then
		return format("%.1fk", n / 1000)
	elseif n >= 1000 then
		return format("%.2fk", n / 1000)
	end
	return tostring(floor(n))
end

-- Helpers -----------------------------------------------------------

local function FormatTime(sec)
	if not sec or sec <= 0 then return "" end
	if sec >= 60 then
		return format("%dm", ceil(sec / 60))
	elseif sec < 3 then
		return format("%.1f", sec)
	else
		return format("%d", ceil(sec))
	end
end

local function ApplyBox(f, template)
	if f.SetTemplate then
		f:SetTemplate(template or "Default")
	else
		f:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Buttons\\WHITE8X8",
			edgeSize = 1,
		})
		f:SetBackdropColor(0.06, 0.06, 0.09, 0.88)
		f:SetBackdropBorderColor(0, 0, 0, 1)
	end
end

local function FindPlayerBuff(spellName)
	if not spellName then return nil end
	for i = 1, 40 do
		local name, _, icon, count, _, duration, expirationTime = UnitBuff("player", i)
		if not name then break end
		if name == spellName then
			return count or 0, duration or 0, expirationTime or 0, icon
		end
	end
	return nil
end

local function GetPresenceTag()
	if FindPlayerBuff("Unholy Presence") then
		return "|cff33ff66[UH]|r"
	elseif FindPlayerBuff("Frost Presence") then
		return "|cff33ccff[FR]|r"
	elseif FindPlayerBuff("Blood Presence") then
		return "|cffff4455[BL]|r"
	end
	return ""
end

local function FindTargetOwnDebuff(spellName)
	if not spellName or not UnitExists("target") then return nil end
	for i = 1, 40 do
		local name, _, icon, count, _, duration, expirationTime, unitCaster = UnitDebuff("target", i)
		if not name then break end
		if name == spellName and (unitCaster == "player" or unitCaster == "pet") then
			return count or 0, duration or 0, expirationTime or 0, icon
		end
	end
	return nil
end

local function GetCooldownInfo(entry)
	if entry.isPet then
		if not UnitExists("pet") then
			return nil, nil, false -- no pet
		end
		local spellName = entry.spellName or entry.name
		if GetPetActionInfo and GetPetActionCooldown then
			for i = 1, NUM_PET_ACTION_SLOTS or 10 do
				local name = GetPetActionInfo(i)
				if name == spellName then
					local start, duration, enable = GetPetActionCooldown(i)
					return start or 0, duration or 0, true
				end
			end
		end
		local start, duration = GetSpellCooldown(spellName)
		return start or 0, duration or 0, true
	end

	local spellName = entry.spellName or entry.name
	local start, duration = GetSpellCooldown(spellName)
	return start or 0, duration or 0, true
end

local function IsInterruptReady()
	local now = GetTime()
	local mfName = GetSpellInfo(MIND_FREEZE_ID)
	if mfName then
		local s, d = GetSpellCooldown(mfName)
		if not s or s == 0 or (d and d <= 1.5) or (s + d <= now) then
			return true, "Mind Freeze"
		end
	end
	local stName = GetSpellInfo(STRANGULATE_ID)
	if stName then
		local s, d = GetSpellCooldown(stName)
		if not s or s == 0 or (d and d <= 1.5) or (s + d <= now) then
			return true, "Strangulate"
		end
	end
	return false, nil
end

-- Spec Detection (WotLK 3.3.5a) -------------------------------------

function UHUD:DetectSpec()
	local _, classFile = UnitClass("player")
	if classFile ~= "DEATHKNIGHT" then return "OTHER" end

	-- Manual override via /fdk spec <frost|unholy|auto>
	if self.specOverride == "FROST" or self.specOverride == "UNHOLY" then
		return self.specOverride
	end

	-- 1. Check signature learned spells (Summon Gargoyle / Bone Shield vs Howling Blast / Unbreakable Armor)
	if IsSpellKnown then
		if IsSpellKnown(49206) or IsSpellKnown(49222) then
			return "UNHOLY"
		end
		if IsSpellKnown(49184) or IsSpellKnown(51271) then
			return "FROST"
		end
	end

	-- 2. Fallback: compare talent points in Frost (tab 2) vs Unholy (tab 3)
	if GetTalentTabInfo then
		local _, _, frostPts = GetTalentTabInfo(2)
		local _, _, unholyPts = GetTalentTabInfo(3)
		frostPts = frostPts or 0
		unholyPts = unholyPts or 0
		if unholyPts > frostPts and unholyPts >= 20 then
			return "UNHOLY"
		end
	end

	return "FROST"
end

-- UI Construction ---------------------------------------------------

local function CreateIconButton(parent, size, font)
	local btn = CreateFrame("Frame", nil, parent)
	btn:SetSize(size, size)
	btn:EnableMouse(true)
	ApplyBox(btn, "Default")

	local tex = btn:CreateTexture(nil, "ARTWORK")
	tex:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
	tex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
	tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	btn.tex = tex

	local timer = btn:CreateFontString(nil, "OVERLAY")
	timer:SetFont(font, max(10, floor(size * 0.36)), "OUTLINE")
	timer:SetPoint("CENTER", btn, "CENTER", 0, 0)
	timer:SetJustifyH("CENTER")
	btn.timer = timer

	local stack = btn:CreateFontString(nil, "OVERLAY")
	stack:SetFont(font, max(9, floor(size * 0.30)), "OUTLINE")
	stack:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
	stack:SetJustifyH("RIGHT")
	btn.stack = stack

	local sub = btn:CreateFontString(nil, "OVERLAY")
	sub:SetFont(font, 8, "OUTLINE")
	sub:SetPoint("TOP", btn, "TOP", 0, -1)
	sub:SetJustifyH("CENTER")
	btn.sub = sub

	return btn
end

function UHUD:CreateHUD()
	if self.frame then return end

	local font = (E.media and E.media.normFont) or "Fonts\\FRIZQT__.TTF"
	self.font = font

	local f = CreateFrame("Frame", "UnholyDKHUDFrame", E.UIParent)
	f:SetSize(HUD_WIDTH, 108)
	f:SetPoint("CENTER", E.UIParent, "CENTER", 0, -195)
	f:SetFrameStrata("MEDIUM")
	f:EnableMouse(false)
	ApplyBox(f, "Transparent")
	self.frame = f

	-- Optional Target Castbar / CC Alert strip right above the HUD
	local alertBar = CreateFrame("StatusBar", nil, f)
	alertBar:SetSize(HUD_WIDTH, 16)
	alertBar:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 4)
	alertBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	alertBar:SetMinMaxValues(0, 1)
	alertBar:SetValue(0)
	ApplyBox(alertBar, "Default")

	local alertIcon = alertBar:CreateTexture(nil, "OVERLAY")
	alertIcon:SetSize(14, 14)
	alertIcon:SetPoint("LEFT", alertBar, "LEFT", 1, 0)
	alertIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	alertBar.icon = alertIcon

	local alertText = alertBar:CreateFontString(nil, "OVERLAY")
	alertText:SetFont(font, 10, "OUTLINE")
	alertText:SetPoint("LEFT", alertIcon, "RIGHT", 4, 0)
	alertText:SetJustifyH("LEFT")
	alertBar.text = alertText

	local alertTime = alertBar:CreateFontString(nil, "OVERLAY")
	alertTime:SetFont(font, 10, "OUTLINE")
	alertTime:SetPoint("RIGHT", alertBar, "RIGHT", -4, 0)
	alertTime:SetJustifyH("RIGHT")
	alertBar.timeText = alertTime
	alertBar:Hide()
	self.alertBar = alertBar

	-- Player Castbar directly below the HUD (auto-hides when not casting/channeling)
	local castBar = CreateFrame("StatusBar", nil, f)
	castBar:SetSize(HUD_WIDTH - 20, 18)
	castBar:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 20, -4)
	castBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	castBar:SetStatusBarColor(0.25, 0.85, 0.45, 0.95)
	castBar:SetMinMaxValues(0, 1)
	castBar:SetValue(0)
	ApplyBox(castBar, "Default")

	local castIconBox = CreateFrame("Frame", nil, castBar)
	castIconBox:SetSize(18, 18)
	castIconBox:SetPoint("RIGHT", castBar, "LEFT", -2, 0)
	ApplyBox(castIconBox, "Default")

	local castIcon = castIconBox:CreateTexture(nil, "ARTWORK")
	castIcon:SetPoint("TOPLEFT", castIconBox, "TOPLEFT", 1, -1)
	castIcon:SetPoint("BOTTOMRIGHT", castIconBox, "BOTTOMRIGHT", -1, 1)
	castIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	castBar.icon = castIcon

	local castSpark = castBar:CreateTexture(nil, "OVERLAY")
	castSpark:SetSize(2, 18)
	castSpark:SetTexture("Interface\\Buttons\\WHITE8X8")
	castSpark:SetVertexColor(1, 1, 1, 0.9)
	castBar.spark = castSpark

	local castText = castBar:CreateFontString(nil, "OVERLAY")
	castText:SetFont(font, 10, "OUTLINE")
	castText:SetPoint("LEFT", castBar, "LEFT", 5, 0)
	castText:SetJustifyH("LEFT")
	castText:SetTextColor(1, 1, 1)
	castBar.text = castText

	local castTime = castBar:CreateFontString(nil, "OVERLAY")
	castTime:SetFont(font, 10, "OUTLINE")
	castTime:SetPoint("RIGHT", castBar, "RIGHT", -5, 0)
	castTime:SetJustifyH("RIGHT")
	castTime:SetTextColor(1, 1, 1)
	castBar.timeText = castTime

	castBar:Hide()
	self.castBar = castBar

	-- Top Row: Frost Fever, Blood Plague, Bone Shield (centered cleanly)
	local topRowW = TOP_ICON_SIZE * 3 + 16
	local topStartX = floor((HUD_WIDTH - topRowW) / 2)

	local ffName, _, ffIcon = GetSpellInfo(FROST_FEVER_ID)
	local bpName, _, bpIcon = GetSpellInfo(BLOOD_PLAGUE_ID)
	local bsName, _, bsIcon = GetSpellInfo(BONE_SHIELD_ID)

	self.ffIcon = CreateIconButton(f, TOP_ICON_SIZE, font)
	self.ffIcon:SetPoint("TOPLEFT", f, "TOPLEFT", topStartX, -6)
	self.ffIcon.baseX = topStartX
	self.ffIcon.tex:SetTexture(ffIcon or "Interface\\Icons\\Spell_DeathKnight_FrostFever")
	self.ffIcon.spellName = ffName or "Frost Fever"

	self.bpIcon = CreateIconButton(f, TOP_ICON_SIZE, font)
	self.bpIcon:SetPoint("TOPLEFT", f, "TOPLEFT", topStartX + TOP_ICON_SIZE + 8, -6)
	self.bpIcon.baseX = topStartX + TOP_ICON_SIZE + 8
	self.bpIcon.tex:SetTexture(bpIcon or "Interface\\Icons\\Spell_DeathKnight_BloodPlague")
	self.bpIcon.spellName = bpName or "Blood Plague"

	self.bsIcon = CreateIconButton(f, TOP_ICON_SIZE, font)
	self.bsIcon:SetPoint("TOPLEFT", f, "TOPLEFT", topStartX + (TOP_ICON_SIZE + 8) * 2, -6)
	self.bsIcon.baseX = topStartX + (TOP_ICON_SIZE + 8) * 2
	self.bsIcon.tex:SetTexture(bsIcon or "Interface\\Icons\\INV_Chest_Leather_13")
	self.bsIcon.spellName = bsName or "Bone Shield"

	local function AttachSimpleTooltip(btn, title, desc)
		btn:SetScript("OnEnter", function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
			GameTooltip:SetText(title, 1, 1, 1)
			GameTooltip:AddLine(desc, 0.8, 0.8, 0.8)
			GameTooltip:Show()
		end)
		btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	AttachSimpleTooltip(self.ffIcon, self.ffIcon.spellName, "Target Frost Fever timer (<3s or missing highlights red)")
	AttachSimpleTooltip(self.bpIcon, self.bpIcon.spellName, "Target Blood Plague timer (<3s or missing highlights red)")
	AttachSimpleTooltip(self.bsIcon, self.bsIcon.spellName, "Bone Shield charges & duration (alerts when missing)")

	-- Middle Row 0: Full Clickable Player Health Bar (Left-click: target self, Right-click: player menu)
	local runeGap = 3
	local runeTotalW = HUD_WIDTH - 12
	local runeW = floor((runeTotalW - runeGap * 5) / 6)
	local barFullW = runeW * 6 + runeGap * 5
	local runeStartX = floor((HUD_WIDTH - barFullW) / 2)
	local hpY = -(6 + TOP_ICON_SIZE + 5)

	local hpBtn = CreateFrame("Button", "UnholyDKHUDPlayerButton", f, "SecureUnitButtonTemplate")
	hpBtn:SetSize(barFullW, BAR_H_HP)
	hpBtn:SetPoint("TOPLEFT", f, "TOPLEFT", runeStartX, hpY)
	hpBtn:SetAttribute("unit", "player")
	hpBtn:SetAttribute("type1", "target")
	hpBtn:SetAttribute("type2", "menu")
	hpBtn:RegisterForClicks("AnyUp")
	hpBtn.menu = function()
		ToggleDropDownMenu(1, nil, PlayerFrameDropDown, hpBtn, 0, 0)
	end
	ApplyBox(hpBtn, "Default")

	local hpBar = CreateFrame("StatusBar", nil, hpBtn)
	hpBar:SetPoint("TOPLEFT", hpBtn, "TOPLEFT", 1, -1)
	hpBar:SetPoint("BOTTOMRIGHT", hpBtn, "BOTTOMRIGHT", -1, 1)
	hpBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	hpBar:SetStatusBarColor(0.77, 0.12, 0.23)
	hpBar:SetMinMaxValues(0, 1)
	hpBar:SetValue(1)

	local hpName = hpBar:CreateFontString(nil, "OVERLAY")
	hpName:SetFont(font, 11, "OUTLINE")
	hpName:SetPoint("LEFT", hpBar, "LEFT", 5, 0)
	hpName:SetJustifyH("LEFT")
	hpName:SetTextColor(0.95, 0.95, 0.98)
	hpBar.nameText = hpName

	local hpVal = hpBar:CreateFontString(nil, "OVERLAY")
	hpVal:SetFont(font, 11, "OUTLINE")
	hpVal:SetPoint("RIGHT", hpBar, "RIGHT", -5, 0)
	hpVal:SetJustifyH("RIGHT")
	hpVal:SetTextColor(1, 1, 1)
	hpBar.valText = hpVal

	self.hpBtn = hpBtn
	self.hpBar = hpBar

	-- Mini Ghoul Pet Health Bar right under Player HP
	local petY = hpY - BAR_H_HP - 2
	local petBar = CreateFrame("StatusBar", nil, f)
	petBar:SetSize(barFullW, BAR_H_PET)
	petBar:SetPoint("TOPLEFT", f, "TOPLEFT", runeStartX, petY)
	petBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	petBar:SetStatusBarColor(0.22, 0.82, 0.32)
	petBar:SetMinMaxValues(0, 1)
	petBar:SetValue(0)
	ApplyBox(petBar, "Default")
	self.petBar = petBar

	-- Middle Row 1: 6 Individual Rune Bars
	self.runeBars = {}
	local runeY = petY - BAR_H_PET - 3

	for i = 1, 6 do
		local bar = CreateFrame("StatusBar", nil, f)
		bar:SetSize(runeW, BAR_H_RUNE)
		bar:SetPoint("TOPLEFT", f, "TOPLEFT", runeStartX + (i - 1) * (runeW + runeGap), runeY)
		bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(1)
		ApplyBox(bar, "Default")

		local cdTxt = bar:CreateFontString(nil, "OVERLAY")
		cdTxt:SetFont(font, 8, "OUTLINE")
		cdTxt:SetPoint("CENTER", bar, "CENTER", 0, 0)
		bar.cdText = cdTxt
		self.runeBars[i] = bar
	end

	-- Middle Row 2: Runic Power Bar with 40 RP (DC/Pact) & 60 RP (Gargoyle) markers
	local rpBar = CreateFrame("StatusBar", nil, f)
	rpBar:SetSize(barFullW, BAR_H_RP)
	rpBar:SetPoint("TOPLEFT", f, "TOPLEFT", runeStartX, runeY - BAR_H_RUNE - 3)
	rpBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	rpBar:SetStatusBarColor(0.08, 0.65, 0.95)
	rpBar:SetMinMaxValues(0, 100)
	rpBar:SetValue(0)
	ApplyBox(rpBar, "Default")

	local rpText = rpBar:CreateFontString(nil, "OVERLAY")
	rpText:SetFont(font, 11, "OUTLINE")
	rpText:SetPoint("CENTER", rpBar, "CENTER", 0, 0)
	rpText:SetTextColor(1, 1, 1)
	rpBar.text = rpText

	-- 40 RP Marker (Death Coil / Death Pact)
	local mark40 = rpBar:CreateTexture(nil, "OVERLAY")
	mark40:SetSize(2, BAR_H_RP - 2)
	mark40:SetTexture("Interface\\Buttons\\WHITE8X8")
	mark40:SetVertexColor(1.0, 0.85, 0.15, 0.95)
	rpBar.mark40 = mark40

	-- 60 RP Marker (Summon Gargoyle)
	local mark60 = rpBar:CreateTexture(nil, "OVERLAY")
	mark60:SetSize(2, BAR_H_RP - 2)
	mark60:SetTexture("Interface\\Buttons\\WHITE8X8")
	mark60:SetVertexColor(0.25, 1.0, 0.35, 1.0)
	rpBar.mark60 = mark60

	self.rpBar = rpBar

	-- Bottom Row: Core Unholy PvP Cooldown Icons
	self.cdWidgets = {}
	for _, def in ipairs(COOLDOWNS) do
		local sName, _, sIcon = GetSpellInfo(def.spellID)
		def.spellName = sName or def.name
		def.iconPath = sIcon or "Interface\\Icons\\INV_Misc_QuestionMark"

		local w = CreateIconButton(f, CD_ICON_SIZE, font)
		w.tex:SetTexture(def.iconPath)
		w.def = def
		w:SetScript("OnEnter", function(owner)
			GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink("spell:" .. def.spellID)
			GameTooltip:Show()
		end)
		w:SetScript("OnLeave", function() GameTooltip:Hide() end)
		self.cdWidgets[#self.cdWidgets + 1] = w
	end

	self:LayoutCooldowns()

	E:CreateMover(f, "UnholyDKHUDMover", "Unholy DK PvP HUD", nil, nil, nil, "ALL,GENERAL")

	-- Fullscreen additive screen-blink overlay (same style as FrostDKHUD)
	local flash = CreateFrame("Frame", nil, E.UIParent)
	flash:SetAllPoints(E.UIParent)
	flash:SetFrameStrata("FULLSCREEN")
	flash:EnableMouse(false)
	flash:SetAlpha(0)
	flash:Hide()

	local fTex = flash:CreateTexture(nil, "OVERLAY")
	fTex:SetAllPoints(flash)
	fTex:SetTexture((E.media and E.media.blankTex) or "Interface\\Buttons\\WHITE8X8")
	fTex:SetBlendMode("ADD")
	flash.texture = fTex

	self.flashFrame = flash
	self.flashAlpha = 0

	-- Center-screen animated popup for Ghoul Gnaw feedback (Landed / Missed / On CD / Ready)
	local gnawPop = CreateFrame("Frame", nil, E.UIParent)
	gnawPop:SetSize(280, 48)
	gnawPop:SetPoint("CENTER", E.UIParent, "CENTER", 0, 120)
	gnawPop:SetFrameStrata("FULLSCREEN")
	gnawPop:EnableMouse(false)
	gnawPop:Hide()

	local _, _, gnawTex = GetSpellInfo(GNAW_ID)
	local gIconBox = CreateFrame("Frame", nil, gnawPop)
	gIconBox:SetSize(42, 42)
	gIconBox:SetPoint("LEFT", gnawPop, "LEFT", 0, 0)
	ApplyBox(gIconBox, "Default")

	local gIcon = gIconBox:CreateTexture(nil, "ARTWORK")
	gIcon:SetPoint("TOPLEFT", gIconBox, "TOPLEFT", 1, -1)
	gIcon:SetPoint("BOTTOMRIGHT", gIconBox, "BOTTOMRIGHT", -1, 1)
	gIcon:SetTexture(gnawTex or "Interface\\Icons\\Spell_DeathKnight_Gnaw_Ghoul")
	gIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	gnawPop.iconBox = gIconBox
	gnawPop.icon = gIcon

	local gText = gnawPop:CreateFontString(nil, "OVERLAY")
	gText:SetFont(font, 18, "OUTLINE")
	gText:SetPoint("LEFT", gIconBox, "RIGHT", 10, 4)
	gText:SetJustifyH("LEFT")
	gnawPop.text = gText

	local gSub = gnawPop:CreateFontString(nil, "OVERLAY")
	gSub:SetFont(font, 11, "OUTLINE")
	gSub:SetPoint("TOPLEFT", gText, "BOTTOMLEFT", 0, -2)
	gSub:SetJustifyH("LEFT")
	gSub:SetTextColor(0.85, 0.88, 0.92)
	gnawPop.sub = gSub

	self.gnawPop = gnawPop
	self.gnawAnim = nil
	self.gnawWasOnCD = false
	self.gargWasOnCD = false

	if not self.petCastHooked and CastPetAction then
		self.petCastHooked = true
		hooksecurefunc("CastPetAction", function(slot)
			if not UHUD.active then return end
			local name = GetPetActionInfo and GetPetActionInfo(slot)
			local gnawName = GetSpellInfo(GNAW_ID) or "Gnaw"
			if name == gnawName then
				local start, duration = GetPetActionCooldown(slot)
				local now = GetTime()
				if start and start > 0 and duration and duration > 1.5 then
					local rem = (start + duration) - now
					if rem > 0.2 then
						UHUD:ShowGnawPopup("GNAW ON CD (" .. FormatTime(rem) .. "s)", "Wait for cooldown", 1.0, 0.55, 0.15)
					end
				end
			end
		end)
	end

	if not self.useActionHooked and UseAction and GetActionInfo then
		self.useActionHooked = true
		hooksecurefunc("UseAction", function(slot)
			if not UHUD.active then return end
			local actionType, id, subType = GetActionInfo(slot)
			local name
			if actionType == "spell" and id then
				if GetSpellName and subType and subType ~= "" then
					local ok, sName = pcall(GetSpellName, id, subType)
					if ok and sName then
						name = sName
					end
				end
				if not name then
					name = GetSpellInfo(id)
				end
			elseif actionType == "macro" and id and GetMacroSpell then
				name = GetMacroSpell(id)
			end
			if not name then return end

			local now = GetTime()
			local gargName, _, gTex = GetSpellInfo(GARGOYLE_SPELL_ID)
			if name == gargName or name == "Summon Gargoyle" then
				local start, duration = GetSpellCooldown(gargName or "Summon Gargoyle")
				if start and start > 0 and duration and duration > 1.5 then
					local rem = (start + duration) - now
					if rem > 0.5 and (not UHUD.lastGargCdPopup or (now - UHUD.lastGargCdPopup) > 1.0) then
						UHUD.lastGargCdPopup = now
						UHUD:ShowCenterPopup(gTex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE ON CD (" .. FormatTime(rem) .. "s)", "Wait for cooldown", 1.0, 0.55, 0.15)
					end
				elseif UnitPower("player", RUNIC_POWER) < 60 then
					if not UHUD.lastGargCdPopup or (now - UHUD.lastGargCdPopup) > 1.0 then
						UHUD.lastGargCdPopup = now
						UHUD:ShowCenterPopup(gTex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE: NEED 60 RP!", "Current RP: " .. tostring(UnitPower("player", RUNIC_POWER)), 1.0, 0.55, 0.15)
					end
				end
				return
			end

			local chainsName, _, cTex = GetSpellInfo(CHAINS_OF_ICE_ID)
			if name == chainsName or name == "Chains of Ice" then
				local hasEnemy = UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target")
				if not hasEnemy then
					if not UHUD.lastChainsWarn or (now - UHUD.lastChainsWarn) > 1.0 then
						UHUD.lastChainsWarn = now
						UHUD:ShowCenterPopup(cTex or "Interface\\Icons\\Spell_Frost_ChainsOfIce", "CHAINS: NO TARGET!", "Select an enemy target", 1.0, 0.55, 0.15)
					end
					return
				end
				local inRange = IsSpellInRange and IsSpellInRange(chainsName or "Chains of Ice", "target")
				if inRange == 0 then
					if not UHUD.lastChainsWarn or (now - UHUD.lastChainsWarn) > 1.0 then
						UHUD.lastChainsWarn = now
						UHUD:ShowCenterPopup(cTex or "Interface\\Icons\\Spell_Frost_ChainsOfIce", "CHAINS: OUT OF RANGE!", UnitName("target") or "Target", 1.0, 0.25, 0.25)
					end
					return
				end
				local usable = IsUsableSpell and IsUsableSpell(chainsName or "Chains of Ice")
				local start, duration = GetSpellCooldown(chainsName or "Chains of Ice")
				local onCD = start and start > 0 and duration and duration > 0 and ((start + duration) - now) > 0.15
				if not usable then
					if not UHUD.lastChainsWarn or (now - UHUD.lastChainsWarn) > 1.0 then
						UHUD.lastChainsWarn = now
						UHUD:ShowCenterPopup(cTex or "Interface\\Icons\\Spell_Frost_ChainsOfIce", "CHAINS: NO RUNE!", "Need Frost/Death rune", 1.0, 0.55, 0.15)
					end
				elseif not onCD then
					if not UHUD.lastChainsPopup or (now - UHUD.lastChainsPopup) > 0.6 then
						UHUD.lastChainsPopup = now
						UHUD:ShowCenterPopup(cTex or "Interface\\Icons\\Spell_Frost_ChainsOfIce", "CHAINS OF ICE!", "Slowed: " .. (UnitName("target") or "Target"), 0.25, 0.85, 1.0)
					end
				end
				return
			end

			local plagueName, _, pTex = GetSpellInfo(PLAGUE_STRIKE_ID)
			if name == plagueName or name == "Plague Strike" then
				local hasEnemy = UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target")
				if not hasEnemy then
					if not UHUD.lastPlagueWarn or (now - UHUD.lastPlagueWarn) > 1.0 then
						UHUD.lastPlagueWarn = now
						UHUD:ShowCenterPopup(pTex or "Interface\\Icons\\Spell_DeathKnight_EmpowerRuneBlade", "PLAGUE: NO TARGET!", "Select an enemy target", 1.0, 0.55, 0.15)
					end
					return
				end
				local inRange = IsSpellInRange and IsSpellInRange(plagueName or "Plague Strike", "target")
				if inRange == 0 then
					if not UHUD.lastPlagueWarn or (now - UHUD.lastPlagueWarn) > 1.0 then
						UHUD.lastPlagueWarn = now
						UHUD:ShowCenterPopup(pTex or "Interface\\Icons\\Spell_DeathKnight_EmpowerRuneBlade", "PLAGUE: OUT OF RANGE!", UnitName("target") or "Target", 1.0, 0.25, 0.25)
					end
					return
				end
				local usable = IsUsableSpell and IsUsableSpell(plagueName or "Plague Strike")
				local start, duration = GetSpellCooldown(plagueName or "Plague Strike")
				local onCD = start and start > 0 and duration and duration > 0 and ((start + duration) - now) > 0.15
				if not usable then
					if not UHUD.lastPlagueWarn or (now - UHUD.lastPlagueWarn) > 1.0 then
						UHUD.lastPlagueWarn = now
						UHUD:ShowCenterPopup(pTex or "Interface\\Icons\\Spell_DeathKnight_EmpowerRuneBlade", "PLAGUE: NO RUNE!", "Need Unholy/Death rune", 1.0, 0.55, 0.15)
					end
				elseif not onCD then
					if not UHUD.lastPlaguePopup or (now - UHUD.lastPlaguePopup) > 0.6 then
						UHUD.lastPlaguePopup = now
						UHUD:ShowCenterPopup(pTex or "Interface\\Icons\\Spell_DeathKnight_EmpowerRuneBlade", "PLAGUED!", "Blood Plague -> " .. (UnitName("target") or "Target"), 0.55, 1.0, 0.35)
					end
				end
				return
			end

			local pestName, _, pestTex = GetSpellInfo(PESTILENCE_ID)
			if name == pestName or name == "Pestilence" then
				local hasEnemy = UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDead("target")
				if not hasEnemy then
					if not UHUD.lastPestWarn or (now - UHUD.lastPestWarn) > 1.0 then
						UHUD.lastPestWarn = now
						UHUD:ShowCenterPopup(pestTex or "Interface\\Icons\\Spell_Shadow_PlagueCloud", "PESTILENCE: NO TARGET!", "Select an enemy target", 1.0, 0.55, 0.15)
					end
					return
				end
				local inRange = IsSpellInRange and IsSpellInRange(pestName or "Pestilence", "target")
				if inRange == 0 then
					if not UHUD.lastPestWarn or (now - UHUD.lastPestWarn) > 1.0 then
						UHUD.lastPestWarn = now
						UHUD:ShowCenterPopup(pestTex or "Interface\\Icons\\Spell_Shadow_PlagueCloud", "PESTILENCE: OUT OF RANGE!", UnitName("target") or "Target", 1.0, 0.25, 0.25)
					end
					return
				end
				local usable = IsUsableSpell and IsUsableSpell(pestName or "Pestilence")
				local start, duration = GetSpellCooldown(pestName or "Pestilence")
				local onCD = start and start > 0 and duration and duration > 0 and ((start + duration) - now) > 0.15
				if not usable then
					if not UHUD.lastPestWarn or (now - UHUD.lastPestWarn) > 1.0 then
						UHUD.lastPestWarn = now
						UHUD:ShowCenterPopup(pestTex or "Interface\\Icons\\Spell_Shadow_PlagueCloud", "PESTILENCE: NO RUNE!", "Need Blood/Death rune", 1.0, 0.55, 0.15)
					end
				elseif not onCD then
					if not UHUD.lastPestPopup or (now - UHUD.lastPestPopup) > 0.6 then
						UHUD.lastPestPopup = now
						UHUD:ShowCenterPopup(pestTex or "Interface\\Icons\\Spell_Shadow_PlagueCloud", "PESTILENCE!", "Diseases spread -> " .. (UnitName("target") or "Target"), 0.78, 0.35, 1.0)
					end
				end
				return
			end
		end)
	end

	f:Hide()
end

function UHUD:ShowCenterPopup(iconPath, mainText, subText, r, g, b)
	if not self.gnawPop then return end
	local p = self.gnawPop
	if iconPath then
		p.icon:SetTexture(iconPath)
	end
	p.text:SetText(mainText or "")
	p.text:SetTextColor(r or 1, g or 1, b or 1)
	p.sub:SetText(subText or "")
	p.iconBox:SetBackdropBorderColor(r or 1, g or 1, b or 1, 1)

	local w = max(180, (p.text:GetStringWidth() or 140) + 56)
	p:SetWidth(w)
	p:SetScale(1.35)
	p:SetAlpha(1)
	p:ClearAllPoints()
	p:SetPoint("CENTER", E.UIParent, "CENTER", 0, 120)
	p:Show()

	self.gnawAnim = {
		elapsed = 0,
		hold = 1.25,
		fade = 0.45,
	}
end

function UHUD:ShowGnawPopup(mainText, subText, r, g, b)
	local _, _, gnawTex = GetSpellInfo(GNAW_ID)
	self:ShowCenterPopup(gnawTex or "Interface\\Icons\\Spell_DeathKnight_Gnaw_Ghoul", mainText, subText, r, g, b)
end

function UHUD:TriggerFlash(r, g, b)
	if not self.flashFrame then return end
	self.flashFrame.texture:SetVertexColor(r, g, b)
	self.flashAlpha = 0.42
	self.flashFrame:SetAlpha(self.flashAlpha)
	self.flashFrame:Show()
end

function UHUD:LayoutCooldowns()
	if not self.frame or not self.cdWidgets then return end

	local visible = {}
	for _, w in ipairs(self.cdWidgets) do
		local def = w.def
		local show = true
		if def.optional and IsSpellKnown and not IsSpellKnown(def.spellID) then
			show = false
		end
		if show then
			visible[#visible + 1] = w
		else
			w:Hide()
		end
	end

	local count = #visible
	local totalW = count * CD_ICON_SIZE + max(0, count - 1) * CD_GAP
	local startX = floor((HUD_WIDTH - totalW) / 2)
	local yPos = -(6 + TOP_ICON_SIZE + 5 + BAR_H_HP + 2 + BAR_H_PET + 3 + BAR_H_RUNE + 3 + BAR_H_RP + 5)

	for i, w in ipairs(visible) do
		w:ClearAllPoints()
		w:SetPoint("TOPLEFT", self.frame, "TOPLEFT", startX + (i - 1) * (CD_ICON_SIZE + CD_GAP), yPos)
		w:Show()
	end

	local totalH = 6 + TOP_ICON_SIZE + 5 + BAR_H_HP + 2 + BAR_H_PET + 3 + BAR_H_RUNE + 3 + BAR_H_RP + 5 + CD_ICON_SIZE + 6
	self.frame:SetHeight(totalH)
end

-- Live Updates ------------------------------------------------------

function UHUD:UpdateHealthAndPet(now)
	if self.hpBar then
		local hp = UnitHealth("player") or 0
		local maxHp = max(1, UnitHealthMax("player") or 1)
		local pct = floor((hp / maxHp) * 100 + 0.5)

		self.hpBar:SetMinMaxValues(0, maxHp)
		self.hpBar:SetValue(hp)

		local combatTag = InCombatLockdown() and "|cffff3333*|r " or ""
		local pres = GetPresenceTag()
		local pName = UnitName("player") or "Player"
		self.hpBar.nameText:SetText(combatTag .. pName .. (pres ~= "" and (" " .. pres) or ""))
		self.hpBar.valText:SetText(FormatHP(hp) .. " (" .. pct .. "%)")

		if pct <= 30 then
			local pulse = 0.65 + 0.35 * sin(now * 10)
			self.hpBar:SetStatusBarColor(0.95, 0.14 * pulse, 0.16 * pulse)
			self.hpBtn:SetBackdropBorderColor(1, 0.2, 0.2, 1)
		elseif pct <= 55 then
			self.hpBar:SetStatusBarColor(0.88, 0.48, 0.12)
			self.hpBtn:SetBackdropBorderColor(0, 0, 0, 1)
		else
			self.hpBar:SetStatusBarColor(0.77, 0.12, 0.23) -- DK class crimson
			self.hpBtn:SetBackdropBorderColor(0, 0, 0, 1)
		end
	end

	if self.petBar then
		if UnitExists("pet") and not UnitIsDead("pet") then
			local php = UnitHealth("pet") or 0
			local pmax = max(1, UnitHealthMax("pet") or 1)
			local ppct = php / pmax
			self.petBar:SetMinMaxValues(0, pmax)
			self.petBar:SetValue(php)
			if ppct < 0.35 then
				self.petBar:SetStatusBarColor(0.95, 0.25, 0.20)
			else
				self.petBar:SetStatusBarColor(0.22, 0.84, 0.32)
			end
		else
			self.petBar:SetMinMaxValues(0, 1)
			self.petBar:SetValue(0)
		end
	end
end

function UHUD:UpdateRunesAndRP(now)
	if not self.runeBars or not self.rpBar then return end

	for i = 1, 6 do
		local bar = self.runeBars[i]
		local start, duration, ready = GetRuneCooldown(i)
		local rType = GetRuneType(i) or 1
		local col = RUNE_COLORS[rType] or RUNE_COLORS[1]

		if ready or not start or not duration or duration <= 0 then
			bar:SetStatusBarColor(col[1], col[2], col[3], 1)
			bar:SetValue(1)
			bar.cdText:SetText("")
		else
			local rem = (start + duration) - now
			local frac = max(0, min(1, (now - start) / duration))
			bar:SetStatusBarColor(col[1] * 0.45, col[2] * 0.45, col[3] * 0.45, 0.9)
			bar:SetValue(frac)
			bar.cdText:SetText(rem > 0 and format("%d", ceil(rem)) or "")
		end
	end

	local rp = UnitPower("player", RUNIC_POWER) or 0
	local maxRP = UnitPowerMax("player", RUNIC_POWER) or 100
	if maxRP <= 0 then maxRP = 100 end

	self.rpBar:SetMinMaxValues(0, maxRP)
	self.rpBar:SetValue(rp)
	self.rpBar.text:SetText(tostring(rp))

	local barW = self.rpBar:GetWidth()
	if barW and barW > 0 then
		self.rpBar.mark40:ClearAllPoints()
		self.rpBar.mark40:SetPoint("LEFT", self.rpBar, "LEFT", floor((40 / maxRP) * barW), 0)
		self.rpBar.mark60:ClearAllPoints()
		self.rpBar.mark60:SetPoint("LEFT", self.rpBar, "LEFT", floor((60 / maxRP) * barW), 0)
	end

	if rp >= 60 then
		self.rpBar:SetStatusBarColor(0.15, 0.85, 1.0)
	elseif rp >= 40 then
		self.rpBar:SetStatusBarColor(0.10, 0.65, 0.95)
	else
		self.rpBar:SetStatusBarColor(0.08, 0.45, 0.72)
	end
end

function UHUD:UpdateTopRow(now)
	local hasEnemyTarget = UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsDeadOrGhost("target")
	local pulse = 0.55 + 0.45 * sin(now * 9)

	-- Frost Fever & Blood Plague (with < 3.5s wobble + sound + alert strip warning!)
	local targetGUID = hasEnemyTarget and UnitGUID("target") or nil
	self.expiringDiseaseName = nil
	self.expiringDiseaseRem = nil
	self.expiringDiseaseIcon = nil

	local diseases = { self.ffIcon, self.bpIcon }
	for _, icon in ipairs(diseases) do
		local _, _, expTime = FindTargetOwnDebuff(icon.spellName)
		local rem = (expTime and expTime > now) and (expTime - now) or 0
		local shakeX = 0

		if rem > 0 then
			icon.tex:SetDesaturated(false)
			icon.tex:SetAlpha(1)
			icon.timer:SetText(FormatTime(rem))
			if rem < DISEASE_WARN_SEC then
				shakeX = sin(now * 28) * 2.5
				icon.timer:SetTextColor(1, 0.22, 0.22)
				icon.sub:SetText("LOW!")
				icon.sub:SetTextColor(1, 0.85, 0.15)
				icon:SetBackdropBorderColor(1, 0.15 * pulse, 0.15 * pulse, 1)

				if not self.expiringDiseaseRem or rem < self.expiringDiseaseRem then
					self.expiringDiseaseName = icon.spellName
					self.expiringDiseaseRem = rem
					self.expiringDiseaseIcon = icon.tex:GetTexture()
				end

				-- Play sound once per expiration window per target+disease
				local warnKey = tostring(targetGUID or "") .. ":" .. icon.spellName
				if hasEnemyTarget and icon.lastWarnKey ~= warnKey then
					icon.lastWarnKey = warnKey
					PlaySound("RaidWarning")
				end
			else
				icon.lastWarnKey = nil
				icon.sub:SetText("")
				icon.timer:SetTextColor(1, 1, 1)
				icon:SetBackdropBorderColor(0, 0, 0, 1)
			end
		else
			icon.lastWarnKey = nil
			icon.tex:SetDesaturated(true)
			icon.tex:SetAlpha(0.45)
			icon.timer:SetText("")
			icon.sub:SetText(hasEnemyTarget and "MISS" or "")
			icon.sub:SetTextColor(1, 0.3, 0.2)
			if hasEnemyTarget then
				icon:SetBackdropBorderColor(1, 0.2, 0.2, 0.5 + 0.5 * pulse)
			else
				icon:SetBackdropBorderColor(0, 0, 0, 1)
			end
		end

		if icon.baseX then
			icon:ClearAllPoints()
			icon:SetPoint("TOPLEFT", self.frame, "TOPLEFT", icon.baseX + shakeX, -6)
		end
	end

	-- Detect Chains of Ice & Blood Plague newly applied/refreshed on current target
	if hasEnemyTarget and targetGUID then
		local chainsName, _, cTex = GetSpellInfo(CHAINS_OF_ICE_ID)
		local _, _, chainsExp = FindTargetOwnDebuff(chainsName or "Chains of Ice")
		local bpName = self.bpIcon and self.bpIcon.spellName or "Blood Plague"
		local _, _, bpExp = FindTargetOwnDebuff(bpName)

		if self.trackedTargetGUID ~= targetGUID then
			self.trackedTargetGUID = targetGUID
			self.trackedChainsExp = chainsExp or 0
			self.trackedBPExp = bpExp or 0
		else
			local curChains = chainsExp or 0
			if curChains > (self.trackedChainsExp or 0) + 0.5 then
				if not self.lastChainsPopup or (now - self.lastChainsPopup) > 0.6 then
					self.lastChainsPopup = now
					self:ShowCenterPopup(cTex or "Interface\\Icons\\Spell_Frost_ChainsOfIce", "CHAINS OF ICE!", "Slowed: " .. (UnitName("target") or "Target"), 0.25, 0.85, 1.0)
				end
			end
			self.trackedChainsExp = curChains

			local curBP = bpExp or 0
			if curBP > (self.trackedBPExp or 0) + 0.5 then
				if not self.lastPlaguePopup or (now - self.lastPlaguePopup) > 0.6 then
					self.lastPlaguePopup = now
					local _, _, pTex = GetSpellInfo(PLAGUE_STRIKE_ID)
					self:ShowCenterPopup(pTex or "Interface\\Icons\\Spell_DeathKnight_EmpowerRuneBlade", "PLAGUED!", "Blood Plague -> " .. (UnitName("target") or "Target"), 0.55, 1.0, 0.35)
				end
			end
			self.trackedBPExp = curBP
		end
	else
		self.trackedTargetGUID = nil
		self.trackedChainsExp = 0
		self.trackedBPExp = 0
	end

	-- Bone Shield (charges + duration + alert if missing!)
	local bs = self.bsIcon
	local charges, _, bsExp = FindPlayerBuff(bs.spellName)
	local bsRem = (bsExp and bsExp > now) and (bsExp - now) or 0
	if bsRem > 0 then
		bs.tex:SetDesaturated(false)
		bs.tex:SetAlpha(1)
		bs.timer:SetText(FormatTime(bsRem))
		bs.timer:SetTextColor(0.35, 1.0, 0.45)
		bs.stack:SetText(charges and charges > 0 and tostring(charges) or "")
		bs.stack:SetTextColor(1, 0.9, 0.2)
		bs.sub:SetText("")
		bs:SetBackdropBorderColor(0.2, 0.85, 0.35, 1)
	else
		bs.tex:SetDesaturated(true)
		bs.tex:SetAlpha(0.5)
		bs.timer:SetText("!")
		bs.timer:SetTextColor(1, 0.25, 0.2)
		bs.stack:SetText("")
		bs.sub:SetText("MISS")
		bs.sub:SetTextColor(1, 0.3, 0.2)
		bs:SetBackdropBorderColor(1, 0.25 + 0.35 * pulse, 0.1, 1)
	end
end

function UHUD:UpdateCooldowns(now)
	local rp = UnitPower("player", RUNIC_POWER) or 0
	local hpPct = (UnitHealth("player") or 1) / max(1, UnitHealthMax("player") or 1)

	for _, w in ipairs(self.cdWidgets) do
		if w:IsShown() then
			local def = w.def
			local start, duration, hasSource = GetCooldownInfo(def)

			-- Active Gargoyle 30s countdown takes top visual priority
			if def.isGargoyle and self.gargoyleEnd and self.gargoyleEnd > now then
				local activeRem = self.gargoyleEnd - now
				w.tex:SetDesaturated(false)
				w.tex:SetAlpha(1)
				w.timer:SetText(FormatTime(activeRem))
				w.timer:SetTextColor(0.25, 1.0, 0.35)
				w.sub:SetText("UP")
				w.sub:SetTextColor(0.25, 1.0, 0.35)
				w:SetBackdropBorderColor(0.2, 1.0, 0.35, 1)
			elseif def.buffName then
				local _, _, bExp = FindPlayerBuff(def.buffName)
				if bExp and bExp > now then
					w.tex:SetDesaturated(false)
					w.tex:SetAlpha(1)
					w.timer:SetText(FormatTime(bExp - now))
					w.timer:SetTextColor(0.3, 0.95, 1.0)
					w.sub:SetText("UP")
					w.sub:SetTextColor(0.3, 0.95, 1.0)
					w:SetBackdropBorderColor(0.25, 0.9, 1.0, 1)
				else
					w.sub:SetText("")
					local cdRem = (start and start > 0 and duration and duration > 1.5) and ((start + duration) - now) or 0
					if def.isPet then
						if cdRem > 0 then
							self.gnawWasOnCD = true
						elseif self.gnawWasOnCD then
							self.gnawWasOnCD = false
							if InCombatLockdown() then
								self:ShowGnawPopup("GNAW READY!", "Ghoul stun is off cooldown", 0.20, 0.90, 1.0)
							end
						end
					elseif def.isGargoyle then
						if cdRem > 10 then
							if not self.gargWasOnCD and cdRem > 170 then
								if not self.lastGargPopup or (now - self.lastGargPopup) > 2.0 then
									self.lastGargPopup = now
									self.gargoyleEnd = now + GARGOYLE_DURATION
									local _, _, gTex = GetSpellInfo(GARGOYLE_SPELL_ID)
									self:ShowCenterPopup(gTex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE OUT!", "30s burst active", 0.25, 1.0, 0.35)
									PlaySound("ReadyCheck")
								end
							end
							self.gargWasOnCD = true
						elseif self.gargWasOnCD and cdRem == 0 then
							self.gargWasOnCD = false
							if InCombatLockdown() then
								local _, _, gTex = GetSpellInfo(GARGOYLE_SPELL_ID)
								self:ShowCenterPopup(gTex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE READY!", "Burst cooldown ready", 0.25, 1.0, 0.35)
							end
						end
					end
					if cdRem > 0 then
						w.tex:SetDesaturated(true)
						w.tex:SetAlpha(0.42)
						w.timer:SetText(FormatTime(cdRem))
						w.timer:SetTextColor(1, 0.85, 0.25)
						w:SetBackdropBorderColor(0, 0, 0, 1)
					else
						w.tex:SetDesaturated(false)
						w.tex:SetAlpha(1)
						w.timer:SetText("")
						w:SetBackdropBorderColor(0, 0, 0, 1)
					end
				end
			else
				w.sub:SetText("")
				if not hasSource then
					-- Ghoul pet not summoned
					w.tex:SetDesaturated(true)
					w.tex:SetAlpha(0.25)
					w.timer:SetText("")
					w:SetBackdropBorderColor(0.2, 0.2, 0.2, 0.8)
				else
					local cdRem = (start and start > 0 and duration and duration > 1.5) and ((start + duration) - now) or 0
					if def.isPet then
						if cdRem > 0 then
							self.gnawWasOnCD = true
						elseif self.gnawWasOnCD then
							self.gnawWasOnCD = false
							if InCombatLockdown() then
								self:ShowGnawPopup("GNAW READY!", "Ghoul stun is off cooldown", 0.20, 0.90, 1.0)
							end
						end
					elseif def.isGargoyle then
						if cdRem > 10 then
							if not self.gargWasOnCD and cdRem > 170 then
								if not self.lastGargPopup or (now - self.lastGargPopup) > 2.0 then
									self.lastGargPopup = now
									self.gargoyleEnd = now + GARGOYLE_DURATION
									local _, _, gTex = GetSpellInfo(GARGOYLE_SPELL_ID)
									self:ShowCenterPopup(gTex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE OUT!", "30s burst active", 0.25, 1.0, 0.35)
									PlaySound("ReadyCheck")
								end
							end
							self.gargWasOnCD = true
						elseif self.gargWasOnCD and cdRem == 0 then
							self.gargWasOnCD = false
							if InCombatLockdown() then
								local _, _, gTex = GetSpellInfo(GARGOYLE_SPELL_ID)
								self:ShowCenterPopup(gTex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE READY!", "Burst cooldown ready", 0.25, 1.0, 0.35)
							end
						end
					end
					if cdRem > 0 then
						w.tex:SetDesaturated(true)
						w.tex:SetAlpha(0.42)
						w.timer:SetText(FormatTime(cdRem))
						w.timer:SetTextColor(1, 0.85, 0.25)
						w:SetBackdropBorderColor(0, 0, 0, 1)
					else
						w.tex:SetDesaturated(false)
						w.tex:SetAlpha(1)
						w.timer:SetText("")
						if def.isGargoyle and rp >= 60 then
							w:SetBackdropBorderColor(0.25, 1.0, 0.35, 1)
						elseif def.isPact and hpPct < 0.50 and rp >= 40 and UnitExists("pet") then
							w:SetBackdropBorderColor(1.0, 0.3, 0.3, 1)
						else
							w:SetBackdropBorderColor(0, 0, 0, 1)
						end
					end
				end
			end
		end
	end
end

function UHUD:UpdateAlertBar(now)
	local bar = self.alertBar
	if not bar then return end

	-- Priority 1: Player is Disarmed or Stunned (PvP survival alert)
	for i = 1, 40 do
		local name, _, icon, _, _, duration, expTime = UnitDebuff("player", i)
		if not name then break end
		if (DISARM_DEBUFFS[name] or STUN_DEBUFFS[name]) and expTime and expTime > now then
			local rem = expTime - now
			local total = (duration and duration > 0) and duration or rem
			bar:SetMinMaxValues(0, total)
			bar:SetValue(rem)
			if DISARM_DEBUFFS[name] then
				bar:SetStatusBarColor(0.95, 0.45, 0.10, 0.95)
				bar.text:SetText("DISARMED: " .. name)
			else
				bar:SetStatusBarColor(0.90, 0.18, 0.22, 0.95)
				bar.text:SetText("STUNNED: " .. name)
			end
			bar.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			bar.timeText:SetText(FormatTime(rem))
			bar:Show()
			return
		end
	end

	-- Priority 2: Target is casting/channeling an interruptible spell
	if UnitExists("target") and UnitCanAttack("player", "target") then
		local name, _, _, texture, startTime, endTime, _, _, notInterruptible = UnitCastingInfo("target")
		local isChannel = false
		if not name then
			name, _, _, texture, startTime, endTime, _, notInterruptible = UnitChannelInfo("target")
			isChannel = (name ~= nil)
		end

		if name and startTime and endTime and endTime > startTime then
			local startSec = startTime / 1000
			local endSec = endTime / 1000
			local total = max(0.1, endSec - startSec)
			local rem = max(0, endSec - now)
			bar:SetMinMaxValues(0, total)
			bar:SetValue(isChannel and rem or (total - rem))
			bar.icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")

			if notInterruptible then
				bar:SetStatusBarColor(0.45, 0.45, 0.50, 0.9)
				bar.text:SetText(name .. " (Immune)")
			else
				local kickReady, kickName = IsInterruptReady()
				if kickReady then
					bar:SetStatusBarColor(0.12, 0.85, 0.95, 0.95)
					bar.text:SetText("KICK: " .. name .. " [" .. kickName .. "]")
				else
					bar:SetStatusBarColor(0.85, 0.65, 0.15, 0.9)
					bar.text:SetText(name)
				end

				-- Trigger screen blink once per new interruptible cast
				local castKey = tostring(UnitGUID("target") or "") .. ":" .. name .. ":" .. tostring(startTime)
				if self.lastCastFlashKey ~= castKey then
					self.lastCastFlashKey = castKey
					if kickReady then
						self:TriggerFlash(0.12, 0.85, 1.0) -- Cyan blink: kick ready!
					else
						self:TriggerFlash(1.0, 0.65, 0.15) -- Amber blink: cast incoming (kicks on CD)
					end
				end
			end
			bar.timeText:SetText(format("%.1f", rem))
			bar:Show()
			return
		end
	end

	-- Priority 3: Frost Fever or Blood Plague about to expire (< 3.5s)
	if self.expiringDiseaseName and self.expiringDiseaseRem then
		bar:SetMinMaxValues(0, DISEASE_WARN_SEC)
		bar:SetValue(self.expiringDiseaseRem)
		bar:SetStatusBarColor(0.95, 0.22, 0.18, 0.95)
		bar.icon:SetTexture(self.expiringDiseaseIcon or "Interface\\Icons\\Spell_DeathKnight_FrostFever")
		bar.text:SetText("REFRESH: " .. self.expiringDiseaseName .. "!")
		bar.timeText:SetText(format("%.1fs", self.expiringDiseaseRem))
		bar:Show()
		return
	end

	bar:Hide()
end

function UHUD:UpdateCastBar(now)
	local bar = self.castBar
	if not bar then return end

	local name, _, text, texture, startTime, endTime = UnitCastingInfo("player")
	local isChannel = false
	if not name then
		name, _, text, texture, startTime, endTime = UnitChannelInfo("player")
		isChannel = (name ~= nil)
	end

	if name and startTime and endTime and endTime > startTime then
		local startSec = startTime / 1000
		local endSec = endTime / 1000
		local total = max(0.05, endSec - startSec)
		local rem = max(0, endSec - now)
		local val = isChannel and rem or min(total, max(0, now - startSec))

		bar:SetMinMaxValues(0, total)
		bar:SetValue(val)
		if isChannel then
			bar:SetStatusBarColor(0.20, 0.78, 0.95, 0.95)
		else
			bar:SetStatusBarColor(0.25, 0.85, 0.45, 0.95)
		end

		bar.icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
		bar.text:SetText((text and text ~= "") and text or name)
		bar.timeText:SetText(format("%.1f / %.1fs", rem, total))

		local pct = min(1, max(0, val / total))
		bar.spark:ClearAllPoints()
		bar.spark:SetPoint("CENTER", bar, "LEFT", pct * bar:GetWidth(), 0)
		bar:Show()
	else
		if bar:IsShown() then
			bar:Hide()
		end
	end
end

function UHUD:OnUpdate(elapsed)
	if not self.active or not self.frame or not self.frame:IsShown() then return end

	local frameNow = GetTime()
	self:UpdateCastBar(frameNow)

	if self.flashAlpha and self.flashAlpha > 0 and self.flashFrame then
		self.flashAlpha = self.flashAlpha - elapsed * 0.85
		if self.flashAlpha <= 0 then
			self.flashAlpha = 0
			self.flashFrame:Hide()
		else
			self.flashFrame:SetAlpha(self.flashAlpha)
		end
	end

	-- Smooth pop-in -> hold -> drift-up fade-out animation for Gnaw center popup
	if self.gnawAnim and self.gnawPop then
		local a = self.gnawAnim
		a.elapsed = a.elapsed + elapsed
		local t = a.elapsed
		if t < 0.14 then
			local prog = t / 0.14
			self.gnawPop:SetScale(1.35 - 0.35 * prog)
			self.gnawPop:SetAlpha(1)
		elseif t < a.hold then
			self.gnawPop:SetScale(1.0)
			self.gnawPop:SetAlpha(1)
		elseif t < (a.hold + a.fade) then
			local fprog = (t - a.hold) / a.fade
			self.gnawPop:SetScale(1.0)
			self.gnawPop:SetAlpha(max(0, 1 - fprog))
			self.gnawPop:ClearAllPoints()
			self.gnawPop:SetPoint("CENTER", E.UIParent, "CENTER", 0, 120 + floor(fprog * 26))
		else
			self.gnawPop:Hide()
			self.gnawAnim = nil
		end
	end

	self.elapsed = (self.elapsed or 0) + elapsed
	if self.elapsed < 0.05 then return end
	self.elapsed = 0

	local now = GetTime()
	self:UpdateHealthAndPet(now)
	self:UpdateRunesAndRP(now)
	self:UpdateTopRow(now)
	self:UpdateCooldowns(now)
	self:UpdateAlertBar(now)
end

function UHUD:OnTargetSpellCast(_, unit)
	if unit ~= "target" then return end
	if self.debug then
		E:Print("|cffffcc00[UHUD Debug]|r TargetCast event: active=" .. tostring(self.active) .. ", canAttack=" .. tostring(UnitCanAttack("player", "target")))
	end
	if not self.active then return end
	if not UnitExists("target") or not UnitCanAttack("player", "target") then return end

	local name, _, _, _, startTime, endTime, _, _, notInterruptible = UnitCastingInfo("target")
	if not name then
		name, _, _, _, startTime, endTime, _, notInterruptible = UnitChannelInfo("target")
	end
	if self.debug then
		E:Print("|cffffcc00[UHUD Debug]|r Casting: name=" .. tostring(name) .. ", notInt=" .. tostring(notInterruptible))
	end
	if not name or notInterruptible then return end

	local castKey = tostring(UnitGUID("target") or "") .. ":" .. name .. ":" .. tostring(startTime or 0)
	if self.lastCastFlashKey ~= castKey then
		self.lastCastFlashKey = castKey
		local kickReady = IsInterruptReady()
		if kickReady then
			self:TriggerFlash(0.12, 0.85, 1.0) -- Bright cyan screen blink: kick ready!
		else
			self:TriggerFlash(1.0, 0.65, 0.15) -- Warm amber blink: kick on CD
		end
	end
end

function UHUD:OnPetSpellEvent(event, unit, spellName)
	if not self.active then return end
	local now = GetTime()

	if unit == "player" then
		if self.debug then
			E:Print("|cffffcc00[UHUD Debug]|r PlayerSpell: " .. tostring(event) .. " spell=" .. tostring(spellName))
		end

		local isCastOk = (event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_SENT")

		local gargName, _, gTex = GetSpellInfo(GARGOYLE_SPELL_ID)
		if spellName == gargName or spellName == "Summon Gargoyle" then
			if isCastOk then
				self.gargoyleEnd = now + GARGOYLE_DURATION
				if not self.lastGargPopup or (now - self.lastGargPopup) > 0.8 then
					self.lastGargPopup = now
					self:ShowCenterPopup(gTex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE OUT!", "30s burst active", 0.25, 1.0, 0.35)
					PlaySound("ReadyCheck")
				end
			elseif event == "UNIT_SPELLCAST_FAILED" then
				local start, duration = GetSpellCooldown(gargName or "Summon Gargoyle")
				if start and start > 0 and duration and duration > 1.5 then
					local rem = (start + duration) - now
					if rem > 0.5 and (not self.lastGargCdPopup or (now - self.lastGargCdPopup) > 1.0) then
						self.lastGargCdPopup = now
						self:ShowCenterPopup(gTex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE ON CD (" .. FormatTime(rem) .. "s)", "Wait for cooldown", 1.0, 0.55, 0.15)
					end
				end
			end
			return
		end

		if not isCastOk then return end

		local chainsName, _, cTex = GetSpellInfo(CHAINS_OF_ICE_ID)
		if spellName == chainsName or spellName == "Chains of Ice" then
			if not self.lastChainsPopup or (now - self.lastChainsPopup) > 0.5 then
				self.lastChainsPopup = now
				local targetName = UnitName("target") or "Target"
				self:ShowCenterPopup(cTex or "Interface\\Icons\\Spell_Frost_ChainsOfIce", "CHAINS OF ICE!", "Slowed: " .. targetName, 0.25, 0.85, 1.0)
			end
			return
		end

		local plagueName, _, pTex = GetSpellInfo(PLAGUE_STRIKE_ID)
		if spellName == plagueName or spellName == "Plague Strike" then
			if not self.lastPlaguePopup or (now - self.lastPlaguePopup) > 0.5 then
				self.lastPlaguePopup = now
				local targetName = UnitName("target") or "Target"
				self:ShowCenterPopup(pTex or "Interface\\Icons\\Spell_DeathKnight_EmpowerRuneBlade", "PLAGUED!", "Blood Plague -> " .. targetName, 0.55, 1.0, 0.35)
			end
			return
		end

		local pestName, _, pestTex = GetSpellInfo(PESTILENCE_ID)
		if spellName == pestName or spellName == "Pestilence" then
			if not self.lastPestPopup or (now - self.lastPestPopup) > 0.5 then
				self.lastPestPopup = now
				local targetName = UnitName("target") or "Target"
				self:ShowCenterPopup(pestTex or "Interface\\Icons\\Spell_Shadow_PlagueCloud", "PESTILENCE!", "Diseases spread -> " .. targetName, 0.78, 0.35, 1.0)
			end
			return
		end
		return
	end

	if unit ~= "pet" then return end
	local gnawName = GetSpellInfo(GNAW_ID) or "Gnaw"
	if self.debug then
		E:Print("|cffffcc00[UHUD Debug]|r PetSpell: " .. tostring(event) .. " spell=" .. tostring(spellName))
	end
	if spellName ~= gnawName and spellName ~= "Gnaw" then return end

	if event == "UNIT_SPELLCAST_SUCCEEDED" then
		self.gnawWasOnCD = true
		if not self.lastGnawFeedback or (now - self.lastGnawFeedback) > 0.5 then
			self.lastGnawFeedback = now
			self:ShowGnawPopup("GNAW LANDED!", "Ghoul stunned target", 0.20, 1.0, 0.35)
			PlaySound("ReadyCheck")
		end
	elseif event == "UNIT_SPELLCAST_FAILED" then
		local start, duration = GetCooldownInfo({ isPet = true, spellName = gnawName, name = "Gnaw" })
		if start and start > 0 and duration and duration > 1.5 then
			local rem = (start + duration) - now
			if rem > 0.2 then
				self:ShowGnawPopup("GNAW ON CD (" .. FormatTime(rem) .. "s)", "Wait for cooldown", 1.0, 0.55, 0.15)
				return
			end
		end
		self:ShowGnawPopup("GNAW FAILED!", "Out of range / energy / CC", 1.0, 0.25, 0.25)
	end
end

function UHUD:OnCombatLogEvent(_, timestamp, subEvent, sourceGUID, sourceName, sourceFlags, destGUID, destName, destFlags, spellId, spellName, spellSchool, extra1)
	local now = GetTime()
	local isPlayer = (sourceGUID == UnitGUID("player"))

	-- 1. Summon Gargoyle
	if isPlayer and (spellId == GARGOYLE_SPELL_ID or spellName == "Summon Gargoyle") and subEvent == "SPELL_CAST_SUCCESS" then
		self.gargoyleEnd = now + GARGOYLE_DURATION
		if self.active and (not self.lastGargPopup or (now - self.lastGargPopup) > 0.5) then
			self.lastGargPopup = now
			local _, _, gTex = GetSpellInfo(GARGOYLE_SPELL_ID)
			self:ShowCenterPopup(gTex or "Interface\\Icons\\Ability_Hunter_Pet_Bat", "GARGOYLE OUT!", "30s burst active", 0.25, 1.0, 0.35)
			PlaySound("ReadyCheck")
		end
		return
	end

	if not self.active then return end

	-- 2. Chains of Ice
	if isPlayer and (spellId == CHAINS_OF_ICE_ID or spellName == "Chains of Ice") then
		local _, _, cTex = GetSpellInfo(CHAINS_OF_ICE_ID)
		if subEvent == "SPELL_MISSED" then
			local reason = tostring(extra1 or "MISSED")
			self:ShowCenterPopup(cTex or "Interface\\Icons\\Spell_Frost_ChainsOfIce", "CHAINS " .. reason .. "!", destName or "Target", 1.0, 0.22, 0.22)
			PlaySound("igQuestFailed")
		elseif subEvent == "SPELL_AURA_APPLIED" or subEvent == "SPELL_AURA_REFRESH" then
			if not self.lastChainsPopup or (now - self.lastChainsPopup) > 0.4 then
				self.lastChainsPopup = now
				self:ShowCenterPopup(cTex or "Interface\\Icons\\Spell_Frost_ChainsOfIce", "CHAINS OF ICE!", "Slowed: " .. (destName or "Target"), 0.25, 0.85, 1.0)
			end
		end
		return
	end

	-- 3. Plague Strike (Blood Plague)
	if isPlayer and (spellId == PLAGUE_STRIKE_ID or spellName == "Plague Strike" or spellId == BLOOD_PLAGUE_ID or spellName == "Blood Plague") then
		local _, _, pTex = GetSpellInfo(PLAGUE_STRIKE_ID)
		if subEvent == "SPELL_MISSED" then
			local reason = tostring(extra1 or "MISSED")
			self:ShowCenterPopup(pTex or "Interface\\Icons\\Spell_DeathKnight_EmpowerRuneBlade", "PLAGUE " .. reason .. "!", destName or "Target", 1.0, 0.22, 0.22)
			PlaySound("igQuestFailed")
		elseif subEvent == "SPELL_DAMAGE" or subEvent == "SPELL_AURA_APPLIED" or subEvent == "SPELL_AURA_REFRESH" then
			if not self.lastPlaguePopup or (now - self.lastPlaguePopup) > 0.5 then
				self.lastPlaguePopup = now
				self:ShowCenterPopup(pTex or "Interface\\Icons\\Spell_DeathKnight_EmpowerRuneBlade", "PLAGUED!", "Blood Plague -> " .. (destName or "Target"), 0.55, 1.0, 0.35)
			end
		end
		return
	end

	-- 3b. Pestilence
	if isPlayer and (spellId == PESTILENCE_ID or spellName == "Pestilence") then
		local _, _, pestTex = GetSpellInfo(PESTILENCE_ID)
		if subEvent == "SPELL_MISSED" then
			local reason = tostring(extra1 or "MISSED")
			self:ShowCenterPopup(pestTex or "Interface\\Icons\\Spell_Shadow_PlagueCloud", "PESTILENCE " .. reason .. "!", destName or "Target", 1.0, 0.22, 0.22)
			PlaySound("igQuestFailed")
		elseif subEvent == "SPELL_CAST_SUCCESS" then
			if not self.lastPestPopup or (now - self.lastPestPopup) > 0.5 then
				self.lastPestPopup = now
				self:ShowCenterPopup(pestTex or "Interface\\Icons\\Spell_Shadow_PlagueCloud", "PESTILENCE!", "Diseases spread -> " .. (destName or "Target"), 0.78, 0.35, 1.0)
			end
		end
		return
	end

	-- 4. Ghoul Gnaw
	local isGnaw = (spellId == GNAW_ID) or (spellName == "Gnaw")
	if not isGnaw then return end

	local petGUID = UnitGUID("pet")
	local isMine = (petGUID and sourceGUID == petGUID)
		or (sourceFlags and COMBATLOG_OBJECT_AFFILIATION_MINE and bit.band(sourceFlags, COMBATLOG_OBJECT_AFFILIATION_MINE) ~= 0)
	if not isMine then return end

	if subEvent == "SPELL_AURA_APPLIED" then
		self.gnawWasOnCD = true
		self.lastGnawFeedback = now
		self:ShowGnawPopup("GNAW LANDED!", "Stunned: " .. (destName or "Target"), 0.20, 1.0, 0.35)
		PlaySound("ReadyCheck")
	elseif subEvent == "SPELL_MISSED" then
		self.gnawWasOnCD = true
		self.lastGnawFeedback = now
		local reason = tostring(extra1 or "MISSED")
		self:ShowGnawPopup("GNAW " .. reason .. "!", destName or "Target", 1.0, 0.22, 0.22)
		PlaySound("igQuestFailed")
	elseif subEvent == "SPELL_CAST_SUCCESS" then
		self.gnawWasOnCD = true
		if not self.lastGnawFeedback or (now - self.lastGnawFeedback) > 0.5 then
			self.lastGnawFeedback = now
			self:ShowGnawPopup("GNAW CAST!", destName or "Target", 0.20, 1.0, 0.35)
			PlaySound("ReadyCheck")
		end
	end
end

-- Spec Switching Controller -----------------------------------------

function UHUD:SyncElvPlayerFrame()
	if InCombatLockdown() then
		self.pendingPlayerFrameSync = true
		return
	end
	self.pendingPlayerFrameSync = false

	local playerFrame = _G.ElvUF_Player
	if not playerFrame then return end

	local hideWanted = self.active and (self.hideElvPlayer ~= false)
	if hideWanted then
		self.elvPlayerHidden = true
		if playerFrame.Disable then
			playerFrame:Disable()
		else
			if UnregisterUnitWatch then UnregisterUnitWatch(playerFrame) end
			playerFrame:Hide()
		end
	elseif self.elvPlayerHidden then
		self.elvPlayerHidden = false
		local UF = E.GetModule and E:GetModule("UnitFrames", true)
		local shouldEnable = not (UF and UF.db and UF.db.units and UF.db.units.player and UF.db.units.player.enable == false)
		if shouldEnable then
			if playerFrame.Enable then
				playerFrame:Enable()
				if playerFrame.Update then playerFrame:Update() end
			else
				if RegisterUnitWatch then RegisterUnitWatch(playerFrame) end
				playerFrame:Show()
			end
		end
	end
end

function UHUD:UpdateSpecMode(announce)
	if not self.initialized then return end

	local spec = self:DetectSpec()
	local prevSpec = self.currentSpec
	self.currentSpec = spec

	local frostHUD = E.FrostDKHUD
	if spec == "UNHOLY" then
		self.active = true
		self:LayoutCooldowns()
		if self.frame then self.frame:Show() end
		if frostHUD then
			frostHUD.suppressedByUnholy = true
			if frostHUD.frame then frostHUD.frame:Hide() end
			if frostHUD.alertFrame then frostHUD.alertFrame:Hide() end
			if frostHUD.flashFrame then frostHUD.flashFrame:Hide() end
		end
		if announce and prevSpec ~= spec then
			E:Print("|cff33ff66[DK HUD]|r Switched to |cff33ff66Unholy PvP HUD|r.")
		end
	else
		self.active = false
		if self.frame then self.frame:Hide() end
		if self.alertBar then self.alertBar:Hide() end
		if self.castBar then self.castBar:Hide() end
		if self.flashFrame then
			self.flashAlpha = 0
			self.flashFrame:Hide()
		end
		if frostHUD then
			frostHUD.suppressedByUnholy = false
			if frostHUD.ApplyAll then
				frostHUD:ApplyAll()
			end
		end
		if announce and prevSpec and prevSpec ~= spec and spec == "FROST" then
			E:Print("|cff69ccf0[DK HUD]|r Switched to |cff69ccf0Frost HUD|r.")
		end
	end

	self:SyncElvPlayerFrame()
end

function UHUD:OnTalentChanged()
	self:UpdateSpecMode(true)
end

function UHUD:Initialize()
	if self.initialized then return end
	self.initialized = true

	local _, classFile = UnitClass("player")
	if classFile ~= "DEATHKNIGHT" then return end

	self.hideElvPlayer = true
	self:CreateHUD()

	local UF = E.GetModule and E:GetModule("UnitFrames", true)
	if UF and UF.CreateAndUpdateUF and not self.elvUFHooked then
		self.elvUFHooked = true
		hooksecurefunc(UF, "CreateAndUpdateUF", function(_, unit)
			if unit == "player" and UHUD.active and UHUD.hideElvPlayer ~= false then
				UHUD:SyncElvPlayerFrame()
			end
		end)
	end

	local driver = CreateFrame("Frame", nil, E.UIParent)
	driver:SetSize(1, 1)
	driver:SetScript("OnUpdate", function(_, elapsed)
		UHUD:OnUpdate(elapsed)
	end)
	driver:SetScript("OnEvent", function(_, event, ...)
		if event == "COMBAT_LOG_EVENT_UNFILTERED" then
			UHUD:OnCombatLogEvent(event, ...)
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_SENT" then
			UHUD:OnPetSpellEvent(event, ...)
		elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
			UHUD:OnTargetSpellCast(event, ...)
		elseif event == "PLAYER_REGEN_ENABLED" then
			if UHUD.pendingPlayerFrameSync then
				UHUD:SyncElvPlayerFrame()
			end
		else
			UHUD:OnTalentChanged()
		end
	end)
	driver:RegisterEvent("PLAYER_ENTERING_WORLD")
	driver:RegisterEvent("PLAYER_TALENT_UPDATE")
	driver:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
	driver:RegisterEvent("SPELLS_CHANGED")
	driver:RegisterEvent("PLAYER_REGEN_ENABLED")
	driver:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
	driver:RegisterEvent("UNIT_SPELLCAST_START")
	driver:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	driver:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	driver:RegisterEvent("UNIT_SPELLCAST_FAILED")
	driver:RegisterEvent("UNIT_SPELLCAST_SENT")
	self.driver = driver

	self:UpdateSpecMode(false)
end

if E.initialized then
	UHUD:Initialize()
else
	E:RegisterModule(UHUD:GetName())
end
