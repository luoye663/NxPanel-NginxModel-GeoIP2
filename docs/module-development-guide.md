# NxPanel Nginx 模块开发入门指南

本指南面向希望为 NxPanel 开发自研 Nginx 动态模块，或将第三方开源 Nginx 模块接入 NxPanel 模块商店的开发者。

---

## 1. 工作原理：模块如何从源码到用户服务器

NxPanel 模块商店采用 **「纯源码仓库 → 构建服务按需隔离编译 → Agent 声明式安装」** 架构：

```mermaid
flowchart LR
    A["模块源码仓库\n(GitHub Release 纯源码归档)"] -->|"手动同步"| B["nginx-module-builder\n(/admin/ 目录草稿)"]
    B -->|"维护者本地签名发布"| C["已签名 catalog.json"]
    C -->|"用户申请构建 + 管理员审批"| D["Worker 隔离容器\n(1:1 复现编译 + nginx -t 试载)"]
    D -->|"ELF 符号校验"| E["无网 Signer\n(签名 .so 成品)"]
    E -->|"验签 + 按需装官方运行库 + 平滑重载"| F["nxpanel-agent\n(目标服务器)"]
```

对模块开发者而言，这意味着：

- **不需要自己维护各发行版（Ubuntu / Debian / Rocky / Alpine）的编译矩阵**，也不需要提前编好 `.so`。
- **不需要编写 `install.sh` / `uninstall.sh` 远程脚本**，安装、依赖补齐、配置注入、重载与回滚均由 `nxpanel-agent` 原生 Go 逻辑完成。
- **不需要持有任何 NxPanel 签名私钥**，仓库只需要按规范交付**纯源码归档**，即可被构建服务安全同步和编译。

---

## 2. 选择你的模块开发模式

`nginx-module-builder` 同步 GitHub Release 时，按以下优先级获取源码：

1. **优先下载 Release 附件**：匹配名为 `<module_id>-source-*.tar.gz` 或 `source.tar.gz` 的附件（推荐）。
2. **兜底拉取 GitHub Tag 源码包**：若 Release 不含上述附件，自动拉取 GitHub Tag 压缩包，剥离最外层目录并重新规范化打包。

因此，你可以按业务需求选择以下两种模式：

### 模式一：封装上游开源 Nginx 模块（`mode: "upstream_tarball"`）

适合将成熟社区模块（如 GeoIP2、Brotli、Headers-More 等）封装为可复现、可审计的 NxPanel 模块仓库。本仓库默认配置即为 **GeoIP2** 的完整范例。

查看根目录 [`module-source.json`](../module-source.json)：

```json
{
  "module_id": "geoip2",
  "mode": "upstream_tarball",
  "upstream": {
    "url": "https://codeload.github.com/leev/ngx_http_geoip2_module/tar.gz/refs/tags/3.4",
    "sha256": "ad72fc23348d715a330994984531fab9b3606e160483236737f9a4a6957d9452",
    "strip_components": 1,
    "subdir": ""
  },
  "local": {
    "dir": ""
  }
}
```

字段说明：

| 字段 | 说明 |
| --- | --- |
| `module_id` | 模块 ID，必须与 `module-definitions.json` 中的 `id` 一致 |
| `mode` | 固定填 `"upstream_tarball"` |
| `upstream.url` | 上游源码 `.tar.gz` 的 HTTPS 下载地址（建议固定 Tag 或 Commit，不要用浮动分支） |
| `upstream.sha256` | 上游压缩包的 64 位小写 SHA-256，打包时强制核验防篡改 |
| `upstream.strip_components` | 解压时剥离的顶层目录层数（GitHub Tag 包通常为 `1`） |
| `upstream.subdir` | 可选；若上游仓库的 Nginx `config` 文件不在根目录而在子目录（如 `nginx/module`），填相对子路径即可 |

### 模式二：从零自研 C 动态模块

适合开发自定义 Nginx HTTP / Stream 动态模块，完整代码模板见 [`examples/hello-module/`](../examples/hello-module/)。

有两种源码组织方式：

| 方式 | 仓库组织 | 特点 |
| --- | --- | --- |
| **方式 2A（推荐）**：`mode: "local_dir"` + `prepare-release.sh` | C 源码放独立子目录（如 `src/config`、`src/*.c`），通过工作流打包 Release 附件 | 文档、测试与 CI 文件不会混入源码归档，且在发布前自动跑完整预检 |
| **方式 2B（极简）**：根目录直接放 `config` + `.c` | 仓库根目录就是 Nginx addon 目录，直接发布 `vX.Y.Z` GitHub Release | 无需附件，`nginx-module-builder` 自动拉取 Tag 源码并剥离顶层目录；**但整个仓库内不能含符号链接，单文件 ≤ 8 MiB、总计 ≤ 32 MiB、文件数 < 2000** |

