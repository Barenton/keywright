--!strict
-- Block a pose on a named frame. Pin and aim solve a single sampled pose. Copying
-- it back as keys lets the surrounding poses ease into it the way hand-set keys do.

local AimOp = require("./AimOp")
local Body = require("./Body")
local ClipOps = require("./ClipOps")
local Frames = require("./Frames")
local KeyOps = require("./KeyOps")
local Limb = require("../../Rigs/Limb")
local Need = require("./Need")
local PinOp = require("./PinOp")
local Pose = require("../../Rigs/Pose")
local Rig = require("../../Rigs/Rig")
local Roblox = require("../../Core/Roblox")
local Store = require("./Store")
local Write = require("./Write")

local Ops = {}
local R15_FEET = { "LeftFoot", "RightFoot" }
-- On R6 a leg stands on its end and an arm reaches with it.
local R6_FEET = { "Left Leg", "Right Leg" }
local R15_HANDS = { "LeftHand", "RightHand" }
local R6_HANDS = { "Left Arm", "Right Arm" }

-- An R6 torso moved across by `shift`, over rigid legs whose ends stay where they are. A
-- rigid leg cannot shorten, so the torso cannot just move across: it tilts about the line
-- from front to back and rises or sinks until each hip is its leg's length from the leg's
-- end. An R6 hip is at the torso's outer edge, outside its leg's end, so moving over a leg
-- takes that hip further across from it: that side drops and the other rises. Nil when no
-- tilt within 40 degrees does that.
local function tiltedOnLegs(
	joints: { [string]: any },
	transforms: { [string]: CFrame },
	placed: { [string]: CFrame },
	shift: Vector3
): CFrame?
	local CFrame = Roblox.CFrame
	local moved = placed.Torso + shift
	local middle = moved.Position
	local legs = {}
	for _, name in R6_FEET do
		local joint = joints[name]
		local far = Limb.endOf(joint)
		if not far then
			return nil
		end
		table.insert(legs, {
			offset = Rig.rest(joint) * CFrame.new(transforms[name].Position),
			point = placed[name]:PointToWorldSpace(far),
			length = Limb.fullest({ joint }, { transforms[name] }),
		})
	end
	local function tilted(angle: number): CFrame
		return CFrame.new(middle) * CFrame.Angles(0, 0, angle) * CFrame.new(-middle) * moved
	end
	-- How far the torso tilted by this angle must sink for one leg to reach, or nil.
	local function sink(angle: number, leg: any): number?
		local hip = (tilted(angle) * leg.offset).Position
		local across = Roblox.Vector3.new(hip.X - leg.point.X, 0, hip.Z - leg.point.Z).Magnitude
		if across > leg.length then
			return nil
		end
		return hip.Y - leg.point.Y - math.sqrt(leg.length * leg.length - across * across)
	end
	local function gap(angle: number): number?
		local a, b = sink(angle, legs[1]), sink(angle, legs[2])
		return if a and b then a - b else nil
	end
	local low, high = -math.rad(40), math.rad(40)
	local gapLow, gapHigh = gap(low), gap(high)
	if not gapLow or not gapHigh or (gapLow > 0) == (gapHigh > 0) then
		return nil
	end
	for _ = 1, 60 do
		local mid = (low + high) / 2
		local here = gap(mid)
		if not here then
			return nil
		end
		if (here > 0) == (gapLow > 0) then
			low, gapLow = mid, here
		else
			high = mid
		end
	end
	local angle = (low + high) / 2
	local drop = sink(angle, legs[1])
	if not drop then
		return nil
	end
	return CFrame.new(0, -drop, 0) * tilted(angle)
end

