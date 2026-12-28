#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "============================================================"
echo "《云原生漫游指南 · K8s》EP 04 一键验证脚本"
echo "  1) 验证同 Pod 双容器共享 Pause 根容器网络命名空间"
echo "  2) 实测 preStop(5s) -> SIGTERM -> 优雅退出的完整日志"
echo "  3) 对比 PID 1 吞掉 SIGTERM 触发超时 SIGKILL 的耗时差异"
echo "============================================================"

echo -e "\n[1/4] 部署双容器 Pod（pod-pause-demo）验证共享 127.0.0.1..."
kubectl delete pod pod-pause-demo pod-graceful-demo pod-pid1-trap --ignore-not-found --wait=false >/dev/null 2>&1 || true
kubectl apply -f "${DIR}/pod-pause-shared-net.yaml"
kubectl wait --for=condition=Ready pod/pod-pause-demo --timeout=90s
sleep 3
kubectl logs pod-pause-demo -c inspector

NODE=$(kubectl get pod pod-pause-demo -o jsonpath='{.spec.nodeName}')
echo -e "\n[2/4] 钻进 Kind 节点 (${NODE}) 亲眼揪出隐藏的 pause 根容器..."
if command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' | grep -qx "${NODE}"; then
  docker exec "${NODE}" crictl pods --name pod-pause-demo
else
  echo "(提示：未检测到名为 ${NODE} 的本地 Kind 容器，跳过节点内 crictl 检查)"
fi

echo -e "\n[3/4] 部署并删除 pod-graceful-demo，观察 preStop -> SIGTERM -> Exit 0..."
kubectl apply -f "${DIR}/pod-graceful-shutdown.yaml"
kubectl wait --for=condition=Ready pod/pod-graceful-demo --timeout=60s
(sleep 1 && kubectl delete pod pod-graceful-demo --wait=false >/dev/null) &
kubectl logs -f pod-graceful-demo || true

echo -e "\n[4/4] 对比反面教材 pod-pid1-trap（吞掉 SIGTERM 卡满 8 秒后才被 SIGKILL）..."
kubectl apply -f "${DIR}/pod-pid1-trap.yaml"
kubectl wait --for=condition=Ready pod/pod-pid1-trap --timeout=60s
T0=$(date +%s)
kubectl delete pod pod-pid1-trap >/dev/null
T1=$(date +%s)
echo "pod-pid1-trap 删除耗时: $((T1 - T0)) 秒（被硬拖满 terminationGracePeriodSeconds=8s 后强制 SIGKILL）"

echo -e "\n清理实验 Pod..."
kubectl delete pod pod-pause-demo --ignore-not-found >/dev/null
echo "✅ EP 04 全部验证完成！"
