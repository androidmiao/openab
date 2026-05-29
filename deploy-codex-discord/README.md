# OpenAB + Codex + Discord — 本機 Docker 部署

這個資料夾是一份**最小可運行**的 OpenAB Codex 部署,跟 `../deploy-claude-discord/`
是平行的姊妹部署 — 兩個可以同時跑,各自一個 Discord bot,共用同一個 server / 頻道。

- Agent backend:**Codex**(`@openai/codex` + `@zed-industries/codex-acp` adapter)
- Platform:**Discord**(native adapter,outbound-only,不需要 public URL)
- Auth:`codex login --device-auth`(不需要 OPENAI_API_KEY)
- 跑在:本機 Docker(`ghcr.io/openabdev/openab-codex:latest`)

## 檔案

| File | 用途 |
|---|---|
| `docker-compose.yml` | 一個 service:openab-codex container + 一個 named volume(`codex-data`)持久化 Codex tokens |
| `config.toml` | OpenAB 設定:`[discord]` + `[agent]` (codex-acp) + `[pool]` + `[reactions]` + `[markdown]` |
| `.env.example` | `DISCORD_BOT_TOKEN` 範本 — 複製成 `.env` 填入真實 token |
| `.gitignore` | 確保 `.env` 不會被 commit |

## 跟 Claude 部署的關係

| 項目 | Claude 部署 | Codex 部署 |
|---|---|---|
| 資料夾 | `../deploy-claude-discord/` | `./` |
| Image | `openab-claude:latest` | `openab-codex:latest` |
| Container 名稱 | `openab-claude` | `openab-codex` |
| Named volume | `claude-data` | `codex-data` |
| Discord bot | Claude 專用 bot | **Codex 專用 bot(必須是不同 application)** |
| Channel / user allowlist | 同一套 | 同一套 |

兩個 container 可以同時跑,在 Discord 上會看到兩個不同的 bot 使用者。
每個 bot 只會回應 @ 自己的 mention。

## 安裝步驟

### 1. 確認 Docker Desktop 正在跑

```bash
docker --version
docker info | head -5
```

### 2. 為 Codex 建立**新的** Discord bot

> ⚠️ 不能跟 Claude 共用同一個 bot token。每個 OpenAB container 都要連自己的
> Discord Gateway WebSocket,共用 token 兩邊會搶連線。

