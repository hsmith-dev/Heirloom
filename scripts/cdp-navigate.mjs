// Navigate the first page target via CDP. Usage: node cdp-navigate.mjs <port> <url>
// Exits 0 even if the browser goes away right after (chrome://restart does that).
const [port, url] = process.argv.slice(2);
const targets = await (await fetch(`http://localhost:${port}/json`)).json();
const page = targets.find(t => t.type === 'page');
const ws = new WebSocket(page.webSocketDebuggerUrl);
ws.onopen = () => ws.send(JSON.stringify({id: 1, method: 'Page.navigate', params: {url}}));
ws.onmessage = (m) => { const r = JSON.parse(m.data); if (r.id === 1) { console.log(JSON.stringify(r.result ?? r.error)); process.exit(0); } };
ws.onerror = ws.onclose = () => process.exit(0);
setTimeout(() => { console.log('timeout'); process.exit(1); }, 20000);
