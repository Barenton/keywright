--!strict
-- Motion worth replaying. A quick reversal can be the point of an impact,
-- so these observations never contribute to validation warnings or errors.
local Errors = require("../Core/Errors")
local Roblox = require("../Core/Roblox")
local Frames = require("../Editing/CurveEdit/Frames")
local Store = require("../Editing/CurveEdit/Store")
local Pose = require("../Rigs/Pose")
local Rig = require("../Rigs/Rig")
local Validate = require("./Validate")

local Continuity = {}
local RATE = Store.FRAME_RATE
local BATCH = 240
local MAX_FINDINGS = 16
local WINDOW = 6 -- A flip can span five steps.
type Transforms = { [string]: CFrame }
type Frame = { joints: Transforms, parts: Transforms, time: number, angles: { [string]: number } }
type Record = (code: string, part: string, strength: number, detail: any) -> ()

local function rounded(n: number): number
	return math.round(n * 1000) / 1000
end

local function steps(a: Frame, b: Frame, part: string): Vector3
	return b.parts[part].Position - a.parts[part].Position
end

local function turn(a: Frame, b: Frame, part: string): Vector3
	-- Compare both rotation vectors in the joint's parent space. Subtracting
	-- Euler angles would flag a crossing from 179 to -179 degrees.
	local axis, angle = Frames.axisAngle(b.joints[part] * a.joints[part]:Inverse())
	return axis * math.deg(angle)
end

local function translation(window: { Frame }, part: string, record: Record)
	local n = #window
	local a, b, c = window[n - 2], window[n - 1], window[n]
	local before, after = steps(a, b, part), steps(b, c, part)
	local left, right = before.Magnitude, after.Magnitude
	if math.min(left, right) > 0.075 and before.Unit:Dot(after.Unit) < math.cos(math.rad(150)) then
		local degrees = math.deg(math.acos(math.clamp(before.Unit:Dot(after.Unit), -1, 1)))
		record("SHARP_REVERSAL", part, degrees, {
			time = b.time,
			times = { a.time, b.time, c.time },
			degrees = rounded(degrees),
			before_studs_per_second = rounded(left * RATE),
			after_studs_per_second = rounded(right * RATE),
		})
	end
	if n < 5 then
		return
	end
	-- Four successive steps. Ignore a stop, a corner or a sustained ramp
	-- in speed. The middle change must stand out on both sides.
	local x, y = window[n - 4], window[n - 3]
	local middle = steps(y, a, part)
	local change = math.abs(left - middle.Magnitude)
	if
		change > 0.18
		and math.min(left, middle.Magnitude) > 0.04
		and middle.Unit:Dot(before.Unit) > 0.8
		and change > 3 * math.max(math.abs(steps(x, y, part).Magnitude - middle.Magnitude), math.abs(right - left))
	then
		record("SPEED_STEP", part, change, {
			time = a.time,
			times = { x.time, y.time, a.time, b.time, c.time },
			before_studs_per_second = rounded(middle.Magnitude * RATE),
			after_studs_per_second = rounded(left * RATE),
		})
	end
end

local function rotation(window: { Frame }, part: string, record: Record?)
	local n = #window
	if n < 2 then
		return
	end
	-- Adjacent windows share four steps. Only the newest one needs
	-- another axis-angle conversion.
	window[n].angles[part] = turn(window[n - 1], window[n], part).Magnitude
	if not record then
		return
	end
	local peak, at = 0, 0
	for i = n - 1, 1, -1 do
		local step = window[i + 1].angles[part]
		if step > peak then
			peak, at = step, i + 1
		end
		if peak >= 40 then
			local degrees = turn(window[i], window[n], part).Magnitude
			if degrees >= 150 then
				local times = {}
				for j = i, n do
					table.insert(times, window[j].time)
				end
				record("POSSIBLE_FLIP", part, degrees, {
					time = window[at].time,
					times = times,
					degrees = rounded(degrees),
					peak_step_degrees = rounded(peak),
				})
			end
		end
	end
end

-- The player can repeat a one-shot too. Part centres include the motion
-- of their parents. Joint turns isolate where a change in angle came from.
local function restart(first: Frame, last: Frame, order: { string }): any
	local hips = order[1] -- LowerTorso on R15, Torso on R6
	local travel = steps(last, first, hips)
	local position = { part = hips, studs = 0 }
	local rotation = { joint = hips, degrees = 0 }
	for _, name in order do
		local studs = rounded(steps(last, first, name).Magnitude)
		local degrees = rounded(turn(last, first, name).Magnitude)
		if studs > position.studs then
			position.part, position.studs = name, studs
		end
		if degrees > rotation.degrees then
			rotation.joint, rotation.degrees = name, degrees
		end
	end
	return {
		times = { last.time, first.time },
		hip_displacement_xz = rounded(math.sqrt(travel.X ^ 2 + travel.Z ^ 2)),
		position = position,
		rotation = rotation,
	}
end

