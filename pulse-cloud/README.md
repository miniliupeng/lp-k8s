# `pulse-cloud` — 全书单一贯通生产级实战项目

> 直接联动姊妹课 [`lp-node`](../../code/lp-node/README.md) 中的真实 AI 文档知识库后端 **Pulse**，在 20 集课程中把它一步步送上企业级 Kubernetes 生产集群！

## 随课程演进的 6 阶段上云路线

| 课程阶段 | `pulse-cloud` 新增工程目录 | 本阶段落地能力 |
| :--- | :--- | :--- |
| **Stage 0 (EP 02)** | `docker/Dockerfile` | 多阶段构建 Node 22 + pnpm 轻量镜像（非 root 安全用户 + `.dockerignore`） |
| **Stage 1 (EP 03–06)** | `k8s/base/deployment.yaml` | 3 副本无状态部署、`preStop` 优雅停机、零停机滚动更新与秒级回滚 |
| **Stage 2 (EP 08–09)** | `k8s/base/service.yaml`, `ingress.yaml` | 内部 ClusterIP 发现 + Nginx Ingress 域名/SSE 流式防缓冲 + HTTPS |
| **Stage 3 (EP 11–13)** | `k8s/base/configmap.yaml`, `pvc.yaml` | 模型密钥 Secret 解耦 + 向量/SQLite 数据卷持久化 |
| **Stage 4 (EP 14–15)** | `k8s/prod/hpa.yaml`, `rbac.yaml` | 探针自愈 + 压测触发 HPA 自动扩容 + 最小权限隔离 |
| **Stage 5 (EP 16–19)** | `charts/pulse-cloud/`, `monitoring/` | Helm Chart 一键多环境部署 + Prometheus/Grafana 监控 + GitOps 自动发布 |
