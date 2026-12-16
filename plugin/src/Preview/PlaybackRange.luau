--!strict
-- One playhead drives both views. A second range deliberately retimes the
-- comparison. Without one, a shorter clip holds its last pose.
local Errors = require("../Core/Errors")
local Store = require("../Editing/CurveEdit/Store")

local PlaybackRange = {}

-- Bound the local pose cache, including when a clip is several minutes long.
local MAX_SECONDS = 10

function PlaybackRange.times(
	times: { number },
	duration: number,
	otherTimes: { number }?,
	otherDuration: number?
): ({ number }, { number }?, number)
	local start = times[1]
	-- On a shared clock either clip can end first. Keep sampling the longer
	-- clip through the requested end, even if the first one is already still.
	local last = if otherDuration and not otherTimes then math.max(duration, otherDuration) else duration
	local finish = math.min(times[2], last)
	if finish <= start or finish - start > MAX_SECONDS + Store.TIME_TOLERANCE then
		Errors.throw(
			"INVALID_ARGUMENT",
			"For studio_playback choose an increasing range of up to 10 seconds within the clip."
		)
	end
	local otherStart = if otherTimes then otherTimes[1] else start
	local otherEnd = if otherTimes then otherTimes[2] else finish
	if otherTimes and (otherEnd < otherStart or otherEnd - otherStart > MAX_SECONDS + Store.TIME_TOLERANCE) then
		Errors.throw(
			"INVALID_ARGUMENT",
			"For studio_playback keep compare_times in order and at most 10 seconds apart."
		)
	end
	local steps = math.max(1, math.ceil((finish - start - Store.TIME_TOLERANCE) * Store.FRAME_RATE))
	local primary: { number } = {}
	local secondary: { number }? = if otherDuration then {} else nil
	for i = 0, steps do
		local fraction = i / steps
		local time = if i == steps then finish else start + (finish - start) * fraction
		table.insert(primary, math.min(time, duration))
		if secondary and otherDuration then
			local at = if i == steps then otherEnd else otherStart + (otherEnd - otherStart) * fraction
			table.insert(secondary, math.min(at, otherDuration))
		end
	end
	return primary, secondary, finish - start
end

function PlaybackRange.index(share: number, count: number): number
	return 1 + math.round(math.clamp(share, 0, 1) * (count - 1))
end

return PlaybackRange
