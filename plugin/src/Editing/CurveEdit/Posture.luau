--!strict
-- How the body holds together at every frame of a curve clip: a knee or elbow bent a way
-- it cannot go, a hand or foot passing through the body, and a body holding still with
-- its weight beyond what supports it. Each is a measurement of the pose, like the floor
-- checks beside it, not a judgement of how the motion looks.
--
-- The limits were set on 105 clips made with Keywright on a block R15 rig (2026-12-18):
-- walks, runs, idles, jumps, strikes, kicks, falls and reaches. Of those, the only knee or
-- elbow bent backward was an elbow folded 163 degrees the wrong way in a cross that a
-- person had marked down; the only parts passing through the body past the limit were
-- forearms in the head in two crosses, and none held still off balance.

local Pose = require("../../Rigs/Pose")
local Rig = require("../../Rigs/Rig")
local Roblox = require("../../Core/Roblox")
local Need = require("./Need")

local milliseconds = Need.milliseconds
local rounded = Need.rounded

local Posture = {}

-- A knee or elbow bends one way. Bent the other way, past its rest pose, by more than
-- this, it reads as broken: the good clips stayed within 9 degrees of rest.
Posture.BACKWARD_DEGREES = 15
-- Nor does it bend to the side. The good clips went up to 20 degrees, an elbow in a fall.
Posture.SIDEWAYS_DEGREES = 35
-- A hand or forearm whose middle is this far inside the head or the torso, or a foot or
-- shin this far inside the other leg, is passing through it, not touching it. A guard
-- that holds a hand against the face reached 0.12 studs.
Posture.THROUGH_STUDS = 0.15
-- Held still: the middle of the body, and every part on the floor, moving slower than
-- this, in studs a second, for BALANCE_FRAMES frames or more.
Posture.STILL_SPEED = 0.4
Posture.BALANCE_FRAMES = 8
-- How far beyond what supports it the middle of the body may be while held still.
Posture.BALANCE_STUDS = 0.15
-- A corner of a part on the floor this close to it is part of what supports the body.
local SUPPORT_HEIGHT = 0.25

-- Knees and elbows: the upper part, the lower part, the joint's name, and which way it
-- bends, as the sign of the lower part's lean toward the upper part's back (+Z).
local HINGES = {
	{ "LeftUpperLeg", "LeftLowerLeg", "left knee", 1 },
	{ "RightUpperLeg", "RightLowerLeg", "right knee", 1 },
	{ "LeftUpperArm", "LeftLowerArm", "left elbow", -1 },
	{ "RightUpperArm", "RightLowerArm", "right elbow", -1 },
}

