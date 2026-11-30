---
title: 簡譜轉換插件
order: 6
summary: 在 MuseScore 4.7 把口琴五線譜轉成固定 C 簡譜覆層，改音後可一鍵重建。
---

# HarpScore 簡譜轉換插件

`plugins/HarpScore/` 提供兩個 MuseScore 插件，把口琴聲部的五線譜轉成本專案的簡譜覆層，並把口琴重奏的樂器設定成固定預設。轉換規則寫在 `jianpu-core.js`，與測試共用同一份程式；插件只負責讀取原生音符與寫入覆層。

| 插件 | 用途 |
| --- | --- |
| HarpScore Ensemble: Harmonica Parts | 為每個聲部選 Chromatic／Chord／Bass／Keep，套用驗證過的樂器（`harmonica-c16c`、`concertina` 簧片音色、`bass-harmonica`）與名稱（C H. 1、C H. 2…、Chord H.、DB H.，D124）。Chord 同時改成單線節奏譜：不印譜號與調號、音桿朝上、斜線音頭（四分以下實心斜線、二分以上空心菱形，A07a），和弦代號放在節奏下方，力度統一排在代號層之下（J10）。不動音高、時值與力度。 |
| HarpScore Jianpu: Convert / Rebuild | 把口琴聲部轉成簡譜覆層；已轉過的譜再執行會先刪除舊覆層再重建。鋼琴等其他聲部保持五線譜（J19）。 |

## 安裝與使用

把整個 `plugins/HarpScore` 資料夾複製到 MuseScore 的使用者插件目錄，資料夾名改為 `harpscore`（例如 `Documents/MuseScore4/Plugins/harpscore`）。不能用符號連結，MuseScore 4.7 的掃描不跟隨連結。也可以執行：

```sh
python3 tools/harpscore_jianpu.py install
```

在 Plugins › Manage plugins 啟用後：

1. 保留五線譜版為來源，另存一份作為簡譜版。
2. 若樂器還不是口琴，先執行 Ensemble 指定角色。
3. 執行 Jianpu。改音、改節奏後再執行一次即可重建；不需手動同步覆層。
4. 依 [版面診斷流程](engraving-diagnostics.md) 在正常視窗檢查實際畫面，正常儲存、重開。

批次或 agent 使用無視窗模式，同一個插件在 MuseScore 內執行：

```sh
python3 tools/harpscore_jianpu.py convert staff.mscz numbered.mscz
python3 tools/harpscore_jianpu.py verify staff.mscz numbered.mscz
```

`convert` 會安裝插件、呼叫 `mscore IN -o OUT --extension musescore://extensions/v1/harpscore/harpscorejianpu.qml`，補上插件 API 做不到的原生休止附點隱藏，輸出插件報告並執行 `verify`。先寫入暫存檔，插件無錯誤且 `verify` 通過才取代目標檔；失敗時保留暫存檔供檢查，舊的簡譜版不會被刪除。

`verify` 依實際時間（位移、連音比例）逐聲部比對音高、拼法、時值、靜音、奏法、裝飾音、連結線端點、力度記號、速度、Ottava 與漸強漸弱等線條、調號拍號與反覆記號。覆層文字、減時線、錨點休止符以及可見性、顏色、位置都屬顯示，不列入比對。MuseScore 讀檔時把力度 velocity 0 當作該記號的預設值，`verify` 也採同樣解讀。插件只能改顯示，不能改播放資料。

## 角色判斷

依樂器 ID 與聲部名稱決定：名稱含 Chord 或 Chordet 為 Chord；`bass-harmonica*` 或 DB H. 為 Bass；其他口琴為 Chromatic；鋼琴、玻璃琴等保持五線譜。名稱判斷優先於 `concertina` 音色，因為本專案的 Chord 以簧片音色播放。

## 轉換內容

