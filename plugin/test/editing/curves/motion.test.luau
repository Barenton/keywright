--!strict
-- Motion added on top of a clip: offsets, noise, aiming and overlap.
-- Run with: lune run plugin/test/editing/curves/motion.test.luau

local Kit = require("./kit")

local blank = Kit.blank
local Curves = Kit.Curves
local difference = Kit.difference
local hunch = Kit.hunch
local keysOf = Kit.keysOf
local lopsided = Kit.lopsided
local offAim = Kit.offAim
local placedAt = Kit.placedAt
local realRun = Kit.realRun
local refusal = Kit.refusal
local roblox = Kit.roblox
local sampleAll = Kit.sampleAll
local turnAndStop = Kit.turnAndStop
local turnBetween = Kit.turnBetween
local yaw = Kit.yaw

local check, case, finish = Kit.suite("motion")
case("aim turns a joint to face a point, or holds its facing", function()
	local target = roblox.Vector3.new(2, 1, -6)
	local clip = hunch()
	local changed =
		realRun(clip, { { type = "aim", joint = "Head", time_from = 0, time_to = 1, target = { 2, 1, -6 } } })
	check("every frame was aimed", changed.frames_aimed == 31, changed.frames_aimed)
	local worst = 0
	for frame = 0, 30 do
		worst = math.max(worst, offAim(placedAt(clip, frame / 30).Head, target))
	end
	check("the head faces the point at every frame", worst < 0.25, worst)

	local partial = hunch()
	local original = hunch()
	realRun(partial, { { type = "aim", joint = "Head", time_from = 0.3, time_to = 0.7, target = { 2, 1, -6 } } })
	local outside = 0
	for frame = 0, 30 do
		local time = frame / 30
		if time < 0.3 - 1 / 30 - 1e-6 or time > 0.7 + 1 / 30 + 1e-6 then
			outside = math.max(outside, difference(sampleAll(partial, time), sampleAll(original, time)))
		end
	end
	check("frames outside the range are unchanged", outside < 1e-6, outside)

	local half = hunch()
	realRun(half, { { type = "aim", joint = "Head", time_from = 0, time_to = 1, target = { 2, 1, -6 }, weight = 0.5 } })
	local before, after = offAim(placedAt(original, 0.5).Head, target), offAim(placedAt(half, 0.5).Head, target)
	check("half the weight turns it half way", math.abs(after - before / 2) < 0.5, `{before} to {after}`)

	local limited = hunch()
	realRun(limited, {
		{ type = "aim", joint = "Head", time_from = 0, time_to = 1, target = { 2, 1, -6 }, limit_degrees = 10 },
	})
	local most = 0
	for frame = 0, 30 do
		most = math.max(most, turnBetween(placedAt(limited, frame / 30).Head, placedAt(original, frame / 30).Head))
	end
	check("a limit caps the turn", most <= 10.3 and most > 9, most)

	local steady = hunch()
	local start = placedAt(steady, 0).Head
	realRun(steady, { { type = "aim", joint = "Head", time_from = 0, time_to = 1, hold = true } })
	local drift = 0
	for frame = 0, 30 do
		drift = math.max(drift, turnBetween(placedAt(steady, frame / 30).Head, start))
	end
	check("held, the head keeps its facing as the chest bends and turns", drift < 0.25, drift)
	check(
		"target and hold together are refused",
		refusal(
			steady,
			{ { type = "aim", joint = "Head", time_from = 0, time_to = 1, hold = true, target = { 0, 0, -1 } } }
		) ~= nil
	)
end)