-- Which parts may not pass into which. Upper arms are left out: raised beside the head,
-- as in a cheer, they meet its box without anything looking wrong. So are the thighs and
-- shins against the torso, which meet when the knees come up to the chest.
local R15_THROUGH = {
	{ { "LeftHand", "LeftLowerArm", "RightHand", "RightLowerArm" }, { "Head", "UpperTorso", "LowerTorso" } },
	{ { "LeftFoot", "LeftLowerLeg" }, { "RightUpperLeg", "RightLowerLeg", "RightFoot" } },
	{ { "RightFoot", "RightLowerLeg" }, { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" } },
}
local R6_THROUGH = {
	{ { "Left Arm", "Right Arm" }, { "Head", "Torso" } },
	{ { "Left Leg" }, { "Right Leg" } },
	{ { "Right Leg" }, { "Left Leg" } },
}

export type Frames = { { [string]: CFrame } }

-- How far a point is inside a part's box: positive inside, the distance to its nearest
-- face; negative outside.
local function inside(cframe: CFrame, size: Vector3, point: Vector3): number
	local here = cframe:PointToObjectSpace(point)
	return math.min(size.X / 2 - math.abs(here.X), size.Y / 2 - math.abs(here.Y), size.Z / 2 - math.abs(here.Z))
end

-- How a knee or elbow is bent: forward along the way it bends, and to the side, in degrees,
-- as the direction the lower part points in the upper part's frame.
-- To the side is the angle out of the plane the joint bends in, up to 90.
local function bend(placed: { [string]: CFrame }, upper: string, lower: string, way: number): (number, number)
	local along = placed[upper]:VectorToObjectSpace(-placed[lower].UpVector)
	local forward = math.deg(math.atan2(way * along.Z, -along.Y))
	local side = math.deg(math.atan2(along.X, math.sqrt(along.Y ^ 2 + along.Z ^ 2)))
	return forward, side
end

-- Past this far to the side, the bend along the joint's plane is too slight a share of the
-- turn to say which way it goes.
local PLANE_DEGREES = 60

-- Runs of consecutive frames for which `measure` gives a value, each reported once with
-- its largest value, when that was, and how many frames it holds. In a looping clip the
-- last frame is the first again, so a run that reaches the end and one from the start
-- are one run round the loop's end: its first frame is then after its last.
type Run = { first: number, last: number, worst: number, at: number, length: number }
local function runs(
	count: number,
	looping: boolean,
	measure: (frame: number) -> number?,
	each: (first: number, last: number, worst: number, at: number, length: number) -> ()
)
	local found: { Run } = {}
	local open: Run? = nil
	for frame = 1, count + 1 do
		local value = if frame <= count then measure(frame) else nil
		if value then
			if not open then
				open = { first = frame, last = frame, worst = value, at = frame, length = 0 }
			elseif value > (open :: Run).worst then
				(open :: Run).worst, (open :: Run).at = value, frame
			end
		elseif open then
			open.last = frame - 1
			open.length = open.last - open.first + 1
			table.insert(found, open)
			open = nil
		end
	end
	if looping and #found >= 2 and found[1].first == 1 and found[#found].last == count then
		local tail = table.remove(found) :: Run
		local head = found[1]
		head.length += tail.length - 1
		head.first = tail.first
		if tail.worst > head.worst then
			head.worst, head.at = tail.worst, tail.at
		end
	end
	for _, run in found do
		each(run.first, run.last, run.worst, run.at, run.length)
	end
end

-- The smallest convex outline around a set of points across the floor.
local function outline(points: { { number } }): { { number } }
	table.sort(points, function(a, b)
		return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])
	end)
	if #points < 3 then
		return points
	end
	local function turn(o: { number }, a: { number }, b: { number }): number
		return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1])
	end
	local lower, upper = {}, {}
	for _, point in points do
		while #lower >= 2 and turn(lower[#lower - 1], lower[#lower], point) <= 0 do
			table.remove(lower)
		end
		table.insert(lower, point)
	end
	for index = #points, 1, -1 do
		local point = points[index]
		while #upper >= 2 and turn(upper[#upper - 1], upper[#upper], point) <= 0 do
			table.remove(upper)
		end
		table.insert(upper, point)
	end
	table.remove(lower)
	table.remove(upper)
	for _, point in upper do
		table.insert(lower, point)
	end
	return lower
end

local function toSegment(point: { number }, a: { number }, b: { number }): number
	local dx, dz = b[1] - a[1], b[2] - a[2]
	local length = dx * dx + dz * dz
	local t = if length > 0 then math.clamp(((point[1] - a[1]) * dx + (point[2] - a[2]) * dz) / length, 0, 1) else 0
	return math.sqrt((a[1] + t * dx - point[1]) ^ 2 + (a[2] + t * dz - point[2]) ^ 2)
end

