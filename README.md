# SealEchoTW｜台服聖印回音提示

《魔獸世界：永恆》聖騎士插件。HUD、小地圖入口與增益監控會隨已套用配置中的「神聖之盾」或「解印之怒」啟停，切換天賦後會自動更新。聖騎士隨時可用 `/sealecho settings` 調整偏好。

## 防護模式

點出「神聖之盾」後，左側顯示當前聖印的圖示與剩餘秒數，右側顯示神聖之盾的剩餘秒數與可觸發次數。兩個天賦同時點出時，HUD 會顯示防護模式。

左鍵點左側圖示施放「憤怒聖印」，點右側圖示施放「神聖之盾」。左側點擊固定施放憤怒聖印，圖示仍會跟著實際生效的聖印更新。增益消失後會顯示施法圖示，仍可點擊補上技能。

## 懲戒模式

點出「解印之怒」後，戰鬥中會在角色下方顯示命令聖印、正義聖印與各自的快捷鍵。圖示右上角顯示各自的回音層數，生效中的聖印會在圖示左下角顯示剩餘秒數。

開戰時若沒有聖印，也沒有上一場留下的 3 層命令回音要消耗，命令聖印的圖示上方會顯示「補命令」。走省魔打法時，即使換了怪，只要正義聖印還在，提示就會等正義回音達到門檻再高亮命令圖示。

1. 命令回音疊到 3 層，正義聖印亮起。
2. 手動切成正義聖印，等正義回音達到設定門檻，命令聖印才會亮起。預設為 1 層，可提高到 2 或 3 層來減少切印次數。
3. 手動切回命令聖印，繼續疊層。

插件使用遊戲原生的增益顯示元件，不需要另外設定技能監控。懲戒模式下，把兩個聖印各自拖到暴雪快捷列上並綁鍵，插件就會顯示對應鍵位。

在「選項 → 插件 → 台服聖印回音提示」或用 `/sealecho settings` 開啟設定頁。可設定回切門檻和兩個聖印的快捷鍵文字，並在頁內預覽補命令、切正義和切回命令。切印高亮預設亮青外框，另有桃紅外框、圖示上方的亮白提示條和金色光暈。離戰時可按「移動 HUD」拖曳，或按「還原預設位置」。設定依角色儲存。

小地圖邊緣的命令聖印圖示可用左鍵開設定，懲戒模式可用右鍵快速調整回切門檻和高亮樣式。按住左鍵可沿著小地圖邊緣拖曳。可在設定頁切換「顯示小地圖圖示」，用 `/sealecho settings` 隨時開回設定。

| 指令 | 功能 |
| --- | --- |
| `/sealecho settings` | 開啟插件設定頁。 |
| `/sealecho preview` | 防護模式可在離戰時切換雙圖示預覽。懲戒模式依序預覽正義亮燈、命令亮燈、關閉預覽。開戰時會退出預覽。 |
| `/sealecho move` | 離戰時開啟拖曳，再輸入一次鎖定。位置依角色儲存。 |
| `/sealecho style` | 開啟切印高亮設定。也可加上 `cyan`、`pink`、`white` 或 `gold` 直接切換。 |
| `/sealecho stacks` | 查看正義回音的回切門檻。 |
| `/sealecho stacks 3` | 正義回音達 3 層時亮命令。可用 1、2 或 3，會立即套用並依角色儲存。 |
| `/sealecho key command Q` | 將命令下方的鍵位文字設成 `Q`。 |
| `/sealecho key righteousness ALT+Q` | 將正義下方的鍵位文字設成 `ALT+Q`。 |
| `/sealecho key righteousness auto` | 恢復自動讀取正義的快捷鍵。命令可用同樣方式設定。 |

手動指定的鍵位只影響顯示，適合使用巨集或第三方快捷列時填入你實際綁好的按鍵。

## 安裝

可從 [CurseForge](https://www.curseforge.com/wow/addons/seal-echo-tw) 下載安裝。手動安裝時，把整個 `SealEchoTW` 資料夾放進 `_forever_/Interface/AddOns`，重新啟動遊戲後在角色選單的插件清單確認「台服聖印回音提示」已啟用。
若從 GitHub 下載 ZIP，解壓後將含有 .toc 的資料夾命名為 SealEchoTW 再放入 AddOns。

## 測試

從 repo 根目錄用 Lua 5.1 執行 `lua5.1 tests/combat.test.lua`。測試涵蓋天賦切換、聖印倒數、神聖之盾剩餘次數、防護施法按鈕和懲戒回切提示。另跑 `lua5.1 tests/combat.test.lua SealEchoTW.lua saved-minimap` 驗證讀回已儲存的小地圖位置與隱藏狀態。若本機的 Lua 5.1 命令為 `lua`，可直接替換命令名稱。

## 發布新版本

Seal Echo TW 的 CurseForge Project ID 為 `1853616`，由 CurseForge 原生打包。先依全域 `curseforge-publish` 核對專案、封裝設定和驗收方式。跑完測試後，更新 `SealEchoTW.toc` 的版本號並推送變更，再從該提交建立同版本 Git tag，並推到 `origin`。 [CurseForge 專案](https://www.curseforge.com/wow/addons/seal-echo-tw) · [原生自動打包](https://support.curseforge.com/support/solutions/articles/9000197281-automatic-packaging)

```sh
version=$(awk '/^## Version:/ { print $3; exit }' SealEchoTW.toc)
test -n "$version" &&
  git tag -a "$version" -m "SealEchoTW $version" &&
  git push origin "refs/tags/$version"
```

正式版的 tag 使用 `1.0.3` 這類版號。`.pkgmeta` 將插件包在 `SealEchoTW` 資料夾，排除測試、網站與 agent 維護文件。打包後核對 ZIP 與 tag 的版號、載入順序和素材，並在 Authors 確認檔案狀態。以下是先前驗收當時的紀錄。

| 版本 | 打包驗收 |
| --- | --- |
| `1.0.2-alpha.packaging.1` | GitHub webhook 回傳 HTTP 200，產生 Forever 1.60.1 Alpha ZIP，檔案進入 `Under Review`。 [Builds](https://authors-old.curseforge.com/dashboard/builds/396484) · [Files](https://authors.curseforge.com/#/projects/1853616/files/10064008) |
| `1.0.8` | Release ZIP 包含 `Minimap.lua`，載入順序與 tag 一致，檔案由 `Processing` 轉為 `Under Review`。 [Builds](https://authors-old.curseforge.com/dashboard/builds/396673) · [Files](https://authors.curseforge.com/#/projects/1853616/files/10069333) |
| `1.0.9` | Release ZIP 的 `.toc` 先載入主程式，再載入 `Talent.lua`、`Settings.lua`、`Minimap.lua`。打包 `Completed` 時，Files 為 `Processing`。 [Builds](https://authors-old.curseforge.com/dashboard/builds/396682) · [Files](https://authors.curseforge.com/#/projects/1853616/files/10069977) |

## 授權

保留所有權利，與 CurseForge 專案設定一致。
