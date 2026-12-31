// Pulse Cloud API — 《云原生漫游指南 · K8s》贯通实战后端（零外部依赖，支持 EP 11 ~ EP 19 全程演进）
// 涵盖：ConfigMap 文件热更新 / Secret 凭证注入 / 健康探针 / 优雅停机 / CPU 压测（HPA）
const http = require('node:http');
const fs = require('node:fs');
const os = require('node:os');

const PORT = Number(process.env.PORT || 3000);
const APP_ENV = process.env.APP_ENV || 'dev';
const LOG_LEVEL = process.env.LOG_LEVEL || 'info';
const CONFIG_FILE = process.env.CONFIG_FILE || '/etc/pulse/app.json';
const DB_PASSWORD = process.env.DB_PASSWORD || '';

let isReady = true;

function readMountedConfig() {
  try {
    const raw = fs.readFileSync(CONFIG_FILE, 'utf8');
    return JSON.parse(raw);
  } catch {
    return { featureBanner: 'default-local-banner', maxUploadMB: 10, source: 'fallback' };
  }
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);

  if (url.pathname === '/healthz') {
    res.writeHead(200, { 'content-type': 'application/json' });
    return res.end(JSON.stringify({ status: 'alive', pid: process.pid }));
  }

  if (url.pathname === '/readyz') {
    res.writeHead(isReady ? 200 : 503, { 'content-type': 'application/json' });
    return res.end(JSON.stringify({ status: isReady ? 'ready' : 'draining' }));
  }

  // EP 14 HPA 压测辅助接口（可控轻量 CPU 计算）
  if (url.pathname === '/api/burn') {
    const ms = Math.min(Number(url.searchParams.get('ms') || 80), 500);
    const end = Date.now() + ms;
    let x = 0;
    while (Date.now() < end) x += Math.sqrt(Math.random());
    res.writeHead(200, { 'content-type': 'application/json' });
    return res.end(JSON.stringify({ burnedMs: ms, checksum: Number(x.toFixed(2)) }));
  }

  if (url.pathname === '/' || url.pathname === '/api/info') {
    const mountedConfig = readMountedConfig();
    res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
    return res.end(
      JSON.stringify(
        {
          service: 'pulse-api',
          hostname: os.hostname(),
          pid: process.pid,
          envFromStartup: { APP_ENV, LOG_LEVEL },
          mountedConfigHotReload: mountedConfig,
          secretLoaded: DB_PASSWORD.length > 0,
        },
        null,
        2,
      ),
    );
  }

  res.writeHead(404, { 'content-type': 'application/json' });
  res.end(JSON.stringify({ error: 'not found' }));
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`[pulse-api] listening on :${PORT} env=${APP_ENV} configFile=${CONFIG_FILE}`);
});

// 优雅停机（呼应 EP 04）：先切 /readyz 为 503，等待存量请求处理完再退出
process.on('SIGTERM', () => {
  console.log('[pulse-api] received SIGTERM, draining traffic...');
  isReady = false;
  server.close(() => {
    console.log('[pulse-api] shutdown cleanly.');
    process.exit(0);
  });
});