---

## 3. 实操演练：5 分钟上手

### 演练 A：封装一个新的上游开源模块

假设你要封装模块 `headers-more`：

1. **计算上游源码包 SHA-256**：

   ```sh
   curl -fsSL https://codeload.github.com/openresty/headers-more-nginx-module/tar.gz/refs/tags/v0.37 | sha256sum
   ```

2. **修改 `module-source.json`**：

   ```json
   {
     "module_id": "headers-more",
     "mode": "upstream_tarball",
     "upstream": {
       "url": "https://codeload.github.com/openresty/headers-more-nginx-module/tar.gz/refs/tags/v0.37",
       "sha256": "<上一步算出的64位小写sha256>",
       "strip_components": 1,
       "subdir": ""
     },
     "local": {
       "dir": ""
     }
   }
   ```

3. **修改 `module-definitions.json`**（没有第三方动态库依赖时省略 `runtime_deps`）：

   ```json
   [
     {
       "id": "headers-more",
       "name": "Headers More（HTTP）",
       "description": "灵活新增、修改或清除 HTTP 请求头与响应头。",
       "symbol": "ngx_http_headers_more_filter_module"
     }
   ]
   ```

   > 如何确认上游模块的 `symbol`？打开上游源码根目录的 `config` 文件，查找 `ngx_module_name=` 对应的值（同时也是 C 代码中 `ngx_module_t <symbol> = { ... }` 的导出变量名）。

4. **本地打包并自动预检**：

   ```sh
   bash prepare-release.sh ./.work/release
   ```

   脚本会自动下载校验上游包、打出确定性的 `headers-more-source-<sha256>.tar.gz` 与 `SHA256SUMS`，并调用 `scripts/verify-source-archive.sh` 验证所有元数据与归档规范。

### 演练 B：基于 `examples/hello-module/` 编写自研 C 模块

1. **先零网络跑通内置示例**：

   ```sh
   MODULE_SOURCE_CONFIG=examples/hello-module/module-source.json \
   MODULE_DEFINITIONS=examples/hello-module/module-definitions.json \
     bash prepare-release.sh ./.work/hello-release
   ```

   看到 `OK: hello-example-source-<sha256>.tar.gz passed NxPanel source archive validation.` 即表示打包与预检完全通过。

2. **改造成你自己的模块**：
   - 将 `examples/hello-module/src/` 复制到仓库的 `src/` 目录。
   - 编辑 `src/config`，确保 `ngx_module_name` 为你的模块符号（如 `ngx_http_my_demo_module`），且动态分支调用 `. auto/module`。
   - 编辑 `src/ngx_http_my_demo_module.c`，定义对应的 `ngx_module_t ngx_http_my_demo_module = { NGX_MODULE_V1, ... };`。
   - 更新根目录的 `module-source.json`（设置 `"mode": "local_dir"`、`"module_id": "my-demo"`、`"local": { "dir": "src" }`）与 `module-definitions.json`。
   - 执行 `bash prepare-release.sh ./.work/release` 验证通过后提交推送。

---

## 4. 协议与构建规范速查

以下所有规则均与 `nginx-module-builder`（`internal/protocol/protocol.go`、`internal/builder/worker.go`、`build-runtime.sh`）以及 `nxpanel-agent` 代码严格一致。

### 4.1 模块元数据字段规范

| 字段 | 必填 | 格式与长度限制 | 示例 |
| --- | --- | --- | --- |
| `id` | 是 | `^[a-z][a-z0-9_-]{0,39}$`（小写字母开头，最长 40 字符） | `geoip2`、`hello-example` |
| `name` | 是 | 非空 UTF-8，无首尾空白与控制字符，≤ 128 字节 | `GeoIP2（HTTP）` |
| `description` | 是 | 非空 UTF-8，无首尾空白与控制字符，≤ 768 字节 | `使用 MaxMind MMDB 查询客户端国家或地区。` |
| `symbol` | 是 | `^ngx_[a-zA-Z0-9_]{1,100}_module$`；注意 `geoip2` 与 `ngx_http_geoip2_module` 独占配对 | `ngx_http_hello_example_module` |
| `repository` | 构建服务侧填写 | `owner/repo` 或 `https://github.com/owner/repo` | `luoye663/NxPanel-NginxModel-GeoIP2` |
| Release `tag` | 发布时必填 | 严格语义化版本 `^v(0\|[1-9][0-9]*)\.(0\|[1-9][0-9]*)\.(0\|[1-9][0-9]*)$`，且不能是 Draft 或 Prerelease | `v1.0.0`、`v3.4.1` |

