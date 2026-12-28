import http.server, sys, functools
d, portfile = sys.argv[1], sys.argv[2]
class Q(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Q, directory=d))
open(portfile, "w").write(str(srv.server_address[1])); srv.serve_forever()
