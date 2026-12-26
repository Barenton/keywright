import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { refreshLatest } from "../updates.js";
import { VERSION } from "../version.js";
import { createStudioConnection, type AdapterOptions } from "./studio.js";
import { registerWorkspaceTools } from "./tools/workspace.js";
import { registerClipTools } from "./tools/clips.js";
import { registerPreviewTool } from "./tools/preview.js";

export { NO_SESSIONS_HINT, SESSIONS_SETTLE_MS, settledSessions, versionCheck, type AdapterOptions } from "./studio.js";
export { boundRead, DEFAULT_READ_BYTES, MAX_READ_BYTES } from "./tools/clips.js";

export const ADAPTER_VERSION = VERSION;

/**
 * How to work with Keywright, sent to every MCP app when it connects. The tool descriptions
 * say what each tool does; this says how to direct an animation with them, which an agent
 * otherwise works out by trial: it stops at a clip that validates, or looks at timing
 * without looking at the poses.
 */
export const SERVER_INSTRUCTIONS = `Keywright makes animations for rigs in Roblox Studio. How to work with it:

1. Before animating, read the guide: get_guide (topic workflow) for how to plan, block, review and finish a clip, then the topic for what you are making (moves for walks, runs, strikes and the rest; rig for which way joints turn; review for reading the pictures and fixing what they show).
2. Start with get_workspace. If it lists no Studio window, ask the person to turn on agent access and wait for their answer: make the animation another way only if they say no. If it, or any result, carries update_needed, tell the person straight away, with what it says to do: until the plugin and the adapter match, tools may fail or ignore options. When the plugin is the older one, install_plugin can update it if the person agrees. If get_workspace carries update_available, a newer release is out: mention it once, with its steps; it is not urgent. Use pair_studio only with a code the person gives you. Call inspect_rig before posing: its turns say which way each joint moves for a positive rotation about X, Y and Z.
3. Plan before editing. Write down the key poses, when each happens, and what each must read as: for a kick, the chamber, the contact (leg extended, hips turned over) and the recovery. Use curve clips (format "curves") for motion that should flow, with keys on whole frames (multiples of 1/30 s).
4. Block the key poses first and check them. Then add the in-betweens, overlap, and contacts with the floor (pin, place_on_floor).
5. After every revision, look at it. preview_animation with times at the key moments and render: true gives a pose strip, which shows whether each silhouette reads. With samples and render: true it gives motion paths and a speed plot, which show stops, pops and corners. Use both: a speed plot cannot tell you whether a pose reads, and a pose strip cannot show timing. Use compare_with to see what a revision changed, onion: true to see how a limb travels between poses, and measure to turn a check (a punch's reach, how low the hips sink after a landing) into numbers.
6. validate_animation finds structural errors and measures loops, speeds and feet. Passing it is necessary, not enough. The animation is done when every key moment reads in the pose strip, the motion has no stops you did not plan, feet that should stay planted do, and a loop closes.
7. Save with save_animation under a new name. Replace a clip the person already has only when they ask, and then they approve it in Studio. Tell the person what you made and ask them to play it in the Animation Editor: the pictures are schematics, not the rig's real look.
8. The person may be watching your clip in Keywright's live view in Studio, which shows it as a draft until you save it. If a result carries notes_from_person, they wrote those notes there, each about a moment of a clip (time, in seconds): they are the person's feedback on your work. Say that you have read them, look at those moments, and act on them as on anything else the person asks.`;

export function createAdapter(options: AdapterOptions): McpServer {
	const server = new McpServer({ name: "keywright", version: ADAPTER_VERSION }, { instructions: SERVER_INSTRUCTIONS });
	const studio = createStudioConnection(options);
	registerWorkspaceTools(server, studio, options.home);
	registerClipTools(server, studio);
	registerPreviewTool(server, studio.call);
	return server;
}

export async function runAdapter(options: AdapterOptions): Promise<void> {
	// In the background: whether a newer release is out, asked of npm at most once a day.
	void refreshLatest(options.home);
	const server = createAdapter(options);
	await server.connect(new StdioServerTransport());
}
