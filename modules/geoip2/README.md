# GeoIP2 源码与联调

本模块使用上游 GeoIP2 3.4，动态符号为 `ngx_http_geoip2_module`。正式发布只包含签名源码和安装／卸载脚本；运行时支持范围由模块构建服务的适配器决定。参见[仓库发布说明](../../README.md#发布)。

`build-host.sh`、`build-alpine.sh` 和 `build-inputs.json` 内的运行时配方只用于本地联调，不会生成正式产物。宿主机和 Docker 的联调方法见 [NxPanel 本地联调指南](https://github.com/luoye663/NxPanel/blob/main/docs/function/nginx-modules.md#本地联调)。
