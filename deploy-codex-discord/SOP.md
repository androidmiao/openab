# SOP — OpenAB + Codex + Discord(本機 Docker)

Standard Operating Procedure for installing **OpenAB + Codex + Discord**
on macOS (Apple Silicon) using Docker Desktop. Verified end-to-end on
**2026-05-20** with `ghcr.io/openabdev/openab-codex:latest`
(image built 2026-05-01),`@zed-industries/codex-acp@0.11.1`,
`@openai/codex@0.128.0`,Docker Compose v2。

> 本文是 `../deploy-claude-discord/SOP.md` 的 Codex 姊妹版。Codex 部署跟 Claude
> 部署可以**同時跑**:各自一個 container、各自一個 Discord bot、共用同一個
> server / 頻道。第一次部署的人**請逐步照做**;已熟悉的人可從 `## Cheat Sheet`
> 直接複製整段。
>
> ⚠️ Codex 有一個 Claude 部署沒有的關鍵坑 —— **模型相容性**(見 `## 7.3`)。
> 第一次裝幾乎一定會撞到,SOP 的 step 4 已預先設定好,照做即可避開。

---

## 0. 前提 / Prerequisites

| 需要 | 說明 |
|---|---|
| Mac(Apple Silicon 或 Intel) | 本 SOP 在 M-series 上驗證;Intel 流程相同 |
| 一個 Discord 帳號 | 必須有**至少一個 server 的 Manage Server 權限**(自己開的 server 就有) |
| 一個付費 ChatGPT 帳號 | 用於 `codex login --device-auth` device flow,**不需要** OPENAI_API_KEY。免費帳號不行 |
| ~1 GB 磁碟空間 | Docker image (~600 MiB) + Codex `~/.codex/` token store |
| 網路 | 能對外連 GHCR(image)、Discord Gateway、OpenAI / ChatGPT OAuth、OpenAI API |

預估時間:**約 30-40 分鐘**(其中 Discord Developer Portal 設定佔大半)。

> 若你已經裝好 Claude 部署(`../deploy-claude-discord/`),Docker Desktop 那步
> 可略過,直接從 step 2 開始 —— 但 **Discord bot 必須重新開一個新的**。

---

## 1. 安裝 Docker Desktop / Install Docker

> 已裝過(例如做過 Claude 部署)→ 直接跳 step 2。

### 1.1 檢查 Homebrew(沒有就先裝)

```bash
which brew
```

- 有輸出路徑 → 跳 1.2。
- 顯示 `not found` → 跑下面這行,5-10 分鐘:
  ```bash
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  ```
  裝完依畫面 `Next steps` 兩行指令把 brew 加進 PATH,**開新的 Terminal 視窗**。

### 1.2 裝 Docker Desktop

```bash
brew install --cask docker
open -a Docker
```

第一次跑會跳 GUI:同意條款 → `Use recommended settings`(會要一次 Mac 密碼)→
登入可 Skip → 教學可 Skip。**等右上角狀態列鯨魚 🐳 icon 不再轉動才算 ready**。

### 1.3 驗證

```bash
docker --version
docker compose version
docker run --rm hello-world
```

預期 `Docker version 27.x` / `Docker Compose version v2.x` / `Hello from Docker!`。

如果 `Cannot connect to the Docker daemon` → Docker Desktop 還沒完全啟動,
等鯨魚 icon 穩定再重試。

### 1.4(選用)Apple Silicon 啟用 Rosetta 2

```bash
softwareupdate --install-rosetta --agree-to-license
```

---

## 2. 建立 Codex 專用 Discord Bot / Create the Bot

