# ========== Stage 1: 构建阶段 (builder) ==========
FROM node:20.18-bookworm AS builder
WORKDIR /build

COPY package.json ./
RUN npm install

COPY src ./src
RUN npm run build

# ========== Stage 2: 生产运行阶段 (runner) ==========
FROM node:20.18-alpine AS runner
WORKDIR /app
ENV NODE_ENV=production

COPY package.json ./
COPY --from=builder /build/dist ./dist

USER node
EXPOSE 3000
CMD ["node", "dist/server.js"]
