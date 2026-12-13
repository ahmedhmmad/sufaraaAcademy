(() => {
  const version = new URLSearchParams(location.search).get("dashbench");
  if (!version) return;
  const offset = performance.timeOrigin - Number(sessionStorage.sbstart);
  const now = () => Math.round(offset + performance.now());
  const started = now();
  const timeline = [];
  const record = event => timeline.push([event, now(), document.visibilityState]);
  record("start");
  document.addEventListener("visibilitychange", () => record("visibility"));
  const profiler = new Profiler({sampleInterval: 5, maxBufferSize: 12000});
  const mounted = {};
  const paint = {};
  const slowFrames = [];
  const longFrames = new PerformanceObserver(list => slowFrames.push(...list.getEntries()));
  longFrames.observe({type: "long-animation-frame", buffered: true});
  const presented = {};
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
    record("raf");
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
  const frames = new PerformanceObserver(async list => {
    for (const entry of list.getEntries()) {
      if (entry.identifier?.startsWith("sb-")) {
        const key = entry.identifier.slice(3);
        paint[key] ??= Math.round(offset + entry.paintTime);
        presented[key] ??= Math.round(offset + (entry.presentationTime || entry.renderTime || entry.startTime));
      }
    }
    if (Object.keys(presented).length !== markers.length) return;
    done = true;
    mutations.disconnect();
    frames.disconnect();
    const trace = await profiler.stop();
    const from = Math.max(...Object.values(mounted));
    const until = Math.max(...Object.values(paint));
    const samples = trace.samples.filter(s => offset + s.timestamp >= from && offset + s.timestamp < until).map(s => {
      const stack = [];
      let id = s.stackId;
      while (id != null && stack.length < 6) {
        const node = trace.stacks[id];
        const frame = trace.frames[node.frameId];
        stack.push(frame.name || "(anonymous)");
        id = node.parentId;
      }
      return [Math.round(offset + s.timestamp), stack.join(">") || s.marker || "(unattributed)"];
    });
    const nav = performance.getEntriesByType("navigation")[0];
    const row = {
      started, request: Math.round(offset + nav.requestStart),
      up: nav.serverTiming.find(entry => entry.name === "upstream")?.description,
      first: Math.round(offset + nav.responseStart), end: Math.round(offset + nav.responseEnd),
      mounted, paint, ...presented, samples, timeline: timeline.filter(e => e[0] !== "raf" || (e[1] >= from && e[1] < until)),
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
  });
  frames.observe({type: "element", buffered: true});
  mark();
})();
