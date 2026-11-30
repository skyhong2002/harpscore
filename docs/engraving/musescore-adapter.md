---
title: MuseScore 實作經驗
order: 1
summary: 簡譜覆層交給插件；這裡只記插件以外的 MuseScore 環境、播放與原生寫入經驗。
---

# MuseScore 實作與本機經驗

簡譜覆層一律用[簡譜轉換插件](jianpu-plugin.md)產生與重建（`python3 tools/harpscore_jianpu.py convert|verify`），不手工排數字、減時線、八度點、⑧、x／X、和弦代號或力度位置。插件已知限制以外的問題，先改五線譜版或插件，再重新轉換，不在簡譜版逐項手調。以下只記插件不處理的部分；本機參數須先在當版 MuseScore 試過，不當成所有版本的標準。

## 本機環境

- 應用名稱、安裝路徑、版本與可用的 CLI／插件功能由 agent 在本機查，不寫死私人路徑。功能不確定時先在副本試一次，正常儲存、重開確認。
- 當時 macOS 4.7.5 的 CLI `-o`／`-j` 匯出曾在 shutdown abort，offscreen 缺少平台 plugin；4.7.7 的 `convert` 可用。某個轉檔方式一再崩潰就停止重試，不壓掉系統 crash 警告，改用正常視窗。
- 匯出或開檔產生額外程序時，先查程序與未存檔，不把兩個 Dock icon 當成裝了兩套。
- PDF 暫停時以正常視窗截圖檢查。ZIP timestamp、內部檔名或縮圖更新不是音樂改變；比較有語意的音樂資料。縮圖用同版實際首頁渲染。
- 編輯提示與印出內容分開：灰色休止、Tuplet 數字、隱藏線條屬 Show invisible（`Score/showInvisible=0`）；標題框屬 Show frames（`Score/showFrames=0`）；粉紅換行符號屬 Show formatting（`Score/showUnprintable=0`）；弱起旁灰線屬 Mark irregular measures。關閉提示不刪除 LayoutBreak、irregular 屬性或音符，也不能掩蓋仍會印出的元素。

## 播放與音高

- 不混用 stored `Note.pitch` 與實際發聲：Ottava、譜號八度與樂器移調都要計入。舊版 Events 的裝飾音長度或 GM program 不等於新版播放器；依實際版本核對 Mixer 音色、現代播放，正常儲存重開。
- 非打擊樂譜表的原生 cross 音頭會連動 DEAD 悶音（[4.7.5 Note](https://github.com/musescore/MuseScore/blob/v4.7.5/src/engraving/dom/note.cpp)）。不要用它表示 Chord；Ensemble 改用斜線音頭（A07a）。改音頭後逐音確認 DEAD 為 false，原譜真正要求的悶音則保留。音頭 XML 名稱見 [NoteHeadGroup 對應](https://github.com/musescore/MuseScore/blob/v4.7.5/src/engraving/types/typesconv.cpp)。
- Ensemble 不設定 DB H. 的帶 8 低音 F 譜號與高八度簧音色層，依 A08a、A08b 另行設定，依 V23 驗證；先查音色是否已含高八度，避免重複疊加。

## 五線譜版面

- 小節伸縮依最忙聲部的實際起音密度，延音不算新起音；以正常視窗確認真正的換行與頁數，不由 LayoutBreak 清單推論。強制換行只用於實際渲染確認的閱讀或避碰需求，末行保持正常字距。
- 五線總譜每頁系統太少時，先在副本縮小最小部距，再另調頁內垂直分布；大行數不是跨編制的固定參數。
- 重新分行後，舊大行的手動 Slur／Tie 分段與控制點可能變成凹弧、尖角或續段跑位；依新版實際大行重做或還原自動位置，不整條平移。
- 力度提前、縮短休止或調整音區會改變音樂，須對照來源並記錄理由。小節號、特定力度位置與例外換行留在作品紀錄，不成為新曲的固定指令。

## 直接寫入 MSCX

以下是本機 4.7.5（`museScore version="4.70"`）實測，寫完一律正常載入、儲存、重開，並比對已載入的時間線，不只信同一個 Python 讀寫器。

- 鋼琴跨譜表（N08a）用 Chord 的 `staffMove`（`1` 下、`-1` 上），移動整個和弦；兩手分奏先拆聲部。空 voice 可能是後續 voice 的佔位，不要刪。符槓與符桿依 V24b 看實際畫面。
- 調號寫 `KeySig/concertKey`；舊式 `accidental` 可能讀回零升降。
- Chord／Rest 的 `dots` 寫在 `durationType` 之前，反序會印附點卻按未附點時值推進。延音鏈中間音分別寫向後、向前兩個 `Spanner type="Tie"`。
- 速度文字的音符用 `<sym>` 子元素，例如 `<text><sym>metNoteQuarterUp</sym> = 80</text>`，不要整段跳脫成純文字。
- `location/fractions`（含 Spanner 的 next／prev）一律寫分子與分母：`-2/1`，不是 `-2`（會讀成 `-2/1024`）。
- 小節零時點的拍號、譜號、調號寫在任何移動時間游標的 `location` 之前。開檔有損壞或小節時值警告就修正，不以「仍然開啟」驗收。
- Layout stretch 寫 Measure 的 `<stretch>`；`<userStretch>` 儲存後會被移除。
