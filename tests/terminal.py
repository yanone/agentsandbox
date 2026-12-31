# Copyright 2026 Yanone
# SPDX-License-Identifier: GPL-3.0-or-later
"""Uses `box run` and `shell` on a real terminal, as root in the test container."""
import os
import pty
import subprocess
import sys
import time


def start(*args):
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir("/home/tester/other")
        os.execvp("runuser", ["runuser", "-u", "tester", "--", "box", *args])
    return pid, fd


def running(text):
    return subprocess.run(["pgrep", "-f", text], stdout=subprocess.DEVNULL).returncode == 0


def wait(condition):
    end = time.time() + 15
    while not condition():
        if time.time() > end:
            sys.exit(f"timeout in {sys.argv[1]}")
        time.sleep(0.1)


what = sys.argv[1]
if what == "shell":
    pid, fd = start("shell", "two")
    time.sleep(2)
    os.write(fd, b"sleep 77\x35\n")
    wait(lambda: running("sleep 77[5]"))
    os.write(fd, b"\x03")
    wait(lambda: not running("sleep 77[5]"))
    os.write(fd, b"touch ~/still-here; exit\n")
    wait(lambda: os.path.exists("/var/lib/agentsandbox/two/home/still-here"))
    if b"no job control" in os.read(fd, 65536):
        sys.exit("no job control")
elif what == "early":
    # As root, so that the signal reaches box itself and nothing else.
    os.chdir("/")
    for i in range(24):
        p = subprocess.Popen(["/usr/local/bin/box", "run", "two", "sleep", "772"], stdin=subprocess.DEVNULL)
        if i % 2:  # the moment systemd-run appears
            while subprocess.run(["pgrep", "-P", str(p.pid), "systemd-run"], stdout=subprocess.DEVNULL).returncode:
                if p.poll() is not None:
                    sys.exit("ended by itself")
        else:
            time.sleep(0.1 + i * 0.015)
        begin = time.time()
        p.terminate()
        p.wait()
        if time.time() - begin > 5:
            sys.exit(f"round {i} took {time.time() - begin:.0f} s")
    time.sleep(1)
    if running("^sleep 77[2]"):
        sys.exit("a command survived")
else:
    pid, fd = start("run", "two", "sleep", "774")
    wait(lambda: running("^sleep 77[4]"))
    if what == "close":
        os.close(fd)
    else:
        os.write(fd, b"\x03")
    wait(lambda: not running("^sleep 77[4]"))
