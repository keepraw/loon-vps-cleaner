# 部署

遵守 keepraw/ops 的 [DEPLOY-STANDARD.md](https://github.com/keepraw/ops/blob/main/DEPLOY-STANDARD.md)。

## 基本信息

| 项 | 值 |
| --- | --- |
| 域名 | 安装时填写 |
| 服务器 | 域名解析到的那台机器 |
| 目录 | `/opt/loon-vps-cleaner` |
| 本机端口 | `127.0.0.1:8110` |
| 公网端口 | 无；HTTP 和 HTTPS 由宿主机 Caddy 提供 |
| 站点配置 | `/etc/caddy/sites/loon-vps-cleaner.caddy` |
| 数据 | `data/registry`、`data/sub-store` 和 `.env` |
| 密钥 | `.env` 里的 `ADMIN_HASH`、`SUBSTORE_SECRET_PATH`、`SNAPSHOT_KEY`、`FINGERPRINT_KEY` 和各个 `FEED_TOKEN_*` |
| 依赖的外部服务 | 无；入口为宿主机 Caddy |

## 首次部署

先将域名指向这台机器。下载并审查 keepraw/ops 的 [host/bootstrap.sh](https://github.com/keepraw/ops/blob/main/host/bootstrap.sh)，以下命令都以 root 执行：

```bash
curl -fsSLo /tmp/keepraw-ops-bootstrap.sh https://raw.githubusercontent.com/keepraw/ops/main/host/bootstrap.sh
less /tmp/keepraw-ops-bootstrap.sh
bash /tmp/keepraw-ops-bootstrap.sh
git clone https://github.com/keepraw/loon-vps-cleaner.git /opt/loon-vps-cleaner
cd /opt/loon-vps-cleaner
bash setup.sh
curl -fsS http://127.0.0.1:8110/api/status
```

首次运行时，输入域名、管理员用户名和至少 10 位的密码。设置完成后，打开 `https://<域名>/manager/`，用管理员账号验证能够登录。

## 升级

```bash
cd /opt/loon-vps-cleaner
bash backup.sh
git pull
docker compose up -d --build
curl -fsS http://127.0.0.1:8110/api/status
```

### 从项目自带 Caddy 的旧安装迁移

仅适用于 `DEPLOYMENT_MODE=standalone`（项目自带 Caddy）的旧安装。旧目录是脚本下载的源码，不是 Git 克隆；旧 Host Proxy、Docker Proxy 或 Nginx 安装按首次部署重装，再放回 `data/`。

停旧容器之前，确认旧 `caddy-sites/` 里的每个其他站点都已由各自项目搬到 `/etc/caddy/sites/`，其中的 `host.docker.internal` 要换成 `127.0.0.1`；没搬完不要继续。

以下命令以 root 执行。本次旧容器已执行 `docker compose down`，`/opt/loon-vps-cleaner`、`.env` 和 `data/` 保留。

1. 在旧容器已停、数据不再写入时，以 root 进入旧目录，直接备份 `.env` 和整个 `data/`。不要运行旧 `backup.sh`；它还要求旧反向代理文件存在。

   ```bash
   (
     cd /opt/loon-vps-cleaner
     umask 077
     backup="/root/loon-vps-cleaner-standalone-$(date -u +%Y%m%dT%H%M%SZ).tar.gz"
     tar -czf "$backup" .env data/
     tar -tzf "$backup"
   )
   ```

2. 确认其他站点已完成上面的迁移。旧目录若已执行 `docker compose down`，无需重复执行；在旧容器已停止、不再占用 80/443 的前提下，如宿主机 Caddy 尚未配置，执行「首次部署」里的 keepraw/ops `host/bootstrap.sh`，确认 `systemctl is-active caddy.service` 返回 `active`。
3. 改名保留旧目录，克隆新目录，再拷回原来的 `.env` 和 `data/`：

   ```bash
   cd /opt
   mv loon-vps-cleaner loon-vps-cleaner-legacy
   umask 022
   git clone https://github.com/keepraw/loon-vps-cleaner.git /opt/loon-vps-cleaner
   cd /opt/loon-vps-cleaner
   cp -p /opt/loon-vps-cleaner-legacy/.env .env
   cp -a /opt/loon-vps-cleaner-legacy/data/ data/
   sed -i '/^COMPOSE_PROJECT_NAME=/d' .env
   ```

   必须去掉旧 `.env` 的 `COMPOSE_PROJECT_NAME`，否则它会覆盖 `compose.yaml` 固定的项目名。其余五个旧变量 `DEPLOYMENT_MODE`、`PROXY_TYPE`、`PROXY_DOCKER_NETWORK`、`REGISTRY_HOST_PORT` 和 `SUBSTORE_IMAGE` 可留可删。留着只会多出五个 Registry 不读取的容器环境变量，不改变部署模式、网络、端口或镜像。保留原有的 `ADMIN_HASH` 和其他密钥；如果旧 `ADMIN_HASH` 为空，停止迁移。

   如果已在 `umask 077` 下克隆，容器内的 UID 10001 会读不到 `/app/app.py`。在 `/opt/loon-vps-cleaner` 依次执行 `umask 022` 和 `chmod -R a+rX registry`，再执行第 4 步重建镜像。

4. 执行 `bash setup.sh`，再执行 `curl -fsS http://127.0.0.1:8110/api/status`。用原管理员账号登录管理页面，确认已有数据和订阅仍在，再确认其他站点的访问正常。

## 备份

在项目目录执行 `bash backup.sh`。脚本会短暂停止 Registry 和 Sub-Store，只把 `.env`、`data/registry` 和 `data/sub-store` 打包到 `backups/loon-cleaner-<UTC 时间>.tar.gz`。备份含凭据；不要提交或公开。每次升级前备份一次，并把副本保存在受访问控制的异机存储。

用 `tar -tzf backups/loon-cleaner-<UTC 时间>.tar.gz` 检查压缩包能读取且包含三项内容；要确认可以恢复，按下一节在测试机器上还原，并在切换 DNS 前检查服务。

## 恢复

1. 在新机器执行 keepraw/ops 的 `host/bootstrap.sh`。
2. 克隆仓库：`git clone https://github.com/keepraw/loon-vps-cleaner.git /opt/loon-vps-cleaner`。
3. 在 `/opt/loon-vps-cleaner` 解包备份，将 `.env`、`data/registry` 和 `data/sub-store` 放回原位。
4. 在 `/opt/loon-vps-cleaner` 执行 `docker compose up -d`。
5. 执行 `bash setup.sh`，用恢复的 `.env` 重新生成 `/etc/caddy/sites/loon-vps-cleaner.caddy` 并重新加载 Caddy。
6. 把域名的 DNS 指向新机器。

## 下线

```bash
cd /opt/loon-vps-cleaner
docker compose down
rm /etc/caddy/sites/loon-vps-cleaner.caddy
caddy validate --config /etc/caddy/Caddyfile
systemctl reload caddy
```

删除该站点的 DNS 记录，并通知 keepraw/ops 登记表维护者释放端口段。保留需要归档的备份和数据。
