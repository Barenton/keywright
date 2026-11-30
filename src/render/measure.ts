// Measurements between parts of the rig over time, worked out from the tracked positions
// a preview already returns.
//
// Checking a pose often comes down to one number: how far the fist reaches past the head,
// how low the hips sink after a foot lands, how far a planted foot drifts. Each is the
// distance between two parts, or one part and the root, along one of the rig's directions,
// at each moment sampled. Doing the subtraction here saves an agent doing it by hand.
// Or which way a part faces across the floor, from the root or another part: how far the
// hips have turned over at a kick's impact, or a standing foot through a spin.

import { finite, isRecord, sub, type Vec } from "./vector.js";

export const ALONG = ["forward", "up", "right", "distance", "facing"] as const;
export type Along = (typeof ALONG)[number];
export const MAX_MEASURES = 4;

/** The parts a preview with samples follows when none are named, as the plugin does. */
export const DEFAULT_FOLLOWED = ["Head", "LeftFoot", "LeftHand", "LowerTorso", "RightFoot", "RightHand"];
/** The most parts the plugin follows over a whole clip. */
export const MAX_FOLLOWED = 8;

export interface Measure {
	part: string;
	relative_to?: string;
	along: Along;
}

/**
 * The parts the plugin has to track for these measurements, added to the ones already
 * asked for. With samples and no parts named, the plugin's own default parts are kept, so
 * the motion summary still covers them, as many as fit beside the parts measured: the
 * plugin follows at most eight over a clip.
 */
export function trackFor(measures: Measure[], track: string[] | undefined, samples: boolean): string[] {
	const parts = [...(track ?? [])];
	for (const measure of measures) {
		for (const name of [measure.part, measure.relative_to]) if (name !== undefined && !parts.includes(name)) parts.push(name);
	}
	if (samples && track === undefined) {
		for (const name of DEFAULT_FOLLOWED) if (parts.length < MAX_FOLLOWED && !parts.includes(name)) parts.push(name);
	}
	return parts;
}

/** One moment: when, where each tracked part was from the root part, and which way it faced (degrees). */
interface Moment {
	time: number;
	positions: Record<string, Vec>;
	facing?: Record<string, number>;
}

function vec(value: unknown): Vec | undefined {
	if (Array.isArray(value) && value.length === 3 && value.every(finite)) return [value[0] as number, value[1] as number, value[2] as number];
	return undefined;
}

/** Positions keyed by part, from the plugin's { name: { position } } form. */
function placed(parts: unknown): Record<string, Vec> {
	const positions: Record<string, Vec> = {};
	if (!isRecord(parts)) return positions;
	for (const [name, entry] of Object.entries(parts)) {
		const position = isRecord(entry) ? vec(entry.position) : undefined;
		if (position) positions[name] = position;
	}
	return positions;
}

/** Facings keyed by part, from the same form, for a plugin that sends them. */
function faced(parts: unknown): Record<string, number> {
	const facing: Record<string, number> = {};
	if (!isRecord(parts)) return facing;
	for (const [name, entry] of Object.entries(parts)) {
		if (isRecord(entry) && finite(entry.facing)) facing[name] = entry.facing;
	}
	return facing;
}

/** Every moment a preview's result has positions for: sampled motion, frames, or one pose. */
export function momentsOf(payload: Record<string, unknown>): Moment[] {
	const { motion, frames } = payload;
	if (isRecord(motion) && Array.isArray(motion.times) && isRecord(motion.parts)) {
		const paths = motion.parts as Record<string, unknown>;
		const turns = isRecord(motion.facing) ? motion.facing : {};
		return motion.times.map((time: unknown, index: number) => {
			const positions: Record<string, Vec> = {};
			for (const [name, path] of Object.entries(paths)) {
				const position = Array.isArray(path) ? vec(path[index]) : undefined;
				if (position) positions[name] = position;
			}
			const facing: Record<string, number> = {};
			for (const [name, list] of Object.entries(turns)) {
				const value = Array.isArray(list) ? list[index] : undefined;
				if (finite(value)) facing[name] = value;
			}
			return { time: finite(time) ? time : Number.NaN, positions, facing };
		});
	}
	if (Array.isArray(frames)) {
		return frames.map((frame: unknown) => ({
			time: isRecord(frame) && finite(frame.time) ? frame.time : Number.NaN,
			positions: placed(isRecord(frame) ? frame.parts : undefined),
			facing: faced(isRecord(frame) ? frame.parts : undefined),
		}));
	}
	if (isRecord(payload.parts)) return [{ time: finite(payload.time) ? payload.time : Number.NaN, positions: placed(payload.parts), facing: faced(payload.parts) }];
	return [];
}

