--!strict
-- Offline tests for what the live view says: whether the agent is at work on a clip, the
-- line about its last edit, and the clock; and for the notes a person sends the agent.
-- Run with: lune run plugin/test/preview/livetext.test.luau
--
-- Not tested here: how the live view looks and plays in Studio, which needs a person.

local process = require("@lune/process")

local LiveText = require("../../src/Preview/LiveText")
local Notes = require("../../src/Storage/Notes")

local failures = 0
local count = 0

local function check(name: string, condition: any, detail: any?)
	count += 1
	if not condition then
		failures += 1
		print(`FAIL {name}{if detail ~= nil then ": " .. tostring(detail) else ""}`)
	end
end

-- The agent's state.
local now = 1000
local state, title, detail = LiveText.agentState({ revision = 3, touchedAt = now - 5, changedAt = now - 30 }, now, true)
check(
	"an agent that asked about the clip moments ago is at work on it",
	state == "working" and title == "Agent working",
	state
)
check("and the person is told it isn't final", string.find(detail, "isn't the final version", 1, true) ~= nil, detail)
state, title, detail = LiveText.agentState({ revision = 3, touchedAt = now - 60, changedAt = now - 60 }, now, true)
check("a clip left alone for a while is a draft", state == "draft" and title == "Draft", state)
check("not saved yet", string.find(detail, "Not saved yet", 1, true) ~= nil, detail)
state, title, detail = LiveText.agentState(
	{ revision = 3, touchedAt = now - 1, changedAt = now - 1, savedRevision = 3, savedAs = "Wave" },
	now,
	true
)
check("the saved revision is saved", state == "saved" and title == "Saved", state)
check("under its name", string.find(detail, '"Wave"', 1, true) ~= nil, detail)
state, title, detail = LiveText.agentState(
	{ revision = 4, touchedAt = now - 1, changedAt = now - 1, savedRevision = 3, savedAs = "Wave" },
	now,
	true
)
check("an edit after saving is work again", state == "working", state)
check("saying what was saved last", string.find(detail, '"Wave" at r3', 1, true) ~= nil, detail)
state, title, detail = LiveText.agentState(
	{ revision = 5, touchedAt = now - 60, changedAt = now - 60, savedRevision = 3, savedAs = "Wave" },
	now,
	true
)
check("changed since saving and left: a draft", state == "draft", state)
check(
	"that says its latest changes aren't saved",
	string.find(detail, 'Changed since it was saved as "Wave" at r3', 1, true) ~= nil,
	detail
)
state = LiveText.agentState({ revision = 3, touchedAt = now - 1, changedAt = now - 1 }, now, false)
check("with no agent connected, a recent change is not called work", state == "idle", state)

for _, connected in { true, false } do
	state, title, detail = LiveText.agentState({ revision = 1, touchedAt = 0, changedAt = 0 }, now, connected)
	check(
		"a restored tab does not guess its save status",
		state == "idle" and title == "Working copy" and detail == "Restored from this place."
	)
end

-- The edit line.
local line = LiveText.editLine({
	revision = 12,
	at = now - 4,
	joints = { "LeftFoot", "LowerTorso", "RightFoot" },
	operations = { pin = 20, place_on_floor = 2 },
}, now)
check("an edit says its revision and how long ago", string.find(line, "Edit r12, 4 s ago", 1, true) ~= nil, line)
check("its operations, the most first", string.find(line, "pin ×20, place_on_floor ×2", 1, true) ~= nil, line)
check(
	"and the parts it changed, as a person names them",
	string.find(line, "changed LeftFoot, hips, RightFoot", 1, true) ~= nil,
	line
)
local many = LiveText.editLine(
	{ revision = 2, at = now, joints = { "A", "B", "C", "D", "E", "F" }, operations = { set_key = 1 } },
	now
)
check("many parts are counted after the first few", string.find(many, "and 2 more", 1, true) ~= nil, many)
check("one of an operation has no count", string.find(many, "just now: set_key:", 1, true) ~= nil, many)
local nothing = LiveText.editLine({ revision = 2, at = now, joints = {} }, now)
check("an edit that changed no keys says so", string.find(nothing, "no keys changed", 1, true) ~= nil, nothing)
local five = LiveText.editLine(
	{ revision = 2, at = now, joints = { "Head" }, operations = { a = 1, b = 1, c = 1, d = 1, e = 1 } },
	now
)
check("past three kinds of operation, the rest are counted", string.find(five, "+2 more", 1, true) ~= nil, five)

