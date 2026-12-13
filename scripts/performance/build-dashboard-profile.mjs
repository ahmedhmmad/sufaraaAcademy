// Generate the inline include for the opt-in benchmark location, with
// "add_header Document-Policy js-profiling always;" set on that location.
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../apps/web/package.json', import.meta.url));
const { minify } = require('next/dist/compiled/terser');
const source = await readFile(new URL(process.argv[2] === '--frame' ? './dashboard-frame.js' : './dashboard-profile.js', import.meta.url), 'utf8');
const { code } = await minify(source, { format: { quote_style: 2 } });
const replacement = `<head><script>${code}</script>`;
if (Buffer.byteLength(replacement) >= 4000 || /['$\\]/.test(replacement)) {
  throw new Error('Inline profile exceeds the safe Nginx argument format');
}
console.log(`sub_filter '<head>' '${replacement}';`);
