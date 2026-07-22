# 贡献指南

感谢参与 Codex Desktop Pet。提交修改前，请先阅读 README 中的运行环境、图集规范和项目结构。

## 开发准备

- Windows 10 或 Windows 11
- Windows PowerShell 5.1
- Microsoft Edge
- 系统自带的 .NET Framework 4.x 与 C# 编译器

项目不需要安装 Visual Studio、Python 或 Node.js。

## 建议流程

1. Fork 仓库并创建独立分支。
2. 修改源码、脚本、配置或文档。
3. 双击 `build.cmd`，完成图集转换、校验和 EXE 构建。
4. 运行 EXE 自检与 PowerShell 回退版本自检。
5. 提交范围清晰的 Pull Request，并说明行为变化与验证结果。

```powershell
$exeName = (Get-Content .\dist\active-exe-name.txt -Raw -Encoding UTF8).Trim()
Start-Process (Join-Path . $exeName) -ArgumentList --self-test -Wait
powershell -NoProfile -ExecutionPolicy Bypass -File .\dist\pet.ps1 -SelfTest
```

## 修改要求

- 保持 Windows PowerShell 5.1 兼容，不使用 PowerShell 7 专属语法。
- 不引入项目目录外的运行依赖、注册表写入、服务或开机启动项。
- 保持 8×9 与 8×11 图集兼容。
- 修改菜单或运行行为时，同步维护 C# 主程序与 PowerShell 回退版本。
- 修改文件路径、配置项或构建流程时，同步更新 README。
- 不提交 `assets/generated/`、根目录 EXE、日志、Crashpad 或校验临时报告。

## 美术资源

提交宠物图集前必须确认拥有复制和再分发权限。第三方影视、动漫、游戏角色或来源不明的素材不应作为项目默认资源提交。具体边界见 `ASSET_LICENSE.md`。
