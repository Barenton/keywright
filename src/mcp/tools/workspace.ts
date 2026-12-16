import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";
import { isValidPairingCode, normalizePairingCode } from "../../broker/auth.js";
import { compareVersions } from "../../broker/launcher.js";
import { BridgeError, PAIRING_TTL_MS, type SessionInfo } from "../../broker/protocol.js";
import { guideText, TOPICS, type Topic } from "../../guide.js";
import { builtPlugin, installPlugin, pluginsFolder, thisMachine } from "../../install.js";
import { screenResult } from "../../render/image.js";
import { refreshLatest, updateAvailable } from "../../updates.js";
import { VERSION } from "../../version.js";
import { fail, ok } from "../results.js";
import { studioSession } from "../schemas/common.js";
import { NO_SESSIONS_HINT, settledSessions, versionCheck, type StudioConnection } from "../studio.js";

export function registerWorkspaceTools(server: McpServer, { broker, call }: StudioConnection, home: string): void {
	server.registerTool(
		"get_workspace",
		{
			description:
				"List connected Roblox Studio sessions with their rigs, working copies, revisions and pending note counts, the current selection, and whether screenshots are available. When a working copy has pending_notes, use read_animation on that copy to collect its feedback. A session whose plugin is a different version from this adapter carries update_needed, saying what to ask the person to update; every other tool's result for that session carries it too. Tell the person when you see it.",
			inputSchema: {},
			annotations: { readOnlyHint: true },
		},
		async () => {
			try {
				const connection = await broker();
				const sessions = await settledSessions(connection);
				const workspaces = await Promise.all(
					sessions.map(async (session) => {
						try {
							const answer = await connection.request("get_workspace", {}, session.id);
							return { session, ...versionCheck(session), ...(screenResult("get_workspace", {}, answer).payload as object) };
						} catch (error) {
							return { session, ...versionCheck(session), error: error instanceof BridgeError ? error.toWire() : String(error) };
						}
					}),
				);
				// An adapter that runs for days asks again once a day; this call shows the last answer.
				void refreshLatest(home);
				return ok("get_workspace", {}, {
					adapter_version: VERSION,
					...updateAvailable(home, VERSION),
					sessions: workspaces,
					...(workspaces.length === 0 ? { hint: NO_SESSIONS_HINT } : {}),
				});
			} catch (error) {
				return fail(error);
			}
		},
	);

	server.registerTool(
		"get_guide",
		{
			description:
				"Read Keywright's animator's guide: how to plan key poses, block them, review every revision in pictures and numbers, and know when a clip is done; which way R15 joints turn; timing and method for walks, runs, strikes, jumps and the rest; and what to change for each kind of problem. Read the workflow before animating, and the topic for what you are making. The same text as the Keywright skill, and always for this version of the tools.",
			inputSchema: {
				topic: z
					.enum(Object.keys(TOPICS) as [Topic, ...Topic[]])
					.optional()
					.describe('"workflow" (default): the whole process, start to finish. "rig": which way joints turn, posing, traps. "moves": timing and method for each kind of move. "review": reading pose strips, motion plots, onion skins and measurements, and fixing what they show.'),
				section: z
					.string()
					.min(1)
					.max(80)
					.optional()
					.describe('Only one section of the topic, by its heading or the start of it, ignoring case: "Run cycle", "strikes", "Interruptions". Default: the whole topic. Every answer ends with the topic\'s sections, so the part needed next can be asked for alone.'),
			},
			annotations: { readOnlyHint: true },
		},
		async ({ topic, section }) => {
			try {
				return { content: [{ type: "text", text: guideText(topic ?? "workflow", section) }] };
			} catch (error) {
				return fail(error);
			}
		},
	);

	server.registerTool(
		"install_plugin",
		{
			description:
				"Install or update the Keywright plugin in Roblox Studio's plugins folder for this user, from this copy of Keywright, so the plugin and this adapter match. Only when the person asks, or agrees after update_needed says the plugin is older; it works from apps whose own commands can't reach Studio's folder, since Keywright itself runs on the person's computer. It writes Keywright's plugin file there, replacing an older one and a copy saved from Studio by hand; other plugins are left. It refuses to put back an older plugin than one a connected Studio window runs. Studio loads the new plugin on its own; if the panel still shows an older version at its bottom, the person reopens the place or restarts Studio.",
			inputSchema: {},
			annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: true },
		},
		async () => {
			try {
				// Never an older plugin over a newer one that a Studio window is running.
				try {
					const { sessions } = (await (await broker()).request("broker.sessions")) as { sessions: SessionInfo[] };
					const newer = sessions.find((session) => compareVersions(session.pluginVersion.split("+")[0] ?? "", VERSION) > 0);
					if (newer) {
						throw new BridgeError(
							"INVALID_ARGUMENT",
							`Studio runs Keywright's plugin ${newer.pluginVersion}, newer than this Keywright, ${VERSION}, so it was left as it is.`,
							"Update Keywright in the AI app instead: reconnect it so that npx starts the latest.",
						);
					}
				} catch (error) {
					if (error instanceof BridgeError && error.code === "INVALID_ARGUMENT") throw error;
					// No broker to ask: nothing says a newer plugin is running.
				}
				const target = pluginsFolder(thisMachine());
				const installed = installPlugin(builtPlugin(), target);
				return {
					content: [
						{
							type: "text",
							text: JSON.stringify({
								installed: installed.path,
								version: VERSION,
								...(installed.replaced ? { replaced: installed.replaced } : {}),
								...(installed.others.length > 0 ? { other_plugins: installed.others, note: "Studio loads every plugin in that folder; the person may want to remove these other copies." } : {}),
								next: "Studio loads it on its own. Ask the person to reopen the place, or restart Studio, if the Keywright panel still shows an older version at its bottom.",
							}),
						},
					],
				};
			} catch (error) {
				return fail(error);
			}
		},
	);

	server.registerTool(
		"pair_studio",
		{
			description:
				"Pair a Studio window with Keywright, once per Studio install. When a person turns on agent access in a Studio that has never been paired, the Keywright panel shows a one-time code, and the person may give it to you. Register only a code the person gave you; never guess one. Codes last 5 minutes and work once. Afterwards the panel says it is connected, and the window appears in get_workspace within a few seconds. Studio remembers the pairing, so this is not needed again.",
			inputSchema: {
				code: z.string().min(1).max(64).describe("The code the Keywright panel shows, as the person gave it. Spaces, dashes and case do not matter."),
			},
		},
		async ({ code }) => {
			try {
				if (!isValidPairingCode(code)) {
					throw new BridgeError("INVALID_ARGUMENT", "That is not a pairing code: codes are 8 to 32 letters and digits.", "Ask the person for the code the Keywright panel shows.");
				}
				await (await broker()).request("broker.pair_register", { code: normalizePairingCode(code) });
				return ok("pair_studio", { code }, {
					registered: true,
					valid_for_seconds: PAIRING_TTL_MS / 1000,
					next: "The Studio window connects on its own within a few seconds. Call get_workspace to see it. If it does not appear, the code may have expired: ask the person to turn agent access off and on for a new one.",
				});
			} catch (error) {
				return fail(error);
			}
		},
	);

	server.registerTool(
		"inspect_rig",
		{
			description:
				"List the rig's joints, how they turn and which edits are available. capabilities.curves and capabilities.keyframes list operations by clip format. Check can_mirror before using mirror or copy_pose with mirror. Operations in body_only exclude additional_joints. Request detail for the hierarchy and rest transforms.",
			inputSchema: {
				studio_session: studioSession,
				rig_id: z.string().describe("Which rig: a rig_id from get_workspace."),
				detail: z.boolean().optional().describe("Include per-joint rest transforms and part sizes."),
			},
			annotations: { readOnlyHint: true },
		},
		async ({ studio_session, ...params }, extra) => call("inspect_rig", studio_session, params, extra.signal),
	);
}
