--!strict
-- Body operations on a standard R6 rig: the floor, aiming and follow-through, and the
-- checks of the pose. Each limb is one part on one joint, turned in its own frame.
-- Run with: lune run plugin/test/editing/curves/r6body.test.luau

local Kit = require("./kit")

local blank = Kit.blank
local Curves = Kit.Curves
local Pose = Kit.Pose
local REAL6 = Kit.REAL6
local Rig = Kit.Rig
local keysOf = Kit.keysOf
local placedAt6 = Kit.placedAt6
local realRun6 = Kit.realRun6
local roblox = Kit.roblox
local Validate = Kit.Validate

local check, case, finish = Kit.suite("R6 body")

local scan = { joints = REAL6 } :: any
local identity = roblox.CFrame.new()

-- The lowest point of the given parts at a time: the lowest corner of each part's box, as
-- a classic R6 part is drawn, square-cornered.
local function lowestOf(clip: any, time: number, names: { string }): number
	local placed = placedAt6(clip, time)
	local lowest = math.huge
	for _, name in names do
		local half = REAL6[name].part1.Size / 2
		for _, x in { -1, 1 } do
			for _, y in { -1, 1 } do
				for _, z in { -1, 1 } do
					local corner =
						placed[name]:PointToWorldSpace(roblox.Vector3.new(x * half.X, y * half.Y, z * half.Z))
					lowest = math.min(lowest, corner.Y)
				end
			end
		end
	end
	return lowest
end
local FLOOR = lowestOf(blank(), 0, Rig.R6_ORDER)

-- The torso's position channel that moves it straight up, and its sign: the root joint is
-- turned in its own frame, so up is not its Y.
local function upChannel(): (string, number)
	local c0 = Rig.rest(REAL6.Torso)
	local up = c0:VectorToObjectSpace(roblox.Vector3.new(0, 1, 0))
	for index, letter in { "x", "y", "z" } do
		local share = ({ up.X, up.Y, up.Z })[index]
		if math.abs(share) > 0.5 then
			return `position.{letter}`, if share > 0 then 1 else -1
		end
	end
	error("no up channel")
end

-- Torso lowered by `depth` at the middle of a second, so the straight legs go into the floor.
local function sunk(depth: number): any
	local channel, sign = upChannel()
	local axis = string.sub(channel, -1)
	local position = { 0, 0, 0 }
	position[({ x = 1, y = 2, z = 3 })[axis]] = -depth * sign
	local clip = blank()
	realRun6(clip, {
		{ type = "set_key", joint = "Torso", time = 0, position = { 0, 0, 0 } },
		{ type = "set_key", joint = "Torso", time = 0.5, position = position },
		{ type = "set_key", joint = "Torso", time = 1, position = { 0, 0, 0 } },
		{ type = "auto_tangents", time_from = 0, time_to = 1 },
	})
	return clip
end

-- The torso's position keys for a move in the room's directions (x right, y up, z back).
local function torsoBy(x: number, y: number, z: number): { number }
	local c0 = Rig.rest(REAL6.Torso)
	local local_ = c0:VectorToObjectSpace(roblox.Vector3.new(x, y, z))
	return { local_.X, local_.Y, local_.Z }
end

-- Where the far end of an R6 limb is: the bottom of a leg, or a hand.
local function endAt(clip: any, time: number, part: string): any
	local placed = placedAt6(clip, time)
	return placed[part]:PointToWorldSpace(roblox.Vector3.new(0, -REAL6[part].part1.Size.Y / 2, 0))
end

-- The torso stepping forward and back over a second, standing at rest height.
local function stepping(): any
	local clip = blank()
	realRun6(clip, {
		{ type = "set_key", joint = "Torso", time = 0, position = torsoBy(0, 0, 0.3) },
		{ type = "set_key", joint = "Torso", time = 0.5, position = torsoBy(0, 0, -0.5) },
		{ type = "set_key", joint = "Torso", time = 1, position = torsoBy(0, 0, 0.3) },
		{ type = "auto_tangents", time_from = 0, time_to = 1 },
	})
	return clip