case("overlap has a chain trail the body, swing on and settle", function()
	local arm = { "LeftHand", "LeftUpperArm", "LeftLowerArm" }
	local rigid = turnAndStop()
	local clip = turnAndStop()
	realRun(clip, { { type = "overlap", joints = arm, time_from = 0, time_to = 1.2, lag = 0.1, bounce = 0.5 } })
	local during, stiff = yaw(placedAt(clip, 0.15).LeftHand), yaw(placedAt(rigid, 0.15).LeftHand)
	check("mid-turn, the hand trails behind", math.abs(during) < math.abs(stiff) - 2, `{during} against {stiff}`)
	local furthest = 0
	for frame = 9, 30 do
		furthest = math.max(furthest, math.abs(yaw(placedAt(clip, frame / 30).LeftHand)))
	end
	check("after the chest stops, it swings past", furthest > 60.5, furthest)
	local settled = math.abs(math.abs(yaw(placedAt(clip, 1.2).LeftHand)) - 60)
	check("and settles where the chest left it", settled < 0.5, settled)
	check(
		"the chest itself is not touched",
		difference(
			{ Curves.evaluate(keysOf(clip, "UpperTorso", "rotation.y"), 0.2) },
			{ Curves.evaluate(keysOf(rigid, "UpperTorso", "rotation.y"), 0.2) }
		) < 1e-12
	)

	local calm = turnAndStop()
	realRun(calm, { { type = "overlap", joints = arm, time_from = 0, time_to = 1.2, lag = 0.1, bounce = 0 } })
	local most = 0
	for frame = 9, 36 do
		most = math.max(most, math.abs(yaw(placedAt(calm, frame / 30).LeftHand)))
	end
	check("with no bounce, it trails but does not swing past", most < 60.3, most)

	local loop = blank()
	realRun(loop, {
		{ type = "set_key", joint = "UpperTorso", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "UpperTorso", time = 0.5, rotation = { 0, 35, 0 } },
		{ type = "set_key", joint = "UpperTorso", time = 1, rotation = { 0, 0, 0 } },
		{ type = "set_properties", loop = true },
		{ type = "auto_tangents", time_from = 0, time_to = 1 },
		{ type = "overlap", joints = arm, time_from = 0, time_to = 1, lag = 0.15, bounce = 0.3 },
	})
	local seam = turnBetween(placedAt(loop, 0).LeftHand, placedAt(loop, 1).LeftHand)
	check("in a looping clip, it ends where it began", seam < 0.3, seam)
	local behind = turnBetween(placedAt(loop, 0).LeftHand, placedAt(loop, 0).UpperTorso)
	check("which, in a loop, is still trailing at the start", behind > 1, behind)
	check(
		"a lag out of bounds is refused",
		refusal(loop, { { type = "overlap", joints = arm, time_from = 0, time_to = 1, lag = 3 } }) ~= nil
	)
end)

case("overlap's limit keeps a fast, wide swing from bending the elbow backwards", function()
	-- The right arm thrown from behind the body to overhead in a tenth of a second, the
	-- elbow keyed nearly straight throughout.
	local function swing(): any
		local clip = blank()
		realRun(clip, {
			{ type = "set_key", joint = "RightUpperArm", time = 0, rotation = { -40, 0, 0 } },
			{ type = "set_key", joint = "RightUpperArm", time = 0.3, rotation = { -40, 0, 0 } },
			{ type = "set_key", joint = "RightUpperArm", time = 0.4, rotation = { 165, 0, 0 } },
			{ type = "set_key", joint = "RightUpperArm", time = 1, rotation = { 165, 0, 0 } },
			{ type = "set_key", joint = "RightLowerArm", time = 0, rotation = { 10, 0, 0 } },
			{ type = "set_key", joint = "RightLowerArm", time = 1, rotation = { 10, 0, 0 } },
			{ type = "auto_tangents", time_from = 0, time_to = 1 },
		})
		return clip
	end
	local arm = { "RightLowerArm", "RightHand" }
	local free = swing()
	local loose = realRun(
		free,
		{ { type = "overlap", joints = arm, time_from = 0, time_to = 1, lag = 0.08, bounce = 0.3 } }
	) :: any
	check(
		"without a limit, it trails far on a swing this fast",
		(loose.largest_overlap_degrees or 0) > 60,
		loose.largest_overlap_degrees
	)
	local held = swing()
	local limited = realRun(held, {
		{ type = "overlap", joints = arm, time_from = 0, time_to = 1, lag = 0.08, bounce = 0.3, limit_degrees = 30 },
	}) :: any
	check(
		"with a limit, no joint trails past it",
		(limited.largest_overlap_degrees or 999) <= 30.5,
		limited.largest_overlap_degrees
	)
	check("but it still trails", (limited.largest_overlap_degrees or 0) > 10, limited.largest_overlap_degrees)
	check(
		"limit_degrees must be over 0",
		refusal(swing(), { { type = "overlap", joints = arm, time_from = 0, time_to = 1, limit_degrees = 0 } }) ~= nil
	)
end)

