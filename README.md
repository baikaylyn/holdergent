<p align="center">
  <img src="assets/AppIcon-1024.png" width="120" alt="HolderGent 图标">
</p>

<h1 align="center">HolderGent</h1>

<p align="center">macOS 工作空间抽屉：把常用 App、文件夹和文件收进一个随时拉出的面板。</p>

<p>
  <img alt="platform" src="https://img.shields.io/badge/platform-macOS%2013%2B-lightgrey">
  <img alt="version" src="https://img.shields.io/badge/version-1.14.0-blue">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-brightgreen">
</p>

> 单文件 Objective-C，无第三方依赖，不联网。

---

## 它解决什么问题

桌面上堆满图标、常用文件散落在十几个文件夹里、每次都要先开 Finder 再一层层点进去——这些都不是窗口管理的问题，而是「入口」的问题。

HolderGent 在屏幕左下角放一枚小角标，点一下（或把鼠标滑进角落）就从角落浮出一个面板。面板里是你自己分的类：工作文档、常用 App、正在做的项目，各自指向一个真实文件夹，内容跟着磁盘实时变。

**和台前调度（Stage Manager）的区别**

| | 台前调度 | HolderGent |
|---|---|---|
| 管什么 | 窗口分组与切换 | 常用 App / 文件 / 文件夹的入口 |
| 怎么用 | 整套工作场景一起换 | 从任意 App 里瞬间拉出，不打断当前窗口 |
| 内容来源 | 你打开过的窗口 | 你自己绑定的文件夹，实时跟随磁盘变化 |
| 是否改变窗口行为 | 是 | 否，只做收纳与快速访问 |

两者不冲突，可以同时开。台前调度适合「一整套任务切换」，HolderGent 适合「随手拿一个文件」。

## 界面

从屏幕左下角的角标浮出的抽屉，顶部是分类页签，下面是该分类的内容网格，图标随窗口宽度自适应。

![HolderGent 抽屉](screenshots/drawer.png)

> 实机截图（只截取面板本身，不含桌面）。这个分类里放的是本系列的 6 个 App：ClearGent、HolderGent、MonitorGent、TockGent、UcGent、WorkGent。

## 功能

**呼出**
- 左侧抽屉把手与左下角 L 形角标是两个独立元素，菜单「呼出与把手」里各有开关
- 左侧把手：贴屏幕左缘中部的竖向药丸，点一下开合抽屉；按住向右拖时抽屉 1:1 跟手拉出（松手按甩动速度与过半吸附，已打开时向左一拖即可推回）
- 每块屏幕物理左下角各一枚 L 形角标，贴边 8pt 粗，可 ⌥ 拖动缩放（0.7–1.8 倍）
- 左下角呼出方式二选一：**点击 L 角标**（默认）或 **鼠标滑入左下角触发角**（停留 0.18s 生效）
- 命中后从角落缩放浮现，面板出现时 L 形角标自动淡出（左侧把手保持可见）；按住 `⌃` 可让面板保持常驻
- 状态栏菜单按「呼出 / 工作空间 / 内容 / 面板 / 呼出与把手 / 更多」分组，设置项收进子菜单

**分类与内容**
- 分类可绑定现有文件夹，内容实时跟随磁盘变化（新建 / 删除 App 立刻刷新）
- 「应用程序」为纯目录驱动，不再依赖快照；⌘R 手动刷新当前分类
- 分类可增删，也可以直接拿一个文件夹当标签；页签支持滚轮 / 双指滑动切换
- 面板内可直接浏览子目录，不必跳出到 Finder

**条目**
- 拖入：文件、文件夹、App 都可以拖进分类；拖出：从面板拖到桌面或其他 App
- 搜索框按名称实时过滤（`⌘F` 聚焦）；方向键移动选中、回车打开、`⌫` 移除选中、Esc 收起
- 排序：手动拖拽换位，或按名称 / 日期 / 类型 / 大小 / 最近使用排列；常用条目可置顶
- 网格 / 列表视图一键切换，列表每行一条、图标居左；条目可隐藏，需要时在「管理隐藏条目」里恢复
- 运行中的 App 显示指示点；失效条目置灰标记「已丢失」，可一键清理；重复条目也可一键清理
- 菜单栏可导出 / 导入 JSON 配置备份，换机器不丢分类与条目
- 右键可「拷贝文件」（到访达 ⌘V 粘贴）或拷贝路径；图标下显示类型 / 大小副标题
- 条目与分类页签的右键菜单是自绘深色卡片：带图标、悬停强调条与头部信息（名称 / 路径），危险操作暖红提示、快捷键等右侧小字展示
- 底部详情栏随选中条目显示类型、大小、修改时间与路径
- 常用条目可绑定全局组合键，按下直达打开；同键互斥、与呼出热键互不占用
- 空格或右键「快速预览」调出系统 QuickLook 浮层，方向键在条目间翻页
- 图标滑轨、四边拖拽调整面板尺寸，多屏各自记忆位置

## 下载

到 [Releases](https://github.com/baikaylyn/holdergent/releases/latest) 下 `HolderGent-1.14.0.dmg`，打开后把 App 拖进「应用程序」。首次打开会被 Gatekeeper 拦一下：右键点 App →「打开」，或到「系统设置 → 隐私与安全性」里点「仍要打开」。

## 构建与安装

```bash
./build.sh        # 编译 build/HolderGent.app
./install.sh      # 安装到 /Applications 并注册开机自启
```

- 源码：`Sources/`（按控制器 / 视图 / 存储 / 事件拆分的多个 Objective-C 文件）
- 图标：以 `/Applications/HolderGent.app` 的真机 `.icns` 为唯一基准（白底九宫格，左上青绿 `#12A79E` + 中间橙 `#F08A24`；2026-12-14 校准，`assets/AppIcon-1024.png` / `assets/HolderGent.icns` 与真机逐字节一致）。`tools/make_icon.py` 是早期 PIL 绘制脚本，不再作为图标来源
- 当前版本 **1.14.0（build 29）**，开机自启由 LaunchAgent 托管
- 签名：ad-hoc（`codesign -s -`）。首次打开可能被 Gatekeeper 拦截，右键「打开」即可

## 目录

```
Sources/           控制器 / 视图 / 存储 / 事件等 Objective-C 实现
assets/            图标 PNG / icns
tools/             图标生成脚本
build/             编译产物与 DMG（不入库）
install.sh         安装到 /Applications
```

## 已知限制

- 呼出用的「滑入角落」需要在系统设置里授予辅助功能权限；只用点击角标则不需要
- 未做 Apple 公证，首次打开会被 Gatekeeper 拦截一次
- 面板只负责入口，不搬移原始文件——移动或重命名源文件 / 文件夹后，对应条目会标记「已丢失」并置灰，可在排序菜单或分类右键里一键清理；目录型分类重新绑定即可恢复

## 许可

[MIT](LICENSE)。可以自由使用、修改、分发，包括商用；保留版权声明即可。

## 反馈

- Bug / 建议：GitHub Issues
- 作者：[@baikaylyn](https://github.com/baikaylyn)
