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

local diag = { calls = 0, noPlate = 0, noPct = 0, shown = 0, lastPct = "-", lastStatus = "-", hb = "-", color = "-", api = tostring(UnitDetailedThreatSituation ~= nil) }
ns.threatDiag = diag

-- Same steps as the CurseForge preview: grey, yellow, orange, red at 100%.
local STEPS = {
	{ 0, 0.69, 0.69, 0.69 },
	{ 50, 1, 1, 0.47 },
	{ 80, 1, 0.6, 0 },
	{ 100, 1, 0, 0 },
}

local function stepColor(pct)
	local c = STEPS[1]
	for _, s in ipairs(STEPS) do if pct >= s[1] then c = s end end
	return c[2], c[3], c[4]
end

-- Secret numbers can't be compared in Lua, but a color curve may evaluate them.
local curve
local function colorCurve()
	if curve ~= nil then return curve or nil end
	curve = false
	if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
	local ok, c = pcall(function()
		local cc = C_CurveUtil.CreateColorCurve()
		if Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step then cc:SetType(Enum.LuaCurveType.Step) end
		for _, s in ipairs(STEPS) do cc:AddPoint(s[1], CreateColor(s[2], s[3], s[4])) end
		return cc
	end)
	if ok and c then curve = c end
	return curve or nil
end

local function colorize(fs, status, pct)
	if pcall(function() return pct >= 0 end) then
		fs:SetTextColor(stepColor(pct))
		diag.color = "steps"
		return
	end
	local c = colorCurve()
	if c and pcall(function() fs:SetTextColor(c:Evaluate(pct):GetRGB()) end) then
		diag.color = "curve"
		return
	end
	fs:SetTextColor(0.8, 0.8, 0.8)
	if status ~= nil and GetThreatStatusColor and pcall(function() fs:SetTextColor(GetThreatStatusColor(status)) end) then
		diag.color = "status"
		return
	end
	diag.color = "none"
end
local function updatePlate(plate, unit)
	diag.calls = diag.calls + 1
	if not plate then diag.noPlate = diag.noPlate + 1 return end
	local fs = texts[plate]
	if not opt("threatPlates") or not unit or not UnitExists(unit) or not UnitCanAttack("player", unit)
		or not UnitDetailedThreatSituation then
		if fs then fs:Hide() end
		return
	end
	-- WoW Forever returns threat as "secret" numbers: addons may display them,
	-- but not compare or do math on them. So only pass them straight to the UI.
	local _, status, pct = UnitDetailedThreatSituation("player", unit)
	diag.lastPct, diag.lastStatus = tostring(pct), tostring(status)
	if type(pct) ~= "number" then
		diag.noPct = diag.noPct + 1
		if fs then fs:Hide() end
		return
	end
	fs = textFor(plate)
	place(plate, fs)
	colorize(fs, status, pct)
	local ok = pcall(fs.SetFormattedText, fs, "%.0f%%", pct)
	if not ok then fs:SetText(tostring(pct)) end
	fs:Show()
	diag.shown = diag.shown + 1
end

local lastErr
local function updateAll()
	if not C_NamePlate then return end
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if UnitExists(unit) then
			local plate = C_NamePlate.GetNamePlateForUnit(unit)
			local ok, err = pcall(updatePlate, plate, unit)
			if not ok and err ~= lastErr then
				lastErr = err
				diag.err = tostring(err)
			end
		end
	end
end

function ns.threatDebug()
	local u = UnitExists("target") and "target"
	local a, b, c = nil, nil, nil
	if u and UnitDetailedThreatSituation then a, b, c = UnitDetailedThreatSituation("player", u) end
	local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit("target")
	local fs = plate and texts[plate]
	print(string.format("|cff66ccffAI Quest Helper:|r threat on=%s api=%s target=%s status=%s pct=%s plate=%s hb=%s text=%s color=%s error=%s",
		tostring(opt("threatPlates")), tostring(UnitDetailedThreatSituation ~= nil), tostring(u), tostring(b), tostring(c),
		tostring(plate ~= nil), tostring(plate and healthBar(plate) ~= nil), fs and (fs:IsShown() and "shown" or "hidden") or "none",
		tostring(diag.color), tostring(lastErr)))
end
ns.refreshThreat = updateAll

local f = CreateFrame("Frame")
f:RegisterEvent("NAME_PLATE_UNIT_ADDED")
f:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
f:RegisterEvent("UNIT_THREAT_LIST_UPDATE")
f:RegisterEvent("UNIT_THREAT_SITUATION_UPDATE")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function(_, event, unit)
	if event == "NAME_PLATE_UNIT_REMOVED" then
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

local saver = CreateFrame("Frame")
saver:RegisterEvent("PLAYER_LOGOUT")
saver:SetScript("OnEvent", function()
	if AIQuestHelperDB then AIQuestHelperDB.threatDiag = diag end
end)
