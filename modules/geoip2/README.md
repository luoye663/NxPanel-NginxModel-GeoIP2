# GeoIP2 构建目标

本模块使用上游 GeoIP2 3.4，动态符号为 `ngx_http_geoip2_module`。发布步骤见[仓库说明](../../README.md)。

在 [`publish-targets.json`](../../publish-targets.json) 为每套运行时写一条配方：

| 目标 | `builder` | 镜像和要固定的输入 |
| --- | --- | --- |
| 宿主机 Nginx/OpenResty | `host` | 对应发行版基础镜像的摘要、上游软件包 `package_version` 和源码 `runtime_sha256` |
| Alpine Nginx/OpenResty | `alpine` | 含目标 Nginx/OpenResty 二进制的现有镜像摘要、与该二进制对应的 `runtime_sha256` |

当前配方均为 `amd64`，各目标进入同一个 Release。宿主机目标使用运行时官方软件包，包版本和指纹以 `publish-targets.json` 为准。

| 配方的构建环境 | 清单系统键 | 运行时 |
| --- | --- | --- |
| Debian 13 | `debian:13` | Nginx |
| Ubuntu 22.04 | `ubuntu:22.04` | OpenResty |
| Ubuntu 24.04 | `ubuntu:24.04` | Nginx、OpenResty |
| Rocky Linux 9.8 | `rocky:9` | Nginx、OpenResty |
| Alpine 3.21 | `alpine:3.21` | Nginx |

上表是固定的构建环境，不是安装条件。Debian 13 不提供 OpenResty 构建配方，因为上游没有原生 `trixie` 软件源。

## 声明安装范围

给构建配方添加 `compatibility`，由打包工具写入签名清单。下面是一个点区间，可独立调整上下界，或新增规则让同一个 `.so` 覆盖其他已验证的环境：

```json
{
  "os_id": "alpine",
  "arch": "amd64",
  "runtime": "nginx",
  "os_version": { "min": "3.21.3", "max": "3.21.3" },
  "runtime_version": { "min": "1.27.5", "max": "1.27.5" }
}
```

- 区间两端都包含，按数字分段比较（`3.10` 大于 `3.9`）；系统使用原始 `VERSION_ID`，例如 `3.21.4` 不会裁剪为 `3.21`。初始规则只声明固定构建环境对应的版本，不推定其他版本的 ABI 兼容性。
- 声明了规则时，不再以配方的 `binary_sha256` 拦截安装，也不会因为本机与构建指纹一致而绕过范围。未声明规则的产物维持原有精确匹配。构建阶段仍核对固定镜像、包版本和摘要，确保产物可追溯。
- CI 默认在构建配方对应的运行时上验收。扩大范围时，可为配方设置 `verify_images`（包含 `image` 和 `binary` 的对象数组），用带运行时及依赖的摘要固定镜像替换默认验证环境，测过代表版本后再发布。若不同 `.so` 同时命中范围，Agent 不猜测选哪一个。

安装脚本以 root 运行，先试载并检查配置，再平滑重载；缺少 `libmaxminddb` 时只使用已有系统软件源。同一份 `.so` 如果被运行时拒绝，不会写入线上配置；请为该 ABI 构建另一份 `.so`。验收会实测安装、查询和卸载。支持范围匹配的发布工具完成固定后，调整范围不再需要修改 NxPanel。
