// The volcanic caldera: sky, sun, parallax-mapped cracked ground, ruins, rim mountains.
// Geometry is drawn by raw WGSL passes in the 'gbuffer' phase (after three.js, so fighters occlude it early).
import { registerChunk } from '../../core/chunks.js';
import common from './common.wgsl?raw';
import lightingSource from '../../render/lighting/lighting.wgsl?raw';
import { createSky } from './sky.js';
import { bakeTextures } from './textures.js';
import { createGround } from './ground.js';
import { createProps } from './props.js';
import { createFar } from './far.js';

registerChunk( 'arena', common );

// read-only look at the core shader, see TRUE_HEIGHT_OFF in common.wgsl
export const HEIGHT_OFF_SAFE = /contactShadow\(\s*P\s*\+/.test( lightingSource ) ? 0 : 1;

export async function createArena( engine ) {

	engine.sun.dir.set( 0.42, 0.36, - 0.83 ).normalize();
	engine.sun.color.setRGB( 9.5, 6.3, 3.9 );
	engine.exposure = 1;

	const textures = await bakeTextures( engine );
	await createSky( engine );
	const [ ground, props, far ] = [ await createGround( engine, textures, HEIGHT_OFF_SAFE ), await createProps( engine, textures, HEIGHT_OFF_SAFE ), await createFar( engine ) ];

	// near to far, so later layers are mostly depth-rejected before shading
	engine.addPass( 'gbuffer', 'arena', ( pass ) => {

		props.draw( pass );
		ground.draw( pass );
		far.draw( pass );

	} );

	return { triangles: { ground: ground.triangles, props: props.triangles }, update() {} };

}
