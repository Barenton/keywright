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

-- The refusal an edit gets on the rig with real geometry, or nil.
local function refusal(clip: any, operations: { any }): any
	local ok, problem = pcall(realRun, clip, operations)
	return if ok then nil else problem
end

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
	local made = changed.new_contacts and changed.new_contacts[1] or {}
	check(
		"and its id given",
		made.id == contacts(clip)[1].id and made.part == "LeftFoot" and made.operation == 0,
		made.id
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
	check("and keeps a target of its own, for if that one is forgotten", list[2] and list[2].hold ~= nil)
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
	table.sort(parts)
	check(
		"a mirror replaces the contacts on the side it writes with the other side's",
		table.concat(parts, ",") == "LeftFoot,RightFoot",
		table.concat(parts, ",")
	)
	check(
		"and says so",
		mirrored.contacts_forgotten == 1 and mirrored.contacts_mirrored == 1,
		mirrored.contacts_forgotten
	)
	local forgotten = realRun(clip, { { type = "forget_contacts", parts = { "RightFoot", "LeftFoot" } } }) :: any
	check("forget_contacts forgets the parts named", #contacts(clip) == 0 and forgotten.contacts_forgotten == 2)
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
	local problem = refusal(clip, { { type = "repin" } }) :: any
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

local function footAt(clip: any, time: number): any
	return placedAt(clip, time).LeftFoot.Position
end

-- Review findings, each a case that went wrong before.

case("a contact that can no longer be pinned refuses the edit, naming it", function()
	local clip = squat(0.3)
	realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 1 } })
	local plan = ContactPlan.load(clip)
	plan.contacts[1].args.relative_to = "NoSuchPart"
	ContactPlan.save(clip, plan)
	local problem = refusal(clip, { { type = "repin" } }) :: any
	check("the edit is refused", problem ~= nil)
	check(
		"saying which contact",
		problem and string.find(problem.message or "", "contact 1", 1, true) ~= nil,
		problem and problem.message
	)
end)

case("a key set after a pin in the same batch is the limb's own, not the pin's", function()
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.6, blend_in = 0.2 },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.2, rotation = { 40, 0, 0 } },
	})
	local keyed = footAt(clip, 0.2)
	realRun(clip, { { type = "repin" } })
	check("a repin keeps it", (footAt(clip, 0.2) - keyed).Magnitude < 0.01, (footAt(clip, 0.2) - keyed).Magnitude)
end)

case("a pin between frames, with blends, pins again to the same keys", function()
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { -30, 0, 0 } },
		{ type = "auto_tangents", joints = { "LeftUpperLeg" }, time_from = 0, time_to = 1 },
		{ type = "pin", part = "LeftFoot", time_from = 0.25, time_to = 0.75, blend_in = 0.1, blend_out = 0.1 },
	})
	local once = legKeys(clip)
	realRun(clip, { { type = "repin" } })
	realRun(clip, { { type = "repin" } })
	check("unchanged after two repins", legKeys(clip) == once)
	realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0.5, position = { 0, -0.3, 0 } },
		{ type = "auto_tangents", joints = { "LowerTorso" }, time_from = 0, time_to = 1 },
		{ type = "repin" },
	})
	local first = legKeys(clip)
	realRun(clip, { { type = "repin" } })
	check("after the hips change, a second repin changes nothing", legKeys(clip) == first)
end)

case("a narrower pin replacing a contact leaves nothing of the old hold", function()
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { -30, 0, 0 } },
		{ type = "auto_tangents", joints = { "LeftUpperLeg" }, time_from = 0, time_to = 1 },
	})
	local free = footAt(clip, 0.2)
	realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0.1, time_to = 0.9 } })
	realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.6 } })
	check(
		"outside the new pin, the leg moves as it did",
		(footAt(clip, 0.2) - free).Magnitude < 0.002,
		(footAt(clip, 0.2) - free).Magnitude
	)
end)

case("pins sharing just one frame are both kept", function()
	local clip = squat(0.3)
	realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 0.42 },
		{ type = "pin", part = "LeftFoot", time_from = 0.38, time_to = 0.65 },
	})
	check("two contacts", #contacts(clip) == 2, #contacts(clip))
end)

case("a follower is pinned after the contact it follows, whatever else is held against what", function()
	local clip = squat(0.2)
	realRun(clip, {
		{ type = "set_key", joint = "RightUpperArm", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "RightUpperArm", time = 1, rotation = { 60, 0, 0 } },
		{ type = "pin", part = "LeftHand", time_from = 0, time_to = 0.4, relative_to = "RightLowerArm" },
		{ type = "pin", part = "LeftHand", time_from = 0.4, time_to = 0.7 },
		{ type = "pin", part = "RightHand", time_from = 0, time_to = 1 },
	})
	-- Contact 1 was first pinned against the right arm before contact 3 moved it: pinned
	-- again after contact 3, it follows the arm as it now moves, and its follower after it.
	local changed = realRun(clip, { { type = "repin" } }) :: any
	local order = {}
	for _, entry in changed.contacts do
		table.insert(order, entry.id)
	end
	check(
		"the right hand first, then the left hand's chain",
		table.concat(order, ",") == "3,1,2",
		table.concat(order, ",")
	)
	local shared = placedAt(clip, 0.4).LeftHand.Position
	local next = placedAt(clip, 13 / 30).LeftHand.Position
	check(
		"the follower carries on from where contact 1 now ends",
		(next - shared).Magnitude < 0.002,
		(next - shared).Magnitude
	)
	local once = placedAt(clip, 0.2).LeftHand.Position
	realRun(clip, { { type = "repin" } })
	check("and a second repin changes nothing", (placedAt(clip, 0.2).LeftHand.Position - once).Magnitude < 0.002)
	-- Opposite hands held against each other's arms at different times are no circle.
	local apart = squat(0.2)
	realRun(apart, {
		{ type = "pin", part = "LeftHand", time_from = 0.1, time_to = 0.2, relative_to = "RightLowerArm" },
		{ type = "pin", part = "RightHand", time_from = 0.7, time_to = 0.8, relative_to = "LeftLowerArm" },
	})
	check("held at different times, they pin again", refusal(apart, { { type = "repin" } }) == nil)
end)