local function seam(opening: { Frame }, closing: { Frame }, tracks: { string }, order: { string }, record: Record): any
	local n = #closing
	local a, b, c = closing[n - 2], closing[n - 1], closing[n]
	local d, e, f = opening[1], opening[2], opening[3]
	local times = { a.time, b.time, c.time, d.time, e.time, f.time }
	local function compare(
		names: { string },
		delta: (Frame, Frame, string) -> Vector3,
		limit: number,
		unit: string
	): any
		local peak = nil
		for _, part in names do
			local incoming, outgoing = delta(b, c, part), delta(d, e, part)
			local jump = (outgoing - incoming).Magnitude
			-- A bend changes velocity every frame. Compare the seam to
			-- ordinary frame-to-frame acceleration immediately next to it.
			local nearby = math.max((incoming - delta(a, b, part)).Magnitude, (delta(e, f, part) - outgoing).Magnitude)
			local value = rounded(jump * RATE)
			if not peak or value > peak.change then
				peak = { part = part, change = value, unit = unit }
			end
			if jump > math.max(limit, 2.5 * nearby) then
				record("LOOP_VELOCITY", part, jump / limit, {
					time = 0,
					times = times,
					change = value,
					unit = unit,
					adjacent_change = rounded(nearby * RATE),
				})
			end
		end
		return peak
	end
	return {
		times = times,
		linear = compare(tracks, steps, 0.1, "studs/s"),
		angular = compare(order, turn, 12, "degrees/s"),
	}
end

function Continuity.run(scan: Rig.Scan, duration: number, loops: boolean, sample: ({ number }) -> { Transforms }): any
	local last = math.floor((duration + Store.TIME_TOLERANCE) * RATE)
	if last < 2 or duration > Store.MAX_TIME then
		return {
			status = "skipped",
			reason = if last < 2 then "Fewer than three frames." else "Clip exceeds the sampling range.",
		}
	end
	local order = Rig.order(scan.joints)
	local tracks = Rig.followed(scan.joints, Rig.additionalNames(scan.joints), #order)
	local best: { [string]: any } = {}
	local function record(code: string, part: string, strength: number, detail: any)
		local key = code .. "/" .. (detail.unit or "") .. "/" .. part
		if not best[key] or strength > best[key].strength then
			detail.code, detail.part, detail.frame = code, part, math.round(detail.time * RATE)
			best[key] = { strength = strength, detail = detail }
		end
	end
	local identity = Roblox.CFrame.new()
	local window: { Frame }, opening: { Frame } = {}, {}
	local capacity = math.min(WINDOW, last + 1)
	local function advance(frame: Frame, report: Record?)
		if #window == capacity then
			table.remove(window, 1)
		end
		table.insert(window, frame)
		if report and #window >= 3 then
			for _, part in tracks do
				translation(window, part, report)
			end
		end
		for _, part in order do
			rotation(window, part, report)
		end
	end
	local function batch(times: { number }, tail: boolean)
		local frames = sample(times)
		if #frames ~= #times then
			Errors.throw("PREVIEW_UNAVAILABLE", "The continuity scan returned an incomplete set of poses.")
		end
		for i, joints in frames do
			local frame: Frame =
				{ joints = joints, parts = Pose.place(scan, joints, identity), time = times[i], angles = {} }
			if not tail and #opening < capacity - 1 then
				table.insert(opening, frame)
			end
			advance(frame, if tail then nil else record)
		end
	end
	for first = 0, last, BATCH do
		local times = {}
		for frame = first, math.min(first + BATCH - 1, last) do
			local time = frame / RATE
			table.insert(times, if frame == last and duration - time <= Store.TIME_TOLERANCE then duration else time)
		end
		batch(times, false)
	end
	local checkSeam = loops and last >= 4
	if window[#window].time < duration then
		-- Count back from the exact end to keep every incoming step
		-- a full frame long, even when the clip ends between frames.
		local times = {}
		for i = if loops then capacity - 2 else 0, 0, -1 do
			table.insert(times, duration - i / RATE)
		end
		table.clear(window)
		batch(times, true)
	end
	local boundary = if checkSeam then seam(opening, window, tracks, order, record) else nil
	local replay = restart(opening[1], window[#window], order)
	if
		loops
		and replay.position.studs <= Validate.DEFAULTS.loop_position_studs
		and replay.rotation.degrees <= Validate.DEFAULTS.loop_rotation_degrees
	then
		-- The last pose and frame zero represent one instant. Replace
		-- the endpoint, then finish the windows that straddle the join.
		table.remove(window)
		advance(opening[1], nil)
		for i = 2, #opening do
			advance(opening[i], record)
		end
	end
	local findings: { any } = {}
	for _, item in best do
		table.insert(findings, item.detail)
	end
	table.sort(findings, function(a, b)
		if a.frame ~= b.frame then
			return a.frame < b.frame
		end
		if a.code ~= b.code then
			return a.code < b.code
		end
		if a.part ~= b.part then
			return a.part < b.part
		end
		return (a.unit or "") < (b.unit or "")
	end)
	local omitted = math.max(0, #findings - MAX_FINDINGS)
	while #findings > MAX_FINDINGS do
		table.remove(findings)
	end
	return {
		status = "checked",
		frame_rate = RATE,
		frames = last + 1,
		loop = loops,
		restart = replay,
		seam = boundary,
		findings = findings,
		omitted = omitted,
	}
end

return Continuity
