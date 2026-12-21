# MyStocks

A macOS menu bar app for your stock portfolio. It shows a stock's price, or your portfolio's value, in the menu bar. Clicking it opens a panel with live Yahoo Finance prices, intraday charts and your gains, where you can also add stocks, edit your shares, cost and notes, and pull in the symbols from your Apple Stocks watchlist.

<p align="center">
  <img src="Design/Screenshots/panel.png" alt="MyStocks in the menu bar with its panel open, showing a made-up portfolio" width="460">
</p>

> MyStocks is an independent project. It is not affiliated with, endorsed by, or supported by Apple or Yahoo. Prices come from Yahoo Finance's public endpoints, which are unofficial, may be delayed, and can change at any time. MyStocks is not financial advice. See [Disclaimer](#disclaimer).

## Requirements

- macOS 14 or later
- Xcode 16 or later (the project uses synchronized folders, a project format introduced in Xcode 16)
- Optional, for Stocks app sync: Full Disk Access for MyStocks

## Download notarized build
If you don't want to build the app locally, you can download the latest notarized release build and simply run and use it on your macOS.
- Download in [Releases](https://github.com/cetorres/mystocks/releases).

## Build and run locally

1. Open `MyStocks.xcodeproj`.
2. Optional: to sign with your own Apple developer team, create `Config/Signing.local.xcconfig` with `DEVELOPMENT_TEAM = <your team ID>`, and if you like `PRODUCT_BUNDLE_IDENTIFIER = <your bundle ID>`. Git ignores this file. Without it the app signs to run locally, and macOS asks you to grant Full Disk Access again after each rebuild, because the ad hoc signature changes every time. Set signing this way rather than in the Signing & Capabilities tab, which writes your team ID into the shared project file.
3. Press Run. A chart icon appears in the menu bar, and once prices load, your first stock's price replaces it. Click it to open the panel.

The `MyStocks` folder is synchronized with the project, so files you add, rename, or delete there in Finder show up in Xcode automatically.

### Demo mode

Choose the **MyStocks Demo** scheme to run with a made-up portfolio and made-up prices. It passes the launch argument `-DemoMode YES`. Demo mode makes no network requests and never reads or changes your portfolio file or your Stocks watchlist, which makes it handy for screenshots and for trying the interface.

To refresh the screenshot above, run the demo scheme, then run this from the repository root and click the MyStocks item before the countdown ends:

```bash
swift Design/Screenshots/capture.swift
```

It captures only the menu bar item and the open panel, places them on a clean background, and saves `Design/Screenshots/panel.png`. The terminal app you run it from needs Screen Recording permission. In demo mode MyStocks tells the script where its menu bar item is, so no Accessibility permission is needed.

## Using MyStocks

**Menu bar.** Shows one stock, like `MSFT 452.15 ▲2.95%`, your portfolio's value, today's gain, or just an icon. In Settings you can pick the stock, hide its symbol so only the price shows, add an up or down arrow before the amount, and color the arrow and the change green or red.

**Panel.** The top shows the market status, Add and Refresh, your portfolio's value, today's gain, your total return, and a chart of the whole portfolio's value today. Each row shows the symbol and company, a chart of today's price with a dashed line at the previous close, the price, your shares × average cost, the position's value, and a colored badge. Click a badge to switch every row between today's change in percent, per share or for your position, and your total return in percent or in dollars.

**Stock page.** Click a row to see a chart for 1D, 5D, 1M, 6M, YTD, 1Y or 5Y (hover over it to read any point), the day and 52 week ranges, volume, and your position: market value, cost basis, today's gain, total return, and its share of your portfolio.

**Adding a stock.** The + at the top opens the Add Stock window. Search Yahoo Finance by symbol or company, or use the symbol as typed, then enter your shares, the average cost per share, and a note if you like. Leave shares at 0 to just watch the price.

**Editing.** Use Edit Position on a stock's page, or right-click its row for Edit, Show in Menu Bar, Move to Top, Delete, and links to Yahoo Finance and the Stocks app. Deleting a stock you own shares of asks first. Drag a row onto another to move it there, or use the sort button at the bottom for symbol, value, today's change, or total return.

## Settings

The gear at the bottom of the panel opens a menu with Settings, About, the data file, Yahoo Finance, and Quit. Settings has three tabs:

- **General.** What the menu bar shows, how often prices refresh, what the row badge shows, and launch at login.
- **Data.** Stocks app sync, where your portfolio file is, and buttons to open it or show it in Finder.
- **About.** Version, links, and the disclaimer.

## Stocks app sync

Turn it on in Settings › Data. MyStocks adds the symbols in your Apple Stocks watchlist, which iCloud keeps in sync with your iPhone, as watch only rows marked with an eye. Shares, costs and notes stay in MyStocks, and prices still come from Yahoo Finance. If you remove a synced symbol in MyStocks, sync leaves it out from then on.

Apple doesn't publish an API for the Stocks app, so MyStocks reads its local data file, read only:

```
~/Library/Group Containers/group.com.apple.stocks/Library/Documents/PrivateData/com.apple.stocks.private-production-dbstore.json
```

macOS protects that folder. If Settings says access is blocked, turn on MyStocks in System Settings › Privacy & Security › Full Disk Access, then quit and reopen MyStocks.

The file's format is undocumented, so a macOS update could change it. MyStocks would then stop adding watchlist symbols, and your portfolio would be unaffected.

## How it works

**Prices.** One request per symbol to Yahoo Finance's chart endpoint (`query1.finance.yahoo.com/v8/finance/chart`) returns the quote, the previous close, the day's trading session, and prices every 5 minutes for the sparkline. Symbol search uses `/v1/finance/search`. Neither needs an account or an API key.

**Refreshing.** Prices refresh every minute by default (Settings › General), whenever the panel opens with prices older than 20 seconds, and after the Mac wakes from sleep. When every market is closed, automatic refreshes wait 15 minutes.

**Charts.** Longer ranges load when you open them and are kept for 1 minute (1D), 5 minutes (5D), or 30 minutes (1M and longer). They're drawn on an even axis, so nights and weekends don't leave gaps.

**Portfolio file.** Your holdings live in `portfolio.json` in the app's sandbox container. You can edit it in any editor, and MyStocks reloads it when you save. If the file has a mistake, the panel shows the error and keeps the last version that worked. Totals assume all your holdings are in the same currency.

## Data file format

The file is at `~/Library/Containers/com.cetorres.MyStocks/Data/Library/Application Support/MyStocks/portfolio.json`.

```json
{
  "version" : 1,
  "holdings" : [
    { "symbol" : "MSFT", "shares" : 200, "averageCost" : 420.12 },
    { "symbol" : "NVDA", "shares" : 100, "averageCost" : 153.92, "note" : "Core position" },
    { "symbol" : "AAPL", "shares" : 0, "averageCost" : 0, "source" : "stocksApp" }
  ],
  "hiddenWatchlistSymbols" : [ ]
}
```

A holding with `shares` set to 0 is watch only. `source: stocksApp` marks symbols added by Stocks app sync. `hiddenWatchlistSymbols` lists Stocks app symbols you removed in MyStocks, so sync leaves them out.

## Project layout

| Path | What it holds |
| --- | --- |
| `App/MyStocksApp.swift` | `MenuBarExtra` scene with the window style panel, and the Settings scene |
| `App/PortfolioStore.swift` | Observable state: holdings, quotes, refreshing, the data file, Stocks app sync, and demo mode |
| `App/AppSettings.swift` | Preferences saved in `UserDefaults`, and the About tab's details |
| `App/AddStockWindowController.swift` | The Add Stock window |
| `Yahoo/YahooClient.swift` | Quotes, price history, and symbol search from Yahoo Finance |
| `Yahoo/YahooDTOs.swift` | Response shapes for the chart and search endpoints |
| `StocksApp/StocksWatchlistReader.swift` | Reads the symbols in the Stocks app's watchlist |
| `Model/Holding.swift` | One row in the portfolio, and the `portfolio.json` format |
| `Model/Quote.swift` | Quotes, price points, and chart ranges |
| `Model/DisplayOptions.swift` | Menu bar, badge, and sort options |
| `Model/DemoData.swift` | Made-up portfolio and prices for demo mode |
| `Support/` | Number formatting, file watching, links, paths outside the sandbox, logging, and the screenshot script helper |
| `Views/` | Menu bar label, panel and its rows, stock page with charts, edit page, Add Stock window, gear menu, Settings window |

Build settings worth knowing: the Info.plist is generated from build settings (`LSUIElement` is on, so there is no Dock icon), the app is sandboxed with outgoing network access and read only access to three paths (see [Privacy and security](#privacy-and-security)), the language mode is Swift 5 with minimal concurrency checking, and the default bundle ID is `com.cetorres.MyStocks`. Signing and the bundle ID come from `Config/Signing.xcconfig`, which a git ignored `Config/Signing.local.xcconfig` can override.

## App icon

The icon lives in `MyStocks/Assets.xcassets/AppIcon.appiconset`, with every macOS size from 16 to 1024 px. The 16 and 32 px images use a simpler drawing with bolder strokes so they stay legible.

Sources are in `Design/AppIcon`: the full icon as SVG and a 1024 px PNG, plus `layers/` with the background and glyph as separate, unmasked files for Icon Composer if you want a Liquid Glass version for macOS 26. To change colors or proportions, edit `make_icon.py` and run `python3 Design/AppIcon/make_icon.py .` from the repository root (it needs Playwright for Python).

## Debugging

Open Console.app and filter by the subsystem `com.cetorres.MyStocks`. The `quotes` category logs Yahoo Finance errors, `watchlist` logs Stocks app sync, and `store` logs problems reading or saving the portfolio file.

The logs include the symbols you follow. Remove them before attaching logs to an issue if you'd rather keep your holdings private.

## Privacy and security

- No account, no API key, and no analytics.
- Your portfolio stays in a file on your Mac. MyStocks never uploads it.
- Network requests go only to Yahoo Finance, and carry only the symbols and search text needed for prices and search.
- The app is sandboxed, with outgoing network access and read only access to two paths: the Stocks app's watchlist data, and `~/Library/Application Support/MyStocks/`, where builds from before the sandbox kept the portfolio file (copied into the container once, and left in place).

Please report security problems through GitHub's private vulnerability reporting rather than in a public issue.

## Roadmap

- Price alerts with notifications
- Several purchase lots per stock
- Totals for portfolios in more than one currency

## License

MIT. See [LICENSE](LICENSE).

## Disclaimer

MyStocks is an independent, unofficial project. It is not affiliated with, endorsed by, sponsored by, or supported by Apple Inc. or Yahoo. Apple, Stocks, and Yahoo Finance are trademarks of their respective owners and are used here only to describe compatibility.

Prices come from Yahoo Finance's unofficial public endpoints. They may be delayed or wrong, and they can change or stop working at any time. MyStocks is for information only and is not financial, investment, or tax advice. The software is provided as is, without warranty of any kind.
