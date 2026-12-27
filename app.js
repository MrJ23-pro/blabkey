/* PUT THE DOWNLOAD LINK HERE once the DMG is ready: a full address, or a file
   placed next to this script, such as "Blabkey.dmg".
   Empty: every button says "coming soon" and leads to the question about it.
   Filled in: every button becomes a real download button. */
const DOWNLOAD_URL = "https://github.com/MrJ23-pro/blabkey/releases/download/v0.2.1/Blabkey-0.2.1.dmg";

{
  const $ = (s, el = document) => el.querySelector(s), all = s => [...document.querySelectorAll(s)];
  const T = JSON.parse($("#text").textContent);
  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;

  if (DOWNLOAD_URL) {
    const url = new URL(DOWNLOAD_URL, document.currentScript.src).href;
    for (const a of all("[data-get]")) { a.href = url; a.textContent = a.dataset.get; }
    for (const q of all("[data-soon]")) q.remove();
  }

  for (const w of all(".wave")) w.innerHTML = Array.from({ length: 14 }, (_, i) =>
    `<s style="animation-delay:-${(i * 37 % 14) / 10}s;animation-duration:${.45 + (i * 5 % 7) / 14}s"></s>`).join("");

  /* Hero demo: hold the key, the spoken words show; let go, the clean text is typed. */
  const h1 = $("h1"), out = $("#out"), key = $("#key"), stage = $(".stage"), heard = $("#heard"), said = $("#said");
  const home = out.textContent;
  let n = 0, held = false, busy = false, spoken = false, timers = [];
  const later = (f, ms) => timers.push(setTimeout(f, ms));
  const clear = () => { timers.forEach(clearTimeout); timers = []; };

  function start() {
    if (held || busy) return;
    clear(); held = busy = true; spoken = false;
    key.classList.add("on"); stage.classList.add("listening");
    h1.classList.add("long"); out.textContent = "";
    const words = T.demo[n][0].split(" ");
    heard.textContent = "…";
    words.forEach((_, i) => later(() => {
      heard.textContent = words.slice(0, i + 1).join(" ");
      if (i === words.length - 1) { spoken = true; if (!held) later(write, 350); }
    }, calm ? 0 : 250 + i * 170));
  }
  function stop() {
    if (!held) return;
    held = false; key.classList.remove("on");
    if (spoken) write();           // a quick tap still plays the whole phrase
  }
  function write() {
    clear(); stage.classList.remove("listening");
    const text = T.demo[n][1]; n = (n + 1) % T.demo.length;
    said.textContent = text;
    const done = () => { out.textContent = text; busy = false; later(() => { h1.classList.remove("long"); out.textContent = home; }, 6000); };
    if (calm) return done();
    [...text].forEach((_, i) => later(() => { out.textContent = text.slice(0, i + 1); }, i * 26));
    later(done, text.length * 26);
  }
  key.addEventListener("pointerdown", e => { if (e.button === 0) { key.setPointerCapture(e.pointerId); start(); } });
  for (const t of ["pointerup", "pointercancel", "lostpointercapture"]) key.addEventListener(t, stop);
  key.addEventListener("contextmenu", e => e.preventDefault());
  key.addEventListener("keydown", e => { if (e.key === " " || e.key === "Enter") { e.preventDefault(); if (!e.repeat) start(); } });
  key.addEventListener("keyup", e => { if (e.key === " " || e.key === "Enter") stop(); });
  key.addEventListener("click", e => { if (e.detail === 0 && !busy) { start(); stop(); } });   // screen readers
  addEventListener("keydown", e => { if (e.code === "MetaRight" && !e.repeat) start(); });
  addEventListener("keyup", e => { if (e.code === "MetaRight") stop(); });
  addEventListener("blur", stop);

  /* Personalize */
  const mac = $(".mac"), bar = $(".dbar");
  const apply = () => {
    const v = name => $(`[name=${name}]:checked`).value;
    mac.dataset.t = v("theme"); bar.dataset.c = v("bar"); bar.dataset.p = v("pos");
    $("#mackey").textContent = v("shortcut");
    for (const s of all(".mac [data-mark]")) s.innerHTML = $(`[name=mark]:checked+span svg`).innerHTML;
  };
  for (const i of all(".yours input")) i.addEventListener("change", apply);
  apply();
}