end

local function farthest(clip: any, part: string, point: any, from: number, to: number): number
	local worst = 0
	for frame = math.round(from * 30), math.round(to * 30) do
		worst = math.max(worst, (endAt(clip, frame / 30, part) - point).Magnitude)
	end
	return worst
end

case("the R6 rig stands as a character does", function()
	local placed = placedAt6(blank(), 0)
	check("head above the torso", placed.Head.Position.Y > placed.Torso.Position.Y + 1.4)
	check("legs below", placed["Left Leg"].Position.Y < placed.Torso.Position.Y - 1.9)
	check("right arm on the right", placed["Right Arm"].Position.X > 1.4 and placed["Left Arm"].Position.X < -1.4)
	check("the floor under the legs", math.abs(FLOOR + 3) < 0.01, FLOOR)
	local info = Curves.capabilities(REAL6)
	for _, op in
		{ "place_on_floor", "clear_floor", "aim", "overlap", "pin", "repin", "forget_contacts", "nudge", "pose_beat" }
	do
		check("offered on R6: " .. op, table.find(info.curves, op) ~= nil)
	end
end)

case("place_on_floor raises the torso until the legs stand on the floor", function()
	local clip = sunk(0.4)
	check("before, the legs are in the floor", lowestOf(clip, 0.5, Rig.R6_ORDER) < FLOOR - 0.3)
	local changed = realRun6(clip, { { type = "place_on_floor", time_from = 0, time_to = 1 } }) :: any
	check("frames moved", (changed.frames_moved or 0) > 10, changed.frames_moved)
	local worst = 0
	for frame = 0, 30 do
		worst = math.max(worst, math.abs(lowestOf(clip, frame / 30, Rig.R6_ORDER) - FLOOR))
	end
	check("on the floor at every frame", worst < 0.01, worst)
	check("the torso's keys were written", #keysOf(clip, "Torso", (upChannel())) > 3)
end)

case("clear_floor lifts an R6 leg by turning it at the hip", function()
	local clip = sunk(0.4)
	local changed = realRun6(clip, {
		{ type = "clear_floor", part = "Right Leg", time_from = 0, time_to = 1, clearance = 0.05 },
	}) :: any
	check("frames lifted", (changed.frames_lifted or 0) > 5, changed.frames_lifted)
	check("all reached", (changed.frames_out_of_reach or 0) == 0, changed.frames_out_of_reach)
	local low = math.huge
	for frame = 0, 30 do
		low = math.min(low, lowestOf(clip, frame / 30, { "Right Leg" }))
	end
	check("the leg stays clear", low > FLOOR + 0.05 - 0.005, low - FLOOR)

	-- Lifted well clear, the leg tilts, and its square corner is what must clear the floor.
	local high = sunk(0.4)
	realRun6(high, { { type = "clear_floor", part = "Right Leg", time_from = 0, time_to = 1, clearance = 0.3 } })
	local highest = math.huge
	for frame = 0, 30 do
		highest = math.min(highest, lowestOf(high, frame / 30, { "Right Leg" }))
	end
	check("its corner clears by the clearance", highest > FLOOR + 0.3 - 0.005, highest - FLOOR)
	check("R6 limbs are square-cornered", REAL6["Right Leg"].sharp == true and REAL6.Torso.sharp == true)
	check("the other leg is left in the floor", lowestOf(clip, 0.5, { "Left Leg" }) < FLOOR - 0.3)
	check(
		"only the hip turned",
		#keysOf(clip, "Right Leg", "rotation.x") + #keysOf(clip, "Right Leg", "rotation.z") > 0
	)

	local ok, problem =
		pcall(Curves.check, { { type = "clear_floor", part = "RightFoot", time_from = 0, time_to = 1 } }, REAL6)
	check(
		"an R15 part is refused with the R6 names",
		not ok and string.find(problem.message, "Right Leg", 1, true) ~= nil
	)
end)

case("aim turns the R6 head to face a point", function()
	local clip = blank()
	realRun6(clip, {
		{ type = "set_key", joint = "Head", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
	})
	local target = { 6, 1.5, -4 }
	realRun6(clip, { { type = "aim", joint = "Head", target = target, time_from = 0, time_to = 1 } })
	local head = placedAt6(clip, 0.5).Head
	local toward = (roblox.Vector3.new(target[1], target[2], target[3]) - head.Position).Unit
	local off = math.deg(math.acos(math.clamp(head.LookVector:Dot(toward), -1, 1)))
	check("the head faces it", off < 1, off)
end)

case("overlap makes the R6 head and arms trail a torso turn", function()
	local function turning(): any
		local clip = blank()
		realRun6(clip, {
			{ type = "set_key", joint = "Torso", time = 0, rotation = { 0, 0, 0 } },
			{ type = "set_key", joint = "Torso", time = 0.3, rotation = { 0, 0, 70 } },
			{ type = "set_key", joint = "Torso", time = 1, rotation = { 0, 0, 70 } },
		})
		return clip
	end
	local original, clip = turning(), turning()
	realRun6(clip, { { type = "overlap", joints = { "Head", "Left Arm", "Right Arm" }, time_from = 0, time_to = 1 } })
	local lag = 0
	for frame = 0, 30 do
		lag = math.max(lag, Kit.turnBetween(placedAt6(original, frame / 30).Head, placedAt6(clip, frame / 30).Head))
	end
	check("the head lags the turn", lag > 5, lag)
	local before, after = placedAt6(original, 0.3), placedAt6(clip, 0.3)
	local settled = Kit.turnBetween(placedAt6(original, 1).Head, placedAt6(clip, 1).Head)
	check("and settles", settled < 1, settled)
	check("the torso is untouched", Kit.turnBetween(before.Torso, after.Torso) < 1e-6)
end)

case("pin holds an R6 foot by turning the leg at the hip, and fit_hips lowers the torso", function()
	local clip = stepping()
	local start = endAt(clip, 0, "Left Leg")
	local changed = realRun6(clip, { { type = "pin", part = "Left Leg", time_from = 0, time_to = 1 } }) :: any
	check("every frame pinned", changed.frames_pinned == 31, changed.frames_pinned)
	-- A rigid leg is too short for the foot where the torso has moved on: out of reach,
	-- and said so.
	check("out of reach where the torso moved on", (changed.frames_out_of_reach or 0) > 10, changed.frames_out_of_reach)
	check("the leg turned toward it", (endAt(clip, 0.5, "Left Leg") - start).Magnitude < 0.2)

	local fitted = stepping()
	local result = realRun6(fitted, {
		{ type = "pin", part = "Left Leg", time_from = 0, time_to = 1, fit_hips = true },
	}) :: any
	check("reached with the hips lowered", (result.frames_out_of_reach or 0) == 0, result.frames_out_of_reach)
	check("hips lowered", (result.frames_hips_lowered or 0) > 10, result.frames_hips_lowered)
	check(
		"the foot stays put",
		farthest(fitted, "Left Leg", start, 0, 1) < 0.002,
		farthest(fitted, "Left Leg", start, 0, 1)
	)
	local channel = upChannel()
	check("the torso's height was keyed", #Kit.keysOf(fitted, "Torso", channel) > 3)
end)

case("pin puts an R6 hand at a point", function()
	local clip = stepping()
	local arm = REAL6["Right Arm"]
	local c0, c1 = Rig.rest(arm)
	local shoulder = placedAt6(clip, 0).Torso:PointToWorldSpace(c0.Position)
	-- Out in front of the shoulder by the arm's length from its joint to the hand.
	local length = c1:PointToObjectSpace(roblox.Vector3.new(0, -arm.part1.Size.Y / 2, 0)).Magnitude
	local point = shoulder + roblox.Vector3.new(0, 0, -length)
	local changed = realRun6(clip, {
		{ type = "pin", part = "Right Arm", time_from = 0, time_to = 0, position = { point.X, point.Y, point.Z } },
	}) :: any
	local off = (endAt(clip, 0, "Right Arm") - point).Magnitude
	check("the hand is there", off < 0.002, off)
	check("reached", (changed.frames_out_of_reach or 0) == 0, changed.frames_out_of_reach)

	local far = blank()
	local missed = realRun6(far, {
		{ type = "set_key", joint = "Right Arm", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "Right Arm", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "Right Arm", time_from = 0, time_to = 1, position = { 8, 0, -2 } },
	}) :: any
	check("a point beyond reach is said so", missed.frames_out_of_reach == 31, missed.frames_out_of_reach)
	local still = placedAt6(far, 0.5).Torso:PointToWorldSpace(c0.Position)
	local toward = (roblox.Vector3.new(8, 0, -2) - still).Unit
	local pointing = (endAt(far, 0.5, "Right Arm") - still).Unit
	check("and the arm points at it", toward:Dot(pointing) > 0.999, toward:Dot(pointing))
end)

case("an R6 arm raised to a point turns the least way, and smoothly as the point moves", function()
	local arm = REAL6["Right Arm"]
	local c0, c1 = Rig.rest(arm)
	local length = c1:PointToObjectSpace(roblox.Vector3.new(0, -arm.part1.Size.Y / 2, 0)).Magnitude
	local rest = blank()
	realRun6(rest, { { type = "set_key", joint = "Torso", time = 0, position = { 0, 0, 0 } } })
	local shoulder = placedAt6(rest, 0).Torso:PointToWorldSpace(c0.Position)
	-- Straight out in front: the hanging arm swings up, its front turning to face up.
	local point = shoulder + roblox.Vector3.new(0, 0, -length)
	realRun6(rest, {
		{ type = "pin", part = "Right Arm", time_from = 0, time_to = 0, position = { point.X, point.Y, point.Z } },
	})
	local front = placedAt6(rest, 0)["Right Arm"].LookVector
	check("its front faces up, not to the side", front.Y > 0.9, front)

	-- The torso rising past the shoulder's height while the hand is held in front: the
	-- arm sweeps through pointing straight ahead without a jump about its length.
	local clip = blank()
	realRun6(clip, {
		{ type = "set_key", joint = "Torso", time = 0, position = torsoBy(0, 0.3, 0) },
		{ type = "set_key", joint = "Torso", time = 1, position = torsoBy(0, -0.3, 0) },
		{ type = "pin", part = "Right Arm", time_from = 0, time_to = 1, position = { 1, 0.2, -1.5 } },
	})
	local largest = 0
	local before = placedAt6(clip, 0)["Right Arm"]
	for frame = 1, 30 do
		local now = placedAt6(clip, frame / 30)["Right Arm"]
		local _, angle = (before:Inverse() * now):ToAxisAngle()
		largest = math.max(largest, math.deg(math.abs(angle)))
		before = now
	end
	check("no frame turns the arm far", largest < 5, largest)
end)

case("on_floor stands an R6 leg on the floor, facing as it did", function()
	local clip = stepping()
	realRun6(
		clip,
		{ { type = "pin", part = "Right Leg", time_from = 0, time_to = 1, on_floor = true, fit_hips = true } }
	)
	local worst = 0
	for frame = 0, 30 do
		worst = math.max(worst, math.abs(endAt(clip, frame / 30, "Right Leg").Y - FLOOR))
	end
	check("its end on the floor", worst < 0.01, worst)
	local look = placedAt6(clip, 0.5)["Right Leg"].LookVector
	check("still facing forward", look.Z < -0.9, look)
end)

case("repin holds an R6 contact again after the clip changed", function()
	local clip = blank()
	realRun6(clip, {
		{ type = "set_key", joint = "Torso", time = 0, position = { 0, 0, 0 } },
		{ type = "set_key", joint = "Torso", time = 1, position = { 0, 0, 0 } },
	})
	local start = endAt(clip, 0, "Left Leg")
	local pinned = realRun6(clip, { { type = "pin", part = "Left Leg", time_from = 0, time_to = 1 } }) :: any
	check("remembered", pinned.contacts_remembered == 1, pinned.contacts_remembered)
	-- Turning the leg away and pinning again: the remembered foot comes back.
	realRun6(clip, {
		{ type = "set_key", joint = "Left Leg", time = 0.5, rotation = { 0, 0, 30 } },
		{ type = "repin" },
	})
	local off = farthest(clip, "Left Leg", start, 0, 1)
	check("the foot is back", off < 0.002, off)
	-- With the torso moved on, the rigid leg cannot reach, and the repin says so.
	local moved = realRun6(clip, {
		{ type = "set_key", joint = "Torso", time = 0.5, position = torsoBy(0, 0, -0.5) },
		{ type = "repin" },
	}) :: any
	check("out of reach said", (moved.frames_out_of_reach or 0) > 0, moved.frames_out_of_reach)
	realRun6(clip, { { type = "forget_contacts" } })
	local again = realRun6(clip, { { type = "repin" } }) :: any
	check("forgotten", (again.contacts_pinned or 0) == 0, again.contacts_pinned)
end)

case("nudge moves an R6 hand by turning the arm", function()
	local clip = blank()
	realRun6(clip, {
		{ type = "set_key", joint = "Right Arm", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "Right Arm", time = 1, rotation = { 0, 0, 0 } },
	})
	local before = endAt(clip, 0.5, "Right Arm")
	local changed = realRun6(
		clip,
		{ { type = "nudge", part = "Right Arm", time_from = 0, time_to = 1, offset = { 0, 0, -0.5 } } }
	) :: any
	local moved = endAt(clip, 0.5, "Right Arm") - before
	check("forward", moved.Z < -0.45, moved)
	-- Swinging forward lifts a rigid arm a little: the hand cannot stay level. That is said
	-- as how far along the arm it was, not as out of reach.
	check("not out of reach", (changed.frames_out_of_reach or 0) == 0, changed.frames_out_of_reach)
	local said = changed.largest_along_limb_studs or 0
	check("the lift is said", said > 0.05 and said < 0.1, said)
end)

case("pin and nudge on R6 refuse what an R6 limb does not have", function()
	local function refusal(operation: any): string
		local ok, problem = pcall(Curves.check, { operation }, REAL6)
		return if ok then "" else problem.message
	end
	check(
		"R15 names",
		string.find(refusal({ type = "pin", part = "LeftFoot", time_from = 0, time_to = 1 }), "Left Leg", 1, true)
			~= nil
	)
	for _, field in { "pole", "soft", "pivot", "swivel", "match_velocity", "keep" } do
		local operation: any = { type = "pin", part = "Left Leg", time_from = 0, time_to = 1, fit_hips = true }
		operation[field] = if field == "pole"
			then { 0, 0, -1 }
			elseif field == "soft" then 0.05
			elseif field == "pivot" then "toe"
			elseif field == "keep" then { "Right Leg" }
			else true
		check("refused: " .. field, string.find(refusal(operation), "R6 limb", 1, true) ~= nil, refusal(operation))
	end
	check(
		"R6 names on R15",
		refusal({ type = "pin", part = "Left Leg", time_from = 0, time_to = 1 }) == ""
			and string.find(
					(function()
						local ok, problem = pcall(
							Curves.check,
							{ { type = "pin", part = "Left Leg", time_from = 0, time_to = 1 } },
							Kit.REAL
						)
						return if ok then "" else problem.message
					end)(),
					"LeftFoot",
					1,
					true
				)
				~= nil
	)
end)

case("an R6 hand held against the torso stays there as the torso turns", function()
	local clip = blank()
	realRun6(clip, {
		{ type = "set_key", joint = "Torso", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "Torso", time = 1, rotation = { 0, 0, 40 } },
	})
	local before = placedAt6(clip, 0)
	local against = before.Torso:PointToObjectSpace(endAt(clip, 0, "Right Arm"))
	local changed = realRun6(clip, {
		{ type = "pin", part = "Right Arm", time_from = 0, time_to = 1, relative_to = "Torso" },
	}) :: any
	check("reached", (changed.frames_out_of_reach or 0) == 0, changed.frames_out_of_reach)
	local worst = 0
	for frame = 0, 30 do
		local torso = placedAt6(clip, frame / 30).Torso
		worst = math.max(worst, (torso:PointToObjectSpace(endAt(clip, frame / 30, "Right Arm")) - against).Magnitude)
	end
	check("the hand keeps its place on the torso", worst < 0.002, worst)

	local floored = sunk(0.4)
	realRun6(floored, { { type = "place_on_floor", time_from = 0, time_to = 1, parts = { "Left Leg", "Right Leg" } } })
	local low = lowestOf(floored, 0.5, { "Left Leg", "Right Leg" })
	check("place_on_floor takes R6 parts", math.abs(low - FLOOR) < 0.01, low - FLOOR)
end)

case("mirroring an R6 clip carries its contacts to the other side", function()
	local clip = blank()
	realRun6(clip, {
		{ type = "set_key", joint = "Torso", time = 0, position = { 0, 0, 0 } },
		{ type = "set_key", joint = "Torso", time = 1, position = { 0, 0, 0 } },
		{ type = "pin", part = "Left Leg", time_from = 0, time_to = 1 },
	})
	local mirrored = realRun6(clip, { { type = "mirror", mode = "left_to_right" } }) :: any
	local after = realRun6(clip, { { type = "repin", parts = { "Right Leg" } } }) :: any
	check("the right leg has the copied contact", after.contacts_pinned == 1, after.contacts_pinned)
	check("mirrored", mirrored ~= nil)
	local ok = pcall(Curves.check, { { type = "repin", parts = { "RightFoot" } } }, REAL6)
	check("repin parts are R6 limbs", not ok)
end)

case("pose_beat on R6: the torso over a leg, a hand reaching, the head looking", function()
	local clip = blank()
	realRun6(clip, {
		{ type = "set_key", joint = "Torso", time = 0, position = { 0, 0, 0 } },
		{ type = "set_key", joint = "Torso", time = 1, position = { 0, 0, 0 } },
	})
	local before = placedAt6(clip, 0.5)
	local leftFoot, rightFoot = endAt(clip, 0.5, "Left Leg"), endAt(clip, 0.5, "Right Leg")
	local arm = REAL6["Right Arm"]
	local c0, c1 = Rig.rest(arm)
	local length = c1:PointToObjectSpace(roblox.Vector3.new(0, -arm.part1.Size.Y / 2, 0)).Magnitude
	local changed = realRun6(clip, {
		{
			type = "pose_beat",
			name = "Reach",
			frame = 15,
			support_foot = "Left Leg",
			support_weight = 0.5,
			look_at = { 4, 1, -6 },
		},
	}) :: any
	check("posed", changed.posed_beats and changed.posed_beats[1].frame == 15)
	local after = placedAt6(clip, 0.5)
	local moved = after.Torso.Position - before.Torso.Position
	check("the torso moved toward the left leg", moved.X < -0.2, moved)
	check("the left foot stayed", (endAt(clip, 0.5, "Left Leg") - leftFoot).Magnitude < 0.002)
	-- A rigid leg cannot shorten, so the torso tilts. An R6 hip is at the torso's outer
	-- edge, outside its leg's end, so moving left takes the left hip further across from
	-- its leg's end: it drops, the right one rises, and both legs keep their ends.
	local right = (endAt(clip, 0.5, "Right Leg") - rightFoot).Magnitude
	check("the right foot stayed", right < 0.002, right)
	check("nothing out of reach", (changed.frames_out_of_reach or 0) == 0, changed.frames_out_of_reach)
	local leftHip = after.Torso:PointToWorldSpace(roblox.Vector3.new(-1, -1, 0))
	local rightHip = after.Torso:PointToWorldSpace(roblox.Vector3.new(1, -1, 0))
	check("the left hip below the right", leftHip.Y < rightHip.Y - 0.05, leftHip.Y - rightHip.Y)
	local worst = math.huge
	for _, name in { "Left Leg", "Right Leg" } do
		worst = math.min(worst, lowestOf(clip, 0.5, { name }))
	end
	check("neither leg in the floor beyond its tilt", worst > FLOOR - 0.1, worst - FLOOR)

	-- All the weight on the left leg: the torso goes right over it, still on both legs.
	local full = blank()
	realRun6(full, {
		{ type = "set_key", joint = "Torso", time = 0, position = { 0, 0, 0 } },
		{ type = "set_key", joint = "Torso", time = 1, position = { 0, 0, 0 } },
	})
	local whole = realRun6(full, {
		{ type = "pose_beat", name = "Over", frame = 15, support_foot = "Left Leg" },
	}) :: any
	check("on one leg, nothing out of reach", (whole.frames_out_of_reach or 0) == 0, whole.frames_out_of_reach)
	local stayed = math.max(
		(endAt(full, 0.5, "Left Leg") - leftFoot).Magnitude,
		(endAt(full, 0.5, "Right Leg") - rightFoot).Magnitude
	)
	check("on one leg, both feet stayed", stayed < 0.002, stayed)
	local head = after.Head
	local toward = (roblox.Vector3.new(4, 1, -6) - head.Position).Unit
	check("the head looks at the point", head.LookVector:Dot(toward) > 0.999, head.LookVector:Dot(toward))

	-- A reach to a point the arm's length in front of the shoulder.
	local shoulder = after.Torso:PointToWorldSpace(c0.Position)
	local point = shoulder + roblox.Vector3.new(0, 0, -length)
	local reached = realRun6(clip, {
		{
			type = "pose_beat",
			name = "Reach",
			reach = { hand = "Right Arm", position = { point.X, point.Y, point.Z } },
		},
	}) :: any
	check("reached", (reached.frames_out_of_reach or 0) == 0, reached.frames_out_of_reach)
	local off = (endAt(clip, 0.5, "Right Arm") - point).Magnitude
	check("the hand is there", off < 0.002, off)
	check(
		"R15 names refused",
		not pcall(Curves.check, { { type = "pose_beat", name = "B", frame = 1, support_foot = "LeftFoot" } }, REAL6)
	)
end)

case("the pose checks on R6: an arm through the torso and a leg through the other", function()
	local function issues(clip: any): { [string]: number }
		return Validate.run(clip, { joints = REAL6 }, assert(Validate.thresholds({}))).counts
	end
	local function holding(joint: string, rotation: { number }): any
		local clip = blank()
		realRun6(clip, {
			{ type = "set_key", joint = joint, time = 0, rotation = rotation },
			{ type = "set_key", joint = joint, time = 1, rotation = rotation },
		})
		return clip
	end
	check("standing at rest is clean", issues(blank()).THROUGH_BODY == nil)
	-- Swing each limb about each of its axes until its middle goes into the torso or the
	-- other leg: some turn does, and that is found.
	local found = { arm = false, leg = false }
	for _, axis in { 1, 2, 3 } do
		for _, sign in { 1, -1 } do
			local rotation = { 0, 0, 0 }
			rotation[axis] = 70 * sign
			if issues(holding("Right Arm", rotation)).THROUGH_BODY then
				found.arm = true
			end
			rotation[axis] = 30 * sign
			if issues(holding("Right Leg", rotation)).THROUGH_BODY then
				found.leg = true
			end
		end
	end
	check("an arm swung into the torso", found.arm)
	check("a leg swung into the other", found.leg)
	check("no knees or elbows on R6", issues(holding("Right Arm", { 0, 0, -120 })).BENT_BACKWARD == nil)
end)

finish()
