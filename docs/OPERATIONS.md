# Operations

Use `vellum-aio status` for the supervisor's state and `vellum-aio doctor` for the persisted identity and SQLite integrity checks. Use Docker logs for service errors. Test updates by stopping the container, backing up appdata and starting the approved image on the same bind. Keep the previous image digest and its matching snapshot.

For a consistent backup, stop Vellum AIO before archiving the entire appdata directory. Use a location outside appdata and keep the archive private because it contains credentials. For example, from a host shell with access to the backing files:

```sh
umask 077
tar --numeric-owner -czf /path/to/backup/vellum-aio.tar.gz -C /mnt/user/appdata/vellum-aio .
```

Restore into an empty appdata directory, retaining numeric ownership and file permissions. Start the matching image and verify `READY`, the same assistant and paired-device access before deleting the old backup.

## ChatGPT Subscription models

Vellum AIO includes GPT-6.1 Sol and GPT-6.1 Terra in the bundled model picker. OpenAI controls which models each ChatGPT account can use. Both models list a 128,000-token output limit and a 1,050,000-token total context window in the OpenAI API catalog. Subscription limits can vary. In Vellum, the context window setting is an input budget for conversation history, and the ChatGPT subscription transport leaves the output limit to OpenAI.

To pick up future models automatically, link your account using OpenAI's [Sign in with ChatGPT preview](https://developers.openai.com/siwc/token-sharing-open-source). Run this on the machine with your browser, from the repository checkout. Substitute the SSH login you use for your Unraid host.

```sh
python3 scripts/chatgpt-sign-in.py --ssh root@UNRAID_HOST
```

For a container running on the same machine as your browser, omit `--ssh`. Use `--engine podman` for Podman and `--container NAME` if you renamed the container. The callback listens only on your browser machine's loopback interface. No Caddy or container port changes are needed.

After authorizing, reload Vellum and choose a model under **Settings → Models & Services → Profiles** using **ChatGPT Subscription**. The active subscription connection now uses the signed-in account's catalog and the public Responses API. Saved profiles keep their model selections. If your account's catalog omits a saved model, choose one it offers.

Vellum AIO refreshes the account catalog every 15 minutes. To refresh it immediately, run `docker exec vellum-aio vellum-aio chatgpt refresh` on the container host, then reload Vellum. Re-run the sign-in command to renew authorization for the same account. To switch accounts, disconnect first and run sign-in with `--new-account`. Use `docker exec vellum-aio vellum-aio chatgpt disconnect` to revoke the session and clear its locally stored tokens. You can then use Vellum's built-in sign-in to return to the bundled catalog.

## DeepSeek and Z.ai model discovery

In **Settings → Models & Services → Providers**, add an **OpenAI-compatible** connection. Enter a label, the provider's API base URL, and its first-party API key. Leave **Models** blank and save.

| Provider | Base URL | Models loaded on save |
| --- | --- | --- |
| DeepSeek | https://api.deepseek.com or https://api.deepseek.com/v1 | Live models and any token limits returned by the authenticated catalog. [DeepSeek model-list API](https://api-docs.deepseek.com/api/list-models/) |
| Z.ai Standard API | https://api.z.ai/api/paas/v4 | Published GLM-5.4, GLM-5.3, GLM-5.3-Flash, and GLM-5.3-FlashX specs. The preset is a published catalog, and access can vary by key. [Z.ai Standard API](https://docs.z.ai/api-reference/introduction) |

Choose a model from that connection in **Profiles**. The discovered context limit includes both input and output, so the conversation history limit accounts for the profile's output budget. The existing profile defaults still determine how many tokens the assistant uses unless you change them.

Open a saved OpenAI-compatible connection in **Providers** to see its catalog source and model limits. **Refresh models** reloads DeepSeek's catalog or the Z.ai preset. A failed refresh shows the reason and keeps the last successful catalog and its timestamp. Models that disappear from a live catalog stay available to saved profiles with a warning. For manually entered models, you can enter or clear token limits in the same panel.

**Test model** sends a small inference request for the selected saved model, which may count toward provider usage. Its result is recorded separately from catalog refresh. Profiles show advertised limits alongside the configured token budgets.

## Usage estimates

**Settings → Usage** and the conversation inspector show USD estimates for new calls to Anthropic, DeepSeek, and the Z.ai Standard API. Estimates use reported input, output, and cache tokens. Anthropic includes model-specific rates and Haiku 5.5's long-context tier. DeepSeek uses the published peak or off-peak rate at the request time. [Anthropic pricing](https://platform.claude.com/docs/en/about-claude/pricing) · [DeepSeek pricing](https://api-docs.deepseek.com/quick_start/pricing/) · [Z.ai pricing](https://docs.z.ai/guides/overview/pricing)
