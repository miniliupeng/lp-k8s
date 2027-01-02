#!/usr/bin/env bash
# EP 14 一键验证脚本：验证三类健康探针 + 压测 pulse-cloud /api/burn 触发 HPA 自动扩容
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${LAB_DIR}/../../.." && pwd)"
NS="ep14-ha-lab"

echo "==> [1/5] 确保 pulse-api:v1 镜像已构建并导入 Kind 集群"
docker build -t pulse-api:v1 "${REPO_ROOT}/pulse-cloud/api"
if command -v kind >/dev/null 2>&1 && kind get clusters 2>/dev/null | grep -qx "lp-k8s"; then
  kind load docker-image pulse-api:v1 --name lp-k8s
fi

echo "==> [2/5] 部署带 Startup/Readiness/Liveness 探针与 resources 限额的 pulse-ha-demo + HPA"
kubectl create namespace "${NS}" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n "${NS}" -f "${LAB_DIR}/deployment-pulse-ha.yaml"
kubectl apply -n "${NS}" -f "${LAB_DIR}/service-pulse-ha.yaml"
kubectl apply -n "${NS}" -f "${LAB_DIR}/hpa-pulse.yaml"
kubectl rollout status deployment/pulse-ha-demo -n "${NS}" --timeout=90s

echo "==> [3/5] 校验探针状态与 metrics-server 指标可用性"
POD="$(kubectl get pod -n "${NS}" -l app=pulse-ha-demo -o jsonpath='{.items[0].metadata.name}')"
kubectl exec -n "${NS}" "${POD}" -- node -e "
Promise.all([
  fetch('http://127.0.0.1:3000/healthz').then(r => r.text()),
  fetch('http://127.0.0.1:3000/readyz').then(r => r.text()),
]).then(([h, r]) => console.log('healthz:', h, '| readyz:', r));
"

if ! kubectl get apiservice v1beta1.metrics.k8s.io >/dev/null 2>&1; then
  echo ""
  echo "⚠️  当前集群尚未安装 metrics-server，HPA 指标将显示 <unknown>。"
  echo "👉 Kind 本地一键安装 metrics-server 可执行："
  echo "   kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml"
  echo "   kubectl patch -n kube-system deployment metrics-server --type=json -p '[{\"op\":\"add\",\"path\":\"/spec/template/spec/containers/0/args/-\",\"value\":\"--kubelet-insecure-tls\"}]'"
  exit 0
fi

echo "==> [4/5] 启动临时并发压测任务请求 /api/burn?ms=250（持续 45 秒触发 CPU 飙升）"
kubectl run load-gen -n "${NS}" --rm -i --restart=Never --image=pulse-api:v1 --image-pull-policy=IfNotPresent -- node -e "
const end = Date.now() + 45000;
async function worker() {
  while (Date.now() < end) {
    try { await fetch('http://pulse-ha-svc/api/burn?ms=250'); } catch {}
  }
}
Promise.all([worker(), worker(), worker(), worker()]).then(() => console.log('Load burst finished!'));
" &
LOAD_PID=$!

echo "==> [5/5] 实时观察 HPA CPU 指标与自动扩容副本数（每 10 秒采样一次）："
for i in 1 2 3 4 5; do
  sleep 10
  echo "--- 采样 #${i} ---"
  kubectl get hpa,pods -n "${NS}"
done
wait "${LOAD_PID}" || true

echo ""
echo "✅ 压测结束！停止施压后约 60 秒可再次执行 'kubectl get hpa,pods -n ${NS}' 观察自动缩容回 1 副本。"
echo "🧹 清理实验环境可执行：kubectl delete namespace ${NS}"
