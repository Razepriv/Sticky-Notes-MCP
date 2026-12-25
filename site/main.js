import { Performer, hold, openStudio, view } from "./creature.js";
import { Desk, Peel, Pendulum, showBall, springy } from "./physics.js";

const isStill = matchMedia("(prefers-reduced-motion: reduce)");
/** The app waits five seconds before it clears an approved item. Here it is shorter. */
const undoTime = 2600;

/** How rows make room and close up, and how a new one lands in the space for it, in seconds after that has opened. */
const sliding = springy(0.4, 0.74), landing = springy(0.26, 0.66), delay = 0.22;

const desks = new Map();
const deskOf = element => {
  if (!desks.has(element)) desks.set(element, new Desk(element));
  return desks.get(element);
};

/** The pin and pen of each ready-made style, for what the creature wears and writes with. */
const styles = {
  classic: { pin: "#CC0E0D", pen: "#26307A" },
  ivory: { pin: "#B08B52", pen: "#2F3A4C" },
  stone: { pin: "#59616C", pen: "#2F3A4C" },
  sage: { pin: "#58755F", pen: "#2B4536" },
  slate: { pin: "#C3C8CF", pen: "#DCE4EC" },
};

/** A paper note in the page. The words are there without any of this. */
class Note {
  constructor(element) {
    this.element = element;
    this.list = element.querySelector(".items");
    this.count = element.querySelector(".count");
    this.photo = element.querySelector(".creature img");
    this.canvas = element.querySelector(".creature canvas");
    this.desk = deskOf(element.closest("[data-ground]"));
    this.desk.onPush = () => this.wake();
    this.pendulum = new Pendulum();
    this.watchCorner(element.querySelector(".corner"));
    this.originals = [...this.list.children].map(row => row.cloneNode(true));
    this.timers = new Map();
    this.fine = 1;
    this.performer = new Performer({
      home: { x: 204, y: 0 },
      lines: id => this.lines(id),
      row: id => { const row = this.row(id); return row && this.box(row.getBoundingClientRect()); },
    }, {
      ink: (id, part) => this.row(id)?.style.setProperty("--ink", part),
      struck: () => {},
      torn: id => this.tear(id),
      thrown: () => this.throwBall(),
      cheered: () => {},
    });
    this.list.addEventListener("click", event => this.click(event));
    element.addEventListener("click", event => { if (event.target.closest(".again")) this.fill(); });
    element.querySelector(".creature").addEventListener("click", () => { this.performer.pet(); this.wake(); });
    new IntersectionObserver(([entry]) => {
      this.isSeen = entry.isIntersecting;
      if (this.isSeen) this.wake();
    }, { rootMargin: "80px" }).observe(element);
    new ResizeObserver(() => { this.fit(); this.wake(); }).observe(element);
    this.prepare();
    this.recount();
  }

  // MARK: Where things are, in points of the note

  get unit() { return this.element.offsetWidth / 252; }
  /** Its top left corner on the screen, as if it hung straight. The pin stays where it is. */
  get flatEdge() {
    const pin = this.element.querySelector(".middle").getBoundingClientRect(), { unit } = this;
    return { left: pin.left - 126 * unit, top: pin.top - 14 * unit };
  }
  box(rect) {
    const edge = this.flatEdge, { unit } = this;
    return { x: (rect.left - edge.left) / unit, y: (rect.top - edge.top) / unit, width: rect.width / unit, height: rect.height / unit };
  }
  row(id) { return this.list.querySelector(`[data-id="${id}"]:not(.is-gone)`); }
  lines(id) {
    const title = this.row(id)?.querySelector(".title span");
    return title && [...title.getClientRects()].map(rect => this.box(rect));
  }
  get rows() { return [...this.list.querySelectorAll("li:not(.is-gone)")]; }
  get look() { return { creature: this.element.dataset.creature, outfit: this.element.dataset.wears, ...styles[this.element.dataset.style] }; }

  // MARK: The list

  prepare() {
    for (const row of this.list.children) {
      row.dataset.id ||= `${Math.random()}`.slice(2);
      const title = row.querySelector(".title");
      if (!title.querySelector("span")) {
        const words = document.createElement("span");
        words.textContent = title.textContent;
        title.replaceChildren(words);
      }
    }
  }

