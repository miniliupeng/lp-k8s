# EP 11 · ConfigMap 与 Secret：生产级配置解耦与热更新

> **所属章节**：第 4 章 · 配置解耦与持久化存储（`04-config-and-storage`）  
> **贯通真实项目**：[`pulse-cloud/api/`](../../pulse-cloud/api/)（`Pulse API` 正式接入配置与密钥！）  
> **配套实验目录**：[`labs/04-config-and-storage/11-configmap-and-secret/`](../../labs/04-config-and-storage/11-configmap-and-secret/)

---

## 1. 为什么必须把配置从镜像里剥离？

在容器化落地里有一条不可妥协的铁律：**Build Once, Run Anywhere（一次构建，多环境运行）**。
- 如果把测试环境、预发环境、生产环境的数据库地址、日志级别或密钥直接打进 Docker 镜像里，每次改一行参数就得重新构建镜像、重新过 CI、重新推送仓库；
- 正确做法是让容器镜像保持**完全不可变**，把差异化参数抽成集群原生资源：
  - **`ConfigMap`**：存放**非敏感**普通配置（如 `APP_ENV`、`LOG_LEVEL`、`app.json`、`nginx.conf`）；
  - **`Secret`**：存放**敏感凭证**（如数据库密码、API Token、TLS 证书私钥）。

---

## 2. ConfigMap 两种注入方式：环境变量 vs Volume 文件挂载（热更新核心差异）

| 注入方式 | YAML 写法 | 修改 ConfigMap 后是否热更新？ | 典型适用场景 |
| :--- | :--- | :--- | :--- |
| **环境变量注入**（`env` / `envFrom`） | `envFrom: [{ configMapRef: { name: pulse-config } }]` | **❌ 不会热更新**（Linux 进程启动后环境变量快照冻结，必须滚动重启 Pod 才生效） | 启动时确定且几乎不变的参数（如 `APP_ENV`、端口） |
| **Volume 文件挂载**（`volumes` + `volumeMounts`） | 将 ConfigMap 挂到 `/etc/pulse/` 目录 | **✅ 自动热更新**（kubelet 会定期通过原子软链接替换自动刷新文件，通常 30–60 秒内生效；业务代码只需重新读文件或监听变更即可） | 动态配置表、开关白名单、Nginx/应用配置文件 |

> ⚠️ **零基础必记热更新陷阱**：如果挂载时使用了 **`subPath`**（只挂单个文件），kubelet **不会**对该单文件做热更新！想保留热更新能力，务必挂载整个目录。

---

## 3. Secret 凭证管理：破除「Base64 = 加密」的最大误区

写 Secret 时你会看到 `data` 里的字段全是 Base64 编码字符串（或者用 `stringData` 让 K8s 自动帮你转 Base64）。**千万记住：Base64 只是编码，不是加密！** 任何人拿到 YAML 或权限，执行一句 `echo ... | base64 -d` 就能秒还原明文。

生产级 Secret 安全基线（4 步防泄密）：
1. **绝不把真实生产 Secret YAML 明文提交进 Git 仓库**；
2. 开启 **etcd 静态落盘加密**（EncryptionConfiguration / 云 KMS），避免 etcd 快照泄露明文；
3. 配合 **RBAC 最小权限**，严禁给普通开发或业务 ServiceAccount 开放 `get/list secrets` 权限；
4. GitOps 生产场景改用 **External Secrets Operator**（对接云 KMS / Vault）或 **Sealed Secrets**，让 Git 里只存密文或外部密钥引用。

---

## 4. 真实项目 `pulse-cloud` 接入演示与一键验证

本集起，贯通项目 [`pulse-cloud/api/server.js`](../../pulse-cloud/api/server.js) 正式接入 ConfigMap 与 Secret：
- `APP_ENV` 通过环境变量注入（启动时冻结）；
- `/etc/pulse/app.json` 通过 Volume 目录挂载（每次请求实时读取，演示热更新）；
- `DB_PASSWORD` 通过 Secret 注入。

### 零基础动手任务（亲眼验证热更新差异）

```bash
cd labs/04-config-and-storage/11-configmap-and-secret
./verify.sh
```

脚本会在同一个 Pod 里把 `ConfigMap` 同时用 **环境变量** 和 **Volume 目录** 两种方式挂进去，然后现场 `kubectl patch configmap` 改掉配置——你会亲眼看到：**环境变量值纹丝不动，而挂载目录里的配置文件自动变成了新值！**
