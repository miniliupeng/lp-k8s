#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"

echo "=== [1/5] 创建 ConfigMap、Secret 并启动演示 Deployment ==="
kubectl apply -f "$DIR/configmap-pulse.yaml"
kubectl apply -f "$DIR/secret-pulse.yaml"
kubectl apply -f "$DIR/deployment-pulse-config.yaml"
kubectl rollout status deployment/pulse-config-demo --timeout=90s

POD="$(kubectl get pods -l app=pulse-config-demo -o jsonpath='{.items[0].metadata.name}')"

echo ""
echo "=== [2/5] 查看初始环境变量 vs Volume 挂载文件内容 ==="
kubectl exec "$POD" -- sh -c 'echo "ENV APP_ENV=$APP_ENV | LOG_LEVEL=$LOG_LEVEL | DB_PASSWORD_LEN=${#DB_PASSWORD}"; cat /etc/pulse/app.json'

echo ""
echo "=== [3/5] 揭穿 Base64 ≠ 加密：一行命令即可解码 Secret ==="
RAW_B64="$(kubectl get secret pulse-secret -o jsonpath='{.data.DB_PASSWORD}')"
echo "Secret Base64 原文: $RAW_B64"
echo "Base64 直接解码结果: $(echo "$RAW_B64" | base64 -d)"

echo ""
echo "=== [4/5] 现场修改 ConfigMap，观察环境变量冻结 vs Volume 自动热更新 ==="
kubectl patch configmap pulse-config --type merge -p '{"data":{"LOG_LEVEL":"debug","app.json":"{\n  \"featureBanner\": \"v2-hot-reloaded!\",\n  \"maxUploadMB\": 50\n}\n"}}'
echo "已更新 ConfigMap（LOG_LEVEL->debug, featureBanner->v2-hot-reloaded!），等待 kubelet 同步软链接（最长 75 秒）..."
for i in $(seq 1 15); do
  if kubectl exec "$POD" -- grep -q "v2-hot-reloaded!" /etc/pulse/app.json 2>/dev/null; then
    echo "✅ 第 $((i*5)) 秒检测到 Volume 文件已自动热更新！"
    break
  fi
  sleep 5
done
kubectl exec "$POD" -- sh -c 'echo "环境变量依然是旧值 -> LOG_LEVEL=$LOG_LEVEL"; echo "挂载文件已是新值 ->"; cat /etc/pulse/app.json'

echo ""
echo "=== [5/5] 清理本集实验资源 ==="
kubectl delete -f "$DIR/deployment-pulse-config.yaml" -f "$DIR/secret-pulse.yaml" -f "$DIR/configmap-pulse.yaml" --ignore-not-found
echo "✅ EP 11 ConfigMap 热更新差异与 Secret 验证完成！"
