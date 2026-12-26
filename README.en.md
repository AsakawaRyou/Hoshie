# Hoshie

[简体中文](./README.md) | [繁體中文](./README.zh-TW.md) | English | [日本語](./README.ja.md)

A personal commission management app for commissioners, built with Flutter.

Currently only available on Android. Windows support is planned for a future update.

## Features

- Commission management and progress tracking
- Character and artist management
- Multi-currency payments and exchange rate conversion (exchange rate data provided by [Frankfurter API](https://frankfurter.dev/); for reference only)
- Commission calendar and event reminders
- Expense statistics and analysis
- Custom tags and advanced filtering
- Local data backup and restore
- Customizable appearance (supports Material Design 3 and Minimal monochrome themes)
- WebDAV and S3 cloud sync support
- Multi-language support (Simplified Chinese / Traditional Chinese / English / Japanese)

## Supported Platforms

- Android

## How to Use

- Download the package from [Release](https://github.com/AsakawaRyou/Hoshie/releases/latest) and install it

## Notes

- App data is stored locally. To use across multiple devices, you can configure WebDAV and S3 cloud sync.

- If cloud sync is enabled, **do not** edit or add data on multiple devices at the same time, or **data conflicts may occur**!

- We recommend exporting backups regularly, and **be sure to back up your data** before updating or uninstalling the app.

- Backup files exported from a newer version may **not** be importable into an older version.


## License

The source code of this project is licensed under the [GPL-3.0 license](./LICENSE).

Third-party components, icons, and other third-party resources used in this project are subject to their respective licenses or terms of use.

The Hoshie app icon and logo are not covered by the open-source license for this project's source code. **Without permission, you may not use the app icon or logo in other applications, products, or services, and you may not copy, modify, redistribute, or use them for commercial purposes.**