# Cansays — 磁力搜索与在线播放平台

> **Find it. Stream it.** 一套代码同时覆盖 **Android / iOS / H5** 的磁力种子搜索、下载与视频在线播放应用。

- 前端：**Flutter 3.47 / Dart 3.13**（Material 3，响应式桌面 / 平板 / 手机布局，9 种语言）
- 后端：**FastAPI + SQLAlchemy 2 + MySQL 8**
- 采集：**自研 Python 3 DHT 爬虫**（Mainline DHT / BEP 5 / BEP 51 + BEP 9 元数据下载）
- 播放：**HTTP Range 流式播放**，自动选择 `libtorrent`（Linux 生产推荐）或纯 Python 原生引擎（零二进制依赖）
- 部署：**Docker Compose + Nginx**（MySQL / API / 独立爬虫容器 / H5 站点）

---

## 1. 功能总览

| 模块 | 能力 |
| --- | --- |
| 用户体系 | 邮箱注册、6 位邮箱验证码（注册 / 免密登录 / 重置密码）、密码登录、JWT（30 天）、修改昵称与密码、发送频率限制、错误次数限制 |
| 磁力搜索 | 多关键词 AND 搜索、40 位 info_hash 精确查询、8 大分类筛选、7 种排序、分页加载、分类计数、实时统计 |
| 资源详情 | 文件列表、视频 / 音频文件单独播放、Tracker 列表、简介、magnet 一键复制 / 调起外部客户端、`.torrent` 下载、**真实文件一步下载**（后端按需从节点拉取分片并以附件形式回传） |
| 收藏与历史 | 登录后收藏 / 取消收藏、收藏列表；浏览 / 复制磁力 / 下载 / 播放历史与分类筛选、清空历史 |
| 自动爬取 | DHT 节点加入公网、响应 `get_peers` / `announce_peer` / `sample_infohashes`、主动 `sample_infohashes` 采样、迭代 `get_peers` 找 peer、BEP 9 下载 metadata、SHA-1 校验、自动分类入库、每日与实时统计心跳 |
| 在线播放 | `prepare` 预缓冲 + HTTP Range（`206 Partial Content`）、拖动 seek、首尾分片优先、磁盘分片缓存与淘汰、并发会话限制、空闲回收、状态轮询 |
| 多语言 | English、简体中文、繁體中文、日本語、한국어、Français、Deutsch、Español、हिन्दी（界面 241 个文案键全量翻译；内置 Noto 开源字体，离线也不会出现方块字） |
| 体验 | 浅色 / 深色 / 跟随系统主题、桌面顶栏 + 移动端底部导航、响应式卡片网格、骨架屏、空/错状态、自定义播放器控件、可访问性语义树 |

> 本地 MySQL 中已预置 **14 条演示目录条目 + 1 条可真实播放的演示短片**（`source=demo/sample`，演示条目会在界面显示「演示」标签，避免与真实爬取数据混淆）。

---

## 2. 目录结构

```
E:\outsea\cansays
├── backend/                     # FastAPI 后端
│   ├── app/
│   │   ├── main.py              # 应用入口 / lifespan / CORS / 健康检查
│   │   ├── core/                # 配置、数据库、安全、依赖、错误、时间工具
│   │   ├── models/              # users / torrents / favorites / history / crawler
│   │   ├── schemas/             # Pydantic 请求与响应模型
│   │   ├── api/                 # auth / torrents / stream 路由
│   │   ├── services/            # 邮箱、目录、入库、爬虫编排、流媒体引擎
│   │   ├── crawler/             # bencode / parser / BEP9 metadata / DHT 节点 / runner
│   │   ├── scripts/             # 演示数据、演示短片种子、本地做种器
│   │   └── ...
│   ├── tests/                   # 15 个 pytest 测试（认证、搜索、DHT、BEP9、Range 播放）
│   ├── demo_assets/             # 720p 演示短片 sample_reel.mp4 与其 torrent / meta
│   ├── scripts/                 # generate_sample_reel.py（生成演示短片的脚本）
│   ├── run.py                   # 启动器（兼容嵌入式/隔离模式 Python，解决找不到 app 模块）
│   ├── Dockerfile
│   ├── requirements.txt / requirements-dev.txt
│   └── .env / .env.example
├── frontend/                    # Flutter 跨端应用（Android / iOS / Web）
│   ├── lib/
│   │   ├── main.dart / app.dart
│   │   ├── core/                # API 客户端、状态、路由、主题、模型、格式化
│   │   ├── l10n/                # 9 语言翻译与本地化代理
│   │   ├── pages/               # 发现、详情、播放器、登录、注册、找回密码、收藏、历史、我的
│   │   └── widgets/             # 品牌 Logo、卡片、顶栏、认证布局等
│   ├── assets/fonts/            # Noto 开源字体子集（含 OFL 许可证）
│   ├── web/                     # 自定义启动屏、PWA manifest、图标
│   ├── build/web/               # 已构建的同源 H5 产物（Docker 直接使用）
│   └── scripts/generate_icons.py
├── deploy/
│   ├── nginx.conf               # H5 静态站点 + API/流媒体反向代理
│   └── web.Dockerfile
├── docker-compose.yml           # mysql + api + crawler + web
├── sql/schema.sql               # 数据库结构（8 张表）
├── scripts/serve_web.py         # 本地预览服务器（SPA 回退 + API 代理）
├── simdht_worker.py             # 原始参考脚本（保留未改动）
└── README.md
```

