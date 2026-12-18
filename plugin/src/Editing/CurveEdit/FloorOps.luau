--!strict
-- Putting the body on the floor, and keeping a hand or foot off it.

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
local floorOf = Body.floorOf
local FRAME_SLACK = Frames.FRAME_SLACK
local hasGeometry = Body.hasGeometry
local isFinite = Need.isFinite
local milliseconds = Need.milliseconds
local needBlends = Need.needBlends
local needJoint = Need.needJoint
local needJoints = Need.needJoints
local needOneOf = Need.needOneOf
local needRange = Need.needRange
local readChannels = Frames.readChannels
local refuse = Need.refuse
local rounded = Need.rounded
local smoothstep = Frames.smoothstep
local spanOf = Frames.spanOf
local transformsAt = Frames.transformsAt
local writeFrames = Write.writeFrames
local writeTurns = Write.writeTurns

type Changed = Frames.Changed
type Context = Frames.Context

local Ops = {}

Ops.place_on_floor = {
	-- Its range may run across a looping clip's end (see Seam).
	wraps = true,

	check = function(where: string, operation: any, joints: { [string]: any })
		needRange(where, operation, true)
		if operation.mode ~= nil then
			needOneOf(where, operation.mode, "mode", Store.FLOOR_MODES)
		end
		needJoints(where, operation.parts, joints)
		needBlends(where, operation)
	end,

	apply = function(where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local joints = context.joints
		if not hasGeometry(joints, Rig.baseOrder(joints)) then
			refuse(where, "this rig's parts could not be measured, so the floor cannot be found.")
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
		local first = math.max(0, from - (operation.blend_in or 0))
		local last = math.min(duration, to + (operation.blend_out or 0))
		local rate = Store.FRAME_RATE
		local firstFrame = math.ceil(first * rate - FRAME_SLACK)
		local lastFrame = math.floor(last * rate + FRAME_SLACK)
		if lastFrame < firstFrame then
			refuse(where, "the range holds no whole frame; Studio shows a curve clip only at whole frames.")
		end
		local touch = operation.mode == "touch"
		local parts = operation.parts or Body.flooredOf(joints)
		local hips = Body.hipsOf(joints)
		local floor = floorOf(joints)
		local channels = readChannels(clip)
		local scan = { joints = joints } :: any
		local identity = Roblox.CFrame.new()
		-- The hips' position is measured in the root joint's own frame; straight up in the
		-- rig is this direction there.
		local c0 = Rig.rest(joints[hips])
		local up = c0:VectorToObjectSpace(Roblox.Vector3.new(0, 1, 0))

		local moves: { number } = {}
		local raised, lowered, moved = 0, 0, 0
		for frame = firstFrame, lastFrame do
			local time = frame / rate
			local lowest = math.huge
			for _, part in Pose.track(scan, transformsAt(channels, time, Rig.order(joints)), identity, parts) do
				lowest = math.min(lowest, part.lowest)
			end
			local move = floor - lowest
			if not touch then
				move = math.max(0, move)
			end
			if time < from - Store.TIME_TOLERANCE then
				move *= smoothstep((time - first) / math.max(from - first, 1e-6))
			elseif time > to + Store.TIME_TOLERANCE then
				move *= smoothstep((last - time) / math.max(last - to, 1e-6))
			end
			if math.abs(move) > 0.001 then
				moved += 1
			end
			raised = math.max(raised, move)
			lowered = math.max(lowered, -move)
			table.insert(moves, move)
		end
		count(changed, "frames_moved", moved)
		if moved == 0 then
			return
		end
		changed.largest_raise_studs = math.max(changed.largest_raise_studs or 0, rounded(raised, 3))
		if lowered > 0 then
			changed.largest_drop_studs = math.max(changed.largest_drop_studs or 0, rounded(lowered, 3))
		end
		local own = channels[hips] or {}
		for axis, letter in { "x", "y", "z" } do
			local share = ({ up.X, up.Y, up.Z })[axis]
			if math.abs(share) < 1e-9 then
				continue
			end
			local channel = `position.{letter}`
			local original = own[channel] or {}
			local values = {}
			for index, move in moves do
				values[index] = Store.evaluate(original, (firstFrame + index - 1) / rate) + move * share
			end
			writeFrames(clip, hips, channel, original, {
				first = firstFrame,
				last = lastFrame,
				values = values,
				duration = duration,
			}, changed)
		end
	end,
}

-- The parts clear_floor lifts by turning their own joint, carrying the parts beyond with
-- them: an upper arm turned up at the shoulder, a forearm at the elbow.
local SEGMENTS = {
	LeftUpperArm = true,
	LeftLowerArm = true,
	RightUpperArm = true,
	RightLowerArm = true,
	LeftUpperLeg = true,
	RightUpperLeg = true,
	Head = true,
	-- R6: each limb is one part on one joint.
	["Left Arm"] = true,
	["Right Arm"] = true,
	["Left Leg"] = true,
	["Right Leg"] = true,
}

-- The least turn that most raises a point, at its joint: about the level line square to the
-- way it points from the joint, so it swings straight up. Straight below the joint, it
-- swings forward.
local function liftAxis(pivot: Vector3, point: Vector3): Vector3
	local axis = (point - pivot):Cross(Roblox.Vector3.new(0, 1, 0))
	if axis.Magnitude < 1e-3 then
		return Roblox.Vector3.new(1, 0, 0)
	end
	return axis.Unit
end

-- Lifts one part, turning its own joint, at every frame of a span where it is nearer the
-- floor than allowed.
local function clearSegment(clip: Instance, operation: any, context: Context, changed: Changed, span: any)
	local joints = context.joints
	local name = operation.part
	local parentName = Rig.parent(name, joints) :: string
	local c0, c1 = Rig.rest(joints[name])
	local size = joints[name].part1.Size
	local channels = readChannels(clip)
	local scan = { joints = joints } :: any
	local identity = Roblox.CFrame.new()
	local lowestAllowed = floorOf(joints) + (operation.clearance or 0.05)
	local rate = Store.FRAME_RATE
	local turns: { CFrame } = {}
	local lifted, highest, missed, largestTurn = 0, 0, 0, 0
	local previousAxis: Vector3? = nil
	for frame = span.first, span.last do
		local index = frame - span.first + 1
		local time = frame / rate
		local transforms = transformsAt(channels, time, Rig.order(joints))
		local placed = Pose.place(scan, transforms, identity)
		local parent = placed[parentName] or identity
		local transform = transforms[name]
		local part = placed[name]
		local lowest, corner = Pose.lowestOf(part, size, joints[name].sharp)
		local short = (lowestAllowed - lowest) * span.weight(time)
		turns[index] = transform
		if short <= 0.0005 then
			continue
		end
		local target = lowest + short
		local pivot = (parent * c0 * Roblox.CFrame.new(transform.Position)).Position
		-- Turned up about a level axis, in either direction: across the line from the joint to
		-- the lowest corner, which lifts that corner most directly, or to the part's middle,
		-- which swings the part up as a whole when the corner's way is blocked.
		local function turned(axis: Vector3, angle: number): CFrame
			return Roblox.CFrame.new(pivot)
				* Roblox.CFrame.fromAxisAngle(axis, angle)
				* Roblox.CFrame.new(-pivot)
				* part
		end
		local function height(axis: Vector3, angle: number): number
			return (Pose.lowestOf(turned(axis, angle), size, joints[name].sharp))
		end
		local toCorner, toMiddle = liftAxis(pivot, corner), liftAxis(pivot, part.Position)
		local candidates = { toCorner, -toCorner }
		if math.abs(toMiddle:Dot(toCorner)) < 0.999 then
			table.insert(candidates, toMiddle)
			table.insert(candidates, -toMiddle)
		end
		-- For each, the first turn, in steps of two degrees up to a half turn, that lifts it
		-- enough, then narrowed down; the highest reached when none does.
		local step = math.rad(2)
		local reaching: { { axis: Vector3, angle: number } } = {}
		local best: { axis: Vector3, angle: number, height: number } = { axis = toCorner, angle = 0, height = lowest }
		for _, axis in candidates do
			local found: number? = nil
			for count = 1, 90 do
				local angle = count * step
				local reached = height(axis, angle)
				if reached >= target then
					found = angle
					break
				end
				if reached > best.height then
					best = { axis = axis, angle = angle, height = reached }
				end
			end
			if found then
				local low, high = found - step, found
				for _ = 1, 24 do
					local middle = (low + high) / 2
					if height(axis, middle) >= target then
						high = middle
					else
						low = middle
					end
				end
				table.insert(reaching, { axis = axis, angle = high })
			end
		end
		-- The least turn, but the way the frame before turned while that way still reaches:
		-- where the part lies nearly level, which way is least can change from frame to
		-- frame, and the part would swing over to the other side.
		local chosen: { axis: Vector3, angle: number }? = nil
		for _, option in reaching do
			local sameWay = previousAxis == nil or option.axis:Dot(previousAxis :: Vector3) > 0
			if sameWay and (chosen == nil or option.angle < (chosen :: any).angle) then
				chosen = option
			end
		end
		if not chosen then
			for _, option in reaching do
				if chosen == nil or option.angle < (chosen :: any).angle then
					chosen = option
				end
			end
		end
		local axis, angle = best.axis, best.angle
		if chosen then
			axis, angle = chosen.axis, chosen.angle
		else
			missed += 1
		end
		if angle <= 0 then
			continue
		end
		previousAxis = axis
		turns[index] = c0:Inverse() * parent:Inverse() * turned(axis, angle) * c1
		lifted += 1
		highest = math.max(highest, height(axis, angle) - lowest)
		largestTurn = math.max(largestTurn, angle)
	end
	count(changed, "frames_lifted", lifted)
	-- A frame no turn lifts far enough is counted even where no turn lifts it at all.
	if missed > 0 then
		count(changed, "frames_out_of_reach", missed)
	end
	if lifted == 0 then
		return
	end
	writeTurns(clip, name, channels[name] or {}, span.first, span.last, turns, Store.duration(clip), changed, true)
	changed.largest_lift_studs = math.max(changed.largest_lift_studs or 0, rounded(highest, 3))
	changed.largest_lift_degrees = math.max(changed.largest_lift_degrees or 0, rounded(math.deg(largestTurn), 1))
end

Ops.clear_floor = {
	-- Its range may run across a looping clip's end (see Seam).
	wraps = true,

	check = function(where: string, operation: any, joints: { [string]: any })
		local part = operation.part
		local chain = if type(part) == "string" and not joints.Torso then Limb.CHAINS[part] else nil
		if chain then
			for _, name in chain :: { string } do
				needJoint(where, name, joints)
			end
		elseif type(part) == "string" and SEGMENTS[part] then
			needJoint(where, part, joints)
		else
			refuse(
				where,
				if joints.Torso
					then "part must be an arm or a leg (Left Arm, Right Arm, Left Leg, Right Leg) or the head."
					else "part must be a hand or foot (LeftFoot, RightFoot, LeftHand, RightHand), an arm's upper or lower part, an upper leg, or the head."
			)
		end
		needRange(where, operation, true)
		local clearance = operation.clearance
		if clearance ~= nil and (not isFinite(clearance) or clearance < 0 or clearance > 2) then
			refuse(where, "clearance must be from 0 to 2 studs.")
		end
		needBlends(where, operation)
	end,

	apply = function(where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local joints = context.joints
		if not hasGeometry(joints, Rig.baseOrder(joints)) then
			refuse(where, "this rig's parts could not be measured, so the floor cannot be found.")
		end
		local span = spanOf(where, clip, operation)
		if SEGMENTS[operation.part] then
			clearSegment(clip, operation, context, changed, span)
			return
		end
		local chain = Limb.CHAINS[operation.part]
		local limb = { joints[chain[1]], joints[chain[2]], joints[chain[3]] }
		local channels = readChannels(clip)
		local scan = { joints = joints } :: any
		local identity = Roblox.CFrame.new()
		local lowestAllowed = floorOf(joints) + (operation.clearance or 0.05)
		local rate = Store.FRAME_RATE
		local turns: { [string]: { CFrame } } = { [chain[1]] = {}, [chain[2]] = {}, [chain[3]] = {} }
		local lifted, highest, missed = 0, 0, 0
		for frame = span.first, span.last do
			local index = frame - span.first + 1
			local time = frame / rate
			local transforms = transformsAt(channels, time, Rig.order(joints))
			local placed = Pose.place(scan, transforms, identity)
			local current = { transforms[chain[1]], transforms[chain[2]], transforms[chain[3]] }
			local lowest = Pose.track(scan, transforms, identity, { chain[3] })[chain[3]].lowest
			-- How far short of the clearance it is, eased over the blends.
			local short = (lowestAllowed - lowest) * span.weight(time)
			local result = current
			if short > 0.0005 then
				-- Straight up by that much, turned as it is.
				local tip = Roblox.CFrame.new(0, short, 0) * placed[chain[3]]
				local solution = Limb.solve({
					parent = placed[Rig.parent(chain[1], joints) :: string],
					joints = limb,
					current = current,
					pivot = Limb.pivotOf(limb[3], tip),
					tip = tip,
					bend = Limb.BEND[operation.part],
				})
				result = solution.transforms
				lifted += 1
				highest = math.max(highest, short)
				if solution.beyond then
					missed += 1
				end
			end
			for position, joint in chain do
				turns[joint][index] = result[position]
			end
		end
		count(changed, "frames_lifted", lifted)
		if lifted == 0 then
			return
		end
		for _, joint in chain do
			writeTurns(
				clip,
				joint,
				channels[joint] or {},
				span.first,
				span.last,
				turns[joint],
				Store.duration(clip),
				changed,
				true
			)
		end
		changed.largest_lift_studs = math.max(changed.largest_lift_studs or 0, rounded(highest, 3))
		if missed > 0 then
			count(changed, "frames_out_of_reach", missed)
		end
	end,
}

return Ops
