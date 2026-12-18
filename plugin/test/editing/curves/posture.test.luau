--!strict
-- The checks of the pose itself: knees and elbows bent a way they cannot go, parts passing
-- through the body, and a body held still off balance.
-- Run with: lune run plugin/test/editing/curves/posture.test.luau

local Kit = require("./kit")

local blank = Kit.blank
local REAL = Kit.REAL
local realRun = Kit.realRun
local Validate = Kit.Validate

local check, case, finish = Kit.suite("posture")

-- A clip that holds the given rotations for a second, and anything else it is given.
local function holding(rotations: { [string]: { number } }, more: { any }?): any
	local clip = blank()
	local operations = {}
	for joint, rotation in rotations do
		for _, time in { 0, 1 } do
			table.insert(operations, { type = "set_key", joint = joint, time = time, rotation = rotation })
		end
	end
	for _, operation in more or {} do
		table.insert(operations, operation)
	end
	realRun(clip, operations)
	return clip
end

-- The findings of the given codes, in order.
local function findings(clip: any, codes: { string }): { any }
	local found = {}
	for _, issue in Validate.run(clip, { joints = REAL }, assert(Validate.thresholds({}))).issues do
		if table.find(codes, issue.code) then
			table.insert(found, issue)
		end
	end
	return found
end

local POSTURE = { "BENT_BACKWARD", "BENT_SIDEWAYS", "THROUGH_BODY", "OFF_BALANCE" }

