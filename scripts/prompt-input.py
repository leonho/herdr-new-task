#!/usr/bin/env python3
"""Raw-mode prompt reader for the new-task popup.

Enter or cmd+enter submits, shift+enter or alt+enter inserts a newline,
pasted newlines stay literal via bracketed paste, Esc or Ctrl-C cancels,
Ctrl-D still submits, and Tab cycles the selected code agent.
Enter-with-modifier arrives either as CSI-u (ESC[13;<mod>u, Ghostty
passthrough) or xterm modifyOtherKeys (ESC[27;<mod>;13~, herdr's pane
encoding); both are handled.

stdout carries the submitted prompt; UI echo goes to stderr (the tty).
The selected agent is written to the path passed with --agent-output, when set.
Exit codes: 0 = submit, 130 = cancel.
"""
import argparse
import os
import select
import sys
import termios
import tty

fd = sys.stdin.fileno()
PASTE_END = b"\x1b[201~"
AGENTS = ("claude", "codex", "pi")

parser = argparse.ArgumentParser()
parser.add_argument("--agent-output")
parser.add_argument("--directory")
args = parser.parse_args()


def w(s):
    sys.stderr.write(s)
    sys.stderr.flush()


def read_byte(timeout=None):
    if timeout is not None:
        r, _, _ = select.select([fd], [], [], timeout)
        if not r:
            return b""
    return os.read(fd, 1)


def read_csi():
    seq = ""
    while True:
        b = read_byte(0.25)
        if not b:
            return seq
        ch = b.decode("latin1")
        seq += ch
        if "\x40" <= ch <= "\x7e":
            return seq


def enter_modifier(seq):
    """Modifier bitmask for an Enter sequence, or None if not Enter."""
    parts = seq[:-1].split(";")
    try:
        if seq.endswith("u") and parts[0] == "13":
            return (int(parts[1]) if len(parts) > 1 and parts[1] else 1) - 1
        if seq.endswith("~") and parts[0] == "27" and len(parts) > 2 and parts[2] == "13":
            return int(parts[1]) - 1
    except ValueError:
        pass
    return None


old = termios.tcgetattr(fd)
tty.setraw(fd)
w("\x1b[?2004h")
buf = bytearray()
status = 130
agent_index = 0


def redraw():
    """Redraw the composer so the agent indicator stays in one place."""
    parts = ["\x1b[2J\x1b[H"]
    if args.directory:
        parts.extend((f"dir:  {args.directory}\r\n", "\r\n"))
    parts.extend(
        (
            "Prompt — enter: launch · shift+enter: newline · esc: cancel\r\n",
            "Agent (tab to switch):  ",
        )
    )
    for index, agent in enumerate(AGENTS):
        if index:
            parts.append("  →  ")
        if index == agent_index:
            parts.append(f"\x1b[7m {agent} \x1b[0m")
        else:
            parts.append(agent)
    parts.extend(
        (
            "\r\n(paste is safe; empty prompt opens the selected agent without one)",
            "\r\n\r\n",
            buf.decode("utf-8", "replace").replace("\n", "\r\n"),
        )
    )
    w("".join(parts))


def insert(data):
    buf.extend(data)
    w(data.decode("utf-8", "replace").replace("\n", "\r\n"))


redraw()

try:
    while True:
        b = read_byte()
        if not b or b in (b"\r", b"\n", b"\x04"):
            status = 0
            break
        if b == b"\x03":
            status = 130
            break
        if b == b"\x09":
            agent_index = (agent_index + 1) % len(AGENTS)
            redraw()
            continue
        if b in (b"\x7f", b"\x08"):
            if buf and not buf.endswith(b"\n"):
                i = len(buf) - 1
                while i > 0 and (buf[i] & 0xC0) == 0x80:
                    i -= 1
                del buf[i:]
                w("\b \b")
            continue
        if b == b"\x1b":
            nxt = read_byte(0.05)
            if not nxt:
                status = 130
                break
            if nxt in (b"\r", b"\n"):
                insert(b"\n")
                continue
            if nxt == b"O":
                read_byte(0.05)
                continue
            if nxt == b"[":
                seq = read_csi()
                if seq == "200~":
                    # Byte-wise so we stop exactly at the terminator and
                    # leave whatever follows for the main loop.
                    data = bytearray()
                    while not data.endswith(PASTE_END):
                        chunk = os.read(fd, 1)
                        if not chunk:
                            break
                        data.extend(chunk)
                    content = bytes(data[: -len(PASTE_END)]) if data.endswith(PASTE_END) else bytes(data)
                    insert(content.replace(b"\r\n", b"\n").replace(b"\r", b"\n"))
                    continue
                mod = enter_modifier(seq)
                if mod is None:
                    continue
                if mod & 8:  # cmd / super
                    status = 0
                    break
                if mod & 3:  # shift or alt
                    insert(b"\n")
                    continue
                status = 0
                break
            continue
        insert(b)
finally:
    w("\x1b[?2004l")
    # TCSANOW: TCSADRAIN can block on a pty whose master isn't reading.
    termios.tcsetattr(fd, termios.TCSANOW, old)
    w("\r\n")

if status == 0:
    if args.agent_output:
        with open(args.agent_output, "w", encoding="utf-8") as agent_file:
            agent_file.write(AGENTS[agent_index])
    sys.stdout.write(buf.decode("utf-8", "replace"))
sys.exit(status)
