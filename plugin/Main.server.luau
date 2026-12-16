--!strict
-- Plugin entry point: the agent access switch, pairing, and connection status.

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Clips = require("./src/Storage/Clips")
local Connection = require("./src/Network/Connection")
local Edit = require("./src/Editing/Edit")
local Handlers = require("./src/Handlers")
local Panel = require("./src/Panel")
local Live = require("./src/Preview/Live")
local LiveSelection = require("./src/Preview/LiveSelection")
local LiveText = require("./src/Preview/LiveText")
local Notes = require("./src/Storage/Notes")
local Saves = require("./src/Storage/Saves")
local Preview = require("./src/Preview/Preview")
local Proposals = require("./src/Storage/Proposals")
local Recording = require("./src/Editing/Recording")
local Settings = require("./src/Network/Settings")
local StudioView = require("./src/Preview/StudioView")

local PLUGIN_VERSION = require("./src/Version")
local DEFAULT_PORT = 47318
local CODE_ALPHABET = "ABCDEFGHJKMNPQRSTVWXYZ23456789"
-- Seconds a pairing code stays on the panel before a new one replaces it, so that a code
-- left showing, or seen long ago, can't be used later.
local CODE_LIFETIME = 15 * 60

-- Only the edit data model talks to the broker.
if not RunService:IsEdit() then
	return
end

local function newPairingCode(): string
	-- GUIDs are the only unpredictable source available to plugins.
	local hex = string.gsub(HttpService:GenerateGUID(false), "[^%x]", "")
	local code = ""
	for i = 1, 20, 2 do
		local byte = tonumber(string.sub(hex, i, i + 1), 16) :: number
		local index = byte % #CODE_ALPHABET + 1
		code ..= string.sub(CODE_ALPHABET, index, index)
	end
	return code
end

local toolbar = plugin:CreateToolbar("Keywright")
local button = toolbar:CreateButton("Keywright", "Show the Keywright panel", "")
local widget = plugin:CreateDockWidgetPluginGuiAsync(
	"KeywrightPanel",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 300, 240, 200, 120)
)
widget.Title = "Keywright"
button.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)

StudioView.bind(plugin)
local view = Panel.new(widget)
local showConnection = Panel.bindConnectionStatus(view.setStatus)
showConnection("stopped")

-- A test build carries one more module, which makes chosen edits fail on purpose so that
-- what Studio does then can be checked. The plugin as released has no such module. A
-- session from a test build says so in its version, and so does the panel.
local store: Settings.Store = {
	get = function(key: string): any
		return plugin:GetSetting(key)
	end,
	set = function(key: string, value: any)
		plugin:SetSetting(key, value)
	end,
	wait = function(seconds: number)
		task.wait(seconds)
	end,
	decode = function(text: string): any
		return HttpService:JSONDecode(text)
	end,
	encode = function(value: any): string
		return HttpService:JSONEncode(value)
	end,
}
local version = PLUGIN_VERSION
local fault = script.Parent:FindFirstChild("Fault")
if fault and fault:IsA("ModuleScript") then
	local Fault = require(fault) :: any
	Fault.install(Edit, Recording)
	store = Fault.settings(store)
	version ..= "+fault"
	view.addNotice("Test build: some edits fail on purpose.")
end
view.setVersion(`v{version}`)
local settings = Settings.new(store)

local sessionId = string.lower((string.gsub(HttpService:GenerateGUID(false), "[^%x]", "")))
local methods, registry, panel = Handlers.create()

local connection: any = nil

-- The id of a credential the broker said it no longer knows. That refusal comes before the
-- broker has proved itself, so anything holding the port could send it. So the stored
-- credential is kept, and only this session pairs again; a new pairing replaces it.
local refused: string? = nil
-- The connection's state, for the live view: whether an agent can be at work at all.
local connectionState = "stopped"

