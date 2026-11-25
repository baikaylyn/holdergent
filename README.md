<p align="center">
  <img src="assets/AppIcon-1024.png" width="120" alt="HolderGent 图标">
</p>

# HolderGent

macOS 工作空间抽屉：把常用 App、文件夹和文件收进一个随时拉出的面板。单文件 Objective-C，无第三方依赖。

<p>
  <img alt="platform" src="https://img.shields.io/badge/platform-macOS%2013%2B-lightgrey">
  <img alt="version" src="https://img.shields.io/badge/version-1.7.0-blue">
  <img alt="bundle" src="https://img.shields.io/badge/bundle-com.wilkins.holdergent-lightgrey">
</p>

> 私有仓库：完整源码与构建脚本。公开产品页：<https://github.com/baikaylyn/holdergent-showcase>

---

## 功能

**呼出**
- 每块屏幕物理左下角各一枚 L 形角标，贴边 8pt 粗、可 ⌥ 拖动缩放（0.7–1.8 倍）
- 呼出方式二选一：**点击角标**（默认）或 **鼠标滑入左下角触发角**（停留 0.18s 生效）
- 命中后从角落缩放浮现，面板/抽屉出现时角标自动淡出

**分类与内容**
- 分类可绑定现有文件夹，内容实时跟随磁盘变化（新建/删除 App 立刻刷新）
- 「应用程序」为纯目录驱动，不再依赖快照；⌘R 手动刷新当前分类
- 分类可增删、可把文件夹当作标签
- 面板内可直接浏览子目录，不必跳出 Finder

**交互**
- 拖入：文件、文件夹、App 均可拖进分类
- 拖出：从面板拖到桌面 / 其他 App
- 图标滑轨、四边拖拽调整面板尺寸
- 深色卡片配色，多屏各自记忆位置

## 构建与安装

```bash
./build.sh        # 编译 build/HolderGent.app
./install.sh      # 安装到 /Applications 并注册开机自启
```

- 源码：`Sources/HolderGent.m`（单文件）
- 图标：`tools/make_icon.py`（PIL 几何绘制）→ `assets/HolderGent.icns`
- 当前版本 **1.7.0（build 16）**，Bundle ID `com.wilkins.holdergent`，开机自启由 LaunchAgent 托管

## 目录

```
Sources/           HolderGent.m（全部逻辑）
assets/            图标 PNG / icns
tools/             图标生成脚本
build/             编译产物与 DMG（不入库）
install.sh         安装到 /Applications
```

---

> 内部说明：进度、构建细节与踩坑记录统一维护在本机汇总文档中，不随仓库分发。
