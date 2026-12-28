# App Store に載せる内容（下書き）

App Store Connect の入力欄に、そのまま写せるようにまとめています。（ ）の中は文字数の上限です。英語の内容は [app-store-en.md](app-store-en.md) にあります。

## アプリの情報

| 欄 | 内容 |
|---|---|
| 名前（30） | 不便なカメラ |
| サブタイトル（30） | 露出を学ぶ、すべて手動のカメラ |
| バンドル ID | com.kamemamo.fubencamera |
| SKU | fubencamera |
| 主なカテゴリ | 写真/ビデオ |
| 副カテゴリ | 教育 |
| 値段 | 無料 |
| 主な言語 | 日本語 |

## URL

| 欄 | 内容 |
|---|---|
| プライバシーポリシーの URL | https://github.com/kamemamo/fuben-camera-ios/blob/main/PRIVACY.md |
| サポートの URL | https://github.com/kamemamo/fuben-camera-ios/issues |
| マーケティングの URL（なくてよい） | https://github.com/kamemamo/fuben-camera-ios |

## プロモーション用テキスト（170）

オートはありません。ISO・シャッタースピード・ホワイトバランス・ピントを自分で決めて、露出計を見ながら撮る。わざと不便にした、写真の勉強のためのカメラです。

## 説明（4000）

不便なカメラは、写真の勉強のための、すべて手動のカメラです。

自動露出も、オートフォーカスも、オートホワイトバランスもありません。ISO・シャッタースピード・ホワイトバランス・ピントを自分で決めて、露出計を見ながら撮ります。わざと不便にすることで、露出の考え方が身につきます。

■ 露出
・ISO とシャッタースピードは連動しません。1/3 段ずつ、どちらも自分で決めます（M モードと同じ）
・−3〜+3 EV の露出計で、適正から何段ずれているかを表示
・測り方は平均・中央重点・スポットから選択
・タップした所の明るさと、ゾーンシステムのゾーン（0〜X）を表示。白飛び・黒つぶれも知らせます
・F 値と露出値（設定の EV・被写体の EV）を表示

■ 色とピント
・ホワイトバランスは 2500〜9000K を 50K ずつ
・ティントで、緑〜マゼンタのずれも決められます
・白かグレーの物をタップすると、写った色と、同じ明るさのグレーが並びます。2 つがそろうまでダイヤルを回して合わせます。「合わせる」を押すと、まとめて合わせることもできます
・ピントは左のダイヤルで大まかに、右で細かく、手動で合わせます。タップした所に一度だけ合わせて固定することもできます
・二重の像を重ねる、上下の像をつなげる、という昔のカメラのような合わせ方も選べます

■ 操作と表示
・左右の下の角にある円弧のダイヤルを、親指でなぞって値を変えます。「露出」「色」「ピント」を切り替えて使います
・ヒストグラム、ピーキング、グリッド、水準器
・縦向きと横向きの画面
・レンズの切り替え（超広角・広角・望遠など）

■ 保存
・HEIF、RAW、RAW+HEIF（HEIF と RAW の 2 枚で保存）
・撮った写真をアプリの中で見て、そのまま共有
・「処理を最小にする」設定（Smart HDR などの合成をしない）。RAW は合成のない通常の RAW で保存
・ProRAW にも対応（対応機種のみ）

ビデオはありません。

## このバージョンの新機能（4000）

### 1.4（ビルド 9）

・露出計を 1 本のバーにまとめました。適正からのずれが、バーの中に数字で出ます。適正になると、バー全体が緑になります
・測り方（平均・中央重点・スポット）を切り替えるボタンを大きくして、押しやすくしました
・ボタンの角の丸みを控えめにして、そろえました

### 1.3.1（ビルド 8）

・RAW+HEIF で撮った写真を保存できなかったのを直しました。HEIF と RAW を、2 枚の写真として保存します
・撮った写真を、アプリから「共有」で送れるようにしました。RAW+HEIF は 2 つまとめて渡します
・「一覧」で、前に撮った写真もアプリの中で見られるようにしました
・二重像か上下の像でピントを合わせるとき、合うと枠が緑になり、1 回震えて知らせます。合う位置を、まれに間違えて測っていたのも直しました

### 1.3（ビルド 6）

・ピントの合わせ方を 2 つ足しました。レンジファインダーのように二重の像を重ねるか、一眼レフのスプリットのように上下の像をつなげて合わせます。設定の「ピントの合わせ方」で選べます
・英語の画面を足しました。iPhone の言語に合わせて切り替わります
・iPhone SE と、「画面表示の拡大」を使っているときに、シャッターと数字が重なっていたのを直しました

### 1.2（ビルド 4）

・左下の写真をタップすると、いま撮った写真をアプリの中で見られるようにしました。写真アプリで別の写真が開くことがあったのを直しました
・露出計を上に、「露出」「色」「ピント」のボタンを下に入れ替えました

### 1.1（ビルド 3）

・画面の左右の下に、円弧のダイヤルを置きました。親指でなぞって値を変えます
・シャッタースピードと ISO を、左右の手で同時に動かせます
・「露出」「色」「ピント」を切り替えて使います。色はティントと色温度、ピントは大まかな調整と細かい調整が左右に並びます
・横向きでは、写真を真ん中に、円弧を画面の左右に出します
・カメラコントロールと音量ボタンでの操作はなくしました。撮影は画面のシャッターボタンで行います

