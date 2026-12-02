// Draws the light of lib/profile-entry: a black frame, and in it the avatar's picture
// turning into thin strands of light that streak past as the camera pushes in.
//
// The picture becomes the strands; it is never faded out over them. Its bright parts
// flare, each upright column of it is drawn out above and below the avatar (a column keeps
// the colour of the picture's edge there), the columns then narrow to strands with black
// between them, exactly where the strands are, and from there the strands carry the
// picture's own colours out into the frame. Where there is no picture to read, the strands
// are the profile's colours and shoot out from behind the avatar instead.
//
// It is light and not paint: every strand has a white-hot core and a soft coloured halo,
// strands add where they cross (up to white), they sit at three depths so the near ones
// pass faster, and they smear sideways with the camera's pace.
//
// One fragment shader over the whole window. This file has no DOM in it, so the same code
// runs in a worker (profile-entry-light.worker) or, where that cannot be had, on the page.

import {
  PALETTE_SIZE,
  lightAt,
  rushDepth,
  type EntryTimeline,
  type Rgb,
} from "@/lib/profile-entry";

export type LightScene = {
  timeline: EntryTimeline;
  /** The colours of the light, strongest first. */
  palette: Rgb[];
  /** The avatar's picture (its middle square), if it could be read. */
  picture: ImageBitmap | null;
  /** The ring round the avatar: its colour, and where it begins as a fraction of the radius. */
  ring: Rgb;
  ringFrom: number;
  /** The avatar's diameter and the diameter that covers the window, in CSS pixels. */
  size: number;
  cover: number;
  /** The window, in CSS pixels. */
  width: number;
  height: number;
  /** A number from the profile, so each profile's strands fall differently. */
  seed: number;
};

const VERTEX = `#version 300 es
in vec2 corner;
void main() { gl_Position = vec4(corner, 0.0, 1.0); }`;

