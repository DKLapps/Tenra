# Local stand-in for RevenueCat's API, so the probe never touches the production project.
import json, sys, re, datetime, pathlib
from http.server import BaseHTTPRequestHandler, HTTPServer
OFF = (pathlib.Path(__file__).parent / "offerings.json").read_bytes()
NOW = "2026-12-16T08:00:00Z"
class H(BaseHTTPRequestHandler):
    def out(self, body):
        self.send_response(200); self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        p = self.path.split("?")[0]
        if p.endswith("/offerings"): return self.out(OFF)
        m = re.fullmatch(r"/v1/subscribers/([^/]+)", p)
        if m:
            return self.out(json.dumps({"request_date": NOW, "request_date_ms": 1797408000000, "subscriber": {
                "entitlements": {}, "first_seen": NOW, "last_seen": NOW, "management_url": None, "non_subscriptions": {},
                "original_app_user_id": m.group(1), "original_application_version": None, "original_purchase_date": None,
                "other_purchases": {}, "subscriptions": {}}}).encode())
        if p.endswith("product_entitlement_mapping"):
            return self.out(json.dumps({"product_entitlement_mapping": {k: {"product_identifier": k, "entitlements": ["pro"]}
                for k in ("tenra.pro.annual", "tenra.pro.monthly", "tenra.pro.lifetime")}}).encode())
        self.out(b"{}")
    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0)); self.out(b"{}")
    def log_message(self, f, *a): print(self.command, self.path.split("?")[0], file=sys.stderr, flush=True)
HTTPServer(("127.0.0.1", 8787), H).serve_forever()
