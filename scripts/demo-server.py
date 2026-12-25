"""demo-server.py <port> <kind>: a server on 127.0.0.1 for recordings.

plain       serves until it is stopped, also as "list"
busy        listens but never accepts, like a dev server that is stuck in a long task
stubborn    ignores the polite stop signal
supervised  a parent restarts it whenever it stops
workers     shares its socket with three worker processes, and takes them along when it stops
replaced    is replaced by an identical server after 6 seconds
"""
import os
import signal
import socket
import sys
import time


def listen(port):
    server = socket.socket()
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(("127.0.0.1", port))
    server.listen(16)
    return server


def say(text):
    # Whole lines in one write, because the app writes to the same log.
    os.write(1, (text + "\n").encode())


def serve(port, kind):
    if kind == "stubborn":
        signal.signal(signal.SIGTERM, lambda *_: say(f"demo server {os.getpid()} ignored SIGTERM"))
    server = listen(port)
    if kind == "workers":
        workers = []
        for _ in range(3):
            pid = os.fork()
            if pid == 0:
                while True:
                    time.sleep(60)
            workers.append(pid)

        def stop(*_):
            say(f"demo server {os.getpid()} got SIGTERM and stops its workers")
            for worker in workers:
                os.kill(worker, signal.SIGKILL)
            os._exit(0)

        signal.signal(signal.SIGTERM, stop)
    while True:
        if kind == "busy":
            time.sleep(60)
        else:
            connection, _ = server.accept()
            connection.close()


def supervise(port, kind):
    """Starts servers as children, so that this parent is not on the port itself."""
    child = 0

    def stop(*_):
        if child:
            os.kill(child, signal.SIGKILL)
        os._exit(0)

    signal.signal(signal.SIGTERM, stop)
    while True:
        child = os.fork()
        if child == 0:
            signal.signal(signal.SIGTERM, signal.SIG_DFL)
            serve(port, "plain")
        say(f"demo supervisor started server {child}")
        if kind == "replaced":
            time.sleep(6)
            os.kill(child, signal.SIGKILL)
            say(f"demo supervisor replaced server {child}")
            kind = "supervised"
        os.waitpid(child, 0)
        time.sleep(0.2)


port, kind = int(sys.argv[1]), sys.argv[2]
(supervise if kind in ("supervised", "replaced") else serve)(port, kind)
