# AGENTS.md

<!-- ops:common:start 这一段从 keepraw/ops 的 AGENTS-common.md 原样复制，不要在项目里改 -->
## 通用规则

### 改动范围

- 只做任务要求的事。不顺手重构、改名、挪文件、调格式。
- 不经用户同意，不新增框架、不新增依赖、不换构建工具、不升级大版本。确实需要时先问，说明要加什么、为什么现有的不够。
- 沿用本仓库已有的目录结构、命名方式、错误处理方式和测试方式。和你的习惯不同也照仓库的来。
- 不写防御性代码：不为不会发生的情况加判断、兜底、重试。
- 不删除、不跳过已有的测试。

### 配置和日志

- 配置只从环境变量读，本地放在 `.env`。新增一项配置时同时写进 `.env.example` 并加一句说明。
- 密钥不进仓库，不进日志，不进报错信息。
- 日志打到标准输出，不写日志文件。

### 测试

- 改了代码就跑本仓库的测试命令（见下方“本项目”）。
- 只汇报实际跑过的测试。没跑的、跑不了的，直接说没跑。

### 部署

- 部署遵守 keepraw/ops 的 `DEPLOY-STANDARD.md`，要点：
  - 80/443 只归宿主机 Caddy，项目不带反向代理、证书、CA。
  - 容器端口只绑 `127.0.0.1`，端口号用 `DEPLOY.md` 里登记的那个，不许换。新项目从 keepraw/ops 的 `registry.md` 领下一段空闲端口，并在报告里写明领了哪一段。
  - 目录 `/opt/<项目名>`；`compose.yaml` 写 `name:`，不写 `container_name`，不建自定义网络。
  - 站点配置只有一个来源：仓库里的 `deploy/site.caddy`，或者由安装脚本生成，二选一。服务器上只有 `/etc/caddy/sites/<项目名>.caddy` 一份，不留副本。
- 不许自行设计新的部署架构。现有方式解决不了时，停下来问用户。
- 改了部署（端口、域名、数据位置、备份方式）就在同一次任务里更新 `DEPLOY.md`，端口变了时，告诉用户需要更新 keepraw/ops 的 `registry.md`。

### 文档

- `README.md` 的章节和顺序固定：这是什么、本地运行、测试、配置、部署（只写一句“见 DEPLOY.md”）。
- `DEPLOY.md` 的章节和顺序固定：基本信息、首次部署、升级、备份、恢复、下线。
- 文档用平实的话写，写具体的命令和路径。行为变了就在同一次任务里改文档。

### Git

- 一次任务一个分支、一个 PR，不直接推到主分支。
- 提交说明写做了什么，一句话。
<!-- ops:common:end -->

## 本项目

以下内容优先于上面的通用规则。

### 这是什么

Loon VPS Cleaner 是供 Loon 用户自托管的多机场订阅清洗服务。它生成订阅，不转发用户的代理流量。

### 技术栈

Registry 使用 Python、FastAPI、Uvicorn 和 SQLite。管理界面用 HTML、CSS 和 JavaScript，订阅解析和转换由 Sub-Store 提供。部署使用 Docker Compose 和宿主机 Caddy。

### 目录

| 路径 | 内容 |
| --- | --- |
| `registry/app.py` | API、刷新和发布流程 |
| `registry/core.py` | 节点身份和过滤规则 |
| `registry/static/` | 管理界面 |
| `registry/tests/` | API、核心规则和部署检查 |
| `compose.yaml`、`setup.sh`、`backup.sh` | 部署、配置和备份脚本 |
| `DEPLOY.md` | 部署与旧机器迁移说明 |
| `loon-four-groups.example.conf` | Loon 配置示例 |

### 命令

| 目的 | 命令 |
| --- | --- |
| 本地运行 | 按 `DEPLOY.md` 配置后执行 `docker compose up -d --build` |
| 安装测试依赖 | `python -m pip install -r registry/requirements.txt pytest pyyaml` |
| 测试 | `python -m pytest -q registry/tests` |
| 检查格式和类型 | 没有单独命令；语法检查用 `bash -n setup.sh backup.sh`、`python -m compileall -q registry`、`node --check registry/static/app.js` |
| 校验 Compose | `docker compose config --quiet`（需准备 `.env`） |

### 不许动的地方

只改部署时，不改 `registry/static/`、`registry/app.py` 或 `registry/core.py`，不改界面、API 或订阅行为。部署调整也不改 `registry/Dockerfile`、`registry/requirements.txt` 、`registry/tests/test_app.py` 或 `registry/tests/test_core.py`。

### 提交身份

在本仓库提交前，在仓库根目录设置并核对本地身份：

```bash
git config --local user.name "keepraw"
git config --local user.email "49091395+keepraw@users.noreply.github.com"
git config --local user.useConfigOnly true
git var GIT_AUTHOR_IDENT
git var GIT_COMMITTER_IDENT
```

两条 `git var` 的姓名和邮箱都必须是 `keepraw <49091395+keepraw@users.noreply.github.com>`。提交说明一句话，不加 `Co-authored-by`。推送后用 GitHub API 核对 `author.login` 和 `committer.login` 均是 `keepraw`。

### 本项目的特殊约定

两份 README 保留各自已有的功能与使用教程，部署只链接到 `DEPLOY.md`。

## 界面设计规范

设计或修改界面前，先阅读 Keepraw 品牌理念与 Web 设计规范。使用 `design-v1.0.0` 的官方 Logo、主题和组件样式。

- 品牌理念：https://raw.githubusercontent.com/keepraw/brand/design-v1.0.0/README.md
- Web 设计规范：https://raw.githubusercontent.com/keepraw/brand/design-v1.0.0/design-system/README.md
- 本仓库的副本在 `registry/static/keepraw/`，版本记在该目录的 `VERSION`。这些文件只从 keepraw/brand 整体更新，不要在本仓库里修改。
