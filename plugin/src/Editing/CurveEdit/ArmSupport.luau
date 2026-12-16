--!strict
-- A planted hand leaves one degree of freedom. Swing the elbow around the
-- shoulder-to-wrist line, then undo that turn at the wrist. The hand keeps
-- both its position and its facing, even with an offset wrist joint.
local Frames = require("./Frames")
local Store = require("./Store")
local Pose = require("../../Rigs/Pose")
local Rig = require("../../Rigs/Rig")
local Roblox = require("../../Core/Roblox")

local ArmSupport = {}
local SHOULDER_WEIGHT = 3
local BEND_WEIGHT = 0.25
local STEP = math.rad(30)
local STEPS = math.round(math.pi / STEP)
local PASSES = 8

export type Frame = {
	turns: { CFrame },
	shoulder: Vector3,
	axis: Vector3,
	upper: CFrame,
	lower: CFrame,
	upperAxis: Vector3,
	wristAxis: Vector3,
	fixed: boolean,
	angle: number,
}

function ArmSupport.frame(parent: CFrame, limb: { Rig.Joint }, turns: { CFrame }, fixed: boolean): Frame
	local c0, c1 = Rig.rest(limb[1])
	local elbow0, elbow1 = Rig.rest(limb[2])
	local wrist0 = Rig.rest(limb[3])
	local base = parent * c0
	local shoulder = base:PointToWorldSpace(turns[1].Position)
	local upper = base * turns[1] * c1:Inverse()
	local lower = upper * elbow0 * turns[2] * elbow1:Inverse()
	local wrist = lower * wrist0
	local reach = wrist:PointToWorldSpace(turns[3].Position) - shoulder
	local axis = if reach.Magnitude > 1e-6 then reach.Unit else Roblox.Vector3.new()
	return {
		turns = turns,
		shoulder = shoulder,
		axis = axis,
		upper = upper - shoulder,
		lower = lower - shoulder,
		upperAxis = base:VectorToObjectSpace(axis),
		wristAxis = wrist:VectorToObjectSpace(axis),
		fixed = fixed or reach.Magnitude <= 1e-6,
		angle = 0,
	}
end

local function turn(frame: Frame, angle: number)
	-- Both axes are expressed before the respective joint's rotation.
	local function rotate(index: number, axis: Vector3, amount: number)
		local joint = frame.turns[index]
		frame.turns[index] = Roblox.CFrame.fromAxisAngle(axis, amount) * (joint - joint.Position) + joint.Position
	end
	rotate(1, frame.upperAxis, angle - frame.angle)
	rotate(3, frame.wristAxis, frame.angle - angle)
	frame.angle = angle
end

-- Project the shortest turn to a neighbouring pose onto the available axis.
local function toward(axis: Vector3, current: CFrame, neighbour: CFrame): number
	local direction, angle = Frames.axisAngle(neighbour * current:Inverse())
	return direction:Dot(axis) * angle
end

type Choice = {
	angle: number,
	shoulder: CFrame,
	wrist: CFrame,
	cost: number,
	previous: Choice?,
}

local function squaredTurn(a: CFrame, b: CFrame): number
	local _, angle = Frames.axisAngle(a * b:Inverse())
	return angle * angle
end

