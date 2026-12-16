--!strict
-- The clip's own settings, its markers, and going back to the clip it was opened from.

local Frames = require("./Frames")
local ContactPlan = require("./ContactPlan")
local Convert = require("./Convert")
local Need = require("./Need")
local Operations = require("../Operations")
local Roblox = require("../../Core/Roblox")
local Store = require("./Store")

local count = Frames.count
local currentBackend = Store.currentBackend
local markerCurve = Store.markerCurve
local near = Frames.near
local needOneOf = Need.needOneOf
local needText = Need.needText
local needTime = Need.needTime
local refuse = Need.refuse

type Changed = Frames.Changed
type Context = Frames.Context
type Marker = Store.Marker

local Ops = {}

Ops.set_properties = {
	check = function(where: string, operation: any)
		if operation.name == nil and operation.loop == nil and operation.priority == nil then
			refuse(where, "give name, loop or priority.")
		end
		if operation.name ~= nil then
			needText(where, operation.name, "name", Store.MAX_NAME)
		end
		if operation.loop ~= nil and type(operation.loop) ~= "boolean" then
			refuse(where, "loop must be true or false.")
		end
		if operation.priority ~= nil then
			needOneOf(where, operation.priority, "priority", Store.PRIORITIES)
		end
	end,

	apply = function(_where: string, clip: Instance, operation: any, _context: Context, changed: Changed)
		local target = clip :: any
		if operation.name ~= nil then
			target.Name = operation.name
		end
		if operation.loop ~= nil then
			target.Loop = operation.loop
		end
		if operation.priority ~= nil then
			target.Priority = (Roblox.Enum.AnimationPriority :: any)[operation.priority]
		end
		count(changed, "properties_changed")
	end,
}

Ops.set_marker = {
	check = function(where: string, operation: any)
		needTime(where, operation.time, "time")
		needText(where, operation.name, "name", Store.MAX_NAME)
		if operation.value ~= nil then
			needText(where, operation.value, "value", Store.MAX_MARKER_VALUE, true)
		end
	end,

	apply = function(_where: string, clip: Instance, operation: any, _context: Context, changed: Changed)
		local curve = markerCurve(clip, operation.name, true) :: Instance
		local markers = currentBackend().markers(curve)
		local found = false
		for _, marker in markers do
			if near(marker.time, operation.time) then
				marker.value = operation.value or ""
				found = true
			end
		end
		if not found then
			table.insert(markers, { time = operation.time, value = operation.value or "" })
		end
		table.sort(markers, function(a, b)
			return a.time < b.time
		end)
		currentBackend().setMarkers(curve, markers)
		count(changed, "markers_set")
	end,
}

