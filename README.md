# NxPanel GeoIP2 模块仓库

本仓库的 Actions 只打包、签名并发布 GeoIP2 源码和安装／卸载脚本，不编译或上传 `.so`。所有正式 `.so` 由 NxPanel 模块构建服务按目标运行时编译、试载、签名和交付。

| 路径 | 用途 | 提交到 Git？ |
| --- | --- | --- |
| `modules/geoip2/` | 安装／卸载脚本源码及仅用于联调的编译脚本 | 是 |
| `build-inputs.json` | 上游源码摘要和本地联调用的构建输入 | 是 |
| `.work/bundle/` | 待签名的纯源码候选包 | 否 |
| `.work/local-host/` | 仅供 `module_dev` 联调的二进制候选包 | 否 |

## 发布

在默认分支运行 **Publish GeoIP2 source release**，填写尚未使用的正式版本 tag（如 `v3.4.1`）。签名任务核验候选摘要、仓库、tag 和根签授权，再发布 `module-release.json`、`module-release.sig.json`、源码归档及安装／卸载脚本。`candidate.json` 只保留在 Actions 产物中。

不要覆盖资产或重用 tag。历史预编译 Release 无需删除，但构建服务不再同步。首次发布还需在 NxPanel 主仓库登记此仓库和模块公钥。

<details>
<summary>首次配置 Actions</summary>

在可信的 NxPanel 源码根目录生成此模块独用的密钥：

```sh
umask 077
go run ./cmd/nxpanel-update-package -keygen "$HOME/nxpanel-geoip2-release-key" -key-id geoip2-1
```

| 配置位置 | 名称 | 填什么 |
| --- | --- | --- |
| Actions 仓库变量 | `NXPANEL_ROOT_PUBLIC_KEY` | NxPanel 的根 `trust.pub` 完整一行；模块的 `trust.pub` 填入根签清单的对应 `modules[].keys`。 |
| `module-release-signing` 环境 Secret | `NXPANEL_MODULE_RELEASE_SIGNING_KEYS` | 模块 `signing.key` 的完整一行，用于签发 Release。 |

粘贴文件里的 `key-id:BASE64`，不填文件名或路径。`module-release-signing` 只允许默认分支，且要求审批。不要提交私钥，也不需要 NxPanel 根私钥。

工具版本固定在 `.github/nxpanel-tools.sha`，不用配 Actions 变量。首次切换时，先合入 NxPanel 主仓库的纯源码发布工具，再把此文件更新为 GitHub 上可检出的、已审核的完整提交 SHA。旧 pin 不支持根签源码发布；更新 pin 并发布根签授权后才能运行工作流。

</details>

## 环境变量配置

1. 将模块公钥提交给 NxPanel 根的维护者；授权清单发布后，模块签名任务会从 NxPanel 主仓库读取并验签。
2. 在本仓库 Actions Variables 配置 `NXPANEL_ROOT_PUBLIC_KEY`；在受审批的 `module-release-signing` 环境配置 `NXPANEL_MODULE_RELEASE_SIGNING_KEYS`，后者须与清单中授权的模块公钥配对。已有配对密钥不必重新生成。
3. 保存后运行 **Publish GeoIP2 source release**。

## 本地打包与联调

生成不签名、不上传的纯源码候选包需要 Bash、`jq` 和 NxPanel `go.mod` 所需的 Go 版本。在本仓库根目录运行：

```sh
bash prepare-release.sh /path/to/nxpanel owner/repo v3.4.0 source
```

重复打包时使用新的 `MODULE_WORK_DIR`，避免混用旧文件。

只为本机已安装的官方运行时生成联调候选包时，在测试 VM 中使用 Docker 构建：

```sh
MODULE_NGINX_BIN=/usr/local/openresty/nginx/sbin/nginx \
  bash prepare-release.sh /path/to/nxpanel owner/repo v3.4.0 local-host
```

没有匹配的本地测试配方时，通过 `MODULE_RUNTIME_SHA256` 提供已核验的运行时源码归档摘要。需要向构建容器传递代理时，设置 `MODULE_BUILD_USE_PROXY=1`。默认产物 `.work/local-host/bundle/` 只能按 NxPanel [本地联调指南](https://github.com/luoye663/NxPanel/blob/main/docs/function/nginx-modules.md#本地联调)转为 `module_dev` 测试源，不能正式签发。