  recount() {
    const waiting = this.rows.filter(row => !row.classList.contains("is-done")).length;
    this.count.textContent = `${waiting} waiting`;
    this.element.dispatchEvent(new CustomEvent("recount", { bubbles: true, detail: { note: this } }));
  }

  click(event) {
    const row = event.target.closest("li"), button = event.target.closest("button");
    if (!row || !button) return;
    if (row.classList.contains("is-done")) this.undo(row); else this.approve(row);
  }

  approve(row) {
    const { id } = row.dataset;
    row.classList.add("is-done");
    row.querySelector(".box").setAttribute("aria-pressed", "true");
    row.querySelector(".status").dataset.before ??= row.querySelector(".status").textContent;
    row.querySelector(".status").textContent = `${row.querySelector(".status").textContent.split(",")[0]}, approved`;
    const undo = document.createElement("button");
    undo.className = "undo";
    undo.textContent = "Undo";
    row.append(undo);
    this.recount();
    if (isStill.matches || !this.isDrawn) {
      row.style.setProperty("--ink", 1);
      this.timers.set(id, setTimeout(() => this.remove(row), undoTime));
    } else {
      this.performer.strike(id);
      this.timers.set(id, setTimeout(() => { undo.remove(); this.performer.toss(id); this.wake(); }, undoTime));
      this.wake();
    }
  }

  undo(row) {
    if (!row.querySelector(".undo")) return;
    clearTimeout(this.timers.get(row.dataset.id));
    this.performer.cancel(row.dataset.id);
    row.classList.remove("is-done");
    row.style.removeProperty("--ink");
    row.querySelector(".undo").remove();
    row.querySelector(".box").setAttribute("aria-pressed", "false");
    const status = row.querySelector(".status");
    status.textContent = status.dataset.before;
    this.recount();
    this.wake();
  }

  remove(row) {
    if (!row.isConnected || row.classList.contains("is-gone")) return;
    const high = row.offsetHeight;
    row.classList.add("is-gone");
    row.inert = true;
    this.pendulum.feel("lightened", 0.3);
    const end = () => {
      row.remove();
      if (this.rows.length) return;
      this.element.classList.add("is-clear");
      if (!isStill.matches) this.performer.cheer();
      this.wake();
    };
    if (isStill.matches) return end();
    row.animate([{ height: `${high}px` }, { height: "0px" }], { ...sliding, fill: "forwards" }).onfinish = end;
    this.wake();
  }

  fill() {
    this.element.classList.remove("is-clear");
    this.list.replaceChildren(...this.originals.map(row => row.cloneNode(true)));
    this.prepare();
    this.recount();
    this.performer.notice();
    this.wake();
    this.list.querySelector("button")?.focus({ preventScroll: true });
  }

  /** Something new is on the note. */
  add(row) {
    this.originals.unshift(row.cloneNode(true));
    if (this.element.classList.contains("is-clear")) return;
    this.list.prepend(row);
    this.prepare();
    this.recount();
    if (isStill.matches) return;
    const high = row.offsetHeight;
    row.animate([{ height: "0px" }, { height: `${high}px` }], sliding);
    row.animate([{ opacity: 0, transform: "scale(1.14) rotate(-2.5deg)" }, { opacity: 1, transform: "none" }], { ...landing, delay: delay * 1000, fill: "backwards" });
    this.pendulum.feel("landed", delay + 0.14);
    this.performer.notice();
    this.wake();
  }

  // MARK: The ball

  tear(id) {
    const row = this.row(id);
    if (!row) return;
    const place = this.box(row.getBoundingClientRect());
    const element = document.createElement("div");
    element.className = "ball";
    element.setAttribute("aria-hidden", "true");
    this.element.append(element);
    this.ball = { element, x: 126, y: place.y + place.height / 2, crumple: 0, spin: 0 };
    this.remove(row);
  }

  throwBall() {
    const { ball, desk } = this;
    if (!ball) return;
    this.ball = null;
    // From the note to the part of the page it is on, where it stays
    const edge = this.flatEdge, ground = desk.element.getBoundingClientRect(), { unit } = this;
    ball.x += (edge.left - ground.left) / unit;
    ball.y += (edge.top - ground.top) / unit;
    Object.assign(ball, { crumple: 1, speedX: (Math.random() - 0.62) * 260, speedY: -330, turn: (Math.random() - 0.5) * 14 });
    ball.element.dataset.style = this.element.dataset.style;
    desk.add(ball, unit);
    this.element.dispatchEvent(new Event("thrown"));
  }