case("chains across a loop's end, and a follower whose contact is forgotten", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.7, time_to = 1 },
		{ type = "pin", part = "LeftFoot", time_from = 0, time_to = 0.2, pivot = "toe", roll = { 0, 20 } },
	})
	local list = contacts(clip)
	check(
		"the one at the start follows the one at the end",
		list[2] and list[2].follows == list[1].id,
		list[2] and list[2].follows
	)
	local held = footAt(clip, 0.1)
	realRun(clip, { { type = "forget_contacts", ids = { list[1].id } } })
	check("forgetting it leaves the follower on its own", contacts(clip)[1].follows == nil)
	realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0.1, position = { 0, -0.2, 0 } },
		{ type = "repin" },
	})
	check("held where it was", (footAt(clip, 0.1) - held).Magnitude < 0.005, (footAt(clip, 0.1) - held).Magnitude)
end)

case("fresh and matched travel pin again unchanged", function()
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.2, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.8, rotation = { -30, 0, 0 } },
		{
			type = "pin",
			part = "LeftFoot",
			time_from = 0.4,
			time_to = 0.6,
			blend_in = 0.1,
			blend_out = 0.1,
			fresh = true,
		},
	})
	local once = legKeys(clip)
	realRun(clip, { { type = "repin" } })
	check("fresh: unchanged", legKeys(clip) == once)
	local moving = squat(0.3)
	realRun(moving, {
		{ type = "set_key", joint = "LowerTorso", time = 0, position = { 0, 0, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 1, position = { 0, 0, 3 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.3, time_to = 0.6, travel = "match" },
	})
	local twice = legKeys(moving)
	local changed = realRun(moving, { { type = "repin" } }) :: any
	check("match: pinned again", changed.contacts_pinned == 1)
	check("match: unchanged", legKeys(moving) == twice)
end)

case("one key changed in a blend leaves the rest of it as the pin works it out", function()
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { -30, 0, 0 } },
		{ type = "auto_tangents", joints = { "LeftUpperLeg" }, time_from = 0, time_to = 1 },
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.6, blend_in = 0.2 },
	})
	local interior = footAt(clip, 0.3)
	-- The blend's first frame changed; then the hips are left alone and a repin runs.
	realRun(clip, { { type = "set_key", joint = "LeftLowerLeg", time = 0.2, rotation = { 0, 0, 0 } } })
	realRun(clip, { { type = "repin" } })
	local moved = (footAt(clip, 0.3) - interior).Magnitude
	-- Two frames on, the blend has the pin mostly in charge: a small change at most.
	check("frames it didn't change barely move", moved < 0.05, moved)
end)

case("retiming moves a contact's keys and records together", function()
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 2, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { -30, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.6, blend_in = 0.1, blend_out = 0.1 },
	})
	-- Everything the leg has moves, so its own motion under the pin is just later.
	realRun(clip, { { type = "shift_time", time_from = 0, time_to = 1, offset = 2 / 30 } })
	local shifted = legKeys(clip)
	realRun(clip, { { type = "repin" } })
	check("a repin after a shift changes nothing", legKeys(clip) == shifted)
	local loop = squat(0.4)
	loop.Loop = true
	realRun(loop, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { 30, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.3, time_to = 0.5 },
	})
	realRun(loop, { { type = "shift_time", time_from = 0, time_to = 1, offset = 0.1, wrap = true } })
	local c = contacts(loop)[1]
	check(
		"a wrapped shift moves it by the offset",
		c and math.abs(c.args.time_from - 0.4) < 1e-6,
		c and c.args.time_from
	)
end)

case("a time filter across a loop's end picks the contacts there", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 26 / 30, time_to = 4 / 30 },
		{ type = "pin", part = "RightFoot", time_from = 0.4, time_to = 0.6 },
	})
	local changed = realRun(clip, { { type = "repin", time_from = 0.9, time_to = 0.1 } }) :: any
	check(
		"the one across the end, not the other",
		changed.contacts_pinned == 1 and changed.contacts[1].part == "LeftFoot",
		changed.contacts_pinned
	)
end)

case("a stored contact that is not whole is dropped, not misread", function()
	local clip = squat(0.3)
	clip:SetAttribute(ContactPlan.ATTRIBUTE, '{"version":2,"next":1,"contacts":[{}]}')
	check("nothing is loaded", #contacts(clip) == 0)
	check("read still works", (Curves.read(clip, {}) :: any).contacts == nil)
	check("and so does repin", refusal(clip, { { type = "repin" } }) == nil)
end)

-- Second review's findings.

local function swingingLeg(clip: any)
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { -30, 0, 0 } },
		{ type = "auto_tangents", joints = { "LeftUpperLeg" }, time_from = 0, time_to = 1 },
	})
end

local function lowerHips(clip: any, drop: number)
	realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0.5, position = { 0, -drop, 0 } },
		{ type = "auto_tangents", joints = { "LowerTorso" }, time_from = 0, time_to = 1 },
	})
