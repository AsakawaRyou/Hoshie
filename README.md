<div align="center">
  <h1 align="center">
    <img src="./assets/images/hoshie.png" width="200">
    <br/>
    Hoshie
  </h1>
</div>

<div align="center">

简体中文 | [繁體中文](./README.zh-TW.md) | [English](./README.en.md) | [日本語](./README.ja.md)

基于 Flutter 开发的一款面向约稿人的个人约稿管理应用。**支持 Android 端和 Windows 端。**

</div>

## 主要功能

- 约稿管理与进度追踪
- 角色与画师管理
- 多币种付款及汇率换算（汇率数据来自 [Frankfurter API](https://frankfurter.dev/)，仅供参考）
- 约稿日历与事件提醒
- 支出统计与分析
- 自定义标签及高级筛选
- 本地数据备份与恢复
- 个性化外观（支持 Material Design 3 与极简黑白主题）
- Android 端支持添加桌面小组件
- 支持 WebDAV 与 S3 云同步
- 多语言支持（简体中文 / 繁體中文 / English / 日本語）
- **开源无广告**

## 支持平台

- Android 
- Windows (x64)

## 使用方法

### 安装

- Android：下载 [Release](https://github.com/AsakawaRyou/Hoshie/releases/latest) 中的 APK 包并安装。
- Windows：下载 [Release](https://github.com/AsakawaRyou/Hoshie/releases/latest) 中的 Portable ZIP 压缩包并完整解压，解压后运行 `hoshie.exe`。

### 更新

- Android：建议先导出备份，下载新版 APK 并安装更新。
- Windows：建议先导出备份，下载新版 Portable ZIP 压缩包，完全退出 Hoshie ，将新版 ZIP 解压并覆盖原程序目录。（如选择将数据保存在程序所在目录，**请务必保留 `HoshieData` 文件夹**）

## 注意事项

- 应用数据保存在本地，如需在多台设备上使用，可配置 WebDAV 或 S3 云同步。

- 检查更新和查询汇率时，应用会分别访问 GitHub API 和 Frankfurter API。

- 如果开启了云同步，**请勿**在多台设备上同时做编辑、新增等操作，否则可能会**导致数据冲突**！

- 建议定期导出备份，更新、卸载应用前请**务必备份数据**。

- 由较新版本导出的备份文件可能**无法**导入到较旧版本中。


## 许可证

Hoshie 的源代码依据 [GPL-3.0 license](./LICENSE) 发布。

本项目所使用的第三方组件、图标及其他第三方资源均遵循其各自的许可证或授权条款。

Hoshie 的应用图标、Logo 不属于上述开源许可证的授权范围，**未经许可，不得将应用图标、Logo 用于其他应用、产品或服务，也不得擅自复制、修改、再分发或用于商业用途。**