local function beatFrame(where: string, clip: Instance, name: string, frame: number?): (number, boolean)
	local child = clip:FindFirstChild(name)
	if name == Rig.ROOT or (child and not child:IsA("MarkerCurve")) then
		Need.refuse(where, `"{name}" is a clip folder or other content. Choose a different marker name.`)
	end
	local markers: { Store.Marker } = if child then Store.currentBackend().markers(child) else {}
	if frame ~= nil then
		for _, marker in markers do
			if Frames.near(marker.time, frame / Store.FRAME_RATE) then
				return frame, true
			end
		end
		return frame, false
	end
	if #markers ~= 1 then
		Need.refuse(where, `Found {#markers} markers named "{name}". Give the frame to pose.`)
	end
	local time = markers[1].time
	local found = math.round(time * Store.FRAME_RATE)
	if found < 0 or found > Store.MAX_TIME * Store.FRAME_RATE or not Frames.near(time, found / Store.FRAME_RATE) then
		Need.refuse(where, `The marker "{name}" is outside the supported whole frames. Give the frame to pose.`)
	end
	return found, true
end

local function block(
	where: string,
	clip: Instance,
	pose: Instance,
	operation: any,
	time: number,
	context: Frames.Context,
	changed: Frames.Changed
)
	local channels = Frames.readChannels(clip)
	local order = Rig.order(context.joints)
	local hipsName = Body.hipsOf(context.joints)
	local feet = if context.joints.Torso then R6_FEET else R15_FEET
	-- Where a limb is held: the foot or hand's middle, or an R6 limb's end.
	local function heldPoint(placed: { [string]: CFrame }, name: string): Vector3
		local far = Limb.endOf(context.joints[name])
		return if far then placed[name]:PointToWorldSpace(far) else placed[name].Position
	end
	-- Keep the original Euler values, including complete turns. An unkeyed channel
	-- on the scratch clip is already at rest.
	for _, joint in order do
		local own = channels[joint]
		if own then
			for _, channel in Store.CHANNELS do
				local value = if own[channel] then Store.evaluate(own[channel], time) else 0
				if value ~= 0 then
					Store.setKeys(Store.channel(pose, joint, channel, true) :: Instance, {
						{ time = 0, value = value, interpolation = "Linear" },
					})
				end
			end
		end
	end

	local solved: Frames.Changed = {}
	local function writeJoint(joint: string, kind: string)
		-- Each solved channel has one key at time zero on the scratch clip.
		for _, axis in { "x", "y", "z" } do
			local channel = `{kind}.{axis}`
			local source = Store.channel(pose, joint, channel, false) :: Instance
			local dest = Store.channel(clip, joint, channel, true) :: Instance
			Write.putKey(dest, time, Store.keys(source)[1].value, nil, changed)
		end
	end
	local function hold(part: string, position: { number })
		PinOp.pin.apply(where, pose, {
			part = part,
			position = position,
			time_from = 0,
			time_to = 0,
		}, context, solved)
		for _, joint in Limb.CHAINS[part] do
			writeJoint(joint, "rotation")
		end
	end

	if operation.support_foot then
		local transforms = Frames.transformsAt(channels, time, order)
		local placed = Pose.place({ joints = context.joints } :: any, transforms, Roblox.CFrame.new())
		local foot = heldPoint(placed, operation.support_foot)
		local offset = foot - placed[hipsName].Position
		local shift = Roblox.Vector3.new(offset.X, 0, offset.Z) * (operation.support_weight or 1)
		local rootC0, rootC1 = Rig.rest(context.joints[hipsName])
		local torso = if context.joints.Torso then tiltedOnLegs(context.joints, transforms, placed, shift) else nil
		if torso then
			-- The torso's new place, as its joint's transform under the root part.
			local transform = rootC0:Inverse() * torso * rootC1
			local x, y, z = transform:ToEulerAnglesXYZ()
			KeyOps.set_key.apply(where, pose, {
				joint = hipsName,
				time = 0,
				position = { transform.X, transform.Y, transform.Z },
				rotation = { math.deg(x), math.deg(y), math.deg(z) },
			}, context, solved)
			writeJoint(hipsName, "position")
			writeJoint(hipsName, "rotation")
		else
			local parent = placed[hipsName] + shift
			local drop = 0
			for _, name in feet do
				local chain = Limb.CHAINS[name]
				drop = math.max(
					drop,
					Limb.dropToReach(
						parent,
						Limb.pick(context.joints, chain),
						Limb.pick(transforms, chain),
						placed[name]
					)
				)
			end
			local hips = transforms[hipsName].Position
				+ rootC0:VectorToObjectSpace(shift - Roblox.Vector3.new(0, drop, 0))
			KeyOps.set_key.apply(
				where,
				pose,
				{ joint = hipsName, time = 0, position = { hips.X, hips.Y, hips.Z } },
				context,
				solved
			)
			writeJoint(hipsName, "position")
		end
		for _, name in feet do
			local here = heldPoint(placed, name)
			hold(name, { here.X, here.Y, here.Z })
		end
	end
	if operation.reach then
		hold(operation.reach.hand, operation.reach.position)
	end
	if operation.look_at then
		AimOp.aim.apply(
			where,
			pose,
			{ joint = "Head", target = operation.look_at, time_from = 0, time_to = 0 },
			context,
			solved
		)
		writeJoint("Head", "rotation")
	end
	for _, miss in solved.out_of_reach_by_operation or {} do
		Frames.missed(
			changed,
			where,
			miss.part,
			1,
			miss.largest_miss_studs,
			time,
			time,
			if miss.cause == "too_far" then 1 else 0,
			if miss.cause == "too_near" then 1 else 0
		)
	end
