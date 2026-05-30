local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local CELL = 4
local GRID_COLS = 20
local GRID_ROWS = 20
local ORIGIN_X = -38
local ORIGIN_Z = -38
local PART_Y = 3
local MOVE_SPEED = 2
local APPLE_COUNT = 3
local SEGMENT_H = 2
local APPLE_H = 2
local MOVE_INTERVAL = 1 / MOVE_SPEED
local BODY_COLORS = {
	BrickColor.new("Bright blue"),
	BrickColor.new("Bright red"),
}
local function gridToWorld(col, row)
	return Vector3.new(
		ORIGIN_X + row * CELL + CELL / 2, -- row drives X so that A/D move left/right on screen
		PART_Y,
		ORIGIN_Z + col * CELL + CELL / 2 -- col drives Z so that W/S move up/down on screen
	)
end
local function inBounds(col, row)
	return col >= 0 and col < GRID_COLS and row >= 0 and row < GRID_ROWS
end
local camera = Workspace.CurrentCamera
camera.CameraType = Enum.CameraType.Scriptable
local mapCentre = Vector3.new(
	ORIGIN_X + (GRID_COLS * CELL) / 2,
	0,
	ORIGIN_Z + (GRID_ROWS * CELL) / 2
)
camera.CFrame = CFrame.new(mapCentre + Vector3.new(0, 75, 0), mapCentre)
RunService.RenderStepped:Connect(function() -- re-lock every frame so nothing can override the camera
	camera.CFrame = CFrame.new(mapCentre + Vector3.new(0, 75, 0), mapCentre)
end)
local localPlayer = Players.LocalPlayer
local function hideCharacter(char)
	for _, p in ipairs(char:GetChildren()) do
		if p:IsA("BasePart") then
			p.Transparency = 1
			p.CanCollide = false
		end
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = 0
		hum.JumpPower = 0
	end
end
localPlayer.CharacterAdded:Connect(hideCharacter)
if localPlayer.Character then -- handle the case where the character already exists before this script runs
	hideCharacter(localPlayer.Character)
