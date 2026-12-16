--!strict
-- Clips made of curves (CurveAnimation): their layout, the edits that can be made to
-- them, and reading, checking and fingerprinting them.
--
-- The layout is the one Roblox's Animation Editor writes, as measured in Studio. The clip
-- holds a Folder for each part of the rig, nested as the parts are, starting from the
-- root part. A joint's Folder holds a Vector3Curve named Position and an
-- EulerRotationCurve named Rotation, and each of those holds three FloatCurves named X,
-- Y and Z. Rotation is in radians, applied in X, Y, Z order. A channel that never moves
-- has no keys. Each marker name is a MarkerCurve at the top of the clip.
--
-- A key has a time, a value and an interpolation: Constant holds its value until the
-- next key, Linear goes straight to it, Cubic follows a curve set by this key's outgoing
-- tangent and the next key's incoming one. Tangents are in value per second; Studio
-- plays a cubic stretch as the standard Hermite curve (measured to 0.08 degrees).
--
-- Studio does not play the curves exactly. It samples them 30 times a second on the
-- clip's own clock (0, 1/30, 2/30 seconds and so on) and goes in straight lines between
-- those samples (measured). A key between two of those frames is never shown exactly,
-- so keys belong on whole frames, and checking a clip says when one is not.
--
-- To the outside, rotations are in degrees and rotation tangents in degrees per second,
-- as everywhere else in Keywright.
--
-- Keys are read and written through `Store.backend` (CurveEdit/Store), which is Studio's own
-- methods in the plugin and a stand-in in the offline tests. The operations themselves are
-- in CurveEdit, a module for each family, each with how it is checked and applied.

local Frames = require("./CurveEdit/Frames")
local ClipOps = require("./CurveEdit/ClipOps")
local ContactPlan = require("./CurveEdit/ContactPlan")
local ContactReplay = require("./CurveEdit/ContactReplay")
local AimOp = require("./CurveEdit/AimOp")
local BeatOp = require("./CurveEdit/BeatOp")
local Body = require("./CurveEdit/Body")
local Contacts = require("./CurveEdit/Contacts")
local Convert = require("./CurveEdit/Convert")
local Errors = require("../Core/Errors")
local FloorOps = require("./CurveEdit/FloorOps")
local KeyOps = require("./CurveEdit/KeyOps")
local LayerOps = require("./CurveEdit/LayerOps")
local MirrorOp = require("./CurveEdit/MirrorOp")
local Need = require("./CurveEdit/Need")
local OverlapOp = require("./CurveEdit/OverlapOp")
local PinOp = require("./CurveEdit/PinOp")
local RepinOp = require("./CurveEdit/RepinOp")
local NudgeOp = require("./CurveEdit/NudgeOp")
local Read = require("./CurveEdit/Read")
local Rig = require("../Rigs/Rig")
local Seam = require("./CurveEdit/Seam")
local Store = require("./CurveEdit/Store")
local TimeOps = require("./CurveEdit/TimeOps")

local count = Frames.count

export type Key = Store.Key
export type Marker = Store.Marker
export type Backend = Store.Backend
export type Track = Store.Track
export type Context = Frames.Context
export type PinPoses = Frames.PinPoses
export type Changed = Frames.Changed
export type ReadOptions = Read.ReadOptions

local Curves = {}

-- The limits and names, and how curves are found, read, written and played.
Curves.TIME_TOLERANCE = Store.TIME_TOLERANCE
Curves.FRAME_RATE = Store.FRAME_RATE
Curves.MAX_TIME = Store.MAX_TIME
Curves.MAX_POSITION = Store.MAX_POSITION
Curves.MAX_KEYS = Store.MAX_KEYS
Curves.MAX_OPERATIONS = Store.MAX_OPERATIONS
Curves.MAX_SNAPS = Store.MAX_SNAPS
Curves.MAX_JOINTS = Store.MAX_JOINTS
Curves.MAX_NAME = Store.MAX_NAME
Curves.MAX_MARKER_VALUE = Store.MAX_MARKER_VALUE
Curves.MAX_BLEND = Store.MAX_BLEND
Curves.HOLDS = Store.HOLDS
Curves.PIVOTS = Store.PIVOTS
Curves.FLOOR_MODES = Store.FLOOR_MODES
Curves.MIRROR_MODES = Store.MIRROR_MODES
Curves.MIN_SCALE = Store.MIN_SCALE
Curves.REDUCE_DEGREES = Store.REDUCE_DEGREES
Curves.REDUCE_STUDS = Store.REDUCE_STUDS
Curves.MAX_REDUCE = Store.MAX_REDUCE
Curves.MIN_FREQUENCY = Store.MIN_FREQUENCY
Curves.MAX_FREQUENCY = Store.MAX_FREQUENCY
Curves.MAX_NOISE_DEGREES = Store.MAX_NOISE_DEGREES
Curves.MAX_NOISE_STUDS = Store.MAX_NOISE_STUDS
Curves.MIN_LAG = Store.MIN_LAG
Curves.MAX_LAG = Store.MAX_LAG
Curves.MAX_BOUNCE = Store.MAX_BOUNCE
Curves.MAX_SCALE = Store.MAX_SCALE
Curves.MAX_LISTED = Store.MAX_LISTED
Curves.DEFAULT_KEYS = Store.DEFAULT_KEYS
Curves.MAX_PAGE = Store.MAX_PAGE
Curves.PRIORITIES = Store.PRIORITIES
Curves.INTERPOLATIONS = Store.INTERPOLATIONS
Curves.CHANNELS = Store.CHANNELS
Curves.isCurves = Store.isCurves
Curves.folder = Store.folder
Curves.channel = Store.channel
Curves.tracks = Store.tracks
Curves.markerCurves = Store.markerCurves
Curves.keys = Store.keys
Curves.setKeys = Store.setKeys
Curves.evaluate = Store.evaluate
Curves.SAMPLED = Store.SAMPLED
Curves.duration = Store.duration
Curves.keyTimes = Store.keyTimes

