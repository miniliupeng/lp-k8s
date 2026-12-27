#!/bin/sh
set -e
DIR=$(cd "$(dirname "$0")" && pwd)

echo ">>> [1/3] 校验本地 Kubernetes 集群连通性..."
kubectl cluster-info >/dev/null
kubectl get nodes

echo ">>> [2/3] 应用 EP 01 声明式 YAML (replicas: 3)..."
kubectl apply -f "$DIR/deployment.yaml"
kubectl rollout status deployment/nginx-web --timeout=90s

echo ">>> [3/3] 查看 3 个健康副本及其节点与内部 IP 分布："
kubectl get pods -l app=nginx-web -o wide
echo ">>> 验证通过！尝试执行 kubectl delete pod <任一名称> 亲眼见证控制器自动自愈。"
