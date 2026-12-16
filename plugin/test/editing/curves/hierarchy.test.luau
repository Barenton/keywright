--!strict
local Kit = require("./kit")
local Curves = Kit.Curves
local Operations = Kit.Operations
local check, case, finish = Kit.suite("rig hierarchy")
local joints: { [string]: any } = {}
for _, name in Kit.Rig.R6_ORDER do
	joints[name] = true
end
joints.Tail = { additional = true, part0 = { Name = "Torso" } }

case("the first curve and each later edit use the same hierarchy", function()
	local clip = Kit.blank()
	local operations = {
		{ type = "set_key", joint = "Head", time = 0.5, rotation = { 0, 60, 0 } },
		{ type = "set_keys", joint = "Tail", keys = { { frame = 15, rotation = { 30, 0, 0 } } } },
		{ type = "set_key", joint = "Left Arm", time = 0.5, position = { 0, 0.2, 0 } },
		{ type = "copy_pose", from = 0.5, to = 1 },
	}
	Curves.check(operations, joints)
	Curves.run(clip, operations, { joints = joints })
	local root = clip:FindFirstChild("HumanoidRootPart")
	check("no R15 path", root:FindFirstChild("LowerTorso") == nil)
	for _, name in { "Head", "Left Arm", "Tail" } do
		check(name, Curves.folder(clip, name, false) == root.Torso:FindFirstChild(name))
	end
	check("extra channel", #Kit.keysOf(clip, "Tail", "rotation.x") == 3)
	for _, op in { "pin", "repin", "nudge", "pose_beat", "aim", "place_on_floor", "clear_floor", "overlap" } do
		local ok, problem = pcall(Curves.check, { { type = op } }, joints)
		check(op, not ok and string.find(problem.message, "R15", 1, true))
	end
end)

case("conversion carries the pose hierarchy across", function()
	local clip = Kit.Instance.new("KeyframeSequence")
	clip.Loop = false
	clip.Priority = Kit.Enum.AnimationPriority.Action
	Operations.run(clip, {
		{ type = "set_pose", joint = "Head", time = 0.4, rotation = { 0, 10, 0 } },
		{ type = "set_pose", joint = "Tail", time = 0, rotation = { 15, 0, 0 } },
	}, { joints = joints })
	local keys = Operations.keyframes(clip)
	check("head pose", Operations.findPose(keys[2], "Head").Parent.Name == "Torso")
	check("extra pose", Operations.findPose(keys[1], "Tail").Parent.Name == "Torso")
	local converted = Curves.fromKeyframes(clip, keys, Operations.findPose, joints)
	local yaw = Kit.keysOf(converted, "Head", "rotation.y")
	check(
		"no early head turn",
		#yaw == 2 and yaw[1].time == 0 and yaw[1].interpolation == "Constant" and Curves.evaluate(yaw, 0.39) == 0
	)
	check(
		"turn at the key",
		Kit.near(yaw[2].time, 0.4) and Kit.near(Curves.evaluate(yaw, yaw[2].time), math.rad(10), math.rad(0.001))
	)
	check("head curve", Curves.folder(converted, "Head", false).Parent.Name == "Torso")
	check("extra curve", Curves.folder(converted, "Tail", false).Parent.Name == "Torso")
end)
finish()
