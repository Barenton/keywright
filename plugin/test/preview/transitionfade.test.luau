--!strict
local Entry = require("../../src/Preview/TransitionEntry")
local Scan = require("../../src/Preview/TransitionScan")

local loop = { duration = 1, loops = true }
local function poses(offsets: { number }, drift: number?, dip: number?): { Scan.Heights }
	local moments: { Scan.Heights } = {}
	for i = 1, #offsets do
		local point = { if i == #offsets then drift or 0 else 0, 0 }
		moments[i] = {
			LeftFoot = if drift then 0 else 1,
			RightFoot = if i == 1 and dip then -dip else 1,
			soles = { LeftFoot = { point, point, point }, RightFoot = { point, point, point } },
		}
	end
	return moments
end

-- Keep the exact request and try only distinct, positive whole-frame fades.
local between = Entry.windows(0.15, 1)
assert(#between == 3 and between[1].fade == 0.15 and between[2].fade == 4 / 30 and between[3].fade == 5 / 30)
assert(#between[1].offsets == 7 and #between[2].offsets == 6)
local five = Entry.windows(0.166666667, 5)
assert(#five == 10 and five[2].fade == 1 / 30 and five[10].fade == 10 / 30)
local longest = Entry.windows(2, 5)
assert(#longest == 6 and longest[1].fade == 2 and longest[6].fade == 59 / 30)

-- The game always enters at 0.2 seconds. Only the four-frame fade matches
-- a plant accelerating from 0 to 30 studs/s in four frames. The last frame
-- follows the final speed. Using the requested fade would report a slide.
local opts = {
	fade = 5 / 30,
	from = 0.2,
	frame_from = 3,
	frame_to = 3,
	movement_speed = 0,
	movement_speed_to = 30,
	fade_search_frames = 1,
}
local attempts = {}
local report = Scan.run(opts, loop, loop, 0, function(at, from, offsets, fade)
	assert(at == 0.1 and from == 0.2)
	local frames = math.round(fade * 30)
	assert(#offsets == frames + 2)
	table.insert(attempts, frames)
	local sample = poses(offsets, 0)
	for i, step in sample do
		local k = i - 1
		local sole = (step.soles :: { [string]: { { number } } }).LeftFoot
		sole[1][2] = if k <= 4 then k * k / 8 else k - 2
	end
	return sample
end)
assert(table.concat(attempts, ",") == "5,6,4")
assert(report.starts_checked == 1 and report.fade == opts.fade and report.samples_per_start == 7)
assert(report.slide.starts_with_slide == 1 and report.slide.worst.studs == 0.5)
assert(report.from == 0.2 and not report.match_phase)
local pick = report.entry_search.recommendations[1]
assert(report.entry_search.radius_frames == 0 and report.entry_search.fade_radius_frames == 1)
assert(pick.fade == 4 / 30 and pick.from == 0.2 and pick.entry_frame == nil)
assert(pick.drift_studs == 0 and #pick.times == 6 and pick.times[6] == 5 / 30)

-- A tie keeps the phase and then prefers the longer fade. At double
-- speed, moving the entry by a frame is faster than changing the fade.
local function firstPassing(speed: number)
	local count = 0
	local r = Scan.run(
		{
			fade = 5 / 30,
			frame_to = 0,
			incoming_speed = speed,
			movement_speed = 0,
			entry_search_frames = 1,
			fade_search_frames = 1,
		},
		loop,
		loop,
		0,
		function(_, _, offsets)
			count += 1
			return poses(offsets, if count == 1 then 0.25 else 0.04)
		end
	)
	assert(count == 2 and r.entry_search.starts_with_alternative == 1)
	return r.entry_search.recommendations[1]
end
local equal = firstPassing(1)
assert(equal.fade == 6 / 30 and equal.from == 0)
local fast = firstPassing(2)
assert(fast.fade == 5 / 30 and fast.entry_frame == 1 and fast.from == 1 / 30)

-- Both settings must change. Reject the airborne alternative and the
-- dip on the other foot. Only the requested timing contributes to totals.
local mixed = Scan.run(
	{ fade = 5 / 30, frame_to = 0, movement_speed = 0, entry_search_frames = 2, fade_search_frames = 1 },
	loop,
	loop,
	0,
	function(_, from, offsets, fade)
		if fade == 4 / 30 and from == 29 / 30 then
			return poses(offsets, 0.07)
		end
		if fade == 6 / 30 then
			return poses(offsets, 0.01, 0.4)
		end
		if fade == 4 / 30 then
			return poses(offsets, nil)
		end
		return poses(offsets, 0.25, 0.01)
	end
)
local both = mixed.entry_search.recommendations[1]
assert(both.fade == 4 / 30 and both.entry_frame == 29 and both.matched_from == 0)
assert(mixed.starts_below_floor == 0 and mixed.worst.depth == 0.01 and mixed.slide.starts_with_contact == 1)
assert(mixed.slide.worst.studs == 0.25 and both.drift_studs == 0.07)
local exact = Scan.run(
	{ fade = opts.fade, fade_search_frames = 2, match_phase = true, frame_to = 0, movement_speed = 0 },
	loop,
	loop,
	0,
	function(_, _, offsets, fade)
		assert(fade == opts.fade)
		return poses(offsets, 0.05)
	end
)
assert(exact.entry_search.starts_passing_at_phase == 1 and #exact.entry_search.recommendations == 0)

-- Try every combination on failures without splitting a start between pages.
local blends, moments = 0, 0
local function failed(_: number, _from: number, offsets: { number }, _fade: number)
	blends += 1
	moments += #offsets
	return poses(offsets, 0.3)
end
local page = Scan.run(
	{ fade = 5 / 30, entry_search_frames = 2, fade_search_frames = 5, movement_speed = 0, compact = true },
	loop,
	loop,
	0,
	failed
)
assert(page.starts_checked == 1 and page.next_frame == 1 and page.entry_search.starts_unresolved == 1)
assert(blends == 50 and moments == 375 and page.entry_search.unresolved_ranges[1][1] == 0)
blends, moments = 0, 0
local tail = Scan.run(
	{ fade = 2, fade_search_frames = 2, frame_from = page.next_frame, movement_speed = 0 },
	loop,
	loop,
	0,
	failed
)
assert(tail.starts_checked == 5 and tail.frame_from == 1 and tail.next_frame == 6)
assert(blends == 15 and moments == 915 and tail.entry_search.starts_unresolved == 5)

local invalid: { { [string]: any } } = {
	{ fade_search_frames = false },
	{ fade_search_frames = 1.5 },
	{ fade_search_frames = 0 },
	{ fade_search_frames = -1 },
	{ fade_search_frames = 6 },
	{ fade_search_frames = math.huge },
	{ fade_search_frames = 0 / 0 },
	{ fade = 0 },
	{ handoff = true },
	{ entry_search_frames = 7, fade_search_frames = 5 },
	{ fade = 2, entry_search_frames = 7 },
}
blends = 0
for _, changes in invalid do
	local args: { [string]: any } = { fade = 5 / 30, fade_search_frames = 1, movement_speed = 0 }
	for key, value in changes do
		args[key] = value
	end
	local ok, err = pcall(Scan.run, args, loop, loop, 0, failed)
	assert(not ok and err.code == "INVALID_ARGUMENT")
end
assert(not pcall(Scan.run, { fade = 0.1, fade_search_frames = 1 }, loop, loop, 0, failed))
assert(not pcall(Scan.run, opts, loop, { duration = 1, loops = false }, 0, failed))
assert(blends == 0)
print("Transition fade search checks passed")
