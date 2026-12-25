// How the note, its rows, its sheets and the paper balls move: the same rules as in the app (`Pendulum.swift` and
// `Overlay.swift`). Lengths are in points of the note, and y points down.
import { Spring } from "./creature.js";

const clamp = (value, low, high) => Math.min(high, Math.max(low, value));

/** A spring as a CSS easing, for what only has to move from here to there. */
export function springy(response, damping) {
  const spring = new Spring(0, response, damping), steps = [0], step = 1 / 60;
  spring.target = 1;
  while (steps.length < 90 && !(Math.abs(spring.value - 1) < 0.002 && Math.abs(spring.velocity) < 0.05)) {
    spring.step(step);
    steps.push(+spring.value.toFixed(4));
  }
  steps[steps.length - 1] = 1;
  const easing = `linear(${steps.join(",")})`;
  return { duration: (steps.length - 1) * step * 1000, easing: CSS.supports("transition-timing-function", easing) ? easing : "ease-out" };
}

const pushes = { landed: 0.6, lightened: -0.45, turned: -0.8 };

/** The note as it hangs from its pin. The more is on it, the longer it is, and the slower and the less it swings. */
export class Pendulum {
  constructor() { this.angle = new Spring(0, 0.62, 0.3); this.length = 150; this.nudges = []; }

  get widest() { return Math.min(0.075, Math.atan(17 / Math.max(this.length, 1))); }
  get isAtRest() { return !this.nudges.length && this.angle.value === 0 && this.angle.velocity === 0; }

  feel(kind, after = 0) { this.nudges.push({ kind, after }); }

  step(time) {
    const { angle, widest } = this;
    angle.response = 0.62 * Math.sqrt(Math.max(this.length, 60) / 220);
    const speed = 2 * Math.PI / angle.response;
    for (const nudge of this.nudges) nudge.after -= time;
    for (const { kind } of this.nudges.filter(({ after }) => after <= 0)) {
      const room = Math.sqrt(Math.max(0, widest ** 2 - angle.value ** 2)) * speed;
      angle.velocity = clamp(angle.velocity + pushes[kind] * widest * speed, -room, room);
    }
    this.nudges = this.nudges.filter(({ after }) => after > 0);
    angle.step(time);
    if (Math.abs(angle.value) < 0.0004 && Math.abs(angle.velocity) < 0.004) angle.value = angle.velocity = 0;
  }
}

const radius = 13, gravity = 1500;

/** The paper balls of one part of the page. They fall, bounce, roll, and push each other. */
export class Desk {
  constructor(element) {
    this.element = element;
    this.balls = [];
    element.addEventListener("pointermove", event => this.push(event), { passive: true });
    element.addEventListener("pointerdown", event => this.push(event, true), { passive: true });
    new ResizeObserver(() => this.settle()).observe(element);
  }

  get isAtRest() { return this.balls.every(ball => ball.isDown); }

  add(ball, unit) {
    this.unit = unit;
    ball.element.style.setProperty("--u", `${unit}px`);
    this.element.append(ball.element);
    this.balls.push(ball);
    // The desk does not fill up for ever.
    if (this.balls.length > 9) this.balls.shift().element.remove();
  }

  get edges() {
    const { element, unit } = this;
    return { right: element.offsetWidth / unit - radius - 3, floor: (element.offsetHeight - Number(element.dataset.ground)) / unit - radius - 2 };
  }

  step(time) {
    const { floor, right } = this.edges;
    // Small steps, so that nothing falls through anything on a slow frame
    for (let left = time; left > 0; left -= 1 / 120) this.move(Math.min(left, 1 / 120), floor, right);
    for (const ball of this.balls) showBall(ball, this.unit);
  }