---

## 3. 本地开发与运行

### 3.1 后端

环境要求：Python 3.11+（推荐 3.12 / 3.13）、MySQL 8（数据库 `cansays`，默认账号 `xiaozp / a123456`）。

```bash
cd backend
python -m venv .venv
# Windows: .venv\Scripts\activate    macOS/Linux: source .venv/bin/activate
pip install -r requirements.txt

cp .env.example .env      # 已存在则按需修改 JWT_SECRET_KEY / SMTP / 数据库地址
python run.py seed-demo     # 可选：写入 14 条演示目录
python run.py seed-sample   # 可选：注册演示短片 torrent（用于真实播放测试）

# 启动 API（默认 .env 中 CRAWLER_ENABLED=true，会同时启动内嵌 DHT 爬虫）
python run.py api --host 0.0.0.0 --port 8000
# 或使用标准 Python 环境：uvicorn app.main:app --host 0.0.0.0 --port 8000
```

> **找不到 `app` 模块怎么办？** 若运行 `python -m app.scripts.xxx` 报错 `No module named 'app'`，通常是当前 `python` 为 Windows 嵌入式发行版（存在 `python3xx._pth`，隔离模式不会把当前目录加入 `sys.path`），或全局 `PYTHONPATH` 被其它项目占用（如 `E:\cms\backend`）。此时请直接使用 `backend/run.py` 启动器（内部已把 `backend` 目录加入 `sys.path`，对本机 `E:\python\python.exe` 3.12 实测可用）：
>
> ```bat
> cd E:\outsea\cansays\backend
> python run.py local-seeder
> python run.py api --port 8000
> python run.py crawler
> ```

- Swagger 文档：`http://127.0.0.1:8000/api/docs`
- 健康检查：`http://127.0.0.1:8000/health`
- 表结构会在启动时自动补齐（`Base.metadata.create_all`），也可手动执行 `sql/schema.sql`。
- `.env` 默认使用项目指定的 QQ 邮箱 SMTP（SSL 465，`cansays@qq.com`），已实测可登录并发送验证码。
- 本地调试若不想发真实邮件，可设置 `EMAIL_DELIVERY_MODE=console`：验证码会打印到后端日志，并在注册/登录接口返回 `dev_code`，前端会显示黄色「开发模式验证码」提示条。

**本地演示短片（可选，用于验证真实视频播放）**

```bash
cd backend
# 终端 A：启动本地做种器（读取 demo_assets/sample_meta.json，监听 127.0.0.1:6899）
python run.py local-seeder

# 终端 B：后端指向本地做种器（PowerShell 用 $env:KEY="value"；bash 如下）
CRAWLER_ENABLED=false EMAIL_DELIVERY_MODE=console STREAM_EXTRA_PEERS=127.0.0.1:6899 \
  python run.py api --host 127.0.0.1 --port 8000
```

打开首页第一条 **Cansays Sample Reel (2026) 720p.mp4**，点击「在线播放」即可播放（HTTP Range 流式读取本地做种器分片）。不启动做种器时，其它演示条目因没有真实 swarm 节点，播放会按超时逻辑给出清晰提示与「重试 / 复制磁力 / 打开磁力」操作。