case("the floor stops an arm that overlap trails down onto it", function()
	-- An arm swung down and stopped short of hanging, the hand just off the floor: trailing
	-- with bounce would swing it on, into the floor.
	local function slap(drop: number): any
		local clip = blank()
		realRun(clip, {
			{ type = "set_key", joint = "LowerTorso", time = 0, position = { 0, -drop, 0 } },
			{ type = "set_key", joint = "LeftUpperArm", time = 0, rotation = { 90, 0, 0 } },
			{ type = "set_key", joint = "LeftUpperArm", time = 0.25, rotation = { 40, 0, 0 } },
			{ type = "set_key", joint = "LeftUpperArm", time = 1, rotation = { 40, 0, 0 } },
			{ type = "auto_tangents", time_from = 0, time_to = 1 },
		})
		return clip
	end
	local arm = { "LeftUpperArm", "LeftLowerArm", "LeftHand" }
	local function lowest(clip: any): number
		local low = math.huge
		for frame = 0, 30 do
			low = math.min(low, Kit.lowestAt(clip, frame / 30, arm))
		end
		return low
	end
	local high = slap(1.5)
	local before = lowest(high)
	local free = realRun(
		high,
		{ { type = "overlap", joints = arm, time_from = 0, time_to = 1, lag = 0.15, bounce = 0.6 } }
	) :: any
	check("high above the floor, it swings on lower than keyed", lowest(high) < before - 0.1, before - lowest(high))
	check("and nothing is stopped", free.frames_stopped_by_floor == nil, free.frames_stopped_by_floor)

	local low = slap(2.1)
	check("low down, the clip keeps the hand off the floor", lowest(low) > Kit.FLOOR + 0.1)
	local held = realRun(
		low,
		{ { type = "overlap", joints = arm, time_from = 0, time_to = 1, lag = 0.15, bounce = 0.6 } }
	) :: any
	check("the floor stops it", (held.frames_stopped_by_floor or 0) > 0, held.frames_stopped_by_floor)
	check("so no part of the arm goes into the floor", lowest(low) > Kit.FLOOR - 0.003, lowest(low) - Kit.FLOOR)
	check("but it still trails", (held.largest_overlap_degrees or 0) > 5, held.largest_overlap_degrees)
end)

case("no part of a trailing arm ends lower than the floor or the clip, however it swings", function()
	local arm = { "LeftUpperArm", "LeftLowerArm", "LeftHand" }
	local function swing(drop: number, frames: number, keys: { [string]: { number } }): any
		local clip = blank()
		local operations: { any } = { { type = "set_key", joint = "LowerTorso", time = 0, position = { 0, -drop, 0 } } }
		for joint, angles in keys do
			table.insert(operations, { type = "set_key", joint = joint, time = 0, rotation = { angles[1], 0, 0 } })
			table.insert(
				operations,
				{ type = "set_key", joint = joint, time = frames / 30, rotation = { angles[2], 0, 0 } }
			)
			table.insert(operations, { type = "set_key", joint = joint, time = 1, rotation = { angles[2], 0, 0 } })
		end
		table.insert(operations, { type = "auto_tangents", time_from = 0, time_to = 1 })
		realRun(clip, operations)
		return clip
	end
	local function deepest(before: any, after: any): number
		local worst = 0
		for _, part in arm do
			for frame = 0, 30 do
				local allowed = math.min(Kit.FLOOR, Kit.lowestAt(before, frame / 30, { part }))
				worst = math.max(worst, allowed - Kit.lowestAt(after, frame / 30, { part }))
			end
		end
		return worst
	end
	-- A whole arm whipped up from behind, the body low: once the shoulder was stopped, the
	-- elbow and wrist swung on further than foreseen, and the hand went over a stud lower
	-- than the clip has it.
	local keys = { LeftUpperArm = { -90, 120 }, LeftLowerArm = { -90, 120 } }
	local whipped = swing(3.2, 5, keys)
	realRun(whipped, { { type = "overlap", joints = arm, time_from = 0, time_to = 1, lag = 0.12, bounce = 0.6 } })
	local below = deepest(swing(3.2, 5, keys), whipped)
	check("a whipped arm stays clear", below < 0.01, below)
	-- The shoulder and wrist trailing, the elbow between them left out: the wrist was
	-- measured on the elbow where the clip has it, not where the trailing shoulder takes it.
	keys = { LeftUpperArm = { 90, -30 }, LeftLowerArm = { -30, -60 } }
	local skipped = swing(2.2, 2, keys)
	realRun(skipped, {
		{
			type = "overlap",
			joints = { "LeftUpperArm", "LeftHand" },
			time_from = 0,
			time_to = 1,
			lag = 0.12,
			bounce = 0.6,
		},
	})
	below = deepest(swing(2.2, 2, keys), skipped)
	check("so does a hand beyond an elbow left out", below < 0.01, below)
end)

