# WebKit 登录对照原型

独立验证系统默认 WKWebView 的网站行为，用于与主应用的网页适配配置对照。原型标识为 `app.doutube.mac.prototypes.webkit`，网站数据与主应用独立。

使用默认 WKWebViewConfiguration 和持久网站存储，不添加适配脚本、消息桥接、导航 delegate、User-Agent 覆盖或证书处理。提供原生窗口、地址显示与正常弹窗／网页对话框。

从项目根目录执行：

```bash
bash Prototypes/WebKitBaseline/build.sh
open dist/WebKitBaseline.app
```

产物使用 ad-hoc 开发签名，不纳入 Git。登录由使用者在官网页面完成，原型不收集账号凭据；对照结果不能单独证明 Google 内部风控的原因。
