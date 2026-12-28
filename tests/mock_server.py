import http.server, json, sys
LOG = sys.argv[2]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send(self, code, obj):
        b = json.dumps(obj).encode(); self.send_response(code); self.send_header("Content-Type","application/json"); self.send_header("Content-Length",str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        open(LOG,"a").write(f"GET {self.path}\n")
        if self.path == "/api/tags": self.send(200, {"models":[{"name":"llama3:8b","size":4700000000},{"name":"qwen2:1.5b","size":934000000},{"name":"bad name;rm","size":1}]})
        elif self.path == "/api/ps": self.send(200, {"models":[{"name":"llama3:8b"}]})
        else: self.send(404, {})
    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0)); body = json.loads(self.rfile.read(n) or b"{}")
        open(LOG,"a").write(f"POST {self.path} auth={'yes' if self.headers.get('Authorization')=='Bearer sk-test-key' else 'NO'} body={json.dumps(body)}\n")
        p = body["messages"][0]["content"]
        if self.path == "/api/chat": self.send(200, {"message":{"role":"assistant","content":f"Mock Ollama ({body['model']}) says: {p}"}})
        elif self.path == "/v1/chat/completions":
            if self.headers.get("Authorization") != "Bearer sk-test-key": self.send(401, {"error":{"message":"bad key"}})
            else: self.send(200, {"choices":[{"message":{"content":f"Mock OpenAI ({body['model']}) says: {p}"}}]})
        else: self.send(404, {})
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
open(sys.argv[1],"w").write(str(srv.server_address[1])); srv.serve_forever()
