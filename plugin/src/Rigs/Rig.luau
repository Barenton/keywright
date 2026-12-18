--!strict
-- Rig inspection for R6 and R15 characters. A joint is a Motor6D or an AnimationConstraint;
-- both are read through the same properties and neither is ever written here.

local Errors = require("../Core/Errors")
local Roblox = require("../Core/Roblox")

local Rig = {}

export type Joint = {
	name: string, -- name of the driven part; this is how poses address the joint
	jointName: string,
	instance: Instance,
	class: "Motor6D" | "AnimationConstraint",
	part0: BasePart,
	part1: BasePart,
	additional: boolean?,
	-- The part is a plain block, its corners square: a classic R6 body part with no mesh.
	sharp: boolean?,
}

Rig.ROOT = "HumanoidRootPart"

-- Driven part -> parent part for the 15 standard R15 joints.
Rig.R15_PARENTS = {
	LowerTorso = "HumanoidRootPart",
	UpperTorso = "LowerTorso",
	Head = "UpperTorso",
	LeftUpperArm = "UpperTorso",
	LeftLowerArm = "LeftUpperArm",
	LeftHand = "LeftLowerArm",
	RightUpperArm = "UpperTorso",
	RightLowerArm = "RightUpperArm",
	RightHand = "RightLowerArm",
	LeftUpperLeg = "LowerTorso",
	LeftLowerLeg = "LeftUpperLeg",
	LeftFoot = "LeftLowerLeg",
	RightUpperLeg = "LowerTorso",
	RightLowerLeg = "RightUpperLeg",
	RightFoot = "RightLowerLeg",
} :: { [string]: string }

-- stylua: ignore
Rig.R15_ORDER = {
	"LowerTorso", "UpperTorso", "Head",
	"LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
	"RightUpperLeg", "RightLowerLeg", "RightFoot",
}

Rig.R6_PARENTS = {
	Torso = "HumanoidRootPart",
	Head = "Torso",
	["Left Arm"] = "Torso",
	["Right Arm"] = "Torso",
	["Left Leg"] = "Torso",
	["Right Leg"] = "Torso",
} :: { [string]: string }

Rig.R6_ORDER = { "Torso", "Head", "Left Arm", "Right Arm", "Left Leg", "Right Leg" }

function Rig.baseOrder(joints: { [string]: any }): { string }
	return if joints.Torso then Rig.R6_ORDER else Rig.R15_ORDER
end

function Rig.additionalNames(joints: { [string]: any }): { string }
	local extras = {}
	for name, joint in joints do
		if type(joint) == "table" and joint.additional then
			table.insert(extras, name)
		end
	end
	if #extras > 1 then
		table.sort(extras)
	end
	return extras
end

-- Extra joints are leaves, so they follow the body in a stable order.
function Rig.order(joints: { [string]: any }): { string }
	local base = Rig.baseOrder(joints)
	local extras = Rig.additionalNames(joints)
	if #extras == 0 then
		return base
	end
	local names = table.clone(base)
	for _, name in extras do
		table.insert(names, name)
	end
	return names
end

-- Keep explicitly measured parts first, then add the usual motion tracks
-- for this body up to the sample limit.
function Rig.followed(joints: { [string]: any }, track: { string }, limit: number): { string }
	local names = table.clone(track)
	local defaults: { string } = if joints.Torso
		then Rig.R6_ORDER
		else { "Head", "LeftFoot", "LeftHand", "LowerTorso", "RightFoot", "RightHand" }
	for _, name in defaults do
		if #names < limit and joints[name] and not table.find(names, name) then
			table.insert(names, name)
		end
	end
	return names
end

function Rig.parent(name: string, joints: { [string]: any }?): string?
	local joint = joints and joints[name]
	if type(joint) == "table" and joint.additional then
		return joint.part0.Name
	end
	if joints and joints.Torso then
		return Rig.R6_PARENTS[name]
	end
	return Rig.R15_PARENTS[name] or Rig.R6_PARENTS[name]
end

local function round(value: number, places: number): number
	local scale = 10 ^ places
	return math.round(value * scale) / scale
end

