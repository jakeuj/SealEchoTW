# SealEchoTW｜台服聖印回音提示

《魔獸世界：永恆》懲戒聖騎士插件。點出「解印之怒」後，戰鬥中會在角色下方顯示命令聖印、正義聖印與各自的快捷鍵。圖示右上角會顯示各自的回音層數。

開戰時若沒有聖印，也沒有上一場留下的 3 層命令回音要消耗，插件會先亮命令。走省魔打法時，即使換了怪，只要正義聖印還在，提示就會等正義回音達到門檻再亮命令。

1. 命令回音疊到 3 層，正義聖印亮起。
2. 手動切成正義聖印，等正義回音達到設定門檻，命令聖印才會亮起。預設為 1 層，可提高到 2 或 3 層來減少切印次數。
3. 手動切回命令聖印，繼續疊層。

插件使用遊戲原生的增益顯示元件，不需要另外設定技能監控。把兩個聖印各自拖到暴雪快捷列上並綁鍵，插件就會顯示對應鍵位。

在「選項 → 插件 → 台服聖印回音提示」可選擇切印高亮樣式。預設亮青外框，另有桃紅外框、圖示上方的亮白提示條和金色光暈。選擇會依角色儲存。

| 指令 | 功能 |
| --- | --- |
| `/sealecho preview` | 依序預覽正義亮燈、命令亮燈、關閉預覽。開戰時會退出預覽。 |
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

從 repo 根目錄執行 `lua tests/combat.test.lua`。測試涵蓋高亮樣式、層數顯示、回切門檻和跨戰鬥提示。

## 發布新版本

更新 `SealEchoTW.toc` 的版本號並推送變更後，將同版本的 Git tag 推到 `origin`，讓 CurseForge 打包。以下指令以 `1.0.3` 為例。

```sh
git tag -a 1.0.3 -m "SealEchoTW 1.0.3"
git push origin 1.0.3
```

一般分支推送可先更新原始碼。正式版的 tag 請使用 `1.0.3` 這類版本號。`.pkgmeta` 會將插件包在 `SealEchoTW` 資料夾並排除測試檔。

## 授權

保留所有權利，與 CurseForge 專案設定一致。
