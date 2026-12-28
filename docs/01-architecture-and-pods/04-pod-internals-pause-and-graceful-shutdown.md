# EP 04：Pod 深度内核——Pause 根容器、优雅停机与终止链路

> **配套视频**：《云原生漫游指南 · K8s》第 04 集（主讲：迷你二鹏）  
> **配套靶场实验**：[`labs/01-architecture-and-pods/04-pod-internals-pause-and-graceful-shutdown/`](../../labs/01-architecture-and-pods/04-pod-internals-pause-and-graceful-shutdown/)

---

## 本集核心问题

上一集我们知道，同一个 Pod 里的多个容器能共享同一个 IP（`127.0.0.1`）和 Volume 数据卷。但深入到 Linux 内核和生产发布现场，立刻会出现两个高频灵魂拷问：

1. **网络共享的底层真相**：Linux 容器天生是隔离的，K8s 到底靠什么让两个容器共享同一张网卡和 `localhost`？如果主业务容器崩溃重启，为什么 Pod 的 IP 不会变？
2. **线上发版 502 幽灵报错**：为什么明明做了滚动更新，每次发版或 `kubectl delete pod` 时，线上依然会偶尔冒出几条 `502 Bad Gateway` / `Connection Refused`？

本集将彻底拆穿 **Pause 根容器** 的底层机制，并用一条完整时序链路，带你写出真正 **零丢包** 的生产级优雅停机配置。

---

## 一、揭秘 Pause 根容器：Pod 的「隐形基座」

在 Linux 底层并没有所谓 "Pod" 这个内核对象——容器隔离依赖的是 Linux **Namespace（命名空间）** 与 **Cgroups**。

### 1. 为什么不能让业务容器自己持有网络命名空间？
设想一个 Pod 里有业务容器 `A` 和边车容器 `B`：
- 如果 `B` 加入 `A` 的网络命名空间，一旦 `A` 崩溃重启，整张网卡和 IP 就会跟着销毁或重建，导致 `B` 断网且外部流量中断。
- 谁先启动、谁挂了谁来接管，都会变成一团乱麻。

### 2. K8s 的优雅解法：Pause 根容器（Infra Container）
每当 kubelet 创建 Pod 时，**第一个启动的永远不是你的业务容器**，而是一个极小（约 700 KB，用纯 C 编写）的隐藏基础容器——**`registry.k8s.io/pause`**。

它的核心代码简单到极致：

```c
// Pause 根容器几乎什么都不干：只负责占住命名空间、回收僵尸进程，然后永久挂起
for (;;) {
  pause();
}
```

正是因为它极其简单、几乎不可能崩溃，才能完美充当整个 Pod 的 **基座（Pod Sandbox）**：
1. **持有核心命名空间**：Pause 率先创建并持有 Pod 的 **Network Namespace**（`eth0` 网卡、Pod IP、`lo` 回环网卡 `127.0.0.1`）以及 **IPC Namespace**。
2. **业务容器加入基座**：随后启动的 `app`、`sidecar` 等业务容器，全部通过共享机制加入 Pause 的网络命名空间（原理等价于 Docker 的 `--net=container:<pause_id>`）。
3. **故障隔离不断网**：哪怕业务容器崩溃重启 10 次，只要 Pause 还在，Pod 的 IP 和网络栈就纹丝不动。
4. **充当僵尸进程收割机**：当开启 `shareProcessNamespace: true` 时，Pause 还会作为 PID 1 回收孤儿/僵尸进程，防止进程表泄漏。

---

## 二、为什么发版或删 Pod 会出现 502？——异步竞态真相

很多团队以为「只要代码里监听了 `SIGTERM` 就能实现零丢包」，结果上线发版照样报 `502`。根因在于：**K8s 终止一个 Pod 时，控制面与节点侧是并行异步执行的！**

当你执行滚动更新或 `kubectl delete pod` 的瞬间（`t = 0s`），两条时间线**同时出发**：

| 时间线 | 执行者 | 动作内容 | 典型耗时 |
| :--- | :--- | :--- | :--- |
| **路线 A（节点侧 · 极快）** | `kubelet` | 立即向容器发送 `SIGTERM`（如果没有 `preStop`），容器立刻关闭 `8080` 端口退出 | **~10 ms ~ 100 ms** |
| **路线 B（控制面 · 较慢）** | `EndpointSlice Controller` → `kube-proxy` / `Ingress` | 把该 Pod IP 从 Endpoint 列表摘除，并同步刷新全集群所有节点的 `iptables` / `IPVS` 路由规则 | **~500 ms ~ 2 s** |

**灾难窗口期就在这短短的 1~2 秒里产生**：
- 路线 A 跑得太快，容器在 `0.1s` 时就已经关掉了端口；
- 路线 B 还没同步完，其他节点上的 `kube-proxy` 或网关依然认为这个 Pod 活着，继续把新请求转发过来；
- 结果用户请求一头撞上已关闭的端口，线上立刻抛出 **`Connection Refused` / `502 Bad Gateway`**！

---

## 三、生产级零丢包优雅停机完整时序链路

要彻底消灭上述竞态窗口，必须把路线 A 刻意「按住等几秒」，等全集群摘流完成后再通知业务进程收尾退出。完整链路分为四步：

