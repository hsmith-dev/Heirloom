// Print the GPU process's renderer and feature status via CDP SystemInfo.getInfo.
// Usage: node cdp-gpu-info.mjs <port>
const [port] = process.argv.slice(2);
const version = await (await fetch(`http://localhost:${port}/json/version`)).json();
const ws = new WebSocket(version.webSocketDebuggerUrl);
ws.onopen = () => ws.send(JSON.stringify({id: 1, method: 'SystemInfo.getInfo'}));
ws.onmessage = (m) => {
  const r = JSON.parse(m.data);
  if (r.id !== 1) return;
  const gpu = r.result?.gpu ?? {};
  const aux = gpu.auxAttributes ?? {};
  // Field names are camelCase in CDP (glRenderer); older builds used snake_case.
  const pick = (a, b) => aux[a] ?? aux[b];
  console.log(JSON.stringify({
    gl_renderer: pick('glRenderer', 'gl_renderer'), gl_vendor: pick('glVendor', 'gl_vendor'),
    gl_version: pick('glVersion', 'gl_version'),
    software_rendering: pick('softwareRendering', 'software_rendering'),
    features: Object.fromEntries(Object.entries(gpu.featureStatus ?? {})
      .filter(([k]) => /^(gpu_compositing|2d_canvas|webgl|video_decode|rasterization|webgpu|skia_graphite)$/.test(k))),
    workarounds: (gpu.driverBugWorkarounds ?? []).filter(w => /metal|gl/.test(w)),
  }));
  process.exit(0);
};
setTimeout(() => { console.log('timeout'); process.exit(1); }, 20000);
