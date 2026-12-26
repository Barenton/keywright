import type { BrokerClient } from "../broker/client.js";
import { compareVersions, ensureBroker } from "../broker/launcher.js";
import type { SessionInfo } from "../broker/protocol.js";
import { viaNpx } from "../layout.js";
import { VERSION } from "../version.js";
import { fail, ok } from "./results.js";

/**
 * How long after a broker starts an empty list of Studio windows is not believed: a
 * plugin that lost its broker retries at most every 5 seconds, so on a broker just
 * started by this adapter, a connected Studio can take that long to appear.
 */
export const SESSIONS_SETTLE_MS = 7000;

/** What an empty list of Studio windows means, and what to do about it. */
export const NO_SESSIONS_HINT =
	"No Studio window is connected, so you can't animate with Keywright yet. Ask the person to open the place in Roblox Studio and turn on agent access in the Keywright panel, or to tell you if they would rather not, then wait for their answer. Until they say no, do not make the animation another way, such as keyframes or joint movement written in code or sent through another Studio tool. You may go on with work that does not need the animation. If they say access is already on, call get_workspace again in about 10 seconds: the plugin reconnects on its own every few seconds, for example after the broker was restarted. If the panel shows a pairing code, use pair_studio with that code.";

/**
 * The Studio windows the broker has, waiting while the broker is new enough that a
 * connected Studio may not have found it yet. Returns as soon as one is there.
 */
export async function settledSessions(connection: { request: (method: string) => Promise<unknown> }, settleMs = SESSIONS_SETTLE_MS): Promise<SessionInfo[]> {
	let answer = (await connection.request("broker.sessions")) as { sessions: SessionInfo[]; uptimeMs?: number };
	if (answer.sessions.length > 0 || typeof answer.uptimeMs !== "number" || answer.uptimeMs >= settleMs) return answer.sessions;
	const deadline = Date.now() + (settleMs - answer.uptimeMs);
	while (Date.now() < deadline) {
		await new Promise((done) => setTimeout(done, 250));
		answer = (await connection.request("broker.sessions")) as { sessions: SessionInfo[]; uptimeMs?: number };
		if (answer.sessions.length > 0) break;
	}
	return answer.sessions;
}

export interface AdapterOptions {
	home: string;
	port: number;
}

/**
 * What to tell the agent when a Studio window's plugin is not the adapter's release. A
 * test build's suffix (0.1.0+fault) is not a different release.
 */
export function versionCheck(session: Pick<SessionInfo, "pluginVersion">): { update_needed?: string } {
	const plugin = session.pluginVersion.split("+")[0] ?? "";
	if (plugin === VERSION) return {};
	const older = compareVersions(plugin, VERSION) < 0 ? "plugin" : "adapter";
	const how =
		older === "plugin"
			? viaNpx()
				? "Ask the person to update: npx -y keywright@latest update. Or, if they agree, call install_plugin, then they reopen the place or restart Studio."
				: "Ask the person to update the plugin: node keywright.mjs update with the latest release, or npm run install:plugin in a source checkout. Or, if they agree, call install_plugin."
			: viaNpx()
				? "Ask the person to run npx -y keywright@latest update, then reconnect Keywright in their AI app so that npx starts the latest; if it stays older, to run npx -y keywright@latest setup and use the entry it prints."
				: "Ask the person to update the adapter: download keywright.mjs from the latest release (in a source checkout, git pull, npm install and npm run build), then reconnect it.";
	return {
		update_needed: `This Studio window's Keywright plugin is ${session.pluginVersion || "unnumbered"} and the adapter is ${VERSION}; the ${older} is older. Tell the person: until they match, tools may fail, and options newer than the ${older} are ignored. ${how}`,
	};
}

export function createStudioConnection(options: AdapterOptions) {
	let client: BrokerClient | undefined;

	const broker = async (): Promise<BrokerClient> => {
		if (!client?.isOpen) client = await ensureBroker(options);
		return client;
	};
	// Each Studio window's plugin version, by session. A window keeps its version for as
	// long as its session lasts: a plugin that is updated reconnects as a new session.
	const pluginVersions = new Map<string, string>();
	const updateNeeded = async (session: string): Promise<string | undefined> => {
		try {
			if (!pluginVersions.has(session)) {
				const { sessions } = (await (await broker()).request("broker.sessions")) as { sessions: SessionInfo[] };
				for (const known of sessions) pluginVersions.set(known.id, known.pluginVersion);
			}
			const version = pluginVersions.get(session);
			return version === undefined ? undefined : versionCheck({ pluginVersion: version }).update_needed;
		} catch {
			return undefined;
		}
	};
	// `signal` is the MCP client's own cancellation of the tool call. It is passed on, so
	// that a call nobody is waiting for stops in Studio too.
	// `asked` is what the agent asked for, when the plugin is sent more than that.
	// Every call to a Studio window carries update_needed while its plugin and this adapter
	// differ, not only get_workspace, so that an agent can't miss telling the person.
	const call = async (method: string, session: string, params: unknown, signal?: AbortSignal, timeoutMs?: number, asked: unknown = params) => {
		try {
			const result = await (await broker()).request(method, params, session, timeoutMs, signal);
			return ok(method, asked, result, await updateNeeded(session));
		} catch (error) {
			return fail(error, await updateNeeded(session));
		}
	};
	return { broker, call, updateNeeded };
}

export type StudioConnection = ReturnType<typeof createStudioConnection>;
