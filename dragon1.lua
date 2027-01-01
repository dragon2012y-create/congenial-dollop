---------------------------------------------------------------
-- โลกของเป๊ปซี่ UI
-- PC: กด RShift เพื่อเปิด/ปิด UI
-- มือถือ: แตะ 3 นิ้วพร้อมกัน 2 ครั้ง เพื่อเปิด/ปิด UI
---------------------------------------------------------------
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

local isMobile = UIS.TouchEnabled and not UIS.KeyboardEnabled
local FONT = Enum.Font.Code
local TITLE = "โลกของเป๊ปซี่"
local LIB_VERSION = "0.37"
local TAP_MAX_TIME = 0.35
local TAP_MAX_MOVE = 20
local DOUBLE_TAP_GAP = 0.5
local DEFAULT_WALKSPEED = 16
local DEFAULT_JUMPPOWER = 50

-- สีที่ปรับได้ (key, ชื่อที่แสดง, ค่าเริ่มต้น R G B)
local COLOR_DEFS = {
	{ "Main", "สีหลัก", 215, 30, 30 },
	{ "Background", "พื้นหลัง", 20, 20, 20 },
	{ "Border", "เส้นขอบ", 58, 58, 58 },
	{ "Box", "กล่องปุ่ม", 30, 30, 30 },
	{ "Text", "ตัวอักษร", 175, 175, 175 },
	{ "White", "ตัวอักษรเด่น", 225, 225, 225 },
}

-- สีปัจจุบันที่ใช้วาด UI
local C = {}
-- ค่า RGB ของแต่ละสี + สถานะสีรุ้ง
local COL = {}
for _, d in ipairs(COLOR_DEFS) do
	COL[d[1]] = { r = d[3], g = d[4], b = d[5], rainbow = false }
	C[d[1]] = Color3.fromRGB(d[3], d[4], d[5])
end
local selectedKey = "Main"

-- สถานะของแต่ละฟังชั่น (เก็บไว้ตอนสร้าง UI ใหม่)
local F = {
	Speed = { on = false, value = 50 },
	NoClip = { on = false },
	InfJump = { on = false },
	JumpHeight = { on = false, value = 100 },
	Fly = { on = false, value = 50 },
}

-- ตั้งค่า PVP
-- SKILLS: สกิลที่จะร่าย (element = โฟลเดอร์ใต้ ReplicatedStorage.Modules.Elements, name = ชื่อสกิล)
-- cd = เวลาที่รอให้สกิลโหลดเสร็จ (วินาที) ค่าในตัวอย่างยังไม่ได้ verify ต้องปรับให้ตรงกับเกม
local PVP_CFG = {
	HOVER_HEIGHT = 5,   -- ระยะเหนือหัวเป้าหมาย (studs)
	CYCLE_GAP = 0.15,   -- หน่วงหลังวาป ก่อนร่ายสกิล
	MAX_WAIT = 3,       -- รอสูงสุดต่อรอบ (วินาที)
	SKILLS = {
		{ element = "Oni", name = "Feral Slash", cd = 3 },
		{ element = "Oni", name = "Carnage Rush", cd = 3 },
		{ element = "Crimson", name = "Crimson Explosion", cd = 3 },
	},
}

local applied = {}      -- ฟังชั่นไหนเคยเปลี่ยนค่าไว้ เพื่อคืนค่าตอนปิด
local bindings = {}     -- อ็อบเจกต์ UI ที่ผูกกับสี {obj, prop, key}
local coreConns = {}    -- connection ระดับสคริปต์
local uiConns = {}      -- connection ของ UI ตัดตอนทุกครั้งที่สร้าง UI ใหม่
local gui = nil
local buildUI
local shutdown
local lastPage = "home"

-- สถานะ PVP (อยู่นอก UI เพื่อให้คงอยู่ตอน Reset GUI)
local pvp = {
	target = nil,       -- Player ที่เลือก
	spectating = false,
	killing = false,
	runId = 0,          -- ใช้ตัดลูปเก่าเมื่อมีการเริ่ม/หยุดใหม่
	lastCast = {},
	thumbs = {},        -- cache รูปหัว userId -> url
	msg = "",
}
local pvpUI = nil
local skillManager = nil
local refreshPlayerList   -- forward declaration

---------------------------------------------------------------
-- helper
---------------------------------------------------------------
local function new(className, props, parent)
	local obj = Instance.new(className)
	for k, v in pairs(props or {}) do
		obj[k] = v
	end
	if parent then
		obj.Parent = parent
	end
	return obj
end