-- Every operation for curve clips, by name: how it is checked and how it is applied, and
-- whether its range may run across a looping clip's end.
type Operation = {
	check: (where: string, operation: any, joints: { [string]: any }) -> (),
	apply: (where: string, clip: Instance, operation: any, context: Context, changed: Changed) -> (),
	wraps: boolean?,
}
local operations: { [string]: Operation } = {}
for _, family in
	{ KeyOps, ClipOps, TimeOps, MirrorOp, PinOp, RepinOp, NudgeOp, FloorOps, LayerOps, AimOp, BeatOp, OverlapOp } :: { any }
do
	for name, operation in family do
		operations[name] = operation
	end
end

local R15_ONLY: { [string]: boolean } = {
	pin = true,
	repin = true,
	forget_contacts = true,
	nudge = true,
	place_on_floor = true,
	clear_floor = true,
	pose_beat = true,
	aim = true,
	overlap = true,
}

-- These are rig restrictions. Whether a given clip has keys, contacts or
-- a source is checked by the operation itself.
local function restriction(name: string, joints: { [string]: any }): string?
	if joints.Torso and R15_ONLY[name] then
		return `{name} requires an R15 body. Use set_keys on the R6 torso and limbs instead.`
	end
	if name == "mirror" then
		return Body.mirrorProblem(joints)
	end
	return nil
end

local function available(joints: { [string]: any }?): ({ string }, string?)
	local names = {}
	local mirrorReason: string? = nil
	for name in operations do
		local reason = if joints then restriction(name, joints) else nil
		if not reason then
			table.insert(names, name)
		elseif name == "mirror" then
			mirrorReason = reason
		end
	end
	table.sort(names)
	return names, mirrorReason
end

function Curves.types(joints: { [string]: any }?): { string }
	local names = available(joints)
	return names
end

local function standardOnly(name: string): boolean
	return R15_ONLY[name] == true or name == "mirror"
end

local function requiredOperation(operation: any): string
	if operation.type == "copy_pose" and operation.mirror == true then
		return "mirror"
	end
	return operation.type
end

function Curves.capabilities(joints: { [string]: any }): any
	local names, mirrorReason = available(joints)
	local result: any = { curves = names, can_mirror = mirrorReason == nil, mirror_reason = mirrorReason }
	local extras = Rig.additionalNames(joints)
	if #extras > 0 then
		result.additional_joints = extras
		local bodyOnly = {}
		for _, name in names do
			if standardOnly(name) then
				table.insert(bodyOnly, name)
			end
		end
		if #bodyOnly > 0 then
			result.body_only = bodyOnly
		end
	end
	return result
end

