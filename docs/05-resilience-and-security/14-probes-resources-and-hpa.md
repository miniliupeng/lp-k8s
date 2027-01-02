# EP 14 · 高可用三件套：健康探针、资源配额与 HPA 自动扩容

> 配套视频：《云原生漫游指南 · K8s》第 14 集（第五章开启 · 全免费开源）  
> 配套真项目：[`pulse-cloud/api/server.js`](../../pulse-cloud/api/server.js)（直接复用内置 `/healthz`、`/readyz` 与 `/api/burn` 压测接口）  
> 配套靶场：[`labs/05-resilience-and-security/14-probes-resources-and-hpa/`](../../labs/05-resilience-and-security/14-probes-resources-and-hpa/)

---

## 0. 零基础一页速记（先建立直觉，再动手敲命令）

- **看懂目标（只记 3 句口诀）**：
  1. **Readiness 失败 = 摘流隔离**（不重启）；
  2. **Liveness 失败 = 杀掉重启**（救僵死进程）；
  3. **内存超 `limits` = 内核直接秒杀 `OOMKilled (137)`**，而 `requests` 是调度保底也是 HPA 扩缩容的分母！
- **动手目标**：拉下仓库跑一遍 [`verify.sh`](../../labs/05-resilience-and-security/14-probes-resources-and-hpa/verify.sh)，压测 `pulse-cloud` 的 `/api/burn` 接口，亲眼看着 HPA 自动把副本数从 1 弹到 4。

---

## 1. 为什么 Pod 显示 `Running` 仍会超时报错？三类探针分工

`Running` 仅代表容器进程还活着，不代表应用已经初始化完成、也没死锁。K8s 用三类探针严格区分职责：

| 探针类型 | 失败后果 | 典型检查接口 | 核心用途 |
| :--- | :--- | :--- | :--- |
| **`startupProbe`** | 启动期保护（超时才重启） | `/healthz` | 给 Java / AI 模型加载等慢启动应用颁发「免死金牌」，成功前暂停 Liveness/Readiness |
| **`readinessProbe`** | **从 Service EndpointSlice 摘流（不重启）** | `/readyz` | 决定能否接流量：未就绪、依赖抖动或 `SIGTERM` 优雅停机排空时立刻摘流 |
| **`livenessProbe`** | **kill 容器并按 `restartPolicy` 重启** | `/healthz` | 进程死锁/僵死兜底自愈；**绝不要在里面检查数据库或下游微服务！** |

---

## 2. 资源配额：`requests` vs `limits` 与 `OOMKilled` 根因

生产环境**必须**为每个业务容器声明 `resources`：

- **`requests`（调度保底预算 + HPA 计算分母）**：`kube-scheduler` 只会把 Pod 调度到剩余可用资源 ≥ `requests` 的节点。
- **`limits`（Linux cgroup 硬天花板）**：
  - **CPU（可压缩资源）**：超限时只会被 Linux CFS 限流变慢（CPU Throttling），进程**不会**被杀；
  - **内存（不可压缩资源）**：哪怕超出 1 字节，内核 OOM Killer 立刻强杀容器，状态变为 **`OOMKilled`**（退出码 **`137`**）。

> **生产经验法则**：内存建议严格配好且 `requests == limits`（避免超卖抢占被杀，获得 Guaranteed QoS 最高保护）；CPU 配好准确 `requests`，`limits` 切勿压得过低导致多核应用长尾延迟飙升。

---

## 3. HPA（HorizontalPodAutoscaler）自动弹性扩容原理

HPA 控制循环默认每 15 秒通过 **`metrics-server`** 拉取各 Pod 的实时指标：

```text
期望副本数 = ceil( 当前副本数 × (当前平均 CPU 使用量 / 目标 CPU 阈值) )
```

- **两个必知细节**：
  1. **利用率分母是 `requests.cpu`**（不是 `limits`！）：如果 Deployment 漏写 `resources.requests`，HPA 会一直显示 `<unknown>` 永不触发扩容；
  2. **防抖动冷却窗口（`stabilizationWindowSeconds`）**：默认扩容极快、缩容默认冷却 **300 秒（5 分钟）**，避免流量小幅波动导致副本频繁反复扩缩。

---

## 4. 线上必查的 3 个高可用避坑点

1. **把检查数据库/Redis 连通性写进 `livenessProbe`**
   - 数据库短暂抖动 2 秒 → 全集群所有业务 Pod 存活探针集体失败 → 全部重启重连 → 彻底把数据库打挂引发全站雪崩！依赖检查只放 `readinessProbe`。
2. **CPU `limits` 设得过死，或内存干脆不设 `limits`**
   - CPU 上限过小引发高频 CFS 限流，P99 延迟莫名飙高；内存不设上限一旦内存泄漏会拖垮整台宿主机上的所有邻居业务。
3. **HPA 长期 `<unknown>` 不扩容**
   - 依次排查三项：① 集群是否已安装 `metrics-server`（Kind 本地默认未装）；② Deployment 是否写了 `resources.requests`；③ Pod 是否已就绪且通过 `readinessProbe`。

---

## 5. 动手实验（`pulse-cloud` 探针 + `/api/burn` 实测 HPA 自动弹缩）

```bash
cd lp-k8s
./labs/05-resilience-and-security/14-probes-resources-and-hpa/verify.sh
```

> **Kind 本地集群提示**：Kind 默认不带 `metrics-server`，若 `kubectl top pods` 提示不可用，`verify.sh` 会自动打印一键安装官方 `metrics-server`（附 `--kubelet-insecure-tls`）的命令，30 秒即可开启实时 CPU 指标观测！
