--!strict
-- A character lying on its back, bracing with a hand before getting up.
local Kit = require("./kit")
local Frames = require("../../../src/Editing/CurveEdit/Frames")
local ArmSupport = require("../../../src/Editing/CurveEdit/ArmSupport")
local CFrame = Kit.roblox.CFrame
local Vector3 = Kit.roblox.Vector3
local check, case, finish = Kit.suite("arm support")

local function brace(side: string, pole: boolean, floor: boolean, hold: string?)
	local sign = if side == "Right" then 1 else -1
	local clip = Kit.blank()
	local ops: { any } =
		{ { type = "set_key", joint = "LowerTorso", time = 0, position = { 0, 0, 0 }, rotation = { 0, 0, 0 } } }
	for _, frame in { 2, 15 } do
		table.insert(ops, {
			type = "set_key",
			joint = "LowerTorso",
			time = frame / 30,
			position = { 0, Kit.FLOOR + 0.72, 0 },
			rotation = {
				85,
				0,
				0,
			},
		})
		table.insert(
			ops,
			{ type = "set_key", joint = side .. "UpperArm", time = frame / 30, rotation = { 15, 10 * sign, 35 * sign } }
		)
		table.insert(ops, { type = "set_key", joint = side .. "LowerArm", time = frame / 30, rotation = { 10, 0, 0 } })
	end
	Kit.realRun(clip, ops)
	-- The comparison pins to the very same target without asking for
	-- floor support. Its end pose and full wrist path are the reference.
	local changed = Kit.realRun(clip, {
		{
			type = "pin",
			part = side .. "Hand",
			at = 0,
			position = { sign * 2, Kit.FLOOR + 0.15, 1.1 },
			time_from = 7 / 30,
			time_to = 10 / 30,
			blend_in = 5 / 30,
			blend_out = 5 / 30,
			pole = if pole then { sign * 3.5, Kit.FLOOR + 1.5, 1.2 } else nil,
			on_floor = floor,
			hold = hold,
		},
	})
	check("within reach", changed.frames_out_of_reach == 0)
	return clip
end

local function close(a: CFrame, b: CFrame)
	return (a.Position - b.Position).Magnitude < 0.0001 and Kit.turnBetween(a, b) < 0.02
end

local function peak(clip: any, name: string): number
	local channels = Frames.readChannels(clip)
	local previous = Frames.transformsAt(channels, 2 / 30)[name]
	local largest = 0
	for i = 3, 15 do
		local nextTurn = Frames.transformsAt(channels, i / 30)[name]
		largest = math.max(largest, Kit.turnBetween(previous, nextTurn))
		previous = nextTurn
	end
	return largest
end

for _, pole in { false, true } do
	case(
		if pole then "a directed elbow eases into the requested bend" else "a free elbow finds a clear path",
		function()
			local right = brace("Right", pole, true)
			local left = brace("Left", pole, true)
			local plain = brace("Right", pole, false)
			local arm = { "RightUpperArm", "RightLowerArm" }
			if pole then
				check("original turn was concentrated in one step", peak(plain, arm[1]) > 50)
				check("shoulder turn spread across the blend", peak(right, arm[1]) < 43)
			else
				check("without clearance the elbow would sink", Kit.lowestAt(plain, 8 / 30, arm) < Kit.FLOOR - 0.5)
				check("no elbow flip", peak(right, arm[1]) < 40)
			end
			for i = 2, 15 do
				local t = i / 30
				local a, b, c = Kit.placedAt(right, t), Kit.placedAt(left, t), Kit.placedAt(plain, t)
				check("full hand path and orientation kept", close(a.RightHand, c.RightHand), i)
				check("upper arm and forearm clear", Kit.lowestAt(right, t, arm) >= Kit.FLOOR - 0.0001, i)
				check("nothing moves the torso", close(a.UpperTorso, c.UpperTorso))
				for _, part in arm do
					check("mirrored elbow", close(Kit.inMirror(a[part]), b[Kit.mirrorName(part)]), i)
					if i == 2 or i == 15 or (pole and i >= 7 and i <= 10) then
						check("free edge or explicit direction held", close(a[part], c[part]), i)
					end
				end
			end
			Kit.realRun(right, { { type = "reduce_keys", time_from = 0, time_to = 0.5 } })
			for i = 2, 15 do
				check("still clear after reduction", Kit.lowestAt(right, i / 30, arm) >= Kit.FLOOR - 0.0001, i)
			end
			Kit.realRun(right, { { type = "repin" } })
			local samples = {}
			for i = 2, 15 do
				samples[i] = Kit.placedAt(right, i / 30)
			end
			Kit.realRun(right, { { type = "repin" } })
			for i = 2, 15 do
				local new = Kit.placedAt(right, i / 30)
				for _, name in { "RightUpperArm", "RightLowerArm", "RightHand" } do
					check("repeatable repin", close(samples[i][name], new[name]), i)
				end
			end
		end
	)
end

case("a position hold leaves the wrist free", function()
	local supported, plain = brace("Right", false, true, "position"), brace("Right", false, false, "position")
	for i = 2, 15 do
		check(
			"unchanged wrist and arm",
			Kit.difference(Kit.sampleAll(supported, i / 30), Kit.sampleAll(plain, i / 30)) < 1e-4
		)
	end
end)

case("offset pivots and an unreachable floor", function()
	local rig = Kit.Rig.scan(Kit.BlockRig.build())
	local order = { "RightUpperArm", "RightLowerArm", "RightHand" }
	local limb = { rig.joints[order[1]], rig.joints[order[2]], rig.joints[order[3]] }
	local transforms = {}
	for name in rig.joints do
		transforms[name] = CFrame.new()
	end
	local turns = {
		CFrame.new(0.02, 0, 0) * CFrame.Angles(0.2, 0.1, 0),
		CFrame.new(0, 0.01, 0) * CFrame.Angles(1.4, 0, 0),
		CFrame.new(-0.03, 0, 0.01),
	}
	local function pose()
		for i, name in order do
			transforms[name] = turns[i]
		end
		return Kit.Pose.place(rig, transforms, CFrame.new())
	end
	local before = pose()
	local frame = ArmSupport.frame(before.UpperTorso, limb, turns, false)
	local low = Kit.Pose.lowestOf(before.RightLowerArm, limb[2].part1.Size)
	ArmSupport.apply({ frame }, limb, low + 0.05, false)
	local after = pose()
	check("offset hand preserved", close(before.RightHand, after.RightHand))
	check("the elbow actually moved", not close(before.RightLowerArm, after.RightLowerArm))
	check("wrist offset kept", (turns[3].Position - Vector3.new(-0.03, 0, 0.01)).Magnitude < 1e-6)
	ArmSupport.apply({ ArmSupport.frame(after.UpperTorso, limb, turns, false) }, limb, 100, false)
	local impossible = pose()
	check("no arbitrary rotation when no solution exists", close(after.RightUpperArm, impossible.RightUpperArm))
end)
finish()