const rounded = (value: number, places: number) => Math.round(value * 10 ** places) / 10 ** places;

/** A turn in degrees brought within -180 to 180. */
const wrapped = (degrees: number) => ((((degrees + 180) % 360) + 360) % 360) - 180;

/**
 * The measurement at one moment: forward is the rig's negative Z, up its Y, right its X;
 * facing is in degrees, positive toward the rig's left, from the root's forward or from
 * where the other part faces.
 */
export function measureAt(measure: Measure, positions: Record<string, Vec>, facing: Record<string, number> = {}): number | undefined {
	if (measure.along === "facing") {
		const turn = facing[measure.part];
		const base = measure.relative_to === undefined ? 0 : facing[measure.relative_to];
		return turn === undefined || base === undefined ? undefined : wrapped(turn - base);
	}
	const part = positions[measure.part];
	const base = measure.relative_to === undefined ? ([0, 0, 0] as Vec) : positions[measure.relative_to];
	if (!part || !base) return undefined;
	const [x, y, z] = sub(part, base);
	if (measure.along === "forward") return -z;
	if (measure.along === "up") return y;
	if (measure.along === "right") return x;
	return Math.hypot(x, y, z);
}

/**
 * Each measurement over the moments sampled: its value at each, the least and greatest
 * with when they happen, and the change between them. In studs, or degrees for facing.
 */
export function measureAll(measures: Measure[], moments: Moment[]): unknown[] {
	return measures.map((measure) => {
		const measured = moments.map((moment) => measureAt(measure, moment.positions, moment.facing));
		if (measure.along === "facing") {
			// A turn carries on past 180 rather than jumping back to -180, so a spin counts on:
			// taken in time order, each from the moment before, the nearer way round.
			const order = moments.map((_, index) => index).sort((a, b) => (moments[a]?.time ?? 0) - (moments[b]?.time ?? 0));
			let last: number | undefined;
			for (const index of order) {
				const value = measured[index];
				if (value === undefined) continue;
				const unwrapped = last === undefined ? value : last + wrapped(value - last);
				measured[index] = unwrapped;
				last = unwrapped;
			}
		}
		const values: Array<[number, number]> = [];
		moments.forEach((moment, index) => {
			const value = measured[index];
			if (value !== undefined && Number.isFinite(moment.time)) values.push([rounded(moment.time, 3), rounded(value, measure.along === "facing" ? 1 : 3)]);
		});
		const described = { part: measure.part, relative_to: measure.relative_to ?? "root", along: measure.along };
		if (values.length === 0) return { ...described, status: "unavailable", reason: measure.along === "facing" ? "the preview returned no facing for these parts" : "the preview returned no positions for these parts" };
		let least = values[0] as [number, number];
		let greatest = least;
		for (const entry of values) {
			if (entry[1] < least[1]) least = entry;
			if (entry[1] > greatest[1]) greatest = entry;
		}
		return {
			...described,
			values,
			least: { value: least[1], time: least[0] },
			greatest: { value: greatest[1], time: greatest[0] },
			change: rounded(greatest[1] - least[1], 3),
		};
	});
}

/** Checks the measurements asked for. Anything unusable is left out by the tool's schema. */
export function parseMeasures(value: unknown): Measure[] {
	if (!Array.isArray(value)) return [];
	return value.filter(
		(entry): entry is Measure =>
			isRecord(entry) &&
			typeof entry.part === "string" &&
			(entry.relative_to === undefined || typeof entry.relative_to === "string") &&
			(ALONG as readonly unknown[]).includes(entry.along),
	);
}

/** Adds `measured` to a preview's result when measurements were asked for. */
export function measureResult(params: unknown, payload: unknown): unknown {
	if (!isRecord(params) || !isRecord(payload)) return payload;
	const measures = parseMeasures(params.measure);
	if (measures.length === 0) return payload;
	return { ...payload, measured: measureAll(measures, momentsOf(payload)) };
}
