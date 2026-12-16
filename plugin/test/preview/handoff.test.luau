--!strict
local Scan = require("../../src/Preview/TransitionScan")
local source = { duration = 1.07, loops = false }
local idle = { duration = 0.3, loops = true }
local function blend(at: number, from: number, offsets: { number })
	assert(math.abs(at - 0.96) < 1e-6 and from == 0.2)
	assert(offsets[5] == 0.11 and offsets[6] == 0.11 + 1 / 30)
	local result = {}
	for i, t in offsets do
		result[i] = {
			LeftFoot = if i == 3 then -2.5 else -2.35,
			RightFoot = if i > 6 then -3 else -2.34,
			hips = { if i < 3 then 3 else 0, 1, if i < 3 then 4 else 0 },
			outgoing = if t >= 0.11 then 0 else 0.5,
		}
	end
	return result
end
local report = Scan.run({ fade = 0.11, from = 0.2, handoff = true }, source, idle, -2.35, blend)
local h = report.handoff
assert(h.released and h.measured_until == 0.11 and report.samples_per_start == 6)
assert(h.hip_displacement_xz == 5 and h.max_hip_step == 5 and h.step_offset == 2 / 30)
assert(h.minimum_clearance == -0.15 and report.worst.foot == "LeftFoot" and report.worst.offset == 2 / 30)
assert(report.starts_checked == 1 and report.starts_below_floor == 1 and not report.next_frame)
assert(#h.times == 4 and h.times[1] == 0 and h.times[4] == 3 / 30)

local function cut(delay: number)
	return function(at: number, from: number, offsets: { number })
		assert(at == source.duration and from == 0 and offsets[1] == 0 and offsets[#offsets] <= 0.5)
		local result = {}
		for i, t in offsets do
			local weight = if delay == 0 then 0 else math.max(0, 1 - t / delay)
			result[i] = {
				LeftFoot = -2.35,
				RightFoot = -2.35,
				hips = { 0, 0, 3 * weight },
				before = { 0, 0, 3 },
				outgoing = weight,
			}
		end
		return result
	end
end
local params = { fade = 0, handoff = true }
local instant = Scan.run(params, source, idle, -2.35, cut(0)).handoff
assert(instant.max_hip_step == 3 and instant.step_offset == 0 and #instant.times == 2)
-- At the exact last key the Animator can release gradually even on a zero fade.
local delayed = Scan.run(params, source, idle, -2.35, cut(0.3)).handoff
assert(delayed.measured_until == 0.3 and delayed.released)
assert(delayed.hip_displacement_xz == 3 and delayed.max_hip_step == 0.333)
local partial = Scan.run(params, source, { duration = 0.1, loops = false }, -2.35, cut(0.3)).handoff
assert(not partial.released and partial.measured_until == 0.1 and partial.hip_displacement_xz == 1)
local fast = { fade = 0.1, handoff = true, outgoing_speed = 2, incoming_speed = 1.5 }
local scaled = Scan.run(fast, source, { duration = 0.2, loops = false }, -2.35, function(at, from, offsets)
	assert(math.abs(at - 0.87) < 1e-6 and from == 0)
	assert(#offsets == 5 and offsets[4] == 0.1)
	return table.create(#offsets, { LeftFoot = -2.35, RightFoot = -2.35, hips = { 0, 0, 0 }, outgoing = 1 })
end)
assert(math.abs(scaled.handoff.measured_until - 4 / 30) < 1e-9)
for _, bad in
	{
		{ handoff = 1, fade = 0 },
		{ handoff = true, fade = 2 },
		{ handoff = true, fade = 0.6, outgoing_speed = 2 },
		{ handoff = true, fade = 0, frame_from = 0 },
		{ handoff = true, fade = 0, frame_to = 0 },
		{ handoff = true, fade = 0, match_phase = true },
		{ handoff = true },
	}
do
	local ok, reason = pcall(Scan.run, bad, source, idle, -2.35, blend)
	assert(not ok and reason.code == "INVALID_ARGUMENT")
end
for _, bad in { idle, { duration = 0, loops = false } } do
	local ok, reason = pcall(Scan.run, params, bad, idle, -2.35, blend)
	assert(not ok and reason.code == "INVALID_ARGUMENT")
end
local ok, reason = pcall(Scan.run, params, source, idle, -2.35, function()
	return {}
end)
assert(not ok and reason.code == "PREVIEW_UNAVAILABLE")
print("One-shot handoff checks passed")
