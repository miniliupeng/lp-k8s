# EP 06：零停机滚动更新、蓝绿/金丝雀与一键回滚

> **配套视频**：《云原生漫游指南 · K8s》第 06 集（主讲：迷你二鹏）  
> **配套靶场实验**：[`labs/02-workloads-and-rollout/06-rolling-update-and-rollback/`](../../labs/02-workloads-and-rollout/06-rolling-update-and-rollback/)

---

## 一、Deployment 默认如何做到零停机发版？

当你修改 Deployment 的容器镜像版本（例如从 `v1` 升到 `v2`）并执行 `kubectl apply` 时，Deployment 默认采用 **`RollingUpdate`（滚动更新）** 策略：
- **不会**一次性停掉所有旧 Pod 再拉新 Pod；
- 而是新建一个 `v2` 的 ReplicaSet，分批拉起新 Pod，等新 Pod 真正就绪后再逐步缩减旧 `v1` ReplicaSet 的副本数，整个过程中始终有健康实例对外提供服务。

---

## 二、精确控制更新节奏：`maxSurge` 与 `maxUnavailable`

在 `spec.strategy.rollingUpdate` 里有两个最核心的参数：

```yaml
spec:
  replicas: 4
  revisionHistoryLimit: 10
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1          # 更新期间，最多允许临时比期望值多起 1 个 Pod（4 + 1 = 5）
      maxUnavailable: 0    # 更新期间，允许不可用的旧 Pod 数为 0（必须等新 Pod Ready 才停旧 Pod）
```

以 `replicas: 4`、`maxSurge: 1`、`maxUnavailable: 0` 为例，完整交替节奏如下：
1. 新建 `RS-v2`，先拉起第 1 个新 Pod（此时总 Pod = `4 旧 + 1 新 = 5`）；
2. 等这个新 Pod 通过 `readinessProbe` 变为 `Ready` 后，再缩减 1 个 `RS-v1` 旧 Pod（`3 旧 + 1 新`）；
3. 重复上述步骤，直到变为 `0 旧 + 4 新`，旧的 `RS-v1` 仍保留在集群里（副本数为 0），随时待命用于秒级回滚。

---

## 三、常用发布与秒级回滚命令

```bash
# 1. 触发滚动更新（推荐改 YAML 后 apply，或直接 set image）
kubectl apply -f deployment-v2.yaml
kubectl rollout status deployment/pulse-api

# 2. 查看历史版本（Revision）
kubectl rollout history deployment/pulse-api

# 3. 发现新版本异常（如镜像错误或业务报错），一键回滚到上一版
kubectl rollout undo deployment/pulse-api

# 4. 指定回滚到某个历史版本
kubectl rollout undo deployment/pulse-api --to-revision=1
```

**回滚为什么能秒级完成？**  
因为 Deployment 默认保留了旧版本的 ReplicaSet（对应之前每个 Revision 的 Pod 模板）。执行 `rollout undo` 时，它无需重新猜旧配置，直接把旧 ReplicaSet 副本数拉回期望值、把故障新 ReplicaSet 缩回 `0`。

---

## 四、三种生产发布策略对比：滚动更新 vs 蓝绿 vs 金丝雀

| 发布策略 | 工作方式 | 优点 | 代价 / 适用场景 |
| :--- | :--- | :--- | :--- |
| **滚动更新（RollingUpdate）** | 分批拉新停旧，K8s 原生默认 | 省资源、配置简单、开箱即用 | 发布期间新旧版本并存，需注意接口/数据结构前向兼容 |
| **蓝绿发布（Blue-Green）** | 并行部署完整新环境（绿），验证通过后切 Service 标签全量切流 | 切换和回滚均为瞬间完成，无新旧混跑 | 发版窗口期需要 **2 倍计算资源** |
| **金丝雀发布（Canary）** | 先放少量新副本承接 5%~20% 真实流量观察报错率，再逐步放量 | 爆炸半径极小，最适合核心高流量业务 | 精准按权重/请求头分流通常需配合 Ingress / Gateway API / Argo Rollouts |

---

## 五、生产发版必查的 3 个坑

1. **没配 `readinessProbe` 就跑滚动更新**：如果不配就绪探针，K8s 只要看到容器进程启动了就立刻当成 `Ready` 并开始停旧 Pod——而此时应用可能还在初始化或连接数据库，流量一进来就会报错。
2. **用 `:latest` 标签导致更新不生效**：只更新了镜像内容但 YAML 里仍写 `image: pulse-api:latest`，Deployment 认为 Pod 模板未变化，不会触发滚动更新。生产一律使用明确语义化版本号或 Git SHA（如 `v1.2.0`）。
3. **把 `revisionHistoryLimit` 设成 `0`**：会立即清理历史 ReplicaSet，导致出故障时无法使用 `kubectl rollout undo` 回滚。生产建议保持默认值 `10` 或至少 `3~5`。

---

## 六、动手实操验证

```bash
cd labs/02-workloads-and-rollout/06-rolling-update-and-rollback
chmod +x verify.sh
./verify.sh
```

脚本会带你完整演练：部署 `v1`（4 副本）→ 零停机滚动更新到 `v2` → 故意部署错误镜像模拟发版卡死 → 用 `kubectl rollout undo` 秒级回滚恢复健康！

---

## 下集预告（EP 07）

下一集收官第 2 章工作负载：**《守护进程与离线任务：DaemonSet、Job 与 CronJob》**，讲清日志采集 Agent 为什么用 DaemonSet，以及定时任务并发策略如何避坑。
