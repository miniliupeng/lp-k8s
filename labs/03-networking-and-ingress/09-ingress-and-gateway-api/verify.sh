#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"

echo "=== [1/4] 部署演示后端（pulse-web + pulse-api）与 ClusterIP Service ==="
kubectl apply -f "$DIR/backends.yaml"
kubectl rollout status deployment/pulse-web --timeout=60s
kubectl rollout status deployment/pulse-api --timeout=60s

echo ""
echo "=== [2/4] 下发 Ingress 七层路由清单（含 ingressClassName 与 20m 上传放宽） ==="
kubectl apply -f "$DIR/ingress-pulse.yaml"
kubectl get ingressclass || true
kubectl get ingress pulse-gateway
kubectl describe ingress pulse-gateway

echo ""
echo "=== [3/4] 检查本地集群是否已安装 Ingress Controller ==="
if kubectl get pods -A -l app.kubernetes.io/component=controller --no-headers 2>/dev/null | grep -q Running; then
  echo "检测到运行中的 Ingress Controller，可直接执行以下测试命令："
  echo '  curl -i -H "Host: pulse.local" http://127.0.0.1/api'
else
  echo "提示：当前集群尚未安装 Ingress Controller（仅创建 Ingress 对象不会自动拉起代理）。"
  echo "在 Kind 集群一键安装 Ingress-Nginx："
  echo "  kubectl apply -f https://kind.sigs.k8s.io/examples/ingress/deploy-ingress-nginx.yaml"
fi

echo ""
echo "=== [4/4] 清理本集演示资源 ==="
kubectl delete -f "$DIR/ingress-pulse.yaml" -f "$DIR/backends.yaml" --ignore-not-found
echo "✅ EP 09 Ingress 清单与路由结构验证完成！（Gateway API 参考清单见 gateway-api-sample.yaml）"
