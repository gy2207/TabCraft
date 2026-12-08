# TabCraft

TabCraft 是一款面向 macOS 14+ 的原生级窗口切换器。它补足了系统 ⌘Tab 的不足：可以纵向排列、按窗口而不是按应用切换、显示窗口缩略图，并提供液态玻璃外观与完整的自定义快捷键。

![TabCraft 图标](Resources/AppIcon.icns)

## 功能与特点

### 排列与显示

- **纵向 / 横向**：纵向列表适合浏览多个窗口；横向缩略图或图标条适合快速横向扫视。
- **缩略图 / 仅图标**：缩略图模式实时截取窗口画面；仅图标模式更轻量，只显示应用图标与窗口标题。
- **按窗口 / 按应用**：按窗口时每个窗口独立一项；按应用时每个应用只出现一次，激活其最前面的窗口。
- **自适应尺寸**：面板宽高随窗口数量自动伸缩，超出屏幕时在视图内等比缩小，不出现滚动条。
- **显示大小「小 / 中 / 大」**：统一控制图标、缩略图与文字尺寸。
- **最近使用排序**：记录应用使用顺序（MRU），最近用过的窗口优先出现；也可按应用名称排序。

### 外观

- **液态玻璃 / 毛玻璃**：macOS 26 上使用 `NSGlassEffectView`，macOS 14–15 自动回退到 `NSVisualEffectView`。
- **色调**：无、海蓝、薄紫、石墨。
- **焦点样式**：浅色玻璃与颜色更深的深色玻璃，适配桌面背景。
- **圆角可调**：横向图标条使用大圆角椭圆矩形造型。
- **菜单栏图标**：与应用图标同母题（圆角方框 + 上下双箭头），自动适配深浅色菜单栏。

### 快捷键

- **主快捷键**：默认 `⌥Tab`，可录制为任意「修饰键 + 按键」组合。
- **反向切换键**：默认 `` ` ``，沿用主快捷键的修饰键。`⌘Tab` 向下切，`⌘`` 向上切；按键本身可自定义。
- **按住循环**：按住修饰键连按主键/反向键循环选择，松开修饰键立即激活选中项。
- **面板内操作**：`Esc` 取消，`Return` 激活，`↑/↓/←/→` 移动选择，`⌘,` 直接打开偏好设置。
- **接管系统 ⌘Tab**：可选择关闭 macOS 自带的 ⌘Tab，由 TabCraft 完全接管（需要重启 Dock 或重新登录）。

### 菜单栏

- 菜单栏图标可点击菜单快速查看并切换「运行中 / 未运行」状态。
- 可在设置中关闭菜单栏图标；关闭后自动显示 Dock 图标作为入口，点击 Dock 图标即可重新打开偏好设置。

### 过滤规则

- 忽略指定应用，支持从**正在运行的应用**中选择，也支持通过**访达选择尚未运行的应用**（可多选）。
- 规则保存应用名称与 Bundle ID，列表中显示真实应用图标。
- 可分别控制是否显示最小化窗口、已隐藏应用的窗口、其它 Space 的窗口。
- TabCraft 自己的偏好设置窗口也能被切换器识别，不会出现在窗口列表之外的异常位置。

## 系统要求

- macOS 14.0 及以上
- Apple 芯片或 Intel 芯片（分别提供 arm64 / x86_64 安装包）
- 辅助功能权限：读取窗口信息并激活窗口
- 屏幕录制权限：生成窗口缩略图

> 首次运行会提示授权；在「系统设置 → 隐私与安全性」中为 TabCraft 打开对应权限后，建议重启 App。屏幕录制权限修改后必须重启 App 才生效。

## 下载安装

从 [GitHub Releases](https://github.com/gy2207/TabCraft/releases) 按芯片下载对应安装包，解压后将 `TabCraft.app` 拖入「应用程序」：

- Apple 芯片：`TabCraft-<版本>-macOS-arm64.zip`
- Intel 芯片：`TabCraft-<版本>-macOS-x86_64.zip`

应用内「检查更新」会自动选择与当前芯片匹配的安装包。

本项目使用 ad-hoc 签名，未经过 Apple 公证。首次打开如被系统拦截，请到「系统设置 → 隐私与安全性」点击「仍要打开」；也可以在终端移除隔离标记后再打开：

```bash
xattr -dr com.apple.quarantine /Applications/TabCraft.app
```

## 测试

```bash
xcodebuild -project TabCraft.xcodeproj -scheme TabCraft \
  -destination 'platform=macOS' test
```

单元测试覆盖应用兼容层的窗口能力分类、隐藏辅助窗口判定、同名幽灵窗口合并与激活策略选择。

## 构建

项目使用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 管理工程文件：

```bash
brew install xcodegen
./Scripts/build.sh
```

发布双架构安装包：

```bash
./Scripts/package.sh
```

脚本会在 `dist/` 下生成 `TabCraft-<版本>-macOS-arm64.zip` 与 `TabCraft-<版本>-macOS-x86_64.zip`，并校验各自架构与签名。

构建产物位于 `build/TabCraft.app`。脚本会使用稳定的 designated requirement 重新签名，重新编译不会导致已授予的系统权限失效。

安装到「应用程序」：

```bash
ditto build/TabCraft.app /Applications/TabCraft.app
open /Applications/TabCraft.app
```

## 技术实现

| 模块 | 说明 |
| --- | --- |
| UI | SwiftUI + AppKit，`NSPanel` 承载切换器，`NSVisualEffectView` / `NSGlassEffectView` 实现玻璃材质 |
| 窗口枚举 | ScreenCaptureKit 枚举窗口（含其它 Space），Accessibility API 补全标题与窗口控制 |
| 窗口操作 | AXUIElement 激活、最小化、关闭窗口，必要时提升窗口层级 |
| 快捷键 | CGEventTap 全局热键，按住修饰键的会话式交互；无辅助功能权限时降级为 Carbon 热键 |
| 缩略图 | ScreenCaptureKit 按需截取窗口画面并缓存 |
| 设置 | `UserDefaults` 持久化，设置变更实时通知各模块 |

## 项目结构

```text
Sources/
  App/       应用入口、菜单栏、主菜单、菜单栏图标绘制
  Capture/   ScreenCaptureKit 缩略图服务
  Core/      设置存储、窗口枚举、窗口操作、MRU、系统快捷键接管
  Hotkeys/   CGEventTap 监听与快捷键录制视图
  UI/        切换器面板、SwiftUI 界面、偏好设置
Resources/   应用图标（AppIcon.icns）
Scripts/     构建脚本
Support/     Info.plist
project.yml  XcodeGen 工程定义
```

## 签名与权限说明

开发版使用 ad-hoc 签名。默认情况下 ad-hoc 签名只绑定 cdhash，每次重新编译都会让系统把 App 视为新程序，导致辅助功能/屏幕录制权限失效。构建脚本会将 designated requirement 固定为 Bundle ID，因此本项目的重新编译不会丢失授权。

如果系统设置中残留旧条目导致始终显示「未授权」，请移除旧条目后重新添加当前 `TabCraft.app`，并重启 App。