  move(time, floor, right) {
    for (const ball of this.balls) {
      if (ball.isDown) continue;
      ball.speedY += gravity * time;
      ball.x += ball.speedX * time;
      ball.y += ball.speedY * time;
      if (ball.x < radius || ball.x > right) { ball.x = clamp(ball.x, radius, right); ball.speedX *= -0.6; }
      if (ball.y >= floor) {
        ball.y = floor;
        if (ball.speedY > 70) { ball.speedY *= -0.44; ball.speedX *= 0.8; } else ball.speedY = 0;
        // Crumpled paper does not roll far.
        ball.speedX *= Math.exp(-2.6 * time);
        ball.turn = ball.speedX / radius;
        if (ball.speedY === 0 && Math.abs(ball.speedX) < 5) { ball.speedX = ball.turn = 0; ball.isDown = true; }
      }
      ball.spin += ball.turn * time;
    }
    this.balls.forEach((one, index) => {
      for (const other of this.balls.slice(index + 1)) {
        const x = other.x - one.x, y = other.y - one.y, far = Math.hypot(x, y) || 0.01, deep = radius * 2 - far;
        if (deep <= 0 || one.isDown && other.isDown) continue;
        const [dx, dy] = [x / far, y / far];
        const closing = (one.speedX - other.speedX) * dx + (one.speedY - other.speedY) * dy;
        one.x -= dx * deep / 2; one.y -= dy * deep / 2; other.x += dx * deep / 2; other.y += dy * deep / 2;
        if (closing <= 0) continue;
        const kick = closing * 0.72;
        one.speedX -= kick * dx; one.speedY -= kick * dy; other.speedX += kick * dx; other.speedY += kick * dy;
        one.isDown = other.isDown = false;
      }
    });
  }

  /** The pointer knocks them about. */
  push(event, isTap = false) {
    if (!this.balls.length) return;
    const edge = this.element.getBoundingClientRect();
    const here = { x: (event.clientX - edge.left) / this.unit, y: (event.clientY - edge.top) / this.unit, time: event.timeStamp };
    const { last } = this, passed = last ? (here.time - last.time) / 1000 : 1;
    this.last = here;
    const [speedX, speedY] = passed < 0.1 && passed > 0 ? [(here.x - last.x) / passed, (here.y - last.y) / passed] : [0, 0];
    for (const ball of this.balls) {
      const x = ball.x - here.x, y = ball.y - here.y;
      if (Math.hypot(x, y) > radius + 9 || !isTap && Math.hypot(speedX, speedY) < 60) continue;
      ball.speedX = isTap ? x * 14 : clamp(speedX * 0.6, -700, 700);
      ball.speedY = isTap ? -420 : clamp(speedY * 0.6, -700, 100) - 60;
      ball.isDown = false;
      this.onPush?.();
    }
  }

  /** After the page changed its size */
  settle() {
    if (!this.balls.length) return;
    const { floor, right } = this.edges;
    for (const ball of this.balls) { ball.x = clamp(ball.x, radius, right); ball.y = Math.min(ball.y, floor); ball.isDown = false; }
    this.onPush?.();
  }
}

export function showBall({ element, x, y, crumple, spin }, unit) {
  element.style.setProperty("--frame", Math.round(crumple * 9));
  element.style.transform = `translate(${(x - 140) * unit}px, ${(y - 65) * unit}px) rotate(${spin}rad)`;
}

/** The part of a sheet on one side of the fold. */
function cut(width, height, start, along, side, beside = 0) {
  const corners = [[0, 0], [width + beside, 0], [width + beside, height], [0, height]], kept = [];
  const place = ([x, y]) => ((x - start.x) * along.x + (y - start.y) * along.y) * side;
  corners.forEach((corner, index) => {
    const next = corners[(index + 1) % 4], a = place(corner), b = place(next);
    if (a <= 0) kept.push(corner);
    if (a * b < 0) kept.push([corner[0] + (next[0] - corner[0]) * a / (a - b), corner[1] + (next[1] - corner[1]) * a / (a - b)]);
  });
  return kept.length ? `polygon(${kept.map(([x, y]) => `${x.toFixed(1)}px ${y.toFixed(1)}px`).join(",")})` : "polygon(0 0)";
}

