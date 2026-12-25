// The creature from the app: drawn by the app's own shader, and moved by the same rules as `Performer.swift`.
// Lengths are in points of the note. Places have y pointing down, and the creature's own parts have y pointing up.
import { creatureShader } from "./creature-shader.js";

const kinds = ["none", "cat", "bunny", "bear", "frog", "dragon"];
const outfits = ["none", "hat", "bow", "scarf", "glasses", "sunglasses"];
export const furs = { cat: "#E8964A", bunny: "#E9E1DA", bear: "#9A6540", frog: "#74B84A", dragon: "#8A6BD1" };

/** The size of its picture, and where its feet are in there. Room for ears, a ball above it, and its shadow below. */
export const view = { width: 120, height: 158, x: 58, y: 98 };

const rgba = hex => [1, 3, 5].map(at => parseInt(hex.slice(at, at + 2), 16) / 255).concat(0);

// MARK: Drawing

/** One WebGL canvas draws every creature on the page, and is copied to where it is shown. */
class Studio {
  static async open() {
    const canvas = document.createElement("canvas");
    const gl = canvas.getContext("webgl2", { alpha: true, antialias: false, powerPreference: "high-performance" });
    if (!gl) throw new Error("no WebGL 2");
    const info = gl.getExtension("WEBGL_debug_renderer_info");
    const name = info ? String(gl.getParameter(info.UNMASKED_RENDERER_WEBGL)) : "";
    // Without a graphics chip this takes seconds, and Direct3D takes very long to prepare it.
    if (/swiftshader|llvmpipe|software|direct3d/i.test(name)) throw new Error("too slow here");
    const program = gl.createProgram();
    const corners = `#version 300 es
      uniform vec2 c_size; out vec2 at;
      void main() { vec2 uv = vec2(gl_VertexID & 1, gl_VertexID >> 1); gl_Position = vec4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0, 1); at = uv * c_size; }`;
    for (const [type, text] of [[gl.VERTEX_SHADER, corners], [gl.FRAGMENT_SHADER, creatureShader]]) {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, text);
      gl.compileShader(shader);
      gl.attachShader(program, shader);
    }
    gl.linkProgram(program);
    // The page stays usable while the browser prepares it.
    const parallel = gl.getExtension("KHR_parallel_shader_compile");
    if (parallel) while (!gl.getProgramParameter(program, parallel.COMPLETION_STATUS_KHR)) await new Promise(done => setTimeout(done, 40));
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
      const logs = gl.getAttachedShaders(program).map(shader => gl.getShaderInfoLog(shader)).join("\n");
      throw new Error(gl.getProgramInfoLog(program) + logs);
    }
    return new Studio(canvas, gl, program);
  }

  constructor(canvas, gl, program) {
    Object.assign(this, { canvas, gl, looks: 4 });
    gl.useProgram(program);
    this.places = {};
    const count = gl.getProgramParameter(program, gl.ACTIVE_UNIFORMS);
    for (let index = 0; index < count; index++) {
      const { name } = gl.getActiveUniform(program, index);
      this.places[name] = gl.getUniformLocation(program, name);
    }
    canvas.addEventListener("webglcontextlost", () => { this.isLost = true; });
  }

  draw(plush, target) {
    const { gl, canvas } = this;
    if (this.isLost || !target.width) return false;
    if (canvas.width !== target.width || canvas.height !== target.height) {
      [canvas.width, canvas.height] = [target.width, target.height];
      gl.viewport(0, 0, canvas.width, canvas.height);
    }
    gl.uniform2f(this.places.c_size, view.width, view.height);
    gl.uniform1i(this.places.c_looks, this.looks);
    for (const [name, value] of Object.entries(plush)) {
      const place = this.places[`c_${name}`];
      if (!place) continue;
      if (typeof value === "number") gl.uniform1f(place, value);
      else gl[`uniform${value.length}fv`](place, value);
    }
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    const context = target.getContext("2d");
    context.clearRect(0, 0, target.width, target.height);
    context.drawImage(canvas, 0, 0);
    return true;
  }
}

let studio;
export const openStudio = () => (studio ??= Studio.open());

// MARK: Moving