  moveBall(time) {
    const { ball, performer } = this;
    if (!ball) return;
    ball.crumple = Math.min(1, ball.crumple + time / 0.42);
    const pull = Math.min(1, time * 11);
    ball.x += (performer.position.x - ball.x) * pull;
    ball.y += (performer.position.y - hold - ball.y) * pull;
    showBall(ball, this.unit);
  }

  // MARK: Turning the page

  /** The other page of the pad: a star for each day the note was cleared. */
  get stars() {
    let page = this.element.querySelector(".stars");
    if (page) return page;
    const now = new Date(), today = now.getDate(), first = new Date(now.getFullYear(), now.getMonth(), 1).getDay();
    const days = new Date(now.getFullYear(), now.getMonth() + 1, 0).getDate();
    page = document.createElement("div");
    page.className = "stars";
    const name = document.createElement("p"), grid = document.createElement("div"), note = document.createElement("p");
    name.className = "month";
    name.textContent = now.toLocaleString("en", { month: "long" });
    grid.setAttribute("aria-hidden", "true");
    for (let day = 1 - first; day <= days; day++) {
      const cell = document.createElement("span");
      if (day > 0) cell.textContent = day;
      if (day > 0 && day < today && (day * 7 + first) % 5 < 3) cell.className = "is-star";
      if (day === today) cell.className = "is-today";
      if (day > today) cell.className = "is-later";
      grid.append(cell);
    }
    note.className = "small";
    note.textContent = "A star for each day you clear the note.";
    page.append(name, grid, note);
    this.element.querySelector(".clear").after(page);
    return page;
  }

  /** Not while the creature is at work: its row would be gone. */
  get canTurn() { return !this.peel && !this.ball && !this.rows.some(row => row.classList.contains("is-done")); }

  turnPage() {
    const { stars, element } = this, isStars = element.classList.toggle("is-stars");
    stars.toggleAttribute("inert", !isStars);
    element.querySelector(".corner").setAttribute("aria-label", isStars ? "Turn back to the list" : "Turn the page");
  }

  startPeeling() {
    const { element } = this, width = element.offsetWidth, height = element.offsetHeight;
    const leaf = document.createElement("div"), front = document.createElement("div"), back = document.createElement("div");
    leaf.className = "leaf";
    leaf.inert = true;
    leaf.setAttribute("aria-hidden", "true");
    leaf.style.height = `${height}px`;
    front.className = "front";
    back.className = "back";
    for (const part of element.querySelectorAll(":scope > .sheet:not(.is-next), :scope > .count, :scope > .items, :scope > .clear, :scope > .stars")) {
      const copy = part.cloneNode(true);
      front.append(copy);
    }
    leaf.append(front, back);
    // The copy keeps showing the page it was copied from.
    leaf.classList.toggle("is-stars", element.classList.contains("is-stars"));
    this.turnPage();
    element.append(leaf);
    this.peel = Object.assign(new Peel(width, height, 41 * this.unit), { leaf, front, back });
    this.peel.show(front, back);
    this.wake();
  }

  movePeel(time) {
    const { peel } = this;
    if (!peel) return;
    peel.step(time);
    peel.show(peel.front, peel.back);
    peel.leaf.style.opacity = peel.opacity;
    // The pad gives way as the last of the sheet comes off it.
    if (peel.end === "turned" && peel.progress > 0.5 && !peel.hasLeft) { peel.hasLeft = true; this.pendulum.feel("turned"); this.element.dispatchEvent(new Event("turned")); }
    if (!peel.isOver) return;
    if (peel.end === "back") this.turnPage();
    peel.leaf.remove();
    this.peel = null;
  }