### 4.2 源码归档硬性约束

- **命名**：`<module_id>-source-<sha256>.tar.gz`（其中 `<sha256>` 为压缩包本身的 64 位小写 SHA-256）或 `source.tar.gz`。
- **大小与条目预算**：压缩包 ≤ `16 MiB`；解压后总大小 ≤ `64 MiB`；条目总数 ≤ `4096`；单条路径长度 ≤ `240`。
- **根目录必须有普通文件 `config`**：即解压后的顶级路径直接是 `config`（不能再多套一层子目录）。
- **条目类型限制**：**只允许普通文件与目录**，严禁符号链接（symlink）、硬链接、设备文件或 FIFO；禁止绝对路径、`.`/`..` 路径穿越与归一化后重名。
- **确定性打包**：`prepare-release.sh` 使用 `tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner` 配合 `gzip -n`，保证相同源码多次打包得到完全一致的 SHA-256。

### 4.3 动态模块编译、试载与符号校验

Worker 在隔离的只读无网容器（`--network none --read-only --cap-drop all --user 65532:65532`）中执行以下编译流程：

1. 使用目标系统 Nginx / OpenResty 主二进制自带的兼容 `configure arguments` 加上 `--add-dynamic-module=<源码目录>`。
2. 执行 `make -j2 modules`。
3. 读取固定路径产物 **`objs/<symbol>.so`**（大小须 ≤ `4 MiB`）。
4. 校验该文件为合法的 ELF 动态库（`ET_DYN`），且其 `.dynsym` 动态符号表中导出了声明的 `<symbol>`。
5. 使用最小配置执行目标运行时 `nginx -t` 试载：

   ```nginx
   load_module /inputs/asset.so;
   error_log stderr;
   pid nginx.pid;
   events {}
   http {}
   ```

6. 试载通过后交由无网 `signer` 再次校验 ELF 符号并签发。

> **关键提示**：`config` 文件在编译期必须完全离线运行，**不可在 `config` 脚本中访问外网下载依赖**，也不要向源码目录外写只读路径（临时文件只能写 `/tmp`）。

### 4.4 编译期 C 库头文件说明

`nginx-module-builder` 内置的托管 APT 运行时适配器默认已预装以下开发依赖：

- `build-essential`
- `libpcre2-dev`
- `libssl-dev`
- `zlib1g-dev`
- `libmaxminddb-dev`

如果你的模块在编译期需要额外的第三方 C 库头文件（例如 `libbrotli-dev`、`libxml2-dev` 等），纯源码仓库无法在无网编译阶段自行 `apt-get install`。你需要联系构建服务维护者将该 `-dev` 包加入适配器基础镜像，或在构建服务 `/admin/?tab=adapters` 配置包含该开发包的自定义外部适配器镜像。

### 4.5 声明式运行库依赖（`runtime_deps`）

当你的 `.so` 动态链接了系统默认未安装的共享库（例如 GeoIP2 依赖 `libmaxminddb.so`）时，可在 `module-definitions.json` 中声明 `runtime_deps`：

```json
"runtime_deps": {
  "shared_lib": "libmaxminddb.so",
  "packages": {
    "debian": ["libmaxminddb0"],
    "ubuntu": ["libmaxminddb0"],
    "rocky": ["libmaxminddb"],
    "alpine": ["libmaxminddb"]
  }
}
```

运行机制：

1. `nxpanel-agent` 安装 `.so` 前会先执行一次隔离 `nginx -t` 试载。
2. 仅当试载 `stderr` 明确报缺少 `shared_lib`（正则校验 `^[a-zA-Z0-9][a-zA-Z0-9._+-]{0,63}\.so(\.[0-9]+)*$`）时，Agent 才会按当前发行版 ID（`debian` / `ubuntu` / `rocky` / `alpine`）从系统已配置的**官方软件源**自动安装对应的运行库包（每发行版 1–4 个包名，包名须满足 `^[a-z0-9][a-z0-9+._-]{0,63}$`），随后重新试载验证。
3. **如果你的模块没有额外第三方共享库依赖**（如 `examples/hello-module` 只依赖 libc / Nginx 核心），**直接省略 `runtime_deps` 字段即可**。