-- The wire form of a transform: position in studs, rotation as Euler XYZ in degrees.
function Rig.encode(cframe: CFrame): { position: { number }, rotation: { number } }
	local rx, ry, rz = cframe:ToEulerAnglesXYZ()
	local position = cframe.Position
	return {
		position = { round(position.X, 4), round(position.Y, 4), round(position.Z, 4) },
		rotation = { round(math.deg(rx), 3), round(math.deg(ry), 3), round(math.deg(rz), 3) },
	}
end

-- A rotation as the four numbers of a quaternion, x, y, z and w, with w not negative,
-- worked out from the rotation's nine numbers so that it is the same in Studio and in
-- the offline tests. Not rounded.
function Rig.quaternionOf(cframe: CFrame): (number, number, number, number)
	local _, _, _, m00, m01, m02, m10, m11, m12, m20, m21, m22 = cframe:GetComponents()
	local x, y, z, w
	local trace = m00 + m11 + m22
	if trace > 0 then
		local s = math.sqrt(trace + 1) * 2
		w, x, y, z = s / 4, (m21 - m12) / s, (m02 - m20) / s, (m10 - m01) / s
	elseif m00 > m11 and m00 > m22 then
		local s = math.sqrt(1 + m00 - m11 - m22) * 2
		w, x, y, z = (m21 - m12) / s, s / 4, (m01 + m10) / s, (m02 + m20) / s
	elseif m11 > m22 then
		local s = math.sqrt(1 + m11 - m00 - m22) * 2
		w, x, y, z = (m02 - m20) / s, (m01 + m10) / s, s / 4, (m12 + m21) / s
	else
		local s = math.sqrt(1 + m22 - m00 - m11) * 2
		w, x, y, z = (m10 - m01) / s, (m02 + m20) / s, (m12 + m21) / s, s / 4
	end
	local sign = if w < 0 then -1 else 1
	return x * sign, y * sign, z * sign, w * sign
end

-- The same quaternion in its wire form: a list of four numbers, rounded.
function Rig.quaternion(cframe: CFrame): { number }
	local x, y, z, w = Rig.quaternionOf(cframe)
	return { round(x, 6), round(y, 6), round(z, 6), round(w, 6) }
end

-- A transform from its wire form. The rotation is Euler angles in degrees, applied in
-- X, Y, Z order, or a quaternion (x, y, z, w), which is brought to unit length.
function Rig.decode(position: { number }?, rotation: { number }?, quaternion: { number }?): CFrame
	local p = position or { 0, 0, 0 }
	if quaternion then
		local x, y, z, w = quaternion[1], quaternion[2], quaternion[3], quaternion[4]
		local length = math.sqrt(x * x + y * y + z * z + w * w)
		x, y, z, w = x / length, y / length, z / length, w / length
		return Roblox.CFrame.new(
			p[1],
			p[2],
			p[3],
			1 - 2 * (y * y + z * z),
			2 * (x * y - z * w),
			2 * (x * z + y * w),
			2 * (x * y + z * w),
			1 - 2 * (x * x + z * z),
			2 * (y * z - x * w),
			2 * (x * z - y * w),
			2 * (y * z + x * w),
			1 - 2 * (x * x + y * y)
		)
	end
	local r = rotation or { 0, 0, 0 }
	return Roblox.CFrame.new(p[1], p[2], p[3])
		* Roblox.CFrame.fromEulerAnglesXYZ(math.rad(r[1]), math.rad(r[2]), math.rad(r[3]))
end

local function jointParts(instance: Instance): (BasePart?, BasePart?)
	-- Part0 and Part1 exist on Motor6D and, as read-only aliases, on AnimationConstraint.
	local ok, part0, part1 = pcall(function()
		return (instance :: any).Part0, (instance :: any).Part1
	end)
	if ok and part0 and part1 then
		return part0, part1
	end
	if instance:IsA("AnimationConstraint") then
		local a0, a1 = instance.Attachment0, instance.Attachment1
		local p0 = a0 and a0.Parent
		local p1 = a1 and a1.Parent
		if p0 and p1 and p0:IsA("BasePart") and p1:IsA("BasePart") then
			return p0, p1
		end
	end
	return nil, nil
end

