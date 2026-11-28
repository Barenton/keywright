--!strict
-- The live view: a visible copy of a rig beside it in the viewport, playing the working copy
-- an agent changed most recently, on a loop, and reloading it whenever it changes, so that
-- a person can watch the agent's work from any camera angle as it happens.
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

type State = {
	stopped: boolean,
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
	copy:PivotTo(model:GetPivot() * CFrame.new(Live.OFFSET, 0, 0))
	copy.Parent = workspace
	live.clone = copy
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

-- Starts the view. `models` gives each rig by its id; `report` is told what is playing.
function Live.start(models: { [string]: Model }, report: (Status) -> ())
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
	}
	current = live
	live.heartbeat = RunService.Heartbeat:Connect(function(delta: number)
		local handle = live.handle
		if not handle or live.reloading or live.stopped then
			return
		end
		local started = os.clock()
		Sampler.engine().step(handle.animator, delta)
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
	removeClone(live)
end

return Live
