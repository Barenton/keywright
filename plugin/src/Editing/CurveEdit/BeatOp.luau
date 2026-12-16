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
local FEET = { "LeftFoot", "RightFoot" }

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
	-- Keep the original Euler values, including complete turns. An unkeyed channel
	-- on the scratch clip is already at rest.
	for _, joint in Rig.R15_ORDER do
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
		local transforms = Frames.transformsAt(channels, time)
		local placed = Pose.place({ joints = context.joints } :: any, transforms, Roblox.CFrame.new())
		local foot = placed[operation.support_foot].Position
		local offset = foot - placed.LowerTorso.Position
		local shift = Roblox.Vector3.new(offset.X, 0, offset.Z) * (operation.support_weight or 1)
		local parent = placed.LowerTorso + shift
		local drop = 0
		for _, name in FEET do
			local chain = Limb.CHAINS[name]
			local joints = { context.joints[chain[1]], context.joints[chain[2]], context.joints[chain[3]] }
			local current = { transforms[chain[1]], transforms[chain[2]], transforms[chain[3]] }
			drop = math.max(drop, Limb.dropToReach(parent, joints, current, placed[name]))
		end
		local rootC0 = Rig.rest(context.joints.LowerTorso)
		local hips = transforms.LowerTorso.Position + rootC0:VectorToObjectSpace(shift - Roblox.Vector3.new(0, drop, 0))
		KeyOps.set_key.apply(
			where,
			pose,
			{ joint = "LowerTorso", time = 0, position = { hips.X, hips.Y, hips.Z } },
			context,
			solved
		)
		writeJoint("LowerTorso", "position")
		for _, name in FEET do
			local here = placed[name].Position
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
		local frame = operation.frame
		local last = Store.MAX_TIME * Store.FRAME_RATE
		if frame ~= nil and (not Need.isFinite(frame) or frame % 1 ~= 0 or frame < 0 or frame > last) then
			Need.refuse(where, `frame must be a whole number from 0 to {last}.`)
		end
		if operation.support_foot ~= nil then
			Need.needOneOf(where, operation.support_foot, "support_foot", { "LeftFoot", "RightFoot" })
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
			Need.needOneOf(where, reach.hand, "reach.hand", { "LeftHand", "RightHand" })
			Need.needVector(where, reach.position, "reach.position", Store.MAX_POSITION)
		end
		Need.needVector(where, operation.look_at, "look_at", Store.MAX_POSITION)
		if not (operation.support_foot or operation.reach or operation.look_at) then
			Need.refuse(where, "give support_foot, reach or look_at.")
		end
		if not Body.hasGeometry(joints, Rig.R15_ORDER) then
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
