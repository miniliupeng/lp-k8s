# 《云原生漫游指南 · K8s》开源课程仓库（`lp-k8s`）

> **主讲 / 出品**：迷你二鹏  
> **课程定位**：面向零运维基础的开发者与工程师，采用 **护眼动态图解动画 + 真实终端手把手排障 + 单一贯通真实项目**，从 Docker 容器地基一路带你系统掌握 Kubernetes 核心原理与生产落地。

---

## 为什么做这套云原生公开课？

1. **护眼动态图解**：告别枯燥念文档与生硬静态框图，每一集都用清晰克制的动态信息图，把部署演进、调度器决策、故障自愈循环与跨节点网络流转直观演给你看。
2. **原理 → 终端 → 架构闭环**：每节核心实操都做到 **「动画看懂机制 → 终端敲命令看输出 → 回到架构图透视集群状态变化」**。
3. **单一贯通真实项目（`pulse-cloud/`）**：拒绝整套课只拿 `nginx` 玩具举例——全程把真实 AI 知识库后端（联动姊妹仓库 `lp-node` 的 **`Pulse` 服务**）从多阶段 `Dockerfile` 一路推进到 K8s 集群部署、Ingress HTTPS、HPA 弹性扩容与可观测性监控。
4. **高频线上排障 + 开源实验靶场**：内置 **5 大经典线上故障复现靶场**（`ImagePullBackOff`、`CrashLoopBackOff`、`Pending`、`OOMKilled`、`Service 不通`），每篇配套可一键执行的 `labs/` 实验脚本与收藏级知识速查卡。

---

## 仓库目录结构

```text
lp-k8s/
├── README.md                              # 课程总路线图与目录索引
├── docs/                                  # 【图文讲义区】按章节整理的语义化 Markdown 讲义
│   ├── 00-containers-and-docker/          # 第 0 章：容器地基与本地多节点集群
│   ├── 01-architecture-and-pods/          # 第 1 章：K8s 全景架构、Node 与 Pod 排障
│   ├── 02-workloads-and-rollout/          # 第 2 章：Deployment、滚动更新与定时任务
│   ├── 03-networking-and-ingress/         # 第 3 章：Service、CoreDNS、Ingress 与网络底层
│   ├── 04-config-and-storage/             # 第 4 章：ConfigMap/Secret、PV/PVC 与 StatefulSet
│   ├── 05-resilience-and-security/        # 第 5 章：健康探针、资源限额/HPA、调度与 RBAC
│   ├── 06-ecosystem-and-gitops/           # 第 6 章：Helm、Prometheus/Grafana 可观测性与 CI/CD
│   └── 07-troubleshooting-and-cka/        # 第 7 章：5 大故障靶场排障、全栈上线与面试图谱
├── labs/                                  # 【靶场实验区】一键 kubectl apply 复现原理与故障
└── pulse-cloud/                           # 【贯通实战项目】Pulse AI 知识库全栈容器化与 K8s 编排
```

---

## 完整系列路线图（8 章 · 20 集 · 持续更新）