end

Ops.pose_beat = {
	check = function(where: string, operation: any, joints: { [string]: any })
		Need.needText(where, operation.name, "name", Store.MAX_NAME)
		if operation.frame ~= nil then
			Need.needFrame(where, operation.frame)
		end
		if operation.support_foot ~= nil then
			Need.needOneOf(where, operation.support_foot, "support_foot", if joints.Torso then R6_FEET else R15_FEET)
		end
		local weight = operation.support_weight
		if weight ~= nil then
			if not operation.support_foot then
				Need.refuse(where, "support_weight needs a support_foot.")
			end
			if not Need.isFinite(weight) or weight < 0 or weight > 1 then
				Need.refuse(where, "support_weight must be from 0 to 1.")
			end
		end
		if operation.reach ~= nil then
			local reach = operation.reach
			if type(reach) ~= "table" or reach.position == nil then
				Need.refuse(where, "reach needs a hand and its target position.")
			end
			Need.needOneOf(where, reach.hand, "reach.hand", if joints.Torso then R6_HANDS else R15_HANDS)
			Need.needVector(where, reach.position, "reach.position", Store.MAX_POSITION)
		end
		Need.needVector(where, operation.look_at, "look_at", Store.MAX_POSITION)
		if not (operation.support_foot or operation.reach or operation.look_at) then
			Need.refuse(where, "give support_foot, reach or look_at.")
		end
		if not Body.hasGeometry(joints, Rig.baseOrder(joints)) then
			Need.refuse(where, "this rig's joints could not be measured to pose its body.")
		end
	end,

	apply = function(where: string, clip: Instance, operation: any, context: Frames.Context, changed: Frames.Changed)
		local frame, hasMarker = beatFrame(where, clip, operation.name, operation.frame)
		local time = frame / Store.FRAME_RATE
		local pose = Roblox.Instance.new("CurveAnimation")
		local ok, problem = pcall(block, where, clip, pose, operation, time, context, changed)
		pose:Destroy()
		if not ok then
			error(problem, 0)
		end
		if not hasMarker then
			ClipOps.set_marker.apply(where, clip, { name = operation.name, time = time }, context, changed)
		end
		local beats = changed.posed_beats or {}
		table.insert(beats, { name = operation.name, frame = frame })
		changed.posed_beats = beats
	end,
}

return Ops