end
local function makeSegment(col, row, colorIndex)
	local p = Instance.new("Part")
	p.Size = Vector3.new(CELL - 0.2, SEGMENT_H, CELL - 0.2)
	p.Anchored = true
	p.CanCollide = false
	p.BrickColor = BODY_COLORS[((colorIndex - 1) % #BODY_COLORS) + 1] -- wrap the index so colours cycle: blue, red, blue, red...
	p.Material = Enum.Material.SmoothPlastic
	p.CastShadow = false
	p.Position = gridToWorld(col, row)
	p.Parent = Workspace
	return p
end
local function makeApple(col, row)
	local p = Instance.new("Part")
	p.Size = Vector3.new(CELL * 0.6, APPLE_H, CELL * 0.6)
	p.Shape = Enum.PartType.Ball
	p.Anchored = true
	p.CanCollide = false
	p.BrickColor = BrickColor.new("Bright green")
	p.Material = Enum.Material.Neon
	p.CastShadow = false
	p.Position = gridToWorld(col, row) + Vector3.new(0, 0.5, 0)
	p.Parent = Workspace
	return p
end
local head = Workspace:WaitForChild("SnakeHead")
local eatSound = SoundService:WaitForChild("EatSound")
local startCol = math.floor(GRID_COLS / 2)
local startRow = math.floor(GRID_ROWS / 2)
head.Size = Vector3.new(CELL - 0.2, SEGMENT_H, CELL - 0.2)
head.Anchored = true
head.CanCollide = false
head.CastShadow = false
head.Position = gridToWorld(startCol, startRow)
local snake = { -- ordered list; index 1 is always the head, each entry stores col/row and its Part
	{ col = startCol, row = startRow, part = nil }, -- head entry uses the `head` Part directly, not stored here
	{ col = startCol, row = startRow - 1, part = makeSegment(startCol, startRow - 1, 1) }, -- first body segment starts one row behind
}
local direction = { dc = 1, dr = 0 } -- the direction that was actually used on the last move tick
local nextDirection = { dc = 1, dr = 0 } -- the direction queued by player input, applied on the next tick
local apples = {}
local gameOver = false
local moveTimer = 0
local function bodySet() -- builds a lookup set of every occupied body cell (excludes the head)
	local s = {}
	for i = 2, #snake do
		s[snake[i].col .. "," .. snake[i].row] = true
	end
	return s
end
local function spawnApples()
	local occupied = bodySet()
	occupied[snake[1].col .. "," .. snake[1].row] = true -- also block the head cell
	for _, a in ipairs(apples) do
		occupied[a.col .. "," .. a.row] = true -- block cells that already have an apple
	end
	local free = {}
	for c = 0, GRID_COLS - 1 do
		for r = 0, GRID_ROWS - 1 do
			if not occupied[c .. "," .. r] then
				table.insert(free, { c, r })
			end
		end
	end
	local needed = APPLE_COUNT - #apples -- only spawn as many as are missing, not always 3
	for i = 1, needed do
		if #free == 0 then break end
		local idx = math.random(1, #free)
		local cell = table.remove(free, idx) -- remove the chosen cell so it can't be picked again this spawn pass
		local a = { col = cell[1], row = cell[2], part = makeApple(cell[1], cell[2]) }
		table.insert(apples, a)
		occupied[cell[1] .. "," .. cell[2]] = true
	end
end
local DIR_UP    = { dc =  0, dr =  1 }
local DIR_DOWN  = { dc =  0, dr = -1 }
local DIR_LEFT  = { dc = -1, dr =  0 }
local DIR_RIGHT = { dc =  1, dr =  0 }
local KEY_MAP = {
	[Enum.KeyCode.W]     = DIR_UP,
	[Enum.KeyCode.Up]    = DIR_UP,
	[Enum.KeyCode.S]     = DIR_DOWN,
	[Enum.KeyCode.Down]  = DIR_DOWN,
	[Enum.KeyCode.A]     = DIR_LEFT,
	[Enum.KeyCode.Left]  = DIR_LEFT,
	[Enum.KeyCode.D]     = DIR_RIGHT,
	[Enum.KeyCode.Right] = DIR_RIGHT,
}
local function restartGame() -- wipe all state and rebuild the snake and apples from scratch
	for i = 2, #snake do
		snake[i].part:Destroy()
	end
	for _, a in ipairs(apples) do
		a.part:Destroy()
	end
	snake = {
		{ col = startCol, row = startRow, part = nil },
		{ col = startCol, row = startRow - 1, part = makeSegment(startCol, startRow - 1, 1) },
	}
	apples = {}
	direction = { dc = 1, dr = 0 }
	nextDirection = { dc = 1, dr = 0 }
	gameOver = false
	moveTimer = 0
	head.Position = gridToWorld(startCol, startRow)
	local gui = localPlayer:WaitForChild("PlayerGui"):FindFirstChild("GameOverGui")
	if gui then gui:Destroy() end
	spawnApples()
end
UserInputService.InputBegan:Connect(function(input, gpe)
	if gpe then return end
	if input.KeyCode == Enum.KeyCode.R and gameOver then
		restartGame()
		return
	end
	local d = KEY_MAP[input.KeyCode]
	if not d then return end
	local ref = nextDirection -- compare against the queued direction, not the committed one, to block rapid double-reversal
	if d.dc ~= -ref.dc or d.dr ~= -ref.dr then -- prevent the snake reversing directly into itself
		nextDirection = d
	end
end)
local tweenInfo = TweenInfo.new(MOVE_INTERVAL * 0.85, Enum.EasingStyle.Linear) -- 85% of the interval so parts finish arriving just before the next step fires
local function tweenPart(part, targetPos)
	TweenService:Create(part, tweenInfo, { Position = targetPos }):Play()
end
local function doMove()
	direction = nextDirection -- commit the queued input direction for this tick
	local headCol = snake[1].col + direction.dc
	local headRow = snake[1].row + direction.dr
	if not inBounds(headCol, headRow) then
		gameOver = true
		return
	end
	local body = {}
	for i = 2, #snake - 1 do -- exclude the tail since it vacates this tick; build set before any grow so no ghost entries
		body[snake[i].col .. "," .. snake[i].row] = true
	end
	if body[headCol .. "," .. headRow] then
		gameOver = true
		return
	end
	local ateApple = false
	local appleIndex = nil
	for i, a in ipairs(apples) do
		if a.col == headCol and a.row == headRow then
			ateApple = true
			appleIndex = i
			break
		end
	end
	if ateApple then
		local tail = snake[#snake]
		local newIdx = #snake -- colour index equals current length so it continues the alternating sequence
		local seg = makeSegment(tail.col, tail.row, newIdx)
		table.insert(snake, { col = tail.col, row = tail.row, part = seg }) -- new segment spawns at the tail's current position before the shift
	end
	for i = #snake, 2, -1 do -- each segment inherits the position of the one ahead; this is what makes the body follow the head
		snake[i].col = snake[i - 1].col
		snake[i].row = snake[i - 1].row
	end
	snake[1].col = headCol -- update head to its new grid position after the shift
	snake[1].row = headRow
	tweenPart(head, gridToWorld(headCol, headRow))
	for i = 2, #snake do
		tweenPart(snake[i].part, gridToWorld(snake[i].col, snake[i].row))
	end
	if ateApple then
		local eaten = table.remove(apples, appleIndex)
		eaten.part:Destroy()
		eatSound:Play()
		if #apples == 0 then -- only respawn once all apples are gone, not after each individual one
			spawnApples()
		end
	end
end
local function showGameOver()
	local sg = Instance.new("ScreenGui")
	sg.ResetOnSpawn = false
	sg.Name = "GameOverGui"
	local frame = Instance.new("Frame", sg)
	frame.Size = UDim2.new(0.4, 0, 0.2, 0)
	frame.Position = UDim2.new(0.3, 0, 0.4, 0)
	frame.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	frame.BorderSizePixel = 0
	local label = Instance.new("TextLabel", frame)
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Text = "GAME OVER\nPress R to restart"
	label.TextColor3 = Color3.fromRGB(255, 80, 80)
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextXAlignment = Enum.TextXAlignment.Center
	local player = Players.LocalPlayer
	sg.Parent = player:WaitForChild("PlayerGui")
end
math.randomseed(tick())
spawnApples()
RunService.Heartbeat:Connect(function(dt)
	if gameOver then return end
	moveTimer = moveTimer + dt
	if moveTimer >= MOVE_INTERVAL then
		moveTimer = moveTimer - MOVE_INTERVAL -- subtract rather than reset so leftover time carries into the next tick
		doMove()
		if gameOver then
			showGameOver()
		end
	end
end)