export class Spring {
  constructor(value, response = 0.3, damping = 1) {
    Object.assign(this, { value, target: value, velocity: 0, response, damping });
  }
  step(time) {
    const speed = 2 * Math.PI / this.response;
    for (let left = time; left > 0; left -= 1 / 240) {
      const part = Math.min(left, 1 / 240);
      this.velocity += (speed * speed * (this.target - this.value) - 2 * this.damping * speed * this.velocity) * part;
      this.value += this.velocity * part;
    }
  }
  get isAtRest() { return Math.abs(this.value - this.target) < 0.006 && Math.abs(this.velocity) < 0.02; }
}

const tip = { x: -24, y: 42 };
export const hold = 66;
const clamp = (value, low, high) => Math.min(high, Math.max(low, value));

/** What it does, moment by moment. There is one queue, so it never does two things at once. */
export class Performer {
  /**
   * @param scene Tells where things are now: `home`, `lines(id)` of a title and `row(id)`, or nothing if a row is gone.
   * @param on What it is called with: ink(id, part), struck(id), torn(id), thrown(id), cheered().
   */
  constructor(scene, on) {
    Object.assign(this, { scene, on, jobs: [], steps: [], now: null, clock: 0, height: 0, spot: "home", smile: 0, blink: null, pointer: null });
    this.position = { ...scene.home };
    this.start = this.position;
    this.springs = {
      squash: new Spring(1, 0.24, 0.42), lean: new Spring(0, 0.25, 0.8),
      leftX: new Spring(-12.5, 0.17, 0.8), leftY: new Spring(10, 0.17, 0.8),
      rightX: new Spring(12.5, 0.17, 0.8), rightY: new Spring(10, 0.17, 0.8),
      pen: new Spring(0, 0.16), gazeX: new Spring(0, 0.22), gazeY: new Spring(0, 0.22), lids: new Spring(1, 0.3),
      wag: new Spring(0, 0.9, 0.22), lie: new Spring(1, 0.5), perk: new Spring(0.35, 0.45),
      breath: new Spring(0, 1.3, 0.6), ear: new Spring(0, 0.16, 0.3),
    };
  }

  get isIdle() { return !this.now && !this.steps.length && !this.jobs.length && this.spot === "home"; }
  get isAtRest() { return this.isIdle && this.smile <= 0 && this.blink === null && Object.values(this.springs).every(spring => spring.isAtRest); }

  strike(id) { this.jobs.push({ kind: "strike", id }); }
  toss(id) { this.jobs.push({ kind: "toss", id }); }
  cheer() { this.jobs.push({ kind: "cheer" }); }
  notice() { if (this.isIdle) this.jobs.push({ kind: "notice" }); }
  cancel(id) {
    this.jobs = this.jobs.filter(job => job.id !== id);
    if (this.job?.id !== id) return;
    this.steps = [];
    if (this.now?.kind !== "hop") this.now = null;
    this.job = null;
  }
  pet() {
    this.smile = 1.1;
    if (!this.isIdle) return;
    this.springs.squash.velocity -= 2.2;
    this.springs.wag.velocity += 9;
    this.springs.ear.velocity += 14;
  }
  startBlinking() { this.blink ??= 0; }
  stir() {
    if (!this.isIdle) return;
    this.springs.wag.velocity += 7;
    this.springs.ear.velocity += 16;
    this.springs.breath.velocity += 5;
  }

  step(time) {
    this.clock += this.now?.kind === "hold" || !this.jobs.length ? time : time * 1.5;
    this.smile = Math.max(0, this.smile - time);
    if (!this.now) this.begin();
    if (this.now) {
      const now = this.now;
      this.perform(now);
      now.isOld = true;
    } else if (this.spot === "home") this.position = { ...this.scene.home };
    this.look();
    if (this.blink !== null) this.blink = this.blink + time > 0.17 ? null : this.blink + time;
    for (const spring of Object.values(this.springs)) spring.step(time);
  }

