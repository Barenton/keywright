--!strict
-- Still poses in a separate Studio window. Only the driven parts are drawn.
-- The window has no access to the scene camera and sends no pixels to the relay.

local Rig = require("../Rigs/Rig")
local Pose = require("../Rigs/Pose")

local StudioView = {}
local owner: Plugin? = nil
local window: DockWidgetPluginGui? = nil
local generation = 0
local title = "Keywright Poses"

local directions: { [string]: Vector3 } = {
	front = Vector3.new(0, 0, -1),
	back = Vector3.zAxis,
	right = Vector3.xAxis,
	left = -Vector3.xAxis,
	top = Vector3.yAxis,
	three_quarter = Vector3.new(0.6, 0.45, -1).Unit,
}

function StudioView.valid(name: any): boolean
	return type(name) == "string" and directions[name] ~= nil
end

function StudioView.bind(plugin: Plugin)
	owner = plugin
end

function StudioView.clear()
	generation += 1
	if window then
		window.Enabled = false
		window:ClearAllChildren()
	end
end

local function panel(): DockWidgetPluginGui
	if not window then
		local gui = (owner :: Plugin):CreateDockWidgetPluginGuiAsync(
			"KeywrightPoses",
			DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Float, false, true, 720, 400, 240, 160)
		)
		gui.Title = title
		gui:BindToClose(StudioView.clear)
		window = gui
	end
	return window :: DockWidgetPluginGui
end

-- Keep meshes and surface details. Never parent a rig's scripts, sounds, constraints
-- or UI into the widget, even for a single frame.
local function still(world: WorldModel, scan: Rig.Scan, parts: { Pose.Part })
	for _, part in parts do
		local copy = scan.joints[part.name].part1:Clone()
		for _, child in copy:GetDescendants() do
			if not (child:IsA("DataModelMesh") or child:IsA("Decal") or child:IsA("SurfaceAppearance")) then
				child:Destroy()
			end
		end
		for _, item in copy:GetDescendants() do
			for _, tag in item:GetTags() do
				item:RemoveTag(tag)
			end
		end
		for _, tag in copy:GetTags() do
			copy:RemoveTag(tag)
		end
		copy.Anchored = true
		copy.CFrame = CFrame.new(table.unpack(part.cframe))
		copy.Parent = world
	end
end

local function tile(
	parent: Frame,
	columns: number,
	rows: number,
	column: number,
	row: number,
	label: string
): ViewportFrame
	local cell = Instance.new("Frame")
	cell.BorderSizePixel = 0
	cell.BackgroundColor3 = Color3.fromRGB(29, 32, 39)
	cell.Position = UDim2.fromScale((column - 1) / columns, (row - 1) / rows)
	cell.Size = UDim2.new(1 / columns, -1, 1 / rows, -1)
	cell.Parent = parent
	local viewport = Instance.new("ViewportFrame")
	viewport.Ambient = Color3.fromRGB(155, 162, 174)
	viewport.LightColor = Color3.fromRGB(238, 232, 222)
	viewport.LightDirection = Vector3.new(-1, -2, 1)
	viewport.Size = UDim2.new(1, 0, 1, -24)
	viewport.BackgroundTransparency = 1
	viewport.Parent = cell
	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.new(1, 0, 0, 24)
	text.Position = UDim2.new(0, 0, 1, -24)
	text.Font = Enum.Font.BuilderSansMedium
	text.TextColor3 = if row == 1 then Color3.fromRGB(155, 210, 255) else Color3.fromRGB(255, 198, 134)
	text.TextTruncate = Enum.TextTruncate.AtEnd
	text.Text = label
	text.TextSize = 14
	text.Parent = cell
	return viewport
end

local function draw(scan: Rig.Scan, response: any, view: string, current: () -> boolean)
	local at = generation
	local gui = panel()
	if at ~= generation or not current() then
		error("stale")
	end
	local board = Instance.new("Frame")
	board.BackgroundColor3 = Color3.fromRGB(56, 61, 71)
	board.Size = UDim2.fromScale(1, 1)
	board.Parent = gui
	local pose = response.pose
	local frames = pose.frames or { pose.parts }
	local rows = if pose.compare then 2 else 1
	local direction = directions[view]
	local basis = CFrame.lookAt(Vector3.zero, -direction, if view == "top" then -Vector3.zAxis else Vector3.yAxis)
	local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
	local cells = {}
	for row = 1, rows do
		for i, parts in (if row == 1 then frames else pose.compare) do
			local time = if response.frames then response.frames[i].time else response.time
			if row == 2 then
				time = response.compared.differences[i].other_time or time
			end
			local name = if row == 1 then response.clip_id .. " · " .. response.revision else response.compared.name
			local viewport = tile(board, #frames, rows, i, row, string.format("%.3f s   %s", time, name))
			table.insert(cells, viewport)
			local world = Instance.new("WorldModel")
			world.Parent = viewport
			still(world, scan, parts)
			for _, part in parts do
				local cf = basis:ToObjectSpace(CFrame.new(table.unpack(part.cframe)))
				local half = Vector3.new(table.unpack(part.size)) * 0.5
				local extent = cf.XVector:Abs() * half.X + cf.YVector:Abs() * half.Y + cf.ZVector:Abs() * half.Z
				low, high = low:Min(cf.Position - extent), high:Max(cf.Position + extent)
			end
		end
	end
	-- All tiles use the same camera, even when comparing two revisions.
	local centre, half = basis * ((low + high) * 0.5), (high - low) * 0.5
	for _, viewport in cells do
		local camera = Instance.new("Camera")
		camera.FieldOfView = 28
		camera.Parent = viewport
		viewport.CurrentCamera = camera
		local function fit()
			local pixels = viewport.AbsoluteSize
			local radius = math.max(half.Y, half.X * pixels.Y / math.max(1, pixels.X))
			local distance = half.Z + math.max(1, 1.09 * radius / math.tan(math.rad(14)))
			camera.CFrame = CFrame.new(centre + direction * distance) * basis
		end
		viewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		fit()
	end
	gui.Enabled = true
end

function StudioView.show(scan: Rig.Scan, response: any, view: string, current: () -> boolean)
	StudioView.clear()
	local ok = pcall(draw, scan, response, view, current)
	if not ok then
		StudioView.clear()
		return {
			status = "unavailable",
			reason = "Studio could not show these poses. Use render for a schematic preview.",
		}
	end
	return { status = "shown", window = title, view = view }
end

return StudioView