function Curves.check(operations_: any, joints: { [string]: any })
	if type(operations_) ~= "table" or #operations_ == 0 then
		Errors.throw("INVALID_ARGUMENT", "operations must be a non-empty list.")
	end
	if #operations_ > Store.MAX_OPERATIONS then
		Errors.throw("LIMIT_EXCEEDED", `A batch holds at most {Store.MAX_OPERATIONS} operations.`)
	end
	local keyCount = 0
	for index, operation in operations_ do
		local where = `operations[{index - 1}]`
		if type(operation) ~= "table" then
			Need.refuse(where, "is not an object.")
		end
		local found = if type(operation.type) == "string" then operations[operation.type] else nil
		if not found then
			Need.refuse(
				where,
				`"{tostring(operation.type)}" cannot be used on a clip made of curves.`,
				`The types for curve clips are: {table.concat(Curves.types(joints), ", ")}.`
			)
		end
		local required = requiredOperation(operation)
		local problem = restriction(required, joints)
		if problem then
			Need.refuse(where, problem, "Call inspect_rig for the operations this rig supports.")
		end
		if standardOnly(required) then
			local function checkBody(name: any)
				local joint = if type(name) == "string" then joints[name] else nil
				if type(joint) == "table" and joint.additional then
					Need.refuse(where, `{operation.type} cannot target the extra joint "{name}". Use set_keys instead.`)
				end
			end
			checkBody(operation.joint)
			checkBody(operation.part)
			if type(operation.joints) == "table" then
				for _, name in operation.joints do
					checkBody(name)
				end
			end
		end
		(found :: Operation).check(where, operation, joints)
		if operation.type == "set_keys" then
			keyCount += #operation.keys
		elseif operation.type == "set_key" then
			keyCount += 1
		end
		if keyCount > Store.MAX_KEYS then
			Errors.throw(
				"LIMIT_EXCEEDED",
				`{where}: a batch holds at most {Store.MAX_KEYS} entries across set_key and set_keys.`
			)
		end
	end
end

-- Operations that place a hand or foot, and so may report frames out of reach.
local REACHING = { pin = true, nudge = true, clear_floor = true, repin = true, pose_beat = true }
-- Operations after which the remembered contacts follow the clip (see ContactPlan.follow).
local MOVING = { shift_time = true, scale_time = true, reverse_time = true, mirror = true, restore_source = true }

