--!strict
-- The live view: a copy of a rig playing the working copy an agent changed most recently,
-- on a loop, and reloading it whenever it changes, so that a person can watch the agent's
-- work as it happens. It is shown in the panel, in a ViewportFrame with a camera of its
-- own that the person turns and zooms, or beside the rig in the place itself.
--
-- It is played as previews are, on a copy of the rig made for it, by the engine's own
-- animation system, stepped every frame through the copy's own Animator. The rig itself is
-- only read; the copy is never saved with the place and is removed when the view stops.
--
-- This is the first version, for trying in Studio: it reports how long each reload takes
-- and what each frame costs, so that whether it is smooth enough can be measured.

local RunService = game:GetService("RunService")

local Clips = require("../Storage/Clips")
local Preview = require("./Preview")
local Rig = require("../Rigs/Rig")
local Sampler = require("./Sampler")

local Live = {}

-- The name of the copy, so that it is told apart from the rig and from preview copies.
Live.NAME = "Keywright live view"
-- How far to the rig's right the copy stands, in studs.
Live.OFFSET = 6
-- Seconds between looks at whether the clip to show has changed.
Live.POLL = 0.25
-- The panel's floor: lines this many studs apart, out to this far from the rig either way.
Live.GRID_SPACING = 2
Live.GRID_REACH = 40

export type Status = {
	-- What is playing: the working copy and its revision, or nil while there is none.
	clip: string?,
	revision: string?,
	-- How long the last reload took, from asking for the clip to its playing.
	reloadMs: number?,
	-- The average cost of one frame's step, in milliseconds.
	stepMs: number?,
	problem: string?,
}

-- The views the camera can be set to: its turn about the vertical and its tilt, in degrees.
-- A rig faces along its own negative Z, so its right side is seen from positive X.
Live.VIEWS = {
	side = { yaw = 90, pitch = 5 },
	front = { yaw = 0, pitch = 5 },
	three_quarter = { yaw = 35, pitch = 15 },
}

type State = {
	stopped: boolean,
	-- In the panel: the ViewportFrame, the world inside it and its camera, and how the
	-- camera is turned. Nil when shown beside the rig.
	viewport: ViewportFrame?,
	world: WorldModel?,
	camera: Camera?,
	yaw: number,
	pitch: number,
	distance: number,
	inputs: { RBXScriptConnection },
	detector: UIDragDetector?,
	-- The part the panel's camera follows, and where the copy's middle sits from it at
	-- rest, so that a clip that travels stays in view without the camera bobbing.
	hips: BasePart?,
	lift: number,
	-- In the panel, the floor under the copy: a grid that moves only by whole cells, so
	-- that it seems to go on for ever and stays still while the copy crosses it.
	grid: Model?,
	gridCell: Vector2?,
	start: Model?,
	report: (Status) -> (),
	models: { [string]: Model },
	clone: Model?,
	rigId: string?,
	animator: any,
	handle: Sampler.Handle?,
	workingId: string?,
	revision: string?,
	reloadMs: number?,
	steps: number,
	stepTotal: number,
	heartbeat: RBXScriptConnection?,
	reloading: boolean,
}

local current: State? = nil

function Live.running(): boolean
	return current ~= nil
end

local function status(live: State, problem: string?)
	local working = if live.workingId then Clips.find(live.workingId) else nil
	live.report({
		clip = if working then working.instance.Name else nil,
		revision = live.revision,
		reloadMs = live.reloadMs,
		stepMs = if live.steps > 0 then live.stepTotal / live.steps * 1000 else nil,
		problem = problem,
	})
end

local function removeClone(live: State)
	if live.handle then
		Sampler.close(live.handle)
		live.handle = nil
	end
	if live.clone then
		pcall(function()
			(live.clone :: Model):Destroy()
		end)
		live.clone = nil
		live.rigId = nil
	end
end

-- Puts the panel's camera where its turn, tilt and distance say, looking at the copy's
-- middle.
local function aim(live: State)
	local camera, clone = live.camera, live.clone
	if not camera or not clone then
		return
	end
	local middle = clone:GetBoundingBox().Position
	if live.hips then
		local at = live.hips.Position
		middle = Vector3.new(at.X, live.lift, at.Z)
		local grid = live.grid
		if grid then
			local spacing = Live.GRID_SPACING
			local cell = Vector2.new(math.round(at.X / spacing), math.round(at.Z / spacing))
			if cell ~= live.gridCell then
				live.gridCell = cell
				local base = grid:GetAttribute("Floor") :: number
				grid:PivotTo(CFrame.new(cell.X * spacing, base, cell.Y * spacing))
			end
		end
	end
	-- A positive tilt raises the camera above the copy's middle, looking down at it.
	local turn = CFrame.Angles(0, math.rad(live.yaw), 0) * CFrame.Angles(math.rad(live.pitch), 0, 0)
	camera.CFrame = CFrame.lookAt(middle + turn:VectorToWorldSpace(Vector3.new(0, 0, -live.distance)), middle)
