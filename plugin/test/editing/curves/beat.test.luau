--!strict

local Kit = require("./kit")

local check, case, finish = Kit.suite("pose_beat")
local at = 8 / 30
local target = { 0.8, 0.6, -0.95 }
local look = { 0, 2, -8 }
local Vector3 = Kit.roblox.Vector3

case("block a reach and plant the supporting foot through the approach", function()
	local clip = Kit.blank()
	local start = Kit.placedAt(clip, 0)
	local result = Kit.realRun(clip, {
		{
			type = "pose_beat",
			name = "Reach",
			frame = 8,
			support_foot = "LeftFoot",
			reach = { hand = "RightHand", position = target },
			look_at = look,
		},
		{ type = "pin", part = "LeftFoot", time_from = 0, time_to = at },
	})
	local pose = Kit.placedAt(clip, at)
	local foot = start.LeftFoot.Position
	check(
		"the weight shift keeps the stance width",
		(pose.RightFoot.Position - start.RightFoot.Position).Magnitude < 0.002
	)
	check(
		"hips over the supporting foot",
		math.abs(pose.LowerTorso.X - foot.X) < 0.002 and math.abs(pose.LowerTorso.Z - foot.Z) < 0.002
	)
	check("hand at the handle", (pose.RightHand.Position - Vector3.new(unpack(target))).Magnitude < 0.002)
	check("looking ahead", Kit.offAim(pose.Head, Vector3.new(unpack(look))) < 0.1)
	check("no unreachable frames", result.frames_out_of_reach == 0)
	check("reports the beat that was posed", result.posed_beats[1].name == "Reach" and result.posed_beats[1].frame == 8)
	for frame = 0, 8 do
		check(
			"foot stays put at frame " .. frame,
			(Kit.placedAt(clip, frame / 30).LeftFoot.Position - foot).Magnitude < 0.002
		)
	end
	local keys = Kit.keysOf(clip, "RightUpperArm", "rotation.x")
	check(
		"an ordinary arm key at the beat and one at rest",
		#keys == 2 and Kit.near(keys[1].time, 0) and Kit.near(keys[2].time, at)
	)
	check(
		"the hand starts reaching before the last frame",
		(Kit.placedAt(clip, at / 2).RightHand.Position - start.RightHand.Position).Magnitude > 0.1
	)
	check("the other arm has no authored keys", #Kit.keysOf(clip, "LeftUpperArm", "rotation.x") == 0)
	local markers = Kit.CurveStore.currentBackend().markers(Kit.CurveStore.markerCurve(clip, "Reach", false))
	check("named in the saved clip format", #markers == 1 and Kit.near(markers[1].time, at))
end)

case("a partial weight shift travels from the current hips and keeps both feet", function()
	for _, weight in { 0, 0.25, 0.5, 1 } do
		local clip = Kit.squat(0.5, 0.15)
		Kit.realRun(clip, {
			{ type = "set_key", joint = "RightUpperLeg", time = 0.5, rotation = { 20, 0, 0 } },
		})
		local before = Kit.placedAt(clip, 0.5)
		local result = Kit.realRun(clip, {
			{ type = "pose_beat", name = "Load", frame = 15, support_foot = "RightFoot", support_weight = weight },
		})
		local pose = Kit.placedAt(clip, 0.5)
		local wanted = before.LowerTorso.Position:Lerp(before.RightFoot.Position, weight)
		check("sideways", math.abs(pose.LowerTorso.X - wanted.X) < 0.002)
		check("forward", math.abs(pose.LowerTorso.Z - wanted.Z) < 0.002)
		for _, foot in { "LeftFoot", "RightFoot" } do
			check("foot held", (pose[foot].Position - before[foot].Position).Magnitude < 0.002)
			check("foot facing", Kit.turnBetween(pose[foot], before[foot]) < 0.01)
		end
		check("feet reachable", result.frames_out_of_reach == 0)
	end
end)

case("support weight requires a foot and a fraction", function()
	for _, weight in { -0.1, 1.1, "half" :: any, 0 / 0, 0.5 } do
		local ok = pcall(Kit.realRun, Kit.blank(), {
			{
				type = "pose_beat",
				name = "Lean",
				frame = 2,
				support_foot = if weight == 0.5 then nil else "RightFoot",
				support_weight = weight,
				look_at = look,
			},
		})
		check("invalid shift refused", not ok)
	end
end)

case("a weight shift keeps an already raised foot in its pose", function()
	local clip = Kit.blank()
	Kit.realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = at, rotation = { 35, 5, 0 } },
		{ type = "set_key", joint = "LeftLowerLeg", time = at, rotation = { -60, 0, 0 } },
	})
	local before = Kit.placedAt(clip, at)
	local changed =
		Kit.realRun(clip, { { type = "pose_beat", name = "Balance", frame = 8, support_foot = "RightFoot" } })
	local after = Kit.placedAt(clip, at)
	check("the pose is reachable", changed.frames_out_of_reach == 0)
	for _, name in { "LeftFoot", "RightFoot" } do
		check(name .. " keeps its position", (after[name].Position - before[name].Position).Magnitude < 0.002)
		check(name .. " keeps its turn", Kit.turnBetween(after[name], before[name]) < 0.1)
	end
