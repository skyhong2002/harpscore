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

`convert` 會安裝插件、呼叫 `mscore IN -o OUT --extension musescore://extensions/v1/harpscore/harpscorejianpu.qml`，補上插件 API 做不到的原生休止附點隱藏，輸出插件報告並執行 `verify`。先寫入暫存檔，再讓 MuseScore 實際開一次（`--score-meta`）。插件無錯誤、檔案能開啟且 `verify` 通過，才取代目標檔；失敗時保留暫存檔供檢查，舊的簡譜版不會被刪除。開檔檢查是必要的：結構損壞的小節（例如線條錨在連音裡四捨五入後的位置）播放資料可能完全一樣，MuseScore 卻會拒絕開啟。

`verify` 依實際時間（位移、連音比例）逐聲部比對音高、拼法、時值、靜音、奏法、裝飾音、連結線端點、力度記號、速度、Ottava 與漸強漸弱等線條、調號拍號與反覆記號。覆層文字、減時線、錨點休止符以及可見性、顏色、位置都屬顯示，不列入比對。MuseScore 讀檔時把力度 velocity 0 當作該記號的預設值，`verify` 也採同樣解讀。插件只能改顯示，不能改播放資料。

## 角色判斷

依聲部名稱與樂器 ID 決定，名稱優先：含 Chord 為 Chord；`bass-harmonica*`、DB H.、D. Bass、Double Bass、BASS 為 Bass；其餘口琴（harmonica、melodica 音色，或名稱如 C H. 1、Chromatic H. I、Chromonica II、CHR. 3、1st.、Part I、TREMOLO）為 Chromatic；鋼琴、玻璃琴等保持五線譜。隱藏的聲部（例如只供播放的 Chord Playback）不轉換。

不加點的 1 對應的八度讀譜面 metaTag `jianpuChromaticUnpointedC`、`jianpuBassUnpointedC`（例如 C5、C3、C4），沒有才用 C5／C3，並寫回輸出檔（J01）。

## 轉換內容

- 固定 C 數字，八度點依實際發聲：`Note.pitch` 加上 `Staff.pitchOffset` 的 Ottava 位移（J01、J01a）。Ottava 保留播放、隱藏圖形（J20）。
- 升降記號逐小節、逐八度重設；重寫的延音數字不重複升降（J02、J07a）。非八度雙音縮小上下疊寫（J16）。
- 簡譜就全簡譜（J16a）：同一譜表的所有聲部都轉成數字。節奏相同時合成上下疊寫或 ⑧；節奏不同時分上下兩排，各自有減時線。只畫給五線譜用的拍號符號（例如 5/4+4/4）在簡譜隱藏，改成同樣內容的文字拍號。
- 八度雙音寫低音一個數字，範圍以「⑧」虛線加結尾鉤標示，跨小節、跨休止延續，遇到單音才結束；隱藏上方音的連結線（J20）。
- 一拍一條的減時線：2/2 以二分音符、6/8 以附點四分、其餘以四分音符分拍（J04、J18）。長音每拍一個「–」、附點放在原時值結束處，依連音比例換算位置（J06、J07、J23）。延音延續依 J07a 寫數字、「–」或「·」。
- 裝飾音以小字數字放在主音左上方，含升降與八度點（J01a）。
- 斷奏、重音等記號水平對準數字字形中心，垂直疊在數字、八度點與升降記號之上（J08a）。
- Chord 依 J09a 寫 x／X；和弦代號以 Avenir Next 9pt 置中在 x／X 正下方，原生代號隱藏保留資料（J10）。三連音括號移到數字上方（J23）。
- 譜表改為隱形單線、無符桿與譜號；小節線跨聲部相連，最下方若是 Chord 則向下延伸一個部距；移除五線譜版多加的聲部間距；部距依聲部數（二重奏 7.6、四重奏 7.5、五部以上 6.5），並設定頁首曲名（J14、J15）。

## 驗證方法

每個覆層元素都以顏色 `#000001` 標記（印出來是黑色），重建時只刪這些元素。延長線、附點等放在沒有本部起音的拍點時，先借用其他聲部在同一拍點的位置；都沒有才在本部空著的聲部建立隱藏休止符當錨點，同樣加上標記。所有聲部都有使用者內容，或小節的實際長度與拍號不同時，不建錨點，只略過該記號並在報告中警告。

插件在變更前後比對每個小節的長度，任何變動都會整批還原並回報錯誤，確保覆層不改變播放時間。減時線與 ⑧ 線在排版後依同一拍點數字的實際位置校正高度：透過 API 設定的偏移會在下一次排版被 MuseScore 依位置重新計算，甚至翻轉上下方向。報告中的 `lineResidual` 是校正後的最大誤差（staff space）。

插件執行後在插件資料夾寫 `last-run.json`：各聲部的元素數、刪除數、⑧ 線數、警告、錯誤、讀到的八度基準與小節長度。`convert` 另外附上 `verify` 結果；若原始檔記錄的小節長度與 MuseScore 讀入的不同（檔案本身不一致），列為 `notes`，不算插件造成的差異。

### 既有作品比對（2026-11-30）

以 20 份已有手工簡譜版的作品（共 16,291 個聲部小節）做前後比對：插件從五線譜版一鍵轉換，每首 1–10 秒，20 首播放資料全部與五線譜版相同。覆層與手工版不同的聲部小節從第一輪的 10,205 個降到 5,029 個（含依 D125 修正的兩份五線譜版）。剩下的差異多數是各曲手工版自己的寫法：較早期的版本以文字畫三連音「3」、底線分組與延音寫法不一致，以及個別作品逐音指定的 X。比對方法：逐譜表、逐小節比較數字、0、x／X、「–」、附點、八度點、升降與減時線的時間位置。

## 已知限制

- MuseScore 4.7 的插件 API 拿不到休止符的原生附點。在正常視窗執行時，附點休止符旁可能露出原生附點；用 `convert` 或手動選取附點隱藏（J22）。
- 第 3、4 聲部若與第 2 聲部節奏不同，只轉第 1、2 聲部並在報告中警告。三連音沿用原生括號與數字，不另畫文字「3」。
- 力度與 Chord 代號共用下方空間，密集處仍需人工檢查（J10）。速度與段落記號保留自動定位。
- Ensemble 不會加入 DB H. 的帶 8 低音譜號與高八度音色層（A08a、A08b），需另行設定。
- 4.7 新增 TextLine 時會在記錄檔留下 `Segment::add() unknown TextLine` 的內部檢查訊息；線段仍正確儲存、重開。MuseScore 5 會改變偏移的計算方式，升級後重新執行插件即可重建全部覆層，不要沿用舊座標。
- 驗證範圍：本機 MuseScore Studio 4.7.7、上述 20 份作品、repo 展示作品的二重奏與四重奏，以及 6/8、2/4 三連音、8va、附點十六分、和弦疊寫、Bass 低音的合成測試。新作品仍依 [版式驗證](../guide/tryout.md) 檢查代表段落。