### 3.2 前端（H5 / Android / iOS）

环境要求：Flutter 3.47+（Dart 3.13+）。首次运行先 `flutter pub get`。

```bash
cd frontend
flutter pub get

# H5 本地调试（直接请求 8000 端口的后端；后端 CORS 默认 *）
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1

# 构建同源 H5 产物（供 scripts/serve_web.py 或 Docker/Nginx 使用）
flutter build web --release --no-web-resources-cdn --dart-define=API_BASE_URL=api/v1

# 本地预览（8080：SPA 路由回退 + /api、/health 反向代理到 8000，Range 流媒体透传）
cd ..
python scripts/serve_web.py --port 8080
# 浏览器打开 http://127.0.0.1:8080
```

> 说明：`API_BASE_URL` 可为绝对地址（`http://.../api/v1`）或相对路径（`api/v1`、`/api/v1`）。Web 端相对路径按 `window.location.origin` 解析；Android 模拟器在未指定时默认 `http://10.0.2.2:8000/api/v1`，iOS 模拟器默认 `http://127.0.0.1:8000/api/v1`。Git Bash 下传递以 `/` 开头的参数会被 MSYS 自动转换路径，建议写成 `api/v1`（不带前导斜杠）。

**Android / iOS 打包**

```bash
# Android APK（真机/模拟器请将 API 地址替换为可访问的 HTTPS 域名或局域网地址）
flutter build apk --release --dart-define=API_BASE_URL=https://your-domain.com/api/v1
# iOS（需在 macOS + Xcode 环境）
flutter build ipa --release --dart-define=API_BASE_URL=https://your-domain.com/api/v1
```

- Android 已配置 `INTERNET`、`ACCESS_NETWORK_STATE` 权限、`usesCleartextTraffic=true`（方便局域网 HTTP 调试）、应用名 `Cansays` 与全套启动图标。
- iOS 已配置显示名 `Cansays`、`NSAllowsLocalNetworking`（方便本地 HTTP 调试）与全套 AppIcon。
- 视频播放使用官方 `video_player`（Web 端为 HTML5 `<video>`，Android 为 ExoPlayer，iOS 为 AVPlayer）。

---

## 4. Docker Compose 部署到 Linux 服务器

```bash
# 1. 准备后端环境变量（容器内数据库主机名由 compose 覆盖为 mysql）
cp backend/.env.example backend/.env
#    编辑 backend/.env：务必更换 JWT_SECRET_KEY、SMTP 授权码；SMTP 可按需保留
#    compose 已内置 MySQL 默认账号 xiaozp/a123456 与端口 80/8000/6881，可在命令前用环境变量覆盖

# 2. 构建 H5 产物（必须在构建 web 镜像前执行；产物为同源 /api/v1）
cd frontend
flutter build web --release --no-web-resources-cdn --dart-define=API_BASE_URL=api/v1
cd ..

# 3. 构建并启动全部服务
docker compose up -d --build
docker compose ps
docker compose logs -f api crawler
```

启动后的容器：

| 服务 | 说明 | 端口 |
| --- | --- | --- |
| `mysql` | MySQL 8，首次启动自动导入 `sql/schema.sql`，数据持久化到 `mysql_data` | 仅内网 |
| `api` | FastAPI（`CRAWLER_ENABLED=false`），流媒体缓存卷 `stream_cache` | `127.0.0.1:8000`（文档/健康检查） |
| `crawler` | 独立 DHT 爬虫进程 `python -m app.crawler.runner` | `6881/udp`（需公网可达，安全组放行 UDP 6881） |
| `web` | Nginx + Flutter H5，反代 `/api/` 与 `/health` | `${WEB_PORT:-80}` |

- 正式环境请在 `web` 前再加一层 HTTPS（云负载均衡 / Certbot / Caddy 反代到 80），并把 `backend/.env` 中的 `CORS_ORIGINS` 改为实际域名。
- 修改表结构或首次初始化失败时：`docker compose down -v` 会清空数据卷（慎用）。
- `docker compose build` 使用了 `env_file: ./backend/.env`，因此部署前必须存在该文件。
- 若服务器无法拉取 Docker Hub，可配置镜像加速器；`python:3.12-slim` 下 `libtorrent==2.1.3` 提供 manylinux x86_64/aarch64 轮子，无需编译。

---

## 5. 配置项（backend/.env）

