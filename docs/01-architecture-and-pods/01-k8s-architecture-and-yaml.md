# 01-01 云原生全景与 Kubernetes 架构初体验

> **所属章节**：第 1 章 · K8s 全景架构、Node 与 Pod 排障（EP 01 免费试看）  
> **配套靶场**：[labs/01-architecture-and-pods/01-k8s-architecture-and-yaml](../../labs/01-architecture-and-pods/01-k8s-architecture-and-yaml)  
> **贯通主线**：[pulse-cloud/README.md](../../pulse-cloud/README.md)  
> **一键验证**：`sh labs/01-architecture-and-pods/01-k8s-architecture-and-yaml/verify.sh`

---

## 1. 本节解决什么工程问题

单台服务器上用 Docker 跑一两个容器很轻松，但业务一上生产规模，你会立刻撞上三座大山：
1. **半夜容器崩了**：没人 24 小时守着重启，线上直接 502；
2. **大促流量暴涨 10 倍**：手动 SSH 登录十几台机器起容器根本来不及；
3. **发新版本心惊胆战**：停旧容器再起新容器，用户请求直接断流报错。

Kubernetes（简称 **K8s**，源自希腊语“舵手”）就是专门用来统一编排、自愈、扩缩容大规模容器集群的操作系统级大脑。

---

## 2. 部署演进三代心智对照

| 维度 | 传统物理机 | 虚拟机 VM | 容器 Container |
| :--- | :--- | :--- | :--- |
| **隔离粒度** | 无隔离，共享同一 OS | 硬件级强隔离（Hypervisor） | 进程级隔离（Namespace / Cgroups） |
| **资源开销** | 低，但彼此争抢 | **极高**（每台带完整 Guest OS） | **极轻**（共享宿主机内核，几十 MB） |
| **启动速度** | 人工部署慢 | 分钟级 | **毫秒～秒级** |
| **核心痛点** | 依赖版本冲突 | 内存浪费、密度低 | 大规模多机编排需要 **Kubernetes** |

---

## 3. 核心架构与组件分工

```mermaid
flowchart LR
    User["kubectl / YAML"] --> API["kube-apiserver (唯一统一入口)"]
    subgraph CP["Control Plane · 控制平面"]
        ETCD["etcd (集群唯一状态数据库)"] <--> API
        SCHED["kube-scheduler (挑选最空闲 Node)"] <--> API
        CM["kube-controller-manager (巡检期望 vs 实际)"] <--> API
    end
    subgraph N1["Worker Node 1..N"]
        KL["kubelet (节点大管家)"] --- POD["Pod (独立 IP + 业务容器)"]
        KP["kube-proxy (网络转发规则)"] --- POD
        CR["container-runtime (containerd)"] --- POD
    end
    API <--> KL
```

> [!WARNING]
> **小白最高频 3 大误区（避坑警报）**
> 1. **误以为 K8s 直接调度容器**：错！K8s 的最小调度与网络单元是 **Pod**（一个 Pod 可包 1 个主容器 + 辅助 Sidecar，共享同一集群 IP）。
> 2. **误以为各组件之间直接互相调用**：错！只有 `kube-apiserver` 能直接读写 `etcd`，其他组件（`scheduler`、`controller-manager`、`kubelet`）全部只与 `apiserver` 通信。
> 3. **线上习惯手敲 `kubectl create/run`**：错！生产必须使用 **声明式 YAML + `kubectl apply -f`**，把期望状态纳入 Git 版本管理。

---

## 4. 本节实操：用声明式 YAML 驱动 3 副本

见配套实验 [deployment.yaml](../../labs/01-architecture-and-pods/01-k8s-architecture-and-yaml/deployment.yaml)：

```bash
# 1. 查看集群节点就绪状态
kubectl get nodes

# 2. 用声明式 YAML 声明“始终保持 3 个健康 nginx 副本”
kubectl apply -f labs/01-architecture-and-pods/01-k8s-architecture-and-yaml/deployment.yaml

# 3. 观察 3 个 Pod 被自动调度到不同节点并分配独立 IP
kubectl get pods -l app=nginx-web -o wide

# 4. 亲手验证自动自愈：故意删掉其中一个 Pod，观察 2 秒内自动拉起新副本！
kubectl delete pod <任意一个Pod名>
kubectl get pods -l app=nginx-web -w
```

---

## 5. 面试高频连环追问（Interview Drill）

- **Q1：敲下 `kubectl apply -f deployment.yaml` 后，集群内部按什么顺序创建一个 Pod？**
  - **高分答法**：`kubectl` 校验并发送 REST 请求给 `kube-apiserver` → 鉴权准入后持久化写入 `etcd` → `Deployment / ReplicaSet Controller` 监听到期望副本差值，创建未绑定节点的 Pod 对象写回 `etcd` → `kube-scheduler` 监听到 `nodeName` 为空的 Pod，经预选/优选算法选出最空闲 Node 并更新绑定 → 目标节点上的 `kubelet` 监听到属于本机的 Pod，调用 CRI（`containerd`）拉镜起容器并上报 `Running` 状态。
- **Q2：如果把 `kube-scheduler` 停掉，集群里已经在跑的 Pod 会挂吗？**
  - **高分答法**：**不会**。已运行的 Pod 由节点上的 `kubelet` 和 `containerd` 维持；只是**新创建的 Pod** 会一直卡在 `Pending` 状态，直到调度器恢复。

---

[返回总目录](../../README.md) | 下一篇：EP 02 Docker 实战速通 →
