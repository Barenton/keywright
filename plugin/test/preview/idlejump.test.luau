--!strict
-- Exercise both directions with R15 curve poses. The offline sampler blends
-- joint transforms linearly. Studio supplies its own weights during playback.
local Kit = require("../editing/curves/kit")
local Frames = require("../../src/Editing/CurveEdit/Frames")
local Scan = require("../../src/Preview/TransitionScan")
local Sole = require("../../src/Rigs/Sole")

local idle = { duration = 3, loops = true }
local jump = { duration = 1.5, loops = false }
local feet = { "LeftFoot", "RightFoot" }
local function hips(frame: number, x: number, y: number)
	return { type = "set_key", joint = "LowerTorso", time = frame / 30, position = { x, y, 0 } }
end

local rest = Kit.blank()
rest.Loop = true
Kit.realRun(rest, { hips(0, -0.04, -0.15), hips(45, 0.04, -0.18), hips(90, -0.04, -0.15) })
local leap = Kit.blank()
Kit.realRun(leap, {
	hips(0, 0, 0),
	hips(6, 0, -0.45),
	hips(11, 0, 0),
	hips(19, 0, 1),
	hips(28, 0, 0),
	hips(31, 0, -0.5),
	hips(45, 0, 0),
})
for _, foot in feet do
	Kit.realRun(leap, {
		{ type = "pin", part = foot, time_from = 0, time_to = 11 / 30 },
		{ type = "pin", part = foot, time_from = 28 / 30, time_to = 1.5, at = 1.5 },
	})
end

local function sample(source: AnimationClip, incoming: AnimationClip)
	local a, b = Frames.readChannels(source), Frames.readChannels(incoming)
	local leftSize, rightSize = Kit.REAL.LeftFoot.part1.Size, Kit.REAL.RightFoot.part1.Size
	return function(at: number, from: number, offsets: { number }, fade: number)
		assert(from == 0)
		local samples: { Scan.Heights } = {}
		for i, t in offsets do
			local time = if source.Loop then (at + t) % idle.duration else math.min(at + t, jump.duration)
			local pose = Frames.transformsAt(a, time)
			local other = Frames.transformsAt(b, from + t)
			local weight = math.min(1, t / fade)
			for name, transform in pose do
				pose[name] = transform:Lerp(other[name], weight)
			end
			local body = Kit.Pose.place({ joints = Kit.REAL } :: any, pose, Kit.roblox.CFrame.new())
			local p = body.LowerTorso.Position
			samples[i] = {
				LeftFoot = Kit.Pose.lowestOf(body.LeftFoot, leftSize),
				RightFoot = Kit.Pose.lowestOf(body.RightFoot, rightSize),
				soles = {
					LeftFoot = Sole.points(body.LeftFoot, leftSize),
					RightFoot = Sole.points(body.RightFoot, rightSize),
				},
				hips = { p.X, p.Y, p.Z },
				outgoing = 1 - weight,
			}
		end
		return samples
	end
end

local function check(slides: boolean)
	local enter = sample(rest, leap)
	local frame = 0
	repeat
		local page = Scan.run({ fade = 5 / 30, frame_from = frame, movement_speed = 0 }, idle, jump, Kit.FLOOR, enter)
		assert(page.frame_from == frame and page.starts_checked > 0 and page.starts_below_floor == 0)
		assert(page.slide.starts_with_contact == page.starts_checked)
		assert(page.slide.starts_with_slide == (if slides then page.starts_checked else 0))
		frame += page.starts_checked
		assert(page.next_frame == nil or page.next_frame == frame)
	until not page.next_frame
	assert(frame == 90)
	local leave = sample(leap, rest)
	-- Cutting at the apex leaves only two grounded samples in this window.
	-- A slide count of zero here says nothing about the landing.
	local air =
		Scan.run({ fade = 5 / 30, frame_from = 19, frame_to = 19, movement_speed = 0 }, jump, idle, Kit.FLOOR, leave)
	assert(air.slide.starts_with_contact == 0 and air.slide.starts_with_slide == 0)
	-- After the knees absorb the landing, the game can interrupt the
	-- recovery before the normal handoff on frame 40.
	local recovery =
		Scan.run({ fade = 5 / 30, frame_from = 33, frame_to = 39, movement_speed = 0 }, jump, idle, Kit.FLOOR, leave)
	assert(recovery.starts_checked == 7 and recovery.slide.starts_with_contact == 7)
	assert(recovery.starts_below_floor == 0 and recovery.slide.starts_with_slide == (if slides then 7 else 0))
	local back = Scan.run({ fade = 5 / 30, handoff = true, movement_speed = 0 }, jump, idle, Kit.FLOOR, leave)
	assert(back.handoff.released and back.handoff.at == 40 / 30)
	assert(back.starts_below_floor == 0 and back.slide.starts_with_contact == 1)
	assert(back.slide.starts_with_slide == (if slides then 1 else 0))
end

-- Both feet are stationary in each clip. A wider stance still slides
-- during the blend. Match the jump's stance without changing the jump.
local start = Frames.transformsAt(Frames.readChannels(leap), 0)
local digest = Kit.Digest.of(leap)
local pins = {}
for i, foot in feet do
	local side = if i == 1 then -1 else 1
	local target = Kit.placedAt(leap, 0)[foot].Position
	local wide = Kit.realRun(rest, {
		{
			type = "pin",
			part = foot,
			time_from = 0,
			time_to = 3,
			position = { target.X + side * 0.15, target.Y, target.Z },
		},
	})
	assert(wide.frames_out_of_reach == 0)
	table.insert(pins, { type = "pin", part = foot, time_from = 0, time_to = 3, from_clip = "jump" })
end
check(true)
local result = Kit.Curves.run(rest, pins, { joints = Kit.REAL, pinPoses = { jump = { [0] = start } } })
assert(result.frames_out_of_reach == 0 and Kit.Digest.of(leap) == digest)
check(false)
print("Idle and jump transition checks passed")