| 变量 | 默认值 / 说明 |
| --- | --- |
| `DATABASE_URL` | `mysql+pymysql://xiaozp:a123456@127.0.0.1:3306/cansays?charset=utf8mb4` |
| `JWT_SECRET_KEY` | 生产必须替换为 `openssl rand -hex 32` |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | 43200（30 天） |
| `SMTP_SERVER/PORT/USERNAME/PASSWORD` | `smtp.qq.com:465`，`cansays@qq.com`，授权码见 `.env` |
| `EMAIL_DELIVERY_MODE` | `smtp`（真实发送）/ `console`（本地调试，日志与接口返回验证码） |
| `CRAWLER_ENABLED` | 是否随 API 启动内嵌爬虫；Docker 中 API 容器强制 false，由独立 `crawler` 服务运行 |
| `CRAWLER_BIND_PORT` | 6881/UDP |
| `CRAWLER_METADATA_WORKERS` | 元数据下载并发数，默认 10 |
| `CRAWLER_MAX_NODES` | 路由表节点上限，默认 200 |
| `STREAM_ENGINE` | `auto`（Linux 优先 libtorrent，其余原生）/ `libtorrent` / `native` / `disabled` |
| `STREAM_MAX_CONCURRENT` | 最大同时播放会话数，默认 4 |
| `STREAM_PIECE_WAIT_TIMEOUT` | 等待首片超时（秒），默认 45 |
| `STREAM_CACHE_LIMIT_MB` | 单会话分片磁盘缓存上限，默认 1024 |
| `STREAM_MAX_FILE_SIZE_MB` | 单文件可播放大小上限，默认 16384（16 GB） |
| `STREAM_EXTRA_PEERS` | 逗号分隔 `host:port`，调试/本地演示时直连指定 peer |
| `SEED_DEMO_DATA` | API 启动时是否自动写入演示目录（默认 false） |

> 注意：任务说明中数据库名为 `cansays`（实际本地 MySQL 实例确认库名 `cansays`，初始为空库）。后端首次启动会自动建表，同时提供 `sql/schema.sql`；`backend/.env` 已按实际环境配置。

---

## 6. 数据库结构（8 张表）

| 表 | 用途 |
| --- | --- |
| `users` | 用户（邮箱唯一、bcrypt 密码哈希、昵称、语言、验证状态、最近登录） |
| `email_verifications` | 邮箱验证码（HMAC 哈希存储、用途 register/login/reset、过期、尝试次数、已使用时间） |
| `torrents` | 磁力元数据（info_hash、名称、分类、大小、视频标记与主文件索引、LONGBLOB 原始 info / .torrent、Tracker、统计、来源） |
| `torrent_files` | 种子内文件列表（file_index 与 torrent 内顺序一致，供 Range 播放映射） |
| `favorites` | 用户收藏（联合主键） |
| `user_history` | 用户行为（view / magnet / download / play，唯一约束 + 时间刷新） |
| `crawler_stats` | 爬虫按日聚合统计 |
| `crawler_status` | 爬虫实时心跳（单行 id=1，API 读取并在心跳超过 30 秒时显示离线） |

---

## 7. 爬虫与元数据采集

- **DHT 节点**：`app/crawler/dht.py`，UDP 加入 `router.bittorrent.com`、`router.utorrent.com`、`dht.transmissionbt.com`、`dht.libtorrent.org`。
- 持续向路由表节点发送 `find_node` 与 `sample_infohashes`（BEP 51）收集 info_hash；同时响应入站 `get_peers` / `announce_peer` / `find_node` / `ping` / `sample_infohashes`，保持在其他节点路由表中的活跃度。
- 发现新 hash 后，会执行最多 24 次查询的迭代 `get_peers` 查找 peer；只有拿到 peer 地址的 hash 才进入 BEP 9 元数据抓取（避免把带宽浪费在死种上）。
- **BEP 9**：`app/crawler/metadata.py` 完成 TCP 握手（扩展位）、扩展握手、16 KiB 分片 ut_metadata 请求 / 校验；`allow_private=False` 拒绝私网 peer（SSRF 防护），并在写入数据库前再次校验 `SHA1(info_bytes) == info_hash`。
- **解析与分类**：`app/crawler/parser.py` 支持 `name.utf-8` / `path.utf-8` / GBK / Big5 回退、单文件与多文件、创建时间、comment、publisher、announce-list；按扩展名映射 video / audio / image / software / game / document / archive / other，并选取最大视频文件作为默认播放文件。
- **入库与统计**：worker 写入 `torrents` + `torrent_files`，每日计数与心跳写入 `crawler_stats` / `crawler_status`；`GET /api/v1/crawler/status`、`/stats` 实时展示。
- **实测**：本机 10 秒内加入约 200 个 DHT 节点并观测 60+ 新 hash；随后成功抓取并入库了真实种子的元数据。
- **合规提示**：爬虫只采集公网 DHT 公开元数据，不下载、不托管、不分发文件内容；部署者应遵守所在地区法律，提供侵权投诉渠道并配合下架。

