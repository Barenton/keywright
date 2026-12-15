--!strict
-- Atomic edit batches on a working copy.
--
-- A batch is checked, then tried on a scratch copy of the clip, and only then applied to
-- the clip itself, inside one undo recording. So a batch that cannot be done in full is
-- refused before anything is written, whatever the reason: a malformed operation, or one
-- that does not fit the clip as the operations before it leave it. Should the real
-- application fail all the same, its recording is cancelled, which Studio was seen to
-- revert.
--
-- What each operation does is in Operations.

local RunService = game:GetService("RunService")

local Clips = require("../Storage/Clips")
local Curves = require("./Curves")
local Errors = require("../Core/Errors")
local Operations = require("./Operations")
local Recording = require("./Recording")
local Rig = require("../Rigs/Rig")

local Edit = {}

Edit.MAX_OPERATIONS = Operations.MAX_OPERATIONS
Edit.MAX_TIME = Operations.MAX_TIME
Edit.MAX_POSITION = Operations.MAX_POSITION
Edit.MAX_KEYFRAMES = Operations.MAX_KEYFRAMES

-- Test hook: when set, called inside the undo recording before each operation is applied,
-- with the number of that operation. Nothing in the plugin sets it; a test build does, to
-- make a batch fail or stop partway.
Edit.fault = nil :: ((working: Clips.Working, index: number) -> ())?

-- `sample` gives the pose a clip has at a time, for the joints named, as the engine
-- plays it. It is needed only for a keyframe that is to hold the current pose.
export type Sample = (sequence: Instance, time: number, joints: { string }) -> { [string]: CFrame }

export type References = { clips: { [string]: Instance }, pinPoses: Curves.PinPoses }

function Edit.apply(
	working: Clips.Working,
	joints: { [string]: Rig.Joint },
	expectedRevision: any,
	operations: any,
	sample: Sample?,
	resolve: () -> References
): any
	if not RunService:IsEdit() then
		Errors.throw("STUDIO_NOT_IN_EDIT_MODE", "Studio is running a playtest.", "Stop the playtest and try again.")
	end
	local current = Clips.revisionOf(working)
	if expectedRevision ~= current then
		Errors.throw(
			"REVISION_CONFLICT",
			`Expected revision {tostring(expectedRevision)}, but the clip is at {current}.`,
			"Read the clip again and reapply the change to the current revision."
		)
	end
	if working.instance:IsA("CurveAnimation") then
		Curves.check(operations, joints)
		local references = resolve()
		-- Studio may start playing or the working copy may change as a reference loads.
		if not RunService:IsEdit() then
			Errors.throw("STUDIO_NOT_IN_EDIT_MODE", "Studio started a playtest while loading a reference pose.")
		end
		if Clips.get(working.id) ~= working or Clips.revisionOf(working) ~= current then
			Errors.throw("REVISION_CONFLICT", "The clip changed while its references were being sampled.")
		end
		return Edit.applyCurves(working, joints, operations, references)
	end
	Operations.check(operations, joints)
	local held: { [number]: { [string]: CFrame } } = {}
	local context: Operations.Context = { joints = joints, source = working.source, held = held }

	-- The whole batch, on a copy nobody else can see. Anything that would fail fails here.
	-- A keyframe that is to hold the current pose is sampled here too, from the copy as
	-- the operations before it have left it, and the real run uses what was sampled.
	local trial = working.instance:Clone()
	local tried, problem = pcall(Operations.run, trial, operations, context, function(index)
		local operation = operations[index]
		if operation.type == "add_keyframe" and operation.hold == true then
			if not sample then
				Errors.throw(
					"PREVIEW_UNAVAILABLE",
					"This clip cannot be sampled here, so no keyframe can hold its pose."
				)
			end
			held[index] = (sample :: Sample)(trial, operation.time, Operations.animated(trial))
		end
	end)
	trial:Destroy()
	if not tried then
		error(problem, 0)
	end
	-- Clips.revisionOf is read again: sampling waits, and the clip could have changed.
	if Clips.revisionOf(working) ~= current then
		Errors.throw(
			"REVISION_CONFLICT",
			"The clip changed while its pose was being sampled.",
			"Read the clip again and reapply the change to the current revision."
		)
	end
	context.holds = {}

	local recording = Recording.begin("KeywrightEdit", "Keywright edit")
	local changed: Operations.Changed = {}
	Clips.mutate(working, function()
		changed = Operations.run(working.instance, operations, context, function(index)
			if Edit.fault then
				Edit.fault(working, index)
			end
		end)
	end, function(ok)
		Recording.finish(recording, ok)
	end)

	Edit.noteOperations(working, operations)
	local holds = context.holds :: { any }
	return {
		revision = Clips.revisionOf(working),
		changed = changed,
		-- For each keyframe that holds the pose: how many joints it keyed, and any whose
		-- motion around it changed because their easing is not straight or stepped.
		held = if #holds > 0 then holds else nil,
	}
end

-- Records on the working copy's last edit how many of each operation it was made of, for
-- the live view to show.
function Edit.noteOperations(working: Clips.Working, operations: any)
	local edited = working.lastEdit
	if not edited or edited.revision ~= working.revision or type(operations) ~= "table" then
		return
	end
	local counts: { [string]: number } = {}
	for _, operation in operations do
		if type(operation) == "table" and type(operation.type) == "string" then
			counts[operation.type] = (counts[operation.type] or 0) + 1
		end
	end
	edited.operations = counts
end

-- The same, for a clip made of curves: its own operations, tried on a copy first, then
-- applied in one undo recording.
function Edit.applyCurves(
	working: Clips.Working,
	joints: { [string]: Rig.Joint },
	operations: any,
	references: References
): any
	local context: Curves.Context = {
		joints = joints,
		source = working.source,
		clips = references.clips,
		pinPoses = references.pinPoses,
	}
	local trial = working.instance:Clone()
	local tried, problem = pcall(Curves.run, trial, operations, context)
	trial:Destroy()
	if not tried then
		error(problem, 0)
	end
	local recording = Recording.begin("KeywrightEdit", "Keywright edit")
	local changed: Curves.Changed = {}
	Clips.mutate(working, function()
		changed = Curves.run(working.instance, operations, context, function(index)
			if Edit.fault then
				Edit.fault(working, index)
			end
		end)
	end, function(ok)
		Recording.finish(recording, ok)
	end)
	Edit.noteOperations(working, operations)
	return { revision = Clips.revisionOf(working), changed = changed }
end

return Edit
