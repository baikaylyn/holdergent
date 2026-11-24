# HolderGent

macOS 工作空间抽屉：把常用 App、文件夹和文件收进一个随时拉出的面板。单文件 Objective-C，无第三方依赖。

```bash
./build.sh     # 编译 build/HolderGent.app
./install.sh   # 安装到 /Applications 并注册开机自启
```

- 系统要求：macOS 13+
- 源码：`Sources/HolderGent.m`
- 图标生成：`tools/make_icon.py`（PIL）→ `assets/HolderGent.icns`

> 本项目文档已冻结：进度、构建与踩坑以 `~/Desktop/0-全项目进度与构建汇总.md` 为准。
> 公开产品页：<https://github.com/baikaylyn/holdergent-showcase>