end

case("contacts whose blends overlap pin again to the same keys, however often", function()
	local clip = squat(0.4)
	swingingLeg(clip)
	realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 0.4, blend_out = 0.16 },
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.7, blend_in = 0.16, position = { 0, 0, 0.3 } },
	})
	lowerHips(clip, 0.3)
	realRun(clip, { { type = "repin" } })
	local once = legKeys(clip)
	realRun(clip, { { type = "repin" } })
	realRun(clip, { { type = "repin" } })
	check("unchanged by more repins", legKeys(clip) == once)
end)

case("replacing contacts after a repin leaves nothing of them outside the new hold", function()
	local reference = squat(0.4)
	swingingLeg(reference)
	lowerHips(reference, 0.3)
	local clip = squat(0.4)
	swingingLeg(clip)
	realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0.1, time_to = 0.4, blend_out = 0.1 },
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.8, blend_in = 0.1 },
	})
	lowerHips(clip, 0.3)
	realRun(clip, { { type = "repin" } })
	local changed = realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0.5, time_to = 0.7 },
		{ type = "pin", part = "LeftFoot", time_from = 0.15, time_to = 0.35 },
	}) :: any
	check("both replaced", changed.contacts_replaced == 2 and #contacts(clip) == 2, changed.contacts_replaced)
	-- Frames the old holds had and the new ones don't: the leg's own swing.
	for _, time in { 0.1, 0.8 } do
		local off = (footAt(clip, time) - footAt(reference, time)).Magnitude
		check(`at {time}, the leg swings as it would`, off < 0.002, off)
	end
end)

case("a closed loop with a chain across its end repins and stays closed", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.7, time_to = 1, blend_in = 0.1 },
		{
			type = "pin",
			part = "LeftFoot",
			time_from = 0,
			time_to = 0.2,
			pivot = "toe",
			roll = { 0, 20 },
			blend_out = 0.1,
		},
	})
	lowerHips(clip, 0.2)
	check("a repin", refusal(clip, { { type = "repin" } }) == nil)
	local once = legKeys(clip)
	check("and another", refusal(clip, { { type = "repin" } }) == nil)
	check("change nothing the second time", legKeys(clip) == once)
end)

case("a key set after pinning survives every repin, and a deleted one stays deleted", function()
	local clip = squat(0.4)
	swingingLeg(clip)
	realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.6, blend_in = 0.2 },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.2, rotation = { 40, 0, 0 } },
	})
	local keyed = footAt(clip, 0.2)
	realRun(clip, { { type = "repin" } })
	realRun(clip, { { type = "repin" } })
	check("kept after two repins", (footAt(clip, 0.2) - keyed).Magnitude < 0.01, (footAt(clip, 0.2) - keyed).Magnitude)
	-- A key the agent deletes in the pin's frames stays deleted when the pin is replaced.
	local other = squat(0.4)
	realRun(other, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.3, rotation = { 30, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 0.8 },
		{ type = "clear_keys", joints = { "LeftUpperLeg" }, channels = { "rotation" }, time_from = 0.3, time_to = 0.3 },
		{ type = "pin", part = "LeftFoot", time_from = 0.5, time_to = 0.7 },
	})
	local found = false
	for _, key in keysOf(other, "LeftUpperLeg", "rotation.x") do
		if math.abs(key.time - 0.3) < 1e-6 and math.abs(key.value - math.rad(30)) < 1e-4 then
			found = true
		end
	end
	check("the deleted key doesn't come back", not found)
end)

case("frames a pin starting just after a frame writes are its own", function()
	local clip = squat(0.3)
	realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0.4005, time_to = 0.6 } })
	local window = ContactPlan.window(contacts(clip)[1].args, 1, false)
	check("its guard frame is the one before 0.4", math.abs(window[1][1] - 11 / 30) < 1e-6, window[1][1])
	local changed = realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 13 / 30 } }) :: any
	check("a pin holding the same two frames replaces it", changed.contacts_replaced == 1, changed.contacts_replaced)
end)

case("a wrapped shift moves contacts clear of the loop's end, and forgets those at it", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.6, time_to = 0.8, at = 0.25, travel = { 0, 0, 0.6 } },
		{ type = "pin", part = "RightFoot", time_from = 0.9, time_to = 0.1 },
	})
	local held = footAt(clip, 0.7)
	local changed =
		realRun(clip, { { type = "shift_time", time_from = 0, time_to = 1, offset = -0.3, wrap = true } }) :: any
	check("the one at the end is forgotten", changed.contacts_forgotten == 1 and #contacts(clip) == 1)
	local moved = footAt(clip, 0.4)
	check("the travelling foot moved with the clip", (moved - held).Magnitude < 0.01, (moved - held).Magnitude)
	realRun(clip, { { type = "repin" } })
	check(
		"and pins again where it is",
		(footAt(clip, 0.4) - moved).Magnitude < 0.005,
		(footAt(clip, 0.4) - moved).Magnitude
	)
end)

