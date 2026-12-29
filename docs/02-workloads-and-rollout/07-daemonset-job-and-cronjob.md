# EP 07：守护进程与离线任务——DaemonSet、Job 与 CronJob

> **配套视频**：《云原生漫游指南 · K8s》第 07 集（主讲：迷你二鹏）  
> **配套靶场实验**：[`labs/02-workloads-and-rollout/07-daemonset-job-and-cronjob/`](../../labs/02-workloads-and-rollout/07-daemonset-job-and-cronjob/)

---

## 一、为什么 Deployment 不能包打天下？

Deployment 适合管理**长期在线运行、无状态**的业务服务（比如 Web API）。但在真实集群里还有两类高频工作负载并不适合用 Deployment：
1. **每台节点有且仅有一个的守护代理**：如日志采集 Agent（Fluent Bit / Filebeat）、节点监控（Node Exporter）、CNI 网络插件。
2. **跑完就退出的批处理与定时任务**：如数据库结构迁移、离线报表计算、每日凌晨定时备份。如果强行放到 Deployment 里，脚本正常退出返回 `0`，控制器反而会认为它挂了并陷入无限重启。

针对这两类场景，K8s 专门提供了三个原生工作负载：**`DaemonSet`**、**`Job`** 与 **`CronJob`**。

---

## 二、DaemonSet：每台节点自动部署一个「守护进程」

DaemonSet 的特点非常直观——**它没有 `replicas` 字段**，而是保证集群里每一台符合条件的节点上**不多不少正好运行 1 个 Pod**：
- 新节点加入集群时，自动在上面拉起 1 个守护 Pod；
- 节点下线移除时，该节点上的守护 Pod 自动被回收；
- 如需让守护进程也跑在 `control-plane` 主控节点上，只需在 `spec.template.spec.tolerations` 中添加对应污点容忍。

```yaml
apiVersion: apps/v1
kind: DaemonSet
metadata:
  name: node-log-agent
spec:
  selector:
    matchLabels:
      app: node-log-agent
  template:
    metadata:
      labels:
        app: node-log-agent
    spec:
      containers:
        - name: agent
          image: busybox:1.36
          command: ["sh", "-c", "while true; do echo collecting logs on $HOSTNAME; sleep 30; done"]
```

---

## 三、Job：跑完即止的一次性批处理任务

Job 专门用来管理「有明确终点」的批处理任务：
- 容器正常退出（Exit Code `0`）后，Pod 状态变为 **`Completed`**（不再重启）；
- `spec.template.spec.restartPolicy` 只能设为 **`Never`** 或 **`OnFailure`**（不能设 `Always`）；
- 核心参数：
  - `completions`：总共需要成功完成的任务次数；
  - `parallelism`：同一时刻最多并行跑几个 Pod；
  - `backoffLimit`：失败后最多重试几次（默认 `6`）；
  - `ttlSecondsAfterFinished`：任务结束多少秒后自动清理 Job 和已完成的 Pod（防止集群堆满垃圾对象）。

---

## 四、CronJob：按计划调度的定时任务与并发策略

CronJob 本质上是「给 Job 套了一层标准 5 位 Linux Cron 定时器」：

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: pulse-db-backup
spec:
  schedule: "0 2 * * *"            # 每天凌晨 02:00 触发
  timeZone: "Asia/Shanghai"        # 显式指定东八区时区（K8s 1.27+，避免默认 UTC 踩坑！）
  concurrencyPolicy: Forbid        # 上一次未跑完时跳过本次，防止任务重叠雪崩
  successfulJobsHistoryLimit: 3    # 仅保留最近 3 次成功记录
  failedJobsHistoryLimit: 3        # 仅保留最近 3 次失败记录
  jobTemplate:
    spec:
      ttlSecondsAfterFinished: 300
      template:
        spec:
          restartPolicy: OnFailure
          containers:
            - name: backup
              image: busybox:1.36
              command: ["sh", "-c", "echo backup started && sleep 5 && echo backup done"]
```

### `concurrencyPolicy`（并发策略）三选一：
| 策略 | 行为 | 适用场景 |
| :--- | :--- | :--- |
| **`Allow`**（默认） | 上一个没跑完也照常起新 Job | 相互独立、极短且无共享锁的轻量任务（慢任务极易雪崩！） |
| **`Forbid`**（强烈推荐） | 上一个还在跑时，直接跳过本次调度 | 数据库备份、财务对账、数据同步等不可重叠任务 |
| **`Replace`** | 直接终止尚未跑完的旧 Job，启动新 Job | 缓存全量刷新、只关心最新快照的统计任务 |

---

## 五、生产必避的 3 个真实深坑

1. **忘了配历史清理，集群堆满上万个 `Completed` Pod**：务必给 Job 配置 `ttlSecondsAfterFinished`，给 CronJob 配置 `successfulJobsHistoryLimit` 和 `failedJobsHistoryLimit`（如均设为 `3`）。
2. **慢任务保留默认 `concurrencyPolicy: Allow` 导致雪崩**：当单次执行耗时偶尔超过调度周期时，旧任务没完新任务又叠上来，很快吃光节点 CPU 和数据库连接。
3. **忽略 `timeZone` 导致定时错位 8 小时**：CronJob 默认按 **UTC 零时区**调度，写 `0 2 * * *` 会在北京时间上午 10 点才跑！K8s 1.27+ 务必显式声明 `timeZone: "Asia/Shanghai"`。

---

## 六、第 2 章工作负载选型速查

| 场景 | 选型 |
| :--- | :--- |
| 长期在线无状态服务（API / 前端 / 网关） | **Deployment** |
| 每台节点必跑 1 个（日志 / 监控 / CNI 网络） | **DaemonSet** |
| 一次性批处理（数据迁移 / 离线计算） | **Job** |
| 周期性定时任务（凌晨备份 / 定时报表） | **CronJob** |

---

## 七、动手实操验证

```bash
cd labs/02-workloads-and-rollout/07-daemonset-job-and-cronjob
chmod +x verify.sh
./verify.sh
```

---

## 下一集预告（EP 08）

第 2 章《无状态工作负载》圆满收官！下一集正式进入第 3 章《集群网络与流量网关》：**《Service 与 CoreDNS：彻底解决 Pod IP 漂移》**！