-- Choose the path as a whole. The closest clear elbow on one frame can
-- be on the opposite side from the closest one on the next frame.
local function choose(
	frames: { Frame },
	active: { [number]: boolean },
	clears: (Frame, number) -> boolean,
	side: number
)
	local previous: { Choice } = {}
	local best: Choice? = nil
	for i, frame in frames do
		local choices: { Choice } = {}
		best = nil
		local function offer(angle: number)
			local shoulder, wrist = frame.turns[1], frame.turns[3]
			if angle ~= 0 then
				shoulder = Roblox.CFrame.fromAxisAngle(frame.upperAxis, angle) * shoulder
				wrist = Roblox.CFrame.fromAxisAngle(frame.wristAxis, -angle) * wrist
			end
			local cost, parent = math.huge, nil
			for _, other in previous do
				local score = other.cost
					+ SHOULDER_WEIGHT * squaredTurn(shoulder, other.shoulder)
					+ squaredTurn(wrist, other.wrist)
				if score < cost then
					cost, parent = score, other
				end
			end
			local choice: Choice = {
				angle = angle,
				shoulder = shoulder,
				wrist = wrist,
				cost = (if parent then cost else 0) + BEND_WEIGHT * angle * angle,
				previous = parent,
			}
			table.insert(choices, choice)
			if not best or choice.cost < best.cost then
				best = choice
			end
		end

		if active[i] and not frame.fixed then
			for k = 1 - STEPS, STEPS do
				local angle = side * k * STEP
				if clears(frame, angle) then
					offer(angle)
				end
			end
			-- Try a finer sweep if only a narrow arc clears the floor.
			if #choices == 0 then
				for k = 1 - 3 * STEPS, 3 * STEPS do
					local angle = side * k * STEP / 3
					if k % 3 ~= 0 and clears(frame, angle) then
						offer(angle)
					end
				end
			end
		end
		if #choices == 0 then
			-- Keep a locked or impossible pose intact. Any penetration
			-- remains visible to the normal floor checks.
			frame.fixed = true
			offer(0)
		end
		previous = choices
	end
	for i = #frames, 1, -1 do
		local choice = best :: Choice
		if choice.angle ~= 0 then
			turn(frames[i], choice.angle)
		end
		best = choice.previous
	end
end

function ArmSupport.apply(frames: { Frame }, limb: { Rig.Joint }, floor: number, hasPole: boolean)
	local upperSize, lowerSize = limb[1].part1.Size, limb[2].part1.Size
	local function clears(frame: Frame, angle: number): boolean
		local spin = Roblox.CFrame.fromAxisAngle(frame.axis, angle)
		-- Leave room for the position tolerance of a subsequent reduce_keys.
		-- A clear original pose doesn't need a correction for that margin.
		local height = floor - frame.shoulder.Y + (if angle == 0 then 0 else Store.REDUCE_STUDS)
		return Pose.lowestOf(spin * frame.upper, upperSize) >= height
			and Pose.lowestOf(spin * frame.lower, lowerSize) >= height
	end

	-- Refine the boundary from the safe side.
	local function boundary(frame: Frame, safe: number, blocked: number): number
		for _ = 1, 6 do
			local mid = (safe + blocked) / 2
			if clears(frame, mid) then
				safe = mid
			else
				blocked = mid
			end
		end
		return safe
	end
	local active: { [number]: boolean } = {}
	for i, frame in frames do
		if frame.fixed then
			continue
		end
		if hasPole then
			-- Only the blends are free when the hold has an explicit pole.
			active[i] = true
		elseif not clears(frame, 0) then
			-- Spread the correction across the approach and recovery.
			for index = math.max(1, i - 4), math.min(#frames, i + 4) do
				active[index] = true
			end
		end
	end
	if not next(active) then
		return
	end
	local side = if limb[1].part1.Name == "LeftUpperArm" then -1 else 1
	choose(frames, active, clears, side)

	-- Relax neighbouring joint speeds in both directions. Give the shoulder
	-- more weight because its turn carries the entire forearm. Keep a small
	-- pull towards the original bend and never cross the rest floor.
	for pass = 1, PASSES do
		for k = 1, #frames do
			local i = if pass % 2 == 1 then k else #frames - k + 1
			local frame = frames[i]
			if not active[i] or frame.fixed then
				continue
			end
			local weight = BEND_WEIGHT
			local change = -BEND_WEIGHT * ((frame.angle + math.pi) % (2 * math.pi) - math.pi)
			for _, j in { i - 1, i + 1 } do
				if not frames[j] then
					continue
				end
				local other = frames[j].turns
				weight += SHOULDER_WEIGHT + 1
				change += SHOULDER_WEIGHT * toward(frame.upperAxis, frame.turns[1], other[1])
				change -= toward(frame.wristAxis, frame.turns[3], other[3])
			end
			local target = frame.angle + change / weight
			if not clears(frame, target) then
				target = boundary(frame, frame.angle, target)
			end
			if math.abs(target - frame.angle) > 1e-5 then
				turn(frame, target)
			end
		end
	end
end

return ArmSupport
