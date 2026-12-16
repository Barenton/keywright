--!strict
local Entry = require("../../src/Preview/TransitionEntry")
local Scan = require("../../src/Preview/TransitionScan")

local walk = { duration = 1, loops = true }
local run = { duration = 0.699999988079071, loops = true }

-- Distances use the actual loop duration. Ties go to the lower frame.
local function order(from: number, duration: number, radius: number, expected: string)
	local frames = Entry.frames(from / 30, duration / 30, radius)
	assert(table.concat(frames, ",") == expected, table.concat(frames, ","))
end
order(14, 21, 2, "13,15,12,16")
order(13.99999976, run.duration * 30, 2, "13,15,12,16")
order(0, 21, 2, "1,20,2,19")
order(20.5, 21, 2, "0,20,1,19")
order(1.2, 21, 2, "1,2,0,3")
order(0.1, 2.5, 1, "0,2,1")
order(0, 2.5, 7, "2,1")
order(0, 1, 7, "")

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

-- On frame 20 of the walk, the matching phase of the run is frame 14.
-- Reject a dip on the other foot and a brush without a plant. Stop on 12.
local params: { [string]: any } =
	{ fade = 5 / 30, movement_speed = 0, frame_from = 20, frame_to = 20, entry_search_frames = 2 }
local calls = {}
local function sample(at: number, from: number, offsets: { number })
	assert(at == 20 / 30 and #offsets == 7)
	local frame = math.round(from * 30)
	table.insert(calls, frame)
	if frame == 14 then
		return poses(offsets, 0.208, 0.01)
	elseif frame == 13 then
		return poses(offsets, 0, 0.11)
	elseif frame == 15 then
		return poses(offsets, nil)
	end
	return poses(offsets, 0.049, 0.02)
end
local report = Scan.run(params, walk, run, 0, sample)
assert(table.concat(calls, ",") == "14,13,15,12")
local search = report.entry_search
assert(report.match_phase and report.starts_checked == 1 and search.radius_frames == 2)
assert(search.starts_passing_at_phase == 0 and search.starts_with_alternative == 1 and search.starts_unresolved == 0)
local pick = search.recommendations[1]
assert(pick.frame == 20 and pick.at == 20 / 30 and pick.entry_frame == 12 and pick.from == 12 / 30)
assert(pick.matched_from == report.worst.from and pick.matched_minimum_clearance == -0.01)
assert(pick.matched_drift_studs == 0.208 and pick.drift_studs == 0.049 and pick.minimum_clearance == -0.02)
assert(#pick.times == 7 and pick.times[1] == 0 and pick.times[7] == 0.2)

-- Alternatives do not change any existing counters, measurements or replay.
assert(report.worst.depth == 0.01 and report.starts_below_floor == 0 and report.minimum_clearance[1] == -0.01)
assert(
	report.slide.starts_with_contact == 1 and report.slide.starts_with_slide == 1 and report.slide.worst.studs == 0.208
)
local ordinary = table.clone(params)
ordinary.entry_search_frames = nil
ordinary.match_phase = true
table.clear(calls)
local original = Scan.run(ordinary, walk, run, 0, sample)
assert(original.entry_search == nil and #calls == 1 and original.worst.from == report.worst.from)

-- A passing fractional match is preserved exactly. The scan uses the
-- caller's limits and never rounds the phase to a nearby whole frame.
local count = 0
local exact = Scan.run(
	{
		fade = 0.1,
		movement_speed = 0,
		slide_studs = 0.2,
		floor_studs = 0.15,
		frame_from = 1,
		frame_to = 1,
		entry_search_frames = 2,
	},
	walk,
	run,
	0,
	function(at, from, offsets)
		count += 1
		assert(from == at * run.duration)
		return poses(offsets, 0.2, 0.15)
	end
)
assert(count == 1 and exact.entry_search.starts_passing_at_phase == 1)
assert(#exact.entry_search.recommendations == 0 and #exact.entry_search.unresolved_frames == 0)

-- A stationary plant can replace a missing contact on the other side of
-- the seam. A frame outside the radius is never suggested.
for radius = 1, 2 do
	local result = Scan.run(
		{
			fade = 0.1,
			entry_search_frames = radius,
			match_phase = true,
			movement_speed = 0,
			frame_to = 0,
			compact = true,
		},
		walk,
		run,
		0,
		function(_, from, offsets)
			return poses(offsets, if from == 19 / 30 then 0 else nil)
		end
	)
	local found = result.entry_search
	assert(result.slide.starts_with_contact == 0 and found.unresolved_frames == nil)
	if radius == 1 then
		assert(
			found.starts_unresolved == 1 and found.unresolved_ranges[1][1] == 0 and found.unresolved_ranges[1][2] == 0
		)
	else
		local rec = found.recommendations[1]
		assert(rec.entry_frame == 19 and rec.drift_studs == 0 and rec.matched_drift_studs == nil)
	end
end

-- Page only between complete searches, including at the two-second fade limit.
for _, fade in { 0.1, 2 } do
	local first = 0
	repeat
		local blends, moments = 0, 0
		local page = Scan.run(
			{ fade = fade, movement_speed = 0, entry_search_frames = 7, frame_from = first },
			walk,
			walk,
			0,
			function(_, _, offsets)
				blends += 1
				moments += #offsets
				return poses(offsets, 0.3)
			end
		)
		assert(
			page.starts_checked > 0 and page.frame_from == first and page.frame_to == first + page.starts_checked - 1
		)
		assert(
			page.entry_search.starts_unresolved == page.starts_checked
				and page.slide.starts_with_slide == page.starts_checked
		)
		assert(blends == 15 * page.starts_checked and blends <= 60 and moments <= 1024)
		first = page.frame_to + 1
		assert(page.next_frame == (if first == 30 then nil else first))
	until first == 30
end

local invalidRadii: { number | boolean } = { false, 0, -1, 1.5, 8, math.huge, 0 / 0 }
for _, radius in invalidRadii do
	local invalid = table.clone(params)
	invalid.entry_search_frames = radius
	local ok, err = pcall(Scan.run, invalid, walk, run, 0, sample)
	assert(not ok and err.code == "INVALID_ARGUMENT")
end
local invalidOptions: { { [string]: any } } = {
	{ fade = 0.1, movement_speed = 0, match_phase = false },
	{ fade = 0.1, movement_speed = 0, from = 0 },
	{ fade = 0.1, movement_speed = 0, handoff = true },
	{ fade = 0.1 },
	{ fade = 0, movement_speed = 0 },
}
for _, args in invalidOptions do
	args.entry_search_frames = 2
	local ok, err = pcall(Scan.run, args, walk, run, 0, sample)
	assert(not ok and err.code == "INVALID_ARGUMENT")
end
for _, invalid in { { duration = 1, loops = false }, { duration = 0, loops = true } } do
	assert(not pcall(Scan.run, params, invalid, run, 0, sample))
	assert(not pcall(Scan.run, params, walk, invalid, 0, sample))
end
local complete, problem = pcall(
	Scan.run,
	params,
	walk,
	run,
	0,
	function(_: number, from: number, offsets: { number }): { Scan.Heights }
		return if math.round(from * 30) == 14 then poses(offsets, 0.5) else {}
	end
)
assert(not complete and problem.code == "PREVIEW_UNAVAILABLE")
print("Transition entry search checks passed")
