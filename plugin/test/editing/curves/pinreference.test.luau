--!strict
-- The pose for a pin comes from another clip. Its time is independent of the
-- edited clip's range, including across a loop or on a moving floor.
local Kit = require("./kit")
local Frames = require("../../../src/Editing/CurveEdit/Frames")
local ContactPlan = require("../../../src/Editing/CurveEdit/ContactPlan")
local Curves = Kit.Curves
local check, case, finish = Kit.suite("pin reference")

local function pin(clip: any, args: any, reference: any, at: number)
	local batch = { args }
	Curves.check(batch, Kit.REAL)
	local pose = Frames.transformsAt(Frames.readChannels(reference), at)
	return Curves.run(clip, batch, { joints = Kit.REAL, pinPoses = { idle = { [at] = pose } } })
end

local function stance(): any
	local clip = Kit.squat(0)
	Kit.realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", position = { 0.12, 0, -0.1 }, time = 0.5 },
		{ type = "set_key", joint = "LeftFoot", rotation = { 0, 25, 0 }, time = 0.5 },
	})
	return clip
end

case("a toe pivot uses the other foot's contact point and retains it on repin", function()
	local source = stance()
	local clip = Kit.squat(0.5)
	local size = Kit.REAL.LeftFoot.part1.Size
	local toe = Kit.roblox.Vector3.new(0, -size.Y / 2, -size.Z / 2)
	local target = Kit.placedAt(source, 0.5).LeftFoot:PointToWorldSpace(toe)
	local original = Kit.Digest.of(source)
	local result = pin(clip, {
		type = "pin",
		part = "LeftFoot",
		from_clip = "idle",
		at = 0.5,
		time_from = 0.3,
		time_to = 0.7,
		on_floor = true,
		pivot = "toe",
		swivel = true,
	}, source, 0.5)
	check("in reach", result.frames_out_of_reach == 0)
	check("reference unchanged", original == Kit.Digest.of(source))
	local function miss(): number
		local worst = 0
		for frame = 9, 21 do
			local actual = Kit.placedAt(clip, frame / 30).LeftFoot:PointToWorldSpace(toe)
			worst = math.max(worst, (actual - target).Magnitude)
		end
		return worst
	end
	check("toe stays on the point", miss() < 0.001, miss())
	Kit.realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0.5, position = { 0, -0.7, 0 } },
		{ type = "repin" },
	})
	check("no source is needed to repin", miss() < 0.001, miss())
end)

case("time in the other clip does not move a travelling target", function()
	local clip = Kit.squat(0.6)
	local source = stance()
	local target = Kit.placedAt(source, 0.5).LeftFoot
	pin(clip, {
		type = "pin",
		part = "LeftFoot",
		from_clip = "idle",
		at = 0.5,
		time_from = 0.3,
		time_to = 0.7,
		travel = {
			0,
			0,
			0.5,
		},
	}, source, 0.5)
	local first = Kit.placedAt(clip, 0.3).LeftFoot
	local last = Kit.placedAt(clip, 0.7).LeftFoot
	check("starts at time_from", (first.Position - target.Position).Magnitude < 0.001)
	check("holds the source turn", Kit.turnBetween(first, target) < 0.05)
	check("travels in the edited clip's time", math.abs(last.Position.Z - target.Position.Z - 0.2) < 0.001)
end)

case("a wrapped range keeps the time in the other clip", function()
	local clip = Kit.squat(0.12)
	Kit.realRun(clip, {
		{ type = "set_properties", loop = true },
		{ type = "add_offset", joint = "LowerTorso", time_from = 0, time_to = 1, position = { 0, -0.2, 0 } },
	})
	local source = stance()
	pin(
		clip,
		{ type = "pin", part = "LeftFoot", from_clip = "idle", at = 0.5, time_from = 0.8, time_to = 0.2 },
		source,
		0.5
	)
	local target = Kit.placedAt(source, 0.5).LeftFoot
	for _, t in { 0, 0.1, 0.9, 1 } do
		check(
			"stays on the target across the seam",
			(Kit.placedAt(clip, t).LeftFoot.Position - target.Position).Magnitude < 0.001
		)
	end
end)

case("a borrowed target does not follow the previous contact at a shared frame", function()
	local clip = Kit.squat(0.5)
	local source = stance()
	Kit.realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 0.5 } })
	pin(clip, { type = "pin", part = "LeftFoot", from_clip = "idle", time_from = 0.5, time_to = 0.7 }, source, 0)
	local contacts = ContactPlan.load(clip).contacts
	check("independent targets", #contacts == 2 and contacts[2].follows == nil)
	check(
		"default uses time zero",
		(Kit.placedAt(clip, 0.6).LeftFoot.Position - Kit.placedAt(source, 0).LeftFoot.Position).Magnitude < 0.001
	)
end)

case("bad references never fall back to this clip", function()
	for _, field in
		{
			{ from_clip = "" },
			{ from_clip = 12 },
			{ from_clip = "idle", position = { 0, 0, 0 } },
			{ from_clip = "missing" },
		}
	do
		local op: any = { type = "pin", part = "LeftFoot", time_from = 0, time_to = 1 }
		for k, v in field do
			op[k] = v
		end
		local ok, problem = pcall(Kit.realRun, Kit.squat(0.5), { op })
		check("invalid target rejected", not ok and problem.code == "INVALID_ARGUMENT")
	end
end)

finish()
