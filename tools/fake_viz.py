#!/usr/bin/env python3
"""A stand-in for the viz server's review route, for the viewer's send and chat tests (05 section 14.5, 12 section 8.3).

    python3 tools/fake_viz.py --dir <case folder> --mode <mode> --snapshot <snapshot.json> --transcripts <folder> [--deliver-after 0.5]
        [--reply <file> [--reply-after-gets 2] [--status-flow busy,idle] [--then <file>]]
        [--call-root-file <file>] [--call-fail <word>[,<word>…]] [--new-session-on-call <file>]
        [--answer-gate <file>] [--attach-fail <n>]
    python3 tools/fake_viz.py --self-test tools/fixtures/actions/review_send_cases.json
    python3 tools/fake_viz.py --self-test tools/fixtures/actions/chat_send_cases.json [--dir <work folder>]

It listens on a free port of 127.0.0.1 only, writes <dir>/vizhome/server.json (0600), answers GET /api/snapshot from
the snapshot file, POST /api/review/send as the viz server does (08 A2-A3 and 12 section 6: the sources
codeview-review and codeview-chat; the shared cases of 08 A14.5 and 12 6.10), POST /api/call-command (the
command is only made, never run), POST /api/attach and /api/attach-remove (request J 2.6: an image kept in memory
only, named by an id; the chat's send names the ids in "attachments", as viz does from L6, jsonui-cli 2.6.6; mode
old-attach answers that key as a viz before it), and "delivers" an accepted text by appending one record to the session's
transcript under <transcripts>, in the shape the viz channel leaves there. With --reply, the session then "answers":
the reply's records are appended on a later GET /api/snapshot, and the session's status follows --status-flow.
Every request is appended to <dir>/vizhome/requests.jsonl. Standard library only. Nothing here reaches a real viz
server or a real session.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOKEN = "fake-token-" + "A" * 33
TOKEN_B = TOKEN[:-1] + "B"
SOURCE = "codeview-review"
CHAT_SOURCE = "codeview-chat"
BODY_MAX = 128_000
TEXT_MAX = 20_000
ID = re.compile(r"[A-Za-z0-9_-]{8,100}")
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]")   # every control character but tab and LF (C1 too)
TAG = re.compile(r"</?channel\b", re.I)
HEAD = "Instruction from the user, sent from CodeView's review screen by the user's action (id: {id})."
CHAT_HEAD = "Prompt from the user, sent from CodeView's chat by the user's action (id: {id})."
SOURCES = {SOURCE: HEAD, CHAT_SOURCE: CHAT_HEAD}   # the source -> the first line viz puts before the text
UNKNOWN = "delivery outcome unknown; inspect the session before sending again"
NORELAY = "this session has no relay (relay: false)"
QUEUE_FULL = "earlier prompts have not been taken yet"
MODES = ("ok", "ok-queued", "no-arrive", "rotate", "token-bad", "s404-session", "s404-route", "s409", "s413", "s429",
         "s503", "s500", "undelivered", "unknown", "garbage", "timeout", "timeout-delivered", "drop-once", "refuse",
         "old-viz", "old-attach", "attach-gone")
FIXED = {"s404-session": (404, "no such session"), "s404-route": (404, "404: Not Found"),
         "s409": (409, "id already used for different content"), "s413": (413, "too large"), "s429": (429, QUEUE_FULL),
         "s503": (503, "review sending is unavailable"), "s500": (500, "internal")}
HANG_SEC = 60
CALL_MAX_BODY = 32_768
NAME_MAX = 64
CALL_PROMPT = "fake session preface"   # the fake's fixed prompt word in the command (the real one is viz's own)
CALL_WHY = "the name cannot make a command"
# request J 2.6 (L6): an image attached to the chat's send. The answers are L6's (jsonui-cli 2.6.6: viz review_send.check
# and attachments.take, their words; the shared cases' copy is tools/fixtures/actions/chat_send_cases.json)
ATTACH_MAX = 20 * 1024 * 1024        # viz's attachments.FILE_MAX
PER_PROMPT_MAX = 10
ATTACH_ID = re.compile(r"[0-9a-f]{16}")
REVIEW_KEYS = {"id", "sessionId", "text", "source"}
KEYS_WHY = "id, sessionId, text and source are required"     # what a viz before L6 answers "attachments" (its 4 keys only)
ATTACH_MANY = "attachments: a list of at most 10"             # not a list, or 11 and more
ATTACH_FORM = "attachments: an id is 16 lowercase hex digits"  # an id of another form (a path, too)
ATTACH_TWICE = "attachments: the same id twice"
ATTACH_UNKNOWN = "no such attachment"
ATTACH_KEPT = "the attachment could not be kept"
IMAGE_EXT = {"png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp"}
MEDIA_EXT = {"image/png": "png", "image/jpeg": "jpg", "image/gif": "gif", "image/webp": "webp"}
# viz's attachments._MAGIC (its image part): an image's extension is kept only when the bytes start like one (J2b 2)
MAGIC = {"png": (b"\x89PNG\r\n\x1a\n",), "jpg": (b"\xff\xd8\xff",), "jpeg": (b"\xff\xd8\xff",), "gif": (b"GIF87a", b"GIF89a"),
         "webp": (b"RIFF",)}


# a 1 x 1 png (its 8 first bytes are png's): the self-test's two files
PNG_1X1 = bytes.fromhex("89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c489"
                        "0000000b49444154789c6360000200000500017a5eab3f0000000049454e44ae426082")


def attachment_line(rec: dict) -> str:
    """viz's ingest.attachment_line: the path, then the shown name, media type and size"""
    size = rec["size"]
    shown = f"{size} B" if size < 1024 else f"{size / 1024:.0f} KB" if size < 1024 * 1024 else f"{size / 1048576:.1f} MB"
    return f"attached: {rec['path']} ({rec['name']}, {rec['media']}, {shown})"


