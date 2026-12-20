---
title: 簡譜碰撞與前後對照
order: 7
summary: 用 MuseScore 重新渲染固定 C 簡譜，定位相交的記號、檢視局部圖，並核對重建前後的原生事件與 MIDI。
---

# 檢查固定 C 簡譜的碰撞

## 先選擇要檢查的版本

在 Git checkout 或解壓縮的 HarpScore skill 根目錄執行。需要 Python 3.9 以上與能載入外掛的 MuseScore Studio。以下流程以 4.7.7 測試，單獨下載的 MuseScore 外掛包不含 Python 工具。先存檔，保留原譜與手動調整。每次指定一個**尚不存在的本機輸出目錄**，一次只跑一份。

用以下指令檢查已存檔的 HarpScore 簡譜，保留現有排版。

```sh
python3 tools/harpscore_jianpu.py inspect numbered.mscz audit-old
```

也可從已設定口琴聲部的五線譜轉換、重開新檔、渲染兩版並核對播放資料，再重建一次檢查有無累積位移（V28）。

```sh
python3 tools/harpscore_jianpu.py inspect staff.mscz audit-new --rebuild
python3 tools/harpscore_jianpu.py inspect audit-new/numbered.mscz audit-repeat --rebuild
```

輸入可用 MSCZ 或 MSCX。找不到執行檔時加 `--mscore` 指定路徑。`--plugin-root` 指的是 MuseScore 偏好設定中實際掃描的插件根目錄。預設按[轉換工具](jianpu-plugin.md)尋找。`inspect` 在其中建立本次專用的暫存子目錄，結束時清除，不取代已安裝的外掛。

## 試排與保留初排

只有 `inspect --rebuild` 會依重開後的墨跡做第二次排版。單獨執行外掛或 `convert` 只做初排。未加 `--rebuild` 時只檢查，不改譜。若要驗證一次調整，請保留原譜，從同一份來源重跑。

- 拍號碰到同部的 ⑧ 八度線或小節號時，在附近尋找不碰其他記號的位置。只針對初排已自動抬高的 `rit.` 和 `pizz.` 再試著往上移，避開八度線、拍號或小型 x。手動位移或同小節同部有重複文字時跳過。初排也會保留已定位的 `rit.`、`pizz.` 和 `a tempo`，若附近的數字、八度線、速度或排練記號可能干擾閱讀，請按警告檢查。
- 全部聲部都是簡譜，且左側仍有餘量時，才可把整小節各部的拍點一起往左移，讓出右側小節線。既有間距缺少相符的自動調整紀錄時不試移。
- 只試排一次。移動文字後用全頁墨跡再查一次。所有目標都須消除，其他相交的面積不得增加超過 0.001 平方譜間距或升為高信度。重開後不得新增相交或警告、減少記號辨識覆蓋，或改變初排的換行、分頁。任一項不符就保留整份初排，請依警告人工核對。音樂或 MIDI 比對失敗、轉換或渲染中斷時，請停止交付。

`clearance.json` 記錄初排對數、淨減少對數、未採用原因，以及每項調整的小節、拍點與位移（譜間距單位）。`targets` 對應初排 `report.json` 的 `issues`，從 1 起算。採用試排時，初排檔案和局部圖在 `initial/`，最終簡譜在輸出目錄的 `numbered.mscz`。沒有合適的調整或保留初排時，直接看輸出目錄的報告。

## 從報告找到實際位置

先用瀏覽器開啟輸出目錄中的 `index.html`。這份離線摘要將位置、記號和局部圖排在一起，方便逐項確認。重建時也會列出原生事件與 MIDI 比對結果。

程式可讀取 `summary.json`，取得總頁數、相交的記號對數、警告、渲染器與雜湊。`fontsRequested` 記錄譜面要求的字型，字型替代情形另看實機。未要求重建時，`musicUnchanged` 為 `null`，代表未比對。

- **逐頁清單**在 report 子目錄的 `report.json`。看 `coverage` 核對每頁，再看 `warnings` 和 `issues`。一筆問題對應一對記號，同一處四個記號互疊可有六對。
- **定位**使用 `page`、`system`、`part`、`staff`、`measure`。頁、大行、譜表、小節從 1 起算，依譜內順序，可能與印出的小節號不同。`marks` 與 `kind` 指出記號與類型，`ticks` 是可辨認的起點。跨行線段的起點可能在前一行。
- **局部圖**依 `crop` 相對於報告所在目錄開啟。紅、藍標出交疊的兩條路徑，對照記號名稱與全頁 SVG 確認。若 `estimated` 為真、位置缺值或 `confidence` 為 `review`，先依局部圖找回實際聲部和拍點。`high` 表示墨跡相交的證據較強，是否影響閱讀仍要看原圖。

