# Changelog

项目的重要变更记录。

## [0.1.0] - 2026-08-28

### Added

- 在托盘右键菜单中加入“开机启动”选项。
- 使用当前用户的 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 管理启动项，不需要管理员权限。
- 启动项使用当前 EXE 的完整路径，并在设置失败时恢复菜单勾选状态。

### Documentation

- 更新 README，补充开机启动行为、路径变更处理和无须重启的验证方法。