-- Rest transforms, read the same way for both joint classes.
function Rig.rest(joint: Joint): (CFrame, CFrame)
	local ok, c0, c1 = pcall(function()
		return (joint.instance :: any).C0, (joint.instance :: any).C1
	end)
	if ok and typeof(c0) == "CFrame" and typeof(c1) == "CFrame" then
		return c0, c1
	end
	local constraint = joint.instance :: AnimationConstraint
	return (constraint.Attachment0 :: Attachment).CFrame, (constraint.Attachment1 :: Attachment).CFrame
end

function Rig.getTransform(joint: Joint): CFrame
	return (joint.instance :: any).Transform
end

function Rig.isKinematic(joint: Joint): boolean
	if joint.class == "AnimationConstraint" then
		return (joint.instance :: AnimationConstraint).IsKinematic
	end
	return true
end

export type Scan = {
	joints: { [string]: Joint },
	extras: { string },
	problems: { string },
}

-- Whether an R6 body part is drawn as its plain box, with square corners: no mesh of its
-- own and no CharacterMesh in the character giving it one. R15 parts and the R6 head are
-- meshes, rounded at the corners.
local function plainBlock(model: Model, part: BasePart): boolean
	if part:IsA("MeshPart") or part:FindFirstChildWhichIsA("DataModelMesh") then
		return false
	end
	local bodyPart = part.Name:gsub(" ", "")
	for _, child in model:GetChildren() do
		if child:IsA("CharacterMesh") and (child :: any).BodyPart.Name == bodyPart then
			return false
		end
	end
	return true
end

function Rig.scan(model: Model): Scan
	local joints: { [string]: Joint } = {}
	local extras: { string } = {}
	local problems: { string } = {}
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local r6 = humanoid and humanoid.RigType.Name == "R6"
	local parents = if r6 then Rig.R6_PARENTS else Rig.R15_PARENTS
	local drivers: { [string]: number } = {}
	local count = 0
	for _, instance in model:GetDescendants() do
		local class: ("Motor6D" | "AnimationConstraint")? = if instance:IsA("Motor6D")
			then "Motor6D"
			elseif instance:IsA("AnimationConstraint") then "AnimationConstraint"
			else nil
		if not class then
			continue
		end
		local marked = instance:GetAttribute("KeywrightJoint") == true
		local part0, part1 = jointParts(instance)
		if not part0 or not part1 then
			if marked then
				table.insert(problems, `"{instance.Name}" needs both parts for KeywrightJoint.`)
			end
			table.insert(extras, instance:GetFullName())
			continue
		end
		local name = part1.Name
		drivers[name] = (drivers[name] or 0) + 1
		local inside = part0:IsDescendantOf(model) and part1:IsDescendantOf(model)
		local standard = parents[name] == part0.Name
		local additional = marked and not standard
		if
			additional
			and (
				class ~= "Motor6D"
				or not inside
				or not parents[part0.Name]
				or Rig.R15_PARENTS[name]
				or Rig.R6_PARENTS[name]
				or name == Rig.ROOT
				or name == "Position"
				or name == "Rotation"
				or #name > 64
				or not name:match("^[%a_][%w_ %-]*$")
			)
		then
			table.insert(
				problems,
				`"{instance.Name}" must drive a uniquely named extra part from a standard body part with a Motor6D. Use a short part name with letters, numbers, spaces, underscores or hyphens.`
			)
			continue
		end
		if inside and (standard or additional) then
			if joints[name] then
				table.insert(problems, `Two joints drive "{name}".`)
			else
				count += 1
				joints[name] = {
					additional = additional or nil,
					name = name,
					jointName = instance.Name,
					instance = instance,
					class = class,
					part0 = part0,
					part1 = part1,
					sharp = if r6 and standard and plainBlock(model, part1) then true else nil,
				}
			end
		else
			table.insert(extras, `{instance.Name} ({part0.Name} -> {part1.Name})`)
		end
	end
	for name, joint in joints do
		if joint.additional and drivers[name] > 1 then
			table.insert(problems, `The extra part "{name}" has more than one driver.`)
		end
	end
	if count > 32 then
		table.insert(problems, "A rig can have at most 32 driven parts including extra joints.")
	end
	return { joints = joints, extras = extras, problems = problems }
end