---

## 8. 流媒体播放设计

### 8.1 接口

```
GET  /api/v1/stream/{info_hash}/{file_index}            Range 流式响应（200 / 206 / 416）
GET  /api/v1/stream/{info_hash}/{file_index}/status     会话状态：state/progress/peers/rate...
POST /api/v1/stream/{info_hash}/{file_index}/prepare    启动/复用会话并等待首片就绪（offset 可选）
```

- 视频请求支持单区间 `Range: bytes=start-end`、`bytes=start-`、`bytes=-suffix`；非法范围返回 `416` 与 `Content-Range: bytes */total`。
- 前端播放器先 `prepare` 预缓冲（显示连接节点 / 进度 / 缓存百分比），首片就绪后再挂载 `<video>`，避免播放器黑屏等待 45 秒；超时返回 `504 STREAM_TIMEOUT`，前端展示明确失败页与重试 / 复制磁力 / 打开磁力。
- 仅在请求时下载目标视频文件覆盖的 piece，按需顺序拉取、SHA-1 校验、写入分片缓存；支持拖动 seek（重设分片优先级）。

### 8.2 两套引擎

| 引擎 | 适用环境 | 特点 |
| --- | --- | --- |
| `libtorrent`（可选） | Linux / Docker | DHT、UDP/HTTP Tracker、uTP、加密、PEX 完整能力；`auto` 模式在 Linux 且可导入时自动启用 |
| `native`（纯 Python） | 全平台，Windows 实际测试通过 | 无二进制依赖；HTTP/UDP Tracker 发现 + `STREAM_EXTRA_PEERS`；peer wire 协议（握手、bitfield、choke/unchoke、16 KiB block 流水线、分片哈希校验）、LRU 分片缓存、Range seek、自动预取窗口、空闲回收；已通过本地做种器完成真实播放端到端测试 |

> 当前 Windows 开发机的 `libtorrent 2.1.3` 轮子在 `lt.session()` 构造时崩溃，因此本地自动使用 `native`；Docker/Linux 推荐 `auto`，若需强制原生引擎可设置 `STREAM_ENGINE=native`。

### 8.3 浏览器格式说明

HTML5 `<video>` 原生支持 **MP4（H.264/AAC）**、**WebM** 以及常见音频（**MP3 / M4A / AAC / FLAC / WAV / OGG**）；MKV / HEVC / AC3 等取决于浏览器与系统解码器。纯音频流会以封面式占位界面呈现（唱片机风格的播放页）。无法内嵌播放时，详情页与播放器均提供「打开磁力」交给桌面客户端（如 qBittorrent、VLC）。

---

## 9. API 摘要（前缀 `/api/v1`）

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| POST | `/auth/send-code` | 发送验证码（`purpose`: register / login / reset） |
| POST | `/auth/register` | 验证码注册并返回 Token |
| POST | `/auth/login` | 邮箱 + 密码登录 |
| POST | `/auth/login-code` | 邮箱 + 验证码免密登录 |
| POST | `/auth/reset-password` | 验证码重置密码 |
| GET/PATCH | `/auth/me` | 用户信息（含收藏 / 历史计数）/ 修改昵称、语言 |
| POST | `/auth/change-password` | 修改密码 |
| POST | `/auth/logout` | 登出（JWT 无状态，客户端丢弃 Token） |
| GET | `/torrents` | 搜索：`q, category, sort, page, page_size, video_only` |
| GET | `/torrents/{hash}` | 详情（文件、Tracker、收藏状态；浏览计数 +1） |
| GET | `/torrents/{hash}/files` | 文件列表 |
| GET | `/torrents/{hash}/torrent` | 下载 `.torrent`（下载计数 +1） |
| POST | `/torrents/{hash}/track` | 记录 magnet / download / play 行为（登录时） |
| GET/POST/DELETE | `/favorites`、`/favorites/{hash}` | 收藏列表 / 添加 / 移除（需登录） |
| GET/DELETE | `/history` | 历史列表（可按 action 筛选）/ 清空（需登录） |
| GET | `/categories`、`/stats`、`/crawler/status` | 分类计数、总览统计、爬虫心跳 |
| GET/POST | `/stream/{hash}/{file_index}`、`/status`、`/prepare` | 视频流 / 状态 / 预缓冲 |
| GET | `/download/{hash}/{file_index}`、`/download/{hash}` | 真实文件一步下载（附件响应，支持 Range 断点续传；省略文件索引时默认主视频文件，非视频取最大文件） |

