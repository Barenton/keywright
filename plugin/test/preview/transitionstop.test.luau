--!strict
local Scan = require("../../src/Preview/TransitionScan")
local run = { duration = 0.7, loops = true }
local stop = { duration = 0.8, loops = false }

-- A left-foot stop from 6 studs/s. The leading foot follows the floor
-- through a four-frame slowdown. The other foot lands three samples in.
local function braking(_at: number, _from: number, offsets: { number }, fade: number)
	local rows: { Scan.Heights } = {}
	for i, t in offsets do
		local seconds = math.min(t, fade)
		local z = 6 * seconds * (1 - seconds / (2 * fade))
		local sole = { { 0, z }, { 0, z }, { 0, z } }
		rows[i] = {
			LeftFoot = 0,
			RightFoot = if i < 3 then 0.5 else 0,
			soles = { LeftFoot = sole, RightFoot = sole },
			hips = { 0, 0, 0 },
			outgoing = if t >= fade then 0 else 1,
		}
	end
	return rows
end

local args = {
	fade = 5 / 30,
	movement_speed = 6,
	movement_speed_to = 0,
	support_foot = "LeftFoot",
	frame_to = 3,
	fade_search_frames = 1,
}
local function sample(at: number, from: number, offsets: { number }, fade: number)
	local rows = braking(at, from, offsets, fade)
	if at > 0 and fade >= 5 / 30 then
		-- Lose contact on the first, a middle or the final sample.
		local index = if at < 0.05 then 1 elseif at < 0.09 then 4 else #rows
		rows[index].LeftFoot = 0.1
	end
	return rows
end
local report = Scan.run(args, run, stop, 0, sample)
local slide = report.slide
assert(slide.starts_with_contact == 4 and slide.starts_with_slide == 0)
assert(slide.support_foot == "LeftFoot" and slide.starts_with_support == 1)
assert(#slide.support_frames == 1 and slide.support_frames[1] == 0)
assert(report.entry_search.starts_passing_at_phase == 1 and report.entry_search.starts_with_alternative == 3)
for i, rec in report.entry_search.recommendations do
	assert(rec.frame == i and rec.matched_support == false and rec.matched_drift_studs == 0)
	assert(rec.fade == 4 / 30 and rec.from == 0 and rec.drift_studs == 0)
end

-- The trailing foot can touch down without supporting the entire stop.
local right: any = table.clone(args)
right.support_foot = "RightFoot"
right.compact = true
local late = Scan.run(right, run, stop, 0, sample)
assert(late.slide.starts_with_contact == 4 and late.slide.starts_with_support == 0)
assert(late.slide.support_frames == nil and #late.slide.support_ranges == 0)
assert(late.entry_search.starts_unresolved == 4)
local plain: any = table.clone(args)
plain.support_foot = nil
local loose = Scan.run(plain, run, stop, 0, sample)
assert(loose.slide.starts_with_support == nil and loose.slide.support_frames == nil)
assert(loose.entry_search.starts_passing_at_phase == 4)

-- Brake during flight. The first contact is two elapsed frames after
-- the cut, regardless of clip speed. Only the longer fade on start 1
-- keeps the landing down. A second plant cannot repair a broken first one.
local flight: any = table.clone(right)
flight.support_by_frame = 2
flight.outgoing_speed = 0.7
flight.incoming_speed = 0.5
local function landing(at: number, from: number, offsets: { number }, fade: number)
	local rows = braking(at, from, offsets, fade)
	if at >= 0.09 then
		rows[1].RightFoot = 0
	elseif at >= 0.05 then
		rows[4].RightFoot = 0.2
	elseif at > 0 and fade <= 5 / 30 then
		rows[3].RightFoot = 0.2
	end
	return rows
end
local landed = Scan.run(flight, run, stop, 0, landing)
assert(landed.slide.support_by_frame == 2 and landed.slide.starts_with_support == 1)
assert(table.concat(landed.slide.support_ranges[1], ",") == "0,0")
assert(landed.entry_search.starts_passing_at_phase == 1 and landed.entry_search.starts_unresolved == 2)
local alternative = landed.entry_search.recommendations[1]
assert(alternative.frame == 1 and alternative.fade == 6 / 30 and alternative.matched_support == false)
flight.support_by_frame = 1
assert(Scan.run(flight, run, stop, 0, landing).entry_search.starts_unresolved == 4)
flight.support_by_frame = 0
assert(Scan.run(flight, run, stop, 0, braking).slide.starts_with_support == 0)
flight.support_by_frame = 2
flight.fade, flight.fade_search_frames = 2 / 30, nil
-- A touchdown and just one more sample cannot establish support.
assert(Scan.run(flight, run, stop, 0, braking).slide.starts_with_support == 0)

-- A steady support foot must not hide sliding on the other foot.
local compact: any = table.clone(args)
compact.compact = true
local slip = Scan.run(compact, run, stop, 0, function(at, from, offsets, fade)
	local rows = braking(at, from, offsets, fade)
	local soles = rows[#rows].soles :: { [string]: { { number } } }
	soles.RightFoot = { { 1, 0 }, { 1, 0 }, { 1, 0 } }
	return rows
end)
assert(slip.slide.starts_with_support == 4 and slip.slide.starts_with_slide == 4)
assert(slip.slide.worst.foot == "RightFoot" and slip.entry_search.starts_unresolved == 4)
assert(#slip.slide.support_ranges == 1 and table.concat(slip.slide.support_ranges[1], ",") == "0,3")

-- At twice speed, 12 remaining clip frames fit the five-frame fade
-- and the following sample exactly. Longer alternatives must be skipped.
local short: any = table.clone(right)
short.frame_to, short.from, short.incoming_speed = 0, 0.4, 2
short.fade_search_frames = 3
local attempts = {}
local function count(at: number, from: number, offsets: { number }, fade: number)
	assert(at == 0 and from == 0.4)
	table.insert(attempts, math.round(fade * 30))
	return braking(at, from, offsets, fade)
end
local page = Scan.run(short, run, stop, 0, count)
assert(page.entry_search.starts_unresolved == 1 and table.concat(attempts, ",") == "5,4,3,2")
short.fade = 6 / 30
assert(not pcall(Scan.run, short, run, stop, 0, count) and #attempts == 4)

local handoff = { handoff = true, fade = 5 / 30, support_foot = "LeftFoot", movement_speed = 6, movement_speed_to = 0 }
local back = Scan.run(handoff, stop, run, 0, braking)
assert(back.handoff.released and back.slide.starts_with_support == 1 and back.slide.support_frames == nil)
local invalid: { { [string]: any } } = {
	{ support_foot = "LeftFoot" },
	{ support_foot = "LeftHand", movement_speed = 0 },
	{ support_foot = false, movement_speed = 0 },
	{ support_by_frame = 2, movement_speed = 0 },
	{ support_foot = "LeftFoot", support_by_frame = -1, movement_speed = 0 },
	{ support_foot = "LeftFoot", support_by_frame = 1.5, movement_speed = 0 },
	{ support_foot = "LeftFoot", support_by_frame = true, movement_speed = 0 },
	{ movement_speed = 0, match_phase = true, fade_search_frames = 1 },
	{ movement_speed = 0, entry_search_frames = 1, fade_search_frames = 1 },
}
for _, params in invalid do
	params.fade = 0.1
	local ok, problem = pcall(Scan.run, params, run, stop, 0, braking)
	assert(not ok and problem.code == "INVALID_ARGUMENT")
end
print("Braking transition checks passed")
