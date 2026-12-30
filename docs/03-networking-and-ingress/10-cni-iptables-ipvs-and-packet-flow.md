# EP 10 · K8s 网络底层深潜：CNI、iptables / IPVS 与跨节点发包

> **所属章节**：第 3 章 · 集群网络与流量网关收官（`03-networking-and-ingress`）  
> **配套实验目录**：[`labs/03-networking-and-ingress/10-cni-iptables-ipvs-and-packet-flow/`](../../labs/03-networking-and-ingress/10-cni-iptables-ipvs-and-packet-flow/)

---

## 1. K8s 网络模型的三条铁律与 CNI

Kubernetes 本身并没有内置一套具体的底层网络实现，而是先立下**三条网络铁律**：
1. **每个 Pod 拥有集群内唯一独立 IP**；
2. **所有 Pod 之间可以直接互通（无需 NAT 地址转换）**，哪怕它们跑在不同的物理节点上；
3. **Pod 自己看到的 IP 和别人看到的 IP 完全一致**。

谁来把这三条铁律落到 Linux 内核里？答案就是 **CNI（Container Network Interface）网络插件**——最常见的三大生产选手是 **Flannel、Calico 和 Cilium**。每台节点上以 DaemonSet 运行的 CNI 插件，负责在创建 Pod 时给它插上网卡、分配 IP 并打通跨节点路由。

---

## 2. 同节点通信：一根 `veth pair` 虚拟网线 + `cni0` 网桥

当 Pod A 和 Pod B 跑在同一台 Worker 节点上时，数据包完全不需要离开宿主机网卡：
1. 创建 Pod 时，CNI 会成对创建一根虚拟网线 **`veth pair`**——一端插进 Pod 自己的网络命名空间里叫 `eth0`，另一端插在宿主机根命名空间的虚拟网桥（如 `cni0`）上；
2. Pod A 发包给同节点 Pod B：数据包从 Pod A 的 `eth0` 出来，顺着 `veth pair` 到达宿主机 `cni0` 网桥，网桥查本地二层 MAC 转发表直接交给 Pod B 对应的 `veth` 端，瞬间送达 Pod B 的 `eth0`。

---

## 3. 跨节点发包：Overlay（VXLAN 封包）vs Underlay（BGP 路由）

如果 Pod A 在 `Node 1`（`10.244.1.12`），要访问 `Node 2` 上的 Pod B（`10.244.2.19`），底层物理交换机根本不认识 `10.244.x.x` 这种虚拟 Pod 网段。CNI 插件主要有两种解法：

| 模式 | 代表实现 | 工作原理 | 优缺点与适用场景 |
| :--- | :--- | :--- | :--- |
| **Overlay 隧道封包** | Flannel VXLAN / Calico VXLAN | 把原始 Pod 数据包整个装进一个外层 UDP 包（源/目的地址写成两台宿主机真实 IP），跨物理网络送到对端节点后再拆包还原 | **零物理网络改造**，云上/本地开箱即用；多一层封包开销，MTU 需从 1500 降到 1450 |
| **Underlay 直接路由** | Calico BGP / 云厂商 VPC CNI | 通过 BGP 协议把每个节点负责的 Pod 网段写进路由表，数据包不封装直接路由转发 | **无封包开销、吞吐与延迟接近物理机**；要求底层网络二层互通或交换机支持 BGP |

---

## 4. Service 转发的底层真相：`iptables` → `IPVS` → `eBPF`

第 8 集说过 Service 的 `ClusterIP` 是一个**虚拟 IP（VIP）**，根本没有哪张真实网卡绑着它。当 Pod 访问 `10.96.18.42` 时，真正拦截并做 DNAT（把目的地址改成某个真实 Pod IP）的是宿主机内核里的转发规则：
1. **`iptables` 模式（传统默认）**：`kube-proxy` 把每个 Service 和 Endpoint 写成一条条线性链表规则。小集群完全够用，但一旦 Service 超过几千个，规则膨胀到数万条，数据包逐条线性匹配（**O(n)**），刷新规则也会出现明显卡顿；
2. **`IPVS` 模式（大规模生产推荐）**：基于 Linux 内核四层负载均衡模块，底层用哈希表查找（**O(1)**），一万个 Service 照样毫秒级转发，还支持最少连接数等丰富调度算法；
3. **`eBPF` 模式（现代趋势，如 Cilium）**：直接在内核网络收发钩子上用 eBPF 程序接管转发，彻底绕开冗长的 iptables 链，甚至可以直接替代 `kube-proxy`，性能和可观测性拉满。

---

## 5. 集群网络选型与排障必查的 3 个真实坑

1. **Pod 网段、Service 网段与公司内网 / 云 VPC CIDR 冲突**：
   - 初始化集群时如果 `10.244.0.0/16` 或 `10.96.0.0/12` 与公司办公网/云数据库网段重叠，数据包会被错误路由进集群黑洞，**建集群前必须先画好三段互不重叠的 CIDR**。
2. **VXLAN 封包导致 MTU 不匹配，小包能通、大包（大响应 / TLS 握手）卡死**：
   - 标准以太网 MTU 为 `1500` 字节，VXLAN 封装头要吃掉 `50` 字节，如果 CNI 没把 Pod 网卡 MTU 设为 `1450`（或云环境更小值），大包会被中间网络静默丢弃。
3. **大规模集群沿用默认 `iptables` 导致节点 CPU 飙高、发版摘流延迟**：
   - 节点上 Service 数量突破上千规模时，请提前切换 `kube-proxy` 为 `ipvs` 模式，或在新集群直接使用基于 eBPF 的 Cilium CNI。

---

## 6. 一键实操验证

```bash
cd labs/03-networking-and-ingress/10-cni-iptables-ipvs-and-packet-flow
./verify.sh
```
