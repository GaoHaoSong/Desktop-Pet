# Desktop Pet

一个免安装、完全本地运行的 Windows 桌面宠物程序，可直接使用 Codex 风格动画图集。动画图集资源可从https://codex-pets.net/进行下载，程序支持自动行走、动作菜单、托盘控制、鼠标穿透、始终置顶和 10% 到 100% 动态缩放，并同时兼容 8×9 标准图集和 8×11 v2 图集。

## 快速开始

双击根目录的 `start-pet.cmd`。它会启动根目录中按配置名称生成的 EXE；如果 EXE 尚未生成，则使用 PowerShell 回退版本。

也可以直接运行根目录中按 `name` 生成的成品：

```text
<name>.exe
```

退出时，在系统托盘图标上点击右键并选择“退出”。程序不会写入注册表、安装服务或创建开机启动项。

## 运行环境

| 使用方式 | 所需环境 |
| --- | --- |
| 直接运行 EXE | Windows 10/11；系统自带的 .NET Framework 4.x |
| PowerShell 回退版本 | Windows PowerShell 5.1；Microsoft Edge 仅在首次转换图集时使用 |
| 从源码构建 | Windows PowerShell 5.1、Microsoft Edge、系统自带的 .NET Framework C# 编译器 |

支持 32 位和 64 位 Windows，构建目标为 AnyCPU。项目不依赖 Python、Node.js、Visual Studio、网络服务或第三方全局运行库，所有项目文件都保存在当前目录中。

## 操作说明

宠物本体：

- 按住左键拖动：移动位置。
- 双击：跳跃。
- 右键：执行挥手、跳跃、思考、等待、失败和检查动作。
- 鼠标靠近：仅 8×11 v2 图集会朝鼠标方向看。

托盘图标右键菜单：

- 显示 / 隐藏
- 自动行走
- 始终置顶
- 鼠标穿透
- 大小：10% 到 100%
- 重置位置
- 退出

启用“鼠标穿透”后，鼠标不能直接操作宠物本体，请从托盘菜单关闭该选项。

## 配置

运行配置位于 `dist/pet.config.json`，修改后重启程序生效。

| 配置项 | 说明 | 示例 |
| --- | --- | --- |
| `name` | 窗口、托盘和生成的 EXE 文件名 | `My Desktop Pet` |
| `scale` | 启动大小，范围 0.1 到 1.0 | `0.8` |
| `walkSpeed` | 自动行走速度 | `72` |
| `alwaysOnTop` | 启动时始终置顶 | `true` |
| `startWalking` | 启动时自动行走 | `true` |
| `idleMinSeconds` / `idleMaxSeconds` | 随机待机时长范围 | `3` / `7` |
| `walkMinSeconds` / `walkMaxSeconds` | 随机行走时长范围 | `4` / `9` |
| `cursorLookRadius` | 鼠标注视触发距离 | `460` |

托盘中调整的大小只影响当前运行；修改 `scale` 才会改变下次启动的默认大小。

## 图集规范

程序读取透明背景的 PNG 或 WebP 动画图集，不支持将普通头像或单张立绘直接作为宠物。

两种支持布局：

| 布局 | 原图尺寸 | 内容 | 鼠标注视 |
| --- | --- | --- | --- |
| Codex 标准 8×9 | `1536×1872` | 9 行标准动作 | 不支持 |
| Codex v2 8×11 | `1536×2288` | 9 行标准动作和 16 个方向 | 支持 |

两种布局均为 8 列，每格 `192×208`。前 9 行依次为待机、向右移动、向左移动、挥手、跳跃、失败、等待、思考和检查；未使用格子必须完全透明。

## 更换宠物

### 重新嵌入 EXE

1. 用新 WebP 覆盖根目录的 `spritesheet.webp`。
2. 双击根目录的 `build.cmd`。
3. 脚本会强制重新转换并校验图集，从第一帧生成文件图标，然后按 `dist/pet.config.json` 的 `name` 在根目录生成 EXE。

重建时会自动关闭当前项目中正在运行的 EXE，不会影响其他目录里的副本。

### 临时覆盖

将合格的 `1536×2288` PNG 命名为 `spritesheet.png` 并放到 `dist/`。EXE 会优先使用它；删除该文件后恢复使用内嵌图集。8×9 WebP 请使用上面的重新嵌入流程，转换器会保留原比例并补透明画布，不会拉伸角色。

## 构建与验证

项目只保留一个构建入口。每次构建都会重新读取根目录的 `spritesheet.webp`，不会复用上一次生成的 PNG：

```text
build.cmd
```

