--!strict
-- Notes a person writes to the agent in the live view, about a moment of the clip playing:
-- "the arm is too stiff here". They wait here until the agent's next call to the plugin,
-- whose result carries them (notes_from_person), and are then gone. An agent that has
-- finished its turn gets them when it next calls anything, such as get_workspace.

local Notes = {}

-- The longest note, in characters, and the most that wait at once: the oldest goes first.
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

local pending: { Note } = {}
local listeners: { (count: number) -> () } = {}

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
	table.insert(pending, kept)
	while #pending > Notes.MAX_PENDING do
		table.remove(pending, 1)
	end
	return kept
end

function Notes.count(): number
	return #pending
end

-- Every waiting note, oldest first, now handed over: none wait afterwards.
function Notes.take(): { Note }
	local taken = pending
	pending = {}
	for _, listener in listeners do
		-- A listener that fails must not keep the notes from the agent.
		pcall(listener, #taken)
	end
	return taken
end

-- Told how many notes were handed over, each time some are.
function Notes.onTaken(listener: (count: number) -> ()): () -> ()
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
