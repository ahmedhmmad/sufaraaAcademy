/** Local, opt-in navigation diagnostics. Only durations are displayed. */
export function measureRosterOpening() {
  type SlowFrame = PerformanceEntry & { blockingDuration: number; renderStart: number; styleAndLayoutStart: number };
  const frames: SlowFrame[] = [];
  if (PerformanceObserver.supportedEntryTypes.includes('long-animation-frame')) {
    new PerformanceObserver((list) => {
      frames.push(...list.getEntries() as SlowFrame[]);
      if (frames.length > 100) frames.splice(0, frames.length - 100);
    }).observe({ type: 'long-animation-frame', buffered: true });
  }
  document.addEventListener('click', (event) => {
    const link = event.target instanceof Element ? event.target.closest('a') : null;
    if (location.pathname !== '/' || link?.pathname !== '/students' || link.search) return;
    const click = event.timeStamp;
    // Element Timing reports presentation independently of the second frame callback.
    if (PerformanceObserver.supportedEntryTypes.includes('element')) {
      const paintObserver = new PerformanceObserver((list) => {
        for (const entry of list.getEntries() as (PerformanceEntry & { identifier: string; renderTime: number })[]) {
          if (entry.identifier !== 'first-roster-name' || entry.renderTime < click) continue;
          document.documentElement.dataset.rosterNamePaint = String(Math.round(entry.renderTime - click));
          paintObserver.disconnect();
        }
      });
      delete document.documentElement.dataset.rosterNamePaint;
      paintObserver.observe({ type: 'element', buffered: true });
      window.setTimeout(() => paintObserver.disconnect(), 15000);
    }
    const timeout = window.setTimeout(() => observer.disconnect(), 15000);
    const observer = new MutationObserver(() => {
      if (location.pathname !== '/students' || !document.querySelector('main table tbody tr')) return;
      observer.disconnect();
      clearTimeout(timeout);
      const commit = performance.now();
      // Two frame callbacks bracket the browser's first opportunity to paint the row.
      requestAnimationFrame(() => {
        const firstFrame = performance.now();
        requestAnimationFrame(() => {
        const frame = performance.now();
        const timings = performance.getEntriesByType('resource') as PerformanceResourceTiming[];
        const requests = timings.filter((entry) => {
          const url = new URL(entry.name);
          return url.origin === location.origin && url.pathname === '/students' && url.searchParams.has('_rsc');
        }).map((entry) => ({
          start: Math.round(entry.startTime - click),
          firstByte: Math.round(entry.responseStart - click),
          end: Math.round(entry.responseEnd - click),
          bytes: entry.encodedBodySize,
        }));
        const output = document.createElement('output');
        output.dataset.rosterTiming = '';
        const slowFrames = frames.filter((f) => f.startTime + f.duration > click && f.startTime < frame).map((f) => ({
          start: Math.round(f.startTime - click), duration: Math.round(f.duration), blocking: Math.round(f.blockingDuration),
          layout: f.styleAndLayoutStart ? Math.round(f.startTime + f.duration - f.styleAndLayoutStart) : 0,
        }));
        const chunks = timings.filter((e) => e.name.includes('/_next/static/chunks/') && e.responseEnd >= click && e.responseEnd <= frame)
          .map((e) => ({ start: Math.round(e.startTime - click), end: Math.round(e.responseEnd - click), bytes: e.encodedBodySize }));
        output.textContent = JSON.stringify({ commit: Math.round(commit - click), firstFrame: Math.round(firstFrame - click),
          frame: Math.round(frame - click), slowFrames, chunks, requests });
        document.body.append(output);
        });
      });
    });
    observer.observe(document.body, { childList: true, subtree: true });
  }, { capture: true });
}
