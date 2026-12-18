--!strict
-- Follow-through: a chain trailing the body's motion through a damped spring.

local Frames = require("./Frames")
local Body = require("./Body")
local Need = require("./Need")
local Pose = require("../../Rigs/Pose")
local Rig = require("../../Rigs/Rig")
local Roblox = require("../../Core/Roblox")
local Store = require("./Store")
local Write = require("./Write")

local axisAngle = Frames.axisAngle
local count = Frames.count
local floorOf = Body.floorOf
local hasGeometry = Body.hasGeometry
local isFinite = Need.isFinite
local near = Frames.near
local needBlends = Need.needBlends
local needJoints = Need.needJoints
local needRange = Need.needRange
local readChannels = Frames.readChannels
local refuse = Need.refuse
local spanOf = Frames.spanOf
local transformsAt = Frames.transformsAt
local writeTurns = Write.writeTurns

type Changed = Frames.Changed
type Context = Frames.Context

local Ops = {}

-- The most frames a looping clip is run for, all rounds together, before the round that is
-- kept: enough for a slow spring (a long, springy lag in a short loop) to settle into the
-- cycle; most settle in a few rounds.
local MAX_SETTLING_FRAMES = 20000

-- The steps a trail stopped by the floor is searched in for where it first meets the floor.
local FLOOR_STEPS = 16

-- The largest share of the way from the clip's turn (0, clear) to the trailing one (1) that
-- is clear of the floor up to where it first meets it. A part can go into the floor and out
-- again on the way, so the first meeting is found by steps before it is narrowed down, or
-- it could be a different one at the next frame, and the part would jump.
local function firstMeeting(sinks: (number) -> boolean): number
	local low, high = 0, 1
	for step = 1, FLOOR_STEPS do
		local share = step / FLOOR_STEPS
		if sinks(share) then
			high = share
			break
		end
		low = share
	end
	for _ = 1, 12 do
		local middle = (low + high) / 2
		if sinks(middle) then
			high = middle
		else
			low = middle
		end
	end
	return low
end

