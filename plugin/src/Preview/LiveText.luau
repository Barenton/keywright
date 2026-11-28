--!strict
-- What the live view says about the clip it plays: whether the agent is still at work on
-- it, what its last edit changed, and where the playhead is. Kept apart from the panel so
-- that it can be checked offline.

local LiveText = {}

-- How long after an agent last asked about a clip it still counts as at work on it, in
-- seconds: long enough to cover the agent thinking between calls.
LiveText.WORKING_SECONDS = 25
-- The most joints named in an edit's line before the rest are counted.
LiveText.MAX_JOINTS = 4

export type AgentState = "working" | "draft" | "saved" | "idle"

export type Clip = {
	revision: number,
	touchedAt: number,
	changedAt: number,
	savedRevision: number?,
	savedAs: string?,
}

-- Whether the agent is still at work on the clip, has left it as a draft, or saved what is
-- showing; with the words to say so. `connected` is whether the plugin is connected to
-- the broker at all.
function LiveText.agentState(clip: Clip, now: number, connected: boolean): (AgentState, string)
	if clip.savedRevision == clip.revision then
		return "saved", `Saved as "{clip.savedAs or "?"}". This is the version the agent handed over.`
	end
	local active = math.max(clip.touchedAt, clip.changedAt)
	if connected and active > 0 and now - active < LiveText.WORKING_SECONDS then
		return "working", "The agent is working on this clip. It may change again: not the final version."
	end
	if not connected then
		return "idle", "No agent is connected. This is a draft: it has not been saved."
	end
	return "draft",
		"Draft: not saved yet. The agent may still be thinking, or waiting for you; it isn't the final version until it's saved."
end

local NAMES: { [string]: string } = {
	LowerTorso = "hips",
	UpperTorso = "chest",
	Head = "head",
}

-- A joint as a person reads it: "hips", "chest", "head", or the part's own name.
function LiveText.jointName(joint: string): string
	return NAMES[joint] or joint
end

local function ago(seconds: number): string
	if seconds < 2 then
		return "just now"
	elseif seconds < 60 then
		return `{math.floor(seconds)} s ago`
	end
	return `{math.floor(seconds / 60)} min ago`
end

-- One line about an edit: its revision, how long ago, its operations, and what it changed.
function LiveText.editLine(
	edit: { revision: number, at: number, joints: { string }, operations: { [string]: number }? },
	now: number
): string
	local parts = { `Edit r{edit.revision}, {ago(now - edit.at)}` }
	if edit.operations then
		local names = {}
		for name in edit.operations do
			table.insert(names, name)
		end
		table.sort(names, function(a, b)
			local countA, countB = (edit.operations :: any)[a], (edit.operations :: any)[b]
			return if countA ~= countB then countA > countB else a < b
		end)
		local said = {}
		for index, name in names do
			if index > 3 then
				table.insert(said, `+{#names - 3} more`)
				break
			end
			local count = (edit.operations :: any)[name]
			table.insert(said, if count > 1 then `{name} ×{count}` else name)
		end
		if #said > 0 then
			table.insert(parts, table.concat(said, ", "))
		end
	end
	if #edit.joints == 0 then
		table.insert(parts, "no keys changed")
	else
		local named = {}
		for index, joint in edit.joints do
			if index > LiveText.MAX_JOINTS then
				break
			end
			table.insert(named, LiveText.jointName(joint))
		end
		local more = #edit.joints - #named
		table.insert(parts, `changed {table.concat(named, ", ")}{if more > 0 then ` and {more} more` else ""}`)
	end
	return table.concat(parts, ": ")
end

-- Where the playhead is: "1.23 / 5.73 s", and how fast it plays when not at full speed.
function LiveText.clock(time: number, duration: number, speed: number, paused: boolean): string
	local line = `{string.format("%.2f", time)} / {string.format("%.2f", duration)} s`
	if paused then
		return line .. ", paused"
	elseif speed ~= 1 then
		return `{line} at {speed}×`
	end
	return line
end

return LiveText
