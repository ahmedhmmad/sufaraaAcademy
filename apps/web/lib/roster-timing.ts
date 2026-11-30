/** Local, opt-in navigation diagnostics. Only durations are displayed. */
export function measureRosterOpening() {
  document.addEventListener('click', (event) => {
    const link = event.target instanceof Element ? event.target.closest('a') : null;
    if (location.pathname !== '/' || link?.pathname !== '/students' || link.search) return;
    const click = event.timeStamp;
    const timeout = window.setTimeout(() => observer.disconnect(), 15000);
    const observer = new MutationObserver(() => {
      if (location.pathname !== '/students' || !document.querySelector('main table tbody tr')) return;
      observer.disconnect();
      clearTimeout(timeout);
      const commit = performance.now();
      // Two frame callbacks bracket the browser's first opportunity to paint the row.
      requestAnimationFrame(() => requestAnimationFrame(() => {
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
        output.textContent = JSON.stringify({ commit: Math.round(commit - click), frame: Math.round(frame - click), requests });
        document.body.append(output);
      }));
    });
    observer.observe(document.body, { childList: true, subtree: true });
  }, { capture: true });
}
