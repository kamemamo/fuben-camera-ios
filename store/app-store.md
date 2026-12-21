# App Store に載せる内容（下書き）

App Store Connect の入力欄に、そのまま写せるようにまとめています。（ ）の中は文字数の上限です。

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
・ホワイトバランスは 2500〜9000K を 100K ずつ
・ティントで、緑〜マゼンタのずれも決められます
・白かグレーの物をタップすると、写った色と、同じ明るさのグレーが並びます。2 つがそろうまでダイヤルを回して合わせます。「合わせる」を押すと、まとめて合わせることもできます
・ピントはダイヤルで手動。タップした所に一度だけ合わせて固定することもできます

■ 操作と表示
・カメラコントロール（iPhone 16 以降）で ISO・シャッタースピード・WB・ティント・ピントを操作
・ヒストグラム、ピーキング、グリッド、水準器
・縦向きと横向きの画面
・レンズの切り替え（超広角・広角・望遠など）

■ 保存
・HEIF、RAW、RAW+HEIF
・「処理を最小にする」設定（Smart HDR などの合成をしない）。RAW は合成のない通常の RAW で保存
・ProRAW にも対応（対応機種のみ）

ビデオはありません。

## キーワード（100、カンマ区切り）

マニュアル,手動,露出,露出計,RAW,ISO,シャッタースピード,ゾーンシステム,写真,勉強,一眼,ホワイトバランス

## スクリーンショット

- 6.9 インチ（1320×2868）：`docs/screenshot.png` の元の画像（README 用に縮める前の、iPhone 16 Pro Max のスクリーンショット）を使う。1 枚から出せる。

## App のプライバシー（「データの収集」）

- 「データを収集しない」を選ぶ。

## 年齢制限

- すべての質問に「なし」で、4+ になる見込み。

## 輸出コンプライアンス

- 暗号化を使っていない（Info.plist に `ITSAppUsesNonExemptEncryption = NO` を入れてあるので、質問は出ない見込み）。

## 審査へのメモ（App Review への情報、4000）

2026-12-21 に、ガイドライン 2.1（情報の不足）で 1.0（ビルド 1）が却下された。求められた 7 項目への答えを、App Review への返信と、このメモの欄の両方に入れる。画面の録画は返信に付ける。

```
This is the information requested under Guideline 2.1 for "不便なカメラ" (Fuben Camera, "Inconvenient Camera"), version 1.0 (build 2).

1. SCREEN RECORDING
A recording made on a physical iPhone 16 Pro Max is attached to our reply in App Store Connect. It starts with launching the app and shows the typical flow. The app has no accounts, no user-generated content sharing, and no paid content.

2. PURPOSE AND AUDIENCE
This is a fully manual camera for people learning photography. Most phone cameras decide exposure, focus and color automatically, so it is hard to learn what each setting does. This app intentionally has no auto exposure, no continuous autofocus and no auto white balance. The user sets ISO, shutter speed, white balance, tint and focus, reads the exposure meter, and takes the photo. This teaches how exposure works, in the same way as M mode on a dedicated camera. The missing automatic modes are intentional, not a defect.

3. HOW TO USE
No login, setup or sample files are needed. Please use a physical iPhone, because the app needs a camera.
- Launch the app and allow camera access. At launch the camera measures the scene once, and the values are then locked. After that, only the user changes them.
- Tap ISO, SS (shutter speed), WB, ティント (tint) or ピント (focus) at the bottom, then drag the dial to change the value.
- The exposure meter shows how far the setting is from correct exposure, from -3 to +3 EV. The preview gets brighter or darker with the settings.
- With ISO or SS selected, tap the preview to measure the brightness of that spot.
- With WB or ティント selected, tap a white or gray object to compare its color with a neutral gray. "合わせる" (Match) sets white balance and tint once.
- With ピント selected, tap the preview to focus once on that spot and lock the focus.
- Press the round shutter button. The photo is saved to the Photos library, after the user allows adding photos.
- The slider icon at the top opens display options: grid, level, histogram, peaking, metering mode and image processing.

4. EXTERNAL SERVICES
None. The app has no network communication, no third-party SDKs, no analytics, no ads, no authentication, no payment processor and no AI service. It only uses Apple frameworks (AVFoundation, Photos, Core Motion, SwiftUI). No data is collected.

5. REGIONAL DIFFERENCES
None. The app works the same way in all regions. The user interface is in Japanese only.

6. REGULATED INDUSTRY / THIRD-PARTY MATERIAL
Not applicable. The app is not in a regulated industry and contains no protected third-party material.

7. IN-APP PURCHASE
None. The app is free and there is nothing to buy.
```
