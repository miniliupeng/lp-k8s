#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "============================================================"
echo "《云原生漫游指南 · K8s》EP 06 一键验证脚本"
echo "  1) 部署 v1 (4 副本, maxSurge=1, maxUnavailable=0)"
echo "  2) 零停机滚动更新到 v2 并观察新旧 ReplicaSet 交替"
echo "  3) 故意推入错误镜像 v3，验证旧 4 副本不受影响"
echo "  4) 使用 kubectl rollout undo 一键回滚恢复"
echo "============================================================"

echo -e "\n[1/4] 部署 v1..."
kubectl apply -f "${DIR}/deployment-v1.yaml"
kubectl rollout status deployment/pulse-rollout --timeout=90s
kubectl get rs,pods -l app=pulse-rollout

echo -e "\n[2/4] 滚动更新到 v2 (nginx:1.27-alpine)..."
kubectl apply -f "${DIR}/deployment-v2.yaml"
kubectl rollout status deployment/pulse-rollout --timeout=90s
kubectl rollout history deployment/pulse-rollout
kubectl get rs -l app=pulse-rollout

echo -e "\n[3/4] 故障演练：部署错误镜像 (nginx:bad-tag)..."
kubectl apply -f "${DIR}/deployment-broken.yaml"
sleep 6
echo "注意：因为 maxUnavailable=0，旧版本 4 个健康 Pod 依然全部在线，故障被卡在第 1 个新 Pod："
kubectl get pods -l app=pulse-rollout

echo -e "\n[4/4] 秒级回滚：kubectl rollout undo deployment/pulse-rollout..."
kubectl rollout undo deployment/pulse-rollout
kubectl rollout status deployment/pulse-rollout --timeout=60s
kubectl rollout history deployment/pulse-rollout
kubectl get rs,pods -l app=pulse-rollout

echo -e "\n✅ EP 06 验证完成！（如需清理可执行: kubectl delete -f ${DIR}/deployment-v2.yaml）"
