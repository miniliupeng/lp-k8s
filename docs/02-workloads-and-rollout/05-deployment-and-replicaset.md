# EP 05：Deployment 与 ReplicaSet——故障自愈与弹性扩缩

> **配套视频**：《云原生漫游指南 · K8s》第 05 集（主讲：迷你二鹏）  
> **配套靶场实验**：[`labs/02-workloads-and-rollout/05-deployment-and-replicaset/`](../../labs/02-workloads-and-rollout/05-deployment-and-replicaset/)

---

## 一、为什么线上几乎不直接建裸 Pod？

单个 Pod（裸 Pod）一旦被误删，或者所在 Worker 节点宕机，它就会彻底消失，Kubernetes 不会自动重新拉起。

在生产环境中，无状态应用（如 Web API、前端网关、微服务后端）几乎一律交给 **Deployment** 托管，解决两个最核心的问题：
1. **故障自动自愈**：无论 Pod 崩溃还是节点故障，控制器都会在数秒内拉起新副本补齐。
2. **弹性水平扩缩**：流量高峰时一行命令（或配合 HPA）即可不停服扩容，低谷时缩容节省成本。

---

## 二、为什么中间多了一层 ReplicaSet？

创建 Deployment 后运行 `kubectl get all`，会看到三层对象：

```text
Deployment (pulse-api)          ── 管理多个版本的发布、滚动更新与回滚
  └── ReplicaSet (pulse-api-xxx) ── 只负责盯紧当前版本的 Pod 副本数始终等于 replicas
        ├── Pod (pulse-api-xxx-a)
        ├── Pod (pulse-api-xxx-b)
        └── Pod (pulse-api-xxx-c)
```

为什么要多这一层 **ReplicaSet**，而不是让 Deployment 直接管 Pod？
- **职责解耦**：ReplicaSet 只干一件事——维持期望副本数（少补多删）。
- **支撑滚动更新与一键回滚**：当应用从 `v1` 升级到 `v2` 时，Deployment 会新建一个 `v2` 的 ReplicaSet，逐步增加新副本、减少旧副本；如果新版本出现故障，只需把流量和副本切回保留着的 `v1` ReplicaSet，即可秒级回滚。
- 日常运维中，我们只操作 **Deployment**，极少直接修改 ReplicaSet。

---

## 三、Label Selector 匹配机制与控制循环

看一份标准生产 Deployment YAML 的三块核心结构：

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: pulse-api
spec:
  replicas: 3                     # ① 期望副本数
  selector:
    matchLabels:
      app: pulse-api              # ② 按 Label 标签认领 Pod（创建后不可修改）
  template:                       # ③ Pod 模板（复用 EP 04 优雅停机与资源限额）
    metadata:
      labels:
        app: pulse-api            # 必须与 selector.matchLabels 完全一致
    spec:
      terminationGracePeriodSeconds: 30
      containers:
        - name: pulse-api
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
          resources:
            requests:
              cpu: "50m"
              memory: "64Mi"
            limits:
              cpu: "200m"
              memory: "128Mi"
          lifecycle:
            preStop:
              exec:
                command: ["sh", "-c", "sleep 5"]
```

**核心运转逻辑（Reconcile 控制循环）**：
1. ReplicaSet **不靠名称**认领 Pod，而是完全依据 `selector.matchLabels` 与 Pod 上的 `labels` 匹配。
2. 后台控制器不断执行 **观察（Observe）→ 对比（Diff）→ 修正（Act）**：检查集群里带有 `app: pulse-api` 的健康 Pod 数量；只要少于 `replicas` 设定值，立刻照着 `template` 拉起新副本。

---

## 四、常用命令速查

```bash
# 1. 声明式部署 Deployment
kubectl apply -f deployment-pulse.yaml

# 2. 查看三层对象（Deployment / ReplicaSet / Pod）
kubectl get deploy,rs,pods -l app=pulse-api -o wide

# 3. 手动删除一个 Pod，观察自愈恢复
kubectl delete pod <pod-name>
kubectl get pods -l app=pulse-api

# 4. 线上不停服弹性扩缩容
kubectl scale deployment pulse-api --replicas=5
kubectl scale deployment pulse-api --replicas=3
```

---

## 五、实际项目里容易踩的 3 个坑

1. **`selector` 创建后不可修改**：强行改动已有 Deployment 的 `selector.matchLabels` 再 `apply`，API Server 会直接拒绝报错（防止旧 Pod 脱管成为孤儿）。
2. **扩容前未配置 `requests` / `limits`**：没有声明资源需求时，调度器无法准确评估节点剩余容量，扩容很容易把大量高负载 Pod 塞进同一台 Worker 导致节点过载。
3. **手动 `kubectl scale` 后未同步 Git 里的 YAML**：临时命令行扩容后若忘记更新代码库里的 `replicas`，下次 CI/CD 重新执行 `kubectl apply` 会把副本数悄悄覆盖回旧值。

---

## 六、动手实操验证

在 Kind 多节点集群中直接运行本集配套脚本：

```bash
cd labs/02-workloads-and-rollout/05-deployment-and-replicaset
chmod +x verify.sh
./verify.sh
```

脚本会自动完成：部署 3 副本 `pulse-api` → 展示三层对象与跨节点分布 → 删除 1 个 Pod 验证秒级自愈 → 扩容到 5 副本并验证全部 Ready → 缩容回 2 副本。

---

## 下集预告（EP 06）

下一集继续深入 Deployment 的发版核心：**《零停机滚动更新、蓝绿/金丝雀与一键回滚》**，详细拆解 `maxSurge` / `maxUnavailable` 与 `kubectl rollout undo`。
