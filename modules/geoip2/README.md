# GeoIP2 源码与联调

本模块使用上游 GeoIP2 3.4，动态符号为 `ngx_http_geoip2_module`。正式发布只包含经校验的纯源码归档（`geoip2-source-<sha256>.tar.gz`），不再包含远程安装/卸载脚本；运行库依赖（`libmaxminddb`）通过构建服务签名目录声明式下发，由 NxPanel Agent 原生执行安装与回滚。参见[仓库发布说明](../../README.md#发布新版本)。

`build-host.sh`、`build-alpine.sh` 和 `build-inputs.json` 内的运行时配方仅用于本地联调，不会生成正式产物。联调方法见 [NxPanel 本地联调指南](https://github.com/luoye663/NxPanel/blob/main/docs/function/nginx-modules.md#本地快速联调零-github30-秒启动)。
