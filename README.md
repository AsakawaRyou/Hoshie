# Hoshie
简体中文 | [繁體中文](./README.zh-TW.md) | [English](./README.en.md) | [日本語](./README.ja.md)

基于 Flutter 开发的一款面向约稿人的个人约稿管理应用。

目前仅支持Android端，后续更新计划支持Windows端。

## 主要功能

- 约稿管理与进度追踪
- 角色与画师管理
- 多币种付款及汇率换算（汇率数据来自[Frankfurter API](https://frankfurter.dev/)，汇率数据仅供参考）
- 约稿日历与事件提醒
- 支出统计与分析
- 自定义标签及高级筛选
- 本地数据备份与恢复
- 个性化外观
- 支持WebDAV与S3云同步
- 多语言支持（简体中文 / 繁體中文 / English / 日本語）

## 目前支持平台

- Android


## 使用方法

- 下载[Release](https://github.com/AsakawaRyou/Hoshie/releases/latest)中的软件包并安装

## 注意事项

应用数据保存在本地，多设备使用可以配置WebDAV与S3云同步。

如果开启了云同步，**请勿**在多台设备上同时做编辑、新增等操作，否则可能会**导致数据冲突**！

建议定期导出备份，更新、卸载应用前请**务必备份数据**。

由较新版本导出的备份文件可能**无法**导入到较旧版本中。

