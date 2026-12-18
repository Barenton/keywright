--!strict
-- Moving a hand or foot off its own path for a few frames, by an offset that eases in and
-- out: a kicking foot lifted at the chamber, a punch carried a little higher. Unlike pin,
-- which holds the part at one point, the part keeps travelling along its own motion,
-- moved by the offset, so a fast limb is not dragged back toward where a pin held it.

local Frames = require("./Frames")
local Body = require("./Body")
local Limb = require("../../Rigs/Limb")
local Need = require("./Need")
local Pose = require("../../Rigs/Pose")
local Rig = require("../../Rigs/Rig")
local Roblox = require("../../Core/Roblox")
local Store = require("./Store")
local Write = require("./Write")

local count = Frames.count
local FRAME_SLACK = Frames.FRAME_SLACK
local hasGeometry = Body.hasGeometry
local isFinite = Need.isFinite
local milliseconds = Need.milliseconds
local needBlends = Need.needBlends
local needJoint = Need.needJoint
local needOneOf = Need.needOneOf
local needRange = Need.needRange
local readChannels = Frames.readChannels
local refuse = Need.refuse
local rounded = Need.rounded
local smoothstep = Frames.smoothstep
local transformsAt = Frames.transformsAt
local writeTurns = Write.writeTurns

type Changed = Frames.Changed
type Context = Frames.Context

local Ops = {}