end

local function floorPart(name: string, size: Vector3, at: Vector3, colour: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Color = colour
	part.Size = size
	part.Position = at
	part.Parent = parent
	return part
end

-- The panel's floor at the height of the copy's lowest point at rest: a grid, so that a clip
-- that travels is seen to move although the camera follows it, and a mark where it starts.
local function makeFloor(live: State, floor: number)
	local viewport = live.viewport :: ViewportFrame
	local grid = Instance.new("Model")
	grid.Name = "Keywright live view floor"
	grid.Archivable = false
	local reach, spacing = Live.GRID_REACH, Live.GRID_SPACING
	local thin = 0.04
	-- Built around the origin, its top surface at height 0, and pivoted there.
	floorPart(
		"Plate",
		Vector3.new(reach * 2, 0.2, reach * 2),
		Vector3.new(0, -0.1, 0),
		Color3.fromRGB(92, 96, 104),
		grid
	)
	local line = Color3.fromRGB(140, 146, 156)
	for step = -reach / spacing, reach / spacing do
		local along = step * spacing
		floorPart("Line", Vector3.new(thin, 0.02, reach * 2), Vector3.new(along, 0.01, 0), line, grid)
		floorPart("Line", Vector3.new(reach * 2, 0.02, thin), Vector3.new(0, 0.01, along), line, grid)
	end
	grid.WorldPivot = CFrame.new()
	grid:SetAttribute("Floor", floor)
	grid:PivotTo(CFrame.new(0, floor, 0))
	grid.Parent = viewport
	live.grid = grid
	live.gridCell = Vector2.zero
	-- Where the clip starts, which stays put: a ring of four bars around the copy's feet.
	local start = Instance.new("Model")
	start.Name = "Keywright live view start"
	start.Archivable = false
	local mark = Color3.fromRGB(230, 170, 60)
	for _, side in { Vector3.new(0, 0, -1), Vector3.new(0, 0, 1), Vector3.new(-1, 0, 0), Vector3.new(1, 0, 0) } do
		local size = if side.X == 0 then Vector3.new(2.2, 0.03, 0.12) else Vector3.new(0.12, 0.03, 2.2)
		floorPart("Start", size, Vector3.new(side.X * 1.1, floor + 0.025, side.Z * 1.1), mark, start)
	end
	start.Parent = viewport
	live.start = start
end

local function removeFloor(live: State)
	for _, made in { live.grid, live.start } :: { Instance? } do
		if made then
			pcall(function()
				(made :: Instance):Destroy()
			end)
		end
	end
	live.grid, live.start, live.gridCell = nil, nil, nil
end

-- A copy of the rig, beside it, visible but impossible to select, hit or save.
local function makeClone(live: State, model: Model): boolean
	local copy = model:Clone()
	if not copy then
		return false
	end
	copy.Archivable = false
	copy.Name = Live.NAME
	Preview.sanitize(copy)
	local humanoid = copy:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		copy:Destroy()
		return false
	end
	local animator = Instance.new("Animator")
	animator.Parent = humanoid
	Preview.show(copy)
	if live.world then
		-- In the panel: at the middle of its own small world, the camera framing it.
		copy:PivotTo(CFrame.new())
		copy.Parent = live.world
		live.clone = copy
		local hips = copy:FindFirstChild("LowerTorso")
		live.hips = if hips and hips:IsA("BasePart") then hips else nil
		live.lift = copy:GetBoundingBox().Position.Y
		local size = copy:GetExtentsSize()
		-- Another rig may stand at another height, so the floor is made afresh for each.
		removeFloor(live)
		makeFloor(live, live.lift - size.Y / 2)
		live.distance = math.max(size.X, size.Y, size.Z) * 1.6
		aim(live)
	else
		copy:PivotTo(model:GetPivot() * CFrame.new(Live.OFFSET, 0, 0))
		copy.Parent = workspace
		live.clone = copy
	end
	live.animator = animator
	return true
end

-- Plays the working copy's current revision on the copy, carrying on from the same moment.
local function reload(live: State, working: Clips.Working)
	local model = live.models[working.rigId]
	if not model or model.Parent == nil then
		status(live, "the rig this clip is for is no longer there")
		return
	end
	local at = 0
	if live.handle and live.handle.track then
		at = (live.handle.track :: any).TimePosition
	end
	if live.rigId ~= working.rigId then
		removeClone(live)
		if not makeClone(live, model) then
			status(live, "the rig could not be copied")
			return
		end
		live.rigId = working.rigId
	elseif live.handle then
		Sampler.close(live.handle)
		live.handle = nil
	end
	local started = os.clock()
	local revision = Clips.revisionOf(working)
	local scan = Rig.scan(live.clone :: Model)
	local ok, handle = pcall(Sampler.open, live.clone :: Model, scan.joints, working.instance)
	if live.stopped then
		if ok then
			Sampler.close(handle)
		end
		return
	end
	if not ok then
		status(live, tostring((handle :: any).message or handle))
		return
	end
	live.handle = handle
	local track: any = handle.track
	-- Every clip loops here, so that a move can be watched again and again.
	track.Looped = true
	track.TimePosition = if handle.duration > 0 then at % handle.duration else 0
	track:AdjustSpeed(1)
	live.workingId = working.id
	live.revision = revision
	live.reloadMs = (os.clock() - started) * 1000
	live.steps, live.stepTotal = 0, 0
	status(live)
end

-- Keeps the view on the working copy changed most recently, at its latest revision.
local function watch(live: State)
	while not live.stopped do
		local latest = Clips.latest()
		if latest and (latest.id ~= live.workingId or Clips.revisionOf(latest) ~= live.revision) then
			live.reloading = true
			reload(live, latest)
			live.reloading = false
		elseif not latest and live.workingId == nil then
			status(live)
		end
		task.wait(Live.POLL)
	end
end

-- Lets the person turn the panel's camera by dragging and zoom it with the wheel. The drag
-- is a UIDragDetector, which follows a drag past the panel's edge and always sees it end;
-- set not to move the viewport (CustomOffset), it only reports where the pointer is.
local function steer(live: State, viewport: ViewportFrame)
	local detector = Instance.new("UIDragDetector")
	detector.DragStyle = Enum.UIDragDetectorDragStyle.TranslatePlane
	detector.ResponseStyle = Enum.UIDragDetectorResponseStyle.CustomOffset
	detector.Parent = viewport
	live.detector = detector
	local last = Vector2.zero
	table.insert(
		live.inputs,
		detector.DragStart:Connect(function(position: Vector2)
			last = position
		end)
	)
	table.insert(
		live.inputs,
		detector.DragContinue:Connect(function(position: Vector2)
			local moved = position - last
			last = position
			live.yaw -= moved.X * 0.5
			live.pitch = math.clamp(live.pitch + moved.Y * 0.5, -80, 80)
			aim(live)
		end)
	)
	-- The wheel is no drag: it zooms through the viewport's own input.
	table.insert(
		live.inputs,
		viewport.InputChanged:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.MouseWheel then
				live.distance = math.clamp(live.distance * (1 - input.Position.Z * 0.1), 2, 200)
				aim(live)
			end
		end)
	)