end)

case("revise an existing marker and report an unreachable hand", function()
	local clip = Kit.blank()
	Kit.realRun(clip, {
		{ type = "set_marker", name = "Reach", value = "open door", time = at },
		{ type = "set_key", joint = "RightFoot", time = 1, rotation = { 6, 0, 0 } },
	})
	local before = Kit.keysOf(clip, "RightFoot", "rotation.x")
	local far = { 12, 1, -3 }
	local result = Kit.realRun(clip, {
		{ type = "set_properties", loop = false },
		{ type = "pose_beat", name = "Reach", reach = { hand = "RightHand", position = far } },
	})
	local miss = result.out_of_reach_by_operation[1]
	local actual = (Kit.placedAt(clip, at).RightHand.Position - Vector3.new(unpack(far))).Magnitude
	check("miss names the hand and edit", miss.part == "RightHand" and miss.operation == 1 and miss.cause == "too_far")
	check(
		"miss is measured in studs at the beat",
		math.abs(miss.largest_miss_studs - actual) < 0.002 and Kit.near(miss.from, at, 0.001)
	)
	local markers = Kit.CurveStore.currentBackend().markers(Kit.CurveStore.markerCurve(clip, "Reach", false))
	check(
		"marker and payload preserved",
		#markers == 1 and markers[1].value == "open door" and Kit.near(markers[1].time, at)
	)
	local after = Kit.keysOf(clip, "RightFoot", "rotation.x")
	check(
		"unrelated keys preserved",
		#after == #before and after[2].time == before[2].time and after[2].value == before[2].value
	)
end)

case("a revised pose keeps the turn and tangents already on its curve", function()
	local clip = Kit.blank()
	Kit.realRun(clip, {
		{ type = "set_key", joint = "Head", time = at, rotation = { 0, 360, 0 } },
		{ type = "set_key", joint = "Head", time = 0.5, rotation = { 0, 380, 0 } },
		{ type = "set_tangent", joint = "Head", time = at, channel = "rotation.y", ["in"] = 20, out = -45 },
		{ type = "pose_beat", name = "Glance", frame = 8, look_at = { 1, 2, -8 } },
	})
	local key = Kit.keysOf(clip, "Head", "rotation.y")[2]
	check("keeps the nearest full turn", math.abs(math.deg(key.value) - 360) < 20)
	check("keeps both tangents", Kit.near(key.left, math.rad(20)) and Kit.near(key.right, math.rad(-45)))
end)

case("a marker identifies one whole frame", function()
	local clip = Kit.blank()
	Kit.realRun(clip, {
		{ type = "set_marker", name = "Step", time = 0 },
		{ type = "set_marker", name = "Step", time = at },
		{ type = "set_marker", name = "Between", time = 0.25 },
	})
	for _, name in { "Missing", "Step", "Between" } do
		local ok, err = pcall(Kit.realRun, clip, { { type = "pose_beat", name = name, look_at = look } })
		check("refuses " .. name, not ok and err.code == "INVALID_ARGUMENT")
	end
	Kit.realRun(clip, { { type = "pose_beat", name = "Step", frame = 0, look_at = look } })
	check(
		"explicit frame selects repeated marker",
		#Kit.CurveStore.currentBackend().markers(Kit.CurveStore.markerCurve(clip, "Step", false)) == 2
	)
	for _, fields in
		{
			{ frame = -1, look_at = look },
			{ frame = 1.5, look_at = look },
			{ frame = 9001, look_at = look },
			{ frame = 0 },
			{ frame = 0, reach = { hand = "LeftHand" } },
			{ frame = 0, support_foot = "Head" },
		}
	do
		fields.type = "pose_beat"
		fields.name = "Reach"
		local ok, err = pcall(Kit.realRun, clip, { fields })
		check("refuses invalid pose", not ok and err.code == "INVALID_ARGUMENT")
	end
end)

finish()
