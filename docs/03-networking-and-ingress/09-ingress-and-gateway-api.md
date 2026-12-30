# EP 09 · Ingress 与现代流量网关（Gateway API）

> **所属章节**：第 3 章 · 集群网络与流量网关（`03-networking-and-ingress`）  
> **配套实验目录**：[`labs/03-networking-and-ingress/09-ingress-and-gateway-api/`](../../labs/03-networking-and-ingress/09-ingress-and-gateway-api/)

---

## 1. 为什么几十个微服务不能全用 `LoadBalancer`？

上一集我们知道：`ClusterIP` 仅在集群内部可见，而 `LoadBalancer` 可以向云厂商申请公网入口。但真到生产环境里，如果有 30 个 HTTP 微服务（前端门户、管理后台、订单 API、支付回调……）：
- 每个服务都开一个 `LoadBalancer`，云厂商就会给你建 **30 个独立计费的公网负载均衡器 + 30 个公网 IP**，成本飙升且 SSL 证书分散在几十处难以维护；
- `LoadBalancer` 属于四层（TCP/UDP）转发，看不懂 HTTP 域名（`Host`）和路径（`/api`、`/web`）。

**解法**：只买 **1 个** 公网 `LoadBalancer` 入口，把所有外部 HTTP/HTTPS 流量统一导进集群内的七层网关——**`Ingress`**（以及下一代标准 **`Gateway API`**），再按域名与路径精准分发到背后的各个 `ClusterIP` Service。

---

## 2. Ingress 核心架构：规则清单 + Controller 真身

初学者最容易混淆的一点：**只提交 `kind: Ingress` YAML 是不会生效的！**
- **`Ingress` 资源本身**：只是一份声明式路由清单（写明哪个域名、哪个路径转发到哪个 Service）。
- **`Ingress Controller`（如 Ingress-Nginx / Traefik / APISIX）**：才是集群里真正在跑的反向代理 Pod。它实时监听 API Server 中的 Ingress 规则，动态刷新 Nginx/Envoy 配置并承接实际流量。

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: pulse-gateway
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "20m"  # 放宽上传体积，避免 413
spec:
  ingressClassName: nginx
  tls:
    - hosts:
        - pulse.local
      secretName: pulse-tls-secret
  rules:
    - host: pulse.local
      http:
        paths:
          - path: /api
            pathType: Prefix
            backend:
              service:
                name: pulse-api-svc
                port:
                  number: 8080
          - path: /
            pathType: Prefix
            backend:
              service:
                name: pulse-web-svc
                port:
                  number: 80
```

---

## 3. 自动 HTTPS：`tls` Secret 与 `cert-manager`

在 Ingress 里实现全站 HTTPS 只需要两步：
1. 在 `spec.tls` 里指定域名和存放证书公钥/私钥的 Kubernetes `Secret`（`secretName`），由网关在入口处统一完成 TLS 卸载（TLS Termination），后端微服务继续轻松跑内网 HTTP；
2. 线上绝不靠人肉每 90 天手动换证书：搭配 CNCF 毕业项目 **`cert-manager`**，在 Ingress 上加一行 `cert-manager.io/cluster-issuer` 注解，它就会自动对接 **Let's Encrypt** 免费签发并自动续期 HTTPS 证书，彻底告别「凌晨证书过期全站报警」。

---

## 4. 下一代流量标准：为什么 K8s 推出 `Gateway API`？

随着业务越来越复杂（按权重灰度切流、按请求头路由、TCP/gRPC 统一管理），传统 `Ingress` 暴露了两大短板：
1. **注解地狱（Annotation Hell）**：超出基础域名/路径路由的高级能力，不同厂商各发明一套私有 `annotations`，换个网关控制器配置全得重写；
2. **职责耦合**：运维管的 TLS 监听端口和研发管的业务路径路由全都混写在同一张 Ingress YAML 里，权限不好隔离。

**`Gateway API`**（K8s 官方下一代标准）把一张大表清晰拆成了 **面向三类角色的三层解耦资源**：
- **`GatewayClass`**（基础设施层）：由集群/云平台管理员定义底层使用哪套网关实现（Nginx / Envoy / Istio / Cilium）；
- **`Gateway`**（网关入口层）：由运维团队统一管理公网监听端口（80 / 443）与 TLS 证书；
- **`HTTPRoute` / `GRPCRoute`**（业务路由层）：由各业务研发团队在各自 Namespace 维护自己的路径分发、Header 匹配与 `90% / 10%` 金丝雀权重切流（原生标准字段，无需私有注解！）。

---

## 5. 线上配 Ingress 最容易踩的 3 个真实坑

1. **漏写或写错 `ingressClassName`，规则彻底不生效**：
   - 执行 `kubectl get ingress` 如果 `ADDRESS` 列一直为空或访问返回默认 `404`，第一步先核对 `spec.ingressClassName` 是否与 `kubectl get ingressclass` 里的名称完全一致。
2. **`pathType` 与路径前缀转发搞错，后端收到多余前缀报 `404`**：
   - 比如 Ingress 匹配 `/api`，默认会把 `/api/users` 原封不动透传给后端；如果后端容器只监听 `/users`，就会报 `404`（需统一路径设计，或显式配置路径重写）。
3. **默认上传体积限制触发 `413 Request Entity Too Large`**：
   - Nginx Ingress Controller 默认 `proxy-body-size` 只有 **`1m`（1 MB）**！一旦业务要上传头像、PDF 或语音文件，直接 413 拒收，生产务必显式调整 `nginx.ingress.kubernetes.io/proxy-body-size`（例如 `"20m"`）。

---

## 6. 一键实操验证

```bash
cd labs/03-networking-and-ingress/09-ingress-and-gateway-api
./verify.sh
```
