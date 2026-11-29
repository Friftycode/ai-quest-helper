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
local STATUS = { [0] = STEPS[1], [1] = STEPS[2], [2] = STEPS[3], [3] = STEPS[4] }

local function stepColor(pct)
	local c = STEPS[1]
	for _, s in ipairs(STEPS) do if pct >= s[1] then c = s end end
	return c[2], c[3], c[4]
end

-- In combat threat comes back as secret values that Lua can't compare. A color
-- curve can still map them, so each step is a flat stretch of the curve.
local function buildCurve(points)
	if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
	local ok, curve = pcall(C_CurveUtil.CreateColorCurve)
	if not ok or not curve then return nil end
	ok = pcall(function()
		for _, p in ipairs(points) do curve:AddPoint(p[1], CreateColor(p[2], p[3], p[4], 1)) end
	end)
	return ok and curve or nil
end

local pctCurve, statusCurve
local function curves()
	if pctCurve == nil then
		pctCurve = buildCurve({
			{ 0, unpack(STEPS[1], 2) }, { 49.9, unpack(STEPS[1], 2) },
			{ 50, unpack(STEPS[2], 2) }, { 79.9, unpack(STEPS[2], 2) },
			{ 80, unpack(STEPS[3], 2) }, { 99.9, unpack(STEPS[3], 2) },
			{ 100, unpack(STEPS[4], 2) }, { 1000, unpack(STEPS[4], 2) },
		}) or false
		local pts = {}
		for level = 0, 3 do
			local s = STATUS[level]
			pts[#pts + 1] = { math.max(0, level - 0.45), s[2], s[3], s[4] }
			pts[#pts + 1] = { level + 0.45, s[2], s[3], s[4] }
		end
		statusCurve = buildCurve(pts) or false
	end
	return pctCurve or nil, statusCurve or nil
end

local function fromCurve(fs, curve, value)
	local ok, color = pcall(curve.Evaluate, curve, value)
	if not ok or not color then return false, color end
	local okRGB, r, g, b = pcall(color.GetRGB, color)
	if not okRGB then return false, r end
	return pcall(fs.SetTextColor, fs, r, g, b)
end

local function colorize(fs, status, pct)
	if pcall(function() return pct >= 0 end) then
		fs:SetTextColor(stepColor(pct))
		diag.color = "steps"
		return
	end
	local pc, sc = curves()
	diag.curveApi = tostring(C_CurveUtil ~= nil) .. "/" .. tostring(pc ~= nil) .. "/" .. tostring(sc ~= nil)
	local ok, err
	if pc then
		ok, err = fromCurve(fs, pc, pct)
		if ok then diag.color = "pctCurve" return end
		diag.pctErr = tostring(err)
	end
	if sc and status ~= nil then
		ok, err = fromCurve(fs, sc, status)
		if ok then diag.color = "statusCurve" return end
		diag.statusErr = tostring(err)
	end
	if status ~= nil and GetThreatStatusColor then
		ok = pcall(function() fs:SetTextColor(GetThreatStatusColor(status)) end)
		if ok then diag.color = "status" return end
	end
	fs:SetTextColor(0.8, 0.8, 0.8)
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
