#!/usr/bin/env python3
"""Minimal Regenerator 2000 MCP client (streamable HTTP/SSE)."""
import json, sys, urllib.request, urllib.error

class MCP:
    def __init__(self, port=3001, host="127.0.0.1"):
        self.url = f"http://{host}:{port}/mcp"
        self.session_id = None
        self.next_id = 0
        self._request("initialize", {
            "protocolVersion": "2024-11-05",
            "capabilities": {},
            "clientInfo": {"name": "r2000_client", "version": "1.0"},
        })
        self._notify("notifications/initialized", {})

    def _post(self, payload):
        data = json.dumps(payload).encode()
        headers = {
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
        }
        if self.session_id:
            headers["Mcp-Session-Id"] = self.session_id
        req = urllib.request.Request(self.url, data=data, headers=headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                sid = resp.headers.get("mcp-session-id")
                if sid:
                    self.session_id = sid
                return resp.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            body = e.read().decode("utf-8", "replace")
            raise RuntimeError(f"HTTP {e.code}: {body}")

    @staticmethod
    def _parse_sse(body):
        messages = []
        if not body.strip():
            return messages
        if body.lstrip().startswith("{") or body.lstrip().startswith("["):
            try:
                messages.append(json.loads(body))
                return messages
            except json.JSONDecodeError:
                pass
        cur = None
        for line in body.splitlines():
            if line.startswith("data:"):
                chunk = line[5:].lstrip()
                cur = chunk if cur is None else cur + "\n" + chunk
            elif line.strip() == "" and cur is not None:
                try:
                    messages.append(json.loads(cur))
                except json.JSONDecodeError:
                    pass
                cur = None
        if cur is not None:
            try:
                messages.append(json.loads(cur))
            except json.JSONDecodeError:
                pass
        return messages

    def _request(self, method, params):
        self.next_id += 1
        rid = self.next_id
        body = self._post({"jsonrpc": "2.0", "id": rid, "method": method, "params": params})
        msgs = self._parse_sse(body)
        for m in msgs:
            if m.get("id") == rid:
                if "error" in m:
                    raise RuntimeError(json.dumps(m["error"]))
                return m.get("result", {})
        raise RuntimeError(f"No response for {method}: {body[:500]}")

    def _notify(self, method, params):
        self._post({"jsonrpc": "2.0", "method": method, "params": params})

    def list_tools(self):
        return self._request("tools/list", {})

    def call(self, name, arguments=None):
        res = self._request("tools/call", {"name": name, "arguments": arguments or {}})
        if res.get("isError"):
            texts = [c.get("text", "") for c in res.get("content", [])]
            raise RuntimeError("Tool error: " + "\n".join(texts))
        texts = [c.get("text", "") for c in res.get("content", []) if c.get("type") == "text"]
        return "\n".join(texts)

if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=3001)
    ap.add_argument("cmd", choices=["list", "call"])
    ap.add_argument("tool", nargs="?")
    ap.add_argument("args", nargs="?", default="{}", help="JSON object or @file.json")
    ns = ap.parse_args()
    m = MCP(ns.port)
    if ns.cmd == "list":
        print(json.dumps(m.list_tools(), indent=2))
    else:
        args = json.loads(ns.args[1:]) if ns.args.startswith("@") and False else (json.load(open(ns.args[1:])) if ns.args.startswith("@") else json.loads(ns.args))
        out = m.call(ns.tool, args)
        try: print(json.dumps(json.loads(out), indent=2))
        except Exception: print(out)
