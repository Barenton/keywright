--!strict

-- The plugin's panel: what it shows and how it is laid out. What the panel does, and when,
-- is decided in Main; this only draws it.
--
-- The panel can be docked anywhere in Studio, so it may be a narrow column beside the
-- Explorer, a wide strip under the viewport, or a small floating window. Things that can
-- sit side by side do so while they fit, sharing out the width between them, and go one
-- above the other when they do not: Studio's flex layout decides, at every width, so no
-- width leaves a gap beside them. Text wraps rather than being cut off, the whole panel
-- scrolls when it is taller than its window, and on a wide panel everything stops at a
-- width that still reads as lines. Its colours are Studio's own, and follow Studio when
-- the theme is changed.

local Access = require("@self/Access")
local LiveView = require("@self/LiveView")
local Style = require("@self/Style")
local Widgets = require("@self/Widgets")

local Panel = {}

export type Tone = Access.Tone

export type View = {
	toggle: TextButton,
	-- Shows or hides the live view, and the line under its title.
	live: TextButton,
	setLiveTabs: (choices: { { id: string, name: string, changedAt: number } }, chosen: string?) -> (),
	onLiveSelect: (handler: (id: string?) -> ()) -> (),
	setLive: (on: boolean, text: string) -> (),
	-- Where the live view plays in the panel, and its set camera views.
	liveViewport: ViewportFrame,
	liveSide: TextButton,
	liveFront: TextButton,
	liveThreeQuarter: TextButton,
	-- Marks the set view chosen, or none once the person turns the view by hand.
	setLiveCamera: (name: string?) -> (),
	-- Switches between the panel and beside the rig.
	liveBeside: TextButton,
	-- Shows the live view's parts, or hides them; and which place it plays in.
	setLiveShown: (shown: boolean, beside: boolean) -> (),
	-- Whether the agent is at work on the clip playing, has left a draft, or saved it: the
	-- state, a short title and a line on what it means.
	setLiveAgent: (state: string, title: string, detail: string) -> (),
	-- The line about the last edit; fresh while it has only just happened.
	setLiveEdit: (words: string, fresh: boolean) -> (),
	-- Playback: pause or play, the speed, where the playhead is, the clip's keys.
	livePause: TextButton,
	-- Plays once and stops, or loops while on.
	liveLoop: TextButton,
	setLiveLooping: (on: boolean) -> (),
	liveSpeed: TextButton,
	setLivePaused: (paused: boolean) -> (),
	setLiveSpeed: (speed: number) -> (),
	setLiveClock: (words: string, share: number) -> (),
	setLiveTimeline: (duration: number, keyTimes: { number }) -> (),
	-- Called with how far along the bar the person pressed or dragged, from 0 to 1.
	onLiveScrub: (handler: (share: number) -> ()) -> (),
	-- A note to the agent about the moment showing.
	liveNoteBox: TextBox,
	liveSend: TextButton,
	setLiveNoteOutcome: (words: string) -> (),
	approve: TextButton,
	reject: TextButton,
	setAccess: (on: boolean) -> (),
	setStatus: (text: string, tone: Tone) -> (),
	-- The pairing code to show, or nil to hide pairing.
	setPairing: (code: string?) -> (),
	setNote: (text: string) -> (),
	setProposal: (text: string?, kind: ("replace" | "delete")?) -> (),
	setOutcome: (text: string) -> (),
	addNotice: (text: string) -> (),
	setVersion: (text: string) -> (),
	destroy: () -> (),
}