Ops.overlap = {
	-- Its range may run across a looping clip's end (see Seam).
	wraps = true,

	check = function(where: string, operation: any, joints: { [string]: any })
		if type(operation.joints) ~= "table" or #operation.joints == 0 then
			refuse(where, "joints must name at least one joint.")
		end
		needJoints(where, operation.joints, joints)
		needRange(where, operation, true)
		local lag = operation.lag
		if lag ~= nil and (not isFinite(lag) or lag < Store.MIN_LAG or lag > Store.MAX_LAG) then
			refuse(where, `lag must be from {Store.MIN_LAG} to {Store.MAX_LAG} seconds.`)
		end
		local bounce = operation.bounce
		if bounce ~= nil and (not isFinite(bounce) or bounce < 0 or bounce > Store.MAX_BOUNCE) then
			refuse(where, `bounce must be from 0 to {Store.MAX_BOUNCE}.`)
		end
		local weight = operation.weight
		if weight ~= nil and (not isFinite(weight) or weight < 0 or weight > 1) then
			refuse(where, "weight must be from 0 to 1.")
		end
		local limit = operation.limit_degrees
		if limit ~= nil and (not isFinite(limit) or limit <= 0 or limit > 180) then
			refuse(where, "limit_degrees must be over 0 and at most 180.")
		end
		needBlends(where, operation)
	end,

	apply = function(where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local joints = context.joints
		if not hasGeometry(joints, Rig.baseOrder(joints)) then
			refuse(where, "this rig's joints could not be measured, so nothing can trail on it.")
		end
		local span = spanOf(where, clip, operation)
		local channels = readChannels(clip)
		local scan = { joints = joints } :: any
		local identity = Roblox.CFrame.new()
		local function turnOf(cframe: CFrame): CFrame
			return cframe - cframe.Position
		end
		-- From the body outward, so that each joint trails a parent that already trails.
		local named: { [string]: boolean } = {}
		for _, name in operation.joints do
			named[name] = true
		end
		local chain: { string } = {}
		for _, name in Rig.baseOrder(joints) do
			if named[name] then
				table.insert(chain, name)
			end
		end
		local rests: { [string]: { CFrame } } = {}
		local fullRests: { [string]: { CFrame } } = {}
		for _, name in chain do
			local c0, c1 = Rig.rest(joints[name])
			rests[name] = { turnOf(c0), turnOf(c1) }
			fullRests[name] = { c0, c1 }
		end
		-- The floor stops a part trailing into it, as an arm swung down onto the ground stops
		-- there: neither it nor the parts beyond it, carried as the clip has them, goes lower
		-- than the floor, or than the clip itself puts them.
		local floor = floorOf(joints)
		local beyond: { [string]: { string } } = {}
		for _, name in chain do
			local list = { name }
			local inside = { [name] = true }
			for _, other in Rig.baseOrder(joints) do
				if inside[Rig.parent(other, joints)] then
					inside[other] = true
					table.insert(list, other)
				end
			end
			beyond[name] = list
		end
		local measured: { [string]: Vector3 } = {}
		for _, name in Rig.baseOrder(joints) do
			if not Body.NOT_FLOORED[name] and joints[name] then
				measured[name] = joints[name].part1.Size
			end
		end

		-- A damped spring on each part's turn in the room, pulled toward where the clip
		-- would put it on its (trailing) parent: it lags into a move and, with bounce, swings
		-- past where it stops before settling.
		-- The lag is shared along the chain, so its end trails by about that much: springs
		-- one after another each add their own.
		local lag = operation.lag or 0.1
		local stiffness = #chain / lag
		local damping = 1 - (operation.bounce or 0.3)
		local weight = operation.weight or 1
		-- The most a part may trail from where the clip puts it: on a fast, wide swing the
		-- spring would otherwise lag far enough to bend an elbow or knee the wrong way.
		local limit = if operation.limit_degrees then math.rad(operation.limit_degrees) else nil
		local largest = 0
		local rate = Store.FRAME_RATE
		-- Steps small enough that the spring stays stable however stiff it is: a long chain
		-- with a short lag is stiff, and too large a step makes it swing on for ever.
		local steps = math.max(8, math.ceil(stiffness / rate / 0.2))
		local dt = 1 / rate / steps
		local duration = Store.duration(clip)
		local whole = near(operation.time_from, 0) and near(operation.time_to, duration)
		local looping = (clip :: any).Loop == true and whole
		local frameCount = span.last - span.first + 1

		local animated: { { [string]: CFrame } } = {}
		local frames: { { [string]: CFrame } } = {}
		local lowestAllowed: { { [string]: number } } = {}
		for index = 1, frameCount do
			local transforms = transformsAt(channels, (span.first + index - 1) / rate, Rig.order(joints))
			animated[index] = transforms
			frames[index] = Pose.place(scan, transforms, identity)
			local allowed = {}
			for name, size in measured do
				allowed[name] = math.min(floor, (Pose.lowestOf(frames[index][name], size, joints[name].sharp))) - 1e-4
			end
			lowestAllowed[index] = allowed
		end
		local stopped: { [number]: boolean } = {}
		local state: { [string]: { turn: CFrame, spin: Vector3 } } = {}
		local turns: { [string]: { CFrame } } = {}
		for _, name in chain do
			turns[name] = {}
		end
		-- Every joint's offsets, for carrying a part that doesn't trail under one that does.
		local allRests: { [string]: { CFrame } } = {}
		for _, name in Rig.baseOrder(joints) do
			if joints[name] then
				local c0, c1 = Rig.rest(joints[name])
				allRests[name] = { c0, c1 }
			end
		end
		-- Every part a trailing joint moves, nearer the body first.
		local reached: { string } = {}
		do
			local inside: { [string]: boolean } = {}
			for _, name in chain do
				for _, other in beyond[name] do
					inside[other] = true
				end
			end
			for _, name in Rig.baseOrder(joints) do
				if inside[name] then
					table.insert(reached, name)
				end
			end
		end
		-- A spring stepped on through one frame toward a goal: its turn and spin after.
		local function advance(turn: CFrame, spin: Vector3, goal: CFrame): (CFrame, Vector3)
			for _ = 1, steps do
				local axis, angle = axisAngle(goal * turn:Inverse())
				local pull = if angle > 1e-9 then axis.Unit * angle else Roblox.Vector3.new()
				spin += (pull * stiffness * stiffness - spin * 2 * damping * stiffness) * dt
				local step = spin * dt
				if step.Magnitude > 1e-12 then
					turn = Roblox.CFrame.fromAxisAngle(step.Unit, step.Magnitude) * turn
				end
			end
			if limit then
				local _, behind = axisAngle(turn * goal:Inverse())
				if behind > limit then
					-- Held at the limit, and its spin eased by as much, so it doesn't push on
					-- past it.
					turn = goal:Lerp(turn, limit / behind)
					spin *= limit / behind
				end
			end
			return turn, spin
		end
		-- One round of the range: each frame's springs stepped on from where they are. Only
		-- the round that is kept records turns and how far they trail.
		local function round(last: number, record: boolean)
			for index = 1, last do
				local time = (span.first + index - 1) / rate
				local placed = frames[index]
				local blend = weight * span.weight(time)
				local allowed = lowestAllowed[index]
				-- Where a part is in this frame, given where the trailing parts in `wholes`
				-- are: any other is carried by its parent as the clip turns it, so a joint
				-- left out between two that trail (an elbow, between a shoulder and a wrist)
				-- goes where the one nearer the body takes it.
				local function placer(wholes: { [string]: CFrame }): (string) -> CFrame
					local memo: { [string]: CFrame } = {}
					local function moved(name: string?): boolean
						while name do
							if wholes[name] then
								return true
							end
							name = Rig.parent(name, joints)
						end
						return false
					end
					local function at(name: string): CFrame
						local known = wholes[name] or memo[name]
						if known then
							return known
						end
						local parentName = Rig.parent(name, joints)
						local rest = allRests[name]
						local here = placed[name] or identity
						if parentName and rest and moved(parentName) then
							here = at(parentName) * rest[1] * animated[index][name] * rest[2]:Inverse()
						end
						memo[name] = here
						return here
					end
					return at
				end
				-- The whole of a trailing part, turned so in the room, on its parent as it is.
				local function wholeOf(name: string, parentWhole: CFrame, turn: CFrame): CFrame
					local c0, c1 = rests[name][1], rests[name][2]
					local transform = Roblox.CFrame.new(animated[index][name].Position)
						* (c0:Inverse() * turnOf(parentWhole):Inverse() * turn * c1)
					return parentWhole * fullRests[name][1] * transform * fullRests[name][2]:Inverse()
				end
				-- Where the clip turns each trailing part on its parent.
				local clipped: { [string]: CFrame } = {}
				for _, name in chain do
					local c0, c1 = rests[name][1], rests[name][2]
					clipped[name] = c0 * turnOf(animated[index][name]) * c1:Inverse()
				end
				local final: { [string]: CFrame } = {}
				-- Where each trailing part is, whole, for the floor.
				local whole: { [string]: CFrame } = {}
				for _, name in chain do
					local parentWhole = placer(whole)(Rig.parent(name, joints))
					local parent = turnOf(parentWhole)
					-- Where the clip would put the part on its parent as it now is.
					local goal = parent * clipped[name]
					local spring = state[name]
					if not spring then
						spring = { turn = goal, spin = Roblox.Vector3.new() }
						state[name] = spring
					end
					spring.turn, spring.spin = advance(spring.turn, spring.spin, goal)
					local result = goal:Lerp(spring.turn, blend)
					-- Whether the part, turned so, takes it or a part beyond it into the floor.
					-- A part beyond that trails too is where its own spring will have it once
					-- stepped on toward where this part takes it; any other is carried as the
					-- clip has it.
					local function sinks(turn: CFrame): boolean
						local carried = { [name] = wholeOf(name, parentWhole, turn) }
						local carriedTurns = { [name] = turn }
						for _, other in beyond[name] do
							local here = carried[other]
							if not here then
								local parentOf = Rig.parent(other, joints)
								-- Parents come before the parts beyond them.
								local under = carried[parentOf] :: CFrame
								local otherSpring = state[other]
								if named[other] and otherSpring then
									local over = carriedTurns[parentOf] :: CFrame
									local otherGoal = over * clipped[other]
									local ahead = advance(otherSpring.turn, otherSpring.spin, otherGoal)
									local predicted = otherGoal:Lerp(ahead, blend)
									here = wholeOf(other, under, predicted)
									carriedTurns[other] = predicted
								else
									local rest = allRests[other]
									local carriedHere = under * rest[1] * animated[index][other] * rest[2]:Inverse()
									here = carriedHere
									carriedTurns[other] = turnOf(carriedHere)
								end
								carried[other] = here
							end
							local size = measured[other]
							if size and (Pose.lowestOf(here, size, joints[other].sharp)) < allowed[other] then
								return true
							end
						end
						return false
					end
					if sinks(result) then
						-- As much of the trail as keeps them out of the floor: up to where, on
						-- the way from the clip's turn to the trailing one, they first meet it.
						local low = firstMeeting(function(share: number): boolean
							return sinks(goal:Lerp(result, share))
						end)
						result = goal:Lerp(result, low)
						spring.turn = goal:Lerp(spring.turn, low)
						spring.spin *= low
						if record then
							stopped[index] = true
						end
					end
					whole[name] = wholeOf(name, parentWhole, result)
					final[name] = result
				end
				-- However each joint was stopped, no part ends lower than the floor, or than
				-- the clip itself puts it. One can, where a part beyond moved on further than
				-- foreseen once the joint nearer the body was stopped: the whole chain is then
				-- eased back toward the clip's own turns, where every part is clear, as
				-- little as keeps every part clear.
				local relative: { [string]: CFrame } = {}
				do
					local at = placer(whole)
					for _, name in chain do
						relative[name] = turnOf(at(Rig.parent(name, joints))):Inverse() * final[name]
					end
				end
				local function posed(share: number): { [string]: CFrame }
					local wholes: { [string]: CFrame } = {}
					for _, name in chain do
						local parentWhole = placer(wholes)(Rig.parent(name, joints))
						local turn = turnOf(parentWhole) * clipped[name]:Lerp(relative[name], share)
						wholes[name] = wholeOf(name, parentWhole, turn)
					end
					return wholes
				end
				local function sinksAll(wholes: { [string]: CFrame }): boolean
					local at = placer(wholes)
					for _, name in reached do
						local size = measured[name]
						if size and (Pose.lowestOf(at(name), size, joints[name].sharp)) < allowed[name] then
							return true
						end
					end
					return false
				end
				if sinksAll(whole) then
					local low = firstMeeting(function(share: number): boolean
						return sinksAll(posed(share))
					end)
					whole = posed(low)
					for _, name in chain do
						final[name] = turnOf(whole[name])
						state[name].turn = final[name]
						state[name].spin *= low
					end
					if record then
						stopped[index] = true
					end
				end
				if record then
					local at = placer(whole)
					for _, name in chain do
						local parent = turnOf(at(Rig.parent(name, joints)))
						local _, trailing = axisAngle(final[name] * (parent * clipped[name]):Inverse())
						largest = math.max(largest, trailing)
						local c0, c1 = rests[name][1], rests[name][2]
						turns[name][index] = Roblox.CFrame.new(animated[index][name].Position)
							* (c0:Inverse() * parent:Inverse() * final[name] * c1)
					end
				end
			end
		end
		if looping then
			-- A looping clip is run round until the springs come back to the loop's start as
			-- they left it, and the round after that is kept, so the motion comes back round
			-- to where it began. In a loop the last frame is the first one again, so the
			-- rounds before the one kept stop short of it.
			type Snapshot = { [string]: { turn: CFrame, spin: Vector3 } }
			local function snapshot(): Snapshot
				local taken: Snapshot = {}
				for name, spring in state do
					taken[name] = { turn = spring.turn, spin = spring.spin }
				end
				return taken
			end
			local function settled(a: Snapshot, b: Snapshot): boolean
				for name, now in a do
					local before = b[name]
					if not before then
						return false
					end
					local _, apart = axisAngle(now.turn * before.turn:Inverse())
					if apart > 1e-4 or (now.spin - before.spin).Magnitude > 1e-3 then
						return false
					end
				end
				return true
			end
			local previous: Snapshot? = nil
			for _ = 1, math.max(3, math.floor(MAX_SETTLING_FRAMES / frameCount)) do
				round(frameCount - 1, false)
				local now = snapshot()
				if previous and settled(now, previous) then
					break
				end
				previous = now
			end
			round(frameCount, true)
			-- The loop closes: its last frame is its first, even for a spring that hadn't
			-- quite settled.
			for _, name in chain do
				turns[name][frameCount] = turns[name][1]
			end
		else
			round(frameCount, true)
		end
		for _, name in chain do
			writeTurns(clip, name, channels[name] or {}, span.first, span.last, turns[name], duration, changed, true)
		end
		count(changed, "frames_with_overlap", frameCount)
		local held = 0
		for _ in stopped do
			held += 1
		end
		if held > 0 then
			count(changed, "frames_stopped_by_floor", held)
		end
		changed.largest_overlap_degrees =
			math.max(changed.largest_overlap_degrees or 0, math.round(math.deg(largest) * 10) / 10)
	end,
}

return Ops
