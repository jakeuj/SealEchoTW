# SealEchoTW 維護

- 使用台灣繁體中文。先看 [README](README.md) 的安裝、設定與測試方式。
- 修改 HUD、天賦啟停或設定時，依 [測試](README.md#測試) 用 Lua 5.1 執行回歸測試。查遊戲內 API 或客戶端相容性時，讀 [永恆插件開發](https://github.com/jakeuj/wow-forever-professions/blob/main/.agents/skills/wow-forever/references/addon-development.md)。
- 封裝或發佈 CurseForge 版本時，載入全域 `curseforge-publish`，依 [發布新版本](README.md#發布新版本) 核對專案、`.toc`、`.pkgmeta` 和 tag。
