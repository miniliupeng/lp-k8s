#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "============================================================"
echo "《云原生漫游指南 · K8s》EP 05 一键验证脚本"
echo "  1) 部署 3 副本 Deployment (pulse-api) 并查看三层层级结构"
echo "  2) 手动删除 1 个 Pod，观察 ReplicaSet 秒级自动自愈"
echo "  3) 演示不停服扩容至 5 副本与缩容回 2 副本"
echo "============================================================"

echo -e "\n[1/4] 应用 deployment-pulse.yaml（期望 3 副本）..."
kubectl apply -f "${DIR}/deployment-pulse.yaml"
kubectl rollout status deployment/pulse-api --timeout=90s
kubectl get deploy,rs,pods -l app=pulse-api -o wide

VICTIM=$(kubectl get pods -l app=pulse-api -o jsonpath='{.items[0].metadata.name}')
echo -e "\n[2/4] 模拟故障：删除 Pod ${VICTIM}，立刻观察 ReplicaSet 自动补齐..."
kubectl delete pod "${VICTIM}" --wait=false
sleep 2
kubectl get pods -l app=pulse-api
kubectl rollout status deployment/pulse-api --timeout=90s
echo "自愈完成后的 Pod 列表："
kubectl get pods -l app=pulse-api -o wide

echo -e "\n[3/4] 模拟业务高峰：一行命令扩容到 5 个副本..."
kubectl scale deployment pulse-api --replicas=5
kubectl rollout status deployment/pulse-api --timeout=90s
kubectl get pods -l app=pulse-api -o wide

echo -e "\n[4/4] 流量回落：缩容回 2 个副本..."
kubectl scale deployment pulse-api --replicas=2
kubectl rollout status deployment/pulse-api --timeout=90s
kubectl get deploy,rs,pods -l app=pulse-api

echo -e "\n✅ EP 05 验证完成！（如需清理可执行: kubectl delete -f ${DIR}/deployment-pulse.yaml）"
