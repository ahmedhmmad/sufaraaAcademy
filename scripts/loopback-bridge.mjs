// جسر TCP لمساحة المستخدم: 127.0.0.1:PORT ← [::1]:PORT
// لماذا: Podman على WSL يمرر منافذ الحاويات إلى ويندوز على [::1] فقط (مُرحِّل WSL)،
// بينما Supabase CLI يتصل بـ 127.0.0.1 فيفشل بـ ECONNREFUSED. لا يغيّر شيئاً في النظام ولا يحتاج صلاحيات.
//   node scripts/loopback-bridge.mjs            المنافذ الافتراضية لـ Supabase المحلية
//   node scripts/loopback-bridge.mjs 54321 8080 منافذ محددة
import net from 'node:net';

const ports = process.argv.slice(2).map(Number).filter(Boolean);
if (!ports.length) ports.push(54321, 54322, 54323, 54324);

for (const port of ports) {
  const server = net.createServer((client) => {
    const upstream = net.connect({ host: '::1', port });
    client.pipe(upstream).pipe(client);
    const close = () => {
      client.destroy();
      upstream.destroy();
    };
    client.on('error', close);
    upstream.on('error', close);
    client.on('close', close);
    upstream.on('close', close);
  });
  server.on('error', (e) => console.error(`المنفذ ${port}: ${e.code ?? e.message}`));
  server.listen(port, '127.0.0.1', () => console.log(`جسر 127.0.0.1:${port} -> [::1]:${port}`));
}