local start: () -> ()
function start()
	local port = settings.read(Settings.PORT)
	local stored = settings.credential()
	local credential = if stored and stored.id ~= refused then stored else nil
	local code = if credential then nil else newPairingCode()
	view.setPairing(code)
	view.setNote("")
	local paired = false
	-- The connection's latest state: a code is replaced only while it waits, unused.
	local latest = "connecting"
	local this: any = nil
	this = Connection.start({
		port = if type(port) == "number" then port else DEFAULT_PORT,
		session = {
			id = sessionId,
			placeName = game.Name,
			placeId = game.PlaceId,
			pluginVersion = version,
		},
		credential = credential,
		pairingCode = code,
		onRequest = Handlers.dispatcher(methods),
		beforeReply = Notes.attach,
		onCancel = function(reason: string)
			Preview.cancel(reason)
		end,
		onState = function(state, detail)
			latest = state
			connectionState = state
			showConnection(state, detail)
		end,
		onCredential = function(newCredential)
			view.setPairing(nil)
			if newCredential then
				paired = true
				-- The connection now uses this one: a later refusal is of this one.
				credential = newCredential
				if not settings.saveCredential(newCredential) then
					view.setNote("Paired for this session, but the credential could not be saved.")
				end
			else
				refused = if credential then credential.id else refused
				view.setNote("Pairing is needed again. Turn agent access off and on to get a new code.")
			end
		end,
	})
	connection = this
	if code then
		-- A code not used in time is replaced, on this connection only: one turned off,
		-- or already replaced, is left alone. Only while it waits to be registered: one
		-- being used at that moment, mid-pairing, is given time to finish.
		local function expire()
			if connection ~= this or paired then
				return
			end
			if latest ~= "unpaired" then
				task.delay(30, expire)
				return
			end
			this.stop()
			connection = nil
			start()
		end
		task.delay(CODE_LIFETIME, expire)
	end
end

-- A proposed replacement of a clip: shown on the panel, and settled only there. The oldest
-- one waiting is shown; the rest wait their turn. Below it, a line stays to say what was
-- last decided.
local shown: string? = nil
local stopped: string? = nil
-- The proposal on the card when an answer button was pressed (see the handlers below).
local pressed: string? = nil

local function showProposals()
	local waiting = Proposals.pending()
	local first = waiting[1]
	local next = if first then first.clipId else nil
	if next ~= shown then
		-- Another proposal on the card: a press begun on the last one decides nothing.
		pressed = nil
	end
	shown = next
	if first then
		local more = if #waiting > 1 then ` ({#waiting - 1} more waiting)` else ""
		local note = if stopped then `\n{stopped}` else ""
		if first.kind == "delete" then
			view.setProposal(
				`It would delete the saved clip "{first.name}" of the rig {first.source}. Nothing is deleted unless you choose it, and Undo (Ctrl+Z) puts it back.{more}{note}`,
				"delete"
			)
		else
			view.setProposal(
				`It would replace the clip "{first.source}" with its working copy "{first.name}". Nothing is replaced unless you choose it.{more}{note}`,
				"replace"
			)
		end
		-- A person has to see it to settle it.
		widget.Enabled = true
	else
		view.setProposal(nil)
	end
end
local stopProposals = Proposals.subscribe(function()
	stopped = nil
	showProposals()
end)
-- What became of the proposal just decided, in words that stay on the panel.
local function report(clipId: string)
	local settled = Proposals.get(clipId)
	if not settled or settled.status == "pending" then
		return
	end
	if settled.kind == "delete" then
		view.setOutcome(
			if settled.status == "approved"
				then `Deleted the saved clip "{settled.name}". Undo (Ctrl+Z) puts it back.`
				elseif settled.reason == Handlers.REJECTED_IN_STUDIO then `Kept the saved clip "{settled.name}".`
				else `The saved clip "{settled.name}" was not deleted: {settled.reason or "the proposal no longer applied."}`
		)
		return
	end
	view.setOutcome(
		if settled.status == "approved"
			then `Replaced the clip "{settled.source}" with "{settled.name}". Undo (Ctrl+Z) puts it back.`
			elseif settled.reason == Handlers.REJECTED_IN_STUDIO then `Kept the clip "{settled.source}" as it is.`
			else `The clip "{settled.source}" was not replaced: {settled.reason or "the proposal no longer applied."}`
	)
end
-- A click decides the proposal that was on the card when the button was pressed, and only
-- if it still is when the button is let go: the card can change in between, as when an
-- agent discards the working copy it was about, and the next proposal must not take the
-- decision meant for the last one.
view.approve.MouseButton1Down:Connect(function()
	pressed = shown
end)
view.reject.MouseButton1Down:Connect(function()
	pressed = shown
end)
view.approve.MouseButton1Click:Connect(function()
	local deciding = shown
	if deciding and deciding == pressed then
		stopped = panel.decide(deciding, true)
		report(deciding)
		showProposals()
	end
	pressed = nil
end)
view.reject.MouseButton1Click:Connect(function()
	local deciding = shown
	if deciding and deciding == pressed then
		panel.decide(deciding, false)
		report(deciding)
	end
	pressed = nil
end)

