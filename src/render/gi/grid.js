// Probe lattice and static scene volume. One source of truth for JS and WGSL.
import { registerChunk } from '../../core/chunks.js';
import { SOIL } from '../../core/palette.js';
import probesCode from './wgsl/probes.wgsl?raw';
import sceneCode from './wgsl/scene.wgsl?raw';
import lookupCode from './wgsl/lookup.wgsl?raw';
import paramsCode from './wgsl/params.wgsl?raw';

export const NX = 25, NY = 8, NZ = 18, PROBES = NX * NY * NZ;
export const MAX_RAYS = 96;
// The lowest layer sits just above the fight floor: a layer below ground would be 450 wasted probes.
export const ORIGIN = [ - 20, 0.3, - 18 ];
export const SPACING = [ 40 / ( NX - 1 ), 1.5, 28 / ( NZ - 1 ) ];
export const IRR = 8, DEP = 16; // texels per probe, border included
export const IRR_SIZE = [ NX * NY * IRR, NZ * IRR ], DEP_SIZE = [ NX * NY * DEP, NZ * DEP ];
export const VOXEL = 0.25;
export const VOL_MIN = [ - 21, - 1, - 19 ];
export const VOL_DIM = [ 168, 48, 120 ];

const v3 = ( a ) => `vec3f(${ a.map( ( x ) => x.toFixed( 6 ) ).join( ', ' ) })`;

registerChunk( 'gi_grid', /* wgsl */`
const GI_N : vec3i = vec3i(${ NX }, ${ NY }, ${ NZ });
const GI_COUNT : u32 = ${ PROBES }u;
const GI_ORIGIN : vec3f = ${ v3( ORIGIN ) };
const GI_SPACING : vec3f = ${ v3( SPACING ) };
const GI_IRR_SIZE : vec2f = vec2f(${ IRR_SIZE[ 0 ] }.0, ${ IRR_SIZE[ 1 ] }.0);
const GI_DEP_SIZE : vec2f = vec2f(${ DEP_SIZE[ 0 ] }.0, ${ DEP_SIZE[ 1 ] }.0);
const GI_VOL_MIN : vec3f = ${ v3( VOL_MIN ) };
const GI_VOL_SIZE : vec3f = ${ v3( VOL_DIM.map( ( d ) => d * VOXEL ) ) };
const GI_VOL_DIM : vec3u = vec3u(${ VOL_DIM.join( 'u, ' ) }u);
const GI_VOXEL : f32 = ${ VOXEL };
const GI_SOIL_DRY : vec3f = ${ v3( SOIL.dry ) };
const GI_SOIL_DAMP : vec3f = ${ v3( SOIL.damp ) };
` );
registerChunk( 'gi_probes', probesCode );
registerChunk( 'gi_scene', sceneCode );
registerChunk( 'gi_lookup', lookupCode );
registerChunk( 'gi_params', paramsCode );
