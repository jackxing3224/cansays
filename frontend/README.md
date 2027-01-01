# Cansays Flutter App

一套 Dart/Flutter 代码同时构建 **Android / iOS / Web(H5)**。

## 快速开始

```bash
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1
```

构建同源 H5（默认 `API_BASE_URL=api/v1`，配合 `scripts/serve_web.py` 或 Nginx 反向代理）：

```bash
flutter build web --release --no-web-resources-cdn --dart-define=API_BASE_URL=api/v1
```

## 目录

- `lib/core` — API 客户端、路由（go_router）、主题、状态（Provider）、数据模型、格式化
- `lib/l10n` — 9 种语言（en / zh-CN / zh-TW / ja / ko / fr / de / es / hi）共 241 个文案键
- `lib/pages` — 发现 / 详情 / 播放器 / 登录 / 注册 / 找回密码 / 收藏 / 历史 / 我的 / 404
- `lib/widgets` — 品牌标识、资源卡片、响应式导航壳、语言面板、认证布局等
- `assets/fonts` — Noto Sans CJK / Korean / Devanagari 子集（OFL 许可），确保离线多语言无豆腐块
- `scripts/generate_icons.py` — 从同一品牌图形生成 Web / Android / iOS 全套图标

## 常用命令

```bash
flutter analyze
flutter test
flutter build apk --release --dart-define=API_BASE_URL=https://your-domain.com/api/v1
flutter build ipa --release --dart-define=API_BASE_URL=https://your-domain.com/api/v1
```

> Git Bash 下传入 `/api/v1` 可能被 MSYS 转换路径，请使用不带前导斜杠的 `api/v1`。
