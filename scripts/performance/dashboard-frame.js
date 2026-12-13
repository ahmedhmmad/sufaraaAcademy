
(() => {
  const version = new URLSearchParams(location.search).get("dashbench");
  if (!version) return;
  const offset = performance.timeOrigin - Number(sessionStorage.sbstart);
  const now = () => Math.round(offset + performance.now());
  const started = now();
  const mounted = {};
  const paint = {};
  const ticks = [];
  const tasks = [];
  new PerformanceObserver(list => tasks.push(...list.getEntries())).observe({type:"longtask", buffered:true});
  const slowFrames = [];
  const longFrames = new PerformanceObserver(list => slowFrames.push(...list.getEntries()));
  longFrames.observe({type: "long-animation-frame", buffered: true});
  const presented = {};
  const source = {};
  const visibility = [[now(), document.visibilityState]];
  document.addEventListener("visibilitychange", () => visibility.push([now(), document.visibilityState]));
  const markers = [
    ["exam", "اختبارات جارية"],
    ["work", "أعمال سُجّلت اليوم"],
    ["students", "الطلاب النشطون"],
    ["circles", "حلقات اليوم"],
  ];

  document.documentElement.style.zoom = "0.72";
  let done = false;
  function loadFrame() {
    if (done) return;
    ticks.push(now());
    const end = performance.now() + 3;
    while (performance.now() < end) {}
    requestAnimationFrame(loadFrame);
  }
  requestAnimationFrame(loadFrame);

  function mark() {
    for (const [key, text] of markers) {
      if (key in mounted) continue;
      const el = Array.from(document.querySelectorAll("small")).find(node =>
        node.closest("a")?.textContent.includes(text) && !node.closest("[hidden]") && !node.childElementCount
      );
      if (el) {
        el.setAttribute("elementtiming", "sb-" + key);
        mounted[key] = now();
      }
    }
  }
  const mutations = new MutationObserver(mark);
  mutations.observe(document.documentElement, {
    childList: true, subtree: true, attributes: true, attributeFilter: ["hidden"]
  });
  const frames = new PerformanceObserver(list => {
    for (const entry of list.getEntries()) {
      if (entry.identifier?.startsWith("sb-")) {
        const key = entry.identifier.slice(3);
        paint[key] ??= Math.round(offset + entry.paintTime);
        if (!(key in presented)) {
          source[key] = entry.presentationTime > 0 ? "presentationTime" : "unavailable";
          presented[key] = entry.presentationTime > 0 ? Math.round(offset + entry.presentationTime) : null;
        }
      }
    }
    if (Object.keys(presented).length !== markers.length) return;
    const observed = now();
    // Emit immediately so a driver can collect timestamps without polling the live DOM.
    console.info("dashboard-frame", JSON.stringify({ mounted, paint, presented, observed, source, visibility }));
    done = true;
    mutations.disconnect();
    frames.disconnect();
    setTimeout(() => {
    const nav = performance.getEntriesByType("navigation")[0];
    const row = {
      started, request: Math.round(offset + nav.requestStart),
      up: nav.serverTiming.find(entry => entry.name === "upstream")?.description,
      first: Math.round(offset + nav.responseStart), end: Math.round(offset + nav.responseEnd),
      mounted, paint, ...presented, observed, source, visibilityHistory: visibility,
      ticks: ticks.filter(t => t <= Math.max(...Object.values(paint))), visibility: document.visibilityState,
      tasks: tasks.map(t => [Math.round(offset+t.startTime),Math.round(t.duration)]),
      css: performance.getEntriesByType("resource").filter(e=>e.name.includes(".css")).map(e=>Math.round(offset+e.responseEnd)),
      firstPaint: performance.getEntriesByType("paint").map(e=>Math.round(offset+e.startTime)),
      slow: slowFrames.filter(f => offset + f.startTime < Math.max(...Object.values(presented)) && offset + f.startTime + f.duration > Math.min(...Object.values(mounted))).map(f => [Math.round(offset + f.startTime), Math.round(f.duration), Math.round(offset + f.renderStart), Math.round(offset + f.styleAndLayoutStart), f.scripts.map(s => [s.sourceURL.split("/").pop(), Math.round(s.duration)])]),
      fonts: performance.getEntriesByType("resource").filter(e => e.name.includes(".woff")).map(e => Math.round(offset + e.responseEnd))
    };
    const rows = JSON.parse(sessionStorage.sbrows || "[]");
    rows.push(row);
    sessionStorage.sbrows = JSON.stringify(rows);
    const link = document.createElement("a");
    link.href = "/__dash_ab_launcher";
    link.textContent = "نتيجة القياس " + JSON.stringify(row);
    document.body.prepend(link);
    }, 200);
  });
  frames.observe({type: "element", buffered: true});
  mark();
})();
