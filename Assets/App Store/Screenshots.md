# Albums screenshots

Each device has eight scenes in English and Japanese. The mobile images fill the canvas edge to edge. The composer adds no text or device frame.

iPhone uses 1242 × 2688 pixels. To export at the original 1206 × 2622 resolution, run `./compose.swift "iPhone 6.3"`. iPad uses 2064 × 2752 pixels. Mac uses a native window and any attached sheet, centered on a 2880 × 1800 gradient in the app’s accent color.

Run these commands from this directory. The list shows the device, shot ID and both scene names in display order. The names are for review only.

```sh
./compose.swift --list
./compose.swift --check
```

Choose a free iPhone Pro simulator with T3 device_list and device_open. Set UDID to its identifier and AGENT_DEVICE to the exact command returned by device_open. The host XCTest suite uses that session to stage the native app, wait for localized controls and capture each display at full resolution. The Debug copy has its own bundle identifier and local fixtures.

```sh
export UDID="<simulator identifier>"
export AGENT_DEVICE="<absolute path from device_open>"
DEVICE=iPhone ./capture.sh en ja
./compose.swift iPhone
./compose.swift --verify iPhone
```

For iPad, use a portrait 13-inch iPad Pro. Export the matching UDID and AGENT_DEVICE again.

```sh
DEVICE=iPad SKIP_BUILD=1 ./capture.sh en ja
./compose.swift iPad
./compose.swift --verify iPad
```

Use SCREENSHOT_ROOT to direct raw captures and exports to a separate directory. Without it, Raw and the device folders here are used. Keep the same root for capture, composition and verification. Set ONLY to a comma-separated list of IDs for retakes. Use SKIP_BUILD=1 only with a current build. DERIVED_DATA must be outside the project.

The Swift verifier checks scene counts, matching IDs in both languages, distinct captures, canvas size and RGB opacity. It recomposes each export and compares the pixels. Inspect the native UI in both languages for legibility, missing content, open alerts and cropping. The older images in `Archive` are excluded.

## Mac windows

Build on the host. Use the shared Parallels VM named macOS for the running app, with the desktop signed in and available. The capture script waits for the VM lock, verifies the transferred app and helper, then launches a uniquely named Debug copy. It saves only the app's own windows and any required sheets. Set MAC_DERIVED_DATA to an absolute folder outside the checkout to customize the build location.

```sh
./capture-mac.sh en ja
./compose.swift Mac
./compose.swift --verify Mac
```

## Existing commands

Use the commands above for capture and composition. The UI test target can also check an already staged screen. Set SCREENSHOT_EXPECTED in its test environment to a visible localized label or accessibility identifier. This check targets only the isolated bundle and skips when the variable is unset.

## Shot list

### iPhone

| ID | English | 日本語 |
| --- | --- | --- |
| `01-collection` | A second photo library | もう一つの写真ライブラリ |
| `02-styles` | Style every album | アルバムごとに着せ替え |
| `03-nested` | Nested albums | アルバムの中にアルバム |
| `04-album` | Astronomy club | 天文部のアルバム |
| `05-viewer` | View, copy, share | 閲覧、コピー、共有 |
| `06-duplicates` | Find duplicates | 重複を見つける |
| `07-details` | Picture details | 写真の情報 |
| `08-select` | Select pictures | 写真を選択 |

### iPad

| ID | English | 日本語 |
| --- | --- | --- |
| `01-collection` | A second photo library | もう一つの写真ライブラリ |
| `02-nested` | Nested albums | アルバムの中にアルバム |
| `03-duplicates` | Find duplicates | 重複を見つける |
| `04-styles` | Album grid | アルバムをグリッド表示 |
| `05-album` | Astronomy club | 天文部のアルバム |
| `06-viewer` | Picture viewer | 写真ビューア |
| `07-details` | Picture details | 写真の情報 |
| `08-select` | Select pictures | 写真を選択 |

### Mac

| ID | English | 日本語 |
| --- | --- | --- |
| `01-collection` | A second photo library | もう一つの写真ライブラリ |
| `02-nested` | Nested albums | アルバムの中にアルバム |
| `03-duplicates` | Find duplicates | 重複を見つける |
| `04-styles` | Album grid | アルバムをグリッド表示 |
| `05-album` | Astronomy club | 天文部のアルバム |
| `06-viewer` | Picture viewer | 写真ビューア |
| `07-details` | Picture details | 写真の情報 |
| `08-select` | Select pictures | 写真を選択 |
