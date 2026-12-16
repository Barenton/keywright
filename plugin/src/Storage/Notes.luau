--!strict
-- A note belongs to the working copy shown when it was written. Keep the
-- revision and time even when a newer edit is the first reply to pick it up.

local Notes = {}

-- The longest note, in characters, and the most that wait per clip: the oldest goes first.
Notes.MAX_TEXT = 500
Notes.MAX_PENDING = 20

export type Note = {
	clip_id: string,
	clip: string,
	revision: string,
	-- The moment of the clip it is about, in seconds.
	time: number,
	text: string,
}

local pending: { [string]: { Note } } = {}
type Listener = (clipId: string, count: number) -> ()
local listeners: { Listener } = {}

-- Trims a note to what is kept, or nil if nothing is left of it.
function Notes.clean(text: string): string?
	local trimmed = string.gsub(string.gsub(text, "^%s+", ""), "%s+$", "")
	if trimmed == "" then
		return nil
	end
	if utf8.len(trimmed) and (utf8.len(trimmed) :: number) > Notes.MAX_TEXT then
		trimmed = string.sub(trimmed, 1, (utf8.offset(trimmed, Notes.MAX_TEXT + 1) :: number) - 1)
	end
	return trimmed
end

-- Adds a note, and returns it as kept, or nil if it was empty.
function Notes.add(note: Note): Note?
	local text = Notes.clean(note.text)
	if not text then
		return nil
	end
	local kept: Note = {
		clip_id = note.clip_id,
		clip = note.clip,
		revision = note.revision,
		time = math.round(note.time * 1000) / 1000,
		text = text,
	}
	local queue = pending[kept.clip_id] or {}
	pending[kept.clip_id] = queue
	table.insert(queue, kept)
	if #queue > Notes.MAX_PENDING then
		table.remove(queue, 1)
	end
	return kept
end

function Notes.count(clipId: string): number
	local queue = pending[clipId]
	return if queue then #queue else 0
end

-- Called just before sending a successful reply. A cancelled request or a
-- replaced connection never reaches this point. Workspace listings and rig
-- inspections have no primary clip, even when they mention several copies.
function Notes.attach(result: any): any
	if type(result) ~= "table" then
		return result
	end
	local clipId = if type(result.discarded) == "table" then result.discarded.clip_id else result.clip_id
	if type(clipId) ~= "string" then
		return result
	end
	local queue = pending[clipId]
	if queue then
		pending[clipId] = nil
		result.notes_from_person = queue
		for _, listener in listeners do
			pcall(listener, clipId, #queue)
		end
	end
	return result
end

function Notes.onTaken(listener: Listener): () -> ()
	table.insert(listeners, listener)
	return function()
		local index = table.find(listeners, listener)
		if index then
			table.remove(listeners, index)
		end
	end
end

-- For tests.
function Notes.clear()
	pending = {}
	listeners = {}
end

return Notes
