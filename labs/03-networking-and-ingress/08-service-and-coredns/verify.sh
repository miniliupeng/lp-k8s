#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"

echo "=== [1/6] 部署 2 副本 pulse-api Deployment 与 ClusterIP / NodePort Service ==="
kubectl apply -f "$DIR/deployment-pulse-api.yaml"
kubectl apply -f "$DIR/service-clusterip.yaml"
kubectl apply -f "$DIR/service-nodeport.yaml"
kubectl rollout status deployment/pulse-api --timeout=90s

echo ""
echo "=== [2/6] 查看当前 Pod 真实 IP 与 Service 固定 ClusterIP ==="
kubectl get pods -l app=pulse-api -o wide
kubectl get svc pulse-api-svc pulse-api-np

echo ""
echo "=== [3/6] 查看 EndpointSlice 动态维护的后端 Pod IP 列表 ==="
kubectl get endpointslices -l kubernetes.io/service-name=pulse-api-svc

echo ""
echo "=== [4/6] 使用临时 Pod 验证 CoreDNS 域名解析与服务访问 ==="
kubectl run ep08-dns-check --rm -i --restart=Never --image=busybox:1.36 -- sh -c '
  echo "--- /etc/resolv.conf ---"
  cat /etc/resolv.conf
  echo "--- nslookup pulse-api-svc ---"
  nslookup pulse-api-svc
  echo "--- HTTP 访问 http://pulse-api-svc:8080 ---"
  wget -qO- http://pulse-api-svc:8080 | head -n 5
'

echo ""
echo "=== [5/6] 删除一个 Pod 制造 IP 漂移，观察 Service 与 EndpointSlice 自动无缝切换 ==="
VICTIM="$(kubectl get pods -l app=pulse-api -o jsonpath='{.items[0].metadata.name}')"
echo "即将删除 Pod: $VICTIM"
kubectl delete pod "$VICTIM"
kubectl rollout status deployment/pulse-api --timeout=60s
kubectl get pods -l app=pulse-api -o wide
kubectl get endpointslices -l kubernetes.io/service-name=pulse-api-svc

echo "再次通过稳定服务名访问，验证零感知："
kubectl run ep08-after-drift --rm -i --restart=Never --image=busybox:1.36 -- sh -c '
  wget -qO- http://pulse-api-svc:8080 | head -n 3
'

echo ""
echo "=== [6/6] 清理本集实验资源 ==="
kubectl delete -f "$DIR/service-nodeport.yaml" -f "$DIR/service-clusterip.yaml" -f "$DIR/deployment-pulse-api.yaml" --ignore-not-found
echo "✅ EP 08 Service 与 CoreDNS 全部验证完成！"
