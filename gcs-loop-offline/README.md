# GCS Loop 离线部署与运维指南（ARM64 / 910C 现场）

`gcs-loop-offline/` 是完全自包含的离线交付目录。交付现场时**只需拷贝整个 `gcs-loop-offline` 目录**，无需联网，也无需拷贝源码仓库。

---

## 1. 环境与硬件适配说明

- **架构**：`linux/arm64`（`aarch64`），全部 9 个运行镜像均为原生 ARM64 镜像。
- **910C（驱动 26.1.1）兼容性**：`gcs-loop` 为纯 CPU 容器栈（Go 后端 + Nginx + MySQL / ClickHouse / Redis / MinIO / RocketMQ + Python/JS FaaS），**不依赖 Ascend 910C NPU 驱动、CANN 或 Ascend Docker Runtime**，可在纯 ARM64 CPU 服务器和 910C（驱动 26.1.1）服务器上开箱即用。模型推理通过 OpenAI 兼容 HTTP 接口（如 910C 上的 vLLM / MindIE）接入。
- **宿主机前置**：已启动 Docker Engine 和 `docker compose` v2，至少 15 GB 可用磁盘空间；默认端口 `8082`（网关）、`8888`（后端）、`13306`（MySQL）无冲突（可在 `site.env` 覆盖）。
- **路径无关 & 目录规范**：`gcs-loop-offline` 可放到任意目录；部署后的运行目录**必须命名为 `gcs-loop`**（不带 `-offline`，默认安装到同级 `<任意父目录>/gcs-loop`，也可通过 `--target-dir <路径>/gcs-loop` 指定）。

---

## 2. 目录结构

```text
gcs-loop-offline/
├── README.md                              # 本说明
├── manage.sh                              # 统一部署/升级/运维脚本
├── init_account.js                        # 首次空库账号初始化工具
├── site.env.example                       # 站点环境变量模板
├── gcs-loop.service.tpl                   # systemd 服务模板（自动写入实际部署路径）
├── manifest.txt                           # 打包清单（提交哈希、镜像 ID/大小、架构）
├── images/
│   ├── gcs-loop-images-arm64.tar.gz       # 全量 9 个 ARM64 运行镜像（全新部署用）
│   └── gcs-loop-app-arm64.tar.gz          # 仅应用层镜像（增量更新快速加载用）
├── frontend/
│   └── micro-app-prompt/                  # 预构建的 Wujie 微应用静态产物（给主平台 web-front）
└── runtime/
    └── release/deployment/docker-compose/ # Compose、默认配置与数据库初始化/迁移脚本
```

---

## 3. 全新部署（首次安装）

将 `gcs-loop-offline` 拷贝到现场任意目录（例如 `/data/apps/gcs-loop-offline`）：

```bash
cd /data/apps/gcs-loop-offline
cp site.env.example site.env
vi site.env   # 按现场地址修改 COZE_LOOP_PUBLIC_BASE_URL（如 http://<现场IP>:8082）
```

执行一键离线全新部署（默认安装到同级 `/data/apps/gcs-loop`，自动加载镜像、注册并启动 `gcs-loop.service`、校验全部容器健康）：

```bash
# 方式 A：空库全新部署 + 交互式初始化站点账号（推荐）
./manage.sh install --init-account

# 如需指定部署位置（末尾目录名必须为 gcs-loop）并同步微应用前端到主平台：
./manage.sh install \
  --target-dir /opt/gcs-loop \
  --frontend-dir /home/web/storage-web-data/FrontendFiles/micro-app-prompt \
  --init-account

# 方式 B：若离线包携带 data/gcs-loop-data.tar.gz 且需恢复数据快照：
./manage.sh install --restore-data
```

> **模型配置**：安装完成后，如现场模型地址/名称与默认值不同，编辑 `<部署目录>/gcs-loop/release/deployment/docker-compose/conf/model_config.yaml`（默认已配 `id: 122` `Qwen3.5-122B-A10B-GPTQ-Int4`，`api_key: EMPTY`），保存后执行 `systemctl restart gcs-loop` 生效。

> **访问方式**：默认 `GCS_LOOP_BACKEND_ONLY=true`，`8082` 仅提供 `/api/`、`/v1/`、`/promptApi/`、`/api-docs` 与 `/cozeloop-minio/` 网关，不暴露独立登录页；用户统一从主平台入口（`/promptRepo`）进入提示词工厂。

---

## 4. 增量部署更新（不丢数据与站点配置）

将新版 `gcs-loop-offline` 拷贝到现场任意目录，执行：

```bash
cd /path/to/new/gcs-loop-offline
./manage.sh upgrade \
  --target-dir /data/apps/gcs-loop \
  --frontend-dir /home/web/storage-web-data/FrontendFiles/micro-app-prompt
```

增量更新会自动完成：
1. 自动备份原站点的 `.env.local`、`conf/model_config.yaml`、`conf/evaluation.yaml` 至 `<部署目录>/.upgrade-backups/<时间戳>/`；
2. 优先仅加载 `images/gcs-loop-app-arm64.tar.gz`（基础中间件镜像已存在时无需重复导入 1 GB+ 基础包；如需强行重导全量镜像可加 `--all-images`）；
3. 同步新版 Compose、初始化/迁移 SQL 与管理脚本，**默认保留现场 `.env.local` 和 `conf/model_config.yaml`**（如需覆盖模型配置可显式加 `--update-model-config`）；
4. 仅重建 `app`/`nginx` 及静态资源卷，**保留全部 MySQL / ClickHouse / Redis / MinIO / RocketMQ / FaaS 数据卷**；
5. 自动更新 `gcs-loop.service`、重跑幂等迁移容器、同步主平台微应用前端并验收全部容器健康。

---

## 5. 日常运维与日志查看

已通过 `systemd` 接管为 `gcs-loop.service`（开机自启）：

```bash
# systemd 管理
systemctl status gcs-loop
systemctl start gcs-loop
systemctl stop gcs-loop
systemctl restart gcs-loop
journalctl -u gcs-loop -n 100 --no-pager

# 进入已部署的 gcs-loop 目录使用管理脚本
cd /data/apps/gcs-loop
./manage.sh status                       # 查看 systemd 与全部容器状态
./manage.sh verify                       # 校验 10 个常驻容器 + 4 个 init 容器 + 网关
./manage.sh logs                         # 实时跟踪全部容器最近 200 行日志
./manage.sh logs app --tail 100          # 仅查看后端 app 日志
./manage.sh logs nginx --no-follow       # 查看 nginx 日志并立即退出
./manage.sh init-account                 # 单独初始化/补建站点账号（不覆盖已有账号）
./manage.sh export-frontend <目标目录>    # 单独同步微应用静态文件到主平台
./manage.sh uninstall                    # 卸载 systemd 服务并停容器（默认保留数据卷）
```

---

## 6. 适配机打包命令（仅在 ARM43 / X86 源码机执行）

在已完成部署验证的源码根目录执行：

```bash
./gcs-loop-offline/manage.sh bundle
# 如需附带全部数据卷快照：
# ./gcs-loop-offline/manage.sh bundle --include-data
```

打包完成后，直接带走整个 `gcs-loop-offline/` 目录即可。