Ops.nudge = {
	-- Its range may run across a looping clip's end (see Seam).
	wraps = true,

	check = function(where: string, operation: any, joints: { [string]: any })
		local chain = if type(operation.part) == "string" then Limb.CHAINS[operation.part] else nil
		if not chain or (#chain == 1) ~= (joints.Torso ~= nil) then
			refuse(
				where,
				if joints.Torso
					then "part must be Left Arm, Right Arm, Left Leg or Right Leg."
					else "part must be LeftFoot, RightFoot, LeftHand or RightHand."
			)
		end
		if joints.Torso and operation.soft ~= nil then
			refuse(where, "soft is not for an R6 limb, which is one rigid part turned at the hip or shoulder.")
		end
		for _, name in chain :: { string } do
			needJoint(where, name, joints)
		end
		needRange(where, operation, true)
		if operation.offset == nil then
			refuse(where, "offset must be three numbers: studs toward the rig's right, up, and toward its back.")
		end
		Need.needVector(where, operation.offset, "offset", Store.MAX_POSITION)
		Need.needVector(where, operation.offset_to, "offset_to", Store.MAX_POSITION)
		if operation.hold ~= nil then
			needOneOf(where, operation.hold, "hold", Store.HOLDS)
		end
		local soft = operation.soft
		if soft ~= nil and (not isFinite(soft) or soft < 0 or soft > 0.5) then
			refuse(where, "soft must be from 0 to 0.5.")
		end
		needBlends(where, operation)
	end,

	apply = function(where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local chain = Limb.CHAINS[operation.part]
		local joints = context.joints
		if not hasGeometry(joints, chain) then
			refuse(where, "this rig's limb could not be measured, so nothing can be moved on it.")
		end
		local duration = Store.duration(clip)
		if operation.time_to > duration + Store.TIME_TOLERANCE then
			refuse(
				where,
				`the clip ends at {milliseconds(duration)} seconds, before time_to.`,
				"Key the clip out to its full length first."
			)
		end
		local from, to = operation.time_from, operation.time_to
		local start = Roblox.Vector3.new(operation.offset[1], operation.offset[2], operation.offset[3])
		local ending = operation.offset_to
		local finish = if ending then Roblox.Vector3.new(ending[1], ending[2], ending[3]) else start
		if ending and Frames.near(from, to) then
			refuse(where, "offset_to needs a range with two distinct times.")
		end
		if (clip :: any).Loop and Frames.near(from, 0) and Frames.near(to, duration) and start ~= finish then
			refuse(where, "The start and end of a loop share one pose. Use the same offset or shorten the range.")
		end
		local first = math.max(0, from - (operation.blend_in or 0))
		local last = math.min(duration, to + (operation.blend_out or 0))
		local rate = Store.FRAME_RATE
		local firstFrame = math.ceil(first * rate - FRAME_SLACK)
		local lastFrame = math.floor(last * rate + FRAME_SLACK)
		if lastFrame < firstFrame then
			refuse(where, "the range holds no whole frame; Studio shows a curve clip only at whole frames.")
		end

		-- Everything is worked out from the clip as it is, before anything is written.
		local channels = readChannels(clip)
		local scan = { joints = joints } :: any
		local identity = Roblox.CFrame.new()
		local limb = Limb.pick(joints, chain)
		local tipName = chain[#chain]
		-- full: the part is moved without turning, as a point dragged along its trail.
		-- position: only where it is moves, and it turns with the limb.
		local full = (operation.hold or "full") == "full"

		local frames: { { CFrame } } = {}
		local missed, worst, softened, largest, along = 0, 0, 0, 0, 0
		-- A rigid R6 limb turns at one joint, so its end stays its length from it: it goes to
		-- the nearest point it can, and the rest of an offset, along the limb, is said apart.
		local rigid = #limb == 1
		local missedFrom, missedTo = math.huge, -math.huge
		local far, near = 0, 0
		for frame = firstFrame, lastFrame do
			local time = frame / rate
			local transforms = transformsAt(channels, time, Rig.order(joints))
			local current = Limb.pick(transforms, chain)
			-- Blend from rest to the first offset and from the last back to rest.
			-- Between them a linear change adds a constant velocity to the part.
			local weight = 1
			if time < from - Store.TIME_TOLERANCE then
				weight = smoothstep((time - first) / math.max(from - first, 1e-6))
			elseif time > to + Store.TIME_TOLERANCE then
				weight = smoothstep((last - time) / math.max(last - to, 1e-6))
			end
			if weight <= 0 then
				table.insert(frames, current)
				continue
			end
			local placed = Pose.place(scan, transforms, identity)
			-- Where the part's own motion has it now, moved by its share of the offset.
			local shift = if ending then start:Lerp(finish, math.clamp((time - from) / (to - from), 0, 1)) else start
			local tip = Roblox.CFrame.new(shift * weight) * placed[tipName]
			local solution = Limb.solve({
				parent = placed[Rig.parent(chain[1], joints) :: string],
				joints = limb,
				current = current,
				pivot = Limb.pivotOf(limb[#limb], tip),
				tip = if full then tip else nil,
				bend = Limb.BEND[operation.part],
				-- Eased in with the offset, so a limb near full stretch doesn't jump on the
				-- first frame of the blend.
				soft = if operation.soft then operation.soft * weight else nil,
			})
			largest = math.max(largest, shift.Magnitude * weight)
			if rigid then
				along = math.max(along, solution.miss)
			elseif not solution.beyond and solution.miss > 0.001 then
				-- Short of the point only because the reach was softened.
				softened = math.max(softened, solution.miss)
			elseif solution.miss > 0.001 then
				missed += 1
				worst = math.max(worst, solution.miss)
				missedFrom = math.min(missedFrom, time)
				missedTo = math.max(missedTo, time)
				if solution.short == "near" then
					near += 1
				else
					far += 1
				end
			end
			table.insert(frames, solution.transforms)
		end

		-- The three joints' rotation keys in the range are replaced by one key a frame.
		for index, joint in chain do
			local turns = {}
			for frame, entry in frames do
				turns[frame] = entry[index]
			end
			writeTurns(clip, joint, channels[joint] or {}, firstFrame, lastFrame, turns, duration, changed, false)
		end
		count(changed, "frames_nudged", #frames)
		changed.largest_nudge_studs = math.max(changed.largest_nudge_studs or 0, rounded(largest, 3))
		if along > 0.001 then
			changed.largest_along_limb_studs = math.max(changed.largest_along_limb_studs or 0, rounded(along, 3))
		end
		if softened > 0 then
			changed.largest_soft_studs = math.max(changed.largest_soft_studs or 0, rounded(softened, 3))
		end
		if missed > 0 then
			Frames.missed(changed, where, operation.part, missed, worst, missedFrom, missedTo, far, near)
		end
	end,
}

return Ops