const FRAGMENT = `#version 300 es
precision highp float;
out vec4 frag;
uniform vec2 uSize;      // the canvas, in its own pixels
uniform float uRadius;   // the avatar's radius before the push, in heights of the window
uniform float uSeed;
uniform float uZoom;     // the camera's push (a logarithm)
uniform float uSpeed;
uniform float uCover;
uniform float uIgnite;
uniform float uGlow;
uniform float uFlash;
uniform float uLight;
uniform float uFlare;    // the picture's bright parts flaring
uniform float uStretch;  // its columns drawn out above and below
uniform float uComb;     // the columns narrowing to strands
uniform float uTint;     // the strands leaving the picture's colours for the palette's
uniform float uShown;    // the picture drawn here at all
uniform float uHasPicture;
uniform float uRingFrom;
uniform vec3 uRing;
uniform sampler2D uPicture;
uniform vec3 uPalette[${PALETTE_SIZE}];

float hash(float n) { return fract(sin(n * 127.1 + uSeed) * 43758.5453); }

vec3 tint(float pick) {
  // The first colours come up most, the last ones only now and then.
  float at = pick * pick * float(${PALETTE_SIZE});
  return uPalette[int(min(at, float(${PALETTE_SIZE - 1})))];
}

// The picture's colour for a column of the avatar (x from -1 to 1) at a height (y from -1
// to 1). Above and below the avatar the column keeps the colour of the picture's edge there.
vec3 column(float x, float y, float blur) {
  float chord = sqrt(max(1.0 - x * x, 0.0)) * uRingFrom;
  vec3 sum = vec3(0.0);
  // Each pixel takes its samples at slightly different heights, so the smear is smooth
  // and not a stack of copies.
  float shift = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
  for (float i = 0.0; i < 10.0; i += 1.0) {
    float at = clamp(y + ((i + shift) / 10.0 - 0.5) * 2.0 * blur, -chord, chord);
    // A long smear reads from a smaller copy of the picture, which is already smooth.
    float coarse = clamp(log2(blur * 224.0 / 10.0 + 1.0), 0.0, 5.0);
    vec4 t = textureLod(uPicture, vec2(x / uRingFrom, -at / uRingFrom) * 0.5 + 0.5, coarse);
    sum += mix(vec3(0.11), t.rgb, t.a);
  }
  return sum / 10.0;
}

// A colour made into light: its hue kept and lifted, so a dark part of the picture is a
// dim coloured strand and not a missing one.
vec3 alight(vec3 c) {
  // More of its colour first: a pale part of the picture would otherwise be plain white light.
  float grey = dot(c, vec3(0.299, 0.587, 0.114));
  c = clamp(mix(vec3(grey), c, 1.8), 0.0, 1.0);
  float top = max(max(c.r, c.g), max(c.b, 0.001));
  return (c / top) * clamp(top, 0.3, 0.82);
}

// One sheet of strands at one distance from the camera.
vec3 strands(vec2 p, float depth, float count, float layer) {
  float grow = exp(uZoom * depth);
  // Where this pixel is among the strands as they stand in the avatar, before any push.
  float xw = p.x / grow;
  float cell = (2.0 * uRadius) / count;
  float colIndex = floor(xw / cell);
  float disc = uRadius * exp(uZoom);
  vec3 sum = vec3(0.0);
  for (float k = -1.0; k <= 1.0; k += 1.0) {
    float id = colIndex + k;
    float key = id * 7.13 + layer * 311.7;
    float xs = (id + 0.5 + (hash(key) - 0.5) * 0.86) * cell;
    // Only as wide as the avatar, and none dead ahead: that one would never leave.
    float inside = smoothstep(uRadius * 1.02, uRadius * 0.8, abs(xs)) * step(cell * 0.3, abs(xs));
    if (inside <= 0.0) continue;
    float dx = abs(xw - xs) * grow;
    float away = abs(xs) * grow;
    // Thin, and smeared sideways by how fast it is crossing the frame.
    float core = (0.0007 + 0.0011 * hash(key + 1.7)) * (0.7 + 0.5 * depth);
    core *= 1.0 + uSpeed * away * 0.4;
    float halo = core * (4.0 + 5.0 * hash(key + 2.3));
    float bright = 0.3 + 0.7 * pow(hash(key + 3.1), 1.6);
    // With a picture the strands come out of its columns as those narrow; without one
    // they shoot up and down from behind the avatar, some sooner and further than others.
    float early = mix(uIgnite, smoothstep(0.05, 0.95, uComb), uHasPicture);
    float lit = smoothstep(hash(key + 4.9) * 0.45, 1.0, early * 1.45);
    float reach = lit * (0.45 + 1.2 * hash(key + 5.5)) * (1.0 + uZoom * 0.6);
    float along = smoothstep(reach, reach * 0.35, abs(p.y)) * (1.0 - 0.35 * smoothstep(0.2, 0.6, abs(p.y)));
    vec3 hue = tint(hash(key + 6.7));
    if (uHasPicture > 0.5) {
      // Its own column of the picture, for as long as the picture holds up to the push.
      vec3 own = alight(column(clamp(xs / uRadius, -0.97, 0.97), p.y / disc, 1.1));
      hue = mix(own, hue, uTint);
    }
    float c = exp(-(dx * dx) / (core * core));
    float h = exp(-dx / halo);
    // The smear spreads the same light over more of the frame, so it dims as it widens.
    float spread = 1.0 / sqrt(1.0 + uSpeed * away * 0.4);
    // Packed together in the avatar they would add up to one white bar: each is dimmer
    // until the push has drawn them apart.
    float apart = clamp(0.24 + 0.2 * grow, 0.24, 1.0);
    float hot = mix(0.45, 0.3, uHasPicture);
    sum += inside * lit * along * bright * spread * apart * (mix(hue, vec3(1.0), hot) * c * 1.5 + hue * h * 0.42);
  }
  return sum;
}

// How much of the picture is left at this pixel as its columns narrow to strands: all of
// it at first, then only what lies on a strand of the middle sheet.
float comb(vec2 p) {
  float grow = exp(uZoom);
  float xw = p.x / grow;
  float cell = (2.0 * uRadius) / 46.0;
  float colIndex = floor(xw / cell);
  float best = 0.0;
  for (float k = -1.0; k <= 1.0; k += 1.0) {
    float id = colIndex + k;
    float key = id * 7.13 + 2.0 * 311.7;
    float xs = (id + 0.5 + (hash(key) - 0.5) * 0.86) * cell;
    float dx = abs(xw - xs) * grow;
    float wide = mix(cell * grow * 0.8, 0.0022, uComb);
    best = max(best, exp(-(dx * dx) / (wide * wide)));
  }
  return mix(1.0, best, smoothstep(0.0, 0.35, uComb));
}

void main() {
  vec2 p = (gl_FragCoord.xy - 0.5 * uSize) / uSize.y;
  float r = length(p);
  float disc = uRadius * exp(uZoom);
  vec3 light = vec3(0.0);
  light += strands(p, 0.72, 34.0, 1.0) * 0.6;
  light += strands(p, 1.0, 46.0, 2.0);
  light += strands(p, 1.38, 26.0, 3.0) * 0.85;

  // The avatar turning into a ball of light. With a picture it is only a breath of it:
  // the picture itself is what turns.
  float ball = disc * 0.95;
  vec3 warm = mix(uPalette[0], vec3(1.0), 0.55);
  float thin = 1.0 / (1.0 + (ball * ball) / 0.03);
  light += warm * uGlow * (1.0 - uHasPicture) * thin * (exp(-(r * r) / (ball * ball)) * 0.9 + exp(-r / (ball * 2.4)) * 0.3);

  // The hit: the whole frame lifts for a moment, most in the middle.
  light += mix(uPalette[0], vec3(1.0), 0.6) * uFlash * (0.07 + 0.5 * exp(-r * r * 5.0));

  light *= uLight;
  // Where light piles up it runs to white instead of clipping to a flat colour.
  light = 1.0 - exp(-light * 1.35);

  // The picture itself, where the avatar is, and its columns drawn out above and below.
  float held = 0.0;
  if (uHasPicture > 0.5 && uShown > 0.0) {
    vec2 a = p / disc;
    float x = clamp(a.x, -1.0, 1.0);
    float chord = sqrt(max(1.0 - x * x, 0.0));
    float beyond = max(abs(a.y) - chord, 0.0);
    // Inside the avatar it is whole; beyond it a column carries as far as it has been drawn.
    // Each column goes its own distance, so their ends are ragged like things shooting out.
    float slot = floor((p.x / exp(uZoom)) / ((2.0 * uRadius) / 46.0));
    float far = uStretch * (1.0 + 3.8 * hash(slot * 7.13 + 2.0 * 311.7 + 5.5));
    float carry = abs(a.x) < 1.0 ? exp(-beyond / (far + 0.0005)) : 0.0;
    // The picture melts upright: by the time its columns narrow, each is one even colour
    // from top to bottom, so there is no blurred face left behind the strands.
    vec3 c = column(x, a.y, uStretch * 1.15);
    // The ring, where the avatar still is; it flares with the bright parts and goes with them.
    float inRing = smoothstep(uRingFrom - 0.012, uRingFrom + 0.012, length(a)) * step(length(a), 1.0);
    c = mix(c, uRing, inRing * (1.0 - smoothstep(0.0, 0.2, uStretch)));
    float lum = dot(c, vec3(0.299, 0.587, 0.114));
    c += c * smoothstep(0.7, 1.0, lum) * uFlare * 0.35;
    // As the columns narrow, what is left of the picture is already light.
    c = mix(c, alight(c), max(uComb, uStretch * 0.6));
    held = carry * comb(p) * uShown;
    light = light * (1.0 - held * (1.0 - uComb)) + c * held;
  }

  float seen = max(light.r, max(light.g, light.b));
  // Over the black it is simply shown; where the black has lifted it is laid over the app as light.
  frag = vec4(min(light, vec3(1.0)), max(uCover, min(seen, 1.0)));
}`;