-- The clock.
check("the clock", LiveText.clock(1.234, 5.7333, 1, false) == "1.23 / 5.73 s", LiveText.clock(1.234, 5.7333, 1, false))
check("paused", LiveText.clock(1, 2, 1, true) == "1.00 / 2.00 s, paused")
check("slowed", LiveText.clock(1, 2, 0.25, false) == "1.00 / 2.00 s at 0.25×", LiveText.clock(1, 2, 0.25, false))

check("no pending message", LiveText.pendingNotes(0) == "")
check("time of the note just sent", string.find(LiveText.pendingNotes(1, 0), "0.00 s", 1, true) ~= nil)
check("pending count on tab switch", string.find(LiveText.pendingNotes(2), "2 notes", 1, true) ~= nil)

-- Notes to the agent.
Notes.clear()
local taken = 0
Notes.onTaken(function(clipId: string, given: number)
	check("only the clip receiving notes is announced", clipId == "clip_1" or clipId == "clip_2")
	taken += given
end)
check(
	"an empty note is not kept",
	Notes.add({ clip_id = "clip_1", clip = "Wave", revision = "r2", time = 1, text = "   " }) == nil
)
local kept = Notes.add({
	clip_id = "clip_1",
	clip = "Wave",
	revision = "r2",
	time = 1.23456,
	text = "  the arm is stiff here \n",
})
check("a note is kept trimmed", kept and kept.text == "the arm is stiff here", kept and kept.text)
check("at a time rounded to a millisecond", kept and kept.time == 1.235, kept and kept.time)
local long = Notes.add({
	clip_id = "clip_1",
	clip = "Wave",
	revision = "r2",
	time = 0,
	text = string.rep("é", Notes.MAX_TEXT + 50),
})
check(
	"a long note is cut to its limit in characters",
	long and utf8.len(long.text) == Notes.MAX_TEXT,
	long and utf8.len(long.text)
)
Notes.add({ clip_id = "clip_2", clip = "Wave", revision = "r1", time = 2, text = "other copy" })
for index = 1, Notes.MAX_PENDING + 5 do
	Notes.add({ clip_id = "clip_1", clip = "Wave", revision = "r2", time = index, text = `note {index}` })
end
check("at most so many wait", Notes.count("clip_1") == Notes.MAX_PENDING, Notes.count("clip_1"))
local listing = Notes.attach({ working_copies = { { clip_id = "clip_1" }, { clip_id = "clip_2" } } })
check("workspace leaves both queues alone", listing.notes_from_person == nil and taken == 0)
check("another clip gets nothing", Notes.attach({ clip_id = "clip_3" }).notes_from_person == nil and taken == 0)
local handed = Notes.attach({ clip_id = "clip_1", revision = "r7", into = "clip_2" }).notes_from_person
check("the original revision survives later edits", handed[1].revision == "r2")
check(
	"the oldest went first",
	handed[#handed].text == `note {Notes.MAX_PENDING + 5}` and handed[1].text == "note 6",
	handed[1].text
)
check("none wait once taken", Notes.count("clip_1") == 0)
check("the panel is told how many were handed over", taken == Notes.MAX_PENDING, taken)
check("no second delivery", Notes.attach({ clip_id = "clip_1" }).notes_from_person == nil)
check("one busy tab cannot evict another tab's notes", Notes.count("clip_2") == 1)
local closed = Notes.attach({ discarded = { clip_id = "clip_2", name = "Wave" } })
check("discard delivers that copy's last note", closed.notes_from_person[1].text == "other copy")
check("discard cleared the queue", Notes.count("clip_2") == 0 and taken == Notes.MAX_PENDING + 1)
Notes.clear()

print(`livetext: {count - failures}/{count} checks passed`)
if failures > 0 then
	process.exit(1)
end
