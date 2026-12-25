# Hoshie

[简体中文](./README.md) | 繁體中文 | [English](./README.en.md) | [日本語](./README.ja.md)

基於 Flutter 開發的一款面向委託人的個人委託管理應用程式。

目前僅支援 Android 端，後續更新計畫支援 Windows 端。

## 主要功能

- 委託管理與進度追蹤
- 角色與畫師管理
- 多幣別付款及匯率換算（匯率資料來自 [Frankfurter API](https://frankfurter.dev/)，匯率資料僅供參考）
- 委託行事曆與事件提醒
- 支出統計與分析
- 自訂標籤及進階篩選
- 本機資料備份與還原
- 個人化外觀
- 支援 WebDAV 與 S3 雲端同步
- 多語系支援（简体中文 / 繁體中文 / English / 日本語）

## 目前支援平台

- Android

## 使用方法

- 下載 [Release](https://github.com/AsakawaRyou/Hoshie/releases/latest) 中的軟體套件並安裝

## 注意事項

應用程式資料儲存於本機，多裝置使用可設定 WebDAV 與 S3 雲端同步。

如果開啟了雲端同步，**請勿**在多台裝置上同時進行編輯、新增等操作，否則可能會**導致資料衝突**！

建議定期匯出備份，更新、解除安裝應用程式前請**務必備份資料**。

在高版本匯出的備份檔案，可能**無法**在低版本中匯入。