## キーワード（100、カンマ区切り）

マニュアル,手動,露出,露出計,RAW,ISO,シャッタースピード,ゾーンシステム,写真,勉強,一眼,ホワイトバランス

## スクリーンショット

- 必須は 6.3 インチ（1206×2622、横は 2622×1206）。6.9 インチ（1320×2868、横は 2868×1320）も入れておく。1.1 では縦と横を 1 枚ずつ載せた。
- 画面は `xcrun devicectl device capture screenshot` で Mac から撮れる。透明の情報は落としてから上げる。
- 1.4 で載せる画像は、このフォルダに置いてある。

| 大きさ | 縦 | 横 |
|---|---|---|
| 6.9 インチ | `store/screenshot-6.9-portrait.png` | `store/screenshot-6.9-landscape.png` |
| 6.3 インチ | `store/screenshot-6.3-portrait.png` | `store/screenshot-6.3-landscape.png` |

## App のプライバシー（「データの収集」）

- 「データを収集しない」を選ぶ。

## 年齢制限

- すべての質問に「なし」で、4+ になる見込み。

## 輸出コンプライアンス

- 暗号化を使っていない（Info.plist に `ITSAppUsesNonExemptEncryption = NO` を入れてあるので、質問は出ない見込み）。

## 審査へのメモ（App Review への情報、4000）

2026-12-21 に、ガイドライン 2.1（情報の不足）で 1.0（ビルド 1）が却下された。求められた 7 項目への答えを、1.1 からも、このメモの欄に入れておく。

```
This is information about "不便なカメラ" (Fuben Camera, "Inconvenient Camera"), version 1.4 (build 9).

1. SCREEN RECORDING
A recording of version 1.0 on a physical iPhone 16 Pro Max was provided in App Store Connect during the review of 1.0. Since then the controls became two arc-shaped dials at the bottom corners (1.1), and an in-app viewer (1.2), an English interface and two optional focusing aids (1.3), and All Photos and Share buttons (1.3.1) were added. 1.4 only changes the appearance: the exposure meter is a single bar, the metering mode button is larger, and buttons are less rounded. Photos are taken with the on-screen shutter button only. The app has no accounts, no user-generated content sharing, and no paid content.

2. PURPOSE AND AUDIENCE
This is a fully manual camera for people learning photography. Most phone cameras decide exposure, focus and color automatically, so it is hard to learn what each setting does. This app intentionally has no auto exposure, no continuous autofocus and no auto white balance. The user sets ISO, shutter speed, white balance, tint and focus, reads the exposure meter, and takes the photo. This works like M mode on a dedicated camera. The missing automatic modes are intentional, not a defect.

3. HOW TO USE
The interface is in Japanese when the device language is Japanese, and in English for all other languages. The Japanese labels are in parentheses.
No login, setup or sample files are needed. Please use a physical iPhone, because the app needs a camera.
- Launch the app and allow camera access. At launch the camera measures the scene once, and the values are then locked. After that, only the user changes them.
- Choose Exposure (露出), Color (色) or Focus (ピント), then drag the two arc-shaped dials at the bottom left and right corners with your thumbs. Exposure: left is SS (shutter speed), right is ISO. Color: left is Tint (ティント), right is WB (color temperature). Focus: left is coarse, right is fine.
- The exposure meter shows how far the setting is from correct exposure, from -3 to +3 EV. The number is inside the bar, and the whole bar turns green at correct exposure. The button next to it changes the metering mode. The preview gets brighter or darker with the settings.
- With Exposure selected, tap the preview to measure the brightness of that spot.
- With Color selected, tap a white or gray object to compare its color with a neutral gray. "Match" (合わせる) sets white balance and tint once.
- With Focus selected, tap the preview to focus once on that spot and lock the focus.
- Optional: slider icon > Focusing aid (ピントの合わせ方) > Double image or Split image. Tap your subject: the camera measures that spot once. Turn the dials until the images line up. The frame turns green and the phone gives one haptic tap.
- Press the round shutter button. The photo is saved to the Photos library, after the user allows adding photos.
- Tap the small thumbnail at the bottom left to view the last photo in the app. Pinch or double-tap to zoom. "All Photos" (一覧) opens the system photo picker (PhotosPicker), and the app receives only the photo the user chooses. "Share" (共有) opens the system share sheet. The app does not request read access to the Photos library.
- The slider icon at the top opens display options: grid, level, histogram, peaking, metering mode and image processing.

4. EXTERNAL SERVICES
None. The app has no network communication, no third-party SDKs, no analytics, no ads, no authentication, no payment processor and no AI service. It only uses Apple frameworks (AVFoundation, Photos, Core Motion, SwiftUI). No data is collected.

5. REGIONAL DIFFERENCES
None. The app works the same way in all regions. The user interface is in Japanese and English.

6. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Not applicable. The app is not in a regulated industry and contains no protected third-party material.

7. IN-APP PURCHASE
None. The app is free and there is nothing to buy.
```