  begin() {
    while (!this.steps.length && this.jobs.length) {
      const job = this.job = this.jobs.shift(), { id } = job;
      const risen = this.spot === "home" && this.springs.lie.value > 0 ? [{ kind: "rise" }] : [];
      const isHere = id === undefined || this.scene.row(id);
      if (job.kind === "strike" && isHere) this.steps = [...risen, { kind: "hop", to: "title", id }, { kind: "ready", id }, { kind: "write", id }];
      else if (job.kind === "toss" && isHere) this.steps = [...risen, { kind: "hop", to: "row", id }, { kind: "grab", id }, { kind: "hold", id }, { kind: "fling", id }];
      else if (job.kind === "cheer") this.steps = [...(this.spot === "home" ? risen : [{ kind: "hop", to: "home" }]), ...[14, 14, 9].map(high => ({ kind: "bounce", high }))];
      else if (job.kind === "notice") this.steps = [{ kind: "attend" }];
    }
    if (!this.steps.length) {
      this.job = null;
      this.rest();
      if (this.spot === "home") return;
      this.steps = [{ kind: "hop", to: "home" }];
    }
    this.now = this.steps.shift();
    this.clock = 0;
    this.start = { ...this.position };
  }

  rest() {
    const { springs } = this;
    if (this.spot === "home") { springs.lie.response = 0.5; springs.lie.target = 1; }
    springs.perk.target = this.smile > 0 || this.pointer ? 1 : 0.35;
    this.reach(-12.5, 10, 12.5, 10);
    springs.squash.target = 1;
    springs.lean.target = 0;
    springs.pen.target = 0;
  }

  reach(...ends) { ["leftX", "leftY", "rightX", "rightY"].forEach((name, index) => { this.springs[name].target = ends[index]; }); }

  place({ to, id }) {
    if (to === "home") return this.scene.home;
    if (to === "title") {
      const line = this.scene.lines(id)?.[0];
      return line && { x: line.x - 4 - tip.x, y: line.y + line.height / 2 + 1.5 + tip.y };
    }
    const row = this.scene.row(id);
    return row && { x: row.x + row.width / 2 + 38, y: row.y + row.height - 2 };
  }

  perform(now) {
    const { springs, clock } = this;
    const done = () => { this.now = null; };
    switch (now.kind) {
      case "rise":
        springs.lie.response = 0.26;
        springs.lie.target = 0;
        this.reach(-14, 14, 14, 14);
        if (springs.lie.value < 0.03) done();
        break;
      case "attend":
        if (!now.isOld) { springs.ear.velocity += 16; springs.wag.velocity += 9; }
        springs.perk.target = 1;
        if (clock >= 1.1 || this.jobs.length) done();
        break;
      case "hop": {
        const end = this.place(now) ?? this.position, { start } = this;
        const far = Math.hypot(end.x - start.x, end.y - start.y);
        const arrive = () => {
          this.position = { ...end };
          this.height = 0;
          springs.lean.target = 0;
          springs.squash.target = 1;
          this.spot = now.to;
          done();
        };
        if (far < 1) return arrive();
        if (clock < 0.07) { springs.squash.target = 0.84; return; }
        const part = Math.min(1, (clock - 0.07) / (0.28 + Math.min(0.24, far / 900)));
        this.position = { x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part };
        this.height = Math.min(44, 18 + far * 0.10) * 4 * part * (1 - part);
        springs.squash.target = 1.07;
        springs.lean.target = clamp((end.x - start.x) * 0.0016, -0.16, 0.16) * (1 - part);
        springs.pen.target = now.to === "title" ? 1 : 0;
        if (now.to === "title") this.reach(-19, 33, 13, 14); else this.reach(-15, 24, 15, 24);
        if (part === 1) {
          springs.squash.velocity = now.to === "title" ? -2.5 : -5.5;
          arrive();
        }
        break;
      }
      case "ready": {
        const line = this.scene.lines(now.id)?.[0];
        if (line) this.standAt(line, 0);
        if (clock >= 0.09) done();
        break;
      }
      case "write": {
        const lines = this.scene.lines(now.id);
        const finish = () => { this.on.ink(now.id, 1); this.on.struck(now.id); done(); };
        if (!lines?.length) return finish();
        const { line, along, ink, isOver } = stroke(lines, clock);
        this.standAt(lines[line], along);
        springs.rightY.target = 13 + 3 * Math.sin(clock * 26);
        this.on.ink(now.id, ink);
        if (isOver) finish();
        break;
      }
      case "grab":
        this.reach(-9, 3, 9, 3);
        springs.squash.target = 0.86;
        if (clock >= 0.13) { this.on.torn(now.id); done(); }
        break;
      case "hold":
        this.reach(-15, 47, 15, 47);
        springs.squash.target = 1.03;
        if (clock >= 0.5) done();
        break;
      case "fling":
        if (!now.isOld) {
          this.on.thrown(now.id);
          this.reach(-19, 30, 19, 30);
          springs.squash.velocity += 3;
          this.smile = 0.7;
        }
        springs.squash.target = 1;
        if (clock >= 0.16) done();
        break;
      case "bounce": {
        this.smile = Math.max(this.smile, 0.6);
        this.reach(-15, 47, 15, 47);
        const part = Math.min(1, clock / (0.20 + now.high * 0.012));
        this.height = now.high * 4 * part * (1 - part);
        this.position = { ...this.scene.home };
        if (part === 1) {
          springs.squash.velocity = -4;
          if (this.steps.length === 2) this.on.cheered();
          done();
        }
      }
    }
  }