-- What the panel says about the connection in each of its states, and the colour of the
-- dot beside it.
function Panel.describe(state: string, detail: string?): (string, Tone)
	if state == "ready" then
		return "Connected to the broker.", "ready"
	elseif state == "connecting" or state == "disconnected" then
		return "Not connected. Waiting for your agent to use Keywright.", "off"
	elseif state == "unpaired" then
		return if detail then "Waiting for the pairing code to be registered." else "Not paired with the broker.",
			"busy"
	elseif state == "foreign" then
		return "Another program is using the broker port. Nothing was sent to it.", "problem"
	elseif state == "denied" and detail == "plugin_older" then
		return 'This plugin is older than the Keywright adapter, and the two cannot work together. Update the plugin: run "npx -y keywright@latest update", or with the files from the latest release, "node keywright.mjs install-plugin" (in a source checkout, "npm run install:plugin").',
			"problem"
	elseif state == "denied" and detail == "adapter_older" then
		return "The Keywright adapter is older than this plugin, and the two cannot work together. Update the adapter: reconnect it in your AI app if it runs through npx, or download keywright.mjs from the latest release (in a source checkout, git pull, npm install and npm run build), then reconnect it.",
			"problem"
	elseif state == "denied" then
		return `The broker refused the connection ({detail or "unknown"}).`, "problem"
	elseif state == "stopped" then
		return "Agent access is off.", "off"
	end
	return "Connection status unavailable.", "problem"
end

function Panel.bindConnectionStatus(setStatus: (string, Tone) -> ()): (string, string?) -> ()
	local lastState = "stopped"
	local lastText: string? = nil
	return function(state: string, detail: string?)
		-- A background dial has no new information. Keep the pairing prompt or
		-- last result visible until the broker answers or the attempt fails.
		if state == "connecting" and lastState ~= "stopped" and lastState ~= "ready" then
			return
		end
		lastState = state
		local text: string, tone: Tone = Panel.describe(state, detail)
		if text ~= lastText then
			lastText = text
			setStatus(text, tone)
		end
	end
end

function Panel.new(widget: DockWidgetPluginGui): View
	local ui = Widgets.new()
	local access = Access.new(ui)
	local live = LiveView.new(ui)
	-- Anything else to know about pairing, or about remembering access for this place.
	local note = ui.text(50)
	-- Lines that stay, such as that this is a test build.
	local notices = 60
	-- At the bottom, which release this is: the first thing to know when the plugin and
	-- the adapter may not match.
	local version = ui.text(1000, nil, Style.SMALL_TEXT_SIZE)
	ui.painted(function()
		version.TextColor3 = Style.color(Enum.StudioStyleGuideColor.DimmedText)
	end)

	ui.mount(widget)
	return {
		toggle = access.toggle,
		approve = access.approve,
		reject = access.reject,
		setAccess = access.setAccess,
		setStatus = access.setStatus,
		setPairing = access.setPairing,
		setProposal = access.setProposal,
		setOutcome = access.setOutcome,

		live = live.live,
		setLiveTabs = live.tabs.update,
		onLiveSelect = live.tabs.onSelect,
		liveBeside = live.liveBeside,
		setLive = live.setLive,
		setLiveShown = live.setLiveShown,
		setLiveAgent = live.setLiveAgent,
		setLiveEdit = live.setLiveEdit,
		liveNoteBox = live.liveNoteBox,
		liveSend = live.liveSend,
		setLiveNoteOutcome = live.setLiveNoteOutcome,

		liveViewport = live.viewport.frame,
		liveSide = live.viewport.side,
		liveFront = live.viewport.front,
		liveThreeQuarter = live.viewport.threeQuarter,
		setLiveCamera = live.viewport.setCamera,

		livePause = live.playback.livePause,
		liveLoop = live.playback.liveLoop,
		liveSpeed = live.playback.liveSpeed,
		setLiveLooping = live.playback.setLiveLooping,
		setLivePaused = live.playback.setLivePaused,
		setLiveSpeed = live.playback.setLiveSpeed,
		setLiveClock = live.playback.setLiveClock,
		setLiveTimeline = live.playback.setLiveTimeline,
		onLiveScrub = live.playback.onLiveScrub,

		setNote = function(words: string)
			Style.say(note, words)
		end,
		addNotice = function(words: string)
			notices += 1
			Style.say(ui.text(notices), words)
		end,
		setVersion = function(words: string)
			Style.say(version, words)
		end,
		destroy = ui.destroy,
	}
end

return Panel