case(
	"holds against each other's arms that don't overlap in time are no circle; shared frames keep their order",
	function()
		local clip = squat(0.2)
		realRun(clip, {
			{ type = "pin", part = "LeftHand", time_from = 0.1, time_to = 0.2, relative_to = "RightLowerArm" },
			{ type = "pin", part = "RightHand", time_from = 7 / 30, time_to = 10 / 30, relative_to = "LeftLowerArm" },
		})
		check("no refusal", refusal(clip, { { type = "repin" } }) == nil)
		local other = squat(0.2)
		realRun(other, {
			{ type = "set_key", joint = "RightUpperArm", time = 0, rotation = { 0, 0, 0 } },
			{ type = "set_key", joint = "RightUpperArm", time = 1, rotation = { 60, 0, 0 } },
			{ type = "pin", part = "LeftHand", time_from = 0.1, time_to = 0.4, relative_to = "RightLowerArm" },
			{ type = "pin", part = "LeftHand", time_from = 0.4, time_to = 20 / 30, position = { 0.5, 0, -1 } },
			{ type = "pin", part = "RightHand", time_from = 0.1, time_to = 0.32 },
		})
		local changed = realRun(other, { { type = "repin" } }) :: any
		local order = {}
		for _, entry in changed.contacts do
			table.insert(order, entry.id)
		end
		check(
			"the left hand's earlier contact before its later one",
			table.concat(order, ",") == "3,1,2",
			table.concat(order, ",")
		)
	end
)

case("a follower let go after its contact moved stays where it last was", function()
	local clip = squat(0.2)
	realRun(clip, {
		{ type = "pin", part = "LeftHand", time_from = 0, time_to = 0.4, relative_to = "RightLowerArm" },
		{ type = "pin", part = "LeftHand", time_from = 0.4, time_to = 0.7 },
	})
	-- The arm it is held against moves, and a repin takes the chain with it.
	realRun(clip, {
		{ type = "set_key", joint = "RightUpperArm", time = 0, rotation = { 50, 0, 0 } },
		{ type = "set_key", joint = "RightUpperArm", time = 1, rotation = { 50, 0, 0 } },
		{ type = "repin" },
	})
	local placed = placedAt(clip, 0.55).LeftHand.Position
	realRun(clip, { { type = "forget_contacts", ids = { contacts(clip)[1].id } } })
	realRun(clip, { { type = "repin" } })
	local off = (placedAt(clip, 0.55).LeftHand.Position - placed).Magnitude
	check("the second contact stays where the chain last put it", off < 0.005, off)
end)

case("stored keys that don't read are dropped, not a crash", function()
	local clip = squat(0.3)
	realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 0.5 } })
	local text = clip:GetAttribute(ContactPlan.ATTRIBUTE)
	clip:SetAttribute(
		ContactPlan.ATTRIBUTE,
		(string.gsub(text, '"left":{"LeftFoot rotation.x":%[', '"left":{"LeftFoot rotation.x":[17,'))
	)
	check("repin still runs", refusal(clip, { { type = "repin" } }) == nil)
end)

-- Third review's findings.

local function changeless(clip: any): boolean
	local once = legKeys(clip)
	local ok = refusal(clip, { { type = "repin" } }) == nil
	return ok and legKeys(clip) == once
end

case("a wider replacement keeps a key set where the old contacts didn't reach", function()
	local clip = squat(0.4)
	swingingLeg(clip)
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.7, rotation = { 35, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.1, time_to = 0.2 },
		{ type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 0.4 },
		{ type = "pin", part = "LeftFoot", time_from = 0.25, time_to = 0.65, blend_out = 0.16 },
	})
	check("the next repin changes nothing", changeless(clip))
end)

case("a shift moving two neighbouring groups moves each one's records once", function()
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 2, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.2, rotation = { 20, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.4, rotation = { -20, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 8 / 30 },
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 14 / 30 },
	})
	realRun(clip, { { type = "shift_time", time_from = 0, time_to = 1, offset = 0.2 } })
	check("both moved", #contacts(clip) == 2 and math.abs(contacts(clip)[1].args.time_from - 0.4) < 1e-6)
	check("and a repin changes nothing", changeless(clip))
end)

case("a contact across a loop's end is forgotten when the loop gets longer or stops looping", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.9, time_to = 0.1 },
		{ type = "pin", part = "RightFoot", time_from = 0.4, time_to = 0.6 },
	})
	local changed = realRun(clip, {
		{ type = "set_key", joint = "Head", time = 2, rotation = { 0, 0, 0 } },
		{ type = "repin" },
	}) :: any
	check(
		"the one across the end is forgotten",
		changed.contacts_forgotten == 1 and #contacts(clip) == 1,
		changed.contacts_forgotten
	)
	check("and only the other pinned", changed.contacts_pinned == 1, changed.contacts_pinned)
	local other = squat(0.3)
	other.Loop = true
	realRun(other, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.9, time_to = 0.1 },
	})
	realRun(other, { { type = "set_properties", loop = false } })
	check("turning the loop off, repin still runs", refusal(other, { { type = "repin" } }) == nil)
	check("without the contact", #contacts(other) == 0)
end)

case("retiming that isn't by whole frames forgets contacts instead of misplacing them", function()
	local clip = squat(0.3)
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 2, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 0.4 },
	})
	local changed = realRun(clip, { { type = "shift_time", time_from = 0.1, time_to = 1, offset = -0.5 / 30 } }) :: any
	check("a half-frame shift forgets it", changed.contacts_forgotten == 1, changed.contacts_forgotten)
	local loop = squat(0.3)
	loop.Loop = true
	realRun(loop, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.4, time_to = 0.6 },
	})
	local wrapped =
		realRun(loop, { { type = "shift_time", time_from = 0, time_to = 1, offset = 0.015, wrap = true } }) :: any
	check("so does a wrapped one", wrapped.contacts_forgotten == 1, wrapped.contacts_forgotten)
end)