统一错误格式：`{"error": {"code": "CODE_*", "message": "...", "retry_after": 60}}`，前端按 `code` 映射 9 种语言提示。

---

## 10. 测试与验证

```bash
# 后端：15 个测试全部通过（SQLite 临时库隔离，console 邮件，native 流媒体 + 假做种器）
cd backend
pytest -q

# 前端静态分析（0 error / 0 warning）与组件测试
cd frontend
flutter analyze
flutter test
```

已实际验证的关键链路：

1. QQ SMTP 登录与验证码邮件发送成功。
2. 注册 → 发送验证码 → 校验 → 登录 → 修改昵称 → 登出（Playwright 驱动 Edge + 生产 H5 构建）。
3. 搜索、分类筛选、排序切换、URL 查询参数同步。
4. 收藏 / 取消收藏、收藏列表、历史记录（SQLite 测试 + 浏览器实测）。
5. 首页 → 详情 → 在线播放：H5 `<video>` 通过 `/api/v1/stream/...`（206 Range）真实播放 12 秒演示短片（`readyState=4, paused=false, 1280×720`，桌面与 390×844 移动视口均通过）。
6. 9 种语言切换（重点检查了中文、日文、印地语字体渲染，无缺字方块）。
7. 深色 / 浅色主题切换、移动端底部导航切换。
8. 播放失败分支：无效文件索引 / 无节点超时展示错误页与重试 / 复制 / 打开磁力按钮。

---

## 11. 安全与上线检查清单

- [ ] 更换 `JWT_SECRET_KEY`、MySQL 密码、QQ 邮箱授权码；不要把 `backend/.env` 提交到版本库。
- [ ] 全站启用 HTTPS/WSS；将 `CORS_ORIGINS` 从 `*` 收紧为正式域名。
- [ ] 仅对外暴露 `web`（80/443）与 `crawler` 的 `6881/udp`；MySQL 与 API 不直接暴露公网。
- [ ] 为 Nginx 配置防火墙 / 限流；为邮件验证码接口加 WAF/网关限流（后端已有 60 秒冷却、8 次/小时、5 次错误上限）。
- [ ] 配置日志轮转、监控 `/health` 与 `crawler_status.last_heartbeat_at`。
- [ ] 建立内容投诉 / 下架机制与合规声明。

---

## 12. 已知限制与后续可扩展点

- 演示目录 14 条为**合成元数据**（带「演示」标签），无真实 swarm；`Cansays Sample Reel` 为真实可播放短片，仅在启动 `local_seeder` 或配置 `STREAM_EXTRA_PEERS` 时可播放。
- 公共种子可播放性取决于在线做种者；冷门 / 死种会超时失败，属于 BitTorrent 协议特性。
- `libtorrent` 引擎已完成封装但未在 Linux 容器内实测（本机无 Docker）；生产如遇问题可切换 `STREAM_ENGINE=native` 验证，并欢迎根据容器日志调整。
- 原生引擎当前 peer 发现以 HTTP/UDP Tracker 与 `STREAM_EXTRA_PEERS` 为主，不实现完整 DHT get_peers / uTP / 加密握手；生产推荐 Linux + libtorrent。
- 播放器「放大」为页面内沉浸式布局，不调用浏览器 Fullscreen API；可后续接入 `screenfull` / 平台全屏。
- 未包含后台管理界面（用户 / 内容管理可基于现有 API 与数据库扩展）；暂未接入推送、评论、评分与付费。
