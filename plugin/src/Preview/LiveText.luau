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

-- Whether the agent is still at work on the clip, has left a draft, or saved what is
-- showing; with a short title and a line on what that means. `connected` is whether the
-- plugin is connected to the broker at all.
function LiveText.agentState(clip: Clip, now: number, connected: boolean): (AgentState, string, string)
	local savedBefore = if clip.savedAs and clip.savedRevision then `"{clip.savedAs}" at r{clip.savedRevision}` else nil
	if clip.savedRevision == clip.revision then
		return "saved", "Saved", `Saved as "{clip.savedAs or "?"}". This is the version the agent handed over.`
	end
	local active = math.max(clip.touchedAt, clip.changedAt)
	if connected and active > 0 and now - active < LiveText.WORKING_SECONDS then
		return "working",
			"Agent working",
			if savedBefore
				then `It may still change, so this isn't the final version. Last saved as {savedBefore}.`
				else "It may still change, so this isn't the final version."
	end
	-- Tabs can show a copy from a previous Studio session. Its save record
	-- belonged to that session, so we cannot say whether it was saved.
	if clip.changedAt == 0 and not savedBefore then
		return "idle", "Working copy", "Restored from this place."
	end
	if not connected then
		return "idle", "No agent connected", "This version isn't saved."
	end
	if savedBefore then
		return "draft", "Draft", `Changed since it was saved as {savedBefore}: the latest changes aren't saved.`
	end
	return "draft",
		"Draft",
		"Not saved yet. The agent may still be thinking, or waiting for you, so this isn't the final version."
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

function LiveText.pendingNotes(count: number, sentAt: number?): string
	if count == 0 then
		return ""
	end
	local moment = if sentAt then ` at {string.format("%.2f", sentAt)} s` else ""
	local queued = if count == 1 then `One note{moment}` else `{count} notes`
	return `{queued} waiting for the next action on this clip.`
end

return LiveText