  watchCorner(corner) {
    let from = null, last = null;
    const speed = { x: 0, y: 0 };
    corner.addEventListener("pointerdown", event => {
      if (event.button || !this.canTurn || isStill.matches) return;
      event.preventDefault();
      corner.setPointerCapture(event.pointerId);
      from = last = { x: event.clientX, y: event.clientY, time: event.timeStamp };
      speed.x = speed.y = 0;
      this.startPeeling();
    });
    corner.addEventListener("pointermove", event => {
      if (!from) return;
      const passed = Math.max(1, event.timeStamp - last.time) / 1000;
      speed.x = speed.x * 0.4 + (event.clientX - last.x) / passed * 0.6;
      speed.y = speed.y * 0.4 + (event.clientY - last.y) / passed * 0.6;
      last = { x: event.clientX, y: event.clientY, time: event.timeStamp };
      this.peel?.pull(last.x - from.x, last.y - from.y);
      this.wake();
    });
    const end = event => {
      if (!from) return;
      if (event.timeStamp - last.time > 90) speed.x = speed.y = 0;
      this.peel?.letGo(last.x - from.x, last.y - from.y, speed.x, speed.y);
      from = null;
      this.wake();
    };
    corner.addEventListener("pointerup", end);
    corner.addEventListener("pointercancel", end);
    // From the keyboard, or without motion
    corner.addEventListener("click", event => {
      if (event.detail && !isStill.matches || !this.canTurn) return;
      if (isStill.matches) return this.turnPage();
      this.startPeeling();
      this.peel.letGo(0, 0, 0, 0);
    });
  }

  // MARK: The creature

  fit() {
    const scale = Math.min(devicePixelRatio || 1, 2) * this.unit * this.fine;
    this.scale = scale;
    const width = Math.round(view.width * scale), height = Math.round(view.height * scale);
    // Giving a canvas a size empties it, so only when it is a new one
    if (this.canvas.width !== width || this.canvas.height !== height) Object.assign(this.canvas, { width, height });
  }

  async bringToLife() {
    this.studio = await openStudio();
    this.fit();
    if (!this.draw()) return;
    this.isDrawn = true;
    this.element.classList.add("is-alive");
    this.wake();
  }

  draw() {
    const { position, height } = this.performer;
    this.canvas.style.transform = `translate(${(position.x - view.x) * this.unit}px, ${(position.y - height - view.y) * this.unit}px)`;
    return this.studio.draw(this.performer.plush(this.look, this.scale), this.canvas);
  }

  get isPaperAtRest() { return !this.ball && !this.peel && this.pendulum.isAtRest && this.desk.isAtRest; }

  wake() {
    if (this.isAwake || !this.isSeen || document.hidden || !this.isDrawn && this.isPaperAtRest) return;
    this.isAwake = true;
    let last = performance.now(), slow = 0, quick = 0;
    const frame = now => {
      const passed = (now - last) / 1000, time = Math.min(0.05, passed);
      last = now;
      // Better again after a while, but not over and over
      quick = passed < 0.02 ? quick + 1 : 0;
      if (quick > 90 && this.studio?.looks < 4 && (this.raises ??= 0) < 2) { this.raises++; quick = 0; this.studio.looks = 4; this.fine = 1; this.fit(); }
      // Fewer looks at each pixel, and then fewer pixels, where the graphics chip cannot keep up
      if (this.isDrawn) slow = passed > 0.1 ? slow + 5 : passed > 0.028 ? slow + 1 : Math.max(0, slow - 1);
      if (slow > 14) {
        slow = 0;
        if (this.studio.looks > 1) this.studio.looks /= 2;
        else if (this.fine > 0.5) { this.fine *= 0.7; this.fit(); }
        else if (passed > 0.1) giveUp();
      }
      if (!isStill.matches && this.isDrawn) this.performer.step(time);
      this.moveBall(time);
      this.movePeel(time);
      this.desk.step(time);
      this.pendulum.length = this.element.offsetHeight / this.unit;
      this.pendulum.step(time);
      this.element.style.rotate = this.pendulum.isAtRest ? "" : `${-this.pendulum.angle.value}rad`;
      if (this.isDrawn) this.draw();
      const isBusy = !isStill.matches && (this.isDrawn && !this.performer.isAtRest || !this.isPaperAtRest);
      if (isBusy && this.isSeen && !document.hidden) requestAnimationFrame(frame); else this.isAwake = false;
    };
    requestAnimationFrame(frame);
  }

  /** Back to the picture. What it was doing is finished without it. */
  freeze() {
    if (!this.isDrawn) return;
    this.isDrawn = false;
    this.element.classList.remove("is-alive");
    this.ball?.element.remove();
    this.ball = null;
    for (const row of this.rows.filter(row => row.classList.contains("is-done"))) {
      row.style.setProperty("--ink", 1);
      clearTimeout(this.timers.get(row.dataset.id));
      this.timers.set(row.dataset.id, setTimeout(() => this.remove(row), 900));
    }
  }