手动执行开发脚本：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Force
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\validate-pet.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-exe.ps1
```

运行自检：

```powershell
$exeName = (Get-Content .\dist\active-exe-name.txt -Raw -Encoding UTF8).Trim()
Start-Process (Join-Path . $exeName) -ArgumentList --self-test -Wait
powershell -NoProfile -ExecutionPolicy Bypass -File .\dist\pet.ps1 -SelfTest
```

构建脚本直接使用 Windows 自带的 `csc.exe` 和 WPF 程序集。WebP 会通过本机 Microsoft Edge 转换为 `assets/generated/spritesheet.png`，第一帧会生成 `assets/generated/pet.ico` 并嵌入 EXE；这些文件和浏览器临时文件均为可再生文件，不应提交到版本库。需要保存校验报告时，可向 `validate-pet.ps1` 传入 `-ReportPath`。

## 项目结构

```text
.
|-- .gitattributes                 Git 文本换行与二进制文件规则
|-- .gitignore                     忽略生成物、日志和临时文件
|-- README.md                      使用、配置、构建和发布说明
|-- LICENSE                        源代码 MIT License
|-- CONTRIBUTING.md                贡献流程与代码修改要求
|-- SECURITY.md                    漏洞报告方式与安全边界
|-- ASSET_LICENSE.md               宠物图集的独立版权说明
|-- build.cmd                      唯一构建入口：转换、校验、生成图标和 EXE
|-- start-pet.cmd                  启动当前构建出的 EXE；缺失时启动回退版本
|-- spritesheet.webp               便于直接替换的原始宠物图集
|-- <name>.exe                     按配置名称生成的独立成品（生成文件）
|-- assets/
|   `-- generated/                 构建缓存目录（生成目录，不提交）
|       |-- spritesheet.png        WebP 转换后的 1536×2288 PNG
|       `-- pet.ico                从第一帧生成的多尺寸真彩色图标
|-- dist/
|   |-- pet.config.json            名称、大小、速度与默认行为配置
|   |-- locale.zh-CN.json          PowerShell 回退版本的中文菜单文本
|   |-- pet.ps1                    无 EXE 时可运行的 PowerShell 回退程序
|   |-- start-pet.vbs              隐藏 PowerShell 控制台窗口的启动器
|   `-- active-exe-name.txt        当前 EXE 文件名（构建生成，不提交）
|-- scripts/
|   |-- setup.ps1                  调用 Edge 将 WebP 转换为透明 PNG
|   |-- validate-pet.ps1           校验尺寸、透明格和 8×9/8×11 布局
|   |-- create-icon.ps1            生成多尺寸 PNG 压缩 ICO，保持原始颜色
|   `-- build-exe.ps1              嵌入图集、配置和图标并调用 csc.exe
|-- src/
|   `-- CodexDesktopPet.cs         WPF/C# 主程序源码
`-- tools/
    `-- convert-atlas.html         Edge 无头模式使用的本地图集转换页面
```

其中标记为“生成”的文件可以随时删除；再次运行 `build.cmd` 会重新创建。发布给普通用户时只需要根目录的 `<name>.exe`，其他文件仅用于配置覆盖、源码开发和重新构建。

## 开源协作

- 代码许可：见 [LICENSE](LICENSE)。
- 贡献代码：见 [CONTRIBUTING.md](CONTRIBUTING.md)。
- 安全问题：见 [SECURITY.md](SECURITY.md)。
- 图集与角色版权：见 [ASSET_LICENSE.md](ASSET_LICENSE.md)。

提交源码时不要包含 `assets/generated/`、根目录 EXE、构建日志、Crashpad 或临时校验报告。根目录 `.gitignore` 已覆盖这些文件。

## 发布建议

源码仓库建议提交 `src/`、`scripts/`、`tools/`、配置模板和文档；构建出的 `<name>.exe` 可放在 GitHub Releases 中供普通用户下载。单独复制 EXE 也能运行，因为默认图集和构建时的配置都已嵌入其中；EXE 同目录或项目 `dist/` 中的 `pet.config.json` 仍可覆盖内嵌配置。

发布前建议完成以下检查：

1. 确认 `spritesheet.webp` 的来源和再分发许可。
2. 更新 `dist/pet.config.json` 中的名称与默认行为。
3. 运行 `build.cmd` 并确认图集校验通过。
4. 运行 EXE 和 PowerShell 回退版本自检。
5. 将源码提交到仓库，将生成的 EXE 上传到 Releases。

代码采用 MIT License，详见 [LICENSE](LICENSE)。宠物图集属于独立美术素材，许可边界见 [ASSET_LICENSE.md](ASSET_LICENSE.md)。

## 常见问题

**转换时出现 QQBrowser、Crashpad 或 Renderer 提示怎么办？**

这些通常是 Edge 无头模式的诊断信息。只要后续显示图集校验通过并成功生成 EXE，就不影响结果。

**提示图集格子为空或不透明怎么办？**

确认尺寸、每行帧数、透明通道和空白格符合上面的图集规范。普通图片不能通过简单改名变成动画图集。

**找不到宠物怎么办？**

右键托盘图标选择“显示 / 隐藏”或“重置位置”。

**如何彻底清理？**

先从托盘菜单退出，然后删除整个项目文件夹即可。程序不会在项目目录之外留下运行环境。