-- Whether access is on is remembered for this place, so that reloading the plugin or
-- reopening the place does not turn it off. A place that has never been saved to Roblox
-- cannot be told from any other such place, so for it access is off every time.
local function remember(on: boolean)
	if settings.rememberAccess(game.PlaceId, on) then
		return
	end
	if on then
		view.setNote("Agent access is on, but could not be remembered for this place.")
	else
		-- Access is off for now either way. Not saying so would let it come back unseen.
		view.setNote(
			"Agent access is off, but Studio did not save that, so it may turn on again the next time this place opens. Turn it on and off again to retry."
		)
	end
end

view.toggle.MouseButton1Click:Connect(function()
	if connection then
		connection.stop()
		connection = nil
		connectionState = "stopped"
		-- A preview in progress gives up its screenshot.
		Preview.cancel("agent access was turned off")
		StudioView.clear()
		view.setPairing(nil)
		view.setNote("")
		view.setAccess(false)
		remember(false)
	else
		view.setAccess(true)
		start()
		remember(true)
	end
end)

if settings.accessOn(game.PlaceId) then
	-- A person turned access on for this place earlier and has not turned it off.
	view.setAccess(true)
	start()
end

-- The live view: what it shows, in a line on the panel.
local function describeLive(state: Live.Status): string
	if state.problem then
		return `The live view stopped: {state.problem}.`
	elseif not state.clip then
		return "Waiting for an agent to open or change a clip."
	end
	return ""
end
-- Where the live view plays: in the panel unless the person chose beside the rig.
local liveBeside = false
-- The working copy playing, its timeline as last drawn, and the speed chosen.
local liveClipId: string? = nil
local liveTimeline = ""
local liveSpeed = 1
-- Whether the live view loops; it plays once otherwise. Kept while the view is off.
local liveLooping = false
-- Whether the agent is still at work on what plays, and what its last edit did: checked a
-- few times a second while the live view is on.
local liveWatching = 0
local function watchAgent()
	liveWatching += 1
	local mine = liveWatching
	while Live.running() and liveWatching == mine do
		local working = if liveClipId then Clips.find(liveClipId) else nil
		if working and working.savedRevision and working.savedAs then
			-- A save undone in Studio leaves no clip of that name: not saved after all.
			local model = registry.models[working.rigId]
			local container = if model then Saves.container(model, ServerStorage) else nil
			if not (container and container:FindFirstChild(working.savedAs :: string)) then
				working.savedRevision = nil
			end
		end
		if working then
			local state, title, detail = LiveText.agentState(working, os.clock(), connectionState == "ready")
			view.setLiveAgent(state, `{title} · {working.instance.Name} · {Clips.revisionOf(working)}`, detail)
			local edited = working.lastEdit
			if edited then
				view.setLiveEdit(LiveText.editLine(edited, os.clock()), os.clock() - edited.at < 3)
			else
				view.setLiveEdit("", false)
			end
		else
			view.setLiveAgent("idle", "Nothing playing yet", "The live view plays the clip an agent opens or changes.")
			view.setLiveEdit("", false)
		end
		task.wait(0.25)
	end
end
local selection = LiveSelection.new()
view.onLiveSelect(selection.selectClip)
local function chooseLive(): Clips.Working?
	local choices = Clips.liveChoices(registry.models)
	local id, chosen = selection.resolve(choices)
	view.setLiveTabs(choices, chosen)
	return if id then Clips.find(id) else nil
end

local function startLive()
	view.setLive(true, "Starting.")
	view.setLiveShown(true, liveBeside)
	liveSpeed = 1
	view.setLivePaused(false)
	view.setLiveSpeed(1)
	view.setLiveLooping(liveLooping)
	Live.start(
		registry.models,
		chooseLive,
		function(state: Live.Status)
			local draft = selection.show(state.clipId, view.liveNoteBox.Text)
			if draft ~= nil then
				view.liveNoteBox.Text = draft
				view.setLiveNoteOutcome(LiveText.pendingNotes(if state.clipId then Notes.count(state.clipId) else 0))
			end
			liveClipId = state.clipId
			view.setLive(true, describeLive(state))
			-- The bar's ticks, drawn again only when the clip or its keys changed.
			if state.duration and state.keyTimes then
				local timeline = `{state.clipId}|{state.revision}|{state.duration}`
				if timeline ~= liveTimeline then
					liveTimeline = timeline
					view.setLiveTimeline(state.duration, state.keyTimes)
				end
			else
				if liveTimeline ~= "" then
					liveTimeline = ""
					view.setLiveTimeline(0, {})
				end
				-- A discarded track can advance once more before playback releases it.
				view.setLiveClock("", 0)
			end
		end,
		if liveBeside then nil else view.liveViewport,
		function(time: number, duration: number)
			-- It stops by itself at the end of a clip played once.
			view.setLivePaused(Live.paused())
			view.setLiveClock(
				LiveText.clock(time, duration, liveSpeed, Live.paused()),
				if duration > 0 then time / duration else 0
			)
		end,
		liveLooping
	)
	task.spawn(watchAgent)
