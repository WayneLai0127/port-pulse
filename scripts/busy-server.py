"""busy-server.py <port>: listens on 127.0.0.1 but never accepts, like a dev server that is stuck in a long task."""
import socket
import sys
import time

server = socket.socket()
server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
server.bind(("127.0.0.1", int(sys.argv[1])))
server.listen(4)
while True:
    time.sleep(60)