local function stroke(parent, color, thick)
	return new("UIStroke", {
		Color = color,
		Thickness = thick or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function getParent()
	if typeof(gethui) == "function" then
		local ok, result = pcall(gethui)
		if ok and result then
			return result
		end
	end
	return LocalPlayer:WaitForChild("PlayerGui")
end

local function label(parent, text, color, size)
	return new("TextLabel", {
		Size = size or UDim2.new(1, 0, 0, 18),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = color or C.Text,
		Font = FONT,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, parent)
end

local function nxt(sec)
	sec.n = sec.n + 1
	return sec.n
end

local function count(t)
	local n = 0
	for _ in pairs(t) do
		n = n + 1
	end
	return n
end

-- อัปเดตสีของ UI ที่ผูกไว้ทั้งหมดตามค่า C
local function applyColors()
	for _, b in ipairs(bindings) do
		if b.obj.Parent then
			b.obj[b.prop] = C[b.key]
		end
	end
end

-- ผูก UI ที่สร้างเสร็จแล้วเข้ากับสี โดยดูจากค่าสีปัจจุบันที่ตรงกัน
local SCAN_PROPS = { "BackgroundColor3", "TextColor3", "PlaceholderColor3", "Color" }
local function rebindAll()
	table.clear(bindings)
	for _, obj in ipairs(gui:GetDescendants()) do
		for _, prop in ipairs(SCAN_PROPS) do
			local ok, val = pcall(function()
				return obj[prop]
			end)
			if ok and typeof(val) == "Color3" then
				for _, d in ipairs(COLOR_DEFS) do
					if C[d[1]] == val then
						table.insert(bindings, { obj = obj, prop = prop, key = d[1] })
						break
					end
				end
			end
		end
	end
end

-- ตั้งค่า RGB ของสี หนึ่งองค์ประกอบ
local function setComp(key, comp, v)
	COL[key][comp] = math.floor(v + 0.5)
	if not COL[key].rainbow then
		C[key] = Color3.fromRGB(COL[key].r, COL[key].g, COL[key].b)
		applyColors()
	end
end

-- ไอคอนฟันเฟือง: วงกลมตรงกลาง + ฟัน 8 อัน หมุนรอบจุดกึ่งกลาง
local function gearIcon(parent)
	local holder = new("Frame", {
		Size = UDim2.fromOffset(18, 18),
		Position = UDim2.new(0.5, -9, 0.5, -9),
		BackgroundTransparency = 1,
	}, parent)
	for i = 0, 7 do
		new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, 0),
			Size = UDim2.fromOffset(4, 18),
			Rotation = i * 45,
			BackgroundColor3 = C.Text,
			BorderSizePixel = 0,
		}, holder)
	end
	local body = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = C.Text,
		BorderSizePixel = 0,
	}, holder)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, body)
	local hole = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.fromOffset(5, 5),
		BackgroundColor3 = C.Background,
		BorderSizePixel = 0,
	}, holder)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, hole)
	return holder
end

---------------------------------------------------------------
-- กรอบหัวข้อ: ชื่อหมวดคร่อมอยู่บนเส้นขอบ
---------------------------------------------------------------
local function newSection(parent, title)
	local outer = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, parent)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, outer)

	local legendRow = new("Frame", {
		Size = UDim2.new(1, 0, 0, 8),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
		ZIndex = 2,
	}, outer)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 1, 0),
		Size = UDim2.new(0, 0, 0, 16),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = C.Background,
		BorderSizePixel = 0,
		Text = " " .. title .. " ",
		TextColor3 = C.White,
		Font = FONT,
		TextSize = 14,
		ZIndex = 2,
	}, legendRow)

	local box = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		LayoutOrder = 2,
	}, outer)
	stroke(box, C.Border)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 12),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
	}, box)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, box)

	return { frame = box, n = 0 }
end

-- คอลัมน์แบบคงที่ ไม่มีการเลื่อน
local function column(parent, xScale)
	local s = new("Frame", {
		Position = UDim2.new(xScale, 0, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, parent)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
	}, s)
	new("UIListLayout", { Padding = UDim.new(0, 14), SortOrder = Enum.SortOrder.LayoutOrder }, s)
	return s
end

---------------------------------------------------------------
-- องค์ประกอบ
---------------------------------------------------------------
local function buttonRow(sec, specs, selectedName)
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		LayoutOrder = nxt(sec),
	}, sec.frame)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 0),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)
	local n = #specs
	for i, s in ipairs(specs) do
		local b = new("TextButton", {
			Size = UDim2.new(1 / n, -4, 1, 0),
			BackgroundColor3 = C.Box,
			BorderSizePixel = 0,
			Text = s[1],
			TextColor3 = C.Text,
			Font = FONT,
			TextSize = 13,
			LayoutOrder = i,
			AutoButtonColor = true,
		}, row)
		stroke(b, C.Border)
		if s[2] then
			b.Activated:Connect(s[2])
		end
	end
