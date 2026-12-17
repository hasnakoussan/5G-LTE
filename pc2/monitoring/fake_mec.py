from http.server import BaseHTTPRequestHandler, HTTPServer
import random

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/metrics":
            lat_urllc = round(random.uniform(3.5, 6.2), 2)
            lat_embb = round(random.uniform(45.0, 120.0), 2)
            body = (
                f"# TYPE elf_urllc_latency_ms gauge\nelf_urllc_latency_ms {lat_urllc}\n"
                f"# TYPE elf_embb_latency_ms gauge\nelf_embb_latency_ms {lat_embb}\n"
                f"# TYPE elf_sdn_priority_active gauge\nelf_sdn_priority_active 1\n"
                f"# TYPE elf_alerts_total counter\nelf_alerts_total 3\n"
            )
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(body.encode())

HTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
