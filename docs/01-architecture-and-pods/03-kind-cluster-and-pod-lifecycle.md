# EP 03 · 本地多节点集群实战与 Pod 生命周期

> **系列课程**：《云原生漫游指南 · K8s》（全 20 集完全免费开源系统课 · 主讲：迷你二鹏）  
> **配套实验目录**：[`labs/01-architecture-and-pods/03-kind-cluster-and-pod-lifecycle/`](../../labs/01-architecture-and-pods/03-kind-cluster-and-pod-lifecycle/)

---

## 本集核心学习目标

1. **零成本搭真集群**：用 **Kind (`Kubernetes in Docker`)** 3 分钟在笔记本拉起 **1 Master + 2 Worker** 多节点真实 K8s 集群（彻底告别单机模拟器的调度盲区）。
2. **吃透 Pod 设计本质**：理解为什么 K8s 的最小调度单元是 Pod 而不是单个容器，掌握同一 Pod 内 **共享网络 (`localhost`) + 共享存储 (`Volume`)**，以及 **InitContainer** 和 **Sidecar** 两大经典生产多容器模式。
3. **打通 Pod 生命周期与排障三板斧**：看懂 `Pending` → `ContainerCreating` → `Running` → `Succeeded / Failed` 全状态流转，并用 `kubectl describe`、`kubectl logs --previous`、`kubectl exec` 3 秒定位 `ImagePullBackOff` 与 `CrashLoopBackOff`。

---

## 一、3 分钟拉起 1 Master + 2 Worker 多节点集群（Kind）

> **Kind 原理**：无缝衔接上一集学的 Docker——Kind 直接把每一个 K8s 节点（Control Plane 和 Worker）跑成一个轻量 Docker 容器，既不需要买 3 台云服务器，又能真实体验跨节点调度、节点故障和网络流转。

### 1.1 多节点集群声明文件（`kind-cluster.yaml`）

```yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
  - role: worker
  - role: worker
```

### 1.2 一键创建与验证

```bash
# 1. 创建 1 Master + 2 Worker 多节点集群
kind create cluster --name lp-k8s --config kind-cluster.yaml

# 2. 验证 3 个节点全部进入 Ready 状态
kubectl get nodes -o wide
```

---

## 二、深度解剖 Pod：K8s 的最小「豌豆荚」

在 Kubernetes 里，你永远不会直接裸跑单个容器，而是把紧密协作的容器装进同一个 **Pod（豌豆荚）**：

| 核心特性 | 原理说明 | 工程价值 |
| :--- | :--- | :--- |
| **共享网络命名空间** | 同一个 Pod 里的所有容器共用 **同一个 Pod IP** 和端口空间 | 容器之间直接访问 `127.0.0.1:<port>` 通信，零跨机延迟 |
| **共享存储卷 (`Volume`)** | 在 Pod 级别声明 `emptyDir` / `PVC`，挂载给内部多个容器 | 主容器写日志，旁边容器实时读取上报，无需额外传输 |
| **同生共死** | 整个 Pod 作为原子单元被调度到**同一台 Worker Node** 上 | 保证紧密耦合的辅佐进程永远跟业务主进程在一起 |

### 生产高频两大合住模式

1. **InitContainer（初始化容器）**：
   - 严格按顺序在主业务容器启动**之前**运行并退出；
   - 典型场景：等待数据库端口就绪、拉取初始化配置、执行建表迁移；只要 InitContainer 失败，主容器就不会启动。
2. **Sidecar（边车容器）**：
   - 与主业务容器**并行常驻**在同一个 Pod 中；
   - 典型场景：日志收集 Agent（读取共享卷里的业务日志）、Service Mesh 流量代理（如 Envoy）。

---

## 三、Pod 生命周期状态机与常见卡点

```text
Pending  ──▶  ContainerCreating  ──▶  Running  ──▶  Succeeded / Failed
  │                   │                  │
  ├─ 资源不足/无节点   ├─ 镜像名错/鉴权失败  ├─ 主进程启动即崩溃
  └─ 节点污点不匹配     └─ ImagePullBackOff └─ CrashLoopBackOff
```

- **`Pending`**：API Server 已落库 `etcd`，但调度器还没找到合适的 Node（常因 CPU/内存 `requests` 超过单机剩余量或污点未容忍）。
- **`ContainerCreating`**：已分配到某台 Node，`kubelet` 正在拉镜像、挂 Volume、跑 `InitContainer`。如果镜像名拼错、网络不通或缺少私有仓库密钥，就会反复退避进入 **`ImagePullBackOff`**。
- **`Running`**：至少一个业务容器在运行中；但如果主进程启动报错秒退，`kubelet` 会不断指数退避重启，触发线上最高频告警 **`CrashLoopBackOff`**。
- **`Succeeded / Failed`**：常见于一次性 `Job` 任务完成退出或报错终止。

---

## 四、线上排障三板斧（黄金顺序）

遇到 Pod 异常，**千万不要一上来就 `kubectl delete pod` 销毁现场**，严格按以下三步 30 秒锁根因：

```bash
# 第 1 斧：看最底部的 Events 事件（90% 的 Pending / ImagePullBackOff 直接破案）
kubectl describe pod <pod-name>

# 第 2 斧：看业务进程标准输出；遇到 CrashLoopBackOff 务必加 --previous 看崩溃前最后遗言！
kubectl logs <pod-name> --previous

# 第 3 斧：进入正在运行的容器内部，现场排查环境变量、配置文件与网络连通性
kubectl exec -it <pod-name> -- sh
```

---

## 五、生产操作 Pod 必绕开的 4 个深坑

1. **严禁生产裸建单 Pod**：裸 Pod 被删或所在节点宕机后**不会自动重建**；生产一律交给 `Deployment`、`StatefulSet` 等控制器托管。
2. **查 `CrashLoopBackOff` 必加 `--previous`**：不加参数经常只看到刚重启的空白日志，加 `--previous` 才能精准抓到上一次崩溃退出的堆栈。
3. **永远不要把 Pod IP 写死在配置里**：Pod 是短命的，每次重建都会分配新 IP，跨服务访问必须走 `Service` 域名（第 08 集精讲）。
4. **必须声明 `resources.requests / limits`**：不设内存上限的容器发生内存泄漏会触发 **`OOMKilled`**，甚至拖垮整台 Worker Node 上的邻居服务。

---

## 六、一键动手实操

```bash
cd labs/01-architecture-and-pods/03-kind-cluster-and-pod-lifecycle
chmod +x verify.sh
./verify.sh
```

> **下集预告（EP 04）**：《Pod 深度内核：Pause 根容器、优雅停机与终止链路》——拆穿同 Pod 共享网络的底层 `Pause` 秘密，手把手打通 `SIGTERM` → `preStop` → 摘流零丢包完整时序！
