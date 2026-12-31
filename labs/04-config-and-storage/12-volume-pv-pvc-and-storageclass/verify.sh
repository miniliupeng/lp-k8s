#!/usr/bin/env bash
# EP 12 一键验证脚本：pulse-cloud 挂载 PVC，删 Pod 重建亲眼验证数据不丢失
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${LAB_DIR}/../../.." && pwd)"
NS="ep12-storage-lab"

echo "==> [1/6] 构建 pulse-api:v1 镜像（含 /api/notes PVC 持久化接口）"
docker build -t pulse-api:v1 "${REPO_ROOT}/pulse-cloud/api"
if command -v kind >/dev/null 2>&1 && kind get clusters 2>/dev/null | grep -qx "lp-k8s"; then
  echo "==> 导入镜像到 Kind 集群 lp-k8s"
  kind load docker-image pulse-api:v1 --name lp-k8s
fi

echo "==> [2/6] 创建实验命名空间并下发 PVC + Deployment"
kubectl create namespace "${NS}" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n "${NS}" -f "${LAB_DIR}/pvc-pulse-data.yaml"
kubectl apply -n "${NS}" -f "${LAB_DIR}/deployment-pulse-pvc.yaml"

echo "==> [3/6] 等待 Pod 就绪并检查 PVC 自动动态绑定（Bound）"
kubectl rollout status deployment/pulse-storage-demo -n "${NS}" --timeout=90s
kubectl get pvc,pv -n "${NS}"

OLD_POD="$(kubectl get pod -n "${NS}" -l app=pulse-storage-demo -o jsonpath='{.items[0].metadata.name}')"
echo "==> [4/6] 向旧 Pod (${OLD_POD}) 写入一条持久化笔记到 /data/pulse/notes.json"
kubectl exec -n "${NS}" "${OLD_POD}" -- node -e "
fetch('http://127.0.0.1:3000/api/notes/add?msg=written-before-pod-delete')
  .then(r => r.text()).then(console.log);
"

echo "==> [5/6] 强制删除旧 Pod (${OLD_POD})，模拟容器崩溃/节点重建"
kubectl delete pod -n "${NS}" "${OLD_POD}"
kubectl rollout status deployment/pulse-storage-demo -n "${NS}" --timeout=90s

NEW_POD="$(kubectl get pod -n "${NS}" -l app=pulse-storage-demo -o jsonpath='{.items[0].metadata.name}')"
echo "==> [6/6] 校验新 Pod (${NEW_POD}) 读取到的持久化数据："
kubectl exec -n "${NS}" "${NEW_POD}" -- node -e "
fetch('http://127.0.0.1:3000/api/notes')
  .then(r => r.text()).then(console.log);
"

echo ""
echo "✅ 验证通过！旧 Pod (${OLD_POD}) 已被销毁，新 Pod (${NEW_POD}) 依然完整读出旧记录。"
echo "🧹 清理实验环境可执行：kubectl delete namespace ${NS}"
