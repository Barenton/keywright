--!strict
-- Working copies: opening, reading, editing, checking and discarding them.

local Selection = game:GetService("Selection")
local ServerStorage = game:GetService("ServerStorage")

local Clips = require("../Storage/Clips")
local Continuity = require("../Inspection/Continuity")
local Curves = require("../Editing/Curves")
local Digest = require("../Inspection/Digest")
local Edit = require("../Editing/Edit")
local Errors = require("../Core/Errors")
local Preview = require("../Preview/Preview")
local Proposals = require("../Storage/Proposals")
local Reading = require("../Inspection/Reading")
local Recording = require("../Editing/Recording")
local Rig = require("../Rigs/Rig")
local Saves = require("../Storage/Saves")
local Shared = require("./Shared")
local Validate = require("../Inspection/Validate")

local EDIT_FINDINGS = Shared.EDIT_FINDINGS
local requireEdit = Shared.requireEdit
local requireString = Shared.requireString

local ClipMethods = {}

function ClipMethods.install(methods: { [string]: (params: any) -> any }, kit: Shared.Kit)
	local registry = kit.registry
	local rigModel = kit.rigModel
	local validationContext = kit.validationContext

	methods.open_animation = function(params: any): any
		requireEdit()
		local model, rigId = rigModel(params)
		Rig.require(model)

		local function clipOrRefuse(found: Instance, what: string): Instance
			if not found:IsA("KeyframeSequence") and not found:IsA("CurveAnimation") then
				Errors.throw("INVALID_ARGUMENT", `{what} is a {found.ClassName}, not an animation clip.`)
			end
			return found
		end
		local format = params.format
		if format ~= nil and format ~= "keyframes" and format ~= "curves" then
			Errors.throw("INVALID_ARGUMENT", 'format must be "keyframes" or "curves".')
		end
		local source: Instance? = nil
		if params.source == "selection" then
			local selected = Selection:Get()[1]
			if not selected then
				Errors.throw("NOT_FOUND", "Nothing is selected in the Explorer.")
			end
			source = clipOrRefuse(selected, "The selection")
			-- A clip of another rig would be compared, copied from and replaced as this
			-- rig's source.
			local other = Saves.otherRig(source :: Instance, model)
			if other then
				Errors.throw(
					"INVALID_ARGUMENT",
					`The selected clip belongs to the rig "{other.Name}", not to this one.`,
					"Open it for that rig, or select a clip of this rig."
				)
			end
		elseif type(params.source) == "string" and string.sub(params.source, 1, 6) == "saved:" then
			-- One of the rig's saved clips, as the Animation Editor lists them.
			local wanted = string.sub(params.source, 7)
			local container = Saves.container(model, ServerStorage)
			local found = container and container:FindFirstChild(wanted)
			if not found then
				Errors.throw(
					"NOT_FOUND",
					`This rig has no saved clip named "{wanted}".`,
					"Call get_workspace to list each rig's saved clips."
				)
			end
			source = clipOrRefuse(found :: Instance, `"{wanted}"`)
		elseif params.source ~= nil then
			Errors.throw(
				"INVALID_ARGUMENT",
				'source must be omitted, "selection", or "saved:" followed by a clip name.'
			)
		end

		local name = if type(params.name) == "string" and params.name ~= ""
			then string.sub(params.name, 1, 100)
			elseif source then source.Name
			else "Untitled"

		local recording = Recording.begin("KeywrightOpen", "Keywright open animation")
		local ok, result = pcall(Clips.open, rigId, name, source, model, format)
		Recording.finish(recording, ok)
		if not ok then
			error(result, 0)
		end
		local opened = Clips.read(result :: Clips.Working)
		opened.rig_type = (model:FindFirstChildOfClass("Humanoid") :: Humanoid).RigType.Name
		return opened
	end

	methods.read_animation = function(params: any): any
		local working = Clips.get(requireString(params, "clip_id"))
		local joints = params.joints
		if joints ~= nil then
			if type(joints) ~= "table" or #joints > Reading.MAX_JOINTS then
				Errors.throw("LIMIT_EXCEEDED", `At most {Reading.MAX_JOINTS} joints can be read at once.`)
			end
			for _, name in joints do
				if type(name) ~= "string" then
					Errors.throw("INVALID_ARGUMENT", "joints must be a list of joint names.")
				end
			end
		end
		local function optionalNumber(value: any, field: string): number?
			if value ~= nil and (type(value) ~= "number" or value ~= value or value < 0) then
				Errors.throw("INVALID_ARGUMENT", `{field} must be a number that is not negative.`)
			end
			return value
		end
		local result = Clips.read(working, {
			joints = joints,
			timeFrom = optionalNumber(params.time_from, "time_from"),
			timeTo = optionalNumber(params.time_to, "time_to"),
			offset = optionalNumber(params.offset, "offset"),
			limit = optionalNumber(params.limit, "limit"),
			quaternion = params.rotation_format == "quaternion",
			posesOnly = params.poses_only == true,
		})
		if params.hash == true then
			-- Worked out only on request: it reads the whole clip.
			result.content_hash = Digest.of(working.instance)
		end
		return result
	end

	methods.edit_animation = function(params: any): any
		local working = Clips.get(requireString(params, "clip_id"))
		local model = registry.models[working.rigId]
		if not model or model.Parent == nil then
			Errors.throw("NOT_FOUND", "The rig this clip was opened for no longer exists.")
		end
		local scan = Rig.require(model)
		-- A keyframe that holds the current pose needs the engine to say what that pose is.
		local function sample(sequence: Instance, time: number, joints: { string }): { [string]: CFrame }
			if #joints == 0 then
				return {}
			end
			return Preview.run({ model = model, sequence = sequence, time = time, joints = joints, parent = workspace }).transforms
		end
		-- Resolve other clips of the same rig before the trial edit. A pin needs
		-- the played pose, while copy_pose needs the individual curve channels.
		local made: { Instance } = {}
		local function sources(): Edit.References
			local clips: { [string]: Instance } = {}
			local pinPoses: Curves.PinPoses = {}
			local names: { string } = {}
			for name in scan.joints do
				table.insert(names, name)
			end
			-- Each keyframe clip named, and the times read from it with where each goes.
			local sampled: { [string]: { source: Instance, times: { { from: number, to: number } } } } = {}
			for index, operation in params.operations do
				-- An earlier revision to bring back, by the name restore_revision gives it.
				local revision = operation.type == "restore_revision" and operation.revision
				if
					type(revision) == "string"
					and not clips[revision]
					and (revision == "previous" or string.match(revision, "^r%d+$"))
				then
					clips[revision] = Clips.earlierRevision(working, revision, `operations[{index - 1}].revision`)
				end
				if operation.type ~= "copy_pose" and operation.type ~= "pin" then
					continue
				end
				local name = operation.from_clip
				if type(name) ~= "string" then
					continue
				end
				local found = clips[name] or (sampled[name] and sampled[name].source)
				if not found then
					found = Shared.otherClip(working, name, model, `operations[{index - 1}].from_clip`)
					if found == working.instance then
						Errors.throw(
							"INVALID_ARGUMENT",
							`operations[{index - 1}].from_clip names this working copy itself.`,
							"Leave from_clip out to use a pose in this clip."
						)
					end
				end
				if operation.type == "pin" then
					local at = if operation.at == nil then 0 else operation.at
					local length = Clips.duration(found)
					if at > length + Clips.TIME_TOLERANCE then
						local last = math.round(length * 1000) / 1000
						Errors.throw(
							"INVALID_ARGUMENT",
							`operations[{index - 1}].at is past the end of the other clip at {last} seconds.`
						)
					end
					-- Several limbs can share one pose. Both passes of the edit must
					-- use that same pose, including when the source is a keyframe clip.
					local poses = pinPoses[name] or {}
					if not poses[at] then
						poses[at] = sample(found, at, names)
					end
					pinPoses[name] = poses
					continue
				end
				if found:IsA("KeyframeSequence") then
					local length = Clips.duration(found)
					if operation.from > length + Clips.TIME_TOLERANCE then
						Errors.throw(
							"INVALID_ARGUMENT",
							`operations[{index - 1}]: the clip to copy from ends at {math.round(length * 1000) / 1000} seconds, before from.`
						)
					end
					sampled[name] = sampled[name] or { source = found, times = {} }
					table.insert(sampled[name].times, { from = operation.from, to = operation.to })
				else
					clips[name] = found
				end
			end
			-- A keyframe clip is read as the engine plays it, at each time asked for, into a
			-- curve clip made for the purpose and thrown away after: the clip itself is never
			-- touched, and the pose is exactly the one it plays, between keys too.
			for name, entry in sampled do
				local holder = Instance.new("CurveAnimation")
				holder:SetAttribute(Curves.SAMPLED, true)
				table.insert(made, holder)
				local keys: { [string]: { [string]: { any } } } = {}
				for _, moment in entry.times do
					for joint, transform in sample(entry.source, moment.from, names) do
						local position = transform.Position
						local x, y, z = transform:ToEulerAnglesXYZ()
						local values: { [string]: number } = {
							["position.x"] = position.X,
							["position.y"] = position.Y,
							["position.z"] = position.Z,
							["rotation.x"] = x,
							["rotation.y"] = y,
							["rotation.z"] = z,
						}
						for channel, value in values do
							if string.sub(channel, 1, 8) == "rotation" then
								-- The same turn, taken nearest where this clip is at `to`, so
								-- its curve does not spin the long way round to reach it.
								local curve = Curves.channel(working.instance, joint, channel, false)
								local here = if curve then Curves.evaluate(Curves.keys(curve), moment.to) else 0
								value += 2 * math.pi * math.round((here - value) / (2 * math.pi))
							end
							if math.abs(value) > 1e-9 then
								keys[joint] = keys[joint] or {}
								keys[joint][channel] = keys[joint][channel] or {}
								table.insert(
									keys[joint][channel],
									{ time = moment.from, value = value, interpolation = "Linear" }
								)
							end
						end
					end
				end
				for joint, channels in keys do
					for channel, list in channels do
						table.sort(list, function(a, b)
							return a.time < b.time
						end)
						Curves.setKeys(Curves.channel(holder, joint, channel, true, scan.joints) :: Instance, list)
					end
				end
				clips[name] = holder
			end
			return { clips = clips, pinPoses = pinPoses }
		end
		local applied, result =
			pcall(Edit.apply, working, scan.joints, params.expected_revision, params.operations, sample, sources)
		for _, copy in made do
			copy:Destroy()
		end
		if not applied then
			error(result, 0)
		end
		result.clip_id = working.id
		if params.validate == true then
			-- The checks on the clip as the edit leaves it, cut short: the full list is
			-- validate_animation's.
			local checked = Validate.run(working.instance, validationContext(model), table.clone(Validate.DEFAULTS))
			local issues = {}
			for index = 1, math.min(#checked.issues, EDIT_FINDINGS) do
				issues[index] = checked.issues[index]
			end
			result.validation = {
				valid = checked.valid,
				errors = checked.errors,
				warnings = checked.warnings,
				counts = checked.counts,
				issues = issues,
			}
		end
		return result
	end

	-- Runs the checks on a working copy. Changes nothing.
	methods.validate_animation = function(params: any): any
		if params.continuity ~= nil and type(params.continuity) ~= "boolean" then
			Errors.throw("INVALID_ARGUMENT", "continuity must be true or false.")
		end
		local working = Clips.get(requireString(params, "clip_id"))
		local model = registry.models[working.rigId]
		if not model or model.Parent == nil then
			Errors.throw("NOT_FOUND", "The rig this clip was opened for no longer exists.")
		end
		local thresholds, problem = Validate.thresholds(params.thresholds)
		if not thresholds then
			Errors.throw("INVALID_ARGUMENT", problem :: string)
		end
		local result = Validate.run(working.instance, validationContext(model), thresholds :: { [string]: number })
		result.clip_id = working.id
		result.revision = Clips.revisionOf(working)
		if params.continuity then
			if not result.valid then
				result.continuity = { status = "skipped", reason = "Fix structural errors before sampling." }
				return result
			end
			requireEdit()
			local scan = Rig.require(model)
			local order = Rig.order(scan.joints)
			local checkpoint = Preview.scanCheckpoint("continuity")
			local function sample(times: { number })
				checkpoint()
				return Preview.run({
					model = model,
					sequence = working.instance,
					parent = workspace,
					time = times[1],
					frameTimes = times,
					joints = order,
				}).frames :: { { [string]: CFrame } }
			end
			result.continuity =
				Continuity.run(scan, Clips.duration(working.instance), (working.instance :: any).Loop == true, sample)
			checkpoint()
			if Clips.get(working.id) ~= working or Clips.revisionOf(working) ~= result.revision then
				Errors.throw("PREVIEW_UNAVAILABLE", "The clip changed during the continuity scan. Run the scan again.")
			end
		end
		return result
	end

	-- Removes a working copy. Saved clips are not touched. One undo brings it back, and
	-- it is then picked up again as a working copy of its rig.
	methods.discard_animation = function(params: any): any
		requireEdit()
		local working = Clips.get(requireString(params, "clip_id"))
		local current = Clips.revisionOf(working)
		if params.expected_revision ~= current then
			Errors.throw(
				"REVISION_CONFLICT",
				`Expected revision {tostring(params.expected_revision)}, but the clip is at {current}.`,
				"Read the clip again, then discard the revision you have seen."
			)
		end
		local recording = Recording.begin("KeywrightDiscard", "Keywright discard animation")
		local name = working.instance.Name
		local ok, problem = pcall(function()
			-- Taken out of the place, not destroyed, so that undo can put it back.
			working.instance.Parent = nil
			Clips.unlink(working)
		end)
		Recording.finish(recording, ok)
		if not ok then
			error(problem, 0)
		end
		Clips.close(working)
		Proposals.forget(working.id)
		return { discarded = { clip_id = working.id, name = name } }
	end
end

return ClipMethods
