--!strict
-- restore_revision: an earlier revision of the working copy brought back whole, contacts
-- and settings included, or only some joints' keys over a range.
-- Run with: lune run plugin/test/editing/curves/restore.test.luau

local Kit = require("./kit")

local Curves = Kit.Curves
local Digest = Kit.Digest
local keysOf = Kit.keysOf
local placedAt = Kit.placedAt
local squat = Kit.squat

local ContactPlan = require("../../../src/Editing/CurveEdit/ContactPlan")

local check, case, finish = Kit.suite("restore")

-- An edit, after which the clip as it was before it is kept as "previous", as the plugin
-- keeps it.
local function edit(clip: any, kept: { [string]: any }, operations: { any }): { [string]: any }
	local before = clip:Clone()
	Curves.check(operations, Kit.REAL)
	local changed = Curves.run(clip, operations, { joints = Kit.REAL, clips = kept }) :: any
	kept.previous = before
	return changed
end

local function value(clip: any, joint: string, channel: string, time: number): number
	return Curves.evaluate(keysOf(clip, joint, channel), time)
end

case("on its own, the whole clip comes back: keys, settings and contacts", function()
	local clip = squat(0.5)
	local kept: { [string]: any } = {}
	edit(clip, kept, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 1 } })
	local before = Digest.of(clip)
	local contacts = clip:GetAttribute(ContactPlan.ATTRIBUTE)
	local r2 = clip:Clone()
	edit(clip, kept, {
		{ type = "set_key", joint = "LowerTorso", time = 0.5, position = { 0, -0.8, 0 } },
		{ type = "set_key", joint = "RightUpperArm", time = 0.5, rotation = { 40, 0, 0 } },
		{ type = "forget_contacts" },
		{ type = "set_properties", loop = true, priority = "Action", name = "Renamed" },
	})
	check("the edit changed the clip", Digest.of(clip) ~= before)
	kept.r2 = r2
	local changed = edit(clip, kept, { { type = "restore_revision", revision = "r2" } })
	check("it says so", changed.restored == 1, changed.restored)
	check("the keys are as they were", Digest.of(clip) == before)
	check(
		"so are the settings and the name",
		(clip :: any).Loop == false and (clip :: any).Priority ~= "Action" and clip.Name ~= "Renamed"
	)
	check("and the contacts", clip:GetAttribute(ContactPlan.ATTRIBUTE) == contacts and changed.contacts_remembered == 1)
	-- The contact brought back is pinned again by repin, from where the hips now are.
	local held = placedAt(clip, 0.5).LeftFoot.Position
	edit(clip, kept, {
		{ type = "set_key", joint = "LowerTorso", time = 0.5, position = { 0, -0.7, 0 } },
		{ type = "repin" },
	})
	local drift = (placedAt(clip, 0.5).LeftFoot.Position - held).Magnitude
	check("and repin holds the foot where it was", drift < 0.002, drift)
end)

