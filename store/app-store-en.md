# App Store に載せる英語の内容（下書き）

App Store Connect で「英語（アメリカ）」を足したときに、そのまま写せるようにまとめています。（ ）の中は文字数の上限です。日本語の内容は [app-store.md](app-store.md) にあります。

## アプリの情報

| 欄 | 内容 |
|---|---|
| 名前（30） | Fuben Camera |
| サブタイトル（30） | Learn exposure, fully manual |
| プライバシーポリシーの URL | https://github.com/kamemamo/fuben-camera-ios/blob/main/PRIVACY.en.md |
| サポートの URL | https://github.com/kamemamo/fuben-camera-ios/issues |
| マーケティングの URL（なくてよい） | https://github.com/kamemamo/fuben-camera-ios |

## 出す国

いまの日本に、アメリカ・イギリス・カナダ・オーストラリア・ニュージーランドを足す。EU（事業者かどうかの申告が要る。アイルランドもここに入る）と中国本土（追加の書類が要る）には、まだ出さない。

## プロモーション用テキスト（170）

No auto mode. You set ISO, shutter speed, white balance and focus yourself, and shoot by the light meter. An inconvenient camera, made for learning photography.

## 説明（4000）

Fuben Camera is a fully manual camera for learning photography. "Fuben" is Japanese for "inconvenient."

There is no auto exposure, no continuous autofocus and no auto white balance. You set ISO, shutter speed, white balance and focus yourself, and shoot by the exposure meter. It is inconvenient on purpose, so that you learn how exposure really works.

EXPOSURE
• ISO and shutter speed are not linked. You set both yourself, in 1/3-stop steps, just like M mode
• An exposure meter from -3 to +3 EV shows how many stops you are from correct exposure
• Choose average, center-weighted or spot metering
• Tap the preview to see how bright that spot is, with its zone (0 to X) in the Zone System. The app also tells you when it is blown out or crushed
• See the f-stop, the EV of your settings and the EV of the scene

COLOR AND FOCUS
• White balance from 2500 to 9000 K, in 50 K steps
• Tint, from green to magenta
• Tap something white or gray to see the captured color next to a gray of the same brightness, then turn the dials until the two match. Or tap Match to set both at once
• Focus by hand, with a coarse dial on the left and a fine dial on the right. You can also tap to focus once on a spot and lock it there
• Or focus by eye, as on classic cameras: line up a double image or a split image

CONTROLS AND DISPLAY
• Two arc-shaped dials in the bottom corners, turned with your thumbs. Switch them between Exposure, Color and Focus
• Histogram, focus peaking, grid and level
• Portrait and landscape layouts
• Switch between the lenses on your iPhone (ultra wide, wide, telephoto)

SAVING
• HEIF, RAW or RAW+HEIF (saved as two photos, HEIF and RAW)
• View your photos in the app and share them
• Minimal processing: no Smart HDR or other multi-frame merging. RAW is saved as standard, unmerged RAW
• ProRAW on supported models

This app does not record video. It is free, has no ads, and collects no data.

## このバージョンの新機能（4000）

### 1.4（ビルド 9）

• The exposure meter is now a single bar, with the distance from correct exposure shown inside it. The whole bar turns green when the exposure is correct
• The metering mode button (average, center-weighted or spot) is larger and easier to tap
• Buttons now share the same, less rounded corners

### 1.3.1（ビルド 8）

• Fixed a bug that prevented RAW+HEIF photos from being saved. They are now saved as two photos, one HEIF and one RAW
• New Share button for the photo you just took. RAW+HEIF shares both files
• New All Photos button to view your earlier photos in the app
• When a double image or split image lines up, the frame turns green and your iPhone taps once. Also fixed focusing aids that sometimes lined up when the subject was out of focus

### 1.3（ビルド 6）

• Two new ways to focus by eye: line up a double image, like a rangefinder, or a split image, like an old SLR. Choose one under Focusing aid in the settings
• Fuben Camera is now available in English
• Fixed controls that overlapped on iPhone SE and when Display Zoom is on

## キーワード（100、カンマ区切り）

RAW,ISO,shutter speed,light meter,white balance,zone system,photography,DSLR,focus,histogram,EV

## スクリーンショット

英語の画面を撮ったもの。1.4 で載せる。

| 大きさ | 縦 | 横 |
|---|---|---|
| 6.9 インチ | `store/screenshot-en-6.9-portrait.png` | `store/screenshot-en-6.9-landscape.png` |
| 6.3 インチ | `store/screenshot-en-6.3-portrait.png` | `store/screenshot-en-6.3-landscape.png` |
