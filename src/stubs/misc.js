// Empty stand-ins for the remaining modules.
export async function createDirt() { return { impulse() {}, update() {} }; }
export async function createEnergy() { return { update() {} }; }
export async function createParticles() { return { emit() {}, update() {} }; }
export async function createUI() { return { update() {} }; }
export async function createAudio() { return { update() {} }; }
