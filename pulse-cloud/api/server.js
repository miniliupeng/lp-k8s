// Pulse Cloud API — 《云原生漫游指南 · K8s》贯通实战后端（零外部依赖，支持 EP 11 ~ EP 19 全程演进）
// 涵盖：ConfigMap 文件热更新 / Secret 凭证注入 / PVC 持久化读写 / 健康探针 / 优雅停机 / CPU 压测（HPA）
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

const PORT = Number(process.env.PORT || 3000);
const APP_ENV = process.env.APP_ENV || 'dev';
const LOG_LEVEL = process.env.LOG_LEVEL || 'info';
const CONFIG_FILE = process.env.CONFIG_FILE || '/etc/pulse/app.json';
const DATA_DIR = process.env.DATA_DIR || '/data/pulse';
const NOTES_FILE = path.join(DATA_DIR, 'notes.json');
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

function readNotes() {
  try {
    const raw = fs.readFileSync(NOTES_FILE, 'utf8');
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

function appendNote(msg) {
  fs.mkdirSync(DATA_DIR, { recursive: true });
  const notes = readNotes();
  const entry = {
    id: notes.length + 1,
    msg: String(msg || 'empty-note').slice(0, 200),
    writtenByPod: os.hostname(),
    ts: new Date().toISOString(),
  };
  notes.push(entry);
  fs.writeFileSync(NOTES_FILE, JSON.stringify(notes, null, 2), 'utf8');
  return { entry, total: notes.length };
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

  // EP 12 PVC 持久化演示接口：删 Pod 重建后数据仍完整保留在挂载卷中
  if (url.pathname === '/api/notes' && req.method === 'GET') {
    const notes = readNotes();
    res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
    return res.end(
      JSON.stringify({ pod: os.hostname(), dataFile: NOTES_FILE, count: notes.length, notes }, null, 2),
    );
  }

  if (url.pathname === '/api/notes/add') {
    const msg = url.searchParams.get('msg') || `note-from-${os.hostname()}`;
    const result = appendNote(msg);
    res.writeHead(201, { 'content-type': 'application/json; charset=utf-8' });
    return res.end(JSON.stringify({ ok: true, pod: os.hostname(), dataFile: NOTES_FILE, ...result }, null, 2));
  }

  if (url.pathname === '/api/notes' && req.method === 'POST') {
    let body = '';
    req.on('data', (chunk) => {
      body += chunk;
    });
    req.on('end', () => {
      let msg = body.trim();
      try {
        const parsed = JSON.parse(body);
        if (parsed && typeof parsed.msg === 'string') msg = parsed.msg;
      } catch {
        // treat raw text body as note message
      }
      const result = appendNote(msg || `post-from-${os.hostname()}`);
      res.writeHead(201, { 'content-type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ ok: true, pod: os.hostname(), dataFile: NOTES_FILE, ...result }, null, 2));
    });
    return;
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
          dataDir: DATA_DIR,
          persistedNotesCount: readNotes().length,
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
  console.log(`[pulse-api] listening on :${PORT} env=${APP_ENV} configFile=${CONFIG_FILE} dataDir=${DATA_DIR}`);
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