- 固定 C 數字，八度點依實際發聲：`Note.pitch` 加上 `Staff.pitchOffset` 的 Ottava 位移。Chromatic 以 C5、Bass 以 C3 為不加點的 1（J01、J01a）。Ottava 保留播放、隱藏圖形（J20）。
- 升降記號逐小節、逐八度重設（J02）；疊寫雙音縮小並上下置中（J16）。
- 一拍一條的減時線：2/2 以二分音符、6/8 以附點四分、其餘以四分音符分拍（J04、J18）。長音每拍一個「–」、附點放在原時值結束處（J06、J07）。
- 拍點上的同音延音以「–」表示、不畫弧線；小節第一個音一律寫數字。疊寫雙音逐音判斷，一音延續、一音新起時只有延續的那個寫「–」。其餘連結線各自保留，改為上方淺弧（J21）。
- 附點、延長線依記譜時值決定，再按連音比例換算到實際位置；複附點逐點標示，長音每拍一個「–」後剩下的半拍以附點表示（J07、J23）。
- 唱名用實音拼法（`tpc1`），切換 Concert Pitch 不影響。Chord 的 x／X 依實際力度判斷：使用者力度直接比較，力度偏移則以前一個力度記號換算。
- Chord 依 profile 的力度門檻寫 x／X（J09）。和弦代號改以 Avenir Next 9pt 覆層置中在所屬 x／X 正下方，升降用 ♯／♭、dim7 寫 °7；原生代號保留資料並隱藏，重建時以它為來源（J10）。三連音括號移到數字上方（J23）。
- 譜表改為隱形單線、無符桿與譜號；小節線跨聲部相連，最下方若是 Chord，小節線向下延伸一個部距，涵蓋和弦代號列，長度與其他聲部一致；移除五線譜版多加的聲部間距；套用簡譜版式的間距值與頁首曲名（J14、J15）。

## 驗證方法

每個覆層元素都以顏色 `#000001` 標記（印出來是黑色），重建時只刪這些元素。空拍上的延音橫線與附點需要時間錨點：插件在第 4 聲部建立隱藏休止符當錨點，同樣加上標記，不影響播放。若使用者在該譜表的第 4 聲部已有任何音符或休止符，插件不建立錨點（避免覆寫），只略過空拍上的記號並在報告中警告。

減時線在排版後依同一拍點數字的實際位置校正高度。透過 API 設定的偏移會在下一次排版被 MuseScore 依位置重新計算，甚至翻轉上下方向，所以不能直接沿用原型檔裡的座標。報告中的 `lineResidual` 是校正後的最大誤差（以 staff space 計）。

插件執行後在插件資料夾寫 `last-run.json`，內容包括各聲部的元素數、刪除數、警告與錯誤；`convert` 另外加上 `verify` 結果。

## 已知限制

- MuseScore 4.7 的插件 API 拿不到休止符的原生附點。在正常視窗執行時，附點休止符旁可能露出原生附點；用 `convert` 或手動選取附點隱藏（J22）。
- 錨點以二進位時值的休止符逼近，五連音等非二進位位置上的附點或延長線可能放不上去，報告會列出。MuseScore 4.4 起的 TimeTick 錨點或可改善，尚未驗證。
- 只轉第 1 聲部；第 2、3 聲部保留原生顯示並在報告中警告。裝飾音、八度雙音簡寫 ⑧（J20）、斷奏與重音對準數字（J08a）尚未自動處理。
- 力度與 Chord 代號共用下方空間，密集處仍需人工檢查（J10）。速度與段落記號保留自動定位。
- Ensemble 不會加入 DB H. 的帶 8 低音譜號與高八度音色層（A08a、A08b），需另行設定。
- 4.7 新增 TextLine 時會在記錄檔留下 `Segment::add() unknown TextLine` 的內部檢查訊息；線段仍正確儲存、重開。MuseScore 5 會改變偏移的計算方式，升級後重新執行插件即可重建全部覆層，不要沿用舊座標。
- 驗證範圍：本機 MuseScore Studio 4.7.7，repo 展示作品的二重奏與四重奏，以及 6/8、2/4 三連音、8va、附點十六分、和弦疊寫、Bass 低音的合成測試。新作品仍依 [版式驗證](../guide/tryout.md) 檢查代表段落。