  change(key, value) {
    this.element.dataset[key] = value;
    this.photo.src = `images/${this.element.dataset.creature}${/glasses/.test(this.element.dataset.wears) ? "-glasses" : ""}.avif`;
    if (key !== "style") this.performer.pet();
    if (this.isDrawn) { this.draw(); this.wake(); }
  }
}

const giveUp = () => { for (const note of notes) note.freeze(); };

const notes = [...document.querySelectorAll(".note")].map(element => new Note(element));

// MARK: The page

const start = () => Promise.all(notes.map(note => note.bringToLife())).catch(error => console.info("The creatures stay pictures:", error.message));
if ("requestIdleCallback" in window) requestIdleCallback(start, { timeout: 1200 }); else setTimeout(start, 200);

addEventListener("pointermove", ({ clientX, clientY, pointerType }) => {
  if (pointerType !== "mouse" || isStill.matches) return;
  for (const note of notes) {
    if (!note.isSeen) continue;
    const place = note.box({ left: clientX, top: clientY, width: 0, height: 0 });
    note.performer.pointer = place;
    note.wake();
  }
}, { passive: true });
document.documentElement.addEventListener("pointerleave", () => { for (const note of notes) { note.performer.pointer = null; note.wake(); } });
document.addEventListener("visibilitychange", () => notes.forEach(note => note.wake()));

// Small signs of life
setInterval(() => {
  if (isStill.matches || document.hidden) return;
  for (const note of notes) {
    if (!note.isSeen) continue;
    if (Math.random() < 0.6) note.performer.startBlinking(); else note.performer.stir();
    note.wake();
  }
}, 2600);

// On the monitor: what the agent behind the first item is doing
const hero = notes.find(note => note.element.id === "hero-note"), line = document.querySelector("#agent-line");
if (hero && line) {
  const waiting = line.innerHTML;
  hero.element.addEventListener("recount", () => {
    const left = hero.rows.filter(row => !row.classList.contains("is-done")).length;
    line.classList.toggle("is-free", left === 0);
    if (left) line.innerHTML = waiting; else line.textContent = "Nobody is waiting for you.";
  });
  const hint = document.querySelector(".hint");
  hero.element.addEventListener("thrown", () => { hint.textContent = "Now pull the corner."; }, { once: true });
  hero.element.addEventListener("turned", () => { hint.style.opacity = 0; }, { once: true });
  // One more item arrives while the visitor reads.
  const late = document.querySelector("#late-item");
  const arrive = () => {
    if (hero.isSeen && !document.hidden) hero.add(late.content.firstElementChild.cloneNode(true)); else setTimeout(arrive, 1500);
  };
  setTimeout(arrive, 4200);
}

// What each part of a row says
const parts = document.querySelector("#parts");
if (parts) {
  const note = notes.find(({ element }) => element.id === "parts-note").element;
  const point = event => {
    const part = event.type === "pointerleave" ? "" : event.target.closest("[data-part]")?.dataset.part ?? "";
    note.dataset.point = part;
    for (const item of parts.querySelectorAll("[data-part]")) item.toggleAttribute("data-on", item.dataset.part === part);
  };
  for (const type of ["pointerover", "pointerleave", "focusin", "click"]) parts.addEventListener(type, point);
}

// Choosing a style, a creature and what it wears
const shop = document.querySelector("#shop");
if (shop) {
  const note = notes.find(({ element }) => element.id === "shop-note"), section = shop.closest("section");
  shop.addEventListener("change", ({ target }) => {
    note.change(target.name, target.value);
    if (target.name === "style") section.dataset.style = target.value;
  });
}

for (const button of document.querySelectorAll("[data-copy]")) {
  button.addEventListener("click", async () => {
    const text = document.querySelector(button.dataset.copy).textContent.trim();
    try { await navigator.clipboard.writeText(text); button.textContent = "Copied"; } catch { button.textContent = "Select the text to copy it"; }
    setTimeout(() => { button.textContent = "Copy"; }, 2000);
  });
}

// The film plays while it is in view, and never by itself for someone who asked for less motion.
for (const film of document.querySelectorAll("video")) {
  if (isStill.matches) { film.controls = true; continue; }
  new IntersectionObserver(([entry]) => { if (entry.isIntersecting) film.play().catch(() => { film.controls = true; }); else film.pause(); }, { threshold: 0.4 }).observe(film);
}

// For checking the page by hand
if (location.hash === "#test") window.notes = notes;