### 第 0 章 · `00-containers-and-docker`（容器地基）
| 集数 | 标题 | 核心实战与避坑重点 | 视频与状态 |
| :--- | :--- | :--- | :--- |
| **EP 00** | `课程先导片：护眼动态图解带你从零精通云原生与 K8s` | 66 秒看懂整套系列路线、动态可视化风格与开源配套实验 | [▶ B 站观看](https://www.bilibili.com/video/BV1Xp2VzoEDo/) |
| **EP 01** | [云原生全景与 K8s 架构初体验](./docs/01-architecture-and-pods/01-k8s-architecture-and-yaml.md) | 物理机→VM→容器→K8s、Node、Control Plane、`kubectl` & 声明式 YAML（[配套实验](./labs/01-architecture-and-pods/01-k8s-architecture-and-yaml/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1Xp2VzoEah/) |
| **EP 02** | [Docker 实战速通：镜像分层与多阶段构建](./docs/00-containers-and-docker/02-docker-layers-and-multistage.md) | UnionFS 只读分层、构建缓存加速（4 分钟→2 秒）、多阶段构建（1.18 GB→82 MB 瘦身 93%）、端口/卷/网络与生产 4 道护城河（[配套实验](./labs/00-containers-and-docker/02-docker-layers-and-multistage/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1V225zcEA8/) |

### 第 1 章 · `01-architecture-and-pods`（搭集群 & 吃透 Pod）
| 集数 | 标题 | 核心实战与避坑重点 | 视频与状态 |
| :--- | :--- | :--- | :--- |
| **EP 03** | [本地多节点集群实战与 Pod 生命周期](./docs/01-architecture-and-pods/03-kind-cluster-and-pod-lifecycle.md) | Kind 3 分钟拉起 1 Master + 2 Worker 多节点集群；Pod 豌豆荚结构、InitContainer/Sidecar、状态机与排障三板斧（[配套靶场实验](./labs/01-architecture-and-pods/03-kind-cluster-and-pod-lifecycle/)） | [▶ B 站观看](https://www.bilibili.com/video/BV15Q2EzVEHN/) |
| **EP 04** | [Pod 深度内核：Pause 根容器、优雅停机与终止链路](./docs/01-architecture-and-pods/04-pod-internals-pause-and-graceful-shutdown.md) | 同一 Pod 共享网络/存储的 Pause 根容器底层原理；`preStop` → `SIGTERM` → 摘流零丢包完整时序与 PID 1 信号陷阱（[配套靶场实验](./labs/01-architecture-and-pods/04-pod-internals-pause-and-graceful-shutdown/)） | [▶ B 站观看](https://www.bilibili.com/video/BV11Z2WzCEAX/) |

### 第 2 章 · `02-workloads-and-rollout`（无状态工作负载）
| 集数 | 标题 | 核心实战与避坑重点 | 视频与状态 |
| :--- | :--- | :--- | :--- |
| **EP 05** | [Deployment 与 ReplicaSet：自愈与弹性扩缩](./docs/02-workloads-and-rollout/05-deployment-and-replicaset.md) | Label Selector 弱耦合机制、副本数控制循环、`scale` 扩缩容与 `Pulse` 后端首次多副本部署（[配套靶场实验](./labs/02-workloads-and-rollout/05-deployment-and-replicaset/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1gt2wzREGJ/) |
| **EP 06** | [零停机滚动更新、蓝绿/金丝雀与一键回滚](./docs/02-workloads-and-rollout/06-rolling-update-and-rollback.md) | `maxSurge` / `maxUnavailable` 精确控制、蓝绿与金丝雀策略对比、版本发错秒级 `rollout undo`（[配套靶场实验](./labs/02-workloads-and-rollout/06-rolling-update-and-rollback/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1S32AzsE4o/) |
| **EP 07** | [守护进程与离线任务：DaemonSet、Job 与 CronJob](./docs/02-workloads-and-rollout/07-daemonset-job-and-cronjob.md) | 日志采集 Agent 为什么用 DaemonSet？一次性 Job 与定时备份并发策略 `concurrencyPolicy`、时区避坑（[配套靶场实验](./labs/02-workloads-and-rollout/07-daemonset-job-and-cronjob/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1Wj2gzNE3s/) |

### 第 3 章 · `03-networking-and-ingress`（集群网络与流量网关）
| 集数 | 标题 | 核心实战与避坑重点 | 状态 |
| :--- | :--- | :--- | :--- |
| **EP 08** | [Service 与 CoreDNS：彻底解决 Pod IP 漂移](./docs/03-networking-and-ingress/08-service-and-coredns.md) | ClusterIP / NodePort / LoadBalancer 选型、`EndpointSlice` 与服务发现域名解析（[配套靶场实验](./labs/03-networking-and-ingress/08-service-and-coredns/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1DE2rzPEPK/) |
| **EP 09** | [Ingress 与现代流量网关（Gateway API）](./docs/03-networking-and-ingress/09-ingress-and-gateway-api.md) | Nginx Ingress 七层域名/路径路由、cert-manager 自动 HTTPS、Gateway API 演进（[配套靶场实验](./labs/03-networking-and-ingress/09-ingress-and-gateway-api/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1Yv2kzGEdS/) |
| **EP 10** | [K8s 网络底层深潜：CNI、iptables/IPVS 与跨节点发包](./docs/03-networking-and-ingress/10-cni-iptables-ipvs-and-packet-flow.md) | 一张动态图追踪跨 Node 数据包完整路径（veth pair → CNI 隧道 → kube-proxy）（[配套靶场实验](./labs/03-networking-and-ingress/10-cni-iptables-ipvs-and-packet-flow/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1ed2Cz2EFo/) |

### 第 4 章 · `04-config-and-storage`（配置解耦与持久化存储）
| 集数 | 标题 | 核心实战与避坑重点 | 状态 |
| :--- | :--- | :--- | :--- |
| **EP 11** | [ConfigMap 与 Secret：生产级配置解耦与热更新](./docs/04-config-and-storage/11-configmap-and-secret.md) | 环境变量 vs Volume 挂载热更新差异、`subPath` 坑与 Secret 安全基线；[`pulse-cloud`](./pulse-cloud/) 实战后端正式启程（[配套靶场实验](./labs/04-config-and-storage/11-configmap-and-secret/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1SG2UzHEd1/) |
| **EP 12** | [持久化存储：Volume、PV/PVC 与 StorageClass](./docs/04-config-and-storage/12-volume-pv-pvc-and-storageclass.md) | 存储解耦哲学、`ReadWriteOnce/Many` 选型、动态供给云盘与回收策略 `Retain/Delete`；`pulse-cloud` 接入 PVC 实测删 Pod 数据不丢（[配套靶场实验](./labs/04-config-and-storage/12-volume-pv-pvc-and-storageclass/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1EZ24z3Eec/) |
| **EP 13** | [StatefulSet 与有状态服务实战（数据库上云）](./docs/04-config-and-storage/13-statefulset-and-stateful-apps.md) | Headless Service 稳定网络标识、有序启停与 `volumeClaimTemplates`；`pulse-cloud` 3 副本实测独享盘与删 0 号 Pod 重建（[配套靶场实验](./labs/04-config-and-storage/13-statefulset-and-stateful-apps/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1Pe2azAE9p/) |

### 第 5 章 · `05-resilience-and-security`（高可用、调度与安全）
| 集数 | 标题 | 核心实战与避坑重点 | 状态 |
| :--- | :--- | :--- | :--- |
| **EP 14** | [高可用三件套：健康探针、资源配额与 HPA 自动扩容](./docs/05-resilience-and-security/14-probes-resources-and-hpa.md) | Liveness/Readiness/Startup 避坑、`OOMKilled` 根因、`requests/limits` 与压测 `pulse-cloud` 触发 HPA（[配套靶场实验](./labs/05-resilience-and-security/14-probes-resources-and-hpa/)） | [▶ B 站观看](https://www.bilibili.com/video/BV1aAmTz3E7E/) |
| **EP 15** | `进阶调度与 RBAC 安全防线` | Namespace 多环境隔离、节点亲和性/污点容忍（Taint/Toleration）、RBAC 最小权限与 NetworkPolicy | ⏳ 待更新 |

### 第 6 章 · `06-ecosystem-and-gitops`（云原生生态与可观测）
| 集数 | 标题 | 核心实战与避坑重点 | 状态 |
| :--- | :--- | :--- | :--- |
| **EP 16** | `Helm 包管理实战：把复杂 YAML 封装成一键 Chart` | Chart 目录结构、多环境 `values-dev/prod.yaml` 覆盖、版本升级与回滚 | ⏳ 待更新 |
| **EP 17** | `云原生可观测性：Prometheus、Grafana 与集中日志` | 指标/日志/链路三大支柱、搭建集群监控大盘与告警规则 | ⏳ 待更新 |

### 第 7 章 · `07-troubleshooting-and-cka`（生产排障、项目上线与面试）
| 集数 | 标题 | 核心实战与避坑重点 | 状态 |
| :--- | :--- | :--- | :--- |
| **EP 18** | `线上 5 大经典故障靶场排障实战` | 手把手定位修复 `ImagePullBackOff`、`CrashLoopBackOff`、`Pending`、`OOMKilled`、`Service 502` | ⏳ 待更新 |
| **EP 19** | `全栈项目上线：Pulse AI 服务生产部署与 GitOps` | 把 `pulse-cloud` 前端 + Node AI 后端 + 数据库全链路部署上集群 + GitHub Actions / ArgoCD 自动发布 | ⏳ 待更新 |
| **EP 20** | `K8s 面试高频连环追问 & CKA 考前速查图谱` | Etcd 脑裂与备份恢复、Pod 创建全链路 10 步梳理、简历 STAR 排障模板 | ⏳ 待更新 |
