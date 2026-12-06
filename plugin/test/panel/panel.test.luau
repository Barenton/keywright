--!strict
-- Offline tests for the panel. Run with: lune run plugin/test/panel/panel.test.luau
--
-- Real here: what the panel says about each state of the connection. Not tested here: how
-- it looks and is laid out in Studio, at each size, which needs a person to look at it.

local process = require("@lune/process")

local Panel = require("../../src/Panel")

local failures = 0
local count = 0

local function check(name: string, condition: any, detail: any?)
	count += 1
	if not condition then
		failures += 1
		print(`FAIL {name}{if detail ~= nil then ": " .. tostring(detail) else ""}`)
	end
end

-- Every state the connection reports has words and a colour of its own.
local states = {
	{ "ready", nil, "ready" },
	{ "unpaired", nil, "busy" },
	{ "unpaired", "pairing", "busy" },
	{ "foreign", nil, "problem" },
	{ "denied", "plugin_older", "problem" },
	{ "denied", "adapter_older", "problem" },
	{ "denied", "credential", "problem" },
	{ "disconnected", nil, "off" },
	{ "stopped", nil, "off" },
}
local said: { [string]: boolean } = {}
for _, case in states do
	local state, detail, tone = case[1], case[2], case[3]
	local text, given = Panel.describe(state, detail)
	local name = `{state}{if detail then "/" .. detail else ""}`
	check(`{name} has words`, #text > 0)
	check(`{name} has the colour it should`, given == tone, given)
	said[text] = true
end
check(
	"an older plugin is told how to update",
	string.find((Panel.describe("denied", "plugin_older")), "install:plugin", 1, true)
)
check("a refusal names its reason", string.find((Panel.describe("denied", "credential")), "credential", 1, true))
local distinct = 0
for _ in said do
	distinct += 1
end
check("each state is told apart from the others", distinct == #states, distinct)

local waiting = Panel.describe("disconnected")
check("waiting explains how to connect", waiting == "Not connected. Waiting for your agent to use Keywright.")

local messages: { string } = {}
local show = Panel.bindConnectionStatus(function(text: string)
	table.insert(messages, text)
end)
show("stopped")
show("connecting")
show("disconnected", "connection refused")
show("connecting")
show("disconnected", "handshake timed out")
check("access turns on and retries quietly", #messages == 2 and messages[2] == waiting)

show("unpaired", "waiting for the pairing code to be registered")
show("connecting")
show("unpaired", "waiting for the pairing code to be registered")
check(
	"a pairing prompt stays up between probes",
	#messages == 3 and messages[3] == Panel.describe("unpaired", "pairing")
)
show("denied", "plugin_older")
show("connecting")
check(
	"the update instructions stay up on retry",
	#messages == 4 and messages[4] == Panel.describe("denied", "plugin_older")
)
show("denied", "adapter_older")
check(
	"a different refusal updates the instructions",
	#messages == 5 and messages[5] == Panel.describe("denied", "adapter_older")
)
show("foreign")
show("connecting")
check("the port warning stays up on retry", #messages == 6 and messages[6] == Panel.describe("foreign"))

show("ready")
show("disconnected", "connection closed")
show("connecting")
show("ready")
show("stopped")
check(
	"a lost session can reconnect and access can turn off",
	#messages == 10
		and messages[7] == Panel.describe("ready")
		and messages[8] == waiting
		and messages[9] == Panel.describe("ready")
		and messages[10] == Panel.describe("stopped")
)

print(`panel: {count - failures}/{count} checks passed`)
if failures > 0 then
	process.exit(1)
end
