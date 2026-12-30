<div align="center">
  <h1 align="center">
    <img src="./assets/images/hoshie.png" width="200">
    <br/>
    Hoshie
  </h1>
</div>

<div align="center">

[简体中文](./README.md) | 繁體中文 | [English](./README.en.md) | [日本語](./README.ja.md)

Hoshie 是一款以 Flutter 開發、專為委託人設計的個人委託管理應用程式。**支援 Android 與 Windows。**

</div>

## 主要功能

- 委託管理與進度追蹤
- 角色與畫師管理
- 多幣別付款及匯率換算（匯率資料來自 [Frankfurter API](https://frankfurter.dev/)，僅供參考）
- 委託行事曆與事件提醒
- 支出統計與分析
- 自訂標籤及進階篩選
- 本機資料備份與還原
- 個人化外觀（支援 Material Design 3 與極簡黑白主題）
- Android 版支援在主畫面新增小工具
- 支援 WebDAV 與 S3 雲端同步
- 多語系支援（简体中文 / 繁體中文 / English / 日本語）
- **開放原始碼，無廣告**

## 支援平台

- Android
- Windows (x64)

## 使用方法

### 安裝

- **Android**：從 [Release](https://github.com/AsakawaRyou/Hoshie/releases/latest) 下載 APK 檔案並安裝。
- **Windows**：從 [Release](https://github.com/AsakawaRyou/Hoshie/releases/latest) 下載 Portable 版 ZIP 壓縮檔，完整解壓縮後執行 `hoshie.exe`。

### 更新

- **Android**：建議先匯出備份，再下載新版 APK 檔案並安裝更新。
- **Windows**：建議先匯出備份，再下載新版的 Portable ZIP 壓縮檔。完全結束 Hoshie 後，將新版 ZIP 壓縮檔解壓縮並覆蓋原程式目錄。（若您選擇將資料儲存在程式所在的資料夾，**請務必保留 `HoshieData` 資料夾**）

## 注意事項

- 應用程式資料儲存於本機，如需在多台裝置上使用，可設定 WebDAV 或 S3 雲端同步。

- 檢查更新和查詢匯率時，應用程式會分別連線至 GitHub API 和 Frankfurter API。

- 如果開啟了雲端同步，**請勿**在多台裝置上同時進行編輯、新增等操作，否則可能會**導致資料衝突**！

- 建議定期匯出備份，更新、解除安裝應用程式前請**務必備份資料**。

- 由較新版本匯出的備份檔案，可能**無法**匯入至較舊版本。

## 授權

Hoshie 的原始碼依據 [GPL-3.0 license](./LICENSE) 發布。

本專案所使用的第三方元件、圖示及其他第三方資源均遵循其各自的授權或授權條款。

Hoshie 的應用程式圖示與 Logo 不在上述開放原始碼授權條款的適用範圍內。**未經許可，不得將應用程式圖示或 Logo 用於其他應用程式、產品或服務，也不得擅自複製、修改、再散布或用於商業用途。**