export type Description = {
	name: string,
	rig_type: string,
	supported: boolean,
	reasons: { string },
	joint_count: number,
	-- The joints an edit can name, parents before children.
	joint_names: { string },
	joint_classes: { [string]: number },
	non_kinematic_joints: { string },
	-- Why joints with IsKinematic off matter, when there are any.
	kinematic_note: string?,
	extra_joints: { string },
	joints: { any }?,
}

function Rig.describe(model: Model, detail: boolean?): (Description, Scan)
	local scan = Rig.scan(model)
	local reasons = table.clone(scan.problems)

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local rigType = if humanoid then humanoid.RigType.Name else "Unknown"
	local parents = if rigType == "R6" then Rig.R6_PARENTS else Rig.R15_PARENTS
	if not humanoid then
		table.insert(reasons, "The model has no Humanoid.")
	elseif rigType ~= "R6" and rigType ~= "R15" then
		table.insert(reasons, `Unsupported Humanoid rig type "{rigType}".`)
	end
	if not model:IsDescendantOf(Roblox.Workspace) then
		table.insert(reasons, "The model is not under Workspace.")
	end

	local seen: { [string]: number } = {}
	for _, instance in model:GetDescendants() do
		if
			instance:IsA("BasePart")
			and (parents[instance.Name] or scan.joints[instance.Name] or instance.Name == Rig.ROOT)
		then
			seen[instance.Name] = (seen[instance.Name] or 0) + 1
		end
	end
	for name, count in seen do
		if count > 1 then
			table.insert(reasons, `{count} parts are named "{name}".`)
		end
	end

	local classes: { [string]: number } = {}
	local nonKinematic: { string } = {}
	local names: { string } = {}
	local count = 0
	local order: { string } = if rigType == "R6" and not scan.joints.Torso then Rig.R6_ORDER else Rig.order(scan.joints)
	for _, name in order do
		local joint = scan.joints[name]
		if not joint then
			table.insert(reasons, `No joint drives "{name}" from "{parents[name]}".`)
			continue
		end
		count += 1
		table.insert(names, name)
		classes[joint.class] = (classes[joint.class] or 0) + 1
		if not Rig.isKinematic(joint) then
			table.insert(nonKinematic, name)
		end
	end

	local description: Description = {
		name = model.Name,
		rig_type = rigType,
		supported = #reasons == 0,
		reasons = reasons,
		joint_count = count,
		joint_names = names,
		joint_classes = classes,
		non_kinematic_joints = nonKinematic,
		extra_joints = scan.extras,
	}
	if #nonKinematic > 0 then
		-- Measured 2026-11-28 on a copy of an AnimationConstraint rig with IsKinematic off:
		-- Studio left a hand 2.3 studs and 104 degrees from where the clip put it.
		description.kinematic_note =
			`{#nonKinematic} of the joints have IsKinematic off: Studio moves their parts by physics, so the rig in Studio does not follow a clip as written (a hand was measured 2.3 studs off). Previews and pictures show the clip as written. Ask the person to turn IsKinematic on for these joints, or expect the clip to look different when it plays.`
	end
	if detail then
		local list = {}
		for _, name in order do
			local joint = scan.joints[name]
			if joint then
				local c0, c1 = Rig.rest(joint)
				local size = joint.part1.Size
				table.insert(list, {
					name = name,
					parent = joint.part0.Name,
					joint_name = joint.jointName,
					additional = joint.additional,
					class = joint.class,
					kinematic = Rig.isKinematic(joint),
					c0 = Rig.encode(c0),
					c1 = Rig.encode(c1),
					size = { round(size.X, 4), round(size.Y, 4), round(size.Z, 4) },
				})
			end
		end
		description.joints = list
	end
	return description, scan
end

-- Fails with UNSUPPORTED_RIG unless the model is a rig Keywright can address unambiguously.
function Rig.require(model: Model): Scan
	local description, scan = Rig.describe(model)
	if not description.supported then
		Errors.throw(
			"UNSUPPORTED_RIG",
			table.concat(description.reasons, " "),
			"Select an R6 or R15 character under Workspace."
		)
	end
	return scan
end

-- Part names from the root part down to the given driven part.
function Rig.chain(name: string, joints: { [string]: any }?): { string }
	local chain = { name }
	local current = name
	while true do
		local parent = Rig.parent(current, joints)
		if not parent then
			break
		end
		current = parent
		table.insert(chain, 1, current)
	end
	return chain
end

return Rig
