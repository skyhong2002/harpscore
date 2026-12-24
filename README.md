# HarpScore

**MuseScore 口琴簡譜自動排版與編曲 skill。**

HarpScore 在 MuseScore 把口琴五線譜轉成固定 C 簡譜。外掛依字形與線段的位置排齊疊音、斷奏、八度點和減時線，並處理密集小節、聲部間距、連線、和弦代號與口琴＋鋼琴混排。配套的 AI agent skill 收錄口琴配器、演奏和譜面驗證規則。

- [自動簡譜與同小節譜面對照](https://skyhong2002.github.io/harpscore/)
- [下載 MuseScore 外掛與 agent skill](https://skyhong2002.github.io/harpscore/download/)
- Agent entrypoint: [SKILL.md](SKILL.md)
- Working contract: [AGENTS.md](AGENTS.md)
- Handbooks: [繁體中文](docs/) · [English](docs-en/)

## 在 MuseScore 轉成簡譜

1. 下載外掛 ZIP，把 `harpscore` 資料夾複製到 MuseScore 的插件目錄，重新開啟 MuseScore 後在「管理插件」啟用。
2. 開啟口琴五線譜，另存後執行 `HarpScore Jianpu: Convert / Rebuild`。尚未指定口琴樂器時先執行 Ensemble。
3. 放大檢查密集段落。命令列工具可比較原生音樂事件，既有簡譜可用個別版面工具補排。

### 保留五線譜，在音符上方加數字

另存五線譜後執行 `HarpScore: Staff + Pitch Numbers`。節奏看五線譜，手寫體數字只提示音高。改音或換行後再執行即可更新。密集總譜可用下列指令搭配 Poppler 的 `pdftoppm`，讓數字避開原譜實際印出的記號。

```sh
python3 tools/harpscore_jianpu.py convert staff.mscz annotated.mscz --pitch-labels
```

### 檢查實際渲染

從 skill、Agent 文件包或原始碼根目錄執行下列指令。需要 MuseScore Studio 4.7.7 和 Python 3.9 以上。輸出目錄請用新名稱。

```sh
python3 tools/harpscore_jianpu.py inspect numbered.mscz audit
python3 tools/harpscore_jianpu.py inspect staff.mscz audit-new --rebuild
```

第一行檢查已儲存的 HarpScore 簡譜。第二行另存新簡譜，針對拍號、譜表文字和右側小節線的碰撞試排，重開後核對全頁、原生事件與 MIDI。這一步需要完整工具，單獨執行外掛只做初排。開啟輸出目錄的 `index.html`，依頁碼、聲部、小節與記號查看局部圖。檢查範圍與重跑方式見[簡譜碰撞與前後對照](docs/engraving/jianpu-collisions.md)和 [English guide](docs-en/engraving/jianpu-collisions.md)。報告含樂譜內容，請留在本機。

## Give this to your agent

```text
Use HarpScore: https://github.com/skyhong2002/harpscore
Read SKILL.md and the English handbook in docs-en/. Use profile skyhong only
when I ask for the founding user's style. First try a representative passage in MuseScore,
verify the actual engraving and playback, then complete the requested work.
Keep source corrections, musical adaptations and layout-only edits separate.
```

Both the installable skill and agent reference kit include the English and Traditional Chinese handbooks for offline use.

安裝後可用 `$harpscore`。Skill 安裝包與 Agent 文件包都提供繁中 `docs/` 和英文 `docs-en/` 規範，可離線閱讀。未安裝時，從 [SKILL.md](SKILL.md) 和 [AGENTS.md](AGENTS.md) 開始，或下載純文字規範。 [繁中純文字](https://skyhong2002.github.io/harpscore/llms-full.txt) · [English plain text](https://skyhong2002.github.io/harpscore/llms-full-en.txt) · [雙語下載 / Bilingual downloads](https://skyhong2002.github.io/harpscore/en/download/)

Codex uses the English card in [agents/openai.yaml](agents/openai.yaml). For a Traditional Chinese card, copy the contents of [agents/openai.zh-Hant.yaml](agents/openai.zh-Hant.yaml) into `agents/openai.yaml` in your installed skill. Example briefs are available in [English](examples/brief.en.json) and [繁體中文](examples/brief.json).

## What is inside

- Agent 守則：何時讀哪些資料、先試做什麼、怎樣才算真的完成。
- 配器與簡譜：樂句交接、初學難度、Bass 延音、Chord 節奏；簡譜的樣式規則同時是轉換插件的規格。
- [口琴音色與奏法](docs/rules/harmonica-performance.md)：半音階起音與振音、Bass 八度簧、Chord 斯洽與重音；附 DMing Studio 字幕來源及[取樣與播放流程](docs/guide/sound-sampling.md)。實驗取樣音訊與音色庫不隨公開套件散布。
- 完整偏好與 **對話決策紀錄**：保留修正過程與優先順序，不把被推翻的做法當成預設。
- [簡譜轉換插件](docs/engraving/jianpu-plugin.md)：MuseScore 4.7 插件把口琴五線譜一鍵轉成固定 C 簡譜，改音後重新執行即可重建，並設定口琴重奏的樂器與名稱；可在正常視窗或無視窗批次執行，附播放資料比對工具。
- MuseScore 實作經驗：環境限制、匯出與播放注意事項。
- 依編制與記譜方式選擇版式，對照參考實檔並核對新曲渲染。
- 同一來源產生網站、完整 agent 文件包、可安裝 skill 與原始碼下載。

**不是自動聽歌轉譜服務。** 簡譜轉換插件只轉換已寫好的原生音符，轉完仍要在 MuseScore 看一次實際畫面。 Skill 的作用是讓 agent 能依可靠規則使用它可用的工具，且對實際成果負責。

## MuseScore 起始檔

依 [編制與記譜版式](docs/guide/starting-a-piece.md) 選擇獨奏、鋼琴伴奏或重奏的起始配置，再以當次任務的來源建立五線譜版。簡譜版由插件從五線譜版轉出，改音符後重新執行即可。教學流程不要求使用任何特定曲目。

## Try it

在正常 MuseScore 視窗查看所選版式的實際參考檔，複製相符版式，依 [版式驗證流程](docs/guide/tryout.md) 用新曲的代表段落檢查，再完成全曲。簡譜版用插件轉換，`verify` 確認播放不變，再看實際畫面；不再生成原創四小節練習。

## Profiles and history

`profiles/fixed-c.json` 是本專案的固定 C 顯示方案。`profiles/skyhong.json` 是使用者的選用偏好。通用規則、個人偏好、特定作品的小節例外及某次 macOS 匯出問題分開維護。

`docs/history/conversation-decisions.md` 依相關對話順序記錄要求與後續更正，不公開截圖中與製譜無關的私人聊天，也不包含私人檔案路徑。可執行的規則以目前有效決策為準。

## Repository layout

```text
SKILL.md, AGENTS.md   agent 入口與工作守則
docs-en/             英文規範，和 docs/ 共用章節路徑與規則編號
docs/                 手冊：guide 開始、rules 規則、engraving MuseScore 工法、history 偏好與決策
profiles/             顯示方案與選用偏好
layouts/              共用版式、聲部設定、字形樣板與來源紀錄
pieces/<id>/          每首展示作品：piece.json、來源、生成腳本、MSCZ、事件、預覽與驗證紀錄
plugins/HarpScore/    MuseScore 插件：口琴重奏設定與簡譜轉換
tools/                插件的安裝、批次轉換與播放比對工具
scripts/package.py    產生 llms 文件與下載包
site/                 Astro 網站，直接讀取 docs/ 與 pieces/
```

## Development

Python 3.9+（只用標準函式庫）負責測試與打包；網站需要 Node.js 22.23.4 以上（見 `site/.node-version`）。

```sh
python3 -m unittest discover -s tests
cd site && npm ci && npm run build && npm test
npx astro preview      # http://localhost:4321/harpscore/
```

`npm run build` 先建置網站，再由 `scripts/package.py` 把雙語 skill 檔案、純文字規範與下載包放進 `site/dist`。新增章節或曲目不需要改建置程式：章節靠 frontmatter，曲目靠 `piece.json`。GitHub Actions 在 main 驗證後發布 GitHub Pages。完整流程見 [CONTRIBUTING.md](CONTRIBUTING.md) 與 [維護與發布](docs/maintaining.md)。

## License

MIT，適用自行撰寫的程式、文件與原創試做素材。使用者指定展示的 Summer 譜面圖片及其中第三方樂曲除外，見 [NOTICE](site/public/images/summer/NOTICE.md)。Repository 不包含其可編輯樂譜、音源或第三方字型。
