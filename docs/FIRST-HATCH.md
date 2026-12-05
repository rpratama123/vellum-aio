# First hatch

From the Unraid Docker Console, run `vellum-aio setup`. Enter a display name, choose a provider, optionally enter the provider's model ID, and enter its API key at the hidden prompt. The setup registers the host guardian and verifies that Vellum can read the saved credential. Check `vellum-aio status` for `READY`.

The provider menu includes **DeepSeek (live catalog)** and **Z.ai (published preset)**. Enter a first-party API key at the hidden prompt and pick a model from the list. DeepSeek loads the live catalog for the key. Z.ai uses its Standard API preset, and you can verify your access to a particular model with **Test model** in Providers after hatch. Setup saves the catalog, any known token limits, and the selected model as the active profile.

For **Custom OpenAI-compatible endpoint**, enter the base URL as seen from the container, including the API path when required. Enter a model ID and supply its key or press Enter for a keyless server. Use the container's loopback address when the provider runs in the same network namespace. The menu also includes the fixed-model providers from the upstream CLI.

You can interrupt at the prompts and run setup again. Once initialization starts writing state, interruptions may require repair. See [troubleshooting](TROUBLESHOOTING.md).