分析以重開後的版面座標定位，再檢查 MuseScore 逐頁 SVG 的字形填色和線條是否相交。只有外框重疊、同個和弦代號內的複合字形、底線跨小節線等情形不直接算碰撞。完全重合、樣式相同且屬於同譜表同拍點的重複連線另計於 `coincidentCurves`。遇到 `unmatchedCurvePaths`、`unmatchedTextPaths`、`unmatchedDynamicPaths` 或 `unmatchedTupletPaths`，放大核對無法定位的路徑。

工具著重簡譜覆層、力度、連音括號和弧線，也會核對覆層與裝飾音、顫音、延長記號和歌詞等的交集。仍有未涵蓋的原生記號與覆層配對，例如圖片與數字。極細接觸、只剩很窄的縫、特殊字型和未配對路徑仍可能漏報。沒有問題對時也要按[逐頁驗證](../rules/verification.md)的 V22 核對全頁。

## 修正後驗證

Chord 力度依 J10 優先排在代號旁，兩側都放不下時可移到下方並留下警告。核對力度是否仍對應原拍點，並檢查下一部的間距。重建時會保留可辨識的手動力度位置。舊簡譜沒有自動定位紀錄時，請保留舊檔，另從五線譜重轉對照。放大看 J23a 的三連音括號與數字、八度點和重音，以及 J21 的跨行連線兩端。無把握時保留原版，記下待核對的頁、部、小節與記號。修改原生音符後重新執行插件。

外掛會記錄自動調整的三連音括號端點。改音後重建時，仍符合紀錄的括號可以繼續避讓。手調過的端點會保留。要讓 Chord 力度恢復自動排版，請在 MuseScore 開啟自動定位並將水平、垂直位移都歸零，再重建。

**舊譜的裝飾音**可能已經固定在第 0 線，影響顫音的鄰音。遇到這項警告，請與原五線譜比對 MIDI，必要時從五線譜重新轉換。重建結果顯示「一致」只代表與這次輸入相同，無法證明舊譜和最初五線譜的播放相同。

加上 `--rebuild` 會另存 `numbered.mscz` 和 `conversion.json`。在 regression 子目錄開啟 `pages.html` 對照渲染，分頁變更時以同一小節為準。`regression.json` 記錄原生事件與 MIDI 比對，另存兩版事件明細。MIDI 逐位元組比對，並依軌、通道、音高、起音、時值、力度分析。重複同音保留，重疊同音依先起先放配對，額外的放音訊息另列。即使音符相同，其他 MIDI 位元組有差異也會阻擋純排版交付。這些檢查無法證明音色、混音或真人聆聽結果（V07）。

`inspect` 結束碼為 0 表示檢查完成，仍要查看碰撞與警告。1 表示回歸比對失敗，2 表示檢查未完成。任何非零結果都應暫停交付。轉換時原生驗證就失敗，也可能在完整比對前停止，請查 `conversion.json`。若匯出失敗，先查原因再重跑。

## 用已保存的證據重跑

以下範例沿用上方重建產物，不再啟動 MuseScore。保留兩版的 MIDI、完整 SVG 和各自的 `layout.json`。逐頁碰撞檢查會核對譜檔與頁面雜湊。前後圖像對照還需要 `--rebuild` 產生的 MIDI 雜湊，避免兩版都誤用其他譜的 MIDI。若只核對音樂，可同時省略兩個 SVG 參數，此時必須自行確認兩份 MIDI 分別來自對應版本。

```sh
python3 tools/jianpu_collisions.py --score audit-new/numbered.mscz --svg-dir audit-new/svg --output check-pages
python3 tools/jianpu_regression.py --before staff.mscz --after audit-new/numbered.mscz --before-midi audit-new/before.mid --after-midi audit-new/after.mid --before-svg audit-new/before-svg --after-svg audit-new/svg --output check-music
```

報告、圖檔、MIDI、事件明細與對照頁均可能含有私人樂譜內容。保存在授權範圍內，不隨公開套件發布。
