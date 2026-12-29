(() => {
  const KEY_TAB = 9;
  const KEY_ENTER = 13;
  const KEY_ESCAPE = 27;
  const KEY_BACKSPACE = 127;
  const KEY_DELETE = 57349;
  const KEY_LEFT = 57350;
  const KEY_RIGHT = 57351;
  const KEY_UP = 57352;
  const KEY_DOWN = 57353;
  const KEY_PAGE_UP = 57354;
  const KEY_PAGE_DOWN = 57355;
  const KEY_HOME = 57356;
  const KEY_END = 57357;
  const KEY_F1 = 57364;

  const MOD_SHIFT = 1;
  const MOD_ALT = 2;
  const MOD_CTRL = 4;
  const MOD_SUPER = 8;

  const canvas = document.getElementById("orvexa-canvas");
  const ctx = canvas.getContext("2d");
  const statusEl = document.getElementById("status");
  const dec = new TextDecoder("utf-8");
  const enc = new TextEncoder();

  let exp = null;
  let handle = 0n;
  let latestFrame = null;

  function linToSrgbByte(c) {
    const clamped = c <= 0 ? 0 : c >= 1 ? 1 : c;
    const srgb = clamped <= 0.0031308
      ? clamped * 12.92
      : 1.055 * Math.pow(clamped, 1.0 / 2.4) - 0.055;
    return Math.round(Math.max(0, Math.min(1, srgb)) * 255);
  }

  function premulLinearToCss(rgba) {
    const [r, g, b, a] = rgba;
    if (!(a > 0.0005)) return "rgba(0,0,0,0)";
    const invA = 1.0 / a;
    const sr = linToSrgbByte(r * invA);
    const sg = linToSrgbByte(g * invA);
    const sb = linToSrgbByte(b * invA);
    const sa = Math.max(0, Math.min(1, a));
    return `rgba(${sr},${sg},${sb},${sa.toFixed(4)})`;
  }

  function srgbBytesToCss(rgba) {
    const [r, g, b, a] = rgba;
    return `rgba(${r},${g},${b},${(a / 255).toFixed(4)})`;
  }

  function roundRectPath(x, y, w, h, r) {
    const rad = Math.max(0, Math.min(r, w * 0.5, h * 0.5));
    ctx.beginPath();
    if (ctx.roundRect) {
      ctx.roundRect(x, y, w, h, rad);
    } else {
      ctx.rect(x, y, w, h);
    }
  }

  function fontForRun(run) {
    const pt = run.pt > 0 ? run.pt : 13;
    let weight = 400;
    let family = '-apple-system, BlinkMacSystemFont, "Segoe UI", Inter, Roboto, sans-serif';
    if (run.face === 1) weight = 500;
    else if (run.face === 2 || run.face === 3) weight = 600;
    else if (run.face === 4 || run.face === 6) family = 'ui-monospace, SFMono-Regular, Menlo, Consolas, monospace';
    return `${weight} ${pt}px ${family}`;
  }

  function hasClip(clip) {
    return clip && clip[2] > 0 && clip[3] > 0;
  }

  function paintFrame(frame) {
    latestFrame = frame;
    const dpr = window.devicePixelRatio || 1;
    const cssW = canvas.clientWidth || frame.vw || 960;
    const cssH = canvas.clientHeight || frame.vh || 720;
    canvas.width = Math.round(cssW * dpr);
    canvas.height = Math.round(cssH * dpr);

    ctx.save();
    ctx.scale(dpr, dpr);
    ctx.fillStyle = "#111113";
    ctx.fillRect(0, 0, cssW, cssH);

    for (const q of frame.quads) {
      const [x, y, w, h] = q.rect;
      if (w <= 0 || h <= 0) continue;
      ctx.save();
      if (hasClip(q.clip)) {
        ctx.beginPath();
        ctx.rect(q.clip[0], q.clip[1], q.clip[2], q.clip[3]);
        ctx.clip();
      }
      if (q.fill[3] > 0.0005) {
        roundRectPath(x, y, w, h, q.r);
        ctx.fillStyle = premulLinearToCss(q.fill);
        ctx.fill();
      }
      if (q.bw > 0 && q.border[3] > 0.0005) {
        roundRectPath(x + q.bw * 0.5, y + q.bw * 0.5, Math.max(0, w - q.bw), Math.max(0, h - q.bw), Math.max(0, q.r - q.bw * 0.5));
        ctx.lineWidth = q.bw;
        ctx.strokeStyle = premulLinearToCss(q.border);
        ctx.stroke();
      }
      ctx.restore();
    }

    ctx.textBaseline = "middle";
    for (const run of frame.runs) {
      const [x, y, w, h] = run.rect;
      if (!run.text || w <= 0 || h <= 0) continue;
      ctx.save();
      if (hasClip(run.clip)) {
        ctx.beginPath();
        ctx.rect(run.clip[0], run.clip[1], run.clip[2], run.clip[3]);
        ctx.clip();
      }
      ctx.font = fontForRun(run);
      ctx.fillStyle = srgbBytesToCss(run.rgba);
      let tx = x;
      if (run.align === 1) {
        ctx.textAlign = "center";
        tx = x + w * 0.5;
      } else if (run.align === 2) {
        ctx.textAlign = "right";
        tx = x + w;
      } else {
        ctx.textAlign = "left";
      }
      ctx.fillText(run.text, tx, y + h * 0.5);
      ctx.restore();
    }

    ctx.restore();
    statusEl.textContent = `WASM Target | Screen: ${frame.screen} | Cases: ${frame.case_count} | Selected: #${frame.selected_idx + 1}`;
    window.__ORVEXA_FRAME__ = frame;
  }

  function readAndPaint(len) {
    if (!len || !handle) return;
    const ptr = exp.blood_alloc(len, 16) >>> 0;
    if (!ptr) return;
    try {
      const written = exp.orvexa_web_read_frame(handle, ptr, len) >>> 0;
      const bytes = new Uint8Array(exp.memory.buffer, ptr, written);
      const frame = JSON.parse(dec.decode(bytes));
      paintFrame(frame);
    } finally {
      exp.blood_free(ptr, len);
    }
  }

  function sendMods(e) {
    let m = 0;
    if (e.shiftKey) m |= MOD_SHIFT;
    if (e.altKey) m |= MOD_ALT;
    if (e.ctrlKey) m |= MOD_CTRL;
    if (e.metaKey) m |= MOD_SUPER;
    return m;
  }

  function mapKeyCode(e) {
    switch (e.key) {
      case "Tab": return KEY_TAB;
      case "Enter": return KEY_ENTER;
      case "Escape": return KEY_ESCAPE;
      case "Backspace": return KEY_BACKSPACE;
      case "Delete": return KEY_DELETE;
      case "ArrowLeft": return KEY_LEFT;
      case "ArrowRight": return KEY_RIGHT;
      case "ArrowUp": return KEY_UP;
      case "ArrowDown": return KEY_DOWN;
      case "PageUp": return KEY_PAGE_UP;
      case "PageDown": return KEY_PAGE_DOWN;
      case "Home": return KEY_HOME;
      case "End": return KEY_END;
      case " ": return 32;
      default:
        if (/^F(\d+)$/.test(e.key)) {
          const n = parseInt(e.key.slice(1), 10);
          if (n >= 1 && n <= 12) return KEY_F1 + (n - 1);
        }
        if (e.key.length === 1) return e.key.codePointAt(0);
        return 0;
    }
  }

  async function boot() {
    let wasmObj;
    try {
      const resp = await fetch("./dist/orvexa_web.wasm");
      const bytes = await resp.arrayBuffer();
      wasmObj = await WebAssembly.instantiate(bytes, {});
    } catch (err) {
      statusEl.textContent = `WASM load error: ${err.message}`;
      throw err;
    }
    exp = wasmObj.instance.exports;
    if (typeof exp.__wasm_call_ctors === "function") {
      exp.__wasm_call_ctors();
    }
    const w = canvas.clientWidth || 960;
    const h = canvas.clientHeight || 720;
    handle = exp.orvexa_web_init(w, h);
    const len = exp.orvexa_web_frame_len(handle) >>> 0;
    readAndPaint(len);
    canvas.focus();

    window.addEventListener("keydown", (e) => {
      if (!handle) return;
      const code = mapKeyCode(e);
      if (!code) return;
      if (["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", " ", "Tab", "Backspace"].includes(e.key)) {
        e.preventDefault();
      }
      const mods = sendMods(e);
      if (latestFrame && latestFrame.editing_note && e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey) {
        const utf8 = enc.encode(e.key);
        const ptr = exp.blood_alloc(utf8.length, 16) >>> 0;
        if (ptr) {
          new Uint8Array(exp.memory.buffer, ptr, utf8.length).set(utf8);
          const nextLen = exp.orvexa_web_text(handle, ptr, utf8.length) >>> 0;
          exp.blood_free(ptr, utf8.length);
          readAndPaint(nextLen);
          return;
        }
      }
      const nextLen = exp.orvexa_web_key(handle, code, mods) >>> 0;
      readAndPaint(nextLen);
    });

    canvas.addEventListener("click", (e) => {
      if (!handle) return;
      const rect = canvas.getBoundingClientRect();
      const x = e.clientX - rect.left;
      const y = e.clientY - rect.top;
      const nextLen = exp.orvexa_web_click(handle, x, y) >>> 0;
      readAndPaint(nextLen);
    });

    window.addEventListener("resize", () => {
      if (!handle) return;
      const w2 = canvas.clientWidth || 960;
      const h2 = canvas.clientHeight || 720;
      const nextLen = exp.orvexa_web_resize(handle, w2, h2) >>> 0;
      readAndPaint(nextLen);
    });
  }

  boot();
})();
