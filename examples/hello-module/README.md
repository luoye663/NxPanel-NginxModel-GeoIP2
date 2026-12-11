# 最小自研 C 动态模块示例（`hello-example`）

本目录演示如何从零编写一个可被 `nginx-module-builder` 按需编译并由 NxPanel 声明式安装的 Nginx HTTP 动态模块。

## 目录内容

```text
examples/hello-module/
├── module-definitions.json          # 登记到 nginx-module-builder /admin/ 时的字段参考（无运行库依赖）
├── module-source.json               # 使用 local_dir 模式的打包配置
└── src/
    ├── config                       # Nginx 动态模块构建入口（打包后位于归档根目录）
    └── ngx_http_hello_example_module.c
```

## 本地打包与校验（零网络）

在仓库根目录执行：

```sh
MODULE_SOURCE_CONFIG=examples/hello-module/module-source.json \
MODULE_DEFINITIONS=examples/hello-module/module-definitions.json \
  bash prepare-release.sh ./.work/hello-release
```

执行后会在 `./.work/hello-release/` 下生成确定性的 `hello-example-source-<sha256>.tar.gz` 与 `SHA256SUMS`，并自动完成与构建服务一致的结构校验。

## 改造成你自己的模块仓库

1. 复制本仓库作为新模块仓库（或使用 GitHub Template）。
2. 将 `examples/hello-module/src/` 中的代码复制到仓库根目录的 `src/`（或者直接放在仓库根目录，详见[开发入门指南](../../docs/module-development-guide.md#两种源码组织方式)）。
3. 替换以下 4 处标识，确保完全一致：
   - `module-definitions.json` 中的 `id` 与 `symbol`
   - `module-source.json` 中的 `module_id` 与 `local.dir`（如 `"src"`）
   - `src/config` 中的 `ngx_addon_name` 与 `ngx_module_name`
   - `src/*.c` 中的 `ngx_module_t` 导出符号名
4. 推送至 GitHub，运行 Workflow **Publish module source release** 发布 `v1.0.0` 正式 Release。
5. 在 `nginx-module-builder` `/admin/?tab=modules` 按 `module-definitions.json` 登记模块、点击「手动同步」并签名发布。

## 安装后的 Nginx 配置示例

在 NxPanel 中安装并启用该模块后，可在站点配置中使用指令：

```nginx
location = /hello {
    hello_example "Hello from NxPanel!";
}
```