end

-- ปุ่มเต็มแถวในหมวด (ใช้กับ PVP เพื่อให้เปลี่ยนข้อความได้)
local function actionButton(sec, text, onClick)
	local b = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundColor3 = C.Box,
		BorderSizePixel = 0,
		Text = text,
		TextColor3 = C.Text,
		Font = FONT,
		TextSize = 13,
		LayoutOrder = nxt(sec),
		AutoButtonColor = true,
	}, sec.frame)
	stroke(b, C.Border)
	b.Activated:Connect(onClick)
	return b
end

-- ช่องติ๊กเปิด/ปิด
local function checkbox(parent, name, order, initialOn, onToggle)
	local state = initialOn
	local row = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		LayoutOrder = order,
	}, parent)
	local box = new("Frame", {
		Size = UDim2.fromOffset(14, 14),
		Position = UDim2.new(0, 0, 0.5, -7),
		BackgroundColor3 = C.Box,
		BorderSizePixel = 0,
	}, row)
	stroke(box, C.Border)
	local mark = new("Frame", {
		Size = UDim2.new(1, -6, 1, -6),
		Position = UDim2.fromOffset(3, 3),
		BackgroundColor3 = C.Main,
		BorderSizePixel = 0,
		Visible = state,
	}, box)
	local lbl = label(row, name, nil, UDim2.new(1, -22, 1, 0))
	lbl.Position = UDim2.fromOffset(22, 0)
	row.Activated:Connect(function()
		state = not state
		mark.Visible = state
		if onToggle then
			onToggle(state)
		end
	end)
	return row
end

-- ฟังชั่นแบบเปิด/ปิด (+ ช่องพิมพ์ค่าถ้า hasValue = true)
local function feature(sec, name, key, hasValue, placeholder)
	local f = F[key]
	checkbox(sec.frame, name, nxt(sec), f.on, function(on)
		f.on = on
	end)

	if hasValue then
		local tb = new("TextBox", {
			Size = UDim2.new(1, 0, 0, 22),
			BackgroundColor3 = C.Box,
			BorderSizePixel = 0,
			Text = tostring(f.value),
			PlaceholderText = placeholder or "",
			PlaceholderColor3 = C.Text,
			TextColor3 = C.Text,
			Font = FONT,
			TextSize = 13,
			ClearTextOnFocus = false,
			TextXAlignment = Enum.TextXAlignment.Left,
			LayoutOrder = nxt(sec),
		}, sec.frame)
		new("UIPadding", { PaddingLeft = UDim.new(0, 6) }, tb)
		stroke(tb, C.Border)
		tb.FocusLost:Connect(function()
			local n = tonumber(tb.Text)
			if n then
				f.value = n
			end
			tb.Text = tostring(f.value)
		end)
	end
end

-- สไลเดอร์ลากได้ (ใช้ปรับค่า R G B)
local function slider(sec, name, minV, maxV, getV, setV)
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundTransparency = 1,
		LayoutOrder = nxt(sec),
	}, sec.frame)
	local lbl = label(row, "", nil, UDim2.new(1, 0, 0, 14))
	local bar = new("Frame", {
		Position = UDim2.new(0, 0, 0, 18),
		Size = UDim2.new(1, 0, 0, isMobile and 22 or 10),
		BackgroundColor3 = C.Box,
		BorderSizePixel = 0,
		Active = true,
	}, row)
	stroke(bar, C.Border)
	local fill = new("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = C.Main,
		BorderSizePixel = 0,
	}, bar)

	local function refresh()
		local v = getV()
		fill.Size = UDim2.new((v - minV) / (maxV - minV), 0, 1, 0)
		lbl.Text = name .. ": " .. math.floor(v + 0.5)
	end
	refresh()

	local dragging = false
	local function fromInput(input)
		local w = bar.AbsoluteSize.X
		if w <= 0 then
			return
		end
		local r = math.clamp((input.Position.X - bar.AbsolutePosition.X) / w, 0, 1)
		setV(minV + r * (maxV - minV))
		refresh()
	end

	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			fromInput(input)
		end
	end)
	table.insert(uiConns, UIS.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement) then
			fromInput(input)
		end
	end))
	table.insert(uiConns, UIS.InputEnded:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
			dragging = false
		end
	end))
end

-- ปรับค่าสีด้วยการแตะปุ่ม (ใช้ได้แน่นอนบนมือถือ ไม่ต้องลาก)
local function slider(sec, name, minV, maxV, getV, setV)
	local lbl = label(sec.frame, "", nil, UDim2.new(1, 0, 0, 18))
	lbl.LayoutOrder = nxt(sec)
	local function refresh()
		lbl.Text = name .. ": " .. math.floor(getV() + 0.5)
	end
	local function step(delta)
		setV(math.clamp(getV() + delta, minV, maxV))
		refresh()
	end
	refresh()
	buttonRow(sec, {
		{ "-10", function() step(-10) end },
		{ "-1", function() step(-1) end },
		{ "+1", function() step(1) end },
		{ "+10", function() step(10) end },
	})
