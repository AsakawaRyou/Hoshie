<div align="center">
  <h1 align="center">
    <img src="./assets/images/hoshie.png" width="200">
    <br/>
    Hoshie
  </h1>
</div>

<div align="center">

[简体中文](./README.md) | [繁體中文](./README.zh-TW.md) | English | [日本語](./README.ja.md)

Built with Flutter, Hoshie helps you manage the artwork you commission. **Available on Android and Windows.**

</div>

## Features

- Commission management and progress tracking
- Character and artist management
- Multi-currency payments and exchange rate conversion (rates from the [Frankfurter API](https://frankfurter.dev/) are for reference only)
- Commission calendar and event reminders
- Expense statistics and analysis
- Custom tags and advanced filtering
- Local data backup and restore
- Customizable appearance (supports Material Design 3 and Minimal monochrome themes)
- Home screen widgets on Android
- WebDAV and S3 cloud sync support
- Multi-language support (Simplified Chinese / Traditional Chinese / English / Japanese)
- **Open source and ad-free**

## Supported Platforms

- Android
- Windows (x64)

## How to Use

### Installation

- **Android** — Download the APK from the [Release](https://github.com/AsakawaRyou/Hoshie/releases/latest) page and install it.
- **Windows** — Download the Portable ZIP from the [Release](https://github.com/AsakawaRyou/Hoshie/releases/latest) page. Extract all files, then run `hoshie.exe`.

### Updating

- **Android** — We recommend exporting a backup first. Download the latest APK and install it over the existing app.
- **Windows** — We recommend exporting a backup first. Download the latest Portable ZIP and exit Hoshie completely. Extract the new ZIP and overwrite the original program directory. (If you chose to store your data in the application folder, **keep the `HoshieData` folder intact**.)

## Notes

- App data is stored locally. To sync data across devices, set up WebDAV or S3 cloud sync.

- The app uses the GitHub API to check for updates and the Frankfurter API to fetch exchange rates.

- If cloud sync is enabled, **do not** edit or add data on multiple devices at the same time, or **data conflicts may occur**!

- We recommend exporting backups regularly, and **be sure to back up your data** before updating or uninstalling the app.

- Older versions may **not** be able to import backups exported from newer versions.

## License

Hoshie’s source code is released under the [GPL-3.0 license](./LICENSE).

Third-party components, icons, and other third-party resources used in this project are subject to their respective licenses or terms of use.

The Hoshie app icon and logo are excluded from the open-source license above. **Permission is required to copy, modify, or redistribute either the icon or the logo. It is also required to use them in other apps, products, or services or for any commercial purpose.**
