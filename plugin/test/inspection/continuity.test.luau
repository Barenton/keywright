--!strict
local Kit = require("../editing/curves/kit")
local Continuity = require("../../src/Inspection/Continuity")
local scan = Kit.Rig.scan(Kit.BlockRig.build())
local CFrame = Kit.roblox.CFrame

local function frames(duration: number, loop: boolean, pose: (number, number) -> any)
	return Continuity.run(scan, duration, loop, function(times)
		local batch = {}
		assert(#times <= 240)
		for _, time in times do
			assert(time <= duration)
			local joints = pose(math.round(time * 30), time)
			for name in scan.joints do
				joints[name] = joints[name] or CFrame.new()
			end
			table.insert(batch, joints)
		end
		return batch
	end)
end

local function hand(moves: { number }, loop: boolean?)
	return frames((#moves - 1) / 30, loop == true, function(i)
		return { RightHand = CFrame.new(moves[i + 1], 0, 0) }
	end)
end

local reversal = hand({ 0, 0.2, 0, 0.01, 0 })
assert(reversal.status == "checked" and #reversal.findings == 1 and reversal.seam == nil)
local change = reversal.findings[1]
assert(change.code == "SHARP_REVERSAL" and change.frame == 1 and change.part == "RightHand" and change.degrees == 180)
assert(change.before_studs_per_second == 6 and change.after_studs_per_second == 6 and change.times[3] == 2 / 30)
assert(#hand({ 0, 0.01, 0, 0.01, 0 }).findings == 0)
local speed = hand({ 0, 0.1, 0.2, 0.6, 1 }).findings[1]
assert(speed.code == "SPEED_STEP" and speed.frame == 2 and speed.after_studs_per_second == 12)
assert(#hand({ 0, 0.1, 0.3, 0.6, 1 }).findings == 0)
assert(#hand({ 0, 0, 0, 0.3, 0.6 }).findings == 0)

-- Measure rotations in joint space. Only the shoulder turns and none
-- of the inherited rotations at the elbow or wrist should count.
local flip = frames(5 / 30, false, function(i)
	return { RightUpperArm = CFrame.Angles(0, math.rad(({ 0, 25, 60, 115, 145, 164 })[i + 1]), 0) }
end)
local flips = 0
for _, finding in flip.findings do
	if finding.code == "POSSIBLE_FLIP" then
		flips += 1
		assert(finding.part == "RightUpperArm" and finding.frame == 3)
		assert(math.abs(finding.degrees - 164) < 0.01 and math.abs(finding.peak_step_degrees - 55) < 0.01)
	end
end
assert(flips == 1)
local wrap = frames(5 / 30, false, function(i)
	return { RightHand = CFrame.Angles(0, math.rad(if i < 3 then 179 else -179), 0) }
end)
assert(#wrap.findings == 0)
assert(wrap.restart.rotation.joint == "RightHand" and math.abs(wrap.restart.rotation.degrees - 2) < 0.01)

-- Replaying a one-shot can move the entire body even when every limb
-- returns to its starting pose. A deliberate change is just a measurement.
local travel = frames(1, false, function(_, time)
	return { LowerTorso = CFrame.new(3 * time, 2 * time, -4 * time) }
end)
assert(travel.seam == nil and #travel.findings == 0)
assert(travel.restart.times[1] == 1 and travel.restart.times[2] == 0)
assert(travel.restart.hip_displacement_xz == 5)
assert(travel.restart.position.studs == 5.385 and travel.restart.rotation.degrees == 0)

-- The wrist moves because its parent turns. Report the part that travels
-- furthest and the joint responsible for the turn.
local reach = frames(1, false, function(_, time)
	return { RightUpperArm = CFrame.Angles(math.rad(45 * time), 0, 0) }
end)
assert(reach.restart.position.part == "RightHand" and reach.restart.position.studs > 1)
assert(reach.restart.rotation.joint == "RightUpperArm" and reach.restart.rotation.degrees == 45)
assert(reach.restart.hip_displacement_xz == 0)

-- The first and last poses agree exactly. Velocity reverses abruptly.
local loop = hand({ 0, 0.1, 0.2, 0.3, 0.2, 0.1, 0 }, true)
assert(loop.restart.position.studs == 0 and loop.restart.rotation.degrees == 0)
assert(loop.seam.linear.part == "RightHand" and loop.seam.linear.change == 6)
assert(loop.findings[1].code == "LOOP_VELOCITY" and loop.findings[1].unit == "studs/s")
assert(loop.findings[1].times[3] == 6 / 30 and loop.findings[1].times[4] == 0)
local twist = frames(6 / 30, true, function(i)
	return { RightHand = CFrame.Angles(0, math.rad(10 * math.min(i, 6 - i)), 0) }
end)
assert(twist.seam.angular.part == "RightHand" and twist.seam.linear.change == 0)
assert(twist.findings[1].code == "LOOP_VELOCITY" and twist.findings[1].unit == "degrees/s")

-- Starting a cycle on a turn must give the same observation as starting
-- a frame earlier. Neighbouring acceleration can rule out a seam hitch.
local function finding(result, code)
	for _, item in result.findings do
		if item.code == code then
			return item
		end
	end
	return nil
end
local first = hand({ 0, 0.15, 0.15, 0.15, 0.1, 0 }, true)
local turn = finding(first, "SHARP_REVERSAL")
assert(turn and turn.frame == 0 and turn.time == 0 and turn.degrees == 180)
assert(turn.times[1] == 4 / 30 and turn.times[2] == 0 and turn.times[3] == 1 / 30)
assert(not finding(first, "LOOP_VELOCITY"))
assert(#hand({ 0, 0.15, 0.15, 0.15, 0.1, 0 }).findings == 0)
assert(#hand({ 0, 0.15, 0.15, 0.15, 0.1, 0.1 }, true).findings == 0)

-- Move the join through each step in the speed and rotation windows.
local speeds = { 0, 0.1, 0.2, 0.6, 1, 1, 0.6, 0 }
local angles = { 0, 25, 60, 115, 145, 164, 135, 100, 70, 35 }
for offset = 0, 5 do
	local stride = frames(#speeds / 30, true, function(i)
		return { RightHand = CFrame.new(speeds[(i + offset) % #speeds + 1], 0, 0) }
	end)
	local step = finding(stride, "SPEED_STEP")
	assert(step and step.frame == (2 - offset) % #speeds and step.after_studs_per_second == 12)
	local swing = frames(#angles / 30, true, function(i)
		return { RightHand = CFrame.Angles(0, math.rad(angles[(i + offset) % #angles + 1]), 0) }
	end)
	local spin = finding(swing, "POSSIBLE_FLIP")
	assert(spin and spin.frame == (3 - offset) % #angles and math.abs(spin.degrees - 164) < 0.01)
	assert(#spin.times == 6)
end

-- Regular acceleration at a rounded turn isn't a seam hitch.
local bend = frames(1, true, function(_, time)
	return { RightHand = CFrame.new(3 * math.cos(time * 2 * math.pi), 0, 0) }
end)
assert(bend.seam.linear.change > 3 and #bend.findings == 0)
local offGrid = frames(0.718, true, function(_, time)
	return { RightHand = CFrame.new(time, 0, 0) }
end)
assert(offGrid.seam.times[3] == 0.718 and offGrid.seam.linear.change == 0)
assert(offGrid.restart.position.studs == 0.718)
local offGridTurn = frames(0.718, true, function(_, time)
	return { RightHand = CFrame.new(math.min(time, 0.718 - time, 1 / 30) * 4, 0, 0) }
end)
local corner = finding(offGridTurn, "SHARP_REVERSAL")
assert(corner and corner.frame == 0 and corner.before_studs_per_second == 4)
assert(corner.times[1] == 0.718 - 1 / 30 and corner.times[2] == 0 and corner.times[3] == 1 / 30)
for _, duration in { 0.078, 0.7008, 0.718, 8.017 } do
	local shot = frames(duration, false, function(_, time)
		return { RightHand = CFrame.new(time, 0, 0) }
	end)
	assert(shot.restart.times[1] == duration and shot.restart.position.studs == math.round(duration * 1000) / 1000)
	assert(shot.seam == nil and #shot.findings == 0)
end
local long = frames(9, false, function(i)
	return { RightHand = CFrame.new(if i == 239 then 0.2 else 0, 0, 0) }
end)
assert(long.frames == 271 and #long.findings == 1 and long.findings[1].frame == 239)
assert(hand({ 0, 0 }).status == "skipped" and hand({ 0, 0, 0 }, true).seam == nil)
local ok, reason = pcall(Continuity.run, scan, 1, false, function()
	return {}
end)
assert(not ok and reason.code == "PREVIEW_UNAVAILABLE")
print("Motion continuity checks passed")
