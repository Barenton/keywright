--!strict
-- Holding a hand or foot in place, on a moving floor, against another part, or rolling.

local ArmSupport = require("./ArmSupport")
local Frames = require("./Frames")
local Body = require("./Body")
local Limb = require("../../Rigs/Limb")
local Need = require("./Need")
local PinBlend = require("./PinBlend")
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
local needOneOf = Need.needOneOf
local needRange = Need.needRange
local needTime = Need.needTime
local needVector = Need.needVector
local readChannels = Frames.readChannels
local refuse = Need.refuse
local rounded = Need.rounded
local smoothstep = Frames.smoothstep
local pick = Limb.pick
local transformsAt = Frames.transformsAt
local writeFrames = Write.writeFrames
local writeTurns = Write.writeTurns

type Changed = Frames.Changed
type Context = Frames.Context

local Ops = {}

-- The parts a pin holds on this rig, for messages.
local function ENDS(joints: { [string]: any }): string
	return if joints.Torso
		then "arms or legs: Left Arm, Right Arm, Left Leg, Right Leg"
		else "hands or feet: LeftFoot, RightFoot, LeftHand, RightHand"
end

local function ENDS_ONLY(joints: { [string]: any }): string
	return if joints.Torso
		then "part must be Left Arm, Right Arm, Left Leg or Right Leg."
		else "part must be LeftFoot, RightFoot, LeftHand or RightHand."
end

