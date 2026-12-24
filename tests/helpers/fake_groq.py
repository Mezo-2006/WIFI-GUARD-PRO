# Fake Groq API for tests/test_gui_chat.sh: GET /models, POST /chat/completions (streams 4 tokens;
# with "tools" in the request it plays a short Detective investigation).
# Usage: python3 fake_groq.py PORT FILE_TO_SAVE_THE_LAST_REQUEST_BODY
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
class H(BaseHTTPRequestHandler):
    def log_message(self,*a): pass
    def do_GET(self):
        if self.headers.get("Authorization") != "Bearer gsk_goodgoodgoodgoodgood1234":
            self.send_response(401); self.send_header("Content-Type","application/json"); self.end_headers(); self.wfile.write(b'{"error":{"message":"Invalid API Key"}}'); return
        b=json.dumps({"data":[{"id":"llama-3.1-8b-instant","active":True},{"id":"whisper-large-v3","active":True},{"id":"llama-3.3-70b-versatile","active":True}]}).encode()
        self.send_response(200); self.send_header("Content-Type","application/json"); self.send_header("Content-Length",str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_POST(self):
        n=int(self.headers.get("Content-Length",0)); body=json.loads(self.rfile.read(n))
        open(sys.argv[2],"w").write(json.dumps(body))
        if "tools" in body and body["tools"][0]["function"]["name"]=="set_rules":  # the Sentinel
            args={"reply":"Watching.","rules":[{"metric":"score","when":"below","value":101,"seconds":1,"message":"Score alarm"},{"metric":"rm -rf","when":"above","value":1,"seconds":1,"message":"junk"}]}
            b=json.dumps({"choices":[{"message":{"tool_calls":[{"id":"s","type":"function","function":{"name":"set_rules","arguments":json.dumps(args)}}]}}]}).encode()
            self.send_response(200); self.send_header("Content-Type","application/json"); self.send_header("Content-Length",str(len(b))); self.end_headers(); self.wfile.write(b); return
        if "tools" in body:  # the Detective: dns, a too-early verdict, two more tests, then the verdict
            done=sum(m["role"]=="tool" for m in body["messages"])
            name=["check_dns","close_case","check_router","check_internet","close_case"][min(done,4)]
            args={"culprit":"dns","headline":"DNS is broken","confidence":90} if name=="close_case" else {"why":"next"}
            b=json.dumps({"choices":[{"message":{"content":"","tool_calls":[{"id":"c%d"%done,"type":"function","function":{"name":name,"arguments":json.dumps(args)}}]}}]}).encode()
            self.send_response(200); self.send_header("Content-Type","application/json"); self.send_header("Content-Length",str(len(b))); self.end_headers(); self.wfile.write(b); return
        self.send_response(200); self.send_header("Content-Type","text/event-stream"); self.end_headers()
        for w in ["Your ","connection ","is ","fine."]:
            self.wfile.write(("data: "+json.dumps({"choices":[{"delta":{"content":w}}]})+"\n\n").encode()); self.wfile.flush()
        self.wfile.write(b"data: [DONE]\n\n")
HTTPServer(("127.0.0.1",int(sys.argv[1])),H).serve_forever()
