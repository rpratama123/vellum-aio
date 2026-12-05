#!/usr/bin/env python3
"""Drive the normal Docker Console setup with a disposable credential."""
import io
import os
import re
import sys
from uuid import uuid4

import pexpect

command = os.environ.get("CONTAINER_ENGINE", "docker")
container = sys.argv[1]
fake_key = os.environ.get("VELLUM_AIO_TEST_KEY") or "fixture-" + uuid4().hex
child = pexpect.spawn(command, ["exec", "-it", container, "vellum-aio", "setup"],
                      encoding="utf-8", timeout=180)
transcript = io.StringIO()
child.logfile_read = transcript
mode = sys.argv[2] if len(sys.argv) > 2 else "custom"


def pick(label):
    child.expect(r"(?m)^  (\d+)\) " + re.escape(label) + r"\r?\n")
    number = child.match.group(1)
    child.expect_exact("Enter a number")
    child.sendline(number)


child.expect_exact("Assistant name")
child.sendline("Local Test")
child.expect_exact("Choose a provider:")
if mode == "default":
    pick("OpenRouter")
    child.expect_exact("Model ID")
    child.sendline("openai/gpt-5-mini")
elif mode == "anthropic":
    pick("Anthropic")
    child.expect_exact("Model ID")
    child.sendline("claude-haiku-5-5")
elif mode == "deepseek":
    pick("DeepSeek (live catalog)")
elif mode == "zai":
    pick("Z.ai (published preset)")
else:
    pick("Custom OpenAI-compatible endpoint")
    child.expect_exact("OpenAI-compatible base URL")
    child.sendline("http://127.0.0.1:18999/v1")
    child.expect_exact("Model ID")
    child.sendline("aio-fixture-model")

child.expect_exact("Provider API key (hidden")
rejected_key = "fixture-rejected-key"
child.sendline({"deepseek": rejected_key, "keyless": ""}.get(mode, fake_key))
if mode == "deepseek":
    child.expect_exact("Retry key")
    child.sendline(fake_key)
    child.expect_exact("Choose a model from your DeepSeek catalog")
    pick("DeepSeek V4 Pro (deepseek-v4-pro)")
elif mode == "zai":
    child.expect_exact("Choose a model from the published Z.ai preset")
    pick("GLM-5.3 (glm-5.3)")

if child.expect_exact([pexpect.EOF, "Retry key"]) != 0:
    child.sendline("")
    child.expect(pexpect.EOF)
output = child.before
child.close()
if fake_key in transcript.getvalue() or rejected_key in transcript.getvalue():
    raise SystemExit("Setup echoed a test credential")
print(output.strip())
sys.exit(child.exitstatus if child.exitstatus is not None else 1)
