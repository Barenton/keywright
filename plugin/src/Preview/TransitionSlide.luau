--!strict
-- The character moves forward along -Z. In root space a planted sole
-- should travel along +Z at the same speed, regardless of track weights.
local Errors = require("../Core/Errors")
local Roblox = require("../Core/Roblox")
local Store = require("../Editing/CurveEdit/Store")
local Pose = require("../Rigs/Pose")
local Rig = require("../Rigs/Rig")
local Sole = require("../Rigs/Sole")

local Slide = {}
local RATE = Store.FRAME_RATE

local function rounded(value: number): number
	return math.round(value * 1000) / 1000
end

export type Check = {
	floor: number,
	tolerance: number,
	result: any,
}

function Slide.new(params: any, floor: number, limits: { [string]: number }): Check?
	local support = params.support_foot
	if support ~= nil and support ~= "LeftFoot" and support ~= "RightFoot" then
		Errors.throw("INVALID_ARGUMENT", "support_foot must be LeftFoot or RightFoot.")
	end
	local deadline = params.support_by_frame
	if deadline ~= nil then
		if not support then
			Errors.throw("INVALID_ARGUMENT", "Set support_foot to give it a landing deadline.")
		end
		if type(deadline) ~= "number" or deadline % 1 ~= 0 or deadline < 0 then
			Errors.throw("INVALID_ARGUMENT", "support_by_frame must be a whole number of frames at or above 0.")
		end
	end
	if params.movement_speed == nil then
		if params.slide_studs ~= nil or params.movement_speed_to ~= nil or support ~= nil then
			Errors.throw("INVALID_ARGUMENT", "Set movement_speed to check sliding. Use 0 for a stationary character.")
		end
		return nil
	end
	for _, key in { "movement_speed", "movement_speed_to" } do
		local speed = params[key]
		if speed ~= nil and (type(speed) ~= "number" or not (speed >= 0 and speed < math.huge)) then
			Errors.throw("INVALID_ARGUMENT", `{key} must be a finite number of studs per second at or above 0.`)
		end
	end
	return {
		floor = floor,
		tolerance = limits.floor_studs,
		result = {
			movement_speed = params.movement_speed,
			movement_speed_to = params.movement_speed_to,
			slide_studs = limits.slide_studs,
			support_foot = support,
			support_by_frame = deadline,
			starts_with_support = if support then 0 else nil,
			starts_with_contact = 0,
			starts_with_slide = 0,
		},
	}
end

-- Integrate a linear change in speed through the fade. The frame after
-- it, and any extra time needed for a one-shot to release, use the final speed.
local function travel(check: Check, fade: number, time: number): number
	local start = check.result.movement_speed
	local finish = check.result.movement_speed_to or start
	if fade == 0 then
		return finish * time
	end
	local ramp = math.min(time, fade)
	return ramp * (start + (finish - start) * ramp / (2 * fade)) + (time - ramp) * finish
end

export type Plant = {
	at: number,
	from: number,
	foot: string,
	studs: number,
	offset: number,
	times: { number },
}

-- Keep a stationary plant distinct from a start without contact. Measuring
-- a possible entry must not change the counts or the worst slide in the scan.
function Slide.measure(
	check: Check,
	moments: { any },
	offsets: { number },
	stop: number,
	at: number,
	from: number,
	fade: number
): (Plant?, boolean?)
	local distances = {}
	for i = 1, stop do
		distances[i] = travel(check, fade, offsets[i])
	end
	local worst: Plant? = nil
	local support = check.result.support_foot
	local deadline = (check.result.support_by_frame or 0) / RATE
	local supported: boolean? = if support then false else nil
	for _, foot in { "LeftFoot", "RightFoot" } do
		local list = {}
		local first = 1
		local touchdown = nil
		for i = 1, stop + 1 do
			local sample = moments[i]
			if i <= stop and Sole.touching(sample[foot] - check.floor, check.tolerance) then
				if not sample.soles or not sample.soles[foot] then
					Errors.throw("PREVIEW_UNAVAILABLE", "The slide check is missing a foot pose.")
				end
				list[i] = { sole = sample.soles[foot] }
				touchdown = touchdown or i
				continue
			end
			-- A single brush against the floor cannot establish a plant.
			if i - first >= 3 then
				-- Allow flight before the first touch, never a gap after it.
				-- A handoff can include a sample between whole frames.
				if foot == support and first == touchdown and offsets[first] <= deadline and i == stop + 1 then
					supported = true
				end
				local distance, peak = Sole.drift(list, first, i - 1, 0, 1, distances)
				local studs = rounded(distance)
				if not worst or studs > worst.studs then
					local times = {}
					for frame = first, i - 1 do
						if i - first <= 8 or frame == first or frame == peak or frame == i - 1 then
							table.insert(times, offsets[frame])
						end
					end
					worst = {
						at = at,
						from = from,
						foot = foot,
						studs = studs,
						offset = offsets[peak],
						times = times,
					}
				end
			end
			first = i + 1
		end
	end
	return worst, supported
end

function Slide.record(check: Check, plant: Plant, supported: boolean?)
	local report = check.result
	report.starts_with_contact += 1
	if supported then
		report.starts_with_support += 1
	end
	if plant.studs > 0 and (not report.worst or plant.studs > report.worst.studs) then
		report.worst = plant
	end
	if plant.studs > report.slide_studs then
		report.starts_with_slide += 1
	end
end

-- Estimate the clip's native travel from level, grounded steps. Use
-- unblended poses so a mismatch in the fade cannot change the advice.
function Slide.stride(
	scan: Rig.Scan,
	feet: { string },
	floor: number,
	tolerance: number,
	speed: number,
	frames: { { [string]: CFrame } }
): any
	local previous: { [string]: Vector3 } = {}
	local steps = {}
	for _, joints in frames do
		local placed = Pose.place(scan, joints, Roblox.CFrame.new())
		for _, name in feet do
			local foot = placed[name]
			local size = scan.joints[name].part1.Size
			local height = Pose.lowestOf(foot, size, scan.joints[name].sharp) - floor
			if foot.UpVector.Y < math.cos(math.rad(5)) or not Sole.touching(height, tolerance) then
				previous[name] = nil
				continue
			end
			local center = foot.Position - foot.UpVector * (size.Y / 2)
			local before = previous[name]
			if before then
				table.insert(steps, (center - before) * RATE)
			end
			previous[name] = center
		end
	end
	if #steps < 2 then
		return nil
	end
	table.sort(steps, function(a, b)
		return a.Z < b.Z
	end)
	local median = steps[(#steps + 1) // 2].Z
	if median < Sole.MOVING_FLOOR then
		return nil
	end
	-- Decline a recommendation for shuffles and inconsistent or lateral travel.
	local steady = 0
	for _, step in steps do
		if math.sqrt(step.X ^ 2 + (step.Z - median) ^ 2) <= 0.2 * median then
			steady += 1
		end
	end
	if steady <= #steps / 2 then
		return nil
	end
	local rate = rounded(speed / median)
	if rate <= 0 or rate == math.huge then
		return nil
	end
	return { studs_per_second = rounded(median), recommended_speed = rate, steps = #steps }
end

return Slide