case("a trailing arm stopped by the floor moves on with its hand, in a fall made in Studio", function()
	-- The left arm slaps down beside the body as it lands on its back. Where the floor
	-- stops the upper or lower arm, the hand beyond it is measured where its own spring has
	-- it: measured as the clip turns it, the hand would sink where it doesn't, and pull
	-- the arm back toward the clip for a frame, so the hand jumped.
	local Fall = require("./fall")
	local Frames = require("../../../src/Editing/CurveEdit/Frames")
	local joints = Fall.joints()
	local function hand(clip: any, time: number): any
		local transforms = Frames.transformsAt(Frames.readChannels(clip), time)
		return Kit.Pose.place({ joints = joints } :: any, transforms, Kit.roblox.CFrame.new()).LeftHand.Position
	end
	local own = Fall.clip()
	local clip = Fall.clip()
	local operations = {
		{
			type = "overlap",
			joints = { "LeftUpperArm", "LeftLowerArm", "LeftHand" },
			time_from = 0.4,
			time_to = 0.9,
			lag = 0.12,
			bounce = 0.6,
			blend_out = 0.15,
		},
	}
	Kit.Curves.check(operations, joints)
	local changed = Kit.Curves.run(clip, operations, { joints = joints }) :: any
	check("the floor stops it", (changed.frames_stopped_by_floor or 0) > 0, changed.frames_stopped_by_floor)
	-- How far the hand trails behind where the clip has it changes little from one frame to
	-- the next: it was 0.23 studs where the hand jumped.
	local worst, last = 0, nil
	for frame = 10, 34 do
		local offset = hand(clip, frame / 30) - hand(own, frame / 30)
		if last then
			worst = math.max(worst, (offset - last).Magnitude)
		end
		last = offset
	end
	check("the hand trails without a jump", worst < 0.15, worst)
	local validation = Kit.Validate.run(clip, { joints = joints }, assert(Kit.Validate.thresholds({})))
	check("nor a POP", (validation.counts.POP or 0) == 0, validation.counts.POP)
end)

case("a turn too small to measure is no turn, as Studio gives it", function()
	-- Studio's ToAxisAngle gives these for a joint's spring at the turn it pulls toward,
	-- where the two differ only by rounding: no axis, and an angle. Its unit was NaN, and
	-- the spring of every joint beyond the first in a chain stopped for good.
	local Frames = require("../../../src/Editing/CurveEdit/Frames")
	local function given(axis: any, angle: number): any
		return {
			ToAxisAngle = function()
				return axis, angle
			end,
		}
	end
	local axis, angle = Frames.axisAngle(given(roblox.Vector3.new(0, 0, 0), 0.00048828125))
	check("no turn", angle == 0, angle)
	check("about an axis that has a unit", math.abs(axis.Unit.Magnitude - 1) < 1e-6, axis)
	local long, past = Frames.axisAngle(given(roblox.Vector3.new(0, 1, 0), 4.2586))
	check("a turn given the long way round is the short way", math.abs(past - (2 * math.pi - 4.2586)) < 1e-9, past)
	check("about the reversed axis", long.Y == -1, long)
end)

