import type { Box, Tile } from "./pose.js";
import { add, cross, dot, scale, sub, type Vec, type Colour } from "./vector.js";

/** Cross-sections of a body part, in units of its half-size. Y goes from sole to crown. */
type Ring = [height: number, width: number, depth: number, x?: number, z?: number];
type Profile = Ring[];

const head: Profile = [[-1, .20, .30], [-.75, .62, .73], [-.32, .87, .96], [.12, 1, 1], [.53, .92, .93], [.82, .7, .70], [1, .22, .23]];
const chest: Profile = [[-1, .55, .6], [-.65, .71, .78], [-.15, .86, .89], [.33, .99, .98], [.62, 1, .82], [.76, .67, .65], [.84, .34, .44], [1, .31, .38]];
const hips: Profile = [[-1, .35, .49], [-.65, .79, .83], [-.18, .98, .98], [.29, .93, .93], [.68, .76, .79], [1, .62, .65]];
const upperArm: Profile = [[-1, .29, .34, .27], [-.76, .61, .68, .23], [-.26, .78, .84, .14], [.21, .87, .97, -.04], [.55, .80, .92, -.16], [.80, .64, .73, -.25], [1, .24, .29, -.28]];
const forearm: Profile = [[-1, .34, .41, .26, -.22], [-.64, .53, .62, .20, -.17], [-.22, .71, .77, .09, -.08], [.23, .88, .94, -.04], [.53, .8, .85, -.14, .10], [.82, .57, .65, -.19, .18], [1, .26, .3, -.2, .22]];
const hand: Profile = [[-1, .31, .35], [-.75, .6, .76], [-.24, .80, .98], [.16, .98, .93], [.51, .86, .73, 0, .12], [1, .45, .42, 0, .26]];
const thigh: Profile = [[-1, .36, .4], [-.77, .59, .65], [-.30, .72, .81], [.18, .91, .97], [.52, .98, .96], [.78, .83, .79], [1, .42, .42]];
const shin: Profile = [[-1, .33, .39, 0, .12], [-.68, .49, .54, 0, .10], [-.23, .60, .71, 0, .12], [.2, .81, .89, 0, .08], [.51, .93, .96], [.79, .75, .73, 0, -.10], [1, .35, .38, 0, -.16]];
const foot: Profile = [[-1, .84, .92], [-.85, .99, 1], [-.44, 1, .98], [-.10, .91, .85, 0, .07], [.24, .73, .66, 0, .23], [.67, .57, .42, 0, .36], [1, .36, .29, 0, .4]];
const mark: Profile = [[-1, .12, .12], [-.65, .72, .73], [-.16, 1, 1], [.4, .82, .78], [1, .16, .18]];

export interface Mesh {
	vertices: Vec[];
	faces: [number, number, number][];
}

// The same small meshes are reused for every frame, regardless of rig proportions.
function surface(profile: Profile, side = 1): Mesh {
	const sides = 24;
	const vertices: Vec[] = [];
	const faces: Mesh["faces"] = [];
	// Round the corners between sections while keeping the two ends at their measured heights.
	let rings = profile;
	for (let pass = 0; pass < 2; pass++) {
		const smooth = [rings[0]!];
		for (let i = 1; i < rings.length; i++) {
			const a = rings[i - 1]!, b = rings[i]!;
			for (const t of [.25, .75]) {
				const between = (k: number) => (a[k] ?? 0) * (1 - t) + (b[k] ?? 0) * t;
				smooth.push([between(0), between(1), between(2), between(3), between(4)]);
			}
		}
		smooth.push(rings[rings.length - 1]!);
		rings = smooth;
	}
	for (const [height, width, depth, x = 0, z = 0] of rings) {
		for (let i = 0; i < sides; i++) {
			const angle = 2 * Math.PI * i / sides;
			vertices.push([x * side + width * Math.cos(angle), height, z + depth * Math.sin(angle)]);
		}
	}
	const last = vertices.length - sides;
	for (let i = 0; i < sides; i++) {
		const next = (i + 1) % sides;
		for (let ring = 0; ring < last; ring += sides) {
			const a = ring + i, b = ring + next;
			faces.push([a, a + sides, b + sides], [a, b + sides, b]);
		}
		if (i > 0 && i < sides - 1) faces.push([0, i, next], [last, last + next, last + i]);
	}
	return { vertices, faces };
}

const surfaces = new Map<string, Mesh>([["Head", surface(head)], ["UpperTorso", surface(chest)], ["LowerTorso", surface(hips)]]);
for (const [name, profile] of Object.entries({ UpperArm: upperArm, LowerArm: forearm, Hand: hand, UpperLeg: thigh, LowerLeg: shin, Foot: foot })) {
	surfaces.set("Left" + name, surface(profile, -1));
	surfaces.set("Right" + name, surface(profile, 1));
}
export const facingMark = surface(mark);
export function bodySurface(name: string): Mesh | undefined {
	return surfaces.get(name);
}

export function drawSurface(mesh: Mesh, box: Box, tile: Tile, project: (point: Vec) => Vec, forward: Vec, light: Vec): void {
	const points = mesh.vertices.map(([x, y, z]) => add(box.centre, add(scale(box.half[0], x), add(scale(box.half[1], y), scale(box.half[2], z)))));
	const pixels = points.map(project);
	for (const [a, b, c] of mesh.faces) {
		const normal = cross(sub(points[b]!, points[a]!), sub(points[c]!, points[a]!));
		if (dot(normal, forward) >= 0) continue;
		const shade = .55 + .45 * Math.max(0, dot(normal, light) / Math.hypot(...normal));
		const colour = box.colour.map(channel => Math.round(channel * shade)) as Colour;
		tile.triangle(pixels[a]!, pixels[b]!, pixels[c]!, colour);
	}
}
