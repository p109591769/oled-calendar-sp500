# OLED 行事曆 & S&P 500 股價看板

結合純黑 OLED 離線行事曆與 GitHub Actions 自動更新的 S&P 500 全成分股看板（含 **Flutter Android 原生專案** + **免安裝單頁 HTML/PWA 版本**）。

## 專案結構

- `lib/` — Flutter 應用程式原始碼
  - `lib/main.dart` — OLED 純黑主題與雙分頁導覽
  - `lib/screens/calendar_tab.dart` — 分頁 1：月曆、快速標籤（預設 `TS` / `國際警衛` / `眾安`）、行程提醒與 JSON 備份還原
  - `lib/screens/sp500_tab.dart` — 分頁 2：S&P 500 搜尋、排序、星號置頂、520 均線狀態、指定區間漲幅最高定時通知
  - `lib/services/` — 本地儲存、遠端 JSON 載入、本地推播排程
- `scripts/fetch_sp500.py` — 使用 `yfinance` 抓取 S&P 500 全成分股（含日漲跌幅、1M/3M/6M/12M/YTD 漲跌幅、520 均線與漲幅冠軍）
- `data/sp500.json` — 靜態快取與內建初始資料
- `.github/workflows/update-sp500.yml` — 每個美股交易日收盤後自動更新 `data/sp500.json`
- `.github/workflows/build-apk.yml` — GitHub Actions 免費雲端編譯 `.apk`
- `pwa/index.html` — 免編譯即可在手機 / 電腦瀏覽器運行的完整單頁 PWA 版本

## 如何取得 Android `.apk`（免本機安裝 SDK）

1. 將此專案上傳至你的 GitHub Repository（例如 `my-oled-app`）。
2. 在 GitHub 頁面點選 **Actions** 分頁：
   - 執行 **Build Android APK** workflow，完成後即可在 Artifacts 下載 `oled-calendar-sp500-apk`（內含 `app-release.apk`）。
   - 執行 **Update S&P 500 JSON** workflow，即可自動抓取最新 500 檔成分股並寫入 `data/sp500.json`。
3. 在手機 App 分頁 2 右上角點連結圖示，貼上你的遠端 JSON 網址：
   `https://raw.githubusercontent.com/<你的帳號>/<你的Repo>/main/data/sp500.json`

## 本機編譯 `.apk`（需先安裝 Flutter SDK + JDK 17 + Android SDK）

```powershell
flutter create --platforms=android .   # 若缺少 gradle-wrapper.jar 時補齊平台 wrapper
flutter pub get
flutter build apk --release
```

編譯完成後的檔案位置：`build/app/outputs/flutter-apk/app-release.apk`

## 立即體驗單頁 HTML / PWA 版本

直接用瀏覽器開啟 `pwa/index.html`（或部署於 GitHub Pages），即可立即使用全部介面與本地儲存功能。
