--!strict
-- Run with lune run plugin/test/editing/curves/pinvelocity.test.luau
local Kit = require("./kit")
local ContactPlan = require("../../../src/Editing/CurveEdit/ContactPlan")
local PinBlend = require("../../../src/Editing/CurveEdit/PinBlend")
local Vector = Kit.roblox.Vector3
local check, case, finish = Kit.suite("pin velocity")

case("an approach and a release join the velocity on either side", function()
	local speed = Vector.new(0, 0, 2)
	local travel = Vector.new(1, 0, 0)
	local function free(time: number)
		return speed * time
	end
	for _, edge in { 0.2, 0.8 } do
		local target = Vector.new(0.5, 0, 1)
		local path = assert(PinBlend.path(free, 1, edge, 0.5, target, travel))
		local dt = if edge < 0.5 then 0.0001 else -0.0001
		check("free end", (path(edge) - free(edge)).Magnitude < 0.0001)
		check("contact", (path(0.5) - target).Magnitude < 0.0001)
		check("free speed", ((path(edge + dt) - path(edge)) / dt - speed).Magnitude < 0.01)
		check("floor speed", ((path(0.5) - path(0.5 - dt)) / dt - travel).Magnitude < 0.01)
	end
	check("no path without a blend", PinBlend.path(free, 1, 0, 0, speed, travel) == nil)
	local start = assert(PinBlend.path(free, 1, 0, 1, travel, Vector.new()))
	check("no preceding frame means a stationary start", (start(0.5) - travel * 0.5).Magnitude < 0.0001)
end)

case("a moving contact follows the fitted path on both sides and after a repin", function()
	local clip = Kit.squat(0.8)
	local function foot(i: number)
		return Kit.placedAt(clip, i / 30).LeftFoot.Position
	end
	local original = {}
	for i = 0, 30 do
		original[i] = foot(i)
	end
	local velocity = Vector.new(0, 0, 0.4)
	local changed = Kit.realRun(clip, {
		{
			type = "pin",
			part = "LeftFoot",
			at = 0,
			time_from = 0.4,
			time_to = 0.6,
			blend_in = 0.2,
			blend_out = 0.2,
			travel = { 0, 0, 0.4 },
			match_velocity = true,
		},
	})
	check("reachable", changed.frames_out_of_reach == 0)
	local function verify()
		for _, frame in { 5, 6, 24, 25 } do
			check("free motion", (foot(frame) - original[frame]).Magnitude < 0.001)
		end
		for _, edge in { 6, 24 } do
			local sign = if edge == 6 then 1 else -1
			local contact = edge + sign * 6
			local target = original[0] + velocity * (contact / 30)
			local speed = (original[edge] - original[edge - sign]) * (30 * sign)
			local halfway = (original[edge] + target) / 2 + (speed - velocity) * (sign * 0.2 / 8)
			check("cubic midpoint", (foot(edge + sign * 3) - halfway).Magnitude < 0.001)
			check("point meets moving floor", (foot(contact) - target).Magnitude < 0.001)
		end
	end
	verify()
	check("setting remembered", ContactPlan.load(clip).contacts[1].args.match_velocity == true)
	Kit.realRun(clip, { { type = "repin" } })
	verify()
end)

case("a rolling foot blends the toe, including while the heel lifts", function()
	local clip = Kit.squat(0.7)
	local size = Kit.REAL.LeftFoot.part1.Size
	local offset = Vector.new(0, -size.Y / 2, -size.Z / 2)
	local function toe(i: number)
		return Kit.placedAt(clip, i / 30).LeftFoot:PointToWorldSpace(offset)
	end
	local start, previous, held = toe(6), toe(5), toe(0)
	Kit.realRun(clip, {
		{
			type = "pin",
			part = "LeftFoot",
			pivot = "toe",
			roll = { 15, 25 },
			at = 0,
			on_floor = true,
			time_from = 0.4,
			time_to = 0.6,
			blend_in = 0.2,
			match_velocity = true,
		},
	})
	local halfway = (start + held) / 2 + (start - previous) * (6 / 8)
	check("toe follows the path", (toe(9) - halfway).Magnitude < 0.001)
	check("toe stays put", (toe(17) - held).Magnitude < 0.001)
end)

case("a contact spanning the loop seam keeps both blends when pinned again", function()
	local clip = Kit.squat(0.5)
	clip.Loop = true
	local function foot(i: number)
		return Kit.placedAt(clip, i / 30).LeftFoot.Position
	end
	local held = foot(0)
	local approach = (foot(21) + held) / 2 + (foot(21) - foot(20)) * (6 / 8)
	local release = (foot(9) + held) / 2 + (foot(9) - foot(10)) * (6 / 8)
	Kit.realRun(clip, {
		{
			type = "pin",
			part = "LeftFoot",
			time_from = 0.9,
			time_to = 0.1,
			on_floor = true,
			blend_in = 0.2,
			blend_out = 0.2,
			match_velocity = true,
		},
	})
	local function verify()
		check("approach before the seam", (foot(24) - approach).Magnitude < 0.001)
		check("release after the seam", (foot(6) - release).Magnitude < 0.001)
		check("seam closed", (foot(0) - foot(30)).Magnitude < 0.001)
		check("foot planted at the seam", (foot(0) - held).Magnitude < 0.001)
	end
	verify()
	Kit.realRun(clip, { { type = "repin" } })
	verify()
end)

case("invalid velocity requests are refused", function()
	local clip = Kit.squat(0.5)
	for _, value in { true, "yes" :: any } do
		local ok = pcall(Kit.realRun, clip, {
			{
				type = "pin",
				part = "LeftFoot",
				time_from = 0.3,
				time_to = 0.6,
				blend_in = if value == true then 0 else 0.1,
				match_velocity = value,
			},
		})
		check("needs a boolean and a blend", not ok)
	end
end)

finish()