-- How far a point is outside an outline across the floor; 0 inside it.
local function beyond(point: { number }, shape: { { number } }): number
	if #shape == 1 then
		return math.sqrt((point[1] - shape[1][1]) ^ 2 + (point[2] - shape[1][2]) ^ 2)
	elseif #shape == 2 then
		return toSegment(point, shape[1], shape[2])
	end
	local within, nearest = true, math.huge
	for index = 1, #shape do
		local a, b = shape[index], shape[index % #shape + 1]
		if (b[1] - a[1]) * (point[2] - a[2]) - (b[2] - a[2]) * (point[1] - a[1]) < 0 then
			within = false
		end
		nearest = math.min(nearest, toSegment(point, a, b))
	end
	return if within then 0 else nearest
end

-- `frames` holds where every part is at each whole frame, from the first; `floor` is the
-- floor's height, as the contact checks take it.
function Posture.check(
	frames: Frames,
	joints: { [string]: any },
	floor: number,
	thresholds: { [string]: number },
	rate: number,
	looping: boolean,
	report: (issue: any) -> ()
)
	local count = #frames
	if count == 0 then
		return
	end
	local r6 = joints.Torso ~= nil
	local names = Rig.baseOrder(joints)
	-- Each part's box, for its weight and the floor, and the box it is drawn in, for
	-- passing through it: a head mesh is smaller than its part.
	local sizes: { [string]: Vector3 } = {}
	local drawn: { [string]: Vector3 } = {}
	for _, name in names do
		sizes[name] = joints[name].part1.Size
		drawn[name] = Pose.drawnSize(joints[name].part1)
	end
	local identity = Roblox.CFrame.new()
	local still: { [string]: CFrame } = {}
	for _, name in names do
		still[name] = identity
	end
	local rest = Pose.place({ joints = joints } :: any, still, identity)
	local function timeOf(frame: number): number
		return milliseconds((frame - 1) / rate)
	end
	local function during(first: number, last: number): string
		return `from {timeOf(first)} to {timeOf(last)} seconds{if first > last then " (round the loop's end)" else ""}`
	end

	-- Knees and elbows.
	if not r6 then
		for _, hinge in HINGES do
			local upper, lower, label, way = hinge[1], hinge[2], hinge[3], hinge[4]
			local restForward, restSide = bend(rest, upper, lower, way)
			-- The bend is followed from frame to frame, so a fold on past a half turn
			-- stays a fold and does not come round as bent the wrong way.
			local previous = restForward
			local backs: { number? } = {}
			for frame = 1, count do
				local forward, side = bend(frames[frame], upper, lower, way)
				if math.abs(side) <= PLANE_DEGREES then
					previous += (forward - previous + 180) % 360 - 180
					local back = restForward - previous
					backs[frame] = if back > Posture.BACKWARD_DEGREES then back else nil
				end
			end
			runs(count, looping, function(frame)
				return backs[frame]
			end, function(first, last, worst, at)
				report({
					code = "BENT_BACKWARD",
					severity = "warning",
					message = `The {label} bends the wrong way {during(first, last)}, up to {rounded(worst, 1)} degrees past its rest pose around {timeOf(
						at
					)} seconds: "{lower}" is turned the way the joint does not go. Bend it the other way, or less.`,
					joints = { lower },
					time = timeOf(at),
					time_from = timeOf(first),
					time_to = timeOf(last),
					measured = rounded(worst, 1),
					threshold = Posture.BACKWARD_DEGREES,
					unit = "degrees",
				})
			end)
			runs(count, looping, function(frame)
				local _, side = bend(frames[frame], upper, lower, way)
				local off = math.abs(side - restSide)
				return if off > Posture.SIDEWAYS_DEGREES then off else nil
			end, function(first, last, worst, at)
				report({
					code = "BENT_SIDEWAYS",
					severity = "warning",
					message = `The {label} bends to the side {during(first, last)}, up to {rounded(worst, 1)} degrees out of the line it bends in around {timeOf(
						at
					)} seconds, which it cannot do. Turn "{upper}" for the sideways part of the move, and bend "{lower}" only forward or back about its X axis.`,
					joints = { lower },
					time = timeOf(at),
					time_from = timeOf(first),
					time_to = timeOf(last),
					measured = rounded(worst, 1),
					threshold = Posture.SIDEWAYS_DEGREES,
					unit = "degrees",
				})
			end)
		end
	end

	-- Parts passing through the body. Two parts that may each pass into the other, as two
	-- shins crossing, are one finding, named by whichever is deeper in the other.
	type Pair = { a: string, b: string, ways: { { string } } }
	local crossing: { Pair } = {}
	local byKey: { [string]: Pair } = {}
	for _, group in if r6 then R6_THROUGH else R15_THROUGH do
		for _, part in group[1] do
			for _, into in group[2] do
				-- A rig built so that one already sits inside the other is left alone.
				if not drawn[part] or not drawn[into] or inside(rest[into], drawn[into], rest[part].Position) > 0 then
					continue
				end
				local key = if part < into then part .. "|" .. into else into .. "|" .. part
				local pair = byKey[key]
				if not pair then
					pair = { a = part, b = into, ways = {} }
					byKey[key] = pair
					table.insert(crossing, pair)
				end
				table.insert(pair.ways, { part, into })
			end
		end
	end
	for _, pair in crossing do
		-- The deeper way at each frame, kept so the worst frame can name it.
		local deeper: { [number]: { string } } = {}
		runs(count, looping, function(frame)
			local depth, way = -math.huge, pair.ways[1]
			for _, candidate in pair.ways do
				local part, into = candidate[1], candidate[2]
				local here = inside(frames[frame][into], drawn[into], frames[frame][part].Position)
				if here > depth then
					depth, way = here, candidate
				end
			end
			deeper[frame] = way
			return if depth > Posture.THROUGH_STUDS then depth else nil
		end, function(first, last, worst, at)
			local part, into = deeper[at][1], deeper[at][2]
			report({
				code = "THROUGH_BODY",
				severity = "warning",
				message = `"{part}" passes through "{into}" {during(first, last)}, its middle up to {rounded(worst, 3)} studs inside it around {timeOf(
					at
				)} seconds. Bring it out in front or to the side, or shorten the move; a pose strip from the front or side shows where.`,
				joints = { part, into },
				time = timeOf(at),
				time_from = timeOf(first),
				time_to = timeOf(last),
				measured = rounded(worst, 3),
				threshold = Posture.THROUGH_STUDS,
				unit = "studs",
			})
		end)
	end

	-- Balance. The middle of the body is its parts' middles, each weighed by the size of
	-- its box. What supports it is the outline across the floor of every part on the floor.
	local weight = 0
	for _, name in names do
		weight += sizes[name].X * sizes[name].Y * sizes[name].Z
	end
	local middles: { { number } } = {}
	local supports: { { { number } } } = {}
	local grounded: { { string } } = {}
	for frame = 1, count do
		local placed = frames[frame]
		local x, z = 0, 0
		local points: { { number } } = {}
		local touching: { string } = {}
		for _, name in names do
			local cframe, size = placed[name], sizes[name]
			local share = size.X * size.Y * size.Z / weight
			x += cframe.Position.X * share
			z += cframe.Position.Z * share
			local lowest = Pose.lowestOf(cframe, size, joints[name].sharp)
			if lowest - floor <= 0.4 * thresholds.floor_studs then
				table.insert(touching, name)
				for _, sx in { -0.5, 0.5 } do
					for _, sy in { -0.5, 0.5 } do
						for _, sz in { -0.5, 0.5 } do
							local corner =
								cframe:PointToWorldSpace(Roblox.Vector3.new(sx * size.X, sy * size.Y, sz * size.Z))
							if corner.Y - floor <= SUPPORT_HEIGHT then
								table.insert(points, { corner.X, corner.Z })
							end
						end
					end
				end
			end
		end
		middles[frame] = { x, z }
		supports[frame] = outline(points)
		grounded[frame] = touching
	end
	local function speed(frame: number, at: (frame: number) -> { number }): number
		local before, after = math.max(1, frame - 1), math.min(count, frame + 1)
		if after == before then
			return 0
		end
		local a, b = at(before), at(after)
		return math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2) * rate / (after - before)
	end
	runs(count, looping, function(frame)
		if #supports[frame] == 0 or speed(frame, function(f)
			return middles[f]
		end) >= Posture.STILL_SPEED then
			return nil
		end
		for _, name in grounded[frame] do
			local moving = speed(frame, function(f)
				local position = frames[f][name].Position
				return { position.X, position.Z }
			end)
			if moving >= Posture.STILL_SPEED then
				return nil
			end
		end
		local off = beyond(middles[frame], supports[frame])
		return if off > Posture.BALANCE_STUDS then off else nil
	end, function(first, last, worst, at, length)
		if length < Posture.BALANCE_FRAMES then
			return
		end
		report({
			code = "OFF_BALANCE",
			severity = "warning",
			message = `The body holds still {during(first, last)} with its weight up to {rounded(worst, 3)} studs beyond what supports it ({table.concat(
				grounded[at],
				", "
			)} on the floor) around {timeOf(at)} seconds: standing still like that, it would fall, unless something the check cannot see holds it up, as a seat. Move the hips over the support, widen the stance, or keep the body moving through the pose.`,
			joints = grounded[at],
			time = timeOf(at),
			time_from = timeOf(first),
			time_to = timeOf(last),
			measured = rounded(worst, 3),
			threshold = Posture.BALANCE_STUDS,
			unit = "studs",
		})
	end)
end

return Posture