```text
t = 0s     Pod 状态变为 Terminating
           ├── [并发] EndpointSlice 移除 Pod IP → kube-proxy / Ingress 全节点摘流（~1-2s）
           └── [并发] kubelet 执行 lifecycle.preStop 钩子（例如 sleep 5）
t = 5s     preStop 结束（此时已无任何新流量进来！）
           └── kubelet 向容器主进程（PID 1）发送 SIGTERM
t = 5~15s  业务进程收到 SIGTERM：
           ├── 停止接收新连接（server.close()）
           ├── 等待所有在途请求（In-Flight Requests）处理完毕、刷盘并关闭 DB 连接
           └── 进程正常退出（Exit Code 0）
t = 30s    兜底安全网：terminationGracePeriodSeconds 到期
           └── 若进程仍卡死未退出，kubelet 发送 SIGKILL 强制击杀（Exit Code 137）
```

> [!IMPORTANT]
> **`terminationGracePeriodSeconds`（默认 30 秒）是从 `t = 0s` 开始计时的！**  
> 它包含 `preStop` 的执行时间 + 业务代码收到 `SIGTERM` 后的收尾时间。如果你的 AI 流式请求或长事务最长需要 40 秒，务必把 `terminationGracePeriodSeconds` 调大到例如 `60`，否则会在收尾一半时被 `SIGKILL` 拦腰斩断！

---

## 四、生产 YAML + Node.js (`Pulse`) 标准实现

### 1. K8s Pod / Deployment 优雅停机配置

```yaml
spec:
  terminationGracePeriodSeconds: 30
  containers:
    - name: pulse-api
      image: node:20-alpine
      # 关键：必须使用 JSON exec 形式，让 node 成为 PID 1 直接接收 SIGTERM
      command: ["node", "server.js"]
      lifecycle:
        preStop:
          exec:
            # 刻意等待 5 秒，确保 EndpointSlice 与 kube-proxy 全集群完成摘流
            command: ["sh", "-c", "sleep 5"]
```

### 2. 应用代码正确处理 `SIGTERM`（以 `Pulse` Node.js 后端为例）

```javascript
const http = require('http');

const server = http.createServer((req, res) => {
  // 模拟耗时 2 秒的业务请求
  setTimeout(() => res.end('ok'), 2000);
});

server.listen(3000);

process.on('SIGTERM', () => {
  console.log('[pulse] 收到 SIGTERM，停止接收新连接，等待在途请求完成...');
  server.close(() => {
    console.log('[pulse] 所有在途请求已安全处理，正常退出 (exit 0)');
    process.exit(0);
  });
});
```

---

## 五、生产必避的 4 个深坑与退出码速查

1. **深坑 ①：Dockerfile / YAML 用 Shell 形式启动吞掉 `SIGTERM`**
   - ❌ 错误：`CMD npm start` 或 `command: ["sh", "-c", "node server.js"]`（`sh` 成为 PID 1，默认**不转发** `SIGTERM` 给子进程 `node`，导致卡满 30 秒后被 `SIGKILL` 强杀！）
   - ✅ 正确：使用 JSON 数组 Exec 形式 `CMD ["node", "server.js"]`，或在必须用 shell 脚本时加 `exec node server.js`。
2. **深坑 ②：不配 `preStop` 盲目裸奔**
   - 仅写 `process.on('SIGTERM')` 无法阻止发版期间的 `502`，必须配合 `preStop: sleep 5` 覆盖全集群路由同步延迟。
3. **深坑 ③：`terminationGracePeriodSeconds` 给得太短**
   - 要满足：`terminationGracePeriodSeconds >= preStop 耗时 + 最长在途请求耗时 + 缓冲余量`。
4. **深坑 ④：看不懂容器退出码（Exit Code）**
   - **`0`**：完美优雅退出。
   - **`143`**（`128 + 15`）：收到 `SIGTERM` 后退出（通常未捕获信号被默认终止）。
   - **`137`**（`128 + 9`）：被 `SIGKILL` 强杀——要么优雅停机超时，要么触发了 **`OOMKilled`**！

---

## 六、动手实验（配套靶场一键演练）

进入本集实验目录，直接在第 03 集搭好的 Kind 多节点集群中运行验证脚本：

```bash
cd labs/01-architecture-and-pods/04-pod-internals-pause-and-graceful-shutdown
chmod +x verify.sh
./verify.sh
```

脚本将带你亲眼验证三件事：
1. 在双容器 Pod 中用 `127.0.0.1` 互通，并在 Kind Worker 容器内用 `crictl ps` 亲眼揪出隐藏的 **`pause`** 根容器。
2. 触发 `pod-graceful-shutdown` 删除，实时打印 `preStop (5s) → SIGTERM → 在途收尾 → Exit 0` 完整时间日志。
3. 对比观察 `pod-pid1-trap` 吞掉 `SIGTERM` 后被超时强杀（Exit Code `137`）的惨烈现场。

---

## 下一集预告（EP 05）

到这里，第 1 章《集群架构与 Pod 内核》圆满收官！下一集正式进入第 2 章工作负载核心：**《Deployment 与 ReplicaSet：自愈循环、弹性扩缩与 Pulse 后端首次上集群》**，看 K8s 如何用声明式控制循环自动守护高可用副本！