end
view.livePause.MouseButton1Click:Connect(function()
	Live.setPaused(not Live.paused())
	view.setLivePaused(Live.paused())
end)
view.liveLoop.MouseButton1Click:Connect(function()
	liveLooping = not liveLooping
	Live.setLooping(liveLooping)
	view.setLiveLooping(liveLooping)
end)
-- One button steps through the speeds: full, half, a quarter, and back.
view.liveSpeed.MouseButton1Click:Connect(function()
	liveSpeed = if liveSpeed == 1 then 0.5 elseif liveSpeed == 0.5 then 0.25 else 1
	Live.setSpeed(liveSpeed)
	view.setLiveSpeed(liveSpeed)
end)
view.onLiveScrub(function(share: number)
	local _, duration = Live.position()
	if duration then
		Live.seek(share * duration)
		view.setLivePaused(true)
	end
end)
-- The note follows the clip that was playing when Send was pressed.
view.liveSend.MouseButton1Click:Connect(function()
	local shownId, shownRevision = Live.showing()
	local working = if shownId then Clips.find(shownId) else nil
	local time = Live.position()
	if not working or not time or not shownRevision then
		view.setLiveNoteOutcome("Nothing is playing to write a note about.")
		return
	end
	local kept = Notes.add({
		clip_id = working.id,
		clip = working.instance.Name,
		revision = shownRevision,
		time = time,
		text = view.liveNoteBox.Text,
	})
	if not kept then
		view.setLiveNoteOutcome("Write the note first.")
		return
	end
	view.liveNoteBox.Text = ""
	view.setLiveNoteOutcome(LiveText.pendingNotes(Notes.count(kept.clip_id), kept.time))
end)
local stopNoting = Notes.onTaken(function(clipId: string, count: number)
	if clipId == liveClipId then
		view.setLiveNoteOutcome(if count == 1 then "Note delivered." else `{count} notes delivered.`)
	end
end)
view.live.MouseButton1Click:Connect(function()
	if Live.running() then
		Live.stop()
		view.setLiveShown(false, liveBeside)
		view.setLive(false, "Watch the clip an agent is working on, as it changes.")
	else
		startLive()
	end
end)
view.liveSide.MouseButton1Click:Connect(function()
	Live.view("side")
	view.setLiveCamera("side")
end)
view.liveFront.MouseButton1Click:Connect(function()
	Live.view("front")
	view.setLiveCamera("front")
end)
view.liveThreeQuarter.MouseButton1Click:Connect(function()
	Live.view("three_quarter")
	view.setLiveCamera("three_quarter")
end)
view.liveBeside.MouseButton1Click:Connect(function()
	liveBeside = not liveBeside
	if Live.running() then
		Live.stop()
		startLive()
	else
		view.setLiveShown(false, liveBeside)
	end
end)

-- An undo or redo can change a working copy's keys without any event on the clip: after
-- each one, the working copies are checked against what their revisions say they hold.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local historyWatchers = {}
for _, event in { ChangeHistoryService.OnUndo, ChangeHistoryService.OnRedo } do
	table.insert(
		historyWatchers,
		event:Connect(function()
			task.defer(Clips.noticeHistory)
		end)
	)
end

plugin.Unloading:Connect(function()
	StudioView.clear()
	-- The live view's copy must not be left in the place.
	Live.stop()
	stopNoting()
	for _, watcher in historyWatchers do
		watcher:Disconnect()
	end
	stopProposals()
	view.destroy()
	-- An undo recording still open now would never be finished, and Studio would refuse
	-- every later one.
	pcall(Recording.abandon)
	if connection then
		connection.stop()
	end
	-- A preview interrupted by the unload must not leave its clone in the place.
	Preview.sweep()
end)