end

---------------------------------------------------------------
-- PVP: helper
---------------------------------------------------------------
local function setStatus(text)
	pvp.msg = text
	if pvpUI and pvpUI.status and pvpUI.status:IsDescendantOf(game) then
		pvpUI.status.Text = text
	end
end

-- คืน Humanoid, HumanoidRootPart ถ้าตัวละครยังมีชีวิตและพร้อม
local function partsOf(char)
	if not char then
		return nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or not root or hum.Health <= 0 then
		return nil, nil
	end
	return hum, root
end

local function getSkillManager()
	if skillManager then
		return skillManager
	end
	local ok, mod = pcall(function()
		return require(game:GetService("ReplicatedStorage").Modules.Manager.SkillManager)
	end)
	if ok then
		skillManager = mod
	end
	return skillManager
end

local function setCameraSubject(hum)
	local cam = workspace.CurrentCamera
	if cam then
		cam.CameraSubject = hum
	end
end

local function thumbFor(p)
	local cached = pvp.thumbs[p.UserId]
	if cached then
		return cached
	end
	pvp.thumbs[p.UserId] = ""
	task.spawn(function()
		local ok, img = pcall(Players.GetUserThumbnailAsync, Players, p.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
		if ok and img then
			pvp.thumbs[p.UserId] = img
			refreshPlayerList()
		end
	end)
	return ""
end

local function refreshPvpButtons()
	local ui = pvpUI
	if not ui or not ui.list:IsDescendantOf(game) then
		return
	end
	ui.targetLabel.Text = "เป้าหมาย: " .. (pvp.target and pvp.target.DisplayName or "ยังไม่ได้เลือก")
	ui.specBtn.Text = pvp.spectating and "ดูจอ: เปิด (กดเพื่อปิด)" or "ดูจอ: ปิด"
	ui.killBtn.Text = pvp.killing and "ฆ่า: เปิด (กดเพื่อหยุด)" or "ฆ่า: ปิด"
end

local function stopSpectate()
	pvp.spectating = false
	local hum = partsOf(LocalPlayer.Character)
	if hum then
		setCameraSubject(hum)
	end
end

local function stopKill()
	pvp.killing = false
	pvp.runId = pvp.runId + 1
end

local function clearTarget()
	stopKill()
	if pvp.spectating then
		stopSpectate()
	end
	pvp.target = nil
	pvp.lastCast = {}
end

local function selectTarget(p)
	if pvp.target == p then
		return
	end
	stopKill()
	pvp.target = p
	pvp.lastCast = {}
	if pvp.spectating then
		local thum = partsOf(p.Character)
		if thum then
			setCameraSubject(thum)
		else
			stopSpectate()
		end
	end
	setStatus("เลือก " .. p.DisplayName)
	refreshPlayerList()
	refreshPvpButtons()
end

refreshPlayerList = function()
	local ui = pvpUI
	if not ui or not ui.list:IsDescendantOf(game) then
		return
	end
	for _, c in ipairs(ui.list:GetChildren()) do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	local order = 0
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer then
			order = order + 1
			local isSel = p == pvp.target
			local row = new("TextButton", {
				Size = UDim2.new(1, -6, 0, 36),
				BackgroundColor3 = isSel and C.Main or C.Box,
				BorderSizePixel = 0,
				Text = "",
				AutoButtonColor = true,
				LayoutOrder = order,
			}, ui.list)
			stroke(row, C.Border)
			new("ImageLabel", {
				Size = UDim2.fromOffset(28, 28),
				Position = UDim2.fromOffset(4, 4),
				BackgroundColor3 = C.Background,
				BorderSizePixel = 0,
				Image = thumbFor(p),
			}, row)
			local lbl = label(row, p.DisplayName .. "  (@" .. p.Name .. ")", nil, UDim2.new(1, -44, 1, 0))
			lbl.Position = UDim2.fromOffset(40, 0)
			lbl.TextYAlignment = Enum.TextYAlignment.Center
			row.Activated:Connect(function()
				selectTarget(p)
			end)
		end
	end
	rebindAll()
end

-- วาปไปหาเป้าหมาย (offset เทียบกับ CFrame ของเป้าหมาย)
local function warpTo(offset)
	local _, myRoot = partsOf(LocalPlayer.Character)
	local _, tRoot = partsOf(pvp.target and pvp.target.Character)
	if not myRoot or not tRoot then
		setStatus("วาปไม่ได้: ตัวเราหรือเป้าหมายยังไม่พร้อม")
		return
	end
	myRoot.AssemblyLinearVelocity = Vector3.zero
	myRoot.CFrame = tRoot.CFrame * offset
	setStatus("วาปไปหา " .. pvp.target.DisplayName)
end

local function toggleSpectate()
	if pvp.spectating then
		stopSpectate()
		setStatus("ปิดดูจอแล้ว")
	elseif not pvp.target then
		setStatus("เลือกเป้าหมายก่อน")
	else
		local thum = partsOf(pvp.target.Character)
		if thum then
			pvp.spectating = true
			setCameraSubject(thum)
			setStatus("กำลังดูจอ " .. pvp.target.DisplayName)
		else
			setStatus("เป้าหมายยังไม่มีตัวละครหรือตายแล้ว")
		end
	end
	refreshPvpButtons()
end

local function startKill()
	if not pvp.target then
		setStatus("เลือกเป้าหมายก่อน")
		return
	end
	if not getSkillManager() then
		setStatus("หา SkillManager ไม่เจอ ร่ายสกิลไม่ได้")
		return
	end

	pvp.killing = true
	pvp.runId = pvp.runId + 1
	pvp.lastCast = {}
	local myRun = pvp.runId
	setStatus("เริ่มฆ่า " .. pvp.target.DisplayName)

	task.spawn(function()
		local reason = "หยุดแล้ว"
		while pvp.killing and pvp.runId == myRun do
			local char = LocalPlayer.Character
			local sm = getSkillManager()
			local _, myRoot = partsOf(char)
			local thum, tRoot = partsOf(pvp.target and pvp.target.Character)

			if not myRoot then
				reason = "ตัวเราตายหรือยังไม่โหลด"
				break
			end
			if not thum then
				reason = "เป้าหมายตายหรือหายไป"
				break
			end

			-- วาปขึ้นเหนือหัวเป้าหมาย มองลง
			myRoot.AssemblyLinearVelocity = Vector3.zero
			myRoot.CFrame = CFrame.new(tRoot.Position + Vector3.new(0, PVP_CFG.HOVER_HEIGHT, 0)) * CFrame.Angles(math.rad(-90), 0, 0)
			task.wait(PVP_CFG.CYCLE_GAP)
			if pvp.runId ~= myRun then
				break
			end

			-- ร่ายทุกสกิลที่คูลดาวน์พร้อม
			for _, s in ipairs(PVP_CFG.SKILLS) do
				local now = os.clock()
				if now - (pvp.lastCast[s.name] or -math.huge) >= s.cd then
					pvp.lastCast[s.name] = now
					pcall(sm.PlaySkill, s.element, s.name, char)
				end
			end

			-- รอให้สกิลทั้งหมดโหลดเสร็จ (หรือครบเวลาสูงสุด) ก่อนวาปใหม่
			local deadline = os.clock() + PVP_CFG.MAX_WAIT
			while pvp.killing and pvp.runId == myRun do
				local readyAt = 0
				for _, s in ipairs(PVP_CFG.SKILLS) do
					readyAt = math.max(readyAt, (pvp.lastCast[s.name] or 0) + s.cd)
				end
				if os.clock() >= readyAt or os.clock() >= deadline then
					break
				end
				task.wait(0.1)
			end
		end

		-- จบลูปเองด้วยเหตุผล (ไม่ใช่ผู้ใช้กดหยุด) ค่อยอัปเดต UI
		if pvp.runId == myRun then
			pvp.killing = false
			setStatus(reason)
			refreshPvpButtons()
		end
	end)

	refreshPvpButtons()
end

local function toggleKill()
	if pvp.killing then
		stopKill()
		setStatus("หยุดฆ่าแล้ว")
		refreshPvpButtons()
	else
		startKill()
	end
end

-- ระหว่างดูจอ ให้กล้องตามเป้าหมาย และเลิกดูถ้าเป้าหมายหายไป
table.insert(coreConns, RunService.Heartbeat:Connect(function()
	if not pvp.spectating then
		return
	end
	local thum = partsOf(pvp.target and pvp.target.Character)
	if not thum then
		stopSpectate()
		setStatus("เป้าหมายหายไป เลิกดูจอ")
		refreshPvpButtons()
		return
	end
	local cam = workspace.CurrentCamera
	if cam and cam.CameraSubject ~= thum then
		cam.CameraSubject = thum
	end
end))

---------------------------------------------------------------
-- ระบบทำงานของฟังชั่นและสีรุ้ง (ทำงานทุกเฟรม)
---------------------------------------------------------------
table.insert(coreConns, RunService.Heartbeat:Connect(function()
	-- สีรุ้ง
	local anyRainbow = false
	for i, d in ipairs(COLOR_DEFS) do
		local key = d[1]
		if COL[key].rainbow then
			anyRainbow = true
			C[key] = Color3.fromHSV((os.clock() * 0.2 + i / #COLOR_DEFS) % 1, 1, 1)
		end
	end
	if anyRainbow then
		applyColors()
	end

	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not hum or not root then
		return
	end

	-- วิ่งเร็ว
	if F.Speed.on then
		hum.WalkSpeed = F.Speed.value
		applied.Speed = true
	elseif applied.Speed then
		hum.WalkSpeed = DEFAULT_WALKSPEED
		applied.Speed = false
	end

	-- กระโดดสูง
	if F.JumpHeight.on then
		hum.UseJumpPower = true
		hum.JumpPower = F.JumpHeight.value
		applied.JumpHeight = true
	elseif applied.JumpHeight then
		hum.JumpPower = DEFAULT_JUMPPOWER
		applied.JumpHeight = false
	end

	-- เดินทะลุ
	if F.NoClip.on then
		for _, p in ipairs(char:GetDescendants()) do
			if p:IsA("BasePart") then
				p.CanCollide = false
			end
		end
		applied.NoClip = true
	elseif applied.NoClip then
		for _, p in ipairs(char:GetDescendants()) do
			if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
				p.CanCollide = true
			end
		end
		applied.NoClip = false
	end

	-- บิน
	if F.Fly.on then
		local cam = workspace.CurrentCamera.CFrame
		local rel = cam:VectorToObjectSpace(hum.MoveDirection)
		local dir = cam.RightVector * rel.X - cam.LookVector * rel.Z
		local up = hum.Jump and Vector3.new(0, 1, 0) or Vector3.new(0, 0, 0)
		root.AssemblyLinearVelocity = (dir + up) * F.Fly.value
		applied.Fly = true
	elseif applied.Fly then
		applied.Fly = false
	end
end))

-- กระโดดไม่จำกัด
table.insert(coreConns, UIS.JumpRequest:Connect(function()
	if not F.InfJump.on then
		return
	end
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
	end
end))

---------------------------------------------------------------
-- สร้าง UI (เรียกซ้ำได้: Reset GUI / เลือกสีที่จะปรับ)
---------------------------------------------------------------
buildUI = function()
	for _, c in ipairs(uiConns) do
		c:Disconnect()
	end
	table.clear(uiConns)
	if gui then
		gui:Destroy()
	end

	gui = new("ScreenGui", {
		Name = "PepsiWorldUI",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 999,
	}, getParent())

	local main = new("Frame", {
		Name = "Main",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = isMobile and UDim2.new(0.5, 0, 0.94, 0) or UDim2.fromOffset(640, 500),
		BackgroundColor3 = C.Background,
		BorderSizePixel = 0,
		Active = true,
	}, gui)
	new("UISizeConstraint", { MinSize = Vector2.new(320, 240), MaxSize = Vector2.new(680, 900) }, main)
	stroke(main, C.Main, 2)

	---------------------------------------------------------------
	-- แถบหัวข้อ: ชื่อ | หน้าหลัก | ฟังชั่น | PVP | เฟือง
	---------------------------------------------------------------
	local header = new("Frame", {
		Size = UDim2.new(1, 0, 0, 36),
		BackgroundTransparency = 1,
	}, main)
	local tabRow = new("Frame", {
		Size = UDim2.new(1, -16, 1, 0),
		Position = UDim2.fromOffset(8, 0),
		BackgroundTransparency = 1,
	}, header)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 10),
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabRow)

	local function tabText(text, color, order, size)
		return new("TextButton", {
			Size = UDim2.new(0, 0, 1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Text = text,
			TextColor3 = color,
			Font = FONT,
			TextSize = size or 15,
			LayoutOrder = order,
			AutoButtonColor = false,
		}, tabRow)
	end

	local function underline(tab)
		return new("Frame", {
			Size = UDim2.new(1, 0, 0, 2),
			Position = UDim2.new(0, 0, 1, -2),
			BackgroundColor3 = C.Main,
			BorderSizePixel = 0,
			Visible = false,
		}, tab)
	end

	tabText(TITLE, C.Main, 1, 16)
	tabText("|", C.Text, 2, 16)
	local homeTab = tabText("หน้าหลัก", C.White, 3)
	local homeLine = underline(homeTab)
	local funcTab = tabText("ฟังชั่น", C.White, 4)
	local funcLine = underline(funcTab)
	local pvpTab = tabText("PVP", C.White, 5)
	local pvpLine = underline(pvpTab)

	local gearTab = new("TextButton", {
		Size = UDim2.fromOffset(26, 26),
		BackgroundTransparency = 1,
		Text = "",
		LayoutOrder = 6,
		AutoButtonColor = false,
	}, tabRow)
	gearIcon(gearTab)
	local gearLine = underline(gearTab)

	---------------------------------------------------------------
	-- หน้า
	---------------------------------------------------------------
	local pageArea = new("Frame", {
		Position = UDim2.fromOffset(0, 38),
		Size = UDim2.new(1, 0, 1, -38),
		BackgroundTransparency = 1,
	}, main)

	-- หน้าหลัก: หัวข้อ "พื้นฐาน"
	local pageHome = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, pageArea)
	local homeLeft = column(pageHome, 0)

	local basic = newSection(homeLeft, "พื้นฐาน")
	feature(basic, "วิ่งเร็ว", "Speed", true, "ความเร็ว")
	feature(basic, "เดินทะลุ", "NoClip")
	feature(basic, "กระโดดไม่จำกัด", "InfJump")
	feature(basic, "กระโดดสูง", "JumpHeight", true, "ค่ากระโดด")
	feature(basic, "บิน", "Fly", true, "ปรับบิน")

	-- หน้าฟังชั่น: ว่างเปล่า
	local pageFunc = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, pageArea)

	-- หน้า PVP: ซ้าย รายชื่อผู้เล่น / ขวา การกระทำ
	local pagePvp = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, pageArea)
	local pvpLeft = column(pagePvp, 0)
	local pvpRight = column(pagePvp, 0.5)

	local listSec = newSection(pvpLeft, "ผู้เล่น")
	local list = new("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, 300),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		LayoutOrder = nxt(listSec),
	}, listSec.frame)
	new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, list)

	local actSec = newSection(pvpRight, "การกระทำ")
	local targetLbl = label(actSec.frame, "", nil)
	targetLbl.LayoutOrder = nxt(actSec)
	actionButton(actSec, "วาปไปหาเป้าหมาย", function()
		warpTo(CFrame.new(0, 0, -4))
	end)
	local specBtn = actionButton(actSec, "ดูจอ: ปิด", function()
		toggleSpectate()
	end)
	local killBtn = actionButton(actSec, "ฆ่า: ปิด", function()
		toggleKill()
	end)
	local statusLbl = label(actSec.frame, pvp.msg, C.White)
	statusLbl.LayoutOrder = nxt(actSec)

	pvpUI = {
		list = list,
		targetLabel = targetLbl,
		specBtn = specBtn,
		killBtn = killBtn,
		status = statusLbl,
	}

	-- หน้าตั้งค่า (เฟือง): ซ้าย Settings / ขวา ปรับแต่งui
	local pageGear = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, pageArea)
	local gearLeft = column(pageGear, 0)
	local gearRight = column(pageGear, 0.5)

	local setSec = newSection(gearLeft, "Settings")
	buttonRow(setSec, {
		{ "Terminate GUI", function() shutdown() end },
		{ "Reset GUI", function() buildUI() end },
	})
	local keyRow = new("Frame", {
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundTransparency = 1,
		LayoutOrder = nxt(setSec),
	}, setSec.frame)
	label(keyRow, "Show/Hide Key", nil, UDim2.new(0.6, 0, 1, 0))
	local keyVal = label(keyRow, "[RShift]", nil, UDim2.new(0.4, 0, 1, 0))
	keyVal.Position = UDim2.new(0.6, 0, 0, 0)
	keyVal.TextXAlignment = Enum.TextXAlignment.Right
	label(setSec.frame, "Library Version: " .. LIB_VERSION, nil).LayoutOrder = nxt(setSec)

	-- หัวข้อ "ปรับแต่งui": เลือกสีทีละสี แล้วปรับ RGB หรือเปิดสีรุ้ง
	local customSec = newSection(gearRight, "ปรับแต่งui")

	local selDef
	for _, d in ipairs(COLOR_DEFS) do
		if d[1] == selectedKey then
			selDef = d
		end
	end
	for i = 1, #COLOR_DEFS, 2 do
		local specs = {}
		for j = i, math.min(i + 1, #COLOR_DEFS) do
			local d = COLOR_DEFS[j]
			local text = d[1] == selectedKey and ("> " .. d[2]) or d[2]
			table.insert(specs, {
				text,
				function()
					selectedKey = d[1]
					buildUI()
				end,
			})
		end
		buttonRow(customSec, specs)
	end

	local key = selectedKey
	local nameRow = new("Frame", {
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundTransparency = 1,
		LayoutOrder = nxt(customSec),
	}, customSec.frame)
	label(nameRow, selDef[2], nil, UDim2.new(1, -40, 1, 0))
	local sw = new("Frame", {
		Size = UDim2.fromOffset(34, 14),
		Position = UDim2.new(1, -34, 0.5, -7),
		BackgroundColor3 = C[key],
		BorderSizePixel = 0,
	}, nameRow)
	stroke(sw, C.Border)

	slider(customSec, "แดง", 0, 255, function()
		return COL[key].r
	end, function(v)
		setComp(key, "r", v)
	end)
	slider(customSec, "เขียว", 0, 255, function()
		return COL[key].g
	end, function(v)
		setComp(key, "g", v)
	end)
	slider(customSec, "น้ำเงิน", 0, 255, function()
		return COL[key].b
	end, function(v)
		setComp(key, "b", v)
	end)

	buttonRow(customSec, {
		{ "คืนค่าเดิม", function()
			for _, d in ipairs(COLOR_DEFS) do
				if d[1] == key then
					COL[key] = { r = d[3], g = d[4], b = d[5], rainbow = false }
				end
			end
			C[key] = Color3.fromRGB(COL[key].r, COL[key].g, COL[key].b)
			buildUI()
		end },
	})
	checkbox(customSec.frame, "สีสายรุ้ง", nxt(customSec), COL[key].rainbow, function(on)
		COL[key].rainbow = on
		if not on then
			C[key] = Color3.fromRGB(COL[key].r, COL[key].g, COL[key].b)
			applyColors()
		end
	end)

	---------------------------------------------------------------
	-- สลับหน้า
	---------------------------------------------------------------
	local pages = {
		home = { page = pageHome, tab = homeLine },
		func = { page = pageFunc, tab = funcLine },
		pvp = { page = pagePvp, tab = pvpLine },
		gear = { page = pageGear, tab = gearLine },
	}

	local function showPage(name)
		lastPage = name
		for k, p in pairs(pages) do
			local on = k == name
			p.page.Visible = on
			p.tab.Visible = on
		end
		if name == "pvp" then
			refreshPlayerList()
		end
	end
	homeTab.Activated:Connect(function() showPage("home") end)
	funcTab.Activated:Connect(function() showPage("func") end)
	pvpTab.Activated:Connect(function() showPage("pvp") end)
	gearTab.Activated:Connect(function() showPage("gear") end)

	-- ผู้เล่นเข้า/ออก อัปเดตรายชื่ออัตโนมัติ
	table.insert(uiConns, Players.PlayerAdded:Connect(function()
		refreshPlayerList()
	end))
	table.insert(uiConns, Players.PlayerRemoving:Connect(function(p)
		if pvp.target == p then
			clearTarget()
			setStatus("เป้าหมายออกจากเกม")
		end
		refreshPlayerList()
		refreshPvpButtons()
	end))

	showPage(lastPage)
	refreshPlayerList()
	refreshPvpButtons()

	-- ผูก UI กับสีหลังสร้างเสร็จ เพื่อให้เปลี่ยนสีได้ทันที
	rebindAll()
	applyColors()
end

---------------------------------------------------------------
-- ปิดสคริปต์
---------------------------------------------------------------
shutdown = function()
	stopKill()
	if pvp.spectating then
		stopSpectate()
	end
	pvpUI = nil
	for _, c in ipairs(uiConns) do
		c:Disconnect()
	end
	for _, c in ipairs(coreConns) do
		c:Disconnect()
	end
	table.clear(uiConns)
	table.clear(coreConns)
	table.clear(bindings)
	if gui then
		gui:Destroy()
		gui = nil
	end
end

---------------------------------------------------------------
-- เปิด/ปิด UI
---------------------------------------------------------------
table.insert(coreConns, UIS.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.RightShift and gui then
		gui.Enabled = not gui.Enabled
	end
end))

-- มือถือ: แตะ 3 นิ้วพร้อมกัน 2 ครั้ง
local active = {}
local peak = 0
local groupStart = 0
local groupMoved = false
local lastTriple = -math.huge

table.insert(coreConns, UIS.InputBegan:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	if next(active) == nil then
		peak = 0
		groupStart = os.clock()
		groupMoved = false
	end
	active[input] = { pos = input.Position }
	peak = math.max(peak, count(active))
end))

table.insert(coreConns, UIS.InputChanged:Connect(function(input)
	local rec = active[input]
	if rec and (input.Position - rec.pos).Magnitude > TAP_MAX_MOVE then
		groupMoved = true
	end
end))

table.insert(coreConns, UIS.InputEnded:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.Touch or not active[input] then
		return
	end
	active[input] = nil
	if next(active) ~= nil then
		return
	end
	local now = os.clock()
	if peak == 3 and not groupMoved and (now - groupStart) <= TAP_MAX_TIME then
		if now - lastTriple <= DOUBLE_TAP_GAP then
			lastTriple = -math.huge
			if gui then
				gui.Enabled = not gui.Enabled
			end
		else
			lastTriple = now
		end
	end
end))

buildUI()