在 [Discord Developer Portal](https://discord.com/developers/applications):

1. **New Application** → 取名 `OpenAB-Codex`(跟 Claude 那個分開)→ Create
2. 左側 **Bot** tab → 滾到 **Privileged Gateway Intents**:
   - ✅ **Message Content Intent**
   - ✅ **Server Members Intent**
   - → **Save Changes**
3. **Reset Token** → 複製(只會出現一次)
4. **OAuth2 → URL Generator**:
   - Scopes: `bot`
   - Bot Permissions: `Send Messages`, `Embed Links`, `Attach Files`,
     `Read Message History`, `Add Reactions`, `Create Public Threads`,
     `Send Messages in Threads`, `Manage Threads`
   - 用產生的 URL 邀請進**跟 Claude 同一個** server

### 3. 填寫 `.env`

```bash
cd 'deploy-codex-discord'
# .env 已經有了,只需要編輯內容
open -e .env
```

把第 7 行的 `paste-your-codex-bot-token-here` 換成步驟 2 拿到的 Codex bot token,
存檔:

```
DISCORD_BOT_TOKEN=MTUw...你的真實 Codex token...XYZ
```

> `config.toml` 的 `allowed_channels` / `allowed_users` 已經沿用 Claude 部署
> 的設定,**不用改**。除非你想讓 Codex 只進不同的頻道。

### 4. 啟動 container

```bash
docker compose pull           # 首次約 2-5 分鐘
docker compose up -d
docker compose logs -f openab # 觀察啟動 log,Ctrl-C 離開
```

第一次啟動會看到 Codex 還沒登入 — 下一步處理。

### 5. 進去 container 跑 Codex device auth

```bash
docker compose exec openab codex login --device-auth
```

照螢幕指示複製一段 URL 到瀏覽器,登入 ChatGPT / Codex 並貼回 device code。
Token 會存到 `codex-data` volume(`/home/node/.codex/auth.json`),
**重啟 container 不會掉**。

### 6. 重啟讓 OpenAB 讀新 token

```bash
docker compose restart openab
docker compose logs -f openab
```

看到 `discord bot connected user=<你的 Codex bot 名稱>` 就成功了。

### 7. 在 Discord 測試

到你 allowlist 的頻道:

```
@OpenAB-Codex hi
```

Bot 會建立一個 thread,在 thread 裡聊天就不用每次 @mention 了。

## 常用維運指令

| 用途 | 指令 |
|---|---|
| 看即時 log | `docker compose logs -f openab` |
| 重啟 | `docker compose restart openab` |
| 重 pull 最新 image | `docker compose pull && docker compose up -d` |
| 進去 shell | `docker compose exec openab bash` |
| 看 Codex 認證狀態 | `docker compose exec openab cat /home/node/.codex/auth.json \| head -c 80` |
| 重新認證 Codex | `docker compose exec openab codex login --device-auth` |
| 啟用 image generation | `docker compose exec openab codex features enable image_generation` |
| 停掉(保留 volume) | `docker compose down` |
| 完全清掉(含 auth!) | `docker compose down -v` |

## Troubleshooting

### Bot 收到訊息但回 `Internal Error (code: -32603)` 或靜默卡住

**症狀:** Discord 上 @bot 後,訊息有被收到(log 有 `session created`),但要嘛
完全沒回覆、要嘛回 `Internal Error (code: -32603)`。

**根因:** codex-acp 0.11.1 開 session 時預設模型寫死成 `gpt-5.2-codex`。所有
`-codex` 後綴的模型(`gpt-5.2-codex`、`gpt-5.3-codex`、`gpt-5.1-codex-max` 等)
**只開放給 API-key 計費**;用 ChatGPT 帳號登入(`codex login --device-auth`)時
OpenAI API 會回 HTTP 400,codex-acp 再包成 JSON-RPC `-32603` 丟回 OpenAB。

**修法:** `config.toml` 的 `[agent].args` 已用 codex-acp 的 `-c` flag 覆寫模型:

```toml
[agent]
command = "codex-acp"
args = ["-c", "model=\"gpt-5.4\""]
```

模型必須同時滿足兩個條件:

1. **無 `-codex` 後綴** → ChatGPT 帳號可用,不需要 API key
2. **在 codex-acp 0.11.1 的 `availableModels` 清單內** → 不會「太新」。`gpt-5.5`
   雖然 ChatGPT 帳號能用,但會回 `requires a newer version of Codex` —— 因為
   image 內的 `@openai/codex` / `@zed-industries/codex-acp` 版本還跟不上。

`gpt-5.4` 同時滿足兩者。可用的非 `-codex` 替代選項還有 `gpt-5.4-mini`、`gpt-5.2`。
之後若 `docker compose pull` 升級了 image,可以再往上試 `gpt-5.5`。

### 把 codex-acp 的真正錯誤印出來

OpenAB 預設 log level 看不到 codex-acp 回的錯誤 body。要 debug 時,把
`docker-compose.yml` 裡那段註解掉的 `environment: RUST_LOG=...` 取消註解,然後
`docker compose up -d` 重建容器。log 會多出 `acp_send` / `acp_recv` 行,
`-32603` 的 `data.message` 欄位就是真正的錯誤原因。debug 完記得再註解回去。

### Bot 線上但完全沒反應(連 emoji 都沒出現)

依序檢查:Privileged Intents 兩個都開了沒(Developer Portal → Bot)、是不是
從下拉選單選 bot(藍色 highlight)而非純打字、頻道有沒有在 `allowed_channels`
內、DM 模式下 `allow_dm` 是否為 `true`。

## 進階

### 啟用 Codex 的圖像生成 + 上傳回 Discord

OpenAB 只 stream 文字,Codex 要把生成的圖丟回 Discord 必須自己呼叫 Discord
REST API。詳見 `../docs/codex.md`("Sending Generated Images Back to Discord")。

最簡作法 — 重用同一個 bot token:

1. 在 `config.toml` 的 `[agent]` 區塊加入 env passthrough(保留既有的 model 覆寫):
   ```toml
   [agent]
   command = "codex-acp"
   args = ["-c", "model=\"gpt-5.4\""]
   working_dir = "/home/node"
   env = { DISCORD_FILE_BOT_TOKEN = "${DISCORD_BOT_TOKEN}" }
   ```
2. `docker compose restart openab`
3. 啟用 image generation:
   ```bash
   docker compose exec openab codex features enable image_generation
   ```

生產環境建議另外開一個只有 `Send Messages` + `Attach Files` 權限的 "File
Deliverer" bot,token 放在 `.env` 的 `DISCORD_FILE_BOT_TOKEN`。

### Auto-review approval policy

Codex 在 OpenAB 這種長駐 agent 環境裡建議用 auto-review:

```bash
docker compose exec openab sh -c 'cat >> /home/node/.codex/config.toml <<EOF

[sandbox]
approval_policy = "auto-review"
EOF'
docker compose restart openab
```

詳見 `../docs/codex.md`("Approval Policy & Auto-review")。

## 設定參考

完整 `config.toml` 欄位:[`../wiki/config/config-reference.md`](../wiki/config/config-reference.md)

Discord adapter 細節:[`../wiki/adapters/discord.md`](../wiki/adapters/discord.md)

Codex agent 細節:[`../docs/codex.md`](../docs/codex.md)