case("a knee or elbow bent the way it goes is fine; bent the other way it is not", function()
	check("an elbow bent forward", #findings(holding({ RightLowerArm = { 120, 0, 0 } }), POSTURE) == 0)
	check("a knee bent back", #findings(holding({ RightLowerLeg = { -90, 0, 0 } }), POSTURE) == 0)
	check("a slight bend the wrong way", #findings(holding({ RightLowerArm = { -10, 0, 0 } }), POSTURE) == 0)

	local elbow = findings(holding({ RightLowerArm = { -40, 0, 0 } }), POSTURE)
	check("an elbow bent backward is found", #elbow == 1 and elbow[1].code == "BENT_BACKWARD", #elbow)
	check("naming the forearm", elbow[1] and elbow[1].joints[1] == "RightLowerArm")
	check("by how far", elbow[1] and math.abs(elbow[1].measured - 40) < 0.5, elbow[1] and elbow[1].measured)
	check(
		"through the whole hold",
		elbow[1] and elbow[1].time_from == 0 and elbow[1].time_to == 1,
		elbow[1] and `{elbow[1].time_from}-{elbow[1].time_to}`
	)

	local knee = findings(holding({ LeftLowerLeg = { 30, 0, 0 } }), POSTURE)
	check(
		"a knee bent forward is found",
		#knee == 1 and knee[1].code == "BENT_BACKWARD" and knee[1].joints[1] == "LeftLowerLeg",
		#knee
	)
end)

case("an elbow bent to the side is found, a little is not", function()
	check("20 degrees", #findings(holding({ RightLowerArm = { 0, 0, 20 } }), POSTURE) == 0)
	local side = findings(holding({ RightLowerArm = { 0, 0, 50 } }), POSTURE)
	check("50 degrees", #side == 1 and side[1].code == "BENT_SIDEWAYS", #side)
	check("measured", side[1] and math.abs(side[1].measured - 50) < 0.5, side[1] and side[1].measured)
	-- Bent forward first, the sideways turn is still measured against the upper arm.
	local bent = findings(holding({ RightLowerArm = { 90, 0, 50 } }), POSTURE)
	check("50 degrees with the elbow bent", #bent == 1 and bent[1].code == "BENT_SIDEWAYS", #bent)
end)

case("a hand in the head, and a shin through the other, are found once each", function()
	-- The arm up and forward, turned in, the elbow folded: the hand comes back into the face.
	local face = findings(holding({ RightUpperArm = { 150, 90, 0 }, RightLowerArm = { 100, 0, 0 } }), POSTURE)
	check("the hand in the head", #face == 1 and face[1].code == "THROUGH_BODY", #face)
	check(
		"named part first",
		face[1] and face[1].joints[1] == "RightHand" and face[1].joints[2] == "Head",
		face[1] and table.concat(face[1].joints, ",")
	)
	check("deep in it", face[1] and face[1].measured > 0.3, face[1] and face[1].measured)

	-- A guard: the hand near the face but in front of it.
	check(
		"a guard is not",
		#findings(holding({ RightUpperArm = { 90, 90, 0 }, RightLowerArm = { 100, 0, 0 } }), POSTURE) == 0
	)

	-- The right leg swung in across the left: the shins cross. Each may pass into the
	-- other, but it is one finding for them, and one for the foot.
	local legs = findings(holding({ RightUpperLeg = { 0, 0, -30 } }), POSTURE)
	local shins, foot = 0, 0
	for _, issue in legs do
		if issue.joints[1] == "RightFoot" then
			foot += 1
		elseif table.find(issue.joints, "RightLowerLeg") and table.find(issue.joints, "LeftLowerLeg") then
			shins += 1
		end
	end
	check("the shins once", shins == 1, shins)
	check("the foot once", foot == 1, foot)

	-- Knees drawn up to the chest are a tuck, not a fault.
	-- A classic head: a 2 by 1 by 1 part drawn by a head mesh 1.25 studs across. A hand
	-- held beside it, inside the part's box but clear of the head drawn, is not in it.
	local roblox = Kit.roblox
	local Posture = require("../../../src/Editing/CurveEdit/Posture")
	local model = Kit.BlockRig.build()
	local head = model:FindFirstChild("Head", true)
	head.Size = roblox.Vector3.new(2, 1, 1)
	local mesh = roblox.Instance.new("SpecialMesh")
	mesh.MeshType = roblox.Enum.MeshType.Head
	mesh.Scale = roblox.Vector3.new(1.25, 1.25, 1.25)
	mesh.Parent = head
	local classic = Kit.Rig.scan(model).joints
	local still = {}
	for _, name in Kit.Rig.baseOrder(classic) do
		still[name] = roblox.CFrame.new()
	end
	local rest = Kit.Pose.place({ joints = classic } :: any, still, roblox.CFrame.new())
	local function handAt(side: number): { any }
		local frames = {}
		for frame = 1, 31 do
			local placed = table.clone(rest)
			placed.RightHand = rest.Head * roblox.CFrame.new(side, 0, 0)
			frames[frame] = placed
		end
		local found = {}
		Posture.check(frames, classic, -3, assert(Validate.thresholds({})), 30, false, function(issue)
			if issue.code == "THROUGH_BODY" and issue.joints[2] == "Head" then
				table.insert(found, issue)
			end
		end)
		return found
	end
	check("a hand beside a classic head is not in it", #handAt(0.8) == 0, #handAt(0.8))
	check("a hand in a classic head is", #handAt(0.3) == 1, #handAt(0.3))

	check("a tuck is not", #findings(
		holding({
			LowerTorso = { 0, 0, 0 },
			LeftUpperLeg = { 120, 0, 0 },
			RightUpperLeg = { 120, 0, 0 },
			LeftLowerLeg = { -130, 0, 0 },
			RightLowerLeg = { -130, 0, 0 },
		}),
		{ "THROUGH_BODY" }
	) == 0)
end)

case("held still on one foot, leaning away from it, is off balance", function()
	local oneLeg = { LeftUpperLeg = { 90, 0, 0 }, LeftLowerLeg = { -90, 0, 0 } }
	check("upright on one foot", #findings(holding(oneLeg), { "OFF_BALANCE" }) == 0)

	local leaning = table.clone(oneLeg)
	leaning.UpperTorso = { 0, 0, 45 }
	local off = findings(holding(leaning), { "OFF_BALANCE" })
	check("leaning away from the standing foot", #off == 1, #off)
	check("measured beyond the support", off[1] and off[1].measured > 0.15, off[1] and off[1].measured)
	check(
		"naming what stands on the floor",
		off[1] and table.find(off[1].joints, "RightFoot") ~= nil,
		off[1] and table.concat(off[1].joints, ",")
	)

	local toward = table.clone(oneLeg)
	toward.UpperTorso = { 0, 0, -30 }
	check("leaning over the standing foot", #findings(holding(toward), { "OFF_BALANCE" }) == 0)

	-- The same lean passed through in a move, not held: a body in motion may be anywhere.
	local passing = blank()
	realRun(passing, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 90, 0, 0 } },
		{ type = "set_key", joint = "LeftLowerLeg", time = 0, rotation = { -90, 0, 0 } },
		{ type = "set_key", joint = "UpperTorso", time = 0, rotation = { 0, 0, -60 } },
		{ type = "set_key", joint = "UpperTorso", time = 0.4, rotation = { 0, 0, 60 } },
		{ type = "set_key", joint = "UpperTorso", time = 0.8, rotation = { 0, 0, -60 } },
		{ type = "auto_tangents", time_from = 0, time_to = 0.8 },
	})
	check("swinging through it", #findings(passing, { "OFF_BALANCE" }) == 0)
end)

case("in a loop, a hold round the loop's end is one hold", function()
	-- Leaning on one foot for 0.2 seconds either side of a 2 second loop's end: 13 frames
	-- held, though no more than 7 at either end.
	local clip = blank()
	local operations: { any } = {
		{ type = "set_properties", loop = true },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 90, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 2, rotation = { 90, 0, 0 } },
		{ type = "set_key", joint = "LeftLowerLeg", time = 0, rotation = { -90, 0, 0 } },
		{ type = "set_key", joint = "LeftLowerLeg", time = 2, rotation = { -90, 0, 0 } },
	}
	for _, key in { { 0, 45 }, { 0.2, 45 }, { 0.6, -30 }, { 1.4, -30 }, { 1.8, 45 }, { 2, 45 } } do
		table.insert(operations, {
			type = "set_key",
			joint = "UpperTorso",
			time = key[1],
			rotation = { 0, 0, key[2] },
			interpolation = "Linear",
		})
	end
	realRun(clip, operations)
	local off = findings(clip, { "OFF_BALANCE" })
	check("found once", #off == 1, #off)
	check(
		"round the end",
		off[1] and off[1].time_from > 1.7 and off[1].time_to < 0.3,
		off[1] and `{off[1].time_from}-{off[1].time_to}`
	)
	check("said so", off[1] and string.find(off[1].message, "round the loop's end", 1, true) ~= nil)

	local elbow = blank()
	realRun(elbow, {
		{ type = "set_properties", loop = true },
		{ type = "set_key", joint = "RightLowerArm", time = 0, rotation = { -40, 0, 0 } },
		{ type = "set_key", joint = "RightLowerArm", time = 0.5, rotation = { 60, 0, 0 } },
		{ type = "set_key", joint = "RightLowerArm", time = 1, rotation = { -40, 0, 0 } },
	})
	local bent = findings(elbow, { "BENT_BACKWARD" })
	check("an elbow bent back across the loop's end is one finding", #bent == 1, #bent)
end)

case("a fold past a half turn, or a joint turned right over, is not taken for bent back", function()
	local folding = blank()
	realRun(folding, {
		{ type = "set_key", joint = "RightLowerArm", time = 0, rotation = { 0, 0, 0 }, interpolation = "Linear" },
		{ type = "set_key", joint = "RightLowerArm", time = 1, rotation = { 200, 0, 0 }, interpolation = "Linear" },
	})
	check("folded on past 180", #findings(folding, { "BENT_BACKWARD" }) == 0)
	local over = findings(holding({ LeftLowerLeg = { -5, 0, 100 } }), POSTURE)
	check("a shin turned right over is sideways only", #over >= 1, #over)
	for _, issue in over do
		check("not bent back", issue.code ~= "BENT_BACKWARD", issue.code)
	end
end)

case("a rig without its geometry is not measured", function()
	local clip = holding({ RightLowerArm = { -40, 0, 0 } })
	local found = Validate.run(clip, { joints = Kit.JOINTS }, assert(Validate.thresholds({})))
	check("nothing found", (found.counts.BENT_BACKWARD or 0) == 0)
end)

finish()
