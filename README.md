# NxPanel GeoIP2 模块源码仓库

本仓库只负责校验并打包 GeoIP2 纯源码归档（`geoip2-source-<sha256>.tar.gz`），**不绑定 NxPanel 主仓库的提交 Hash，不包含任何远程安装/卸载脚本，也不需要独立模块签名私钥**。

- 模块安装/卸载由 NxPanel Agent 原生声明式 Go 逻辑执行（不执行远程 root shell 脚本）。
- 模块目录、运行库依赖和源码摘要由维护者通过 `catalog_keys` 统一签发并在 `nginx-module-builder` 发布。
- 所有正式 `.so` 由 `nginx-module-builder` 按需编译、试载、签名并缓存。

## 发布新版本

1. 在默认分支运行 **Publish GeoIP2 source release**，填写新的正式版本 tag（如 `v3.4.1`）。
2. Workflow 下载上游源码、校验 `build-inputs.json` 中的 `geoip2_sha256`，生成确定性 `geoip2-source-<sha256>.tar.gz` 并创建 GitHub Release。
3. 在 `nginx-module-builder` 运维控制台（`/admin/`）点击该模块的 **「手动同步」** → **「准备发布（冻结草稿）」** → 在本地运行控制台给出的一行 `nxpanel-trust -sign-catalog` 命令 → 将输出的单行签名粘贴回网页完成发布。

## 本地打包源码归档

```sh
bash prepare-release.sh ./.work/release
```

生成产物可直接配合 `nginx-module-builder import` 离线导入本地构建服务进行联调。
