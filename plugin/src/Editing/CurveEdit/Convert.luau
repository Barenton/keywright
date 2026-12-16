--!strict
-- A keyframe clip as a curve clip: keys through every pose, with smooth tangents.

local Errors = require("../../Core/Errors")
local Rig = require("../../Rigs/Rig")
local Roblox = require("../../Core/Roblox")
local Sequence = require("../KeyframeEdit/Sequence")
local Store = require("./Store")
local Write = require("./Write")

local currentBackend = Store.currentBackend
local markerCurve = Store.markerCurve
local nearestAngles = Write.nearestAngles
local smoothChannel = Write.smoothChannel

type Key = Store.Key
type Marker = Store.Marker

local Convert = {}

-- A curve clip that passes through every pose of a keyframe clip, with smooth tangents.
-- Between keys the motion follows the curves, not Roblox's per-stretch easing, so it can
-- differ there; at the keys it is the same.
function Convert.fromKeyframes(
	sequence: Instance,
	keyframes: { Keyframe },
	findPose: (Keyframe, string) -> Pose?,
	joints: { [string]: any }?
): Instance
	local clip = Roblox.Instance.new("CurveAnimation")
	clip.Name = sequence.Name;
	(clip :: any).Loop = (sequence :: any).Loop;
	(clip :: any).Priority = (sequence :: any).Priority
	local order: { string } = if joints then Rig.order(joints) else Rig.R15_ORDER
	for _, joint in order do
		local samples: { { time: number, values: { number } } } = {}
		for _, keyframe in keyframes do
			local pose = findPose(keyframe, joint)
			if pose and pose.Weight > 0 then
				local position = pose.CFrame.Position
				local x, y, z = pose.CFrame:ToEulerAnglesXYZ()
				local values = { position.X, position.Y, position.Z, x, y, z }
				local before = samples[#samples]
				if before then
					-- The angles nearest the key before, so the curve takes the short way.
					local chosen = nearestAngles(x, y, z, { before.values[4], before.values[5], before.values[6] })
					values[4], values[5], values[6] = chosen[1], chosen[2], chosen[3]
				end
				table.insert(samples, { time = keyframe.Time, values = values })
			end
		end
		if #samples == 0 then
			continue
		end
		for index, channel in { "position.x", "position.y", "position.z", "rotation.x", "rotation.y", "rotation.z" } do
			local moves = false
			for _, sample in samples do
				moves = moves or math.abs(sample.values[index]) > 1e-6
			end
			if moves then
				local keys: { Key } = {}
				for _, sample in samples do
					table.insert(keys, {
						time = sample.time,
						value = sample.values[index],
						interpolation = "Cubic",
						left = 0,
						right = 0,
					})
				end
				local curve = Store.channel(clip, joint, channel, true, joints) :: Instance
				Store.setKeys(curve, keys)
				smoothChannel(curve, 0, math.huge, {}, (sequence :: any).Loop == true)
				-- Studio holds a joint at rest until its first weighted pose.
				-- A curve alone extends its first value back to the start.
				if samples[1].time > Store.TIME_TOLERANCE and math.abs(samples[1].values[index]) > 1e-6 then
					local held = Store.keys(curve)
					table.insert(held, 1, { time = 0, value = 0, interpolation = "Constant" })
					Store.setKeys(curve, held)
				end
			end
		end
	end
	for _, child in sequence:GetChildren() do
		if Sequence.isRigData(sequence, child) and child.Archivable then
			child:Clone().Parent = clip
		end
	end
	local markers: { [string]: { Marker } } = {}
	for _, keyframe in keyframes do
		for _, child: any in keyframe:GetChildren() do
			if child:IsA("KeyframeMarker") then
				if #child.Value > Store.MAX_MARKER_VALUE then
					Errors.throw(
						"INVALID_ARGUMENT",
						`The marker "{child.Name}" at {keyframe.Time} seconds has a value of {#child.Value} bytes, and a curve clip's marker can hold at most {Store.MAX_MARKER_VALUE} (a letter of plain text is one byte).`,
						"Open the clip as keyframes, or shorten the marker's value in Studio first."
					)
				end
				markers[child.Name] = markers[child.Name] or {}
				table.insert(markers[child.Name], { time = keyframe.Time, value = child.Value })
			end
		end
	end
	for name, list in markers do
		currentBackend().setMarkers(markerCurve(clip, name, true) :: Instance, list)
	end
	return clip
end

-- ---------------------------------------------------------------------------------------
-- Reading

return Convert