**這一步只能用瀏覽器手動操作**,在 [Discord Developer Portal](https://discord.com/developers/applications) 完成。

> ⚠️ **絕對不能跟 Claude 部署共用同一個 bot token。** 每個 OpenAB container 都會
> 連自己的 Discord Gateway WebSocket,共用 token 兩邊會互搶連線、不斷斷線。
> Codex 一定要有獨立的 Discord application。

### 2.1 建立 Application

1. **New Application** → 取名(例如 `OpenAB-Codex`,跟 Claude 那個分開)→ Create。
2. 左側 **Bot** tab(自動建好,不用手動「Add Bot」)。

### 2.2 ⚠️ 開啟 Privileged Gateway Intents(最常踩坑)

仍在 **Bot** tab,滾到 **Privileged Gateway Intents** 區塊:

- ✅ **Message Content Intent** — 沒開的話 bot **看不到訊息內容**,只有 metadata
- ✅ **Server Members Intent** — 用於解析 `@user` 顯示名稱

按 **Save Changes**。

### 2.3 取得 Bot Token

仍在 **Bot** tab → **Reset Token** → 複製。

> ⚠️ Token **只會出現一次**。先貼到備忘錄,等下一步用。
> 如果不小心關掉沒複製,可以再 Reset 一次(舊的就失效)。

### 2.4 邀請 Bot 進你的 Discord Server

左側 **OAuth2 → URL Generator**:

- **Scopes** 勾:`bot`
- **Bot Permissions** 勾:
  - `Send Messages`(傳送訊息)
  - `Embed Links`(嵌入連結)
  - `Attach Files`(附加檔案)
  - `Read Message History`(閱讀訊息記錄)
  - `Add Reactions`(新增表情符號)
  - `Create Public Threads`(建立公開討論串)
  - `Send Messages in Threads`(在討論串中傳送訊息)
  - `Manage Threads`(管理討論串)

頁面底端產生 URL → 用瀏覽器打開 → 選你的 server(可跟 Claude 同一個)→
繼續 → 授權。

Bot 加入後在成員列表會**顯示離線**(因為 OpenAB 還沒跑),正常。

---

## 3. 在 Discord App 取得 Channel ID / Get Channel ID

### 3.1 開啟開發者模式

在 Discord **桌面 / 網頁 app**(不是 Developer Portal):

1. 左下角頭像旁的齒輪 ⚙️ →「使用者設定」。
2. 左側捲到底 →「**進階 / Advanced**」。
3. 把「**開發者模式 / Developer Mode**」切換為 **開啟**。

### 3.2 複製頻道 ID

1. 進入剛剛邀請 bot 的 server。
2. 在你要 bot 進駐的**文字頻道**名稱上**右鍵**(Mac trackpad 兩指點擊)。
3. 選單最底端 → **複製頻道 ID / Copy Channel ID**。

ID 是 18-19 位純數字,例如 `1505943754048012380`。

> 確認複製的是**頻道 ID**,不是「複製連結」、不是伺服器 ID。
> 可以複製多個頻道 ID,等下全部填進 `allowed_channels`。

---

## 4. 配置本機部署檔案 / Configure Files

### 4.1 找到 deploy folder

本 SOP 假設你的 deploy folder 是:
```
/Users/<you>/.../openab/deploy-codex-discord/
```

裡面已經有 `docker-compose.yml`、`config.toml`、`.env.example`、`.gitignore`、
`README.md`、`SOP.md`(本檔)。

### 4.2 建立 `.env` 並填入 token

```bash
cd '/Users/<you>/.../openab/deploy-codex-discord'

cp .env.example .env
chmod 600 .env

open -e .env
```

把 `paste-your-codex-bot-token-here` 整段換成步驟 2.3 拿到的 **Codex** bot token,
存檔:

```
DISCORD_BOT_TOKEN=MTUwN...你的真實 Codex token...XYZ
```

> `.env` 已經在 `.gitignore` 內,不會被 commit。

### 4.3 編輯 `config.toml` 填入 channel ID

```bash
open -e config.toml
```

把 `allowed_channels` 換成你步驟 3.2 複製的 ID(可多個):

```toml
allowed_channels = ["1505943754048012380", "1503814913615986841"]
```

> **雙引號保留** — 即使是數字也要當字串,避免 float64 精度損失
> (Discord ID 大到 JSON Number 無法完整表示)。

`allowed_users` 留空陣列 = 允許頻道內所有人;要限制就填使用者 ID。

### 4.4 ⚠️ 確認 `[agent]` 的模型覆寫(關鍵,別刪)

`config.toml` 的 `[agent]` 區塊**必須**有 `-c` 模型覆寫:

```toml
[agent]
command = "codex-acp"
args = ["-c", "model=\"gpt-5.4\""]
working_dir = "/home/node"
env = {}
```

**為什麼:** codex-acp 0.11.1 開 session 預設模型寫死成 `gpt-5.2-codex`,而所有
`-codex` 後綴模型只開放給 API-key 計費 —— 用 ChatGPT 帳號登入會被 OpenAI API
回 HTTP 400。`gpt-5.4` 是 ChatGPT 帳號可用、且這版 image 認得的模型。
**這行刪掉 bot 就會回 `Internal Error (code: -32603)`。** 詳見 `## 7.3`。

### 4.5(選擇)決定 DM 還是 Channel-only

| 用法 | `config.toml` 設定 |
|---|---|
| 只在 server 頻道用 | `allow_dm = false` |
| 也要在 DM 用(快速測試最方便) | `allow_dm = true`(本部署預設) |

DM 模式下,訊息被當作隱式 @mention,**不需要 @bot**。`allowed_channels` 在 DM
不適用;但 `allowed_users` 仍會生效(空陣列 = 允許所有人)。

### 4.6 Preflight check

```bash
cd '/Users/<you>/.../openab/deploy-codex-discord'

# 預期回傳 0(無 placeholder 殘留):
grep -c 'paste-your-codex-bot-token-here' .env

# 預期回傳 1(模型覆寫還在):
grep -c 'model=' config.toml

# .env 權限應為 600
stat -f '%Lp' .env   # macOS 用 -f,Linux 用 -c
```

---

## 5. 首次啟動 + Codex device auth / First Boot

### 5.1 拉 image(首次 2-5 分鐘)

```bash
cd '/Users/<you>/.../openab/deploy-codex-discord'
docker compose pull
```

如果失敗(`Cannot connect to the Docker daemon`)→ 回 1.2 確認 Docker Desktop
是否就緒。

### 5.2 啟動 container

```bash
docker compose up -d
```

預期看到:
```
✔ Volume "deploy-codex-discord_codex-data"  Created
✔ Container openab-codex                    Started
```

### 5.3 看 log 確認 Discord adapter 連線

```bash
docker compose logs --tail=50 openab
```

正常 log:
```
INFO openab: config loaded agent_cmd=codex-acp pool_max=5 discord=true
INFO openab: starting discord adapter ... channels=N ... allow_dm=true/false
INFO openab: discord bot running
INFO openab::discord: discord bot connected user=<你的 Codex bot 名稱>
INFO openab::discord: registered global slash commands
INFO openab::discord: registered guild slash commands guild_id=<server_id>
```

確認 `channels=N` 的 N 跟你 `allowed_channels` 的數量一致。
此時 bot 在 Discord 上會變綠燈 **但發訊息會卡** — 因為 Codex 還沒登入。

### 5.4 ⚠️ 執行 Codex device auth

```bash
docker compose exec openab codex login --device-auth
```

畫面會印一段 URL 與指示。操作:

1. **複製 URL** 貼到瀏覽器。
2. 用付費 ChatGPT 帳號登入(如果還沒登入)。
3. 網頁出現 device code → 對照 Terminal 顯示的 code 確認一致 → 授權。
4. 看到 `Login successful` 或類似訊息。

Token 持久化到 `codex-data` named volume(`/home/node/.codex/auth.json`)→
`docker compose down` 不掉,`docker compose down -v` 才會掉。

驗證 auth 寫進去了:
```bash
docker compose exec openab sh -c 'head -c 60 /home/node/.codex/auth.json'
# 預期看到開頭的 {"auth_mode":"chatgpt", ...
```

### 5.5 重啟讓 OpenAB 載入 auth

```bash
docker compose restart openab
docker compose logs -f openab
```

`-f` 持續追 log,等下測試時保留這個視窗。

---

## 6. 在 Discord 驗證 / Verify

### 6.1 觸發測試

**Channel 模式**:在你 `allowed_channels` 內的頻道,輸入訊息時 `@` 後從**下拉選單
選 bot**(讓它變藍色 highlight),別純打字:

```
@OpenAB-Codex 你好
```

**DM 模式(`allow_dm = true`)**:直接 DM 訊息,不用 @。

### 6.2 預期行為

| 階段 | 觀察點 |
|---|---|
| ① 訊息被接收 | 你的訊息上出現 👀 emoji |
| ② Agent 啟動 | log:`spawning agent cmd="codex-acp"` + `session created session_id=...` |
| ③ Codex 思考 | 訊息 emoji 變 🤔 |
| ④ 完成 | log 出現 `{"id":3,"result":{"stopReason":"end_turn"}}`;emoji 變 🆗 |
| ⑤ Bot 回覆 | Channel:建一個 thread 在裡面回。DM:直接回覆 |
| ⑥ Edit-streaming | 回覆訊息會邊收 token 邊更新 |

**成功的決定性指標**:log 裡 `session/prompt`(`id:3`)那筆回的是
`result` + `stopReason` —— **不是** `error` + `-32603`。

### 6.3 後續對話

Channel 模式:**進入 thread 後**,後續訊息不用 @mention
(`allow_user_messages = "involved"` 預設行為)。

DM 模式:DM 永遠不需要 @mention。

---

## 7. Troubleshooting / 常踩坑與排查

### 7.1 Bot 在 Discord 顯示離線

| 可能原因 | 確認 / 修正 |
|---|---|
| Container 沒跑 | `docker compose ps` 看 status |
| Bot token 錯誤 | log 會有 `Authentication failed`;檢查 `.env` 是否完整、沒換行錯位 |
| 用到 Claude 的 token | Codex 必須用**自己的** bot token,回 step 2 開新 application |
| 沒邀請進 server | 重跑 2.4 的 OAuth2 URL |

### 7.2 Bot 線上但完全沒反應(連 emoji 都沒出現)

最常見原因依優先序:

1. **Privileged Intents 沒開** → 回 2.2,**兩個都要開**,然後 `docker compose restart openab`。
2. **不是真正的 @mention** → 在 Discord 打 `@` 後**從下拉選單選 bot**,文字會變藍色 highlight。純文字不算 mention。
3. **頻道不在 allowlist** → 右鍵頻道複製 ID,跟 `config.toml` 的 `allowed_channels` 比對;改完 `docker compose restart openab`。
4. **在 DM 但 `allow_dm = false`** → 把 `allow_dm` 改 `true` 重啟,或改去 server 頻道測。

### 7.3 ⚠️ Bot 收到訊息但回 `Internal Error (code: -32603)` 或靜默卡住(Codex 特有,最重要)

**症狀:** @bot 後訊息有被收到(log 有 `session created`),但要嘛完全沒回覆、
要嘛 Discord 上回 `Internal Error (code: -32603)`。

**根因:** codex-acp 0.11.1 開 session 預設模型寫死成 `gpt-5.2-codex`。所有
`-codex` 後綴模型(`gpt-5.2-codex`、`gpt-5.3-codex`、`gpt-5.1-codex-max`、
`gpt-5.1-codex-mini` 等)**只開放給 API-key 計費**;用 ChatGPT 帳號登入時
OpenAI API 回 HTTP 400,codex-acp 包成 JSON-RPC `-32603` 丟回 OpenAB。

**修法:** 確認 `config.toml` 的 `[agent].args` 有模型覆寫(step 4.4):

```toml
[agent]
command = "codex-acp"
args = ["-c", "model=\"gpt-5.4\""]
```

模型必須同時滿足兩個條件:

1. **無 `-codex` 後綴** → ChatGPT 帳號可用,不需要 API key。
2. **在這版 codex-acp / codex 的支援範圍內** → 不會「太新」。`gpt-5.5` 雖然
   ChatGPT 帳號能用,但會回 `requires a newer version of Codex` —— 因為 image
   內的 `@openai/codex@0.128.0` / `@zed-industries/codex-acp@0.11.1` 還跟不上。

`gpt-5.4` 同時滿足兩者。可用的非 `-codex` 替代選項還有 `gpt-5.4-mini`、`gpt-5.2`。
改完 `docker compose restart openab`。

> 若之後 `docker compose pull` 升級了 image、`@openai/codex` 版本跳上去,
> 可以再試把模型改回 `gpt-5.5`。

### 7.4 把 codex-acp 真正的錯誤印出來(debug 技巧)

OpenAB 預設 log level 看不到 codex-acp 回的錯誤 body。要 debug 時:

1. 編輯 `docker-compose.yml`,把 `openab` service 底下這段註解取消:
   ```yaml
   environment:
     - RUST_LOG=openab::acp=trace,openab=debug,info
   ```
2. `docker compose up -d`(改了 compose 檔要 `up -d` 重建,`restart` 不夠)。
3. 在 Discord 觸發一次,看 log 的 `acp_send` / `acp_recv` 行。`-32603` 的
   `data.message` 欄位就是真正的錯誤原因。
4. debug 完把那段註解回去,`docker compose up -d`。

### 7.5 直接在 container 裡測 Codex(隔離問題)

判斷「是 Codex 本身的問題,還是 codex-acp / OpenAB 的問題」:

```bash
docker compose exec openab sh -c '
  codex --version
  codex exec --dangerously-bypass-approvals-and-sandbox --skip-git-repo-check \
    -C /home/node "Reply with exactly one word: hello"
'
```

- 直接 exec 成功回 hello → Codex / auth / 網路都正常,問題在 codex-acp 層(多半是 7.3 的模型)。
- 直接 exec 也報錯 → 錯誤訊息會直接印出來,依訊息處理(auth / 429 / 網路)。

### 7.6 改了 config.toml 但行為沒變

OpenAB 啟動時讀一次 config,改完**必須重啟**:

```bash
docker compose restart openab
docker compose logs --tail=20 openab
```

從 log 確認新值生效(例如 `channels=N` 數量、`spawning agent ... args=[...]`)。

### 7.7 舊 session 卡住 / `session/load failed -32002`

`-32002 Resource not found` 代表 OpenAB 記得的 session 對應已失效(例如手動刪過
session 檔)。這個**無害** —— OpenAB 會自動改開新 session。若想完全乾淨重來,
換一個從沒用過的頻道測即可。

### 7.8 想完全重來

```bash
docker compose down -v   # ⚠️ -v 會清掉 codex-data volume,要重新 codex login
rm -f .env               # 清掉 token
# 從 step 4 重新做
```

---

## 8. 日常維運 / Day-2 Operations

```bash
cd '/Users/<you>/.../openab/deploy-codex-discord'

# 看即時 log
docker compose logs -f openab

# 看 container 狀態
docker compose ps

# 確認 Codex auth 還在
docker compose exec openab sh -c 'head -c 60 /home/node/.codex/auth.json'

# 重啟(改 config 後必做)
docker compose restart openab

# 升級到最新 image
docker compose pull && docker compose up -d

# 進 shell 看內部
docker compose exec openab bash

# 停掉(保留 auth volume)
docker compose down

# 完全清掉(含 auth!)
docker compose down -v
```

### 8.1 檢查是否有新 image / 能否升級模型

預設 image tag 是 `latest`。定期檢查有沒有新版、新版有沒有把 Codex 版本帶上去
(這決定 `gpt-5.5` 能不能解鎖):

```bash
docker compose pull
docker compose up -d
docker image inspect ghcr.io/openabdev/openab-codex:latest --format 'Created: {{.Created}}'
docker compose exec openab sh -c 'npm ls -g 2>/dev/null | grep -iE "codex|acp"'
```

若 `@openai/codex` 版本比 `0.128.0` 高,可試著把 `config.toml` 模型改回
`gpt-5.5`,restart 後測一句;不行就改回 `gpt-5.4`。

### 8.2 備份 Codex auth token

auth 在 `codex-data` named volume 內;volume 被刪等於要重做 device flow:

```bash
docker run --rm \
  -v deploy-codex-discord_codex-data:/data \
  -v "$(pwd):/backup" \
  alpine \
  tar czf /backup/codex-data-backup-$(date +%Y%m%d).tgz -C /data .
```

復原:

```bash
docker compose down
docker volume rm deploy-codex-discord_codex-data
docker volume create deploy-codex-discord_codex-data
docker run --rm \
  -v deploy-codex-discord_codex-data:/data \
  -v "$(pwd):/backup" \
  alpine \
  tar xzf /backup/codex-data-backup-YYYYMMDD.tgz -C /data
docker compose up -d
```

---

## 9. 進階變化 / Advanced Variations

### 9.1 跟 Claude 部署並存

Codex 部署(`deploy-codex-discord/`)跟 Claude 部署(`deploy-claude-discord/`)
是兩個獨立 container、獨立 volume、獨立 Discord bot,可同時跑、共用同一個
server / 頻道。每個 bot 只回應 @ 自己的 mention。`config.toml` 的
`allow_bot_messages = "off"` 確保兩個 bot 不會互相觸發成無限迴圈。

### 9.2 啟用 Codex 圖像生成 + 上傳回 Discord

OpenAB 只 stream **文字**,不會把附件 relay 回 Discord。Codex 要把生成的圖丟回
Discord 必須**自己呼叫 Discord REST API**。本部署已附一個現成的 Codex skill
`discord-imagegen-deliver` 把整個流程包好。

**Step 1 — `config.toml` 的 `[agent]` 加 env passthrough(本部署已預設):**

```toml
[agent]
command = "codex-acp"
args = ["-c", "model=\"gpt-5.4\""]
working_dir = "/home/node"
env = { DISCORD_FILE_BOT_TOKEN = "${DISCORD_BOT_TOKEN}" }
```

OpenAB 會清掉 agent 的環境變數、只傳 `[agent].env` 列出的;這裡把 Codex bot
token 以 `DISCORD_FILE_BOT_TOKEN` 之名傳給 agent,skill 的上傳腳本才有權限。

> 想用獨立的「File Deliverer」bot(只給 `Send Messages` / `Send Messages in
> Threads` / `Attach Files` 權限,較安全)→ 在 `.env` 另存一個
> `DISCORD_FILE_BOT_TOKEN=...`,把上面改成 `"${DISCORD_FILE_BOT_TOKEN}"`。

**Step 2 — 把 skill 複製進 container 的 `codex-data` volume:**

skill 檔案的 source of truth 在 repo 內:`./codex-skills/discord-imagegen-deliver/`
(`SKILL.md` + `scripts/send-discord-image.sh`)。複製進去:

```bash
cd '/Users/<you>/.../openab/deploy-codex-discord'

docker compose exec openab mkdir -p /home/node/.codex/skills
docker compose cp ./codex-skills/discord-imagegen-deliver \
  openab:/home/node/.codex/skills/

# ⚠️ docker compose cp 進來的檔案 owner=root、權限=600/700,但 Codex agent 跑在
# node user → 讀不到、skill 腳本會失敗。必須用 root 修正 owner 與權限:
docker compose exec -u root openab sh -c '
  cd /home/node/.codex/skills/discord-imagegen-deliver
  chown -R node:node .
  chmod 755 . scripts scripts/send-discord-image.sh
  chmod 644 SKILL.md
'
```

> skill 存在 `codex-data` volume 內,`docker compose down -v` 會清掉。重建後
> **整個 Step 2(cp + 權限修正)都要重跑**(repo 內的 `codex-skills/` 是永久副本)。
> 權限那步不能省 —— 少了它 Codex 會卡在「腳本不可讀」,只能 fallback 到 inline curl。

**Step 3 — 啟用 image generation feature + 重啟:**

```bash
docker compose exec openab codex features enable image_generation
docker compose restart openab
```

驗證 feature 開了:
```bash
docker compose exec openab codex features list | grep image_generation
```

**Step 4 — 在 Discord 測試:**

```
@OpenAB-Codex 用 $discord-imagegen-deliver 畫一張藍天白雲下飛鳥的圖,送回這個 thread
```

Codex 會用內建 `image_gen` 工具(`gpt-image-2`)生圖、複製到 `/home/node/`、
再用 skill 的腳本 `POST` 回當前頻道 / thread。

詳見 `../docs/codex.md`("Image Generation" / "Sending Generated Images Back to Discord")。

### 9.3 自己 build 一顆較新的 image

想用 `gpt-5.5` 但官方 `latest` 還沒更新時,可用 repo 根目錄的 `Dockerfile.codex`
自己 build,把 `@openai/codex` / `@zed-industries/codex-acp` 升到最新:

```bash
docker build -f Dockerfile.codex -t openab-codex:local .
```

然後把 `docker-compose.yml` 的 `image:` 改成 `openab-codex:local`。

### 9.4 讓 Codex 看到你的 repo

把 Mac 上的 repo mount 進去:

```yaml
# docker-compose.yml
services:
  openab:
    volumes:
      - ./config.toml:/etc/openab/config.toml:ro
      - codex-data:/home/node
      - /Users/<you>/.../my-project:/workspace      # ← 新增
```

`config.toml` 改 `working_dir = "/workspace"`。⚠️ Codex 在 `full-access` 模式下
可讀可寫 mount 進去的內容,跑之前先 `git status` + commit。

---

## 10. 解除安裝 / Uninstall

```bash
cd '/Users/<you>/.../openab/deploy-codex-discord'

docker compose down -v          # 停掉並清 volume(包含 auth)
docker image rm ghcr.io/openabdev/openab-codex:latest   # 移除 image
```

Discord 端清掉(可選):

1. Developer Portal → 你的 `OpenAB-Codex` Application → 右上 Delete App。
2. Server 管理員把 bot 從成員列表移除。

Docker Desktop 若還給 Claude 部署或其他用途用就別解除安裝。

---

## Cheat Sheet / 速查

把 `<token>`、`<channel_id>` 換成你的值;從 `cd` 到 `compose up -d` 一氣呵成。
**前提:已在 Developer Portal 開好 Codex 專用 bot 並邀請進 server。**

```bash
# 0. Docker Desktop ready,確認:
docker --version && docker run --rm hello-world

# 1. 部署資料夾
cd '/Users/<you>/.../openab/deploy-codex-discord'

# 2. 設定
cp .env.example .env && chmod 600 .env
sed -i '' "s|paste-your-codex-bot-token-here|<token>|" .env
sed -i '' 's|"YOUR_CHANNEL_ID"|"<channel_id>"|' config.toml
# config.toml 的 [agent].args 已預設 -c model="gpt-5.4",不要刪

# 3. 啟動
docker compose pull
docker compose up -d

# 4. Codex device auth(互動)
docker compose exec openab codex login --device-auth
docker compose restart openab

# 5. 觀察
docker compose logs -f openab
```

---

## 對應的 Wiki / 文件 / Cross-References

| 主題 | 連結 |
|---|---|
| Codex agent 細節 | [`../docs/codex.md`](../docs/codex.md) |
| Codex 部署 cheat sheet | [`./README.md`](./README.md) |
| Claude 部署 SOP(姊妹版) | [`../deploy-claude-discord/SOP.md`](../deploy-claude-discord/SOP.md) |
| 全景 | [`../wiki/overview.md`](../wiki/overview.md) |
| 系統架構 | [`../wiki/architecture/system-overview.md`](../wiki/architecture/system-overview.md) |
| Discord adapter | [`../wiki/adapters/discord.md`](../wiki/adapters/discord.md) |
| Reaction FSM | [`../wiki/modules/reactions.md`](../wiki/modules/reactions.md) |
| Session pool | [`../wiki/concepts/session-pool.md`](../wiki/concepts/session-pool.md) |
| 多 agent 拓撲 | [`../wiki/concepts/multi-agent.md`](../wiki/concepts/multi-agent.md) |
| 完整 `config.toml` 參考 | [`../wiki/config/config-reference.md`](../wiki/config/config-reference.md) |

---

## 版本紀錄 / Changelog

| Date | Change |
|---|---|
| 2026-05-20 | Initial SOP. Verified end-to-end on macOS Apple Silicon + Docker Desktop。image `openab-codex:latest`(built 2026-05-01),`codex-acp@0.11.1`,`@openai/codex@0.128.0`。Codex-specific gotcha 收錄於 §7.3:codex-acp 預設 `gpt-5.2-codex` 與 ChatGPT-account auth 不相容,需以 `-c model="gpt-5.4"` 覆寫。 |