case("a ripple moving a contact's keys moves or forgets the contact, never leaves it", function()
	local clip = squat(0.3)
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 0.4 },
		{
			type = "clear_keys",
			joints = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" },
			channels = { "rotation" },
			time_from = 0,
			time_to = 0.29,
		},
	})
	local changed =
		realRun(clip, { { type = "scale_time", time_from = 0, time_to = 0.29, factor = 1.5, ripple = true } }) :: any
	local c = contacts(clip)[1]
	check(
		"forgotten, or moved with its keys",
		changed.contacts_forgotten == 1 or (c and c.args.time_from > 0.25),
		changed.contacts_forgotten
	)
end)

case("a travelling hold across a loop's end, with its reference time before it, pins again in place", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.85, time_to = 0.1, at = 0.7, travel = { 0, 0, 0.3 } },
	})
	local before = footAt(clip, 0.9)
	realRun(clip, { { type = "repin" } })
	check("unchanged at 0.9", (footAt(clip, 0.9) - before).Magnitude < 0.002, (footAt(clip, 0.9) - before).Magnitude)
end)

case("hands writing the same frame go in order; ones a frame apart are no circle", function()
	local clip = squat(0.2)
	realRun(clip, {
		{ type = "pin", part = "LeftHand", time_from = 0.2, time_to = 0.4, relative_to = "RightLowerArm" },
		{ type = "pin", part = "RightHand", time_from = 0.4, time_to = 0.6, position = { 1, 0, -1.5 } },
	})
	local changed = realRun(clip, { { type = "repin" } }) :: any
	local order = {}
	for _, entry in changed.contacts do
		table.insert(order, entry.id)
	end
	check(
		"the right hand first, as it moves the arm the left is held against",
		table.concat(order, ",") == "2,1",
		table.concat(order, ",")
	)
	local apart = squat(0.2)
	realRun(apart, {
		{ type = "pin", part = "LeftHand", time_from = 0.2, time_to = 0.245, relative_to = "RightLowerArm" },
		{ type = "pin", part = "RightHand", time_from = 0.24, time_to = 0.31, relative_to = "LeftLowerArm" },
	})
	check("frames 6–7 and 8–9 are no circle", refusal(apart, { { type = "repin" } }) == nil)
end)

case("pins between frames that share a frame are a chain", function()
	local clip = squat(0.3)
	realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 0.415 },
		{ type = "pin", part = "LeftFoot", time_from = 0.385, time_to = 0.6, pivot = "toe", roll = { 0, 20 } },
	})
	local list = contacts(clip)
	check("the second follows the first", list[2] and list[2].follows == list[1].id, list[2] and list[2].follows)
end)

case("a key let go by forgetting, then deleted, stays deleted", function()
	local clip = squat(0.4)
	swingingLeg(clip)
	realRun(clip, {
		{ type = "pin", part = "LeftFoot", time_from = 0.1, time_to = 0.25 },
		{ type = "pin", part = "LeftFoot", time_from = 0.35, time_to = 0.6, blend_in = 0.1 },
	})
	realRun(clip, {
		{ type = "forget_contacts", ids = { 1 } },
		-- A frame both contacts wrote: the forgotten one's keys there are let go as the limb's.
		{
			type = "clear_keys",
			joints = { "LeftUpperLeg" },
			channels = { "rotation" },
			time_from = 8 / 30,
			time_to = 8 / 30,
		},
		{ type = "pin", part = "LeftFoot", time_from = 0.45, time_to = 0.55 },
	})
	local back = false
	for _, key in keysOf(clip, "LeftUpperLeg", "rotation.x") do
		if math.abs(key.time - 8 / 30) < 1e-6 then
			back = true
		end
	end
	check("no key there", not back)
end)

case("setting a limb back never shortens the clip under a pin at its end", function()
	local clip = blank()
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 10, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { -10, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.6, time_to = 1 },
		{ type = "clear_keys", joints = { "LeftUpperLeg" }, channels = { "rotation" }, time_from = 1, time_to = 1 },
	})
	check("repin runs", refusal(clip, { { type = "repin" } }) == nil)
end)

case("stored values of the wrong kind are dropped, not run", function()
	local clip = squat(0.3)
	realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 0.5, blend_out = 0.1 } })
	local text = clip:GetAttribute(ContactPlan.ATTRIBUTE)
	local corrupted, found = string.gsub(text, '"blend_out":[%d%.eE%-]+', '"blend_out":"invalid"')
	check("(the record was changed)", found == 1, found)
	clip:SetAttribute(ContactPlan.ATTRIBUTE, corrupted)
	check("a bad argument drops the contact", #contacts(clip) == 0)
	swingingLeg(clip)
	realRun(clip, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 0.5 } })
	text = clip:GetAttribute(ContactPlan.ATTRIBUTE)
	local bad, keys = string.gsub(text, '"i":(%d)', '"i":%1,"l":"bad"', 1)
	check("(a key was changed)", keys == 1, keys)
	clip:SetAttribute(ContactPlan.ATTRIBUTE, bad)
	check("a bad key drops the limb's keys, and repin still runs", refusal(clip, { { type = "repin" } }) == nil)
end)

-- Fourth review's findings.

case("an exact shift that lengthens a loop keeps a contact clear of its end", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.65, time_to = 0.8 },
	})
	local changed = realRun(clip, { { type = "shift_time", time_from = 0, time_to = 1, offset = 0.2 } }) :: any
	check("kept", changed.contacts_forgotten == nil and #contacts(clip) == 1, changed.contacts_forgotten)
	check("and moved", math.abs(contacts(clip)[1].args.time_from - 0.85) < 1e-6)
end)

