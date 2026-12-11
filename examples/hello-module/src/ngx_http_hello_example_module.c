/*
 * NxPanel 最小自研 Nginx HTTP 动态模块示例（hello-example）
 *
 * 演示要点：
 * 1. 零第三方库依赖：只使用 Nginx 核心头文件，无需在 module-definitions.json 中声明 runtime_deps。
 * 2. 模块导出符号：底部的 ngx_module_t 变量名（ngx_http_hello_example_module）必须与
 *    config 中的 ngx_module_name 以及目录中登记的 symbol 字段完全一致。
 * 3. 配置指令：在 location 块中使用 `hello_example "自定义响应内容";` 即可生效。
 */

#include <ngx_config.h>
#include <ngx_core.h>
#include <ngx_http.h>

typedef struct {
    ngx_str_t text;
} ngx_http_hello_example_loc_conf_t;

static void *ngx_http_hello_example_create_loc_conf(ngx_conf_t *cf);
static char *ngx_http_hello_example_merge_loc_conf(ngx_conf_t *cf, void *parent, void *child);
static char *ngx_http_hello_example_set(ngx_conf_t *cf, ngx_command_t *cmd, void *conf);
static ngx_int_t ngx_http_hello_example_handler(ngx_http_request_t *r);

static ngx_command_t ngx_http_hello_example_commands[] = {
    {
        ngx_string("hello_example"),
        NGX_HTTP_LOC_CONF | NGX_CONF_TAKE1,
        ngx_http_hello_example_set,
        NGX_HTTP_LOC_CONF_OFFSET,
        offsetof(ngx_http_hello_example_loc_conf_t, text),
        NULL
    },
    ngx_null_command
};

static ngx_http_module_t ngx_http_hello_example_module_ctx = {
    NULL,                                     /* preconfiguration */
    NULL,                                     /* postconfiguration */
    NULL,                                     /* create main configuration */
    NULL,                                     /* init main configuration */
    NULL,                                     /* create server configuration */
    NULL,                                     /* merge server configuration */
    ngx_http_hello_example_create_loc_conf,   /* create location configuration */
    ngx_http_hello_example_merge_loc_conf     /* merge location configuration */
};

/*
 * 模块入口符号：构建服务会校验编译出的 objs/ngx_http_hello_example_module.so
 * 是否在 ELF 动态符号表中导出该符号。
 */
ngx_module_t ngx_http_hello_example_module = {
    NGX_MODULE_V1,
    &ngx_http_hello_example_module_ctx,
    ngx_http_hello_example_commands,
    NGX_HTTP_MODULE,
    NULL,                                     /* init master */
    NULL,                                     /* init module */
    NULL,                                     /* init process */
    NULL,                                     /* init thread */
    NULL,                                     /* exit thread */
    NULL,                                     /* exit process */
    NULL,                                     /* exit master */
    NGX_MODULE_V1_PADDING
};

static void *
ngx_http_hello_example_create_loc_conf(ngx_conf_t *cf)
{
    ngx_http_hello_example_loc_conf_t *conf;

    conf = ngx_pcalloc(cf->pool, sizeof(ngx_http_hello_example_loc_conf_t));
    if (conf == NULL) {
        return NULL;
    }

    return conf;
}

static char *
ngx_http_hello_example_merge_loc_conf(ngx_conf_t *cf, void *parent, void *child)
{
    ngx_http_hello_example_loc_conf_t *prev = parent;
    ngx_http_hello_example_loc_conf_t *conf = child;

    ngx_conf_merge_str_value(conf->text, prev->text, "Hello from NxPanel module!\n");

    return NGX_CONF_OK;
}

static char *
ngx_http_hello_example_set(ngx_conf_t *cf, ngx_command_t *cmd, void *conf)
{
    char                    *rv;
    ngx_http_core_loc_conf_t *clcf;

    rv = ngx_conf_set_str_slot(cf, cmd, conf);
    if (rv != NGX_CONF_OK) {
        return rv;
    }

    clcf = ngx_http_conf_get_module_loc_conf(cf, ngx_http_core_module);
    clcf->handler = ngx_http_hello_example_handler;

    return NGX_CONF_OK;
}

static ngx_int_t
ngx_http_hello_example_handler(ngx_http_request_t *r)
{
    ngx_int_t                           rc;
    ngx_buf_t                          *b;
    ngx_chain_t                         out;
    ngx_http_hello_example_loc_conf_t  *lcf;

    if (!(r->method & (NGX_HTTP_GET | NGX_HTTP_HEAD))) {
        return NGX_HTTP_NOT_ALLOWED;
    }

    rc = ngx_http_discard_request_body(r);
    if (rc != NGX_OK) {
        return rc;
    }

    lcf = ngx_http_get_module_loc_conf(r, ngx_http_hello_example_module);

    r->headers_out.status = NGX_HTTP_OK;
    r->headers_out.content_type_len = sizeof("text/plain; charset=utf-8") - 1;
    ngx_str_set(&r->headers_out.content_type, "text/plain; charset=utf-8");
    r->headers_out.content_type_lowcase = NULL;
    r->headers_out.content_length_n = lcf->text.len;

    if (lcf->text.len == 0) {
        r->header_only = 1;
    }

    rc = ngx_http_send_header(r);
    if (rc == NGX_ERROR || rc > NGX_OK || r->header_only) {
        return rc;
    }

    b = ngx_calloc_buf(r->pool);
    if (b == NULL) {
        return NGX_HTTP_INTERNAL_SERVER_ERROR;
    }

    b->pos = lcf->text.data;
    b->last = lcf->text.data + lcf->text.len;
    b->memory = 1;
    b->last_buf = (r == r->main) ? 1 : 0;
    b->last_in_chain = 1;

    out.buf = b;
    out.next = NULL;

    return ngx_http_output_filter(r, &out);
}
