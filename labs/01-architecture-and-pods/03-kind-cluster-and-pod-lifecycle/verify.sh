#!/usr/bin/env bash
set -euo pipefail

CLUSTER_NAME="lp-k8s"

echo "==> 1. 检查 kind 与 kubectl 是否已安装"
command -v kind >/dev/null || { echo "请先安装 kind: https://kind.sigs.k8s.io/"; exit 1; }
command -v kubectl >/dev/null || { echo "请先安装 kubectl"; exit 1; }

if ! kind get clusters | grep -qx "$CLUSTER_NAME"; then
  echo "==> 2. 创建 1 Master + 2 Worker 多节点本地集群 ($CLUSTER_NAME)"
  kind create cluster --name "$CLUSTER_NAME" --config kind-cluster.yaml
else
  echo "==> 2. 集群 $CLUSTER_NAME 已存在，跳过创建"
fi

echo "==> 3. 查看集群节点状态"
kubectl get nodes -o wide

echo "==> 4. 部署 InitContainer + Sidecar 协同示例 Pod"
kubectl apply -f pod-init-sidecar.yaml
kubectl wait --for=condition=Ready pod/pulse-pod-demo --timeout=90s
kubectl get pod pulse-pod-demo -o wide

echo "==> 5. 验证 Sidecar 通过 127.0.0.1 访问主容器 & 共享卷内容"
kubectl logs pulse-pod-demo -c sidecar-log-watcher --tail=4

echo "==> 6. 部署两个排障靶场 Pod (ImagePullBackOff / CrashLoopBackOff)"
kubectl apply -f pod-broken-image.yaml
kubectl apply -f pod-crashloop.yaml
sleep 8
kubectl get pods

echo ""
echo "🎉 靶场就绪！请按视频里的「排障三板斧」动手定位故障："
echo "  1) kubectl describe pod pulse-broken-image | tail -n 15"
echo "  2) kubectl logs pulse-crashloop --previous"
echo "  3) kubectl exec -it pulse-pod-demo -c web-main -- sh"
echo ""
echo "清理实验 Pod: kubectl delete -f pod-init-sidecar.yaml -f pod-broken-image.yaml -f pod-crashloop.yaml"
