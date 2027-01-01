// Runs in the page before any of its scripts and puts time under the control
// of record.mjs. Nothing moves by itself: timers, requestAnimationFrame and
// performance.now follow a virtual clock that only __tick(ms) moves, and every
// CSS transition and animation is set to the position that clock asks for.
(() => {
  const macrotask = window.setTimeout.bind(window);
  const nextTask = () => new Promise((done) => macrotask(done, 0));
  const realFrame = window.requestAnimationFrame.bind(window);
  const drawn = () => new Promise((done) => realFrame(() => macrotask(done, 0)));
  // A new pixel ratio reaches the page only after a while.
  window.__drawnAt = async (ratio) => {
    do await drawn(); while (window.devicePixelRatio !== ratio);
    await drawn();
  };
  // lets the viewer's async functions run on without giving the browser a
  // chance to draw, as it could between two tasks
  const microtasks = async () => { for (let i = 0; i < 50; i++) await null; };

  let now = 0, lastId = 0, frame = [];
  const timers = new Map();
  const add = (fn, ms, args, every) => {
    timers.set(++lastId, { fn, args, every, at: now + Math.max(every ? 1 : 0, Number(ms) || 0) });
    return lastId;
  };
  const drop = (id) => { timers.delete(id); };
  performance.now = () => now;
  window.setTimeout = (fn, ms, ...args) => add(fn, ms, args);
  window.setInterval = (fn, ms, ...args) => add(fn, ms, args, Math.max(1, Number(ms) || 0));
  window.clearTimeout = window.clearInterval = drop;
  window.requestAnimationFrame = (fn) => { frame.push({ id: ++lastId, fn }); return lastId; };
  window.cancelAnimationFrame = (id) => { frame = frame.filter((f) => f.id !== id); };

  // The browser reports a changed hash in a task of its own. The viewer starts
  // its camera there, so the clock must not move before that task has run.
  let hashSeen = location.hash;
  const replaceState = history.replaceState.bind(history);
  history.replaceState = (...args) => { replaceState(...args); hashSeen = location.hash; };
  window.addEventListener('hashchange', () => { hashSeen = location.hash; }, true);
  const hashSettled = async () => { while (location.hash !== hashSeen) await nextTask(); };

  const started = new WeakMap();
  // Endless animations (the dashes flowing along the arrows) follow the clock
  // itself and not the moment their slide was drawn. Their phase then depends
  // only on the time, so it repeats when the length of the loop is a multiple
  // of their periods.
  const poseAnimations = () => {
    for (const a of document.getAnimations()) {
      if (!started.has(a)) { a.pause(); started.set(a, now); }
      const end = a.effect.getComputedTiming().endTime;
      if (end === Infinity) a.currentTime = now;
      else if (now - started.get(a) >= end) a.finish();
      else a.currentTime = now - started.get(a);
    }
  };

  // One step of the loop. What the mouse and the keys did since the last step
  // is always drawn first; everything after that happens in one task, so the
  // browser never draws a half-finished step. How it draws a moving layer
  // depends on what it drew before, and a frame that sometimes slips in
  // between would change the pixels of the next ones.
  window.__tick = async (ms) => {
    const to = now + ms;
    await hashSettled();
    await drawn();
    for (;;) {
      let id = 0, next = null;
      for (const [k, t] of timers) if (t.at <= to && (!next || t.at < next.at)) { id = k; next = t; }
      if (!next) break;
      now = next.at;
      if (next.every) next.at += next.every; else timers.delete(id);
      next.fn(...next.args);
      await microtasks();
    }
    now = to;
    const due = frame;
    frame = [];
    for (const f of due) f.fn(now);
    await microtasks();
    poseAnimations();
  };
})();
