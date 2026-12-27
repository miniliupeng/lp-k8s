# EP 02｜Docker 实战速通：镜像分层与多阶段构建

> **所属章节**：第 0 章 · 容器地基（`00-containers-and-docker`）  
> **本集目标**：用 7 分钟彻底吃透 Docker 镜像分层原理、构建缓存命中法则、生产级多阶段构建（把镜像从 `1.18 GB` 压到 `82 MB`，瘦身 **93%**），以及容器端口、数据卷与自定义网络实战，为下一集搭建 K8s 多节点集群打牢地基。  
> **配套可运行实验**：[`labs/00-containers-and-docker/02-docker-layers-and-multistage/`](../../labs/00-containers-and-docker/02-docker-layers-and-multistage/)

---

## 1. 镜像的本质：像“透明千层饼”一样的只读层（UnionFS）

新手常以为 Docker 镜像是一个几百 MB 的单一压缩包，其实它是由**多层只读文件系统（Read-Only Layers）**通过联合挂载（OverlayFS / UnionFS）叠加而成的：

```text
+--------------------------------------------------+
|  可写容器层 (Container Layer · R/W，极薄)        |  ← 仅在 docker run 启动容器时新增
+--------------------------------------------------+
|  Layer 4: COPY dist/ /app/dist         (只读)    |  ← 业务代码（变动最频繁）
|  Layer 3: RUN npm ci --omit=dev        (只读)    |  ← 生产依赖（偶尔变动）
|  Layer 2: WORKDIR /app & COPY pkg.json (只读)    |  ← 依赖声明
|  Layer 1: FROM node:20-alpine          (只读)    |  ← 基础运行时（几乎不变）
+--------------------------------------------------+
```

- **为什么 10 个容器不会占 10 份硬盘？** 因为底层只读层完全共享，每个容器只在顶部叠加一层极薄的可写层，改文件时触发 **写时复制（Copy-on-Write）**。
- **核心推论**：容器天生是「用完即弃」的，**可写层里的文件会随容器删除一起消失**——所以持久化数据必须用数据卷（Volume）。

---

## 2. 缓存加速黄金法则：变动越少的放越上面

Docker 构建时按 `Dockerfile` 从上到下逐行执行；**只要某一层发生变化，它下面所有层的缓存都会全部失效**。

### ❌ 常见踩坑写法（改 1 行代码重装依赖 4 分钟）

```dockerfile
FROM node:20
WORKDIR /app
COPY . .            # ⚠️ 业务代码一改，这一层立刻失效！
RUN npm install     # 导致每次都被迫重新下载全部依赖
RUN npm run build
CMD ["node", "dist/server.js"]
```

### ✅ 正确缓存写法（改代码重建仅需 1.8 秒）

```dockerfile
FROM node:20
WORKDIR /app
COPY package*.json ./   # 1. 先只复制依赖清单
RUN npm ci              # 2. 只要 package-lock.json 没变，整层 100% 命中缓存！
COPY . .                # 3. 最后再复制频繁变动的业务代码
RUN npm run build
```

---

## 3. 生产王牌：多阶段构建（1.18 GB → 82 MB，瘦身 93%）

编译 TypeScript / Go / Java 时，构建期需要完整的 SDK、编译器和 `devDependencies`；但**真正上线运行只需要编译好的产物和轻量运行时**。

通过多阶段构建（`FROM ... AS builder` + `COPY --from=builder`），把构建期的“脚手架”全部丢在第一阶段：

```dockerfile
# ========== Stage 1: 构建阶段（只负责编译，不进入最终镜像） ==========
FROM node:20-bookworm AS builder
WORKDIR /build
COPY package*.json ./
RUN npm ci
COPY tsconfig.json ./
COPY src ./src
RUN npm run build

# ========== Stage 2: 生产运行阶段（极致轻盈 + 非 root 安全运行） ==========
FROM node:20-alpine AS runner
WORKDIR /app
ENV NODE_ENV=production

COPY package*.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY --from=builder /build/dist ./dist

USER node
EXPOSE 3000
CMD ["node", "dist/server.js"]
```

| 对比指标 | 单阶段普通镜像（`Dockerfile.naive`） | 多阶段生产镜像（`Dockerfile`） |
| :--- | :---: | :---: |
| **基础镜像** | `node:20`（完整 Debian 工具链） | `node:20-alpine`（极简轻量 Linux） |
| **镜像体积** | **~1.18 GB** | **~82 MB（瘦身 93%）** |
| **K8s 扩容拉取耗时** | 数十秒，高并发极易超时 | 2～3 秒极速拉起 Pod |
| **攻击面与安全性** | 含源码、编译工具、root 权限 | 无源码/编译器、`USER node` 最小权限 |

---

## 4. 容器跑起来：端口、数据卷与自定义网络

```bash
# 1. 创建自定义桥接网络（让同网络容器直接通过“容器名”互通）
docker network create pulse-net

# 2. 启动容器：映射端口 (-p)、挂载持久化数据卷 (-v)、接入网络 (--network)
docker run -d \
  --name pulse-api \
  --network pulse-net \
  -p 8080:3000 \
  -v pulse-data:/app/data \
  pulse-api:v1.0
```

- **`-p 8080:3000`**：宿主机 `8080` 端口流量转发到容器内部 `3000` 端口（左边宿主机，右边容器）。
- **`-v pulse-data:/app/data`**：把宿主机托管卷挂到容器 `/app/data`，删掉并重建容器数据依然完整（这就是 K8s **PV / PVC** 的思想前身）。
- **`--network pulse-net`**：同一自定义网络内，前端容器直接请求 `http://pulse-api:3000` 即可通信，无需写死容易漂移的 IP（这就是 K8s **Service + CoreDNS** 的雏形）。

---

## 5. 生产 `Dockerfile` 必加的 4 道护城河

1. **必写 `.dockerignore`**：排除 `node_modules`、`.git`、`.env` 密钥与本地构建缓存，防止既拖慢传输又泄露密钥。
2. **严禁使用 `:latest`**：基础镜像永远锁定明确小版本（如 `node:20.18-alpine`），保证三个月后再构建结果 100% 可复现。
3. **非 `root` 用户运行**：显式切换 `USER node`（或自定义非特权用户），遵循最小权限安全基线。
4. **单进程 + 优雅退出**：用数组格式 `CMD ["node", "dist/server.js"]`（Exec 形式，而非 Shell 形式），让 `node` 成为 PID 1 直接接收 K8s 的 `SIGTERM` 优雅停机信号。

---

## 6. 动手验证实验

进入本集实验目录，一键对比单阶段与多阶段镜像体积并验证运行接口：

```bash
cd labs/00-containers-and-docker/02-docker-layers-and-multistage
bash verify.sh
```
