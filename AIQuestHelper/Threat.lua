local _, ns = ...
local opt = ns.opt

local texts = {}   -- [plate] = fontstring

local function healthBar(plate)
	local uf = plate.UnitFrame
	return uf and (uf.healthBar or uf.HealthBar or (uf.HealthBarsContainer and uf.HealthBarsContainer.healthBar))
end

local function textFor(plate)
	local fs = texts[plate]
	if fs then return fs end
	local holder = CreateFrame("Frame", nil, plate)
	holder:SetAllPoints(plate)
	holder:SetFrameLevel(plate:GetFrameLevel() + 20)
	fs = holder:CreateFontString(nil, "OVERLAY")
	fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
	fs:SetJustifyH("RIGHT")
	fs:SetTextColor(1, 1, 1)
	texts[plate] = fs
	return fs
end

local function place(plate, fs)
	local hb = healthBar(plate)
	local holder = fs:GetParent()
	if hb then
		holder:SetParent(hb)
		holder:SetAllPoints(hb)
		holder:SetFrameLevel(hb:GetFrameLevel() + 10)
		fs:ClearAllPoints()
		-- Right of the level badge, where no cast bar or name can cover it.
		local uf = plate.UnitFrame
		local lvl = uf and (uf.LevelFrame or uf.levelText or uf.LevelText or (uf.healthBar and uf.healthBar.LevelText))
		fs:SetJustifyH("LEFT")
		if lvl and lvl.IsShown and lvl:IsShown() then
			fs:SetPoint("LEFT", lvl, "RIGHT", 4, 0)
		else
			fs:SetPoint("LEFT", hb, "RIGHT", 32, 0)
		end
	else
		holder:SetParent(plate)
		holder:SetAllPoints(plate)
		fs:ClearAllPoints()
		fs:SetPoint("BOTTOMRIGHT", plate, "BOTTOMRIGHT", -4, 2)
	end
	holder:Show()
end

local function updatePlate(plate, unit)
	if not plate then return end
	local fs = texts[plate]
	if not opt("threatPlates") or not unit or not UnitExists(unit) or not UnitCanAttack("player", unit)
		or not UnitDetailedThreatSituation then
		if fs then fs:Hide() end
		return
	end
	-- WoW Forever returns threat as "secret" numbers: addons may display them,
	-- but not compare or do math on them. So only pass them straight to the UI.
	local _, _, pct = UnitDetailedThreatSituation("player", unit)
	if type(pct) ~= "number" then
		if fs then fs:Hide() end
		return
	end
	fs = textFor(plate)
	place(plate, fs)
	local ok = pcall(fs.SetFormattedText, fs, "%.0f%%", pct)
	if not ok then fs:SetText(tostring(pct)) end
	fs:Show()
end

local function updateAll()
	if not C_NamePlate then return end
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if UnitExists(unit) then
			pcall(updatePlate, C_NamePlate.GetNamePlateForUnit(unit), unit)
		end
	end
end
ns.refreshThreat = updateAll

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("NAME_PLATE_UNIT_ADDED")
f:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
f:RegisterEvent("UNIT_THREAT_LIST_UPDATE")
f:RegisterEvent("UNIT_THREAT_SITUATION_UPDATE")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function(_, event, unit)
	if event == "PLAYER_LOGIN" then
		-- Older versions saved a threat debug log here.
		if AIQuestHelperDB then AIQuestHelperDB.threatDiag = nil end
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		local plate = C_NamePlate.GetNamePlateForUnit(unit)
		if plate and texts[plate] then texts[plate]:Hide() end
	else
		updateAll()
	end
end)

local acc = 0
f:SetScript("OnUpdate", function(_, e)
	acc = acc + e
	if acc < 0.1 then return end
	acc = 0
	if UnitAffectingCombat("player") then updateAll() end
end)
