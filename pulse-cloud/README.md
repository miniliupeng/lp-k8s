# `pulse-cloud` 贯通实战项目

本目录存放《云原生漫游指南 · K8s》从 **EP 11 一路演进到 EP 19 全栈上线** 的真实微服务代码。

## 核心特点
- **零外部依赖、构建秒级完成**：`api/server.js` 仅用 Node.js 22 原生 `http` / `fs` 模块实现，容器镜像不足 60 MB。
- **真实演示全套生产机制**：
  - `GET /api/info`：同时返回「启动注入的环境变量（`APP_ENV`）」与「每次实时读取的挂载文件（`/etc/pulse/app.json`）」，一秒对比 **环境变量不热更新 vs Volume 挂载自动热更新**（EP 11）；
  - `GET /healthz` & `GET /readyz`：真实存活探针与就绪探针，收到 `SIGTERM` 先返回 `503` 再排空退出（呼应 EP 04 / EP 14）；
  - `GET /api/burn?ms=120`：可控 CPU 计算接口，专门用于 EP 14 压测触发 HPA 自动扩容。

## 本地构建并导入 Kind 集群

```bash
cd pulse-cloud/api
docker build -t pulse-api:v1 .
kind load docker-image pulse-api:v1 --name lp-k8s
```
