#!/usr/bin/env python3
"""Calls tools of RevenueCat's MCP server (mcp.revenuecat.ai) from GitHub Actions.

For work the REST API does not cover, chiefly paywalls: `get-paywall`,
`render-paywall-screenshot`, `edit-paywall-ai` (a draft), `publish-paywall`. Cloud sessions of
Claude cannot reach RevenueCat themselves, so they dispatch .github/workflows/revenuecat-mcp.yml
and read its log (docs/asc.md, the table of what is reached from where).

The key comes in REVENUECAT_MCP_KEY (the workflow fills it from REVENUECAT_METRICS_KEY by default, a
v2 secret key that can edit paywalls). It is never printed. What paywalls say is public (every user of the app sees it), so the
log shows the tools' text; pictures go to --out (an artifact) and, with RC_MCP_PRINT_IMAGES, to the
log as base64 lines "B64 <file> <chunk>", since cloud sessions can't download artifacts.

    python3 appstore/rc_mcp.py tools
    python3 appstore/rc_mcp.py call get-paywall --args '{"project_id": "proj3c40e272"}'
    python3 appstore/rc_mcp.py batch <calls>.json [--out DIR]

A batch file is a JSON list of {"tool": name, "arguments": {...}}; it stops at the first error.
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import re
import time
import pathlib
import sys
import urllib.error
import urllib.request

URL = os.environ.get("REVENUECAT_MCP_URL", "https://mcp.revenuecat.ai/mcp")
PROTOCOL = "2025-03-26"


class McpError(Exception):
    pass


class Client:
    def __init__(self, key: str):
        self.key = key
        self.session: str | None = None
        self.next_id = 1

    def _post(self, payload: dict) -> dict | None:
        headers = {
            "Authorization": f"Bearer {self.key}",
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
            "MCP-Protocol-Version": PROTOCOL,
            "User-Agent": "tenra-actions/1 (+https://github.com/DKLapps/Tenra)",
        }
        if self.session:
            headers["Mcp-Session-Id"] = self.session
        req = urllib.request.Request(URL, data=json.dumps(payload).encode(), headers=headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=300) as resp:
                sid = resp.headers.get("Mcp-Session-Id")
                if sid:
                    self.session = sid
                body = resp.read().decode("utf-8", "replace")
                ctype = resp.headers.get("Content-Type", "")
        except urllib.error.HTTPError as e:
            text = e.read().decode("utf-8", "replace")[:2000]
            raise McpError(f"HTTP {e.code}: {text}") from None
        if "id" not in payload or not body.strip():
            return None
        if "text/event-stream" in ctype:
            found = None
            for line in body.splitlines():
                if line.startswith("data:"):
                    data = line[5:].strip()
                    if not data:
                        continue
                    msg = json.loads(data)
                    if msg.get("id") == payload["id"]:
                        found = msg
            if found is None:
                raise McpError(f"no reply in the event stream: {body[:500]}")
            return found
        return json.loads(body)

    def request(self, method: str, params: dict | None = None) -> dict:
        payload = {"jsonrpc": "2.0", "id": self.next_id, "method": method, "params": params or {}}
        self.next_id += 1
        reply = self._post(payload)
        if reply is None:
            raise McpError(f"{method}: empty reply")
        if "error" in reply:
            raise McpError(f"{method}: {json.dumps(reply['error'], ensure_ascii=False)}")
        return reply.get("result", {})

    def start(self) -> None:
        self.request("initialize", {
            "protocolVersion": PROTOCOL,
            "capabilities": {},
            "clientInfo": {"name": "tenra-actions", "version": "1"},
        })
        self._post({"jsonrpc": "2.0", "method": "notifications/initialized"})


def show(result: dict, out: pathlib.Path, label: str) -> bool:
    """Prints a tool result; saves pictures. Returns False when the tool reported an error."""
    n = 0
    for part in result.get("content", []):
        kind = part.get("type")
        if kind == "text":
            print(part.get("text", ""))
        elif kind == "image":
            n += 1
            ext = (part.get("mimeType") or "image/png").split("/")[-1]
            path = out / f"{label}-{n}.{ext}"
            raw = part.get("data", "")
            path.write_bytes(base64.b64decode(raw))
            print(f"[picture saved: {path.name}]")
            if os.environ.get("RC_MCP_PRINT_IMAGES"):
                # Artifacts can't be fetched from a cloud session; the picture goes to the log.
                for k in range(0, len(raw), 8000):
                    print(f"B64 {path.name} {raw[k:k + 8000]}")
        else:
            print(json.dumps(part, ensure_ascii=False)[:4000])
    if "structuredContent" in result and not result.get("content"):
        print(json.dumps(result["structuredContent"], ensure_ascii=False, indent=1))
    return not result.get("isError", False)


ASYNC_AI = {"edit-paywall-ai", "create-paywall-ai"}


def wait_for_task(client: Client, result: dict, out: pathlib.Path, label: str) -> bool:
    """Polls get-paywall-ai-task (counting polls, up to ~20 minutes) until the AI task ends."""
    text = json.dumps(result, ensure_ascii=False)
    m = re.search(r'(?:task_id\W{1,6}|Task: )([A-Za-z0-9_-]{6,64})', text)
    if not m:
        print("::warning::no task_id in the reply; not waiting.")
        return True
    task = m.group(1)
    for n in range(80):
        time.sleep(15)
        reply = client.request("tools/call", {"name": "get-paywall-ai-task", "arguments": {"task_id": task}})
        body = json.dumps(reply, ensure_ascii=False).lower()
        if "status: running" in body or "status: queued" in body:
            continue
        print(f"----- task {task} after {n + 1} polls")
        show(reply, out, f"{label}-task")
        return "status: failed" not in body
    print(f"::error::task {task} still running after 80 polls")
    return False


def main() -> int:
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("tools")
    c = sub.add_parser("call")
    c.add_argument("tool")
    c.add_argument("--args", default="{}")
    b = sub.add_parser("batch")
    b.add_argument("file")
    p.add_argument("--out", default="rc-mcp-out")
    a = p.parse_args()

    key = os.environ.get("REVENUECAT_MCP_KEY", "").strip()
    if not key:
        print("REVENUECAT_MCP_KEY is not set: a RevenueCat v2 secret key with Project configuration "
              "read and write (docs/asc.md).", file=sys.stderr)
        return 2
    out = pathlib.Path(a.out)
    out.mkdir(parents=True, exist_ok=True)

    client = Client(key)
    try:
        client.start()
        if a.cmd == "tools":
            for tool in client.request("tools/list").get("tools", []):
                print(f"## {tool['name']}")
                print(tool.get("description", "").strip())
                print(json.dumps(tool.get("inputSchema", {}), ensure_ascii=False))
                print()
            return 0
        if a.cmd == "call":
            calls = [{"tool": a.tool, "arguments": json.loads(a.args)}]
        else:
            calls = json.loads(pathlib.Path(a.file).read_text(encoding="utf-8"))
        for i, call in enumerate(calls, 1):
            print(f"===== {i}/{len(calls)} {call['tool']}")
            result = client.request("tools/call", {"name": call["tool"], "arguments": call.get("arguments", {})})
            if not show(result, out, f"{i:02d}-{call['tool']}"):
                print(f"::error::{call['tool']} reported an error; stopping.")
                return 1
            if call["tool"] in ASYNC_AI and not wait_for_task(client, result, out, f"{i:02d}"):
                return 1
        return 0
    except McpError as e:
        print(f"::error::{e}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
