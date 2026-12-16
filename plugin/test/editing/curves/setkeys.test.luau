--!strict
local Kit = require("./kit")
local check, case, finish = Kit.suite("set_keys")

local function series(keys: { any })
	return { type = "set_keys", joint = "Head", keys = keys }
end

case("interleaved rotation and position keys match individual edits", function()
	local clip = Kit.blank()
	Kit.run(clip, {
		{ type = "set_key", joint = "Head", time = 0, rotation = { 2, 3, 4 } },
		{ type = "set_key", joint = "Head", time = 0.5004, rotation = { 0, 25, 0 } },
		{ type = "set_key", joint = "Head", time = 0.8, rotation = { 0, 40, 0 } },
		{ type = "set_key", joint = "Head", time = 1, rotation = { 0, 50, 0 } },
		{ type = "set_tangent", joint = "Head", time = 0.5004, channel = "rotation.y", ["in"] = 30, out = 60 },
		{ type = "set_tangent", joint = "Head", time = 0.8, channel = "rotation.y", out = 90 },
		{ type = "set_marker", name = "Look", time = 0.5 },
		{ type = "set_key", joint = "RightHand", time = 0.2, rotation = { 0, 0, 10 } },
	})
	local keys = {
		{ frame = 3, position = { 0, 0.1, 0 }, interpolation = "Linear" },
		{ frame = 6, rotation = { 0, 8, 0 } },
		{ frame = 15, rotation = { 0, 32, 0 }, position = { 0, 0, 0 } },
		{ frame = 24, rotation = { 0, 42, 0 }, interpolation = "Constant" },
		{ frame = 31, rotation = { 0, 370, 0 } },
	}
	local single = clip:Clone()
	local operations = {}
	for _, key in keys do
		table.insert(operations, {
			type = "set_key",
			joint = "Head",
			time = key.frame / 30,
			rotation = key.rotation,
			position = key.position,
			interpolation = key.interpolation,
		})
	end
	local expected = Kit.run(single, operations)
	local actual = Kit.run(clip, { series(keys) })
	check("same playback including untouched keys", Kit.Digest.of(single) == Kit.Digest.of(clip))
	check("same additions including rest", actual.keys_created == expected.keys_created and actual.keys_created == 15)
	check("same replacements", actual.keys_changed == expected.keys_changed and actual.keys_changed == 6)
	local y = Kit.keysOf(clip, "Head", "rotation.y")
	check(
		"time and tangents kept",
		y[3].time == 0.5004 and Kit.near(y[3].left, math.rad(30)) and Kit.near(y[3].right, math.rad(60))
	)
	check("outgoing slope cleared", y[4].interpolation == "Constant" and y[4].right == nil)
	check("turns preserved", Kit.near(y[6].value, math.rad(370)))
	local pos = Kit.keysOf(clip, "Head", "position.y")
	check(
		"rest key follows first position mode",
		pos[1].time == 0 and pos[1].value == 0 and pos[1].interpolation == "Linear"
	)
end)

case("a long track is one operation and one write per channel", function()
	local clip = Kit.blank()
	local keys = {}
	for frame = 0, 299 do
		table.insert(keys, { frame = frame, rotation = { 0, frame, 0 } })
	end
	local backend = Kit.CurveStore.currentBackend()
	local setKeys, writes = backend.setKeys, 0
	backend.setKeys = function(curve, values)
		writes += 1
		setKeys(curve, values)
	end
	local ok, changed = pcall(Kit.run, clip, { series(keys) })
	backend.setKeys = setKeys
	check("300 frames on three axes", ok and changed.keys_created == 900 and writes == 3, writes)
	check("no position curve", Kit.Curves.channel(clip, "Head", "position.x", false) == nil)
	local smoothed = Kit.run(clip, {
		series({ { frame = 2, rotation = { 0, 2.5, 0 } } }),
		{ type = "auto_tangents" },
	})
	check("the next operation sees every key", smoothed.keys_changed == 903)
end)

case("a bad frame refuses the entire batch and identifies the entry", function()
	local clip = Kit.blank()
	local original = Kit.Digest.of(clip)
	local first = { frame = 2, rotation = { 0, 10, 0 } }
	for _, bad in
		{
			{ frame = -1, position = { 0, 0, 0 } },
			{ frame = 2.5, rotation = { 0, 0, 0 } },
			{ frame = 9001, rotation = { 0, 0, 0 } },
			{ frame = 3, time = 0, rotation = { 0, 0, 0 } },
			{ frame = 3, interpolation = "Cubic" },
			{ frame = 3, rotation = { 0, 5 } },
			{ frame = 3, position = { 1001, 0, 0 } },
			{ frame = 3, rotation = { 0, math.huge, 0 } },
			{ frame = 3, rotation = { 0, 0, 0 }, interpolation = "Smooth" },
			{ frame = 1, rotation = { 0, 0, 0 } },
			first,
			false,
		}
	do
		local reason = Kit.refusal(clip, { series({ first }), series({ first, bad }) })
		check(
			"bad entry named",
			reason and string.find(reason.message, "operations[1].keys[1]", 1, true),
			reason and reason.message
		)
	end
	check("empty list refused", Kit.refusal(clip, { series({}) }))
	check("no partial edits", Kit.Digest.of(clip) == original)
end)

case("batch and curve limits both apply", function()
	local clip = Kit.blank()
	local keys = {}
	for frame = 1, Kit.Curves.MAX_KEYS do
		table.insert(keys, { frame = frame, rotation = { frame, 0, 0 } })
	end
	local start = { type = "set_key", joint = "Head", time = 0, position = { 0, 0, 0 } }
	local problem = Kit.refusal(clip, { series(keys), start })
	check(
		"limit includes individual keys",
		problem and problem.code == "LIMIT_EXCEEDED" and string.find(problem.message, "batch")
	)
	local rest = Kit.refusal(clip, { series(keys) })
	check(
		"rest key counts toward the curve limit",
		rest and rest.code == "LIMIT_EXCEEDED" and string.find(rest.message, "curve")
	)
	table.remove(keys)
	local changed = Kit.run(Kit.blank(), { series(keys), start })
	check("2,000 entries fit", changed.keys_created == 3 * Kit.Curves.MAX_KEYS + 3)
end)

finish()