case("overlap stays stable on a long, stiff chain, and keeps a loop closed", function()
	-- Five joints with a very short lag make a stiff spring: it must settle once the arm stops.
	local chain = { "LowerTorso", "UpperTorso", "RightUpperArm", "RightLowerArm", "RightHand" }
	local stiff = blank()
	realRun(stiff, {
		{ type = "set_key", joint = "RightUpperArm", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "RightUpperArm", time = 0.1, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "RightUpperArm", time = 2, rotation = { 30, 0, 0 } },
		{ type = "auto_tangents", time_from = 0, time_to = 2 },
		{ type = "overlap", joints = chain, time_from = 0, time_to = 2, lag = 0.02, bounce = 0, weight = 0.5 },
	})
	local swing = 0
	for _, key in keysOf(stiff, "RightUpperArm", "rotation.x") do
		if key.time > 1.5 then
			swing = math.max(swing, math.abs(math.deg(key.value) - 30))
		end
	end
	check("a stiff chain settles after the arm stops", swing < 1, swing)
	-- A short loop with a long, springy lag: the springs settle into the cycle before the
	-- round that is kept, so the loop's end is its start.
	local loop = blank()
	loop.Loop = true
	local frame = 1 / 30
	realRun(loop, {
		{ type = "set_key", joint = "Head", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "Head", time = frame, rotation = { 90, 0, 0 } },
		{ type = "set_key", joint = "Head", time = 2 * frame, rotation = { 70, 0, 0 } },
		{ type = "set_key", joint = "Head", time = 3 * frame, rotation = { 50, 0, 0 } },
		{ type = "set_key", joint = "Head", time = 4 * frame, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "Head", time = 5 * frame, rotation = { 0, 0, 0 } },
		{ type = "auto_tangents", time_from = 0, time_to = 5 * frame },
		{
			type = "overlap",
			joints = { "Head" },
			time_from = 0,
			time_to = 5 * frame,
			lag = 0.5,
			bounce = 0.9,
			weight = 0.5,
			limit_degrees = 90,
		},
	})
	local keys = keysOf(loop, "Head", "rotation.x")
	local gap = math.abs(math.deg(keys[1].value - keys[#keys].value))
	check("the loop's end is its start", gap < 0.5, gap)
end)

case("add_offset adds a turn over a range, easing in and out", function()
	local original = lopsided()
	local clip = lopsided()
	realRun(clip, {
		{
			type = "add_offset",
			joint = "UpperTorso",
			time_from = 0.3,
			time_to = 0.6,
			rotation = { 15, 0, 0 },
			blend_in = 0.1,
			blend_out = 0.1,
		},
	})
	local function torso(c: any, time: number): number
		return Curves.evaluate(keysOf(c, "UpperTorso", "rotation.x"), time)
	end
	local inside, outside = 0, 0
	for frame = 0, 30 do
		local time = frame / 30
		local added = math.deg(torso(clip, time) - torso(original, time))
		if time >= 0.3 - 1e-6 and time <= 0.6 + 1e-6 then
			inside = math.max(inside, math.abs(added - 15))
		elseif time <= 0.2 + 1e-6 or time >= 0.7 - 1e-6 then
			outside = math.max(outside, math.abs(added))
		end
	end
	check("all of it inside the range", inside < 0.11, inside)
	check("none of it outside the blends", outside < 0.11, outside)
	local halfway = math.deg(torso(clip, 0.25) - torso(original, 0.25))
	check("part of it halfway into the blend", halfway > 3 and halfway < 12, halfway)
	check("other channels and joints are untouched", difference({
		Curves.evaluate(keysOf(clip, "UpperTorso", "rotation.y"), 0.5),
		Curves.evaluate(keysOf(clip, "Head", "rotation.x"), 0.5),
	}, { Curves.evaluate(keysOf(original, "UpperTorso", "rotation.y"), 0.5), 0 }) < 1e-9)
	check("and the result is not a key a frame", #keysOf(clip, "UpperTorso", "rotation.x") < 20)
end)

case("add_noise sways joints, the same for a seed, and loops in a looping clip", function()
	local function noisy(seed: number, loop: boolean): any
		local clip = blank()
		realRun(clip, {
			{ type = "set_key", joint = "Head", time = 0, rotation = { 0, 0, 0 } },
			{ type = "set_key", joint = "Head", time = 2, rotation = { 0, 0, 0 } },
			{ type = "set_properties", loop = loop },
			{
				type = "add_noise",
				joints = { "Head", "UpperTorso" },
				time_from = 0,
				time_to = 2,
				rotation_degrees = 5,
				frequency = 1,
				seed = seed,
			},
		})
		return clip
	end
	local clip = noisy(3, true)
	local largest = 0
	for frame = 0, 60 do
		for _, channel in { "rotation.x", "rotation.y", "rotation.z" } do
			largest = math.max(largest, math.abs(math.deg(Curves.evaluate(keysOf(clip, "Head", channel), frame / 30))))
		end
	end
	check("it moves", largest > 1, largest)
	check("no further than asked", largest <= 5.11, largest)
	local seam = 0
	for _, joint in { "Head", "UpperTorso" } do
		for _, channel in { "rotation.x", "rotation.y", "rotation.z" } do
			local keys = keysOf(clip, joint, channel)
			seam = math.max(seam, math.abs(math.deg(Curves.evaluate(keys, 0) - Curves.evaluate(keys, 2))))
		end
	end
	check("in a loop, it ends where it began", seam < 0.11, seam)
	check("the same seed gives the same sway", difference(sampleAll(noisy(3, true), 0.7), sampleAll(clip, 0.7)) < 1e-9)
	check("another seed another", difference(sampleAll(noisy(4, true), 0.7), sampleAll(clip, 0.7)) > 1e-3)
	check(
		"each joint sways its own way",
		math.abs(
			Curves.evaluate(keysOf(clip, "Head", "rotation.x"), 0.7)
				- Curves.evaluate(keysOf(clip, "UpperTorso", "rotation.x"), 0.7)
		) > 1e-4
	)
	check(
		"with nothing to add, it is refused",
		refusal(clip, { { type = "add_noise", joints = { "Head" }, time_from = 0, time_to = 1 } }) ~= nil
	)
end)

finish()