Ops.remove_marker = {
	check = function(where: string, operation: any)
		needTime(where, operation.time, "time")
		needText(where, operation.name, "name", Store.MAX_NAME)
	end,

	apply = function(where: string, clip: Instance, operation: any, _context: Context, changed: Changed)
		local curve = markerCurve(clip, operation.name, false)
		local markers: { Marker } = if curve then currentBackend().markers(curve) else {}
		local kept = {}
		for _, marker in markers do
			if not near(marker.time, operation.time) then
				table.insert(kept, marker)
			end
		end
		if #kept == #markers then
			refuse(where, `there is no marker "{operation.name}" at {operation.time} seconds.`)
		end
		if #kept == 0 then
			(curve :: Instance).Parent = nil
		else
			currentBackend().setMarkers(curve :: Instance, kept)
		end
		count(changed, "markers_removed", #markers - #kept)
	end,
}

Ops.restore_source = {
	check = function() end,

	apply = function(_where: string, clip: Instance, _operation: any, context: Context, changed: Changed)
		for _, child in clip:GetChildren() do
			child.Parent = nil
		end
		local source = context.source :: any
		if source then
			-- A working copy converted from a keyframe clip is converted again.
			local from = if source:IsA("KeyframeSequence")
				then Convert.fromKeyframes(source, Operations.keyframes(source), Operations.findPose, context.joints)
				else source
			for _, child in from:GetChildren() do
				child:Clone().Parent = clip
			end
			(clip :: any).Loop = source.Loop;
			(clip :: any).Priority = source.Priority
		end
		count(changed, "restored")
	end,
}

Ops.restore_revision = {
	check = function(where: string, operation: any, joints: { [string]: any })
		local revision = operation.revision
		if type(revision) ~= "string" or not (revision == "previous" or string.match(revision, "^r%d+$")) then
			refuse(where, 'revision must be "previous" or a revision of this working copy such as "r7".')
		end
		Need.needJoints(where, operation.joints, joints)
		if operation.channels ~= nil then
			if type(operation.channels) ~= "table" or #operation.channels == 0 then
				refuse(where, "channels must list at least one of rotation, position.")
			end
			for _, name in operation.channels do
				needOneOf(where, name, "each of channels", { "rotation", "position" })
			end
		end
		if operation.time_from ~= nil or operation.time_to ~= nil then
			Need.needRange(where, operation)
		end
	end,

	apply = function(where: string, clip: Instance, operation: any, context: Context, changed: Changed)
		local found = context.clips and context.clips[operation.revision]
		if not found or not Store.isCurves(found) then
			refuse(where, `revision {operation.revision} of this working copy was not found.`)
		end
		local earlier = found :: Instance
		if Frames.restoresWhole(operation) then
			-- Everything comes back: keys, markers, settings and name, and the contacts it
			-- remembered.
			for _, child in clip:GetChildren() do
				child.Parent = nil
			end
			for _, child in earlier:GetChildren() do
				child:Clone().Parent = clip
			end
			(clip :: any).Loop = (earlier :: any).Loop;
			(clip :: any).Priority = (earlier :: any).Priority
			clip.Name = earlier.Name
			clip:SetAttribute(ContactPlan.ATTRIBUTE, earlier:GetAttribute(ContactPlan.ATTRIBUTE))
			count(changed, "restored")
			return
		end
		-- Only the keys named come back, in the range when one is given; the rest of the clip,
		-- its contacts included, stays as it is.
		local wanted: { [string]: boolean }? = nil
		if operation.joints then
			wanted = {}
			for _, name in operation.joints do
				(wanted :: { [string]: boolean })[name] = true
			end
		end
		local kinds = {}
		for _, kind in operation.channels or { "rotation", "position" } do
			kinds[kind] = true
		end
		local from, to = operation.time_from, operation.time_to
		local function inside(key: Store.Key): boolean
			return from == nil or (key.time >= from - Store.TIME_TOLERANCE and key.time <= to + Store.TIME_TOLERANCE)
		end
		local function chosen(track: Store.Track): boolean
			local kind = string.match(track.channel, "^(%a+)%.") :: string
			return (wanted == nil or wanted[track.joint] == true) and kinds[kind] == true
		end
		-- Every channel either clip has, so one the earlier revision didn't animate is cleared.
		type Pair = { joint: string, channel: string, now: Instance?, before: Instance? }
		local pairs_: { [string]: Pair } = {}
		for _, track in Store.tracks(clip) do
			if chosen(track) then
				pairs_[`{track.joint}/{track.channel}`] =
					{ joint = track.joint, channel = track.channel, now = track.curve }
			end
		end
		for _, track in Store.tracks(earlier) do
			if chosen(track) then
				local name = `{track.joint}/{track.channel}`
				local entry: Pair = pairs_[name] or { joint = track.joint, channel = track.channel }
				entry.before = track.curve
				pairs_[name] = entry
			end
		end
		local restored = 0
		for _, entry in pairs_ do
			local keys: { Store.Key } = {}
			if entry.now then
				for _, key in Store.keys(entry.now :: Instance) do
					if not inside(key) then
						table.insert(keys, key)
					end
				end
			end
			if entry.before then
				for _, key in Store.keys(entry.before :: Instance) do
					if inside(key) then
						table.insert(keys, key)
						restored += 1
					end
				end
			end
			table.sort(keys, function(a, b)
				return a.time < b.time
			end)
			local curve: Instance? = entry.now
			if entry.now == nil then
				-- A rotation the clip didn't animate turns in the order the revision's did:
				-- the same keys in another order are another pose.
				local newGroup = string.sub(entry.channel, 1, 8) == "rotation"
					and Store.channel(clip, entry.joint, "rotation.x", false) == nil
					and Store.channel(clip, entry.joint, "rotation.y", false) == nil
					and Store.channel(clip, entry.joint, "rotation.z", false) == nil
				curve = Store.channel(clip, entry.joint, entry.channel, true, context.joints)
				local theirs = entry.before and (entry.before :: Instance).Parent
				local ours = (curve :: Instance).Parent
				if
					newGroup
					and theirs
					and ours
					and theirs:IsA("EulerRotationCurve")
					and ours:IsA("EulerRotationCurve")
				then
					(ours :: any).RotationOrder = (theirs :: any).RotationOrder
				end
			end
			Store.setKeys(curve :: Instance, keys)
		end
		count(changed, "keys_restored", restored)
	end,
}

return Ops