def transcript_dir_name(root: str) -> str:
    """Sources/Model.swift transcriptDirName: every character that is not an ASCII letter or digit becomes '-'."""
    return "".join(c if c.isascii() and c.isalnum() else "-" for c in root)


def write_private(path: str, data: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".server.json.")
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(data)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.") + f"{datetime.now(timezone.utc).microsecond // 1000:03d}Z"


class Fake:
    def __init__(self, folder: str, mode: str, snapshot: str, transcripts: str, deliver_after: float,
                 reply: str | None = None, reply_after_gets: int = 2, status_flow: list[str] | None = None,
                 then: str | None = None, call_root_file: str | None = None, call_fail: str = "",
                 new_session_on_call: str | None = None, answer_gate: str | None = None, attach_fail: int = 0):
        self.dir, self.mode, self.snapshot_path, self.transcripts = folder, mode, snapshot, transcripts
        self.deliver_after = deliver_after
        self.reply, self.reply_after_gets, self.then = reply, reply_after_gets, then
        self.status_flow = status_flow or []
        self.call_root_file, self.call_fail, self.new_session_on_call = call_root_file, call_fail, new_session_on_call
        self.answer_gate = answer_gate        # a send's 200 and a call's answer wait until this file is there (12 8.6 C22,
                                              # C28: a target picked while it posts, the command closed while it is asked for)
        self.delivered: dict | None = None    # the first session a text was delivered to (the one --reply answers for)
        self.gets_after = 0                   # GET /api/snapshot answered since that delivery
        self.replied = False
        self.added: list[dict] = []           # sessions added by --new-session-on-call
        self.vizhome = os.path.join(folder, "vizhome")
        os.makedirs(self.vizhome, exist_ok=True)
        self.accept = TOKEN_B if mode in ("rotate", "token-bad") else TOKEN
        self.lock = threading.RLock()        # re-entrant: served_snapshot holds it around append_records
        self.calls = 0                       # POST /api/call-command, counted as they come (before the gate)
        self.answers: dict[str, tuple[str, str, str, tuple, dict]] = {}   # id -> (sessionId, text, source, ids, answer)
        self.attach_fail = attach_fail       # the n-th POST /api/attach is refused (409) (J 2.6, 9)
        self.attach_calls = 0
        self.attached: dict[str, dict[str, dict]] = {}   # sessionId -> id -> the kept image's record (memory only)
        self.seen_ids: set[str] = set()
        self.timers: list[threading.Timer] = []
        self.port = 0
        self.server: ThreadingHTTPServer | None = None

    # ---------------------------------------------------------------- files
    def server_json(self, token: str) -> None:
        write_private(os.path.join(self.vizhome, "server.json"), json.dumps(
            {"pid": os.getpid(), "port": self.port, "token": token, "startedAt": int(time.time() * 1000), "version": "fake 0"}))

    def current_token(self) -> str:
        try:
            with open(os.path.join(self.vizhome, "server.json"), encoding="utf-8") as f:
                return json.load(f).get("token", "")
        except (OSError, ValueError):
            return ""

    def snapshot(self) -> dict:
        with open(self.snapshot_path, encoding="utf-8") as f:
            snap = json.load(f)
        if self.added:
            sessions = snap.setdefault("slices", {}).setdefault("sessions", [])
            sessions.extend(json.loads(json.dumps(self.added)))
        return snap

    def served_snapshot(self) -> dict:
        """GET /api/snapshot: after a delivery with --reply, the N-th GET appends the reply before it answers, and the
        session's status follows --status-flow (its first value until the N-th GET, the next ones after it)."""
        snap = self.snapshot()
        with self.lock:                      # one GET at a time from the count to the records (the reply once)
            d = self.delivered
            if d is None:
                return snap
            self.gets_after += 1
            n = self.gets_after
            if self.reply and not self.replied and n >= self.reply_after_gets:
                self.replied = True
                self.append_records(d, self.read_records(self.reply) + (self.read_records(self.then) if self.then else []))
        if self.status_flow:
            k = 0 if n <= self.reply_after_gets else min(n - self.reply_after_gets, len(self.status_flow) - 1)
            for s in snap.get("slices", {}).get("sessions", []):
                if isinstance(s, dict) and s.get("id") == d.get("id"):
                    s["status"] = self.status_flow[k]
        return snap

    @staticmethod
    def read_records(path: str) -> list[dict]:
        """JSON Lines of records as they are, or plain text: one assistant record with that text."""
        with open(path, encoding="utf-8") as f:
            text = f.read()
        lines = [x for x in text.splitlines() if x.strip()]
        try:
            recs = [json.loads(x) for x in lines]
            if lines and all(isinstance(r, dict) for r in recs):
                return recs
        except ValueError:
            pass
        return [{"type": "assistant", "timestamp": now_iso(), "isSidechain": False,
                 "message": {"role": "assistant", "content": [{"type": "text", "text": text.rstrip("\n")}]}}]

    def append_records(self, session: dict, recs: list[dict]) -> None:
        path = self.transcript(session)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with self.lock, open(path, "a", encoding="utf-8") as f:
            for r in recs:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")

    def session(self, sid: str) -> dict | None:
        try:
            rows = self.snapshot().get("slices", {}).get("sessions", [])
        except (OSError, ValueError):
            return None
        return next((s for s in rows if isinstance(s, dict) and s.get("id") == sid), None)

    def record(self, entry: dict) -> None:
        with self.lock, open(os.path.join(self.vizhome, "requests.jsonl"), "a", encoding="utf-8") as f:
            f.write(json.dumps(entry, ensure_ascii=False) + "\n")

    def transcript(self, session: dict) -> str:
        return os.path.join(self.transcripts, transcript_dir_name(session.get("cwd") or ""), session["id"] + ".jsonl")

    def deliver(self, session: dict, mid: str, text: str, source: str, recs: list | None = None) -> None:
        # the real channel.py always tags sender="jui_viz_page" (12 8.3); the first line says which source it was.
        # L6 (viz Router.send, then send_prompt): the text after a blank line when it has any, then one line per image;
        # with no text, the images' lines right after the first line, no blank line
        lines = [attachment_line(r) for r in recs or []]
        full = SOURCES[source].format(id=mid) + ("\n\n" + text if text.strip() else "")
        if lines:
            full = "\n".join([full.rstrip(), *lines]).strip()
        content = '<channel source="plugin:jui-viz:jui-viz" sender="jui_viz_page">\n' + full + "\n</channel>"
        if self.mode == "ok-queued":
            rec = {"type": "attachment", "timestamp": now_iso(), "attachment": {
                "type": "queued_command", "commandMode": "prompt",
                "origin": {"kind": "channel", "server": "plugin:jui-viz:jui-viz"}, "prompt": content}}
        else:
            rec = {"type": "user", "isMeta": True, "timestamp": now_iso(),
                   "origin": {"kind": "channel", "server": "plugin:jui-viz:jui-viz"},
                   "message": {"role": "user", "content": content}}
        path = self.transcript(session)
        with self.lock:
            if self.delivered is None:
                self.delivered, self.gets_after = dict(session), 0

        def write():
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with self.lock, open(path, "a", encoding="utf-8") as f:
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")
        if self.deliver_after <= 0:
            write()
        else:
            t = threading.Timer(self.deliver_after, write)
            t.daemon = True
            self.timers.append(t)
            t.start()

    # ---------------------------------------------------------------- the route
    def checks(self, h: "Handler") -> tuple[int, str, dict] | None:
        """Host, Origin and the token, in viz's order (prompt_checks); None when they pass."""
        own = f"127.0.0.1:{self.port}"
        if h.headers.get("Host") != own:
            return 403, "host must be the page's own", {}
        if h.headers.get("Origin") != f"http://{own}":
            return 403, "origin must be the page's own", {}
        if h.headers.get("X-Jui-Viz-Token") != self.accept:
            if self.mode == "rotate":
                self.server_json(TOKEN_B)
            return 401, "unauthorized", {}
        return None

    def review(self, h: "Handler", raw: bytes) -> tuple[int, str | dict | None, dict]:
        """(status, body, extra headers); a None body with status 0 means: answer nothing (hang or drop)."""
        refused = self.checks(h)
        if refused is not None:
            return refused
        if self.mode in FIXED:
            return FIXED[self.mode][0], FIXED[self.mode][1], {}
        if self.mode == "garbage":
            return 200, "not json", {"raw": True}
        if (h.headers.get("Content-Type") or "").split(";")[0].strip() != "application/json":
            return 415, "application/json only", {}
        if len(raw) > BODY_MAX:
            return 413, "too large", {}
        try:
            body = json.loads(raw.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return 400, "not json", {}
        if not isinstance(body, dict):
            return 400, "not a JSON object", {}
        # the keys: "attachments" is the chat's only (L6; the review's send has the four keys, 08 A14.5 "an extra
        # key"); old-attach: a viz before L6 (2.6.5) knows the four keys only
        if not (set(body) == REVIEW_KEYS or (self.mode != "old-attach" and set(body) == REVIEW_KEYS | {"attachments"}
                                             and body["source"] == CHAT_SOURCE)):
            return 400, KEYS_WHY, {}
        mid, sid, text, src = body["id"], body["sessionId"], body["text"], body["source"]
        ids = body.get("attachments") or []
        if not isinstance(mid, str) or not ID.fullmatch(mid):
            return 400, "invalid id", {}
        if not isinstance(src, str) or src not in SOURCES or (self.mode == "old-viz" and src != SOURCE):
            return 400, "unknown source", {}   # old-viz: a viz before 12 section 6 knows the review's source only
        if not isinstance(sid, str) or not sid or len(sid) > 100:
            return 400, "invalid sessionId", {}
        if "attachments" in body:              # L6's order and words (viz review_send.check)
            if not isinstance(ids, list) or len(ids) > PER_PROMPT_MAX:
                return 400, ATTACH_MANY, {}
            if any(not isinstance(x, str) or not ATTACH_ID.fullmatch(x) for x in ids):
                return 400, ATTACH_FORM, {}
            if len(set(ids)) != len(ids):
                return 400, ATTACH_TWICE, {}
        if not isinstance(text, str) or (not text.strip() and not ids) or len(text) > TEXT_MAX:
            return 400, "text must contain 1 to 20000 characters", {}
        if CONTROL.search(text):
            return 400, "text contains a control character", {}
        if TAG.search(text):
            return 400, "text must not contain a channel tag", {}
        with self.lock:
            known = self.answers.get(mid)
            first = mid not in self.seen_ids
            self.seen_ids.add(mid)
        key = (sid, text, src, tuple(ids))     # L6: the ids are in the reservation's hash only when there are some
        if self.mode == "timeout-delivered":
            session = self.session(sid)
            if first and session is not None:
                self.deliver(session, mid, text, src, self.take(sid, ids) or [])
                with self.lock:
                    self.answers[mid] = (*key, self.sent(mid, sid, src))
            return 0, None, {"hang": True}
        if self.mode == "timeout":
            return 0, None, {"hang": True}
        if known is not None:                 # the earlier result is looked at before the take (L6)
            if known[:4] != key:
                return 409, "id already used for different content", {}
            return 200, known[4], {}
        session = self.session(sid)
        if session is None or session.get("status") == "ended":
            return 404, "no such session", {}
        if self.mode == "attach-gone":        # J2c: viz no longer keeps the files (removed, or viz started again)
            with self.lock:
                self.attached.pop(sid, None)
        recs = self.take(sid, ids)
        if recs is None:
            return 404, ATTACH_UNKNOWN, {}
        if self.mode == "undelivered":
            answer = {**self.sent(mid, sid, src), "ok": False, "state": "undelivered", "error": QUEUE_FULL}
        elif self.mode == "unknown":
            answer = {**self.sent(mid, sid, src), "ok": False, "state": "unknown", "error": UNKNOWN}
        elif not session.get("relay"):
            answer = {**self.sent(mid, sid, src), "ok": False, "state": "undelivered", "error": NORELAY}
        else:
            answer = self.sent(mid, sid, src)
            if self.mode != "no-arrive":
                self.deliver(session, mid, text, src, recs)
        with self.lock:
            self.answers[mid] = (*key, answer)
        if self.mode == "drop-once" and first:
            return 0, None, {"drop": True}
        self.wait_gate()
        return 200, answer, {}

    def wait_gate(self, n: int = 0) -> None:
        """until the gate file is made (any answer), or <gate>.<n> for the n-th call-command alone (C28)"""
        if self.answer_gate:
            end = time.time() + 30                # the runner makes the file at a PAUSE; 30 s at most
            one = f"{self.answer_gate}.{n}" if n else None
            while not (os.path.exists(self.answer_gate) or (one and os.path.exists(one))) and time.time() < end:
                threading.Event().wait(0.02)

    def take(self, sid: str, ids: list) -> list | None:
        """the kept images of these ids (viz's attachments.take: they stay kept after the send); None when one is not
        known (404 no such attachment)"""
        with self.lock:
            kept = self.attached.get(sid, {})
            if any(x not in kept for x in ids):
                return None
            return [kept[x] for x in ids]

    # ---------------------------------------------------------------- the chat's images (J 2.6)
    def attach(self, h: "Handler", raw: bytes) -> tuple[int, str | dict, dict]:
        """POST /api/attach: one image as octet-stream; the session, its name (percent-encoded) and its media type in
        headers. Kept in memory only (never written) and answered {id, name, media, size}, as viz's api_attach."""
        refused = self.checks(h)
        if refused is not None:
            return refused
        if (h.headers.get("Content-Type") or "").split(";")[0].strip() != "application/octet-stream":
            return 415, "application/octet-stream only", {}
        if len(raw) > ATTACH_MAX:
            return 413, "file too large", {}
        sid = h.headers.get("X-Jui-Viz-Session", "")
        session = self.session(sid)
        if session is None or session.get("status") == "ended":
            return 404, "no such session", {}
        if not session.get("relay"):
            return 409, NORELAY, {}
        with self.lock:
            self.attach_calls += 1
            n = self.attach_calls
        self.wait_gate()                      # J2b 1 (T-IM-17): an attach held open, so the send stays posting
        if self.attach_fail and n == self.attach_fail:
            return 409, ATTACH_KEPT, {}
        name = urllib.parse.unquote(h.headers.get("X-Jui-Viz-Name", ""), errors="replace")
        media = h.headers.get("X-Jui-Viz-Media", "")
        shown = "".join(ch for ch in re.split(r"[/\\]", name)[-1] if ch.isprintable()).strip()
        ext = shown.rsplit(".", 1)[-1].lower() if "." in shown else ""
        ext = ext if ext in IMAGE_EXT else MEDIA_EXT.get(media, "")
        if ext in MAGIC and not raw[:16].startswith(MAGIC[ext]):      # viz's extension(): bytes not like the name's
            ext = "bin"
        ext = ext or "bin"
        if not shown:
            shown = f"貼り付けた画像.{ext}"
        rid = os.urandom(8).hex()
        rec = {"id": rid, "name": shown[:120], "media": IMAGE_EXT.get(ext, "application/octet-stream"), "size": len(raw),
               "path": os.path.join(self.vizhome, "uploads", sid, f"{rid}.{ext}")}
        with self.lock:
            self.attached.setdefault(sid, {})[rid] = rec
        # the id answered (the runner matches attach-remove to it), and the kind it is kept as (J2b 2)
        self.record({"kept": rid, "name": rec["name"], "media": rec["media"], "ext": ext})
        return 200, {k: rec[k] for k in ("id", "name", "media", "size")}, {}

    def attach_remove(self, h: "Handler", raw: bytes) -> tuple[int, str | dict, dict]:
        """POST /api/attach-remove: {sessionId, id}; {"ok": <it was kept>}"""
        refused = self.checks(h)
        if refused is not None:
            return refused
        try:
            body = json.loads(raw.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return 400, "not json", {}
        sid, fid = (body.get("sessionId"), body.get("id")) if isinstance(body, dict) else (None, None)
        if not isinstance(sid, str) or not isinstance(fid, str):
            return 400, "sessionId and id are required", {}
        with self.lock:
            gone = self.attached.get(sid, {}).pop(fid, None) is not None
        return 200, {"ok": gone}, {}

    @staticmethod
    def sent(mid: str, sid: str, src: str) -> dict:
        return {"id": mid, "sessionId": sid, "source": src, "ok": True, "state": "sent", "at": int(time.time() * 1000)}

    # ---------------------------------------------------------------- the call button's command
    def call_command(self, h: "Handler", raw: bytes) -> tuple[int, str | dict, dict]:
        """POST /api/call-command: the command is made and returned, nothing is run (viz's api_call_command)."""
        refused = self.checks(h)
        if refused is not None:
            return refused
        if (h.headers.get("Content-Type") or "").split(";")[0].strip() != "application/json":
            return 415, "application/json only", {}
        if len(raw) > CALL_MAX_BODY:
            return 413, "too large", {}
        try:
            body = json.loads(raw.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return 400, "not json", {}
        if not isinstance(body, dict) or not isinstance(body.get("projectId"), str):
            return 400, "projectId is required", {}
        with self.lock:
            self.calls += 1
            n = self.calls
        print(f"FAKE call n={n}", flush=True)
        self.wait_gate(n)
        # 12 8.6 C14, C27, C28: viz's answer by the call's number: --call-fail a,b,… is the 1st, the 2nd, … (the last one
        # goes on). ok: as made; numbered: as made, ending with " #<n>"; empty: spaces only; newline: a second line;
        # a status, why, old-404, old-405, broken: that failure
        words = self.call_fail.split(",") if self.call_fail else [""]
        f = words[min(n, len(words)) - 1]
        if f.isdigit():
            return int(f), "no world" if f == "503" else "internal", {}
        if f == "why":
            return 400, {"ok": False, "why": "the name\u0007 is\nnot taken"}, {}
        if f == "old-404":
            return 404, "404: Not Found", {}
        if f == "old-405":
            return 405, "Method Not Allowed", {}
        if f == "broken":
            return 200, "{broken\u0007 answer", {"raw": True}
        project = next((p for p in self.snapshot().get("slices", {}).get("projects", [])
                        if isinstance(p, dict) and p.get("id") == body["projectId"]), None)
        if project is None:
            return 404, "no such project", {}
        name, role = body.get("name", ""), body.get("role", "")
        if (not isinstance(name, str) or not isinstance(role, str) or not name.strip() or len(name) > NAME_MAX
                or CONTROL.search(name) or "\0" in role):
            return 400, {"ok": False, "why": CALL_WHY}, {}
        root = None
        if self.call_root_file:
            try:
                with open(self.call_root_file, encoding="utf-8") as f:
                    root = f.read().strip()
            except OSError:
                root = None
        if not root:
            root = os.path.expanduser(str(project.get("displayRoot") or ""))
        command = f"cd '{root}' && claude --channels plugin:jui-viz@jsonui --name={name} '{CALL_PROMPT}'"
        if f == "newline":
            command += "\necho next"
        if f == "numbered":
            command += f" #{n}"
        if f == "empty":
            command = "   "
        if self.new_session_on_call:
            with open(self.new_session_on_call, encoding="utf-8") as f:
                extra = json.load(f)
            with self.lock:
                self.added.extend(extra if isinstance(extra, list) else [extra])
        return 200, {"ok": True, "command": command, "flag": "--channels", "root": root}, {}


class Handler(BaseHTTPRequestHandler):
    fake: Fake
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):   # quiet: the requests go to requests.jsonl
        pass

    def _reply(self, status: int, body, extra: dict | None = None) -> None:
        extra = extra or {}
        if isinstance(body, dict):
            data, ctype = json.dumps(body, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8"
        elif extra.get("raw"):
            data, ctype = str(body).encode("utf-8"), "application/json; charset=utf-8"
        else:
            data, ctype = (str(body) + "\n").encode("utf-8"), "text/plain; charset=utf-8"
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        if extra.get("allow"):
            self.send_header("Allow", extra["allow"])
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(data)
        self.close_connection = True

    def _body(self) -> bytes:
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n) if n > 0 else b""

    def _note(self, raw: bytes) -> None:
        path = urllib.parse.urlsplit(self.path).path
        entry = {"method": self.command, "path": path,
                 "host": self.headers.get("Host"), "origin": self.headers.get("Origin"),
                 "token": self.headers.get("X-Jui-Viz-Token"), "contentType": self.headers.get("Content-Type"),
                 "body": raw.decode("utf-8", "replace")}
        if path == "/api/attach":            # an image: its size and sha256, and the three headers (not its bytes)
            entry["body"] = f"{len(raw)} bytes sha256={hashlib.sha256(raw).hexdigest()}"
            entry.update({"session": self.headers.get("X-Jui-Viz-Session"), "name": self.headers.get("X-Jui-Viz-Name"),
                          "media": self.headers.get("X-Jui-Viz-Media")})
        self.fake.record(entry)

    def _any(self) -> None:
        raw = self._body() if self.command != "GET" else b""
        self._note(raw)
        path = urllib.parse.urlsplit(self.path).path
        if path == "/api/snapshot":
            if self.command != "GET":
                return self._reply(405, "GET only", {"allow": "GET"})
            if self.headers.get("Origin") is not None:
                return self._reply(403, "origin must be the page's own")
            if self.headers.get("X-Jui-Viz-Token") != self.fake.current_token():
                return self._reply(401, "unauthorized")
            try:
                return self._reply(200, self.fake.served_snapshot())
            except (OSError, ValueError):
                return self._reply(500, "internal")
        if path == "/api/review/send":
            if self.command != "POST":
                return self._reply(405, "POST only", {"allow": "POST"})
            status, body, extra = self.fake.review(self, raw)
            if extra.get("hang"):
                time.sleep(HANG_SEC)
                self.close_connection = True
                return
            if extra.get("drop"):
                self.close_connection = True
                try:
                    self.connection.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
                return
            return self._reply(status, body, extra)
        if path == "/api/call-command":
            if self.command != "POST":
                return self._reply(405, "POST only", {"allow": "POST"})
            status, body, extra = self.fake.call_command(self, raw)
            return self._reply(status, body, extra)
        if path in ("/api/attach", "/api/attach-remove"):
            if self.command != "POST":
                return self._reply(405, "POST only", {"allow": "POST"})
            status, body, extra = (self.fake.attach if path == "/api/attach" else self.fake.attach_remove)(self, raw)
            return self._reply(status, body, extra)
        return self._reply(404, "404: Not Found")

    do_GET = do_POST = do_PUT = do_DELETE = do_PATCH = _any


def serve(fake: Fake) -> ThreadingHTTPServer:
    Handler.fake = fake
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    server.daemon_threads = True
    fake.server = server
    fake.port = server.server_address[1]
    fake.server_json(TOKEN)
    return server


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


# ---------------------------------------------------------------- self-test (08 A14.5)
def _subst(value, names: dict):
    if isinstance(value, str):
        for k, v in names.items():
            value = value.replace(k, v)
        return value
    if isinstance(value, dict):
        return {k: _subst(v, names) for k, v in value.items()}
    if isinstance(value, list):
        return [_subst(v, names) for v in value]
    return value


def _json_matches(want: dict, got) -> bool:
    if not isinstance(got, dict) or set(want) != set(got):
        return False
    for k, v in want.items():
        if v == "<int>":
            if not isinstance(got[k], int) or isinstance(got[k], bool):
                return False
        elif got[k] != v:
            return False
    return True


def _request(port: int, method: str, headers: dict, data: bytes | None, path: str = "/api/review/send"):
    import http.client
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
    try:
        conn.putrequest(method, path, skip_host=True, skip_accept_encoding=True)
        for k, v in headers.items():
            conn.putheader(k, v)
        if data is not None:
            conn.putheader("Content-Length", str(len(data)))
        conn.endheaders()
        if data is not None:
            conn.send(data)
        r = conn.getresponse()
        return r.status, {k.lower(): v for k, v in r.getheaders()}, r.read().decode("utf-8", "replace")
    finally:
        conn.close()


def self_test(cases_path: str, work_dir: str | None = None) -> int:
    if not os.path.isfile(cases_path):
        print("CANNOT ATTEMPT: shared cases not found", flush=True)
        return 2
    with open(cases_path, encoding="utf-8") as f:
        spec = json.load(f)
    if work_dir:                             # a folder of the caller's (kept after the test, as the cases' folders)
        work = os.path.abspath(work_dir)
        shutil.rmtree(work, ignore_errors=True)
        os.makedirs(work)
    else:
        work = tempfile.mkdtemp(prefix="fake-viz-selftest-")
    ok_sid, norelay_sid, gone_sid = ("33333333-3333-4333-8333-333333333333", "44444444-4444-4444-8444-444444444444",
                                     "e2e00000-0000-4000-8000-0000000000ff")
    base_session = {"label": "s1", "title": "t", "projectId": "p", "cwd": "/work/self-test", "status": "idle",
                    "relay": True, "prompt": True, "launch": "channels"}
    snap = os.path.join(work, "snapshot.json")
    with open(snap, "w", encoding="utf-8") as f:
        json.dump({"rev": 1, "slices": {"projects": [], "agents": [], "sessions": [
            {**base_session, "id": ok_sid}, {**base_session, "id": norelay_sid, "relay": False}]}}, f)
    transcripts = os.path.join(work, "transcripts")
    proc = subprocess.Popen([sys.executable, os.path.abspath(__file__), "--dir", work, "--mode", "ok", "--snapshot", snap,
                             "--transcripts", transcripts, "--deliver-after", "0"], stdout=subprocess.PIPE, text=True)
    failed = 0
    try:
        import select   # the first line within 10 s (a fake that never prints cannot hold the driver)
        ready, _, _ = select.select([proc.stdout], [], [], 10)
        line = proc.stdout.readline().strip() if ready else ""
        m = re.fullmatch(r"FAKE port=(\d+)", line)
        if not m:
            print(f"SELFTEST cannot start: {line!r}", flush=True)
            return 1
        port = int(m.group(1))
        with open(os.path.join(work, "vizhome", "server.json"), encoding="utf-8") as f:
            token = json.load(f)["token"]
        names = {"$PORT": str(port), "$TOKEN": token, "$OK": ok_sid, "$NORELAY": norelay_sid, "$GONE": gone_sid}
        with open(cases_path, encoding="utf-8") as f:
            has_files = "$ATT1" in f.read()
        if has_files:                       # L6's test: two files kept first through /api/attach, their ids $ATT1, $ATT2
            hs = {**_subst(spec["base"]["headers"], names), "Content-Type": "application/octet-stream",
                  "X-Jui-Viz-Session": ok_sid, "X-Jui-Viz-Name": "a.png", "X-Jui-Viz-Media": "image/png"}
            for k in ("$ATT1", "$ATT2"):
                status, _, text = _request(port, "POST", hs, PNG_1X1, path="/api/attach")
                if status != 200:
                    print(f"SELFTEST cannot keep a file: {status} {text!r}", flush=True)
                    return 1
                names[k] = json.loads(text)["id"]
        ok_transcript = os.path.join(transcripts, transcript_dir_name(base_session["cwd"]), ok_sid + ".jsonl")
        base = _subst(spec["base"], names)
        answers: dict = {}
        for n, case in enumerate(spec["cases"], 1):
            case = _subst(case, names)
            method = case.get("method", base["method"])
            headers = {k: v for k, v in {**base["headers"], **case.get("headers", {})}.items() if v is not None}
            data = None
            if method != "GET":
                if "raw" in case:
                    data = case["raw"].encode("utf-8")
                else:
                    body = {k: v for k, v in {**base["body"], **case.get("body", {})}.items() if v is not None}
                    data = json.dumps(body, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
                if "padTo" in case:
                    data += b" " * (case["padTo"] - len(data))
            status, got_headers, text = _request(port, method, headers, data)
            want, good = case["expect"], True
            good &= status == want["status"]
            if "text" in want:
                good &= text == want["text"]
            got = None
            if status == 200:
                try:
                    got = json.loads(text)
                except ValueError:
                    good = False
            answers[case["name"]] = got
            if "json" in want:
                good &= _json_matches(want["json"], got)
            if "sameAs" in want:
                good &= got == answers.get(want["sameAs"])
            for k, v in want.get("headers", {}).items():
                good &= got_headers.get(k.lower()) == v
            if "delivered" in want:
                try:
                    with open(ok_transcript, encoding="utf-8") as f:
                        lines = sum(1 for _ in f)
                except OSError:
                    lines = 0
                good &= lines == want["delivered"]
            failed += 0 if good else 1
            print(f"SELFTEST {n} {case['name']} {'ok' if good else 'ng'}", flush=True)
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
        if not work_dir:
            shutil.rmtree(work, ignore_errors=True)
    if failed:
        return 1
    print("SELFTEST all ok", flush=True)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--self-test", metavar="CASES")
    ap.add_argument("--dir")
    ap.add_argument("--mode", choices=MODES, default="ok")
    ap.add_argument("--snapshot")
    ap.add_argument("--transcripts")
    ap.add_argument("--deliver-after", type=float, default=0.5)
    ap.add_argument("--reply", metavar="FILE")
    ap.add_argument("--reply-after-gets", type=int, default=2)
    ap.add_argument("--status-flow", default="")
    ap.add_argument("--then", metavar="FILE")
    ap.add_argument("--call-root-file", metavar="FILE")
    ap.add_argument("--call-fail", default="")
    ap.add_argument("--new-session-on-call", metavar="FILE")
    ap.add_argument("--answer-gate", metavar="FILE")
    ap.add_argument("--attach-fail", type=int, default=0, metavar="N")
    a = ap.parse_args()
    if a.self_test:
        return self_test(a.self_test, a.dir)
    if not (a.dir and a.snapshot and a.transcripts):
        ap.error("--dir, --snapshot and --transcripts are required")
    def ab(x):
        return os.path.abspath(x) if x else None
    fake = Fake(os.path.abspath(a.dir), a.mode, os.path.abspath(a.snapshot), os.path.abspath(a.transcripts), a.deliver_after,
                reply=ab(a.reply), reply_after_gets=a.reply_after_gets,
                status_flow=[x for x in a.status_flow.split(",") if x], then=ab(a.then),
                call_root_file=ab(a.call_root_file), call_fail=a.call_fail, new_session_on_call=ab(a.new_session_on_call),
                answer_gate=ab(a.answer_gate), attach_fail=a.attach_fail)
    if a.mode == "refuse":
        # the port stays bound, never listened on, until the driver stops this fake: a connection is refused, and
        # no other process can take the number meanwhile (review tests N9)
        held = socket.socket()
        held.bind(("127.0.0.1", 0))
        fake.port = held.getsockname()[1]
        fake.server_json(TOKEN)
        signal.signal(signal.SIGTERM, lambda *_: (_ for _ in ()).throw(SystemExit(0)))
        print(f"FAKE port={fake.port}", flush=True)
        try:
            while True:
                time.sleep(1)
        finally:
            held.close()
    server = serve(fake)
    signal.signal(signal.SIGTERM, lambda *_: (_ for _ in ()).throw(SystemExit(0)))
    print(f"FAKE port={fake.port}", flush=True)
    try:
        server.serve_forever(poll_interval=0.2)
    except (KeyboardInterrupt, SystemExit):
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
