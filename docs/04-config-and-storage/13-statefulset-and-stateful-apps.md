# EP 13 · StatefulSet 与有状态服务实战（数据库上云）

> 配套视频：《云原生漫游指南 · K8s》第 13 集（第四章收官 · 全免费开源）  
> 配套真项目：[`pulse-cloud/api/server.js`](../../pulse-cloud/api/server.js)（复用 EP 12 `/api/notes` 落盘接口，观察多副本独享卷隔离）  
> 配套靶场：[`labs/04-config-and-storage/13-statefulset-and-stateful-apps/`](../../labs/04-config-and-storage/13-statefulset-and-stateful-apps/)

---

## 0. 零基础一页速记（先建立直觉，再动手敲命令）

- **看懂目标（只记 1 句话）**：**Deployment 是共享工位的临时工（名字随机、盘共用）；StatefulSet 是实名制独立工位配独立保险柜（固定 `0/1/2` 编号 + 专属域名 + 各自独立 PVC 云盘）。**
- **动手目标**：拉下仓库跑一遍 [`verify.sh`](../../labs/04-config-and-storage/13-statefulset-and-stateful-apps/verify.sh)，亲手验证 `pulse-sts-0`、`pulse-sts-1`、`pulse-sts-2` 各自独立域名解析与独立磁盘读写，删掉 `pulse-sts-0` 后确认它名字不变且只读回自己的 0 号盘记录。

---

## 1. 为什么数据库不能直接用 Deployment？

把上一集（EP 12）的 `RWO`（`ReadWriteOnce`）云盘挂进多副本 Deployment 会瞬间踩出两个硬伤：
1. **身份不固定**：Deployment 重建 Pod 会生成全新随机后缀（如 `mysql-7c8d9-x9k2m`），主从复制、集群选主与哨兵无法稳定识别谁是主节点；
2. **存储抢盘冲突**：Deployment 所有副本共享同一份 `volumes` 配置，多个 Pod 跨节点争抢同一张 `RWO` 块存储会直接触发 `Multi-Attach error` 卡死。

### Deployment vs StatefulSet 一眼对比

| 维度 | Deployment（无状态） | StatefulSet（有状态） |
| :--- | :--- | :--- |
| **Pod 命名** | 随机哈希后缀，销毁即换新名 | 严格有序实名制：`name-0`、`name-1`、`name-2` |
| **网络访问** | ClusterIP 统一虚拟 IP 随机转发 | 配合 **Headless Service**（`clusterIP: None`），每副本拥有稳定专属 DNS |
| **持久化卷** | 所有副本共用同一套 PVC 声明 | 通过 **`volumeClaimTemplates`** 自动为每个副本派生独立 PVC 与云盘 |
| **扩缩容与更新** | 并行快速拉起/替换 | 默认严格有序（创建 `0→1→2`，缩容/滚动更新 `2→1→0`） |
| **典型场景** | Web、API 网关、无状态微服务 | MySQL/PostgreSQL 主从、Redis 集群、Kafka、ZooKeeper、etcd |

---

## 2. StatefulSet 两大核心搭档

### ① Headless Service（无头服务，`clusterIP: None`）
普通 Service 分配一个虚拟 IP 做负载均衡；而设置 `clusterIP: None` 后，kube-proxy 不分配 VIP，**CoreDNS 直接为每个 Pod 注册固定 A 记录**：

```text
<pod-name>.<headless-svc-name>.<namespace>.svc.cluster.local
例如：pulse-sts-0.pulse-sts-headless.ep13-stateful-lab.svc.cluster.local
```

即使 `pulse-sts-0` 被删掉并在另一台 Node 重建（Pod IP 变了），这个域名永远自动指向新的 `pulse-sts-0`，保证数据库从库永远能准确同步主库！

### ② `volumeClaimTemplates`（独立持久化存储模板）
无需人工创建 3 张 PVC，StatefulSet 控制器会自动为每个序号副本按模板生成独立 PVC：
- `pulse-sts-0` 独占 `data-pulse-sts-0`
- `pulse-sts-1` 独占 `data-pulse-sts-1`
- `pulse-sts-2` 独占 `data-pulse-sts-2`

节点故障迁移后，新拉起的 `pulse-sts-1` 依然按名称精准挂回 `data-pulse-sts-1`，彻底杜绝 `Multi-Attach` 跨节点抢盘冲突。

---

## 3. 严格有序生命周期与 PVC 默认保留机制

1. **创建 / 扩容（`0 → 1 → 2`）**：前一个 Pod 必须进入 `Running` 且 `Ready` 状态，才会创建下一个序号的 Pod；
2. **缩容 / 滚动更新（`2 → 1 → 0`）**：严格从最大序号逆序操作，确保 0 号主节点最后变更；
3. **默认不删 PVC（安全气囊）**：执行 `kubectl scale statefulset --replicas=2` 甚至 `kubectl delete statefulset` 时，**K8s 默认保留对应 PVC 与底层数据盘**，防止手抖删库。K8s 1.27+ 可通过 `spec.persistentVolumeClaimRetentionPolicy` 精细控制缩容/删除时 `Retain` 还是 `Delete`。

---

## 4. 生产数据库上云必查的 3 个坑

1. **误以为原生 StatefulSet 自带数据库高可用（主从切换 / Failover）**
   - StatefulSet 只负责按编号管理 Pod 和云盘，完全不懂数据库主从复制协议与选主逻辑！生产跑 MySQL/Postgres/Redis 高可用请使用成熟 **Operator**（如 CloudNativePG、MySQL Operator、Redis Operator），或直接使用云厂商托管 **RDS**。
2. **缩容/删表后遗留孤儿 PVC 持续计费或污染下次重建**
   - 测试或下线业务删掉 StatefulSet 后，记得显式检查并清理不再需要的 PVC，避免云盘持续扣费或新部署撞上旧脏数据。
3. **Node 彻底失联导致 Pod 卡在 `Unknown` 永不自动迁移**
   - 为防止网络分区引发双主**脑裂（Split-Brain）**，StatefulSet 绝不会在无法确认原 Pod 已彻底停止时在其他节点拉起同名副本。必须由运维确认原节点已关机或断网隔离后，再人工 `kubectl delete pod <name> --force --grace-period=0` 放行重建。

---

## 5. 动手实验（`pulse-cloud` 3 副本实测 Headless DNS + 独享盘）

```bash
cd lp-k8s
./labs/04-config-and-storage/13-statefulset-and-stateful-apps/verify.sh
```

脚本会自动验证：
1. 依次有序创建 `pulse-sts-0`、`pulse-sts-1`、`pulse-sts-2` 及 3 张独立 PVC（`data-pulse-sts-0/1/2`）；
2. 在集群内通过 Headless Service 专属域名直接解析并访问 `pulse-sts-0` 与 `pulse-sts-1`；
3. 向 `pulse-sts-0` 与 `pulse-sts-1` 分别写入不同笔记，验证数据彻底隔离；
4. 强制删除 `pulse-sts-0`，待其同名重建后再次查询，确认 `pulse-sts-0` 名字未变且 100% 挂回自己原来的 0 号盘记录！
