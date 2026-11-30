# 原生标题栏布局原型

独立验证 NSTitlebarAccessoryViewController 的标题栏附件布局与侧栏显隐。原型不加载网站、不使用正式账号或主应用偏好，标识为 `app.doutube.mac.prototypes.titlebar`。

从项目根目录执行：

```bash
bash Prototypes/CompactTitlebar/build.sh
open .build/titlebar-probe/CompactTitlebarProbe.app
```

窗口提供尺寸切换和侧栏收起／展开操作。运行时在原型应用旁输出 metrics.json，仅包含该原型的窗口控件几何信息；构建产物与测量结果不纳入 Git。

生产实现见 [Appearance.swift](../../Sources/Frame/Appearance.swift) 和 [ContentView.swift](../../Sources/Frame/ContentView.swift)。
