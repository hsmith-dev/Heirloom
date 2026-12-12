// Evaluate JS in the first page target via CDP. Usage: node cdp.mjs <port> <expr>
const [port, expr] = process.argv.slice(2);
const targets = await (await fetch(`http://localhost:${port}/json`)).json();
const page = targets.find(t => t.type === 'page');
const ws = new WebSocket(page.webSocketDebuggerUrl);
ws.onopen = () => ws.send(JSON.stringify({id: 1, method: 'Runtime.evaluate', params: {expression: expr, returnByValue: true, awaitPromise: true}}));
ws.onmessage = (m) => { const r = JSON.parse(m.data); if (r.id === 1) { console.log(JSON.stringify(r.result.result?.value ?? r.result)); process.exit(0); } };
setTimeout(() => { console.log('timeout'); process.exit(1); }, 20000);