case("a replacement doesn't feed itself the old pin's last key", function()
	-- Hips that move, and no key at the end but the pin's.
	local function hips(clip: any)
		realRun(clip, {
			{ type = "set_key", joint = "LowerTorso", time = 0, position = { 0, 0, 0 } },
			{ type = "set_key", joint = "LowerTorso", time = 0.9, position = { 0, -0.5, 0.3 } },
			{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 10, 0, 0 } },
		})
	end
	local reference = blank()
	hips(reference)
	realRun(reference, { { type = "pin", part = "LeftFoot", time_from = 0.6, time_to = 0.8 } })
	local clip = blank()
	hips(clip)
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { -40, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.6, time_to = 1 },
		{ type = "clear_keys", joints = { "LeftUpperLeg" }, channels = { "rotation" }, time_from = 1, time_to = 1 },
	})
	check("(the clip is a second long only by the pin's keys)", math.abs(Curves.duration(clip) - 1) < 1e-6)
	local changed = refusal(clip, { { type = "pin", part = "LeftFoot", time_from = 0.6, time_to = 0.8 } })
	check("the replacement runs", changed == nil, changed and changed.message)
	local off = (footAt(clip, 0.7) - footAt(reference, 0.7)).Magnitude
	check("and holds as a pin of the leg without that key does", off < 0.01, off)
end)

case("a follower with its own reference time pins again from it", function()
	local clip = squat(0.3)
	realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0, position = { 0, 0, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 1, position = { 0, 0, -1 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.2, time_to = 0.4, travel = { 0, 0, 0.5 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.385, time_to = 0.6, at = 0.4, travel = { 0, 0, 0.5 } },
	})
	check("it follows", contacts(clip)[2] and contacts(clip)[2].follows == contacts(clip)[1].id)
	check("and a repin changes nothing", changeless(clip))
end)

case("blends meeting where both have no weight are no circle", function()
	local clip = squat(0.2)
	realRun(clip, {
		{
			type = "pin",
			part = "LeftHand",
			time_from = 0.2,
			time_to = 0.4,
			blend_out = 0.1,
			relative_to = "RightLowerArm",
		},
		{
			type = "pin",
			part = "RightHand",
			time_from = 0.6,
			time_to = 0.8,
			blend_in = 0.1,
			relative_to = "LeftLowerArm",
		},
	})
	check("repin runs", refusal(clip, { { type = "repin" } }) == nil)
end)

case("forgetting a cut group after a shift leaves a moved one's keys to it", function()
	local clip = squat(0.4)
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 2, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 19 / 30, rotation = { 5, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1.5, rotation = { -30, 0, 0 } },
		{ type = "auto_tangents", joints = { "LeftUpperLeg" }, time_from = 0, time_to = 1.5 },
		{ type = "pin", part = "LeftFoot", time_from = 0.3, time_to = 0.5 },
		{ type = "pin", part = "LeftFoot", time_from = 0.6, time_to = 0.8 },
		-- A gap in the first pin's keys, so the second can move into its frames.
		{
			type = "clear_keys",
			joints = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" },
			channels = { "rotation" },
			time_from = 0.4,
			time_to = 0.5,
		},
	})
	-- The second contact's own keys (the swing under it) before the shift.
	local function ownKeys(): { [string]: number }
		local found = {}
		local limb = ContactPlan.load(clip).limbs.LeftFoot
		for _, packed in (limb and limb.own["LeftUpperLeg rotation.x"]) or {} do
			found[string.format("%.4f", packed.t)] = packed.v
		end
		return found
	end
	local before = ownKeys()
	-- The shift cuts the first group (its last frame moves, the rest stays) and moves the
	-- second whole, into the first one's frames.
	local changed = realRun(clip, { { type = "shift_time", time_from = 0.51, time_to = 1.2, offset = -4 / 30 } }) :: any
	check("the cut group is forgotten", changed.contacts_forgotten == 1, changed.contacts_forgotten)
	check("the other moved", #contacts(clip) == 1 and math.abs(contacts(clip)[1].args.time_from - 14 / 30) < 1e-6)
	-- Its own keys arrive four frames earlier as they were, not replaced by its pin's output.
	local after = ownKeys()
	local intact, checked = true, 0
	for frame = 17, 25 do
		local was = before[string.format("%.4f", frame / 30)]
		if was then
			checked += 1
			local now = after[string.format("%.4f", (frame - 4) / 30)]
			if now == nil or math.abs(now - was) > 1e-9 then
				intact = false
			end
		end
	end
	check("its own keys moved with it, as they were", checked > 0 and intact, checked)
end)

case("a wrapped shift on a loop that isn't whole frames long forgets contacts", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1.015, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.75, time_to = 0.85 },
	})
	local changed =
		realRun(clip, { { type = "shift_time", time_from = 0, time_to = 1.015, offset = 0.5, wrap = true } }) :: any
	check("forgotten", changed.contacts_forgotten == 1, changed.contacts_forgotten)
end)

case("an edit that changes the loop on its own is seen at once", function()
	local clip = squat(0.3)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.9, time_to = 0.1 },
	})
	local off = realRun(clip, { { type = "set_properties", loop = false } }) :: any
	check(
		"turning looping off forgets the contact across the end",
		off.contacts_forgotten == 1 and #contacts(clip) == 0,
		off.contacts_forgotten
	)
	local longer = squat(0.3)
	longer.Loop = true
	realRun(longer, {
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.9, time_to = 0.1 },
	})
	local grown = realRun(longer, { { type = "set_key", joint = "Head", time = 2, rotation = { 0, 0, 0 } } }) :: any
	check("so does making the loop longer", grown.contacts_forgotten == 1, grown.contacts_forgotten)
end)

