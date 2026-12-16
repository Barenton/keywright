--!strict
local Kit = require("../editing/curves/kit")
local Body = require("../../src/Editing/CurveEdit/Body")
local Scan = require("../../src/Preview/TransitionScan")
local Slide = require("../../src/Preview/TransitionSlide")
local Sole = require("../../src/Rigs/Sole")
local CFrame, Vector3 = Kit.roblox.CFrame, Kit.roblox.Vector3

local loop = { duration = 0.2, loops = true }
local function planted(x: number, z: number, left: number?, right: number?)
	local points = Sole.points(CFrame.new(x, 0, z), Vector3.new(1, 1, 1))
	return { LeftFoot = left or 0, RightFoot = right or 0, soles = { LeftFoot = points, RightFoot = points } }
end
local function moving(_at: number, _from: number, offsets: { number })
	local poses = {}
	for _, time in offsets do
		table.insert(poses, planted(0, time * 3))
	end
	return poses
end

-- Forward movement cancels the backwards travel of a planted foot.
local matched = Scan.run({ fade = 0.1, movement_speed = 3 }, loop, loop, 0, moving)
assert(matched.slide.starts_with_contact == 6 and matched.slide.starts_with_slide == 0)
assert(#matched.slide.contact_frames == 6 and #matched.slide.frames == 0)
assert(matched.slide.worst == nil and matched.starts_below_floor == 0)
local static = Scan.run({ fade = 0.1, movement_speed = 0, compact = true }, loop, loop, 0, moving)
assert(static.slide.starts_with_slide == 6 and static.slide.worst.studs == 0.4)
assert(#static.slide.ranges == 1 and static.slide.ranges[1][1] == 0 and static.slide.ranges[1][2] == 5)
assert(#static.slide.contact_ranges == 1 and static.slide.contact_ranges[1][2] == 5)
assert(static.slide.contact_frames == nil and static.slide.frames == nil)
assert(static.slide.worst.at == 0 and static.slide.worst.from == 0)
assert(static.slide.worst.offset == 4 / 30 and static.slide.worst.times[1] == 0)
assert(Scan.run({ fade = 0.1 }, loop, loop, 0, moving).slide == nil)
assert(Scan.run({ fade = 0, movement_speed = 0 }, loop, loop, 0, moving).slide.starts_with_contact == 0)

-- A plant exactly on the limit passes. A start with no plant stays out
-- of both lists, even when it falls between two measurable starts.
local gaps = Scan.run(
	{ fade = 0.1, movement_speed = 0, slide_studs = 0.4, compact = true },
	loop,
	loop,
	0,
	function(at, from, offsets)
		local poses = moving(at, from, offsets)
		if at == 2 / 30 then
			poses[3] = planted(0, 0, 0.1, 0.1)
		end
		return poses
	end
).slide
assert(gaps.starts_with_contact == 5 and gaps.starts_with_slide == 0)
assert(#gaps.contact_ranges == 2 and gaps.contact_ranges[1][2] == 1 and gaps.contact_ranges[2][1] == 3)
assert(#gaps.ranges == 0 and gaps.worst.studs == 0.4)

-- A long plant still fits in one interrupt preview.
local long = Scan.run({ fade = 1, movement_speed = 0 }, loop, loop, 0, moving).slide.worst
assert(#long.times == 2 and long.times[1] == 0 and long.times[2] == long.offset and long.offset == 31 / 30)

-- Accelerate from rest to six studs per second in 0.1 seconds.
-- Travel is 0.3 studs during the fade and another 0.2 on the next step.
local ramp = Scan.run({ fade = 0.1, movement_speed = 0, movement_speed_to = 6 }, loop, loop, 0, function()
	return { planted(0, 0), planted(0, 1 / 30), planted(0, 4 / 30), planted(0, 0.3), planted(0, 0.5) }
end)
assert(ramp.slide.starts_with_contact == 6 and ramp.slide.worst == nil)
local stop = Scan.run({ fade = 0.1, movement_speed = 6, movement_speed_to = 0 }, loop, loop, 0, function()
	return { planted(0, 0), planted(0, 5 / 30), planted(0, 8 / 30), planted(0, 0.3), planted(0, 0.3) }
end)
assert(stop.slide.starts_with_slide == 0 and stop.slide.worst == nil)
local partial = Scan.run({ fade = 0.05, movement_speed = 0, movement_speed_to = 6 }, loop, loop, 0, function()
	return { planted(0, 0), planted(0, 2 / 30), planted(0, 0.25), planted(0, 0.45) }
end)
assert(partial.slide.starts_with_contact == 6 and partial.slide.worst == nil)

-- The peak can be mid-plant. Deep dips and airborne frames split a contact.
local mixed = Scan.run(
	{ fade = 0.1, movement_speed = 3, match_phase = true, frame_from = 2, frame_to = 2 },
	loop,
	loop,
	0,
	function(at, from, offsets)
		local poses = moving(at, from, offsets)
		poses[1] = planted(0, 0, -0.2, 0.1)
		poses[2] = planted(0, 0.1, 0, 0.1)
		poses[3] = planted(0.14, 0.2, 0, 0.1)
		poses[4] = planted(0, 0.3, 0, 0.1)
		poses[5] = planted(0.5, 0.4, 0.1, 0.1)
		return poses
	end
)
assert(mixed.starts_below_floor == 1 and mixed.slide.starts_with_slide == 1)
assert(#mixed.slide.frames == 1 and mixed.slide.frames[1] == 2)
local worst = mixed.slide.worst
assert(worst.studs == 0.14 and worst.foot == "LeftFoot" and worst.offset == 2 / 30)
assert(worst.at == 2 / 30 and math.abs(worst.from - worst.at) < 1e-8)
assert(#worst.times == 3 and worst.times[1] == 1 / 30 and worst.times[3] == 3 / 30)

-- The toe stays fixed while the heel and centre travel.
local pivot = Scan.run({ fade = 0.1, movement_speed = 0 }, loop, loop, 0, function(at, from, offsets)
	local poses = moving(at, from, offsets)
	for _, sample in poses do
		sample.RightFoot = 0.2
		sample.soles.LeftFoot[1][2] = 0
	end
	return poses
end)
assert(pivot.slide.starts_with_contact == 6 and pivot.slide.starts_with_slide == 0)

-- A handoff can include an off-grid final sample and follow the track
-- past the requested fade. Ignore all samples after the measured window.
local handoff = Scan.run(
	{ fade = 0.11, handoff = true, movement_speed = 3 },
	{ duration = 1, loops = false },
	loop,
	0,
	function(at, from, offsets)
		local poses = moving(at, from, offsets)
		for i, sample in poses do
			if i > 6 then
				poses[i] = planted(6, 6)
			end
			poses[i].outgoing = if i < 5 then 0.5 else 0
			poses[i].hips = { 0, 0, 0 }
		end
		return poses
	end
)
assert(handoff.slide.starts_with_contact == 1 and handoff.slide.worst == nil)

for _, bad in
	{
		{ movement_speed = -1 },
		{ movement_speed = 0 / 0 },
		{ movement_speed = "0" },
		{ movement_speed = math.huge },
		{ movement_speed_to = 1 },
		{ movement_speed = 0, movement_speed_to = -1 },
		{ movement_speed = 1, movement_speed_to = 0 / 0 },
		{ slide_studs = 0.1 },
		{ movement_speed = 0, slide_studs = 0 },
	}
do
	local ok, reason = pcall(Scan.run, {
		fade = 0.1,
		movement_speed = bad.movement_speed,
		movement_speed_to = bad.movement_speed_to,
		slide_studs = bad.slide_studs,
	}, loop, loop, 0, moving)
	assert(not ok and reason.code == "INVALID_ARGUMENT")
end

-- Only consistent, grounded forward steps can suggest a playback speed.
local scan = Kit.Rig.scan(Kit.BlockRig.build())
local function stride(x: number, y: number, z: number, steps: number)
	local frames = {}
	for i = 0, steps do
		local joints = {}
		for name in scan.joints do
			joints[name] = CFrame.new()
		end
		joints.LowerTorso = CFrame.new(i * x, y, i * z)
		table.insert(frames, joints)
	end
	return Slide.stride(scan, { "LeftFoot", "RightFoot" }, Body.floorOf(scan.joints), 0.1, 4.5, frames)
end
local travel = stride(0, 0, 0.1, 4)
assert(travel and travel.studs_per_second == 3 and travel.recommended_speed == 1.5)
assert(stride(0, 0, 0, 4) == nil and stride(0, 0, -0.1, 4) == nil)
assert(stride(0, 2, 0.1, 4) == nil and stride(0.1, 0, 0.1, 4) == nil)
print("Transition slide checks passed")