  /** Stands so that its pen is on this place of the line. */
  standAt(line, along) {
    const tall = this.springs.squash.value;
    this.position = { x: line.x - 4 + along - tip.x / Math.sqrt(tall), y: line.y + line.height / 2 + 1.5 + tip.y * tall };
  }

  look() {
    let x = 0, y = 0;
    const { now, position, pointer } = this;
    if (now?.kind === "write") [x, y] = [-0.9, 0.7];
    else if (now?.kind === "hold") y = 1;
    else if (now?.kind === "grab") y = -1;
    else if (now?.kind === "hop") {
      const end = this.place(now);
      if (end) [x, y] = [(end.x - position.x) / 60, (position.y - end.y) / 60];
    } else if (pointer) [x, y] = [(pointer.x - position.x) / 70, (position.y - 30 - pointer.y) / 70];
    const far = Math.max(1, Math.hypot(x, y));
    this.springs.gazeX.target = x / far;
    this.springs.gazeY.target = y / far;
  }

  plush(look, scale) {
    const value = name => this.springs[name].value;
    return {
      fur: rgba(look.fur ?? furs[look.creature]), cloth: rgba(look.pin), inkwell: rgba(look.pen),
      feet: [view.x, view.y], view: [view.width, view.height],
      gaze: [value("gazeX"), value("gazeY")], left: [value("leftX"), value("leftY")], right: [value("rightX"), value("rightY")],
      tip: [tip.x, tip.y], scale, squash: clamp(value("squash"), 0.7, 1.25), lean: value("lean"),
      open: clamp(value("lids") * (this.blink === null ? 1 : Math.abs(this.blink / 0.17 * 2 - 1)), 0, 1),
      happy: this.smile > 0 ? 1 : 0, pen: clamp(value("pen"), 0, 1),
      kind: kinds.indexOf(look.creature), outfit: Math.max(0, outfits.indexOf(look.outfit)), height: this.height,
      wag: clamp(value("wag"), -4, 4), lie: clamp(value("lie"), 0, 1), perk: clamp(value("perk"), 0, 1),
      breath: clamp(value("breath"), -0.5, 1.5), twitch: clamp(value("ear"), -1, 1),
    };
  }
}

/** Where the pen is after some time: the line, how far along it, and how much of all lines is crossed out. */
function stroke(lines, time) {
  const lengths = lines.map(line => line.width + 8), total = lengths.reduce((sum, length) => sum + length, 0);
  let done = 0;
  for (const [index, length] of lengths.entries()) {
    const writing = Math.max(0.16, length / 560);
    if (time < writing) {
      const part = time / writing, eased = part * part * (3 - 2 * part);
      return { line: index, along: length * eased, ink: (done + length * eased) / total, isOver: false };
    }
    time -= writing;
    done += length;
    if (index + 1 === lengths.length) break;
    if (time < 0.11) {
      const part = time / 0.11, from = lines[index].x + length, next = lines[index + 1].x;
      return part < 0.5 ? { line: index, along: length + (next - from) * part, ink: done / total, isOver: false }
        : { line: index + 1, along: (from - next) * (1 - part), ink: done / total, isOver: false };
    }
    time -= 0.11;
  }
  return { line: lengths.length - 1, along: lengths.at(-1), ink: 1, isOver: true };
}