end

-- Sets the panel's camera to one of Live.VIEWS.
function Live.view(name: string)
	local live = current
	local set = (Live.VIEWS :: any)[name]
	if live and set then
		live.yaw, live.pitch = set.yaw, set.pitch
		aim(live)
	end
end

-- Starts the view. `models` gives each rig by its id; `report` is told what is playing.
-- With `viewport`, the copy plays inside it, in the panel; without, beside the rig.
function Live.start(models: { [string]: Model }, report: (Status) -> (), viewport: ViewportFrame?)
	if current then
		return
	end
	local live: State = {
		stopped = false,
		report = report,
		models = models,
		animator = nil,
		steps = 0,
		stepTotal = 0,
		reloading = false,
		viewport = viewport,
		yaw = Live.VIEWS.side.yaw,
		pitch = Live.VIEWS.side.pitch,
		distance = 10,
		inputs = {},
		lift = 0,
	}
	if viewport then
		local world = Instance.new("WorldModel")
		world.Parent = viewport
		local camera = Instance.new("Camera")
		camera.FieldOfView = 40
		camera.Parent = viewport
		viewport.CurrentCamera = camera
		live.world, live.camera = world, camera
		steer(live, viewport)
	end
	current = live
	live.heartbeat = RunService.Heartbeat:Connect(function(delta: number)
		local handle = live.handle
		if not handle or live.reloading or live.stopped then
			return
		end
		local started = os.clock()
		Sampler.engine().step(handle.animator, delta)
		-- In the panel, the camera follows the clip across the floor.
		if live.camera then
			aim(live)
		end
		live.steps += 1
		live.stepTotal += os.clock() - started
		-- Now and then, what a frame costs on average.
		if live.steps % 120 == 0 then
			status(live)
		end
	end)
	status(live)
	task.spawn(watch, live)
end

-- Stops the view and removes the copy.
function Live.stop()
	local live = current
	if not live then
		return
	end
	current = nil
	live.stopped = true
	if live.heartbeat then
		live.heartbeat:Disconnect()
	end
	for _, input in live.inputs do
		input:Disconnect()
	end
	removeClone(live)
	removeFloor(live)
	for _, made in { live.world, live.camera, live.detector } :: { Instance? } do
		if made then
			pcall(function()
				(made :: Instance):Destroy()
			end)
		end
	end
	if live.viewport then
		(live.viewport :: any).CurrentCamera = nil
	end
end

return Live
