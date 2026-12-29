#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "============================================================"
echo "《云原生漫游指南 · K8s》EP 07 一键验证脚本"
echo "  1) 部署 DaemonSet，验证每台 Worker 节点正好 1 个守护 Pod"
echo "  2) 运行一次性 Job，观察 2 个任务并行跑完并变为 Completed"
echo "  3) 部署带 Forbid + Asia/Shanghai 的 CronJob 并手动触发一次测试"
echo "============================================================"

echo -e "\n[1/3] 部署 DaemonSet (node-log-agent)..."
kubectl apply -f "${DIR}/daemonset-log-agent.yaml"
kubectl rollout status daemonset/node-log-agent --timeout=90s
kubectl get ds node-log-agent
kubectl get pods -l app=node-log-agent -o wide

echo -e "\n[2/3] 运行一次性批处理 Job (pulse-db-migrate)..."
kubectl delete job pulse-db-migrate --ignore-not-found >/dev/null 2>&1 || true
kubectl apply -f "${DIR}/job-db-migrate.yaml"
kubectl wait --for=condition=complete job/pulse-db-migrate --timeout=90s
kubectl get job pulse-db-migrate
kubectl get pods -l job-name=pulse-db-migrate

echo -e "\n[3/3] 部署 CronJob 并手动触发一次即时 Job 验证..."
kubectl apply -f "${DIR}/cronjob-backup.yaml"
kubectl get cronjob pulse-scheduled-backup
kubectl delete job pulse-backup-manual --ignore-not-found >/dev/null 2>&1 || true
kubectl create job --from=cronjob/pulse-scheduled-backup pulse-backup-manual
kubectl wait --for=condition=complete job/pulse-backup-manual --timeout=90s
kubectl logs job/pulse-backup-manual

echo -e "\n✅ EP 07 验证完成！（清理命令: kubectl delete -f ${DIR}/）"
