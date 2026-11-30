--!strict
-- Remembered contacts and repin: a pin is remembered, pinned again after the hips change
-- with one operation, without drifting; chains, replacement, and keeping in step with edits.
-- Run with: lune run plugin/test/editing/curves/repin.test.luau

local Kit = require("./kit")

local blank = Kit.blank
local Curves = Kit.Curves
local keysOf = Kit.keysOf
local placedAt = Kit.placedAt
local realRun = Kit.realRun
local squat = Kit.squat

local ContactPlan = require("../../../src/Editing/CurveEdit/ContactPlan")

local check, case, finish = Kit.suite("repin")

local function contacts(clip: any): { any }
	return ContactPlan.load(clip).contacts
end

-- Every limb channel's keys, as text, to tell whether two clips' legs are the same.
local function legKeys(clip: any): string
	local parts = {}
	for _, joint in { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" } do
		for _, channel in { "rotation.x", "rotation.y", "rotation.z" } do
			for _, key in keysOf(clip, joint, channel) do
				table.insert(parts, string.format("%s %s %.4f %.6f", joint, channel, key.time, key.value))
			end
		end
	end
	return table.concat(parts, "\n")
end

case("a pinned foot is held where it was after the hips change, with one repin", function()
	local clip = squat(0.5)
	local changed = realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 1 } }) :: any
	check(
		"the pin is remembered",
		#contacts(clip) == 1 and changed.contacts_remembered == 1,
		changed.contacts_remembered
	)
	local held = placedAt(clip, 0.5).LeftFoot.Position
	-- The hips go lower: without a repin, the foot goes down with them.
	realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0.5, position = { 0, -0.8, 0 } },
		{ type = "auto_tangents", joints = { "LowerTorso" }, time_from = 0, time_to = 1 },
	})
	local moved = (placedAt(clip, 0.5).LeftFoot.Position - held).Magnitude
	check("before a repin, the foot moves with the hips", moved > 0.2, moved)
	local again = realRun(clip, { { type = "repin" } }) :: any
	local back = (placedAt(clip, 0.5).LeftFoot.Position - held).Magnitude
	check("after one repin, the foot is back where it was held", back < 0.002, back)
	check(
		"the result says it was pinned",
		again.contacts and again.contacts[1].status == "pinned",
		again.contacts and again.contacts[1].status
	)
	check("and every frame was reached", again.frames_out_of_reach == 0, again.frames_out_of_reach)
end)

case("pinning again and again changes nothing, blends included", function()
	-- A leg that swings, pinned over part of the clip with blends either side.
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { -30, 0, 0 } },
		{ type = "auto_tangents", joints = { "LeftUpperLeg" }, time_from = 0, time_to = 1 },
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.6, blend_in = 0.1, blend_out = 0.1 },
	})
	local once = legKeys(clip)
	for _ = 1, 3 do
		realRun(clip, { { type = "repin" } })
	end
	check("three repins leave the legs as one pin did", legKeys(clip) == once)
end)

case("a stance and the toe roll carrying on from it are a chain, not a replacement", function()
	local clip = squat(0.3)
	realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0, time_to = 0.4, on_floor = true },
		{
			type = "pin",
			part = "LeftFoot",
			time_from = 0.4,
			time_to = 0.6,
			pivot = "toe",
			roll = { 0, 30 },
			on_floor = true,
		},
	})
	local list = contacts(clip)
	check("both are remembered", #list == 2, #list)
	check(
		"the toe roll carries on from the stance",
		list[2] and list[2].follows == list[1].id,
		list[2] and list[2].follows
	)
	check("and keeps no target of its own", list[2] and list[2].hold == nil)
	local before = placedAt(clip, 0.5).LeftFoot.Position
	local changed = realRun(clip, { { type = "repin", parts = { "LeftFoot" } } }) :: any
	check("a repin pins both", changed.contacts_pinned == 2, changed.contacts_pinned)
	local after = placedAt(clip, 0.5).LeftFoot.Position
	check(
		"with nothing else changed, the roll is where it was",
		(after - before).Magnitude < 0.002,
		(after - before).Magnitude
	)
end)

case("a pin that overlaps a contact on the same limb replaces it", function()
	local clip = squat(0.3)
	realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 1 } })
	local changed = realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 0.8 } }) :: any
	check("the old one is replaced", changed.contacts_replaced == 1 and #contacts(clip) == 1, changed.contacts_replaced)
	local other = realRun(clip, { { type = "pin", part = "RightFoot", time_from = 0.2, time_to = 0.8 } }) :: any
	check("another limb's pin is a contact of its own", #contacts(clip) == 2 and other.contacts_replaced == nil)
end)

case("a pin with fit_hips is not remembered", function()
	local clip = squat(-0.6)
	local changed =
		realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 1, fit_hips = true } }) :: any
	check("nothing is remembered", #contacts(clip) == 0, #contacts(clip))
	check("and the result says so", changed.contacts_not_remembered == 1, changed.contacts_not_remembered)
end)