function Curves.run(clip: Instance, list: { any }, context: Context, before: ((index: number) -> ())?): Changed
	local changed: Changed = {}
	local reaching = false
	-- The contacts the clip remembers, read when the batch first needs them and written back
	-- at its end. What the pins left is recorded straight after they run (see
	-- ContactPlan.mark), so nothing later in the batch is taken for theirs.
	local plan: ContactPlan.Plan? = nil
	local function looping(): boolean
		return (clip :: any).Loop == true
	end
	-- Each time they are used: if the loop has changed under them, contacts across its end
	-- are forgotten first.
	local function planOf(): ContactPlan.Plan
		if not plan then
			plan = ContactPlan.load(clip)
		end
		local gone = ContactPlan.settle(clip, plan :: ContactPlan.Plan, Store.duration(clip), looping())
		if gone > 0 then
			count(changed, "contacts_forgotten", gone)
		end
		return plan :: ContactPlan.Plan
	end
	for index, operation in list do
		reaching = reaching or REACHING[operation.type] == true
		if before then
			before(index)
		end
		local found = operations[operation.type]
		local where = `operations[{index - 1}]`
		-- A referenced pose may have taken time to load since the batch check.
		if requiredOperation(operation) == "mirror" then
			local problem = Body.mirrorProblem(context.joints)
			if problem then
				Need.refuse(where, problem)
			end
		end
		local function apply()
			if found.wraps then
				Seam.apply(where, clip, operation, context, changed, found.apply)
			else
				found.apply(where, clip, operation, context, changed)
			end
		end
		if operation.type == "pin" then
			local current = planOf()
			local duration = Store.duration(clip)
			local part = operation.part
			local replaced = ContactPlan.replaced(current, operation, duration, looping())
			local remembered = not (operation.fit_hips or operation.keep)
			local following: { any } = {}
			if #replaced > 0 then
				-- A contact this pin holds more than a shared frame with is replaced. With the
				-- contacts it shares frames with, its frames are set back to the limb's own
				-- keys and those contacts pinned again, so the new pin is worked out from the
				-- limb's own motion, not from what the old one left. A fit_hips or keep pin
				-- only forgets it: pinning again couldn't undo what that pin does.
				local group = ContactPlan.grow(current, replaced, duration, looping())
				local old = ContactPlan.region(replaced, duration, looping())
				-- Contacts that carried on from a replaced one, and those carrying on from them:
				-- pinned again after the new pin, from which they may now carry on.
				local carried: { any } = {}
				local function carriesFrom(id: number): boolean
					for _, contact in replaced do
						if contact.id == id then
							return true
						end
					end
					for _, contact in carried do
						if contact.id == id then
							return true
						end
					end
					return false
				end
				local grew = true
				while grew do
					grew = false
					for _, contact in current.contacts do
						if
							contact.follows
							and not table.find(replaced, contact)
							and not table.find(carried, contact)
							and carriesFrom(contact.follows)
						then
							table.insert(carried, contact)
							grew = true
						end
					end
				end
				following = carried
				for _, contact in replaced do
					if not remembered then
						ContactPlan.release(clip, current, contact, duration, looping())
					end
					ContactPlan.forget(current, contact)
					count(changed, "contacts_replaced")
				end
				if remembered then
					local rest = {}
					for _, contact in group do
						if not table.find(replaced, contact) and not table.find(carried, contact) then
							table.insert(rest, contact)
						end
					end
					local again =
						ContactReplay.run(where, clip, current, rest, context, changed, { part = part, region = old })
					if #again > 0 then
						count(changed, "contacts_pinned_again", #again)
					end
				else
					ContactPlan.prune(current, part, duration, looping())
				end
			end
			if remembered then
				-- The limb's keys compared with what its pins left, this pin's frames included,
				-- just before it writes there (after any contacts it shares frames with are
				-- pinned again, which records only their own frames).
				local region = ContactPlan.region(ContactPlan.ofPart(current, part), duration, looping())
				for _, interval in ContactPlan.window(operation, duration, looping()) do
					table.insert(region, interval)
				end
				ContactPlan.sync(clip, current, part, region)
				context.holds = {}
				apply()
				local hold = (context.holds :: any).last
				context.holds = nil
				local made = if hold then ContactPlan.remember(current, operation, hold, duration, looping()) else nil
				if made then
					ContactPlan.mark(clip, current, part, duration, looping())
					-- Its id, for repin's and forget_contacts' ids, without a read.
					local listed = changed.new_contacts or {}
					table.insert(listed, { id = made.id, part = made.part, operation = index - 1 })
					changed.new_contacts = listed
					-- Those that carried on from what it replaced carry on from it, where they start
					-- on its last frame, and are pinned again after it.
					if #following > 0 then
						for _, contact in following do
							if
								contact.follows == nil
								and ContactPlan.carriesOn(made.args, contact.args, duration, looping())
							then
								contact.follows = made.id
							end
						end
						local again = ContactReplay.run(where, clip, current, following, context, changed)
						count(changed, "contacts_pinned_again", #again)
					end
				else
					count(changed, "contacts_not_remembered")
				end
			else
				apply()
				count(changed, "contacts_not_remembered")
			end
		elseif operation.type == "repin" or operation.type == "forget_contacts" then
			context.plan = planOf()
			apply()
			context.plan = nil
		elseif operation.type == "reduce_keys" and (plan or ContactPlan.has(clip)) then
			-- Reducing rewrites the keys the pins left: the limbs' own keys are taken in first,
			-- and what is left afterwards is recorded as the pins', so that the keys reduced away
			-- are not taken for ones the agent deleted.
			local current = planOf()
			local duration = Store.duration(clip)
			local parts: { [string]: boolean } = {}
			for _, contact in current.contacts do
				parts[contact.part] = true
			end
			for part in parts do
				ContactPlan.sync(
					clip,
					current,
					part,
					ContactPlan.region(ContactPlan.ofPart(current, part), duration, looping())
				)
			end
			context.plan = current
			apply()
			context.plan = nil
			for part in parts do
				ContactPlan.mark(clip, current, part, Store.duration(clip), looping())
			end
		elseif operation.type == "restore_revision" then
			apply()
			-- The whole clip back brings back the contacts it remembered then, read afresh;
			-- those the batch made or pinned before it are gone, and their ids may be used
			-- again, so they aren't listed.
			if Frames.restoresWhole(operation) then
				plan = nil
				changed.new_contacts = nil
				changed.contacts = nil
			end
		elseif MOVING[operation.type] and (plan or ContactPlan.has(clip)) then
			local follow = ContactPlan.prepare(clip, planOf(), operation, Store.duration(clip), looping())
			apply()
			local gone, carried, notCarried = follow()
			if carried and carried > 0 then
				count(changed, "contacts_mirrored", carried)
			end
			if notCarried then
				changed.contacts_not_mirrored = notCarried
			end
			-- The contacts have followed the retiming: the clip's new length is theirs.
			local current = (plan :: any) :: ContactPlan.Plan
			current.duration, current.looping = Store.duration(clip), looping()
			if gone > 0 then
				count(changed, "contacts_forgotten", gone)
			end
		else
			apply()
		end
	end
	-- Any edit of a clip with contacts checks them against its loop, so a loop changed on
	-- its own (a new length, looping turned off) is seen at once.
	if plan or ContactPlan.has(clip) then
		local current = planOf()
		ContactPlan.save(clip, current)
		changed.contacts_remembered = #current.contacts
	end
	-- Every frame reached is said, not left to be guessed from a missing number.
	if reaching and changed.frames_out_of_reach == nil then
		changed.frames_out_of_reach = 0
	end
	return changed
end

Curves.fromKeyframes = Convert.fromKeyframes
Curves.read = Read.read
Curves.digestLines = Read.digestLines
Curves.validate = Contacts.validate

return Curves
