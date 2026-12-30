# EP 08 · Service 与 CoreDNS：彻底解决 Pod IP 漂移

> **所属章节**：第 3 章 · 集群网络与流量网关（`03-networking-and-ingress`）  
> **配套实验目录**：[`labs/03-networking-and-ingress/08-service-and-coredns/`](../../labs/03-networking-and-ingress/08-service-and-coredns/)

---

## 1. 为什么不能直接硬编码 Pod IP？

在 Kubernetes 集群中，**Pod 是短暂且随时会被替换的**：
- 节点故障自愈、Deployment 滚动发版、水平扩缩容都会销毁旧 Pod 并创建全新 Pod；
- 每次重建后，新 Pod 都会被重新分配一个全新的集群内部 IP（例如从 `10.244.1.12` 变成 `10.244.2.19`）；
- 一旦上游服务（如前端、网关或订单服务）把下游 Pod IP 写死在配置里，哪怕只重启一个实例，调用方就会立刻超时报错。

**解法**：在调用方与后端 Pod 之间引入一层**稳定不变的抽象入口**——**`Service`**，再配合集群内置的 **`CoreDNS`**，让调用方彻底告别 IP，直接按服务名通信。

---

## 2. Service 的底层工作原理：Selector + EndpointSlice

`Service` 本身不是一个真实的进程，而是一组由 `kube-proxy` 在所有节点上维护的转发规则（底层为 `iptables` 或 `IPVS`），它由三部分协同工作：

1. **稳定虚拟 IP（`ClusterIP`）**：创建 Service 时分配一个固定不变的虚拟 IP（如 `10.96.18.42`），只要 Service 不删除，这个 IP 就永不漂移。
2. **标签选择器（`spec.selector`）**：通过 `match` 后端 Pod 的 Labels（如 `app: pulse-api`），动态发现哪些 Pod 归自己管。
3. **动态端点列表（`EndpointSlice`）**：控制平面实时监听 Pod 生命周期与 `readinessProbe` 就绪状态——新 Pod 就绪后自动把它的 IP 加入 `EndpointSlice`；旧 Pod 删掉或健康检查失败后立刻摘除，流量自动负载均衡到其余健康 Pod。

```yaml
apiVersion: v1
kind: Service
metadata:
  name: pulse-api-svc
spec:
  type: ClusterIP
  selector:
    app: pulse-api       # 必须与后端 Pod 的 metadata.labels 完全一致
  ports:
    - name: http
      port: 8080         # Service 暴露给集群内调用方的端口
      targetPort: 80     # 转发到后端 Pod 容器实际监听的端口
```

---

## 3. Service 三大核心类型选型速查

| 类型 | 分配入口 | 典型使用场景 | 生产注意事项 |
| :--- | :--- | :--- | :--- |
| **`ClusterIP`（默认）** | 仅集群内部可见虚拟 IP | 内部微服务互调（如前端调后端、业务调 Redis/数据库） | 90% 内部服务都应首选 `ClusterIP`，绝不随意对外暴露端口 |
| **`NodePort`** | 在**每台节点**开放一个静态端口（默认 `30000–32767`） | 本地 Kind/测试环境快速从宿主机直连调试 | 端口段受限、难记且直接暴露节点 IP，生产通常不裸露给终端用户 |
| **`LoadBalancer`** | 自动向云厂商申请公网/内网负载均衡器（SLB / ALB / NLB） | 公有云生产环境对外提供四层（TCP/UDP）入口或承接 Ingress 网关 | 每个 `LoadBalancer` Service 都会独立创建并计费一个云负载均衡实例，HTTP/HTTPS 多域名场景建议统一走下一集的 **Ingress** |

> 补充：如果将 `clusterIP: None`，则得到 **Headless Service**（无头服务），CoreDNS 会直接返回所有后端 Pod 的真实 IP 列表，专门用于第 4 章 **StatefulSet** 有状态集群（如数据库主从/分布式选主）。

---

## 4. CoreDNS 内部服务发现：告别 IP，直接用服务名

每个标准 K8s 集群在 `kube-system` 命名空间都运行着 **CoreDNS**，并且 `kubelet` 会自动把每个 Pod 里的 `/etc/resolv.conf` 指向 CoreDNS。

创建一个名为 `pulse-api-svc`、位于 `default` 命名空间的 Service 后，CoreDNS 会自动注册一条完整的内部域名（FQDN）：

```text
<service-name>.<namespace>.svc.cluster.local
例如：pulse-api-svc.default.svc.cluster.local
```

- **同命名空间调用**：直接访问短域名 `http://pulse-api-svc:8080` 即可（`/etc/resolv.conf` 中的 `search` 域会自动补全后缀）；
- **跨命名空间调用**：加上命名空间名 `http://pulse-api-svc.prod:8080` 或写全 `pulse-api-svc.prod.svc.cluster.local`。

---

## 5. 线上 Service 不通必查的 3 个高频坑

1. **`selector` 标签写错，导致 `EndpointSlice` 为空**：
   - 排查命令：`kubectl get endpointslices -l kubernetes.io/service-name=pulse-api-svc`
   - 如果 `ENDPOINTS` 列显示 `<none>`，99% 是 Service 的 `spec.selector` 与 Pod 模板的 `metadata.labels` 差了一个字符。
2. **`port` 与 `targetPort` 搞混，转发到了空端口**：
   - `port` 是别人访问 Service 用的端口；`targetPort` 才是后端容器里进程真实监听的端口（如 Nginx 听 `80`、Node.js 听 `3000`）。配反了就会直接 `Connection refused`。
3. **Pod 显示 `Running` 但 `readinessProbe` 未通过**：
   - 只有状态为 `Ready (1/1)` 的 Pod 才会被放进 `EndpointSlice`。如果就绪探针路径写错导致 Pod 一直 `0/1 Running`，Service 会把该 Pod 当作不健康实例摘除，外部请求永远打不进去。

---

## 6. 一键实操验证

进入实验目录执行一键验证脚本，亲眼见证删掉 Pod 后 Pod IP 漂移、但 Service `ClusterIP` 与 `CoreDNS` 解析全程纹丝不动：

```bash
cd labs/03-networking-and-ingress/08-service-and-coredns
./verify.sh
```
