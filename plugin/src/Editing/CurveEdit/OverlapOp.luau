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
		if not hasGeometry(joints, Rig.R15_ORDER) then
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
		for _, name in Rig.R15_ORDER do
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
			for _, other in Rig.R15_ORDER do
				if inside[Rig.R15_PARENTS[other]] then
					inside[other] = true
					table.insert(list, other)
				end
			end
			beyond[name] = list
		end
		local measured: { [string]: Vector3 } = {}
		for _, name in Rig.R15_ORDER do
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
			local transforms = transformsAt(channels, (span.first + index - 1) / rate)
			animated[index] = transforms
			frames[index] = Pose.place(scan, transforms, identity)
			local allowed = {}
			for name, size in measured do
				allowed[name] = math.min(floor, (Pose.lowestOf(frames[index][name], size))) - 1e-4
			end
			lowestAllowed[index] = allowed
		end
		local stopped: { [number]: boolean } = {}
		local state: { [string]: { turn: CFrame, spin: Vector3 } } = {}
		local turns: { [string]: { CFrame } } = {}
		for _, name in chain do
			turns[name] = {}
		end
		-- One round of the range: each frame's springs stepped on from where they are. Only
		-- the round that is kept records turns and how far they trail.
		local function round(last: number, record: boolean)
			for index = 1, last do
				local time = (span.first + index - 1) / rate
				local placed = frames[index]
				local blend = weight * span.weight(time)
				local final: { [string]: CFrame } = {}
				-- Where each trailing part is, whole, for the floor.
				local whole: { [string]: CFrame } = {}
				for _, name in chain do
					local parentName = Rig.R15_PARENTS[name]
					local parent = final[parentName] or turnOf(placed[parentName] or identity)
					local parentWhole = whole[parentName] or placed[parentName] or identity
					local c0, c1 = rests[name][1], rests[name][2]
					local own = turnOf(animated[index][name])
					-- Where the clip would put the part on its parent as it now is.
					local goal = parent * c0 * own * c1:Inverse()
					local spring = state[name]
					if not spring then
						spring = { turn = goal, spin = Roblox.Vector3.new() }
						state[name] = spring
					end
					for _ = 1, steps do
						local axis, angle = axisAngle(goal * spring.turn:Inverse())
						local pull = if angle > 1e-9 then axis.Unit * angle else Roblox.Vector3.new()
						spring.spin += (pull * stiffness * stiffness - spring.spin * 2 * damping * stiffness) * dt
						local step = spring.spin * dt
						if step.Magnitude > 1e-12 then
							spring.turn = Roblox.CFrame.fromAxisAngle(step.Unit, step.Magnitude) * spring.turn
						end
					end
					if limit then
						local _, behind = axisAngle(spring.turn * goal:Inverse())
						if behind > limit then
							-- Held at the limit, and its spin eased by as much, so it doesn't
							-- push on past it.
							spring.turn = goal:Lerp(spring.turn, limit / behind)
							spring.spin *= limit / behind
						end
					end
					local result = goal:Lerp(spring.turn, blend)
					local offset = Roblox.CFrame.new(animated[index][name].Position)
					local fullC0, fullC1 = fullRests[name][1], fullRests[name][2]
					local function wholeAt(turn: CFrame): CFrame
						local transform = offset * (c0:Inverse() * parent:Inverse() * turn * c1)
						return parentWhole * fullC0 * transform * fullC1:Inverse()
					end
					-- Whether the part, turned so, takes it or a part beyond it into the floor.
					-- A part beyond that trails too is where its own spring has it, as it will
					-- be once stepped (its turn in the room is its own, whatever this part
					-- does); any other is carried as the clip has it.
					local allowed = lowestAllowed[index]
					local function sinks(turn: CFrame): boolean
						local carried = { [name] = wholeAt(turn) }
						local carriedTurns = { [name] = turn }
						for _, other in beyond[name] do
							local here = carried[other]
							if not here then
								local parentOf = Rig.R15_PARENTS[other]
								-- Parents come before the parts beyond them.
								local under = carried[parentOf] :: CFrame
								local otherSpring = state[other]
								if named[other] and otherSpring then
									local d0, d1 = rests[other][1], rests[other][2]
									local over = carriedTurns[parentOf] :: CFrame
									local otherGoal = over * d0 * turnOf(animated[index][other]) * d1:Inverse()
									local predicted = otherGoal:Lerp(otherSpring.turn, blend)
									local transform = Roblox.CFrame.new(animated[index][other].Position)
										* (d0:Inverse() * over:Inverse() * predicted * d1)
									here = under * fullRests[other][1] * transform * fullRests[other][2]:Inverse()
									carriedTurns[other] = predicted
								else
									local d0, d1 = Rig.rest(joints[other])
									local carriedHere = under * d0 * animated[index][other] * d1:Inverse()
									here = carriedHere
									carriedTurns[other] = turnOf(carriedHere)
								end
								carried[other] = here
							end
							local size = measured[other]
							if size and (Pose.lowestOf(here, size)) < allowed[other] then
								return true
							end
						end
						return false
					end
					if sinks(result) then
						-- As much of the trail as keeps them out of the floor: up to where, on
						-- the way from the clip's turn to the trailing one, they first meet it.
						-- A part can go into the floor and out again on the way, so the first
						-- meeting is found by steps before it is narrowed down, or it could be
						-- a different one at the next frame, and the part would jump.
						local low, high = 0, 1
						for step = 1, FLOOR_STEPS do
							local share = step / FLOOR_STEPS
							if sinks(goal:Lerp(result, share)) then
								high = share
								break
							end
							low = share
						end
						for _ = 1, 12 do
							local middle = (low + high) / 2
							if sinks(goal:Lerp(result, middle)) then
								high = middle
							else
								low = middle
							end
						end
						result = goal:Lerp(result, low)
						spring.turn = goal:Lerp(spring.turn, low)
						spring.spin *= low
						if record then
							stopped[index] = true
						end
					end
					whole[name] = wholeAt(result)
					if record then
						local _, trailing = axisAngle(result * goal:Inverse())
						largest = math.max(largest, trailing)
					end
					final[name] = result
					if record then
						turns[name][index] = Roblox.CFrame.new(animated[index][name].Position)
							* (c0:Inverse() * parent:Inverse() * result * c1)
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
