# TabCraft v1.0.0 测试报告

| 项目 | 内容 |
| --- | --- |
| 产品名称 | TabCraft |
| 版本 | 1.0.0（Build 1） |
| 代码版本 | `5bd872b`（tag `v1.0.0`，分支 `main`） |
| 测试日期 | 2026-12-07 |
| 测试环境 | macOS 27.2.1（26B131）· arm64 · Apple M1 Pro |
| 发布产物 | `TabCraft-1.0.0-macOS.zip`（1,517,036 字节） |
| SHA-256 | `3be7d8cfe37d6b6bc47a25792a29378368c8acf46023c089ae48c99885084394` |
| 结论 | 构建、打包、签名、安装、启动通过；交互功能需人工回归；当前签名方式不适合面向普通用户公开发行 |

## 1. 测试范围与方法

本次测试针对 v1.0.0 发布产物，执行了以下验证：

1. **构建验证**：Debug / Release 两种配置编译。
2. **产物校验**：包结构、Info.plist、代码签名、designated requirement。
3. **安装冒烟**：用发布包替换 `/Applications` 中的应用并启动。
4. **稳定性检查**：进程存活与崩溃日志。
5. **发布链路**：Git tag、GitHub Release 创建与资源上传。
6. **代码级功能核对**：对交互功能进行实现核对，但未执行自动化 UI 操作。

未执行：快捷键、面板交互、过滤规则、权限授权流程等需要真实键鼠与系统授权的端到端自动化测试。

## 2. 测试结果汇总

| 类别 | 用例数 | 通过 | 失败 | 未执行 |
| --- | --- | --- | --- | --- |
| 构建与打包 | 5 | 5 | 0 | 0 |
| 安装与启动 | 3 | 3 | 0 | 0 |
| 发布链路 | 2 | 2 | 0 | 0 |
| 交互功能 | 10 | — | — | 10 |

## 3. 构建与打包

| 编号 | 用例 | 预期 | 结果 | 证据/备注 |
| --- | --- | --- | --- | --- |
| B-01 | `xcodegen generate` | 正常生成 `TabCraft.xcodeproj` | 通过 | 无报错 |
| B-02 | Debug 构建 | `BUILD SUCCEEDED` | 通过 | `./Scripts/build.sh` |
| B-03 | Release 构建 | `BUILD SUCCEEDED` | 通过 | Release 配置，无编译错误 |
| B-04 | 签名稳定性 | designated requirement 固定为 Bundle ID | 通过 | `designated => identifier "com.guoyu.windowswitcher"` |
| B-05 | Release 包签名校验 | `codesign --verify --strict` 通过 | 通过 | 输出 `SIGNATURE_OK` |

## 4. 安装与启动

| 编号 | 用例 | 预期 | 结果 | 证据/备注 |
| --- | --- | --- | --- | --- |
| I-01 | 解压安装 | `TabCraft.app` 可拖入 `/Applications` | 通过 | zip 结构完整，含完整 `Contents` |
| I-02 | 版本信息 | 版本 1.0 / Build 1 / Bundle ID 正确 | 通过 | Info.plist 校验一致 |
| I-03 | 启动冒烟 | 进程正常驻留，无崩溃 | 通过 | 发布包启动后进程存活（PID 56162），无 TabCraft 崩溃日志 |

## 5. 发布链路

| 编号 | 用例 | 预期 | 结果 | 证据/备注 |
| --- | --- | --- | --- | --- |
| R-01 | tag 推送 | `v1.0.0` 指向 `main` 最新提交 | 通过 | 远端存在 `refs/tags/v1.0.0` |
| R-02 | Release 与附件 | 非草稿 Release，附件状态 `uploaded` | 通过 | `TabCraft v1.0.0`，附件 1,517,036 字节 |

## 6. 交互功能（待人工回归）

以下项目已完成代码实现核对，但本次未通过真实键鼠执行，不能作为通过结论。建议在发布前逐项回归：

