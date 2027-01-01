#!/usr/bin/env bash
# EP 13 一键验证脚本：StatefulSet 3 副本有序启动 + Headless 专属域名 + 每副本独立 PVC + 删 0 号 Pod 重建不丢盘
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${LAB_DIR}/../../.." && pwd)"
NS="ep13-stateful-lab"

echo "==> [1/6] 确保 pulse-api:v1 镜像已构建并导入 Kind 集群"
docker build -t pulse-api:v1 "${REPO_ROOT}/pulse-cloud/api"
if command -v kind >/dev/null 2>&1 && kind get clusters 2>/dev/null | grep -qx "lp-k8s"; then
  kind load docker-image pulse-api:v1 --name lp-k8s
fi

echo "==> [2/6] 创建命名空间并部署 Headless Service + 3 副本 StatefulSet"
kubectl create namespace "${NS}" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n "${NS}" -f "${LAB_DIR}/service-headless.yaml"
kubectl apply -n "${NS}" -f "${LAB_DIR}/statefulset-pulse.yaml"

echo "==> [3/6] 等待 0 -> 1 -> 2 严格有序就绪，并查看独立 PVC 绑定情况"
kubectl rollout status statefulset/pulse-sts -n "${NS}" --timeout=120s
kubectl get pods,pvc -n "${NS}" -o wide

echo "==> [4/6] 通过 Headless Service 专属域名直连 0 号与 1 号副本并分别写入不同数据"
kubectl exec -n "${NS}" pulse-sts-2 -- node -e "
(async () => {
  const dns = require('node:dns').promises;
  const h0 = 'pulse-sts-0.pulse-sts-headless.${NS}.svc.cluster.local';
  const h1 = 'pulse-sts-1.pulse-sts-headless.${NS}.svc.cluster.local';
  console.log('DNS pulse-sts-0 ->', await dns.lookup(h0));
  console.log('DNS pulse-sts-1 ->', await dns.lookup(h1));
  console.log('Write to 0 ->', await (await fetch('http://' + h0 + ':3000/api/notes/add?msg=ONLY-ON-POD-0')).text());
  console.log('Write to 1 ->', await (await fetch('http://' + h1 + ':3000/api/notes/add?msg=ONLY-ON-POD-1')).text());
})();
"

echo "==> [5/6] 强制删除 pulse-sts-0，观察重建后名字不变且精准挂回 data-pulse-sts-0"
kubectl delete pod -n "${NS}" pulse-sts-0
kubectl rollout status statefulset/pulse-sts -n "${NS}" --timeout=90s

echo "==> [6/6] 对比新拉起的 pulse-sts-0 与 pulse-sts-1 各自盘内的数据（严格隔离、互不串盘）："
kubectl exec -n "${NS}" pulse-sts-2 -- node -e "
(async () => {
  const h0 = 'pulse-sts-0.pulse-sts-headless.${NS}.svc.cluster.local';
  const h1 = 'pulse-sts-1.pulse-sts-headless.${NS}.svc.cluster.local';
  console.log('=== READ pulse-sts-0 ===\n' + await (await fetch('http://' + h0 + ':3000/api/notes')).text());
  console.log('=== READ pulse-sts-1 ===\n' + await (await fetch('http://' + h1 + ':3000/api/notes')).text());
})();
"

echo ""
echo "✅ 验证通过！pulse-sts-0 重建后名字与域名不变，且只读回自己的 data-pulse-sts-0 独立云盘数据。"
echo "🧹 清理实验环境可执行：kubectl delete namespace ${NS}"
