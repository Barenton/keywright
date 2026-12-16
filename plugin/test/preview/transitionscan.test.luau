--!strict
local Kit = require("./preview/kit")
local Preview = Kit.Preview
local Scan = require("../../src/Preview/TransitionScan")

local function timing(duration: number, loops: boolean?)
	return { duration = duration, loops = loops == true }
end

local function level(_at: number, _from: number, offsets: { number })
	return table.create(#offsets, { LeftFoot = -2.35, RightFoot = -2.35 })
end

local calls = 0
local report = Scan.run(
	{ fade = 0.1, from = 0.2 },
	timing(1.00001),
	timing(0.3, true),
	-2.35,
	function(at, from, offsets)
		assert(at == calls / 30 and from == 0.2)
		assert(#offsets == 5 and offsets[1] == 0 and offsets[5] == 4 / 30)
		local heights = level(at, from, offsets)
		if calls == 0 then
			heights[1] = { LeftFoot = -2.45, RightFoot = -2.35 }
		elseif calls == 6 then
			heights[2] = { LeftFoot = -2.5, RightFoot = -2.5 }
			heights[3] = { LeftFoot = -2.5, RightFoot = -2.59 }
		elseif calls == 29 then
			heights[5] = { LeftFoot = -2.59, RightFoot = -2.35 }
		end
		calls += 1
		return heights
	end
)
assert(calls == 30 and report.starts_checked == 30 and report.next_frame == nil)
assert(report.starts_below_floor == 2 and table.concat(report.below_floor_frames, ",") == "6,29")
assert(report.minimum_clearance[1] == -0.1 and report.minimum_clearance[7] == -0.24)
assert(report.worst.frame == 6 and report.worst.offset_frame == 2)
assert(report.worst.depth == 0.24 and report.worst.foot == "RightFoot")

local summary = Scan.run(
	{ fade = 0.1, match_phase = true, frame_from = 3, compact = true },
	timing(3, true),
	timing(1.5, true),
	-2.35,
	function(at, from, offsets)
		local heights = level(at, from, offsets)
		local start = math.round(at * 30)
		if start == 3 or start == 4 or start == 62 then
			heights[3] = { LeftFoot = -2.55, RightFoot = -2.35 }
		end
		return heights
	end
)
assert(summary.minimum_clearance == nil and summary.below_floor_frames == nil)
assert(summary.next_frame == 63 and summary.starts_below_floor == 3)
assert(#summary.below_floor_ranges == 2 and table.concat(summary.below_floor_ranges[1], ",") == "3,4")
assert(table.concat(summary.below_floor_ranges[2], ",") == "62,62")
assert(summary.worst.at == 3 / 30 and math.abs(summary.worst.from - 0.05) < 1e-8)
assert(#summary.worst.times == 3 and summary.worst.times[2] == 2 / 30)
local clean = Scan.run({ fade = 0, compact = true }, timing(1), timing(1), -2.35, level)
assert(#clean.below_floor_ranges == 0 and clean.worst == nil)
local edge = Scan.run({ fade = 0, compact = true }, timing(1), timing(1), -2, level)
assert(#edge.worst.times == 2 and edge.worst.times[1] == 0 and edge.worst.times[2] == 1 / 30)
local matched = Scan.run(
	{ fade = 0.1, match_phase = true, frame_from = 15, frame_to = 15 },
	timing(1, true),
	timing(0.7, true),
	-2.25,
	function(at, from, offsets)
		assert(at == 0.5 and from == 0.35)
		return level(at, from, offsets)
	end
)
assert(matched.match_phase and matched.from == nil and matched.worst.from == 0.35)
assert(not report.match_phase and report.from == 0.2 and report.worst.from == 0.2)
local slow = Scan.run({ fade = 0.1, from = 0.92, incoming_speed = 0.5 }, timing(1), timing(1), -2.35, level)
assert(slow.samples_per_start == 5 and slow.from == 0.92)
assert(not pcall(Scan.run, { fade = 0.1, from = 0.8, incoming_speed = 2 }, timing(1), timing(1), -2.35, level))
for _, field in { "incoming_speed", "outgoing_speed" } do
	for _, speed in { 0, -1, "2", 0 / 0, math.huge } do
		assert(not pcall(Scan.run, { fade = 0.1, [field] = speed }, timing(1), timing(1, true), -2.35, level))
	end
end
for _, params in { { fade = 0.1, match_phase = "yes" }, { fade = 0.1, match_phase = true, from = 0 } } do
	assert(not pcall(Scan.run, params, timing(1, true), timing(1, true), -2.35, level))
end
for _, invalid in { timing(0, true), timing(1, false) } do
	local params = { fade = 0.1, match_phase = true }
	assert(not pcall(Scan.run, params, invalid, timing(1, true), -2.35, level))
	assert(not pcall(Scan.run, params, timing(1, true), invalid, -2.35, level))
end

local page = Scan.run({ fade = 0, frame_from = 3 }, timing(3), timing(1, false), -2.35, level)
assert(page.frame_from == 3 and page.frame_to == 62 and page.next_frame == 63 and page.samples_per_start == 2)
assert(page.starts_below_floor == 0 and page.worst == nil)
local tail =
	Scan.run({ fade = 0.11, frame_from = page.next_frame, frame_to = 70 }, timing(3), timing(1, false), -2.35, level)
assert(tail.starts_checked == 8 and tail.samples_per_start == 6 and tail.next_frame == nil)
local long = Scan.run({ fade = 2 }, timing(1), timing(4, false), -2.35, level)
assert(long.samples_per_start == 62 and long.next_frame == 16)
local pose = Scan.run({ fade = 0, floor_studs = 0.05 }, timing(0), timing(0, false), -2.25, level)
assert(pose.starts_checked == 1 and pose.starts_below_floor == 1)
for _, invalid in
	{
		{},
		{ fade = -1 },
		{ fade = 0, compact = "yes" },
		{ fade = 0 / 0 },
		{ fade = 3 },
		{ fade = 1 },
		{ fade = 0, from = 1.1 },
		{ fade = 0, from = 0.99 },
		{ fade = 0, frame_from = 2.1 },
		{ fade = 0, frame_from = 2, frame_to = 1 },
		{ fade = 0, frame_to = 30 },
		{ fade = 0, floor_studs = 0 },
		{ fade = 0, floor_studs = math.huge },
	}
do
	local ok, reason = pcall(Scan.run, invalid, timing(1), timing(1, false), -2.35, level)
	assert(not ok and reason.code == "INVALID_ARGUMENT")
end
local complete, problem = pcall(Scan.run, { fade = 0 }, timing(1), timing(1, false), -2.35, function()
	return {}
end)
assert(not complete and problem.code == "PREVIEW_UNAVAILABLE")
local world = Kit.newWorld()
local checkpoint = Preview.scanCheckpoint()
Preview.cancel("stop")
local continued, cancelled = pcall(checkpoint)
assert(not continued and cancelled.code == "PREVIEW_UNAVAILABLE")
local fresh = Preview.scanCheckpoint()
fresh()
world.now += 41
local finished, timeout = pcall(fresh)
assert(not finished and timeout.code == "PREVIEW_UNAVAILABLE")
Kit.Sampler.setEngine(nil)
print("Transition scan checks passed")