case("previous undoes the last edit, a forget among it", function()
	local clip = squat(0.5)
	local kept: { [string]: any } = {}
	edit(clip, kept, { { type = "pin", part = "LeftFoot", time_from = 0, time_to = 1 } })
	edit(clip, kept, { { type = "forget_contacts" } })
	check("forgotten", clip:GetAttribute(ContactPlan.ATTRIBUTE) == nil)
	local changed = edit(clip, kept, { { type = "restore_revision", revision = "previous" } })
	check("remembered again", #ContactPlan.load(clip).contacts == 1, changed.contacts_remembered)
end)

case("a restore after other edits in one batch undoes them too", function()
	local clip = squat(0.5)
	local kept: { [string]: any } = { previous = squat(0.5) }
	local before = Digest.of(clip)
	edit(clip, kept, {
		{ type = "pin", part = "LeftFoot", time_from = 0, time_to = 1 },
		{ type = "restore_revision", revision = "previous" },
	})
	check("the keys are as they were", Digest.of(clip) == before)
	check("and the pin's contact isn't kept", clip:GetAttribute(ContactPlan.ATTRIBUTE) == nil)
end)

case("contacts a batch made before a whole restore aren't listed, since their ids are used again", function()
	local clip = squat(0.5)
	local kept: { [string]: any } = { previous = squat(0.5) }
	local changed = edit(clip, kept, {
		{ type = "pin", part = "LeftFoot", time_from = 0, time_to = 1 },
		{ type = "restore_revision", revision = "previous" },
		{ type = "pin", part = "RightFoot", time_from = 0, time_to = 1 },
	})
	local listed = changed.new_contacts or {}
	check("only the one made after", #listed == 1 and listed[1].part == "RightFoot", #listed)
	check("by the id it has", listed[1] and listed[1].id == ContactPlan.load(clip).contacts[1].id)
end)

case("a rotation brought back where the clip had none turns in the revision's order", function()
	local clip = squat(0.5)
	local kept: { [string]: any } = {}
	local earlier = squat(0.5)
	Curves.run(
		earlier,
		{ { type = "set_key", joint = "Head", time = 0.5, rotation = { 20, 30, 0 } } },
		{ joints = Kit.REAL }
	)
	local group = (Curves.channel(earlier, "Head", "rotation.x", false) :: any).Parent
	group.RotationOrder = Kit.Roblox.Enum.RotationOrder.ZYX
	kept.r1 = earlier
	edit(clip, kept, { { type = "restore_revision", revision = "r1", joints = { "Head" } } })
	local restored = (Curves.channel(clip, "Head", "rotation.x", false) :: any).Parent
	check("in the same order", restored.RotationOrder == Kit.Roblox.Enum.RotationOrder.ZYX, restored.RotationOrder)
end)

case("with joints, channels and a range, only those keys come back", function()
	local clip = squat(0.5)
	local kept: { [string]: any } = {}
	edit(clip, kept, {
		{ type = "set_key", joint = "LowerTorso", time = 0.3, position = { 0, -0.2, 0 }, rotation = { -10, 0, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 0.8, position = { 0, -0.3, 0 } },
		{ type = "set_key", joint = "Head", time = 0.5, rotation = { 20, 0, 0 } },
	})
	local r2 = clip:Clone()
	local ownKeys = #keysOf(clip, "LowerTorso", "position.y")
	-- place_on_floor writes over the hips' keys with one a frame.
	edit(clip, kept, {
		{ type = "place_on_floor", time_from = 0.2, time_to = 0.6, mode = "touch" },
		{ type = "set_key", joint = "LowerTorso", time = 0.8, position = { 0, -0.1, 0 } },
		{ type = "set_key", joint = "Head", time = 0.5, rotation = { 30, 0, 0 } },
		{ type = "set_key", joint = "LowerTorso", time = 0.4, rotation = { -20, 0, 0 } },
	})
	check("the hips' keys were written over", #keysOf(clip, "LowerTorso", "position.y") > ownKeys + 5)
	kept.r2 = r2
	local changed = edit(clip, kept, {
		{
			type = "restore_revision",
			revision = "r2",
			joints = { "LowerTorso" },
			channels = { "position" },
			time_from = 0.2,
			time_to = 0.6,
		},
	})
	check("keys are counted", (changed.keys_restored or 0) > 0, changed.keys_restored)
	local sameInside = true
	for frame = 6, 18 do
		local time = frame / 30
		if
			math.abs(value(clip, "LowerTorso", "position.y", time) - value(r2, "LowerTorso", "position.y", time)) > 1e-6
		then
			sameInside = false
		end
	end
	check("the hips' height is back over the range", sameInside)
	check(
		"the key after the range stays as edited",
		math.abs(value(clip, "LowerTorso", "position.y", 0.8) + 0.1) < 1e-6
	)
	check("the hips' turn isn't restored", math.abs(math.deg(value(clip, "LowerTorso", "rotation.x", 0.4)) + 20) < 1e-4)
	check("nor the head", math.abs(math.deg(value(clip, "Head", "rotation.x", 0.5)) - 30) < 1e-4)
	check("nothing is said to be restored whole", changed.restored == nil)
end)

case("a channel the revision didn't animate is cleared over the range", function()
	local clip = squat(0.5)
	local kept: { [string]: any } = {}
	local r1 = clip:Clone()
	edit(clip, kept, { { type = "set_key", joint = "Head", time = 0.5, rotation = { 20, 0, 0 } } })
	kept.r1 = r1
	edit(clip, kept, { { type = "restore_revision", revision = "r1", joints = { "Head" } } })
	check("the head is still", #keysOf(clip, "Head", "rotation.x") == 0)
	check("the hips keep theirs", #keysOf(clip, "LowerTorso", "position.y") == 3)
end)

case("refusals", function()
	local function refused(operation: any, kept: { [string]: any }?): boolean
		local clip = squat(0.5)
		return not pcall(function()
			Curves.check({ operation }, Kit.REAL)
			Curves.run(clip, { operation }, { joints = Kit.REAL, clips = kept or {} })
		end)
	end
	check("no revision", refused({ type = "restore_revision" }))
	check("a name that isn't a revision", refused({ type = "restore_revision", revision = "source" }))
	check("one not kept", refused({ type = "restore_revision", revision = "r3" }))
	check(
		"a range with one end",
		refused({ type = "restore_revision", revision = "previous", time_from = 0.2 }, { previous = squat(0.4) })
	)
	check(
		"an unknown joint",
		refused({ type = "restore_revision", revision = "previous", joints = { "Tail" } }, { previous = squat(0.4) })
	)
end)

finish()