| 编号 | 功能 | 核对要点 | 状态 |
| --- | --- | --- | --- |
| F-01 | 纵向 / 横向排列 | 面板方向、自适应尺寸、无滚动 | 未执行 |
| F-02 | 缩略图 / 仅图标 | 缩略图加载与图标模式显示 | 未执行 |
| F-03 | 按窗口 / 按应用 | 分组数量与激活目标正确 | 未执行 |
| F-04 | 显示大小小 / 中 / 大 | 图标与文字同步缩放 | 未执行 |
| F-05 | 液态玻璃 / 毛玻璃、焦点样式 | 外观切换与焦点环样式 | 未执行 |
| F-06 | 主快捷键与反向键 | 按住循环、松开激活、首次反向选中末项 | 未执行 |
| F-07 | 面板内 ⌘, | 收起面板并打开偏好设置 | 未执行 |
| F-08 | 过滤规则 | 运行中应用选择、访达选择未运行应用、去重 | 未执行 |
| F-09 | 菜单栏 | 运行/未运行切换、隐藏图标后 Dock 兜底 | 未执行 |
| F-10 | 权限与窗口识别 | 辅助功能/屏幕录制授权、设置窗口可被识别 | 未执行 |

## 7. 已知问题与风险

| 级别 | 问题 | 影响 | 建议 |
| --- | --- | --- | --- |
| 高 | 使用 ad-hoc 签名，未经过 Apple 公证 | 其他 Mac 首次打开会被 Gatekeeper 拦截，普通用户可能认为应用损坏 | 申请 Developer ID 并公证；否则在下载页明确给出「仍要打开」与 `xattr` 指引 |
| 中 | GitHub 仓库为私有 | 未登录用户无法下载 Release 附件 | 需要公开下载时改为公开仓库，或使用独立的公开 Release 仓库 |
| 中 | 无自动化测试与 UI 测试 | 交互回归依赖人工，版本迭代存在回归风险 | 补充关键逻辑单元测试与基础快捷键冒烟脚本 |
| 低 | 仅支持 macOS 26.0+ | 旧系统无法安装 | 在 Release 页面明确系统要求 |
| 低 | 屏幕录制授权后需重启 App | 首次授权后缩略图可能不显示 | 设置页已提示重启 |
| 低 | 接管系统 ⌘Tab 需重启 Dock 或重新登录 | 开关后可能短时间不生效 | 现有提示与「重启 Dock」按钮已覆盖 |
| 低 | Carbon 降级模式不支持反向切换键 | 无辅助功能权限时功能受限 | 文档说明；引导用户授予辅助功能权限 |

## 8. 结论与发布建议

1. **构建与产物质量**：Release 产物结构完整、签名可校验、安装后可正常启动，未发现崩溃，具备分发条件。
2. **功能质量**：交互功能尚未在 v1.0.0 上完成端到端回归，建议按第 6 节清单人工验证后再对外发布。
3. **分发质量**：ad-hoc 签名会让普通用户首次启动受阻，这是当前最大的发布风险；面向非技术用户发布前建议完成 Developer ID 签名与公证。
4. **可追溯性**：建议在 Release 说明中附上本报告的哈希与已知问题，便于用户自行校验安装包。

## 9. 附录：验证命令与证据

```bash
# 版本与签名
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" /Applications/TabCraft.app/Contents/Info.plist
codesign -d -r- /Applications/TabCraft.app
codesign --verify --strict /Applications/TabCraft.app

# 安装包完整性
shasum -a 256 TabCraft-1.0.0-macOS.zip
unzip -l TabCraft-1.0.0-macOS.zip

# 启动检查
pgrep -fl "Applications/TabCraft.app"
ls -t ~/Library/Logs/DiagnosticReports | grep -i tabcraft
```

- Release 页面：https://github.com/gy2207/TabCraft/releases/tag/v1.0.0
- 附件下载：https://github.com/gy2207/TabCraft/releases/download/v1.0.0/TabCraft-1.0.0-macOS.zip
