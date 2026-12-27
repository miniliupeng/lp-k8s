#!/usr/bin/env bash
set -euo pipefail

echo "▶ 1. 构建单阶段笨重镜像 (pulse-api:naive)..."
docker build -f Dockerfile.naive -t pulse-api:naive .

echo "▶ 2. 构建多阶段生产镜像 (pulse-api:slim)..."
docker build -f Dockerfile -t pulse-api:slim .

echo "▶ 3. 镜像体积对比："
docker images --format "table {{.Repository}}:{{.Tag}}\t{{.Size}}" | grep -E "REPOSITORY|pulse-api"

echo "▶ 4. 启动瘦身镜像并验证健康接口..."
docker rm -f pulse-api-verify >/dev/null 2>&1 || true
docker run -d --name pulse-api-verify -p 18080:3000 pulse-api:slim >/dev/null
sleep 1
curl -s http://127.0.0.1:18080 && echo ""
docker rm -f pulse-api-verify >/dev/null 2>&1 || true
echo "✅ EP 02 多阶段构建实验验收通过！"
