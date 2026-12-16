import assert from "node:assert/strict";
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { after, before, describe, test } from "node:test";
import { fileURLToPath } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { Broker } from "../../src/broker/broker.js";
import { connectAdapter } from "../../src/broker/client.js";
import { loadOrCreateSecret } from "../../src/broker/state.js";
import { versionCheck } from "../../src/mcp/adapter.js";
import { VERSION } from "../../src/version.js";
import { CLI_PATH, FakePlugin, freePort, PluginError, tempHome } from "../helpers.js";

const SESSION = "d".repeat(16);
// A 1x1 PNG.
const PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=";

type Content = Array<{ type: string; text?: string; data?: string; mimeType?: string }>;

describe("MCP adapter over stdio", () => {
	const temp = tempHome();
	let broker: Broker;
	let plugin: FakePlugin;
	let mcp: Client;
	let revision = 7;
	let bigRevision = 3;
	let port = 0;

	before(async () => {
		port = await freePort();
		broker = new Broker({ home: temp.home, port });
		await broker.start();
		const admin = await connectAdapter(port, loadOrCreateSecret(temp.home));
		await admin.request("broker.pair_register", { code: "ADAPTERTEST" });
		admin.close();
		plugin = await FakePlugin.pair(port, "ADAPTERTEST", SESSION, async (method, params) => {
			const input = params as Record<string, unknown>;
			if (method === "get_workspace") {
				// A plugin that volunteers an image where none belongs.
				return { rigs: [{ rig_id: "rig_1", name: "Dummy" }], capture_available: true, images: [{ png_base64: PNG }] };
			}
			if (method === "edit_animation") {
				if (input.expected_revision !== `r${revision}`) {
					throw new PluginError({
						code: "REVISION_CONFLICT",
						message: `Expected ${String(input.expected_revision)}, clip is at r${revision}.`,
						hint: "Read the clip again and retry.",
					});
				}
				revision += 1;
				// Studio writes an empty table as an empty list, as for counts that found nothing.
				if (input.validate === true) return { revision: `r${revision}`, changed: { poses: 1 }, validation: { valid: true, counts: [], issues: [] } };
				return { revision: `r${revision}`, changed: { poses: 1 } };
			}
			if (method === "open_animation" && input.rig_id === "rig_leaky") {
				// A plugin that tries to pass an image along in the text of an error.
				throw new PluginError({ code: "UNSUPPORTED_RIG", message: `see ${PNG}`, hint: `data:image/png;base64,${PNG}` });
			}
			if (method === "open_animation") {
				return { clip_id: "clip_42", revision: `r${revision}` };
			}
			if (method === "read_animation" && input.clip_id === "clip_big") {
				// A clip of 900 poses, returned a page at a time as the plugin does.
				const offset = Number(input.offset ?? 0);
				const poses = Array.from({ length: Math.min(Number(input.limit ?? 400), 900 - offset) }, (_, index) => ({
					joint: "Head",
					time: (offset + index) / 10,
					position: [0, 0, 0],
					rotation: [0, offset + index, 0],
					easing_style: "Linear",
					easing_direction: "In",
				}));
				const summary = input.poses_only === true ? {} : { name: "Big", keyframe_times: [0, 1], markers: [] };
				return { ...summary, clip_id: "clip_big", revision: `r${bigRevision}`, poses, poses_total: 900 };
			}
			if (method === "discard_animation" && input.clip_id === "clip_noted") {
				return { discarded: { clip_id: "clip_noted" }, notes_from_person: [{ clip_id: "clip_noted", clip: "Wave", revision: "r3", time: 1.25, text: "the arm is stiff here" }] };
			}
			if (method === "validate_animation") {
				// Studio writes an empty set of counts as an empty list.
				return { valid: true, errors: 0, warnings: 0, counts: [], issues: [], thresholds: input.thresholds ?? null };
			}
			if (method === "preview_animation") {
				// This plugin always sends an image, asked or not, so the relay's checks are what is tested.
				// "clip_slow" takes long enough for the caller to give up on it.
				if (input.clip_id === "clip_slow") await new Promise((resolve) => setTimeout(resolve, 400));
				// For "clip_cut" the image is cut off at the end, and reported with the size it then has.
				const whole = Buffer.from(PNG, "base64");
				const data = input.clip_id === "clip_cut" ? whole.subarray(0, whole.length - 12) : whole;
				const capture = { status: "ok", format: "png", width: 1, height: 1, bytes: data.length };
				// A pose is included when a picture was asked for: two boxes, one for each side.
				const pose = {
					parts: [
						{ name: "LeftHand", size: [1, 1, 1], cframe: [-3, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1] },
						{ name: "RightHand", size: [1, 1, 1], cframe: [3, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1] },
					],
				};
				return {
					clip_id: input.clip_id,
					time: input.time,
					capture,
					images: [{ png_base64: data.toString("base64") }],
					// As Studio encodes an empty table.
					joints: [],
					...(input.render === true ? { pose } : {}),
					// Each tracked part, as the plugin places it: the head above, a hand in front.
					...(Array.isArray(input.track)
						? { parts: Object.fromEntries(input.track.map((name) => [name, { position: name === "Head" ? [0, 2, 0] : [1, 1, -1.5] }])) }
						: {}),
				};
			}
			return { method, params };
		});

		mcp = new Client({ name: "adapter-test", version: "0" });
		await mcp.connect(
			new StdioClientTransport({
				command: process.execPath,
				args: [CLI_PATH],
				env: { ...process.env, KEYWRIGHT_HOME: temp.home, KEYWRIGHT_PORT: String(port) } as Record<string, string>,
			}),
		);
	});

	after(async () => {
		await mcp.close();
		plugin.close();
		await broker.stop();
		temp.cleanup();
	});

	const callTool = async (name: string, args: Record<string, unknown>) => {
		const result = await mcp.callTool({ name, arguments: args });
		const content = result.content as Content;
		return { isError: result.isError === true, content, json: JSON.parse(content[0]?.text ?? "null") as Record<string, any> };
	};

	test("tells the app how to work with Keywright when it connects", () => {
		const instructions = mcp.getInstructions() ?? "";
		assert.match(instructions, /pose strip/);
		assert.match(instructions, /Passing it is necessary, not enough/);
		// Every tool it names is one the adapter offers.
		for (const name of instructions.match(/\b[a-z]+_[a-z_]+\b/g) ?? []) {
			if (name.endsWith("_animation") || name.startsWith("get_") || name.startsWith("inspect_") || name.startsWith("pair_")) {
				assert.ok(["get_workspace", "get_guide", "install_plugin", "pair_studio", "inspect_rig", "open_animation", "read_animation", "edit_animation", "validate_animation", "save_animation", "discard_animation", "delete_saved_clip", "preview_animation", "scan_transition"].includes(name), name);
			}
		}
	});

	test("lists the tools with input schemas", async () => {
		const { tools } = await mcp.listTools();
		assert.deepEqual(
			tools.map((tool) => tool.name).sort(),
			["delete_saved_clip", "discard_animation", "edit_animation", "get_guide", "get_workspace", "inspect_rig", "install_plugin", "open_animation", "pair_studio", "preview_animation", "read_animation", "save_animation", "scan_transition", "validate_animation"],
		);
		// A picture and a save are both asked for through documented inputs.
		const properties = (name: string) => Object.keys((tools.find((tool) => tool.name === name)?.inputSchema.properties ?? {}) as object);
		assert.ok(["render", "views", "render_size", "check_placement", "times", "track", "compare_with", "samples", "sample_from", "sample_to", "style", "measure", "onion", "compare_times"].every((key) => properties("preview_animation").includes(key)));
		assert.deepEqual(properties("save_animation").sort(), ["clip_id", "expected_revision", "name", "replace_source", "studio_session"]);
		// An edit can be checked in the same call.
		assert.deepEqual(properties("edit_animation").sort(), ["clip_id", "expected_revision", "operations", "studio_session", "validate"]);
		// No tool approves a replacement: that is for a person in Studio.
		assert.equal(tools.some((tool) => /approve|decide|accept/.test(tool.name)), false);
		for (const tool of tools) assert.equal(tool.inputSchema.type, "object");
	});

	test("scan_transition routes a frame range to one Studio window and rejects invalid limits", async () => {
		const params = { clip_id: "clip_1", into: "saved:Run", fade: 0.1, match_phase: true, compact: true, frame_from: 1, frame_to: 15, floor_studs: 0.08 };
		const args = { studio_session: SESSION, ...params };
		const scan = await callTool("scan_transition", args);
		assert.equal(scan.isError, false);
		assert.equal(scan.json.method, "scan_transition");
		assert.deepEqual(scan.json.params, params);
		const handoff = { clip_id: "clip_1", into: "saved:Idle", fade: 0, handoff: true };
		assert.deepEqual((await callTool("scan_transition", { studio_session: SESSION, ...handoff })).json.params, handoff);
		const speeds = { outgoing_speed: 1.25, incoming_speed: 0.6 };
		const moving = { ...params, ...speeds, movement_speed: 3.33, movement_speed_to: 8.7, slide_studs: 0.05 };
		assert.deepEqual((await callTool("scan_transition", { studio_session: SESSION, ...moving })).json.params, moving);
		const stop = { ...moving, into: "saved:Stop", support_foot: "LeftFoot", movement_speed_to: 0, fade_search_frames: 2 };
		assert.deepEqual((await callTool("scan_transition", { studio_session: SESSION, ...stop })).json.params, stop);
		const landing = { ...stop, support_by_frame: 3, samples_per_frame: 4 };
		assert.deepEqual((await callTool("scan_transition", { studio_session: SESSION, ...landing })).json.params, landing);
		const search = { ...moving, entry_search_frames: 2 };
		assert.deepEqual((await callTool("scan_transition", { studio_session: SESSION, ...search })).json.params, search);
		for (const timing of [{ ...search, fade_search_frames: 5 }, { ...moving, match_phase: false, from: 0.3, fade_search_frames: 1 }]) {
			assert.deepEqual((await callTool("scan_transition", { studio_session: SESSION, ...timing })).json.params, timing);
		}
		const interrupt = { clip: "saved:Run", at: 0.3, fade: 0.1, ...speeds };
		const replay = { studio_session: SESSION, clip_id: "clip_1", interrupt, times: [0, 0.05, 0.1] };
		await callTool("preview_animation", replay);
		assert.deepEqual((plugin.received.at(-1)?.params as { interrupt: unknown }).interrupt, interrupt);
		const before = plugin.received.length;
		for (const support_by_frame of [-1, 0.5, true]) {
			assert.equal((await mcp.callTool({ name: "scan_transition", arguments: { studio_session: SESSION, ...stop, support_by_frame } })).isError, true);
		}
		for (const samples_per_frame of [0, 1.5, 5, false]) {
			assert.equal((await mcp.callTool({ name: "scan_transition", arguments: { studio_session: SESSION, ...stop, samples_per_frame } })).isError, true);
		}
		for (const entry_search_frames of [0, -1, 1.5, 8, true]) {
			assert.equal((await mcp.callTool({ name: "scan_transition", arguments: { studio_session: SESSION, ...search, entry_search_frames } })).isError, true);
		}
		for (const fade_search_frames of [0, -1, 1.5, 6, true]) {
			assert.equal((await mcp.callTool({ name: "scan_transition", arguments: { studio_session: SESSION, ...search, fade_search_frames } })).isError, true);
		}
		for (const bad of [{ outgoing_speed: 0 }, { incoming_speed: -1 }]) {
			assert.equal((await mcp.callTool({ name: "preview_animation", arguments: { ...replay, interrupt: { ...interrupt, ...bad } } })).isError, true);
			assert.equal((await mcp.callTool({ name: "scan_transition", arguments: { ...args, ...bad } })).isError, true);
		}
		for (const bad of [{ support_foot: "LeftHand" }, { movement_speed: -1 }, { movement_speed_to: -1 }, { slide_studs: 0 }]) {
			assert.equal((await mcp.callTool({ name: "scan_transition", arguments: { ...args, ...bad } })).isError, true);
		}
		for (const bad of [{ handoff: 1 }, { compact: 1 }, { fade: -1 }, { fade: 3 }, { frame_from: 1.5 }, { frame_to: -1 }, { floor_studs: 0 }, { into: "" }]) {
			assert.equal((await mcp.callTool({ name: "scan_transition", arguments: { ...args, ...bad } })).isError, true);
		}
		assert.equal(plugin.received.length, before);
	});

	test("the guide is served by topic, and the first opened clip points to it", async () => {
		const workflow = await mcp.callTool({ name: "get_guide", arguments: {} });
		assert.match((workflow.content as Array<{ text: string }>)[0]?.text ?? "", /^# Animating with Keywright/);
		const moves = await mcp.callTool({ name: "get_guide", arguments: { topic: "moves" } });
		assert.match((moves.content as Array<{ text: string }>)[0]?.text ?? "", /## Run cycle/);
		const run = await mcp.callTool({ name: "get_guide", arguments: { topic: "moves", section: "run" } });
		const runText = (run.content as Array<{ text: string }>)[0]?.text ?? "";
		assert.match(runText, /^## Run cycle/);
		assert.equal(runText.includes("## Walk cycle"), false, "that section alone");
		const missing = await mcp.callTool({ name: "get_guide", arguments: { topic: "moves", section: "Backflip" } });
		assert.equal(missing.isError, true);
		assert.match((missing.content as Array<{ text: string }>)[0]?.text ?? "", /Run cycle/, "the sections there are are named");
		const first = await callTool("open_animation", { studio_session: SESSION, rig_id: "rig_1" });
		assert.match(first.json.guide.essentials, /Plan first/);
		assert.match(first.json.guide.more, /get_guide has the full guide/);
		const second = await callTool("open_animation", { studio_session: SESSION, rig_id: "rig_1" });
		assert.equal(second.json.guide, undefined, "once a session");
		assert.equal(first.json.example, undefined);
	});

	test("the first blank curve clip gives a complete edit and two previews for that copy", async () => {
		const args = { studio_session: SESSION, rig_id: "rig_1", format: "curves" };
		assert.equal((await callTool("open_animation", { ...args, rig_id: "rig_leaky" })).isError, true);
		assert.equal((await callTool("open_animation", { ...args, source: "saved:Walk" })).json.example, undefined);
		const { example, clip_id, revision: opened } = (await callTool("open_animation", args)).json;
		assert.equal((await callTool("open_animation", args)).json.example, undefined);
		assert.equal(example.edit_animation.studio_session, SESSION);
		assert.equal(example.edit_animation.clip_id, clip_id);
		const { expected_revision, ...missing } = example.edit_animation;
		assert.equal(expected_revision, opened);
		const before = plugin.received.length;
		const incomplete = await mcp.callTool({ name: "edit_animation", arguments: missing });
		assert.equal(incomplete.isError, true);
		assert.equal(plugin.received.length, before);
		const edit = await callTool("edit_animation", example.edit_animation);
		assert.equal(edit.isError, false);
		assert.notEqual(edit.json.revision, opened);
		const stale = await callTool("edit_animation", example.edit_animation);
		assert.equal(stale.isError, true);
		assert.equal(stale.json.error.code, "REVISION_CONFLICT");
		assert.equal(`r${revision}`, edit.json.revision);
		assert.equal(example.previews.length, 2);
		for (const preview of example.previews) {
			assert.equal(preview.studio_session, SESSION);
			assert.equal(preview.clip_id, clip_id);
			assert.equal((await callTool("preview_animation", preview)).isError, false);
		}
	});

	test("install_plugin puts the plugin in Studio's folder, or says to build it first", async () => {
		// KEYWRIGHT_PLUGIN_FOLDER, set for every test, stands in for Studio's own folder.
		const folder = process.env.KEYWRIGHT_PLUGIN_FOLDER as string;
		mkdirSync(folder, { recursive: true });
		const { isError, json, content } = await callTool("install_plugin", {});
		if (isError) {
			// A checkout whose plugin hasn't been built yet, as in CI before build:plugin.
			assert.match(content[0]?.text ?? "", /INSTALL_FAILED.*build/);
		} else {
			assert.equal(json.installed, join(folder, "Keywright.rbxm"));
			assert.ok(existsSync(json.installed));
		}
	});

	test("pair_studio registers the code a Studio window shows, so that the window can pair", async () => {
		const shown = "PQRS234WXY";
		const registered = await callTool("pair_studio", { code: "pqrs-234 wxy" });
		assert.equal(registered.isError, false);
		assert.equal(registered.json.registered, true);
		assert.equal(registered.json.valid_for_seconds, 300);
		const second = await FakePlugin.pair(port, shown, "e".repeat(16));
		try {
			const workspace = await callTool("get_workspace", {});
			assert.ok((workspace.json.sessions as Array<{ session: { id: string } }>).some((entry) => entry.session.id === "e".repeat(16)));
		} finally {
			second.close();
		}
	});

	test("pair_studio refuses what cannot be a code, before the broker hears of it", async () => {
		const refused = await callTool("pair_studio", { code: "abc" });
		assert.equal(refused.isError, true);
		assert.equal(refused.json.error.code, "INVALID_ARGUMENT");
	});

	test("edit_animation publishes the same operations the plugin applies", async () => {
		const { tools } = await mcp.listTools();
		const edit = tools.find((tool) => tool.name === "edit_animation");
		const schema = edit?.inputSchema.properties as { operations?: { items?: { oneOf?: unknown[]; anyOf?: unknown[] } } } | undefined;
		const variants = (schema?.operations?.items?.oneOf ?? schema?.operations?.items?.anyOf ?? []) as Array<{ properties: { type: { const: string } } }>;
		const published = variants.map((variant) => variant.properties.type.const).sort();
		const opsIn = (folder: string) => {
			const dir = fileURLToPath(new URL(`../../../plugin/src/Editing/${folder}/`, import.meta.url));
			return readdirSync(dir)
				.filter((file) => file.endsWith(".luau"))
				.flatMap((file) => [...readFileSync(`${dir}${file}`, "utf8").matchAll(/^Ops\.(\w+) = \{/gm)].map((match) => match[1] as string));
		};
		const keyframes = opsIn("KeyframeEdit");
		// Each operation is a module field, `Ops.name = {`, in the folder for its kind of clip.
		const curves = opsIn("CurveEdit");
		assert.equal(keyframes.length, 15);
		assert.equal(curves.length, 28);
		const applied = [...new Set([...keyframes, ...curves])].sort();
		assert.deepEqual(published, applied);
		// Which way each easing direction goes is spelt out where a client will read it.
		assert.match(JSON.stringify(edit?.inputSchema), /In starts slowly and ends fast; Out starts fast and ends slowly/);
	});

	test("a pin can take its contact from another clip at a time of its own", async () => {
		const pin = { type: "pin", part: "LeftFoot", from_clip: "saved:Idle", at: 0.35, time_from: 0.1, time_to: 1, on_floor: true, pivot: "toe", swivel: true };
		const edit = (operation: object) => mcp.callTool({
			name: "edit_animation",
			arguments: { studio_session: SESSION, clip_id: "clip_1", expected_revision: `r${revision}`, operations: [operation] },
		});
		const before = plugin.received.length;
		assert.ok(!(await edit(pin)).isError);
		assert.deepEqual((plugin.received[before]?.params as { operations: unknown[] }).operations, [pin]);
		for (const bad of [{ from_clip: "" }, { from_clip: "a".repeat(121) }, { at: -1 }, { position: [0, 0, 0] }]) {
			assert.equal((await edit({ ...pin, ...bad })).isError, true);
		}
		assert.equal(plugin.received.length, before + 1);
	});

	test("velocity matching requires a pin with a blend", async () => {
		const pin = { type: "pin", part: "RightFoot", time_from: 0.4, time_to: 0.8, match_velocity: true };
		const edit = (options: object) => mcp.callTool({
			name: "edit_animation",
			arguments: { studio_session: SESSION, clip_id: "clip_1", expected_revision: `r${revision}`, operations: [{ ...pin, ...options }] },
		});
		const before = plugin.received.length;
		for (const bad of [{}, { blend_in: 0, blend_out: 0 }, { blend_in: 0.2, match_velocity: "yes" }]) {
			assert.equal((await edit(bad)).isError, true);
		}
		assert.equal(plugin.received.length, before);
		for (const options of [{ blend_in: 0.2 }, { blend_out: 0.1 }]) {
			assert.ok(!(await edit(options)).isError);
			assert.deepEqual((plugin.received.at(-1)?.params as { operations: unknown[] }).operations, [{ ...pin, ...options }]);
		}
	});

	test("auto_tangents accepts a whole clip and refuses incomplete or misspelled ranges", async () => {
		const edit = (range: Record<string, number>) =>
			mcp.callTool({
				name: "edit_animation",
				arguments: { studio_session: SESSION, clip_id: "clip_1", expected_revision: `r${revision}`, operations: [{ type: "auto_tangents", ...range }] },
			});
		assert.ok(!(await edit({})).isError);
		assert.ok(!(await edit({ time_from: 0, time_to: 1 })).isError);
		const before = plugin.received.length;
		assert.equal((await edit({ time_from: 0 })).isError, true);
		assert.equal((await edit({ time_to: 1 })).isError, true);
		assert.equal((await edit({ from: 0, to: 1 })).isError, true);
		assert.equal(plugin.received.length, before);
	});

	test("set_key explains the vector form before a channel edit reaches Studio", async () => {
		const before = plugin.received.length;
		const response = await mcp.callTool({
			name: "edit_animation",
			arguments: {
				studio_session: SESSION,
				clip_id: "clip_1",
				expected_revision: `r${revision}`,
				operations: [{ type: "set_key", joint: "Head", channel: "rotation.y", time: 0, value: 5 }],
			},
		});
		assert.equal(response.isError, true);
		assert.match((response.content as Content)[0]?.text ?? "", /rotation or position/);
		assert.equal(plugin.received.length, before);
	});

	test("set_keys sends whole frames together and refuses malformed tracks before Studio", async () => {
		const edit = (operations: unknown[]) => mcp.callTool({
			name: "edit_animation",
			arguments: { studio_session: SESSION, clip_id: "clip_1", expected_revision: `r${revision}`, operations },
		});
		const series = (keys: unknown[]) => ({ type: "set_keys", joint: "LowerTorso", keys });
		const first = { frame: 0, rotation: [0, 0, 0] };
		const last = { frame: 9000, position: [0, 1, 0], rotation: [10, 0, 0], interpolation: "Linear" };
		const before = plugin.received.length;
		for (const keys of [
			[], [first, first], [last, first], [{ frame: 2 }],
			[{ ...first, frame: 2.5 }], [{ ...first, frame: -1 }], [{ ...last, frame: 9001 }],
			[{ ...first, position: [0] }], [{ ...first, time: 0 }],
			[{ ...first, interpolation: "Ease" }], [{ ...first, joint: "Head" }],
		]) {
			assert.equal((await edit([series(keys)])).isError, true);
		}
		const track = Array.from({ length: 1000 }, (_, frame) => ({ ...first, frame }));
		const key = { type: "set_key", joint: "Head", time: 0, rotation: [0, 0, 0] };
		assert.equal((await edit([series(track), series(track), key])).isError, true);
		const tooMany = await edit(Array(257).fill(key));
		assert.equal(tooMany.isError, true);
		assert.match((tooMany.content as Content)[0]?.text ?? "", /set_keys/);
		assert.equal(plugin.received.length, before);
		const operations = [series([first, last]), { type: "auto_tangents" }];
		assert.ok(!(await edit(operations)).isError);
		assert.deepEqual((plugin.received[before]?.params as { operations: unknown[] }).operations, operations);
		assert.ok(!(await edit([series(track), { ...series(track), joint: "Head" }])).isError);
	});

	test("nudge sends both offsets and checks the ending vector before editing", async () => {
		const move = { type: "nudge", part: "RightFoot", time_from: 0, time_to: 0.5, offset: [0, 0, 0.14] };
		const edit = (offset_to: number[]) => mcp.callTool({
			name: "edit_animation",
			arguments: { studio_session: SESSION, clip_id: "clip_1", expected_revision: `r${revision}`, operations: [{ ...move, offset_to }] },
		});
		const before = plugin.received.length;
		assert.equal((await edit([0, 0])).isError, true);
		assert.equal(plugin.received.length, before);
		const end = [0, 0, -0.19];
		assert.ok(!(await edit(end)).isError);
		assert.deepEqual((plugin.received[before]?.params as { operations: unknown[] }).operations, [{ ...move, offset_to: end }]);
	});

	test("an edit checked in the same call gives its counts as an object", async () => {
		const result = await mcp.callTool({
			name: "edit_animation",
			arguments: {
				studio_session: SESSION,
				clip_id: "clip_1",
				expected_revision: `r${revision}`,
				validate: true,
				operations: [{ type: "set_key", joint: "Head", time: 0, rotation: [0, 0, 0] }],
			},
		});
		const payload = JSON.parse((result.content as Array<{ text: string }>)[0]?.text ?? "{}") as { validation?: { counts?: unknown } };
		assert.deepEqual(payload.validation?.counts, {});
	});

	test("edit_animation refuses an operation it does not publish, before Studio hears of it", async () => {
		const before = plugin.received.length;
		const start = revision;
		const refused = await mcp.callTool({
			name: "edit_animation",
			arguments: { studio_session: SESSION, clip_id: "clip_1", expected_revision: `r${start}`, operations: [{ type: "explode", time: 0 }] },
		});
		assert.equal(refused.isError, true);
		const cubic = await mcp.callTool({
			name: "edit_animation",
			arguments: {
				studio_session: SESSION,
				clip_id: "clip_1",
				expected_revision: `r${revision}`,
				operations: [{ type: "set_easing", joint: "Head", time_from: 0, time_to: 1, easing_style: "Cubic" }],
			},
		});
		assert.equal(cubic.isError, true);
		assert.equal(plugin.received.length, before);
		// Operations it does publish go through, several kinds in one batch.
		const beat = {
			type: "pose_beat",
			name: "Step",
			support_foot: "LeftFoot",
			support_weight: 0.4,
			reach: { hand: "RightHand", position: [0.8, 0.6, -0.95] },
			look_at: [0, 2, -8],
		};
		const accepted = await callTool("edit_animation", {
			studio_session: SESSION,
			clip_id: "clip_1",
			expected_revision: `r${revision}`,
			operations: [
				{ type: "scale_time", time_from: 0, time_to: 1, factor: 2 },
				{ type: "set_marker", time: 1, name: "Step" },
				beat,
				{ type: "set_properties", loop: true },
			],
		});
		assert.equal(accepted.isError, false);
		assert.equal(accepted.json.revision, `r${start + 1}`);
		assert.equal(plugin.received.length, before + 1);
		const sent = plugin.received[before]?.params as { operations: unknown[] };
		assert.deepEqual(sent.operations[2], beat);
		for (const bad of [{ support_weight: -0.1 }, { support_weight: 1.1 }, { support_foot: undefined }]) {
			const invalid = await mcp.callTool({
				name: "edit_animation",
				arguments: { studio_session: SESSION, clip_id: "clip_1", expected_revision: `r${revision}`, operations: [{ ...beat, ...bad }] },
			});
			assert.equal(invalid.isError, true);
		}
		assert.equal(plugin.received.length, before + 1);
	});

	test("get_workspace says when a newer release is out", async () => {
		writeFileSync(join(temp.home, "release-check.json"), JSON.stringify({ checkedAt: Date.now(), latest: "999.0.0", answeredAt: Date.now() }));
		try {
			const { json } = await callTool("get_workspace", {});
			assert.match(json.update_available, /Keywright 999\.0\.0 is out/);
		} finally {
			rmSync(join(temp.home, "release-check.json"), { force: true });
		}
	});

	test("get_workspace merges broker sessions with each session's workspace", async () => {
		const { json, isError } = await callTool("get_workspace", {});
		assert.equal(isError, false);
		assert.equal(json.sessions.length, 1);
		assert.equal(json.sessions[0].session.id, SESSION);
		assert.equal(json.sessions[0].rigs[0].rig_id, "rig_1");
		assert.equal(json.adapter_version, VERSION);
		// The stand-in plugin reports a version that is not this release's.
		assert.match(json.sessions[0].update_needed, /plugin is test and the adapter is/);
	});

	test("studio_session routes the call and is not forwarded as a parameter", async () => {
		const { json } = await callTool("inspect_rig", { studio_session: SESSION, rig_id: "rig_1", detail: true });
		// The test plugin's version differs from the adapter's, so update_needed leads the result.
		const { update_needed, ...rest } = json;
		assert.match(update_needed, /plugin is test/);
		assert.deepEqual(rest, { method: "inspect_rig", params: { rig_id: "rig_1", detail: true } });
	});

	test("the person's notes from the live view lead the result, after a version mismatch", async () => {
		const { json, isError } = await callTool("discard_animation", { studio_session: SESSION, clip_id: "clip_noted", expected_revision: "r3" });
		assert.equal(isError, false);
		assert.deepEqual(Object.keys(json).slice(0, 2), ["update_needed", "notes_from_person"]);
		assert.equal(json.notes_from_person[0].text, "the arm is stiff here");
		assert.equal(json.notes_from_person[0].time, 1.25);
		assert.deepEqual(json.discarded, { clip_id: "clip_noted" });
	});

	test("a stale revision comes back as a structured error and a fresh one succeeds", async () => {
		const edit = (expected: string) =>
			callTool("edit_animation", {
				studio_session: SESSION,
				clip_id: "clip_1",
				expected_revision: expected,
				operations: [{ type: "set_pose", joint: "RightUpperArm", time: 0.5, rotation: [0, 0, 90] }],
			});
		const start = revision;
		const first = await edit(`r${start}`);
		assert.equal(first.isError, false);
		assert.equal(first.json.revision, `r${start + 1}`);
		const stale = await edit(`r${start}`);
		assert.equal(stale.isError, true);
		assert.equal(stale.json.error.code, "REVISION_CONFLICT");
		assert.equal(stale.json.error.hint, "Read the clip again and retry.");
	});

	test("invalid input is rejected by the adapter before it reaches Studio", async () => {
		const before = plugin.received.length;
		const result = await mcp.callTool({
			name: "edit_animation",
			arguments: {
				studio_session: SESSION,
				clip_id: "clip_1",
				expected_revision: "r2",
				operations: [{ type: "set_pose", joint: "RightUpperArm", time: -1 }],
			},
		});
		assert.equal(result.isError, true);
		assert.equal(plugin.received.length, before);
	});

	test("an image that was not asked for never reaches the client", async () => {
		const preview = await callTool("preview_animation", { studio_session: SESSION, clip_id: "clip_1", time: 0.5 });
		assert.equal(preview.content.length, 1);
		assert.equal(preview.json.images, undefined);
		assert.equal(preview.json.capture.status, "unavailable");
		assert.match(preview.json.capture.reason, /not asked for/);

		const workspace = await callTool("get_workspace", {});
		assert.equal(workspace.content.length, 1);
		assert.doesNotMatch(workspace.content[0]?.text ?? "", /png_base64|iVBOR/);
		assert.equal(workspace.json.sessions[0].rigs[0].rig_id, "rig_1");
	});

	test("a cut-short image is rejected by the relay and reported as unavailable", async () => {
		const { content, json } = await callTool("preview_animation", {
			studio_session: SESSION,
			clip_id: "clip_cut",
			time: 0.5,
			capture: true,
		});
		assert.equal(content.length, 1);
		assert.equal(json.capture.status, "unavailable");
		assert.match(json.capture.reason, /relay rejected the screenshot: it is cut short/);
	});

	test("a tool call the client cancels is cancelled in Studio", async () => {
		const before = plugin.cancelled.length;
		const controller = new AbortController();
		const pending = mcp
			.callTool({ name: "preview_animation", arguments: { studio_session: SESSION, clip_id: "clip_slow", time: 0.5, capture: true } }, undefined, {
				signal: controller.signal,
			})
			.then(
				() => "answered",
				() => "cancelled",
			);
		await new Promise((resolve) => setTimeout(resolve, 100));
		assert.equal(plugin.cancelled.length, before);
		controller.abort();
		assert.equal(await pending, "cancelled");
		await new Promise((resolve) => setTimeout(resolve, 100));
		assert.equal(plugin.cancelled.length, before + 1);
		assert.equal(plugin.cancelled.at(-1), plugin.requestIds.at(-1));
		// The adapter is still usable after the late answer has come and gone.
		await new Promise((resolve) => setTimeout(resolve, 350));
		const { json } = await callTool("read_animation", { studio_session: SESSION, clip_id: "clip_1" });
		assert.equal(json.method, "read_animation");
	});

	test("a long read comes in parts that join up, each within the size asked for", async () => {
		const read = (extra: Record<string, unknown>) => callTool("read_animation", { studio_session: SESSION, clip_id: "clip_big", joints: ["Head"], ...extra });
		const first = await read({});
		assert.equal(first.isError, false);
		assert.equal(first.json.name, "Big");
		assert.ok(Buffer.byteLength(first.content[0]?.text ?? "") <= 16384);
		assert.ok(first.json.poses.length > 0 && first.json.poses.length < 900);

		const seen: number[] = first.json.poses.map((pose: { rotation: number[] }) => pose.rotation[1]);
		let cursor: string | undefined = first.json.next_cursor;
		let pages = 1;
		while (cursor !== undefined) {
			const next = await read({ cursor, max_bytes: 8192 });
			assert.equal(next.isError, false);
			assert.ok(Buffer.byteLength(next.content[0]?.text ?? "") <= 8192);
			// Later parts carry the poses and not the summary again.
			assert.equal(next.json.name, undefined);
			seen.push(...next.json.poses.map((pose: { rotation: number[] }) => pose.rotation[1]));
			cursor = next.json.next_cursor;
			pages += 1;
			assert.ok(pages < 100);
		}
		assert.deepEqual(seen, Array.from({ length: 900 }, (_, index) => index));

		// A cursor from before the clip changed is refused, not answered with the wrong part.
		const stale = first.json.next_cursor as string;
		bigRevision += 1;
		const refused = await read({ cursor: stale });
		assert.equal(refused.isError, true);
		assert.equal(refused.json.error.code, "INVALID_ARGUMENT");
		assert.match(refused.json.error.message, /changed since this cursor/);
		const invented = await read({ cursor: "page 2" });
		assert.equal(invented.isError, true);
		assert.equal(invented.json.error.code, "INVALID_ARGUMENT");
	});

	test("validate_animation passes limits on and gives counts as an object", async () => {
		const result = await callTool("validate_animation", { studio_session: SESSION, clip_id: "clip_1", thresholds: { loop_rotation_degrees: 5 } });
		assert.equal(result.isError, false);
		assert.deepEqual(result.json.counts, {});
		assert.deepEqual(result.json.thresholds, { loop_rotation_degrees: 5 });
		const check = { clip_id: "clip_1", continuity: true };
		await callTool("validate_animation", { studio_session: SESSION, ...check });
		assert.deepEqual(plugin.received.at(-1)?.params, check);
		// A limit that does not exist is refused before Studio hears of it.
		const before = plugin.received.length;
		const refused = await mcp.callTool({ name: "validate_animation", arguments: { studio_session: SESSION, clip_id: "clip_1", thresholds: { speed: 1 } } });
		assert.equal(refused.isError, true);
		assert.equal((await mcp.callTool({ name: "validate_animation", arguments: { studio_session: SESSION, clip_id: "clip_1", continuity: 1 } })).isError, true);
		assert.equal(plugin.received.length, before);
	});

	test("a read of a window whose plugin differs says so", async () => {
		const { json } = await callTool("read_animation", { studio_session: SESSION, clip_id: "clip_big" });
		assert.match(json.update_needed, /plugin is test/);
	});

	test("an error for a window whose plugin differs says so too", async () => {
		const { isError, content } = await callTool("open_animation", { studio_session: SESSION, rig_id: "rig_leaky" });
		assert.equal(isError, true);
		assert.match(JSON.parse(content[0]?.text ?? "{}").update_needed, /options newer than the/);
	});

	test("an image carried in an error message never reaches the client", async () => {
		const { isError, content } = await callTool("open_animation", { studio_session: SESSION, rig_id: "rig_leaky" });
		assert.equal(isError, true);
		assert.doesNotMatch(content[0]?.text ?? "", /iVBORw0KGgo|data:image/);
		assert.match(content[0]?.text ?? "", /UNSUPPORTED_RIG/);
	});

	test("a measurement asks the plugin to track its parts and is worked out from their positions", async () => {
		const { json } = await callTool("preview_animation", {
			studio_session: SESSION,
			clip_id: "clip_1",
			time: 0.5,
			track: ["LeftFoot"],
			measure: [{ part: "RightHand", relative_to: "Head", along: "forward" }],
		});
		const sent = plugin.received.at(-1)?.params as { track?: string[] };
		assert.deepEqual(sent.track, ["LeftFoot", "RightHand", "Head"]);
		// The test plugin reports version "test", so every result says an update is needed.
		assert.match(json.update_needed, /plugin is test and the adapter is .*Tell the person/);
		assert.deepEqual(json.measured, [
			{ part: "RightHand", relative_to: "Head", along: "forward", values: [[0.5, 1.5]], least: { value: 1.5, time: 0.5 }, greatest: { value: 1.5, time: 0.5 }, change: 0 },
		]);
	});

	test("measurements leave the choice of default motion tracks to the rig", async () => {
		await callTool("preview_animation", {
			studio_session: SESSION, clip_id: "clip_1", samples: 12,
			measure: [{ part: "Right Arm", along: "up" }],
		});
		const sent = plugin.received.at(-1)?.params as { track?: string[]; include_defaults?: boolean };
		assert.deepEqual(sent.track, ["Right Arm"]);
		assert.equal(sent.include_defaults, true);
	});

	test("a Studio pose window is independent of scene capture and schematic rendering", async () => {
		const args = { studio_session: SESSION, clip_id: "clip_1", time: 0.5, studio_view: "front" };
		const { content, json } = await callTool("preview_animation", args);
		assert.equal(content.length, 1);
		assert.equal(json.pose, undefined);
		const sent = plugin.received.at(-1)?.params as { studio_view?: string; capture?: boolean; render?: boolean };
		assert.equal(sent.studio_view, "front");
		assert.equal(sent.capture, undefined);
		assert.equal(sent.render, undefined);
		assert.equal((await mcp.callTool({ name: "preview_animation", arguments: { ...args, studio_view: "scene" } })).isError, true);
	});

	test("Studio playback forwards both ranges without requesting a screenshot", async () => {
		const args = {
			studio_session: SESSION, clip_id: "clip_1", studio_view: "front", studio_playback: true,
			times: [0, 1], compare_with: "previous", compare_times: [0.1, 0.8],
		};
		const { content, json } = await callTool("preview_animation", args);
		assert.equal(content.length, 1);
		assert.equal(json.pose, undefined);
		const sent = plugin.received.at(-1)?.params as Record<string, unknown>;
		assert.equal(sent.studio_playback, true);
		assert.deepEqual(sent.times, args.times);
		assert.deepEqual(sent.compare_times, args.compare_times);
		assert.equal(sent.capture, undefined);
		assert.equal((await mcp.callTool({ name: "preview_animation", arguments: { ...args, studio_playback: "yes" } })).isError, true);
	});

	test("a picture of the pose is drawn by the relay and returned as an image block", async () => {
		const { content, json } = await callTool("preview_animation", {
			studio_session: SESSION,
			clip_id: "clip_1",
			time: 0.5,
			render: true,
			views: ["front", "top"],
			render_size: 128,
		});
		assert.equal(content.length, 2);
		assert.equal(content[1]?.type, "image");
		assert.equal(content[1]?.mimeType, "image/png");
		const png = Buffer.from(content[1]?.data ?? "", "base64");
		assert.deepEqual([png.readUInt32BE(16), png.readUInt32BE(20)], [256, 128]);
		assert.equal(json.pose, undefined);
		assert.equal(json.render.status, "ok");
		assert.deepEqual(json.render.views, ["front", "top"]);
		assert.match(json.render.legend, /not a Studio screenshot/);
		// The plugin was asked for the pose, and the screenshot it volunteered was still dropped.
		const sent = plugin.received.at(-1)?.params as { render?: boolean };
		assert.equal(sent.render, true);
		assert.equal(json.capture.status, "unavailable");

		// Without asking, no picture is drawn and no pose data is passed on.
		const plain = await callTool("preview_animation", { studio_session: SESSION, clip_id: "clip_1", time: 0.5 });
		assert.equal(plain.content.length, 1);
		// An empty set of joints reaches the client as an object, whatever Studio sent.
		assert.deepEqual(plain.json.joints, {});
		assert.equal(plain.json.render, undefined);
		assert.equal(plain.json.pose, undefined);

		// Asked for both, the drawn picture comes first and the Studio screenshot second.
		const both = await callTool("preview_animation", { studio_session: SESSION, clip_id: "clip_1", time: 0.5, render: true, capture: true });
		assert.equal(both.content.length, 3);
		assert.notEqual(both.content[1]?.data, PNG);
		assert.equal(both.content[2]?.data, PNG);
	});

	test("a screenshot is returned as an MCP image block, not as text", async () => {
		const { content, json } = await callTool("preview_animation", {
			studio_session: SESSION,
			clip_id: "clip_1",
			time: 0.5,
			capture: true,
		});
		assert.equal(json.capture.status, "ok");
		assert.equal(json.images, undefined);
		assert.equal(content.length, 2);
		assert.deepEqual(content[1], { type: "image", data: PNG, mimeType: "image/png" });
	});

	test("every tool that acts in Studio requires studio_session, and none takes session_id", async () => {
		const { tools } = await mcp.listTools();
		for (const tool of tools) {
			const schema = tool.inputSchema as { properties?: Record<string, unknown>; required?: string[] };
			assert.equal(Object.hasOwn(schema.properties ?? {}, "session_id"), false, tool.name);
			// These talk to the broker, or to nothing in Studio at all, not to one Studio window.
			if (!["get_workspace", "pair_studio", "get_guide", "install_plugin"].includes(tool.name)) assert.ok(schema.required?.includes("studio_session"), tool.name);
		}
		// A call without it is refused before anything is sent to Studio.
		const refused = await mcp.callTool({ name: "read_animation", arguments: { clip_id: "clip_1" } });
		assert.equal(refused.isError, true);
		assert.match((refused.content as Content)[0]?.text ?? "", /studio_session/);
	});

	test("an unknown session is a structured error", async () => {
		const { isError, json } = await callTool("read_animation", { studio_session: "e".repeat(16), clip_id: "clip_1" });
		assert.equal(isError, true);
		assert.equal(json.error.code, "SESSION_NOT_FOUND");
	});
});

test("a plugin of another release is pointed out, with which side to update", () => {
	const session = (pluginVersion: string) => ({ id: "0123456789abcdef", placeName: "Place", placeId: 0, pluginVersion });
	assert.deepEqual(versionCheck(session(VERSION)), {});
	assert.deepEqual(versionCheck(session(`${VERSION}+fault`)), {}, "a test build of this release is this release");
	assert.match(versionCheck(session("0.0.1")).update_needed ?? "", /the plugin is older.*install:plugin/);
	assert.match(versionCheck(session("999.0.0")).update_needed ?? "", /the adapter is older.*git pull/);
	assert.match(versionCheck(session("")).update_needed ?? "", /plugin is unnumbered.*the plugin is older/);
});
