# Hoshie

[简体中文](./README.md) | [繁體中文](./README.zh-TW.md) | English | [日本語](./README.ja.md)

A personal commission management app for commissioners, built with Flutter.

Currently only available on Android. Windows support is planned for a future update.

## Features

- Commission management and progress tracking
- Character and artist management
- Multi-currency payment and exchange rate conversion (exchange rate data provided by [Frankfurter API](https://frankfurter.dev/); rates are for reference only)
- Commission calendar and event reminders
- Expense statistics and analysis
- Custom tags and advanced filtering
- Local data backup and restore
- Personalized appearance
- WebDAV and S3 cloud sync support
- Multi-language support (Simplified Chinese / Traditional Chinese / English / Japanese)

## Supported Platforms

- Android

## How to Use

- Download the package from [Release](https://github.com/AsakawaRyou/Hoshie/releases/latest) and install it

## Notes

App data is stored locally. For use across multiple devices, you can configure WebDAV and S3 cloud sync.

If cloud sync is enabled, **do not** edit or add data on multiple devices at the same time, or **data conflicts may occur**!

We recommend exporting backups regularly, and **be sure to back up your data** before updating or uninstalling the app.

Backup files exported from a newer version may **not** be importable into an older version.