case("a loop whose only end keys a contact across it wrote pins again, still closed", function()
	local clip = blank()
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 10, 0, 0 } },
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 0, 0 } },
		{ type = "pin", part = "LeftFoot", time_from = 0.9, time_to = 0.1, position = { -0.5, -2.8, -0.3 } },
	})
	-- Only the pin's keys keep the loop a second long now.
	realRun(clip, { { type = "clear_keys", joints = { "Head" }, time_from = 1, time_to = 1 } })
	check("(still a second long)", math.abs(Curves.duration(clip) - 1) < 1e-6, Curves.duration(clip))
	local problem = refusal(clip, { { type = "repin" } })
	check("repin runs", problem == nil, problem and problem.message)
end)

-- Mirroring carries contacts across.

-- A left leg stepping in a 1-second loop: heel roll, flat, toe roll, on a moving floor.
local function leftStep(clip: any)
	clip.Loop = true
	realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0, position = { 0, -0.25, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 0.5, position = { 0, -0.25, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 1, position = { 0, -0.25, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 25, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.5, rotation = { -20, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0.8, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1, rotation = { 25, 0, 0 } },
		{ type = "set_key", joint = "LeftLowerLeg", time = 0, rotation = { 0, 0, 0 } },
		{ type = "set_key", joint = "LeftLowerLeg", time = 0.7, rotation = { -60, 0, 0 } },
		{ type = "set_key", joint = "LeftLowerLeg", time = 1, rotation = { 0, 0, 0 } },
		{ type = "auto_tangents", time_from = 0, time_to = 1 },
		{
			type = "pin",
			part = "LeftFoot",
			time_from = 0,
			time_to = 0.1,
			pivot = "heel",
			roll = { 15, 0 },
			on_floor = true,
			travel = { 0, 0, 3 },
		},
		{ type = "pin", part = "LeftFoot", time_from = 0.1, time_to = 0.4, on_floor = true, travel = { 0, 0, 3 } },
		{
			type = "pin",
			part = "LeftFoot",
			time_from = 0.4,
			time_to = 0.6,
			pivot = "toe",
			roll = { 0, 25 },
			on_floor = true,
			travel = { 0, 0, 3 },
			blend_out = 0.1,
		},
	})
end

-- Both legs' keys, by joint, channel and time.
local function bothLegs(clip: any): { [string]: number }
	local found = {}
	for _, joint in { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot" } do
		for _, channel in { "rotation.x", "rotation.y", "rotation.z" } do
			for _, key in keysOf(clip, joint, channel) do
				found[string.format("%s %s %.4f", joint, channel, key.time)] = key.value
			end
		end
	end
	return found
end

-- Whether two such sets of keys are the same keys, values within a millionth of a radian.
local function sameKeys(a: { [string]: number }, b: { [string]: number }): boolean
	for name, value in a do
		if b[name] == nil or math.abs(b[name] - value) > 1e-6 then
			return false
		end
	end
	for name in b do
		if a[name] == nil then
			return false
		end
	end
	return true
end

case("a mirror with an offset carries one leg's contacts to the other, exactly", function()
	local clip = squat(0)
	leftStep(clip)
	local changed = realRun(clip, { { type = "mirror", mode = "left_to_right", offset = 0.5 } }) :: any
	check("three contacts carried", changed.contacts_mirrored == 3, changed.contacts_mirrored)
	local right = {}
	for _, contact in contacts(clip) do
		if contact.part == "RightFoot" then
			table.insert(right, contact)
		end
	end
	check("on the right foot, half a cycle later", #right == 3 and math.abs(right[1].args.time_from - 0.5) < 1e-6)
	check("the toe roll runs across the loop's end", right[3] and right[3].args.time_from > right[3].args.time_to)
	local listed = (Curves.read(clip, {}) :: any).contacts
	local tidy = true
	for _, entry in listed do
		for _, time in { entry.time_from, entry.time_to } do
			if math.abs(time * 1e6 - math.round(time * 1e6)) > 1e-9 then
				tidy = false
			end
		end
	end
	check("read lists their times rounded", tidy)
	check("as a chain", right[2] and right[2].follows == right[1].id and right[3].follows == right[2].id)
	local once = bothLegs(clip)
	local problem = refusal(clip, { { type = "repin" } })
	check("repin runs", problem == nil, problem and problem.message)
	check("and changes nothing on either leg", sameKeys(bothLegs(clip), once))
	-- The right foot steps as the left one does, half a cycle later and mirrored.
	local worst = 0
	for frame = 0, 29 do
		local time = frame / 30
		local l = placedAt(clip, time).LeftFoot.Position
		local r = placedAt(clip, (time + 0.5) % 1).RightFoot.Position
		worst = math.max(worst, (r - Kit.roblox.Vector3.new(-l.X, l.Y, l.Z)).Magnitude)
	end
	check("the right foot mirrors the left", worst < 0.002, worst)
	-- And after the hips change, a repin holds both feet as before.
	local planted = { placedAt(clip, 0.25).LeftFoot.Position, placedAt(clip, 0.75).RightFoot.Position }
	realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0.25, position = { 0, -0.4, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 0.75, position = { 0, -0.4, 0 } },
		{ type = "auto_tangents", joints = { "LowerTorso" }, time_from = 0, time_to = 1 },
		{ type = "repin" },
	})
	local drift = math.max(
		(placedAt(clip, 0.25).LeftFoot.Position - planted[1]).Magnitude,
		(placedAt(clip, 0.75).RightFoot.Position - planted[2]).Magnitude
	)
	check("both feet stay planted after the hips change", drift < 0.002, drift)
end)

case("a flip swaps the contacts' sides, exactly", function()
	local clip = squat(0)
	leftStep(clip)
	realRun(clip, { { type = "mirror", mode = "flip" } })
	local sides = {}
	for _, contact in contacts(clip) do
		sides[contact.part] = (sides[contact.part] or 0) + 1
	end
	check("all on the right now", sides.RightFoot == 3 and sides.LeftFoot == nil)
	local once = bothLegs(clip)
	check("repin runs", refusal(clip, { { type = "repin" } }) == nil)
	check("and changes nothing", sameKeys(bothLegs(clip), once))
end)

case("a mirror that can't carry contacts exactly forgets them and says why", function()
	local clip = squat(0)
	leftStep(clip)
	local changed = realRun(clip, { { type = "mirror", mode = "left_to_right", offset = 0.51 } }) :: any
	check("none carried", changed.contacts_mirrored == nil, changed.contacts_mirrored)
	check("with the reason", type(changed.contacts_not_mirrored) == "string", changed.contacts_not_mirrored)
	local partial = squat(0)
	leftStep(partial)
	local some = realRun(
		partial,
		{ { type = "mirror", mode = "left_to_right", offset = 0.5, joints = { "LeftUpperLeg" } } }
	) :: any
	check("a mirror of part of the leg carries nothing", some.contacts_mirrored == nil, some.contacts_mirrored)
end)

-- reduce_keys and remembered contacts.

-- An idle-like stance: both feet planted for 3 seconds under swaying hips, the left thigh
-- keyed at its ends and once in the middle (1.5 s), under the pin.
local function stance(): any
	local clip = blank()
	realRun(clip, {
		{ type = "set_key", joint = "LowerTorso", time = 0, position = { 0.1, -0.05, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 1.2, position = { -0.1, -0.08, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 2.1, position = { -0.06, -0.05, 0.02 } },
		{ type = "set_key", joint = "LowerTorso", time = 3, position = { 0.1, -0.05, 0 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 0, rotation = { 3, 0, -4 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 1.5, rotation = { 6, 0, -4 } },
		{ type = "set_key", joint = "LeftUpperLeg", time = 3, rotation = { 3, 0, -4 } },
		{ type = "auto_tangents", time_from = 0, time_to = 3 },
		{
			type = "add_noise",
			joints = { "LowerTorso" },
			time_from = 0,
			time_to = 3,
			rotation_degrees = 0.6,
			position_studs = 0.01,
		},
		{ type = "pin", part = "LeftFoot", time_from = 0, time_to = 3, at = 1.2, on_floor = true },
		{ type = "pin", part = "RightFoot", time_from = 0, time_to = 3, at = 1.2, on_floor = true },
	})
	return clip
end

local function creepAfter(reduce: { [string]: any }): number
	local clip = stance()
	local held = {}
	for frame = 0, 90 do
		held[frame] = footAt(clip, frame / 30)
	end
	realRun(clip, { reduce })
	local worst = 0
	for frame = 0, 90 do
		worst = math.max(worst, (footAt(clip, frame / 30) - held[frame]).Magnitude)
	end
	return worst
end

case("reduce_keys keeps a pinned limb closer than its default elsewhere", function()
	local loose = creepAfter({ type = "reduce_keys", time_from = 0, time_to = 3, rotation_degrees = 0.1 })
	local default = creepAfter({ type = "reduce_keys", time_from = 0, time_to = 3 })
	check(
		"the planted foot creeps less by default than at 0.1 degrees",
		default < loose * 0.5,
		`{default} against {loose}`
	)
	check("under 3 thousandths of a stud", default < 0.003, default)
end)

case("keys reduced away under a pin aren't taken for deleted ones", function()
	local clip = stance()
	realRun(clip, { { type = "reduce_keys", time_from = 0, time_to = 3 } })
	-- The next comparison of the limb's keys, as any pin or repin makes.
	realRun(clip, { { type = "repin", parts = { "LeftFoot" } } })
	local own = ContactPlan.load(clip).limbs.LeftFoot.own["LeftUpperLeg rotation.x"]
	local kept = false
	for _, packed in own do
		if math.abs(packed.t - 1.5) < 1e-6 and math.abs(packed.v - math.rad(6)) < 1e-4 then
			kept = true
		end
	end
	check("the thigh's own key under the pin is still its own", kept)
end)

case("a toe roll carries on from a stance pinned again somewhere else", function()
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
	-- The stance moved 0.1 studs to the side, pinned again over the same range.
	local stanceAt = footAt(clip, 0.2)
	local changed = realRun(clip, {
		{
			type = "pin",
			part = "LeftFoot",
			time_from = 0,
			time_to = 0.4,
			position = { stanceAt.X - 0.1, stanceAt.Y, stanceAt.Z },
			on_floor = true,
		},
	}) :: any
	check("the old stance is replaced", changed.contacts_replaced == 1, changed.contacts_replaced)
	local list = contacts(clip)
	local stance, roll
	for _, contact in list do
		if contact.args.pivot == "toe" then
			roll = contact
		else
			stance = contact
		end
	end
	check(
		"the toe roll now carries on from the new stance",
		roll and stance and roll.follows == stance.id,
		roll and roll.follows
	)
	-- The roll starts where the stance ends: no sideways jump between 0.4 and the next frame.
	local a, b = footAt(clip, 0.4), footAt(clip, 13 / 30)
	check("the foot doesn't jump sideways where the roll begins", math.abs(b.X - a.X) < 0.01, math.abs(b.X - a.X))
	local ids = {}
	for _, entry in changed.contacts or {} do
		check(`contact {entry.id} listed once`, not ids[entry.id])
		ids[entry.id] = true
	end
end)

finish()
