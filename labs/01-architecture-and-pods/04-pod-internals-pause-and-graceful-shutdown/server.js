// Pulse AI Backend — Zero-Downtime Graceful Shutdown Demo (EP 04)
const http = require('http');

let shuttingDown = false;
let inFlight = 0;

const server = http.createServer((req, res) => {
  if (req.url === '/healthz') {
    res.writeHead(shuttingDown ? 503 : 200);
    return res.end(shuttingDown ? 'draining' : 'ok');
  }

  inFlight += 1;
  const reqId = Math.random().toString(36).slice(2, 7);
  console.log(`[${new Date().toISOString()}] -> request ${reqId} started (inFlight=${inFlight})`);

  setTimeout(() => {
    res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end(`pulse-ok:${reqId}\n`);
    inFlight -= 1;
    console.log(`[${new Date().toISOString()}] <- request ${reqId} finished (inFlight=${inFlight})`);
  }, 2000);
});

const PORT = process.env.PORT || 3000;
server.listen(PORT, () => {
  console.log(`[${new Date().toISOString()}] pulse server listening on :${PORT} (PID=${process.pid})`);
});

process.on('SIGTERM', () => {
  shuttingDown = true;
  console.log(`[${new Date().toISOString()}] [SIGTERM] received! Stop accepting new connections, draining ${inFlight} in-flight requests...`);
  server.close(() => {
    console.log(`[${new Date().toISOString()}] [EXIT 0] all in-flight requests drained cleanly.`);
    process.exit(0);
  });
});