case("contacts keep in step with edits to timing and sides, and can be forgotten", function()
	local clip = squat(0.3)
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 2, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.3, time_to = 0.6 },
		{ type = "pin", part = "RightFoot", time_from = 0.3, time_to = 0.6 },
	})
	realRun(clip, { { type = "shift_time", time_from = 0.1, time_to = 1, offset = 0.5 } })
	local left = contacts(clip)[1]
	check(
		"shift_time moves a contact it covers whole",
		left and math.abs(left.args.time_from - 0.8) < 1e-6,
		left and left.args.time_from
	)
	local mirrored = realRun(clip, { { type = "mirror", mode = "right_to_left" } }) :: any
	local parts = {}
	for _, contact in contacts(clip) do
		table.insert(parts, contact.part)
	end
	check(
		"a mirror forgets the contacts on the side it writes over",
		#parts == 1 and parts[1] == "RightFoot",
		table.concat(parts, ",")
	)
	check("and says so", mirrored.contacts_forgotten == 1, mirrored.contacts_forgotten)
	local forgotten = realRun(clip, { { type = "forget_contacts", parts = { "RightFoot" } } }) :: any
	check("forget_contacts forgets the parts named", #contacts(clip) == 0 and forgotten.contacts_forgotten == 1)
	check("and with none left, nothing is kept on the clip", clip:GetAttribute(ContactPlan.ATTRIBUTE) == nil)
end)

case("read lists the contacts", function()
	local clip = squat(0.3)
	realRun(
		clip,
		{ { type = "pin", part = "LeftFoot", time_from = 0, time_to = 0.5, pivot = "toe", roll = { 0, 20 } } }
	)
	local read = Curves.read(clip, {}) :: any
	check(
		"with id, part, range and pivot",
		read.contacts and read.contacts[1].part == "LeftFoot" and read.contacts[1].pivot == "toe",
		read.contacts and read.contacts[1].part
	)
end)

case("a blank clip and other edits leave no contacts", function()
	local clip = blank()
	realRun(clip, { { type = "set_key", joint = "Head", time = 0, rotation = { 0, 10, 0 } } })
	check("nothing is kept", clip:GetAttribute(ContactPlan.ATTRIBUTE) == nil)
end)

case("a swing keyed again after pinning is taken as the limb's own motion, not undone", function()
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.6, blend_in = 0.2 },
	})
	-- The swing before the stance keyed anew, in the blend's frames.
	realRun(clip, { { type = "set_key", joint = "LeftUpperLeg", time = 0.2, rotation = { 40, 0, 0 } } })
	local keyed = placedAt(clip, 0.2).LeftFoot.Position
	realRun(clip, { { type = "repin" } })
	local after = placedAt(clip, 0.2).LeftFoot.Position
	-- At the blend's first frame the limb is all its own motion: the new key's.
	check("the new swing is kept where the blend begins", (after - keyed).Magnitude < 0.01, (after - keyed).Magnitude)
end)

case("a contact across a looping clip's end is pinned again across it", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0.9, time_to = 0.1, on_floor = true, travel = { 0, 0, 1.5 } },
	})
	local list = contacts(clip)
	check(
		"it is remembered with its range across the end",
		list[1] and list[1].args.time_from == 0.9 and list[1].args.time_to == 0.1
	)
	local at = { placedAt(clip, 0.95).LeftFoot.Position, placedAt(clip, 0.05).LeftFoot.Position }
	realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0, position = { 0, -0.2, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 1, position = { 0, -0.2, 0 } },
		{ type = "auto_tangents", joints = { "LowerTorso" }, time_from = 0, time_to = 1 },
		{ type = "repin" },
	})
	local drift = math.max(
		(placedAt(clip, 0.95).LeftFoot.Position - at[1]).Magnitude,
		(placedAt(clip, 0.05).LeftFoot.Position - at[2]).Magnitude
	)
	check("the foot travels as it did, on both sides of the end", drift < 0.005, drift)
end)

case("hands held against each other's arms in a circle are refused, with the reason", function()
	local clip = squat(0.2)
	realRun(clip, {
		{ type = "pin", part = "LeftHand", time_from = 0, time_to = 1, relative_to = "RightLowerArm" },
		{ type = "pin", part = "RightHand", time_from = 0, time_to = 1, relative_to = "LeftLowerArm" },
	})
	local problem = Kit.refusal(clip, { { type = "repin" } }) :: any
	check(
		"repin refuses",
		problem ~= nil and string.find(problem.message or "", "circle", 1, true) ~= nil,
		problem and problem.message
	)
end)

case("the contacts' text reads back as written", function()
	local Json = require("../../../src/Core/Json")
	local value = { a = 1, b = { 1.5, -2e-7, true, 'x"y\n' }, c = {} }
	local back = Json.decode(Json.encode(value))
	check(
		"numbers, booleans and strings",
		back.a == 1 and back.b[1] == 1.5 and back.b[2] == -2e-7 and back.b[3] == true and back.b[4] == 'x"y\n'
	)
end)

finish()
