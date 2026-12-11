# NxPanel Nginx 模块源码仓库与开发示例（GeoIP2）

本仓库同时作为：

1. **NxPanel 官方 GeoIP2 模块源码发布仓库**：默认配置即可直接打包并发布经校验的 `geoip2-source-<sha256>.tar.gz`。
2. **NxPanel Nginx 动态模块开发入门模板**：已将打包脚本、预检工具与 GitHub Release 工作流全面参数化，并内置从零编写的最小 C 模块示例，其他开发者可直接复用本仓库快速上手开发与上架。

## 核心特点

- **纯源码交付，零远程脚本**：本仓库只负责校验并打包确定性源码归档（`<module_id>-source-<sha256>.tar.gz`）。
- **按需编译与三权隔离签名**：所有正式 `.so` 由 `nginx-module-builder` 按客户机运行时指纹在隔离容器中 1:1 编译、试载、校验 ELF 导出符号并签名缓存。
- **声明式运行库依赖**：模块元信息与系统运行库依赖（`runtime_deps`）由维护者通过 `catalog_keys` 签发发布，由 `nxpanel-agent` 原生 Go 逻辑执行验签、官方源装库、试载、生效与回滚。

## 仓库结构

```text
.
├── module-definitions.json          # 模块目录登记元数据（对照填入构建服务 /admin/?tab=modules）
├── module-source.json               # 参数化源码打包配置（默认配置为 GeoIP2 上游源码）
├── prepare-release.sh               # 通用打包脚本（支持 upstream_tarball 与 local_dir 两种模式）
├── scripts/
│   └── verify-source-archive.sh     # 本地预检脚本（与 nginx-module-builder 校验规则完全对齐）
├── examples/
│   └── hello-module/                # 从零自研的最小 Nginx HTTP C 动态模块完整示例
├── docs/
│   └── module-development-guide.md  # 面向开发者的完整入门指南、规范速查与 FAQ
└── .github/workflows/
    ├── publish-source.yml           # 手动触发的通用源码 Release 发布工作流
    └── validate.yml                 # PR / Push 自动语法、元数据与打包冒烟校验
```

## 快速开始

### 场景 1：发布 GeoIP2 新版本（当前仓库默认用途）

1. 如上游版本更新，修改 [`module-source.json`](module-source.json) 中的 `upstream.url` 与 `upstream.sha256`。
2. 在 GitHub Actions 默认分支运行 **Publish module source release**，填写新的发布版本 Tag（如 `v3.4`、`3.4`、`v3.4.1`）。
3. 工作流自动下载上游源码、校验 SHA-256、生成确定性 `geoip2-source-<sha256>.tar.gz`、通过 `scripts/verify-source-archive.sh` 校验并创建 GitHub Release。
4. 登录 `nginx-module-builder` 控制台（`/admin/?tab=modules`），点击 GeoIP2 的 **「手动同步」** → **「准备发布（冻结草稿）」** → 浏览器本地或终端 `nxpanel-trust -sign-catalog` 签名 → **「验签并发布」**。

本地打包 GeoIP2 源码归档：

```sh
bash prepare-release.sh ./.work/release
```

### 场景 2：开发或接入你自己的 Nginx 模块

本仓库支持**两种模块开发模式**，开箱即用：

| 开发模式 | 适用场景 | 你需要改什么 |
| --- | --- | --- |
| **封装上游开源模块**（`upstream_tarball`） | 将 Brotli、Headers-More、GeoIP2 等成熟开源模块接入 NxPanel | 只需修改 `module-source.json` 与 `module-definitions.json`，无需改动脚本或工作流 |
| **从零自研 C 模块**（`local_dir`） | 编写自定义 Nginx HTTP / Stream 动态模块 | 参考 [`examples/hello-module/`](examples/hello-module/) 编写 `config` 与 `.c` 源码 |

立即在本地（无需网络）试跑最小自研 C 模块的打包与预检：

```sh
MODULE_SOURCE_CONFIG=examples/hello-module/module-source.json \
MODULE_DEFINITIONS=examples/hello-module/module-definitions.json \
  bash prepare-release.sh ./.work/hello-release
```

仅校验模块元数据 JSON 格式：

```sh
bash scripts/verify-source-archive.sh --definitions-only module-definitions.json
```

## 详细文档

- [NxPanel Nginx 模块开发入门指南](docs/module-development-guide.md) — 完整原理、两种开发模式演练、协议字段与归档规范速查、构建服务接入步骤与常见问题排查。
- [最小自研 C 模块示例说明](examples/hello-module/README.md) — 零依赖 HTTP 动态模块代码讲解与改造清单。
- [NxPanel 模块商店使用指南](https://github.com/luoye663/NxPanel/blob/main/docs/nginx-model/nginx-module-store-usage.md) · [NxPanel 模块发布与本地联调](https://github.com/luoye663/NxPanel/blob/main/docs/nginx-model/nginx-modules.md)