---

## 5. 发布与接入 `nginx-module-builder` 全流程

### 第 1 步：发布 GitHub Release

1. 将代码推送到仓库默认分支（PR 与 Push 会自动触发 `.github/workflows/validate.yml` 完成基础校验）。
2. 在 GitHub 仓库的 **Actions → Publish module source release** 点击 **Run workflow**，填写发布版本 Tag（如 `v1.0.0`、`v3.4`、`3.4`）。
3. 等待工作流自动创建 Release 并上传 `<module_id>-source-<sha256>.tar.gz` 与 `SHA256SUMS`。

### 第 2 步：在构建服务登记并同步模块

登录 `nginx-module-builder` 运维控制台（`/admin/?tab=modules`）：

1. 点击 **「+ 新增模块」**，对照 `module-definitions.json` 填入：
   - **模块 ID**（`id`）
   - **显示名称**（`name`）
   - **Nginx 模块符号**（`symbol`）
   - **GitHub 仓库 URL 或 `owner/repo`**
   - **简介**（`description`）
   - **运行库依赖**（如无依赖则留空）
2. 保存后，在列表中点击该模块的 **「手动同步」**，确认已同步版本数量与最新 Tag 正确显示。

### 第 3 步：模式 B 本地签名并发布目录

1. 点击 **「准备发布（冻结草稿）」** 锁定目录 JSON 与递增序号。
2. 二选一完成离线/本地签名（私钥绝不上传服务器）：
   - **浏览器本地签名**：在控制台密码框粘贴 `catalog` 私钥，通过浏览器原生 Web Crypto `Ed25519` 生成单行签名。
   - **终端 CLI 签名**：复制控制台给出的 `nxpanel-trust -sign-catalog` 命令在本地终端核对并签名，将输出的单行签名粘贴回网页。
3. 点击 **「验签并发布」**，目录立即对所有接入该服务的 NxPanel 生效。

### 第 4 步：本地端到端联调（可选）

在向正式构建服务提交前，你可以拉起本地 `nginx-module-builder`（`make dev-seed` + `api` / `worker` / `signer` 三进程）搭配 `module_dev` 模式的 `nxpanel-agent` 跑通「登记模块 → 同步源码 → 申请构建 → 管理员审批 → Docker 真实编译试载 → 面板安装卸载」全流程。

详细步骤请直接参考主仓库文档：[Nginx 模块发布与本地联调](https://github.com/luoye663/NxPanel/blob/main/docs/nginx-model/nginx-modules.md#本地完整联调含真实编译审批与安装)。

---

## 6. 常见问题排查（FAQ）

| 现象 / 报错 | 原因与解决方法 |
| --- | --- |
| 同步提示「未找到包含根目录 Nginx config 的源码版本」 | 1. 确认 Release 不是 Draft/Prerelease 且 Tag 满足 `vX.Y.Z`（如 `v1.0.0`，不能带 `-beta` 或少一位版本号）；<br>2. 确认附件名满足 `<id>-source-*.tar.gz` 且解压后顶层直接包含 `config`（用 `scripts/verify-source-archive.sh` 本地自查）。 |
| 编译阶段报错找不到 `objs/<symbol>.so` 或 `built ELF does not export the declared module` | 检查三处名称是否完全一致：`module-definitions.json` 的 `symbol`、`config` 的 `ngx_module_name`、以及 C 源码里的 `ngx_module_t <symbol>` 全局变量名。 |
| 预检或同步报错 `unsafe or oversized module archive` / 包含符号链接 | 源码归档中存在 symlink/hardlink、绝对路径、`..` 或体积超出限制（压缩 16 MiB / 解压 64 MiB）。清理符号链接或通过 `prepare-release.sh` 只打包干净的 `src/` 目录。 |
| `nginx -t` 试载提示 `cannot open shared object file: libxxx.so` | 该模块动态链接了未预装的运行库。在 `module-definitions.json`（及 `/admin/?tab=modules`）补齐 `runtime_deps.shared_lib` 与各发行版的官方运行库包名。 |
| 编译报错 `fatal error: xxx.h: No such file or directory` | 目标适配器镜像未预装该编译期 `-dev` 包。需联系构建服务维护者将其加入适配器镜像，或在 `/admin/?tab=adapters` 使用预装了该开发库的外部适配器镜像。 |
| 编译报错网络不可达 | 构建容器强制 `--network none`，`config` 脚本不得联网拉取代码或依赖，所有源码须预先包含在源码归档内。 |
