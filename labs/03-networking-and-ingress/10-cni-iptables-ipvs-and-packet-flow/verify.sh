#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"

echo "=== [1/5] 部署跨节点网络探针 Pod 与 ClusterIP Service ==="
kubectl apply -f "$DIR/net-debug-pods.yaml"
kubectl rollout status deployment/net-probe --timeout=90s

echo ""
echo "=== [2/5] 查看两个 Pod 所在节点与分配的扁平网络 IP ==="
kubectl get pods -l app=net-probe -o wide

POD_A="$(kubectl get pods -l app=net-probe -o jsonpath='{.items[0].metadata.name}')"
POD_B_IP="$(kubectl get pods -l app=net-probe -o jsonpath='{.items[1].status.podIP}')"

echo ""
echo "=== [3/5] 钻进 Pod A 查看容器内 eth0（veth pair 一端）、MTU 与路由表 ==="
kubectl exec "$POD_A" -- ip addr show eth0
kubectl exec "$POD_A" -- ip route

echo ""
echo "=== [4/5] 验证跨节点 Pod 之间无需 NAT 直接互通 + 查看 kube-proxy 模式 ==="
kubectl exec "$POD_A" -- ping -c 3 "$POD_B_IP"
kubectl -n kube-system get configmap kube-proxy -o jsonpath='{.data.config\.conf}' | grep -E "mode:|clusterCIDR:" || true

echo ""
echo "=== [5/5] 清理本集实验资源 ==="
kubectl delete -f "$DIR/net-debug-pods.yaml" --ignore-not-found
echo "✅ EP 10 网络底层（eth0 / MTU / 路由 / 跨节点直连）验证完成！"