Ops.pin = {
	-- Its range may run across a looping clip's end (see Seam).
	wraps = true,

	check = function(where: string, operation: any, joints: { [string]: any })
		local r6 = joints.Torso ~= nil
		local chain = if type(operation.part) == "string" then Limb.CHAINS[operation.part] else nil
		if not chain or (#chain == 1) ~= r6 then
			refuse(where, ENDS_ONLY(joints))
		end
		for _, name in chain :: { string } do
			needJoint(where, name, joints)
		end
		if r6 then
			-- An R6 limb is one rigid part: nothing bends, and there is no foot to roll.
			-- keep too: a rigid leg cannot stay where it was while the torso lowers.
			for _, field in { "pivot", "roll", "swivel", "pole", "soft", "match_velocity", "keep" } do
				if operation[field] ~= nil then
					refuse(
						where,
						`{field} is not for an R6 limb, which is one rigid part turned at the hip or shoulder.`
					)
				end
			end
		end
		needRange(where, operation, true)
		if operation.at ~= nil then
			needTime(where, operation.at, "at")
		end
		if operation.from_clip ~= nil then
			if type(operation.from_clip) ~= "string" or #operation.from_clip == 0 or #operation.from_clip > 120 then
				refuse(where, "from_clip must name a clip.")
			end
			if operation.position ~= nil then
				refuse(where, "give from_clip or position to set the contact point.")
			end
		end
		needVector(where, operation.position, "position", Store.MAX_POSITION)
		needVector(where, operation.pole, "pole", Store.MAX_POSITION)
		if operation.pivot ~= nil then
			needOneOf(where, operation.pivot, "pivot", Store.PIVOTS)
			if operation.pivot ~= "ankle" then
				if operation.part ~= "LeftFoot" and operation.part ~= "RightFoot" then
					refuse(where, "a toe or heel pivot is for a foot.")
				end
				if operation.hold == "position" then
					refuse(where, "a toe or heel pivot sets how the foot turns; hold position holds the ankle instead.")
				end
			end
		end
		if operation.travel ~= "match" then
			needVector(where, operation.travel, "travel", 100)
		end
		if operation.fresh ~= nil and type(operation.fresh) ~= "boolean" then
			refuse(where, "fresh must be true or false.")
		end
		if operation.fit_hips ~= nil and type(operation.fit_hips) ~= "boolean" then
			refuse(where, "fit_hips must be true or false.")
		end
		if operation.fit_hips and operation.relative_to ~= nil then
			refuse(where, "fit_hips moves the hips, which a part held relative_to would move with.")
		end
		if operation.keep ~= nil then
			if not operation.fit_hips then
				refuse(where, "keep is for fit_hips: the limbs held still while the hips move.")
			end
			if type(operation.keep) ~= "table" then
				refuse(where, "keep must list hands or feet.")
			end
			for _, name in operation.keep do
				local other = if type(name) == "string" then Limb.CHAINS[name] else nil
				if not other or (#other == 1) ~= r6 or name == operation.part then
					refuse(where, `keep must list other {ENDS(joints)}.`)
				end
				for _, joint in Limb.CHAINS[name] do
					needJoint(where, joint, joints)
				end
			end
		end
		if operation.roll ~= nil then
			if operation.pivot ~= "toe" and operation.pivot ~= "heel" then
				refuse(where, "roll is for a toe or heel pivot.")
			end
			if type(operation.roll) ~= "table" or #operation.roll ~= 2 then
				refuse(where, "roll must be two angles in degrees: at time_from and at time_to.")
			end
			for _, angle in operation.roll do
				if not isFinite(angle) or angle < 0 or angle > 90 then
					refuse(where, "each roll angle must be from 0 to 90 degrees.")
				end
			end
		end
		local soft = operation.soft
		if soft ~= nil and (not isFinite(soft) or soft < 0 or soft > 0.5) then
			refuse(where, "soft must be from 0 to 0.5.")
		end
		if operation.on_floor ~= nil and type(operation.on_floor) ~= "boolean" then
			refuse(where, "on_floor must be true or false.")
		end
		if operation.swivel ~= nil and type(operation.swivel) ~= "boolean" then
			refuse(where, "swivel must be true or false.")
		end
		if operation.swivel and not operation.on_floor then
			refuse(where, "swivel turns a foot flat on the floor, so it needs on_floor.")
		end
		if operation.swivel and operation.hold == "position" then
			refuse(where, "swivel sets the foot's facing; hold position leaves it to the leg instead.")
		end
		if operation.on_floor and operation.relative_to ~= nil then
			refuse(where, "on_floor holds the part on the floor, so it cannot also be relative_to another part.")
		end
		if operation.relative_to ~= nil then
			needJoint(where, operation.relative_to, joints)
			if table.find(chain :: { string }, operation.relative_to) then
				refuse(where, `relative_to cannot be a part of the limb being pinned.`)
			end
		end
		if operation.hold ~= nil then
			needOneOf(where, operation.hold, "hold", Store.HOLDS)
		end
		needBlends(where, operation)
		if operation.match_velocity ~= nil and type(operation.match_velocity) ~= "boolean" then
			refuse(where, "match_velocity must be true or false.")
		end
		if operation.match_velocity and (operation.blend_in or 0) == 0 and (operation.blend_out or 0) == 0 then
			refuse(where, "match_velocity needs a positive blend_in or blend_out.")
		end
	end,

	apply = function(where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local chain = Limb.CHAINS[operation.part]
		local joints = context.joints
		if not hasGeometry(joints, chain) then
			refuse(where, "this rig's limb could not be measured, so nothing can be pinned on it.")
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

		-- With fresh, the limb's rotation keys over everything this pin writes, its blends
		-- included, are removed first: keys an earlier pin or blend left there are not taken
		-- for the limb's own motion, which is then what runs across the range from the keys
		-- either side of it. `at` inside the range reads that motion too.
		-- The keys as they were, for writing: the motion just outside the range is kept from
		-- them, as it was, not from the curves with the range's keys taken out.
		local unstripped = if operation.fresh then readChannels(clip) else nil
		if operation.fresh then
			local mine = {}
			for _, joint in chain do
				mine[joint] = true
			end
			local cleared = 0
			for _, track in Store.tracks(clip) do
				if mine[track.joint] and string.match(track.channel, "^rotation%.") then
					local keys = Store.keys(track.curve)
					local kept = {}
					for _, key in keys do
						if key.time >= first - Store.TIME_TOLERANCE and key.time <= last + Store.TIME_TOLERANCE then
							cleared += 1
						else
							table.insert(kept, key)
						end
					end
					if #kept ~= #keys then
						Store.setKeys(track.curve, kept)
					end
				end
			end
			count(changed, "keys_cleared", cleared)
		end

		-- Everything is worked out from the clip as it is, before anything is written.
		local channels = readChannels(clip)
		local scan = { joints = joints } :: any
		local identity = Roblox.CFrame.new()
		local limb = pick(joints, chain)
		local tipName = chain[#chain]
		local parentName = Rig.parent(chain[1], joints) :: string
		local hips = Body.hipsOf(joints)
		-- A rigid R6 limb is held by its far end, the bottom of the leg or the hand: where
		-- the part is, set so that end is at the point.
		local far = Limb.endOf(limb[#limb])
		local function heldAt(point: Vector3, turn: CFrame): CFrame
			local placed = Roblox.CFrame.new(point) * turn
			return if far then placed * Roblox.CFrame.new(-far) else placed
		end
		local function endPoint(part: CFrame): Vector3
			return if far then part:PointToWorldSpace(far) else part.Position
		end
		-- The part the target moves with, if any: the target is kept in its frame, so a
		-- hand held to the chest stays on the chest as the body bends.
		local anchorName = operation.relative_to
		local function anchorOf(placed: { [string]: CFrame }): CFrame
			return if anchorName then placed[anchorName] else identity
		end
		-- A borrowed pose has its own clock. Travel in the edited clip starts at
		-- time_from, regardless of where the contact came from in the other clip.
		local anchorTime = operation.at or from
		local referencePose: { [string]: CFrame }
		if operation.from_clip then
			local poses = context.pinPoses and context.pinPoses[operation.from_clip]
			local borrowed = poses and poses[operation.at or 0]
			if not borrowed then
				refuse(where, `no pose was sampled from "{operation.from_clip}" for this pin.`)
			end
			referencePose = borrowed :: { [string]: CFrame }
			anchorTime = from
		else
			referencePose = transformsAt(channels, anchorTime, Rig.order(joints))
		end
		local reference = Pose.place(scan, referencePose, identity)
		-- The target, in the anchor's frame.
		local tipLocal = anchorOf(reference):Inverse() * reference[tipName]
		if operation.position then
			local p = operation.position
			tipLocal = heldAt(Roblox.Vector3.new(p[1], p[2], p[3]), tipLocal - tipLocal.Position)
		end
		local floor = if operation.on_floor then floorOf(joints) else nil
		if floor then
			-- Where it is, but set flat, turned only about the vertical, with its underside
			-- on the floor.
			local here = endPoint(tipLocal)
			local look = tipLocal.LookVector
			local heading = Roblox.Vector3.new(look.X, 0, look.Z)
			if heading.Magnitude < 1e-6 then
				heading = Roblox.Vector3.new(0, 0, -1)
			end
			local size = joints[tipName].part1.Size
			local standing = Roblox.Vector3.new(here.X, floor + size.Y / 2, here.Z)
			tipLocal = Roblox.CFrame.lookAt(standing, standing + heading.Unit)
		end
		-- With a toe or heel pivot, that point of the foot is what stays put, and the foot
		-- turns about it by the roll asked for: its other end lifted off the floor by an
		-- angle that eases from the first given to the second across the range.
		local rolling = operation.pivot == "toe" or operation.pivot == "heel"
		local offset = far or Roblox.Vector3.new()
		local pointLocal = Roblox.Vector3.new()
		local heldTurn = identity
		if rolling then
			local size = joints[tipName].part1.Size
			-- A rig faces along its own negative Z: the toe is the front of the sole.
			offset = Roblox.Vector3.new(0, -size.Y / 2, if operation.pivot == "toe" then -size.Z / 2 else size.Z / 2)
			local atFoot = anchorOf(reference):Inverse() * reference[tipName]
			pointLocal = atFoot:PointToWorldSpace(offset)
			heldTurn = atFoot - atFoot.Position
			if operation.position then
				local p = operation.position
				pointLocal = Roblox.Vector3.new(p[1], p[2], p[3])
			end
			if floor then
				pointLocal = Roblox.Vector3.new(pointLocal.X, floor, pointLocal.Z)
				-- Flat on the floor before it rolls: turned only about the vertical.
				local look = heldTurn.LookVector
				local heading = Roblox.Vector3.new(look.X, 0, look.Z)
				if heading.Magnitude < 1e-6 then
					heading = Roblox.Vector3.new(0, 0, -1)
				end
				heldTurn = Roblox.CFrame.lookAt(Roblox.Vector3.new(), heading.Unit)
			end
		end
		local rollFrom = math.rad(if operation.roll then operation.roll[1] else 0)
		local rollTo = math.rad(if operation.roll then operation.roll[2] else 0)
		-- Lifting the heel turns the foot one way about its own X axis, lifting the toes the
		-- other.
		local lift = if operation.pivot == "toe" then -1 else 1
		if rolling and not operation.on_floor then
			-- The foot is taken to be rolled already by the first angle where it is held,
			-- as after another roll; its facing flat is that, rolled back.
			heldTurn = heldTurn * Roblox.CFrame.Angles(-lift * rollFrom, 0, 0)
		end
		local full = rolling or (operation.hold or "full") == "full"
		local poleLocal = if operation.pole
			then Roblox.Vector3.new(operation.pole[1], operation.pole[2], operation.pole[3])
			else nil

		-- With a free end rotation, only the wrist or ankle follows the target.
		if operation.match_velocity and not full then
			local _, c1 = Rig.rest(limb[#limb])
			offset = c1.Position
		end
		local function heldPoint(time: number): Vector3
			local placed = Pose.place(scan, transformsAt(channels, time, Rig.order(joints)), identity)
			local part = anchorOf(placed):Inverse() * placed[tipName]
			return part:PointToWorldSpace(offset)
		end

		-- The floor's speed: as given, or with "match" the clip's own motion of the held
		-- point from the start of the range to its end, before this pin changes it.
		local travel: Vector3? = nil
		if operation.__travel then
			-- A remembered contact's speed, as it was worked out when first pinned.
			local v = operation.__travel
			travel = Roblox.Vector3.new(v[1], v[2], v[3])
		elseif operation.travel == "match" then
			local velocity = (heldPoint(to) - heldPoint(from)) / math.max(to - from, 1e-6)
			if operation.on_floor then
				velocity = Roblox.Vector3.new(velocity.X, 0, velocity.Z)
			end
			travel = velocity
			changed.travel_x = rounded(velocity.X, 3)
			changed.travel_y = rounded(velocity.Y, 3)
			changed.travel_z = rounded(velocity.Z, 3)
		elseif operation.travel then
			travel = Roblox.Vector3.new(operation.travel[1], operation.travel[2], operation.travel[3])
		end

		-- A remembered contact pinned again (see ContactPlan): it holds what it held when it
		-- was first pinned, not what the clip has at `at` now.
		local remembered = operation.__hold
		if remembered then
			local t, p, u = remembered.tip, remembered.point, remembered.turn
			tipLocal = Roblox.CFrame.new(t[1], t[2], t[3], t[4], t[5], t[6], t[7], t[8], t[9], t[10], t[11], t[12])
			pointLocal = Roblox.Vector3.new(p[1], p[2], p[3])
			heldTurn = Roblox.CFrame.new(u[1], u[2], u[3], u[4], u[5], u[6], u[7], u[8], u[9], u[10], u[11], u[12])
		end
		-- What it holds, for remembering it as a contact.
		if context.holds then
			-- With the times it was worked out at (in a range across a loop's end, as Seam has
			-- turned the clip), so that a travelling target can be moved to its first frame.
			context.holds.last = {
				tip = tipLocal,
				point = pointLocal,
				turn = heldTurn,
				travel = travel,
				from = from,
				at = anchorTime,
			}
		end

		local approach: PinBlend.Path? = nil
		local release: PinBlend.Path? = nil
		if operation.match_velocity then
			local target = if rolling then pointLocal else tipLocal:PointToWorldSpace(offset)
			local speed = travel or Roblox.Vector3.new()
			local function path(edge: number, contact: number): PinBlend.Path?
				local point = target + speed * (contact - anchorTime)
				return PinBlend.path(heldPoint, duration, edge, contact, point, speed)
			end
			approach = path(first, from)
			release = path(last, to)
		end

		-- For fit_hips: which way is up for the hips' position, the hips' drop at each
		-- frame, and the limbs to keep where they are.
		local rootC0 = Rig.rest(joints[hips])
		local hipsUp = rootC0:VectorToObjectSpace(Roblox.Vector3.new(0, 1, 0))
		local drops: { number } = {}
		local hipsDropped, deepest = 0, 0
		local keepChains: { { part: string, chain: { string }, limb: { any }, turns: { [string]: { CFrame } } } } = {}
		for _, name in operation.keep or {} do
			local other = Limb.CHAINS[name]
			local turns = {}
			for _, joint in other do
				turns[joint] = {}
			end
			table.insert(keepChains, { part = name, chain = other, limb = pick(joints, other), turns = turns })
		end

		local frames: { { time: number, transforms: { CFrame } } } = {}
		local hand = operation.part == "LeftHand" or operation.part == "RightHand"
		local support: { ArmSupport.Frame }? = if hand and full and floor then {} else nil
		local missed, worst, softened = 0, 0, 0
		local missedFrom, missedTo = math.huge, -math.huge
		local far, near = 0, 0
		for frame = firstFrame, lastFrame do
			local time = frame / rate
			local transforms = transformsAt(channels, time, Rig.order(joints))
			local placed = Pose.place(scan, transforms, identity)
			local current = pick(transforms, chain)
			local anchor = anchorOf(placed)
			local tip = anchor * tipLocal
			-- On a moving floor, as for a cycle made on the spot: the held point moves on
			-- steadily from where it was at `at`, through the blends too, so a foot eased
			-- in is already moving with the floor when it lands, and one eased out leaves
			-- with it.
			local moved = Roblox.Vector3.new()
			if travel then
				moved = travel * (time - anchorTime)
			end
			-- With swivel, the foot stays flat where it is held but faces, about the vertical,
			-- the way the leg's own motion turns it at this frame: a standing foot pivoting
			-- under a roundhouse or a spin.
			local facing = heldTurn
			local standingTip = tipLocal
			if operation.swivel then
				local own = anchor:Inverse() * placed[tipName]
				local look = own.LookVector
				local heading = Roblox.Vector3.new(look.X, 0, look.Z)
				if heading.Magnitude > 1e-6 then
					facing = Roblox.CFrame.lookAt(Roblox.Vector3.new(), heading.Unit)
					standingTip = Roblox.CFrame.new(tipLocal.Position) * facing
				end
			end
			if rolling then
				local along = smoothstep((time - from) / math.max(to - from, 1e-6))
				local angle = rollFrom + (rollTo - rollFrom) * along
				local turned = facing * Roblox.CFrame.Angles(lift * angle, 0, 0)
				tip = anchor * Roblox.CFrame.new(pointLocal + moved) * turned * Roblox.CFrame.new(-offset)
			elseif travel or operation.swivel then
				tip = anchor * (standingTip + moved)
			end
			local weight = 1
			if time < from - Store.TIME_TOLERANCE then
				weight = smoothstep((time - first) / math.max(from - first, 1e-6))
			elseif time > to + Store.TIME_TOLERANCE then
				weight = smoothstep((last - time) / math.max(last - to, 1e-6))
			end
			-- Both paths ease the turn. With velocity matching, move the chosen
			-- point onto the curve after turning, including for a toe or heel.
			local free = placed[tipName]
			if weight < 1 then
				tip = free:Lerp(tip, weight)
				local path = if time < from then approach else release
				if path then
					tip += anchor:PointToWorldSpace(path(time)) - tip:PointToWorldSpace(offset)
				end
			end
			-- Where the point is beyond the limb's reach, the hips go straight down by
			-- just enough for it to be reached; the limbs named in keep are turned to stay
			-- where they were.
			local drop = 0
			if operation.fit_hips and weight > 0 then
				drop = Limb.dropToReach(placed[parentName], limb, current, tip, operation.soft)
				if drop > 0 then
					local before = placed
					transforms = table.clone(transforms)
					transforms[hips] = Roblox.CFrame.new(hipsUp * -drop) * transforms[hips]
					placed = Pose.place(scan, transforms, identity)
					current = pick(transforms, chain)
					for _, other in keepChains do
						local held = Limb.solve({
							parent = placed[Rig.parent(other.chain[1], joints) :: string],
							joints = other.limb,
							current = pick(transforms, other.chain),
							pivot = Limb.pivotOf(other.limb[#other.limb], before[other.chain[#other.chain]]),
							tip = before[other.chain[#other.chain]],
							bend = Limb.BEND[other.part],
						})
						for index, joint in other.chain do
							transforms[joint] = held.transforms[index]
						end
					end
					hipsDropped += 1
					deepest = math.max(deepest, drop)
				end
			end
			drops[frame - firstFrame + 1] = drop
			for _, other in keepChains do
				for _, joint in other.chain do
					other.turns[joint][frame - firstFrame + 1] = transforms[joint]
				end
			end
			local solution = if weight <= 0
				then { transforms = current, miss = 0, beyond = false } :: Limb.Solution
				else Limb.solve({
					parent = placed[parentName],
					joints = limb,
					current = current,
					pivot = Limb.pivotOf(limb[#limb], tip),
					tip = if full then tip else nil,
					bend = Limb.BEND[operation.part],
					pole = if poleLocal then anchor * poleLocal else nil,
					poleWeight = weight,
					-- Eased in with the hold, so a limb near full stretch doesn't jump on the
					-- first frame of a blend.
					soft = if operation.soft then operation.soft * weight else nil,
				})
			local result = solution.transforms
			if support then
				-- Keep the free pose at the outer edges and the exact pole
				-- direction throughout a hold that specifies one.
				local fixed = weight <= 0 or (weight >= 1 and poleLocal ~= nil)
				table.insert(support, ArmSupport.frame(placed[parentName], limb, result, fixed))
			end
			if weight >= 1 and not solution.beyond and solution.miss > 0.001 then
				-- Short of the point only because the reach was softened.
				softened = math.max(softened, solution.miss)
			elseif weight >= 1 and solution.miss > 0.001 then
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
			table.insert(frames, { time = time, transforms = result })
		end

		if support and floor then
			ArmSupport.apply(support, limb, floor, poleLocal ~= nil)
		end

		-- The three joints' rotation keys in the range are replaced by one key a frame.
		for index, joint in chain do
			local turns = {}
			for frame, entry in frames do
				turns[frame] = entry.transforms[index]
			end
			local written = if unstripped then unstripped[joint] else channels[joint]
			writeTurns(clip, joint, written or {}, firstFrame, lastFrame, turns, duration, changed, false)
		end
		if hipsDropped > 0 then
			-- The hips' position, lowered where it had to be, and the limbs kept still.
			local own = channels[hips] or {}
			for axis, letter in { "x", "y", "z" } do
				local share = ({ hipsUp.X, hipsUp.Y, hipsUp.Z })[axis]
				if math.abs(share) < 1e-9 then
					continue
				end
				local channel = `position.{letter}`
				local original = own[channel] or {}
				local values = {}
				for index, drop in drops do
					values[index] = Store.evaluate(original, (firstFrame + index - 1) / rate) - drop * share
				end
				writeFrames(clip, hips, channel, original, {
					first = firstFrame,
					last = lastFrame,
					values = values,
					duration = duration,
				}, changed)
			end
			for _, other in keepChains do
				for _, joint in other.chain do
					writeTurns(
						clip,
						joint,
						channels[joint] or {},
						firstFrame,
						lastFrame,
						other.turns[joint],
						duration,
						changed,
						false
					)
				end
			end
			count(changed, "frames_hips_lowered", hipsDropped)
			changed.largest_hip_drop_studs = math.max(changed.largest_hip_drop_studs or 0, rounded(deepest, 3))
		end
		count(changed, "frames_pinned", #frames)
		if softened > 0 then
			changed.largest_soft_studs = math.max(changed.largest_soft_studs or 0, rounded(softened, 3))
		end
		if missed > 0 then
			-- When, so the hips can be fixed there: the first and last frame out of reach.
			Frames.missed(changed, where, operation.part, missed, worst, missedFrom, missedTo, far, near)
		end
	end,
}

return Ops