/** Sets the light up on `gl` and returns the function that draws one moment of it; null if it cannot. */
export function createLight(
  gl: WebGL2RenderingContext,
  scene: LightScene,
): ((ms: number) => void) | null {
  const compile = (type: number, source: string) => {
    const shader = gl.createShader(type);
    if (!shader) return null;
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    return gl.getShaderParameter(shader, gl.COMPILE_STATUS) ? shader : null;
  };
  const vertex = compile(gl.VERTEX_SHADER, VERTEX);
  const fragment = compile(gl.FRAGMENT_SHADER, FRAGMENT);
  const program = gl.createProgram();
  if (!vertex || !fragment || !program) return null;
  gl.attachShader(program, vertex);
  gl.attachShader(program, fragment);
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return null;
  gl.useProgram(program);

  // One triangle that covers the frame.
  const buffer = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const corner = gl.getAttribLocation(program, "corner");
  gl.enableVertexAttribArray(corner);
  gl.vertexAttribPointer(corner, 2, gl.FLOAT, false, 0, 0);

  const at = (name: string) => gl.getUniformLocation(program, name);
  const w = gl.drawingBufferWidth;
  const h = gl.drawingBufferHeight;
  gl.viewport(0, 0, w, h);
  gl.uniform2f(at("uSize"), w, h);
  gl.uniform1f(at("uRadius"), (scene.size * 1.36) / 2 / scene.height);
  gl.uniform1f(at("uSeed"), scene.seed % 1000);
  gl.uniform1f(at("uRingFrom"), scene.ringFrom);
  gl.uniform3f(at("uRing"), scene.ring[0], scene.ring[1], scene.ring[2]);
  const palette = new Float32Array(PALETTE_SIZE * 3);
  for (let i = 0; i < PALETTE_SIZE; i += 1) {
    palette.set(scene.palette[i % scene.palette.length] ?? [1, 1, 1], i * 3);
  }
  gl.uniform3fv(at("uPalette"), palette);

  // The picture, or a single dark texel in its place so the sampler always has something.
  let pictured = false;
  const texture = gl.createTexture();
  gl.activeTexture(gl.TEXTURE0);
  gl.bindTexture(gl.TEXTURE_2D, texture);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  if (scene.picture) {
    try {
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, scene.picture);
      gl.generateMipmap(gl.TEXTURE_2D);
      pictured = true;
    } catch {
      // A picture the page may not read: the strands take the palette's colours instead.
    }
  }
  if (!pictured) {
    const dark = new Uint8Array([28, 28, 28, 255]);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, dark);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  }
  gl.uniform1i(at("uPicture"), 0);
  gl.uniform1f(at("uHasPicture"), pictured ? 1 : 0);

  const u = {
    zoom: at("uZoom"),
    speed: at("uSpeed"),
    cover: at("uCover"),
    ignite: at("uIgnite"),
    glow: at("uGlow"),
    flash: at("uFlash"),
    light: at("uLight"),
    flare: at("uFlare"),
    stretch: at("uStretch"),
    comb: at("uComb"),
    tint: at("uTint"),
    shown: at("uShown"),
  };
  gl.disable(gl.BLEND);
  const depth = rushDepth(scene.size, scene.cover);

  return (ms: number) => {
    const s = lightAt(scene.timeline, depth, ms);
    gl.uniform1f(u.zoom, s.zoom);
    gl.uniform1f(u.speed, s.speed);
    gl.uniform1f(u.cover, s.cover);
    gl.uniform1f(u.ignite, s.ignite);
    gl.uniform1f(u.glow, s.glow);
    gl.uniform1f(u.flash, s.flash);
    gl.uniform1f(u.light, s.light);
    gl.uniform1f(u.flare, s.flare);
    gl.uniform1f(u.stretch, s.stretch);
    gl.uniform1f(u.comb, s.comb);
    gl.uniform1f(u.tint, s.tint);
    gl.uniform1f(u.shown, s.shown);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
}

/** The clock both sides read, so the page and a worker agree on when the press was. */
export const lightNow = (): number => performance.timeOrigin + performance.now();

export type LightMessage =
  | { type: "probe" }
  | { type: "start"; canvas: OffscreenCanvas; scene: LightScene; pressedAt: number }
  /** For looking at one moment of it: stops the clock at `ms`. */
  | { type: "hold"; ms: number };
