---
name: discord-imagegen-deliver
description: Generate a raster image with the built-in image_gen tool and upload it back to the Discord channel or thread the request came from. Use whenever a Discord user asks you to create, draw, generate, or make an image, picture, or illustration.
---

# discord-imagegen-deliver

OpenAB streams **text only** over ACP — it does not relay image attachments back
to Discord. To deliver a generated image, Codex must upload it to the Discord
REST API itself. This skill packages that workflow.

## When to use

Use this skill whenever a Discord user asks you to create, draw, generate, or
make an image / picture / illustration.

## Steps

1. **Find the target channel.** OpenAB prepends a `<sender_context>` JSON block
   to the user's message. Parse it: use `thread_id` if present, otherwise
   `channel_id`. That value is the Discord upload target ID.

2. **Generate the image.** Use the built-in `imagegen` skill and `image_gen`
   tool (model `gpt-image-2`). Keep the model's native output size — do **not**
   resize unless the user explicitly asks for specific dimensions.

3. **Copy to a stable path.** The tool writes output under
   `/home/node/.codex/generated_images/...`. Copy the chosen file to a stable,
   predictable path under `/home/node`, e.g. `/home/node/<short-name>.png`.

4. **Upload to Discord.** Run the helper script:

   ```sh
   sh /home/node/.codex/skills/discord-imagegen-deliver/scripts/send-discord-image.sh \
     <channel_or_thread_id> /home/node/<short-name>.png "<short caption>"
   ```

   The script reads the bot token from `DISCORD_FILE_BOT_TOKEN` (falling back to
   `DISCORD_BOT_TOKEN`). OpenAB passes `DISCORD_FILE_BOT_TOKEN` to the agent via
   `[agent].env` in `config.toml`.

5. **Report the result.** Tell the user the upload succeeded (or report the HTTP
   error verbatim if it failed).

## Rules

- **Never print or echo the Discord token value.** Reference it only through the
  environment variable.
- One image per request unless the user explicitly asks for more.
- If the helper script exits non-zero, surface the HTTP error to the user — do
  not silently retry.
- Do not delete files under `/home/node/.codex/generated_images/`; just copy.
