FROM node:22-alpine

WORKDIR /app
COPY server.js ./server.js

# 生产安全基线（呼应 EP 02）：使用非 root 账号运行，直接 exec 启动避免 PID 1 吞 SIGTERM
USER node
EXPOSE 3000

CMD ["node", "server.js"]
