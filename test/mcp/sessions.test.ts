import assert from "node:assert/strict";
import { test } from "node:test";
import { NO_SESSIONS_HINT, SERVER_INSTRUCTIONS, SESSIONS_SETTLE_MS, settledSessions } from "../../src/mcp/adapter.js";

// A stand-in for the broker's connection: its age and sessions as the test sets them.
function brokerAt(uptimeMs: number | undefined, sessionsAt: (call: number) => Array<{ id: string }>) {
	let calls = 0;
	const started = Date.now();
	return {
		get calls() {
			return calls;
		},
		request: async (method: string) => {
			assert.equal(method, "broker.sessions");
			calls += 1;
			return { sessions: sessionsAt(calls), ...(uptimeMs === undefined ? {} : { uptimeMs: uptimeMs + (Date.now() - started) }) };
		},
	};
}
const window = { id: "d".repeat(16) };

test("on a broker just started, a Studio window that connects moments later is waited for", async () => {
	const broker = brokerAt(0, (call) => (call >= 3 ? [window] : []));
	const started = Date.now();
	const sessions = await settledSessions(broker as never, 2000);
	assert.deepEqual(sessions, [window]);
	assert.ok(Date.now() - started < 1500, "it answers as soon as the window is there");
});

test("on a broker just started with no Studio window, it waits out the plugins' retry, then answers", async () => {
	const broker = brokerAt(0, () => []);
	const started = Date.now();
	assert.deepEqual(await settledSessions(broker as never, 600), []);
	assert.ok(Date.now() - started >= 550, String(Date.now() - started));
	assert.ok(broker.calls > 1);
});

test("on a broker that has run a while, or one too old to say its age, it answers at once", async () => {
	for (const uptime of [SESSIONS_SETTLE_MS + 1, undefined]) {
		const broker = brokerAt(uptime, () => []);
		const started = Date.now();
		assert.deepEqual(await settledSessions(broker as never), []);
		assert.ok(Date.now() - started < 100);
		assert.equal(broker.calls, 1);
	}
});

test("an empty list says what it means and what to do", () => {
	assert.match(NO_SESSIONS_HINT, /agent access/);
	assert.match(NO_SESSIONS_HINT, /again in about 10 seconds/);
	assert.match(NO_SESSIONS_HINT, /pair_studio/);
});

test("an empty list tells the agent to wait for the person, not to animate another way", () => {
	assert.match(NO_SESSIONS_HINT, /wait for their answer/);
	assert.match(NO_SESSIONS_HINT, /Until they say no, do not make the animation another way/);
	assert.match(SERVER_INSTRUCTIONS, /no Studio window[^.]*wait for their answer/);
});