/** A sheet on its way off the pad. The pointer holds its corner, and letting go turns it over or lets it fall back. In pixels. */
export class Peel {
  constructor(width, height, rest) {
    Object.assign(this, { width, height, rest, isHeld: true, end: null });
    this.x = new Spring(rest, 0.5);
    this.y = new Spring(rest * 0.86, 0.5);
  }

  get square() { return this.width ** 2 + this.height ** 2; }
  get progress() { return Math.min(1, (this.x.value * this.width + this.y.value * this.height) / (2 * this.square)); }
  get opacity() { return this.end === "turned" ? clamp((0.94 - this.progress) / 0.28, 0, 1) : 1; }
  get isOver() { return this.end !== null && (this.opacity <= 0 || Math.abs(this.x.value - this.x.target) < 0.5 && Math.abs(this.x.velocity) < 8); }

  pull(x, y) {
    if (!this.isHeld) return;
    this.x.value = this.x.target = Math.max(4, this.rest - x);
    this.y.value = this.y.target = Math.max(4, this.rest * 0.86 - y);
  }

  /** Decided by where the corner is going, not by where it is. A plain click turns the page too. */
  letGo(x, y, speedX, speedY) {
    this.isHeld = false;
    const isClick = Math.abs(x) < 4 && Math.abs(y) < 4;
    [this.x.velocity, this.y.velocity] = isClick ? [0, 0] : [-speedX, -speedY];
    const goal = ((this.x.value + this.x.velocity * 0.099) * this.width + (this.y.value + this.y.velocity * 0.099) * this.height) / this.square;
    this.end = isClick || goal > 0.62 ? "turned" : "back";
    for (const [spring, far, rest] of [[this.x, this.width, this.rest], [this.y, this.height, this.rest * 0.86]]) {
      spring.target = this.end === "turned" ? far * 2.1 : rest;
      if (this.end === "turned") spring.response = 0.9; else spring.damping = 0.72;
    }
  }

  step(time) { if (!this.isHeld) { this.x.step(time); this.y.step(time); } }

  /** Folds the sheet: the front up to the fold, and its back mirrored over the fold. */
  show(front, back) {
    const x = Math.max(0.1, this.x.value), y = Math.max(0.1, this.y.value), far = Math.hypot(x, y), along = { x: x / far, y: y / far };
    const start = { x: this.width - x / 2, y: this.height - y / 2 }, { width, height } = this;
    // The flags stick out of the paper.
    front.style.clipPath = cut(width, height, start, along, 1, width * 0.05);
    back.style.clipPath = cut(width, height, start, along, -1);
    const shift = 2 * (start.x * along.x + start.y * along.y);
    back.style.transform = `matrix(${1 - 2 * along.x ** 2}, ${-2 * along.x * along.y}, ${-2 * along.x * along.y}, ${1 - 2 * along.y ** 2}, ${along.x * shift}, ${along.y * shift})`;
    // The bend is darkest at the fold, catches the light beside it, and is in the shade below the lifted sheet.
    const angle = Math.atan2(along.x, -along.y), line = Math.abs(width * Math.sin(angle)) + Math.abs(height * Math.cos(angle));
    const middle = ((start.x - width / 2) * along.x + (start.y - height / 2) * along.y) + line / 2, bend = Math.min(46, far * 0.3);
    const at = place => `${place.toFixed(1)}px`;
    back.style.setProperty("--shade", `linear-gradient(${angle}rad, #4a35008c ${at(middle)}, #ffffff5c ${at(middle + bend * 0.55)}, #ffffff00 ${at(middle + bend * 1.3)})`);
    front.style.setProperty("--shade", `linear-gradient(${angle}rad, #0000 ${at(middle - bend * 1.6)}, #fff5 ${at(middle - bend * 0.8)}, #4a350066 ${at(middle)})`);
  }
}
