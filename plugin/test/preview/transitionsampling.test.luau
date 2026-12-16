--!strict
local Scan = require("../../src/Preview/TransitionScan")
local loop = { duration = 1, loops = true }
local stop = { duration = 0.8, loops = false }

-- At frame 6.25 the sole lands 0.125 studs from its position on frame 7.
-- A scan at whole frames sees the final position only.
local function landing(_at: number, _from: number, offsets: { number }, fade: number)
	local rows: { Scan.Heights } = {}
	local origin = { { 0, 0 }, { 0, 0 }, { 0, 0 } }
	for i, t in offsets do
		local frame = 30 * t
		local drift = if fade == 7 / 30 then math.clamp((7 - frame) / 6, 0, 0.125) else 0
		local point = { drift, 0 }
		rows[i] = {
			LeftFoot = 0,
			RightFoot = if frame < 6.25 then 0.3 else 0,
			soles = { LeftFoot = origin, RightFoot = { point, point, point } },
			hips = { 0, 0, 0 },
			outgoing = if t < fade then 1 else 0,
		}
	end
	return rows
end

local args: any = { fade = 7 / 30, frame_to = 0, movement_speed = 0, support_foot = "LeftFoot" }
local simple = Scan.run(args, loop, stop, 0, landing)
assert(simple.samples_per_frame == nil and simple.samples_per_start == 9 and simple.slide.starts_with_slide == 0)
args.samples_per_frame = 4
args.fade_search_frames = 1
local dense = Scan.run(args, loop, stop, 0, landing)
assert(dense.frame_rate == 30 and dense.samples_per_frame == 4 and dense.samples_per_start == 33)
assert(dense.slide.starts_with_support == 1 and dense.slide.starts_with_slide == 1)
assert(dense.slide.worst.foot == "RightFoot" and dense.slide.worst.studs == 0.125)
assert(dense.slide.worst.times[1] == 6.25 / 30 and dense.slide.worst.times[8] == 8 / 30)
assert(dense.entry_search.recommendations[1].fade == 8 / 30)

args.fade_search_frames = nil
args.support_foot = "RightFoot"
args.support_by_frame = 6
assert(Scan.run(args, loop, stop, 0, landing).slide.starts_with_support == 0)
args.support_by_frame = 7
assert(Scan.run(args, loop, stop, 0, landing).slide.starts_with_support == 1)
args.compact = true
local dip = Scan.run(args, loop, stop, 0, function(at, from, offsets, fade)
	local rows = landing(at, from, offsets, fade)
	rows[26].LeftFoot = -0.2
	return rows
end)
assert(dip.starts_below_floor == 1 and dip.worst.offset_frame == 6.25)
for i, t in dip.worst.times do
	assert(t == (23 + i) / 120)
end
assert(#dip.worst.times == 3)

-- A higher sampling rate keeps the same end time and the same start grid.
local page = Scan.run({ fade = 2, samples_per_frame = 4 }, loop, loop, 0, landing)
assert(page.samples_per_start == 245 and page.starts_checked == 4 and page.next_frame == 4)
local short = { duration = 8 / 30, loops = false }
local exact = Scan.run(args, loop, short, 0, landing)
assert(exact.samples_per_start == 33)
local back = Scan.run({ fade = 0.11, handoff = true, samples_per_frame = 4 }, stop, loop, 0, landing)
assert(back.handoff.released and back.handoff.measured_until == 0.11 and back.samples_per_start == 19)

local invalidRates: { any } = { 0, 5, 1.5, false, "4" }
for _, invalid in invalidRates do
	args.samples_per_frame = invalid
	local ok, problem = pcall(Scan.run, args, loop, stop, 0, landing)
	assert(not ok and problem.code == "INVALID_ARGUMENT")
end
print("Transition sampling checks passed")
