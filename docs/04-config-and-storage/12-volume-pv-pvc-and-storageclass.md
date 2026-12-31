# EP 12 · 持久化存储：Volume、PV/PVC 与 StorageClass

> 配套视频：《云原生漫游指南 · K8s》第 12 集（全免费开源）  
> 配套真项目：[`pulse-cloud/api/server.js`](../../pulse-cloud/api/server.js)（新增 `/api/notes` PVC 持久化落盘接口）  
> 配套靶场：[`labs/04-config-and-storage/12-volume-pv-pvc-and-storageclass/`](../../labs/04-config-and-storage/12-volume-pv-pvc-and-storageclass/)

---

## 0. 零基础一页速记（先建立直觉，再动手敲命令）

- **看懂目标（只记 1 句话）**：**容器可写层会随 Pod 销毁而清零，PVC 挂载的持久卷独立于 Pod 生命周期永远活着。**
- **动手目标**：拉下仓库跑一遍 [`verify.sh`](../../labs/04-config-and-storage/12-volume-pv-pvc-and-storageclass/verify.sh)，先向旧 Pod 写入数据，再执行 `kubectl delete pod` 强制重建，亲眼验证新 Pod 里旧记录依然完好无损。

---

## 1. 为什么容器默认留不住数据？

容器镜像由只读层叠加而成，运行时在顶部挂载一层临时可写层（Writable Layer）：
1. 容器崩溃重建或发版替换，可写层立即丢弃；
2. 同 Pod 内多个容器无法直接共享各自的可写层文件。

### Volume 常见类型速览

| Volume 类型 | 数据生命周期 | 典型用途 | 生产注意 |
| :--- | :--- | :--- | :--- |
| **`emptyDir`** | **跟随 Pod**（容器重启还在，Pod 删除即清空） | 同一 Pod 内 Sidecar 与主容器共享临时缓存 / 日志中转 | 不可存核心业务数据，建议设置 `sizeLimit` 防止打满节点磁盘 |
| **`hostPath`** | 跟随宿主机本地目录 | 节点级 Agent（如 EP 07 的 DaemonSet 采 `/var/log`） | 强绑定单台宿主机，Pod 漂移到其他节点后数据丢失，且存在越权风险 |
| **`PVC / PV`** | **独立于 Pod**（删 Pod 重建后数据依然完好） | 数据库、文件上传、消息队列、持久化服务状态 | 生产环境标准方案，配合 StorageClass 动态供给 |

---

## 2. PV 与 PVC 职责解耦架构

K8s 刻意将「底层存储供给」与「业务空间申请」拆成两个对象：

- **PV（PersistentVolume，集群级资源）**：代表一块真实可用的底层存储（云盘 EBS/云硬盘、NFS、Ceph、本地 SSD）。
- **PVC（PersistentVolumeClaim，Namespace 级资源）**：业务开发提交的「空间申请单」，只声明**需要多大空间**（如 `1Gi`）、**什么访问模式**（`RWO`/`RWX`）以及**哪个存储类**（`storageClassName`），无需关心底层存储厂商细节。

两者一一匹配后状态进入 **`Bound`**，Pod 只需在 `volumes[].persistentVolumeClaim.claimName` 中引用 PVC 名称即可挂载。

---

## 3. StorageClass 动态供给与两大关键配置

在数百个微服务的生产集群中，人工提前创建 PV 根本无法运维，生产标配是 **StorageClass + CSI 插件** 自动建盘：

### ① 回收策略 `reclaimPolicy`（防误删生命线）
- **`Delete`**（多数云厂商默认）：删除 PVC 时，**同步销毁底层 PV 与真实云盘数据**！适合无状态临时计算或测试环境。
- **`Retain`**（核心业务必配）：删除 PVC 后，PV 状态变为 `Released`，**底层云盘和里面的数据完好保留**，需管理员人工核对备份后再回收。

### ② 绑定时机 `volumeBindingMode`（防跨可用区挂不上）
- **`Immediate`**：创建 PVC 瞬间立即创建云盘，若 Pod 最终被调度到另一个可用区（AZ），会因为云盘不能跨区挂载导致 Pod 卡死。
- **`WaitForFirstConsumer`（生产强烈推荐）**：延迟到第一个挂载该 PVC 的 Pod 被调度器确定目标节点后，再在同可用区/同节点创建磁盘并绑定。

---

## 4. 三大访问模式（AccessModes）选型

| 模式 | 简称 | 含义 | 常见底层存储 | 典型场景 |
| :--- | :--- | :--- | :--- | :--- |
| **`ReadWriteOnce`** | **RWO** | 同时只能被**单个节点**以读写方式挂载 | 云块存储（EBS/云盘）、`local-path` | MySQL、PostgreSQL、单副本服务、StatefulSet 独享盘 |
| **`ReadWriteMany`** | **RWX** | 可同时被**多个节点**以读写方式挂载 | NFS、云文件存储（NAS/EFS）、CephFS | 多副本 Web 共享上传目录、共享素材库 |
| **`ReadOnlyMany`** | **ROX** | 可被多个节点以**只读**方式挂载 | 只读 NFS / 预置数据卷 | 静态模型权重、只读词典库 |

---

## 5. 线上必查的 3 个高频持久化存储坑

1. **沿用默认 `reclaimPolicy: Delete` 误删生产数据**
   - 清理旧 Namespace 或手抖删 PVC 时连带清空云盘；核心库 StorageClass 务必设为 `Retain` 并配定期自动快照。
2. **把 `RWO` 块存储挂给多副本 Deployment 触发 `Multi-Attach error`**
   - 扩成 2 副本后，新 Pod 调度到另一台 Node 无法挂载已被占用的块盘；多副本共享读写请改用 `RWX` 文件存储，或用 **EP 13 的 StatefulSet** 为每个副本自动分配独立 PVC。
3. **删除 PVC 长期卡在 `Terminating` 状态**
   - K8s 内置 `kubernetes.io/pvc-protection` Finalizer 保护机制：只要仍有活跃 Pod 引用该 PVC，就禁止删除。先删掉/缩容占用它的 Pod 或 Deployment，PVC 即刻正常释放。

---

## 6. 动手实验（`pulse-cloud` 真项目实测删 Pod 不丢数据）

```bash
# 1. 确保本地 Kind 集群运行（复用 EP 03 集群 lp-k8s）
cd lp-k8s
./labs/04-config-and-storage/12-volume-pv-pvc-and-storageclass/verify.sh
```

脚本会自动完成：
1. 构建并加载含 `/api/notes` 持久化接口的 `pulse-api:v1` 镜像；
2. 申请 `pulse-data-pvc`（`ReadWriteOnce`, `1Gi`），观察 Kind 内置 `standard`（`local-path`）StorageClass 自动动态创建并 `Bound` 一张 PV；
3. 向旧 Pod 写入一条携带旧 Pod 主机名的笔记；
4. **强制 `kubectl delete pod` 销毁旧 Pod** 并等待新 Pod 启动；
5. 请求新 Pod 的 `GET /api/notes`，亲眼确认旧 Pod 写入的记录 100% 保留！
