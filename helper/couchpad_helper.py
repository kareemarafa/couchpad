#!/usr/bin/env python3
"""Couchpad helper process.

Reads one JSON request per line on stdin, writes one JSON reply or event per
line on stdout. Logs go to stderr. Credentials only ever arrive on stdin.
"""

from __future__ import annotations

import asyncio
import json
import logging
import sys
from typing import Any, Callable, Dict, Optional

from pyatv import exceptions

from tv_session import HelperError, TVSession

LOG = logging.getLogger("couchpad.helper")

# Commands that drive the Apple TV run one at a time, in arrival order,
# so fast key repeats never reorder. Scans and pairing don't wait on them.
SERIAL_COMMANDS = {"command", "launch", "text_set", "swipe", "set_outputs", "wake"}
# A hung call must not block every queued press behind it, and a press the app
# already gave up on shouldn't fire minutes later.
SERIAL_TIMEOUT = 10.0


def _str(args: Dict[str, Any], key: str, required: bool = True) -> Optional[str]:
    value = args.get(key)
    if value is None and not required:
        return None
    if not isinstance(value, str) or (required and not value):
        raise HelperError("bad_request", f"'{key}' must be a non-empty string")
    return value


def _int(args: Dict[str, Any], key: str, low: int, high: int) -> int:
    value = args.get(key)
    if not isinstance(value, (int, float)) or not low <= value <= high:
        raise HelperError("bad_request", f"'{key}' must be a number between {low} and {high}")
    return int(value)


def _str_list(args: Dict[str, Any], key: str) -> list:
    value = args.get(key, [])
    if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
        raise HelperError("bad_request", f"'{key}' must be a list of strings")
    return value


def build_routes(session: TVSession) -> Dict[str, Callable[[Dict[str, Any]], Any]]:
    """Map each command name to a coroutine factory taking validated args."""
    return {
        "ping": lambda a: _pong(),
        "scan": lambda a: session.scan(_int(a, "timeout", 1, 30) if "timeout" in a else 5),
        "pair_begin": lambda a: session.pair_begin(
            _str(a, "id"), _str(a, "protocol"), _str(a, "address", required=False)
        ),
        "pair_finish": lambda a: session.pair_finish(_str(a, "pin")),
        "pair_cancel": lambda a: session.pair_cancel(),
        "connect": lambda a: session.connect(
            _str(a, "id"), _str(a, "address", required=False), _credentials(a)
        ),
        "disconnect": lambda a: session.disconnect(),
        "command": lambda a: session.command(
            _str(a, "name"), _int(a, "seconds", 1, 600) if "seconds" in a else None
        ),
        "wake": lambda a: session.wake(_str(a, "mac", required=False)),
        "apps": lambda a: session.apps(),
        "launch": lambda a: session.launch(_str(a, "bundle_id")),
        "text_set": lambda a: session.text_set(_text(a)),
        "text_get": lambda a: session.text_get(),
        "current_app": lambda a: session.current_app(),
        "outputs": lambda a: session.outputs(),
        "set_outputs": lambda a: session.set_outputs(_str_list(a, "add"), _str_list(a, "remove")),
        "swipe": lambda a: session.swipe(
            _int(a, "start_x", 0, 1000), _int(a, "start_y", 0, 1000),
            _int(a, "end_x", 0, 1000), _int(a, "end_y", 0, 1000),
            _int(a, "duration_ms", 1, 5000),
        ),
    }


async def _pong() -> str:
    return "pong"


def _text(args: Dict[str, Any]) -> str:
    value = args.get("text")
    if not isinstance(value, str) or len(value) > 1000:
        raise HelperError("bad_request", "'text' must be a string of at most 1000 characters")
    return value


def _credentials(args: Dict[str, Any]) -> Dict[str, str]:
    creds = args.get("credentials") or {}
    if not isinstance(creds, dict):
        raise HelperError("bad_request", "'credentials' must be an object")
    return {k: v for k, v in creds.items() if k in ("companion", "airplay") and isinstance(v, str)}


def error_reply(request_id: Any, error: BaseException) -> Dict[str, Any]:
    """Translate any exception into a reply the app can show."""
    if isinstance(error, HelperError):
        code, message = error.code, error.message
    elif isinstance(error, exceptions.AuthenticationError):
        code, message = "auth", "The Apple TV rejected the code or Couchpad's saved pairing."
    elif isinstance(error, exceptions.PairingError):
        detail = str(error.__cause__ or error)[:160]
        code, message = "pairing_failed", (f"Pairing failed: {detail}" if detail else "Pairing failed.")
    elif isinstance(error, (exceptions.NotSupportedError, exceptions.NoServiceError)):
        code, message = "unsupported", "The Apple TV doesn't support that here."
    elif isinstance(error, (asyncio.TimeoutError, exceptions.ConnectionFailedError, OSError)):
        code, message = "connection", "Couldn't reach the Apple TV."
    elif isinstance(error, exceptions.BlockedStateError):
        code, message = "blocked", "The Apple TV is busy. Try again."
    else:
        code, message = "internal", f"Unexpected error: {type(error).__name__}"
    return {"id": request_id, "ok": False, "error": {"code": code, "message": message}}


class Helper:
    def __init__(self, write: Callable[[Dict[str, Any]], None]) -> None:
        self._write = write
        self.session = TVSession(self.emit)
        self._routes = build_routes(self.session)
        self._serial = asyncio.Lock()
        self._tasks: set = set()

    def emit(self, event: str, data: Dict[str, Any]) -> None:
        self._write({"event": event, "data": data})

    def submit(self, line: str) -> None:
        task = asyncio.ensure_future(self.handle(line))
        self._tasks.add(task)
        task.add_done_callback(self._tasks.discard)

    async def handle(self, line: str) -> None:
        request_id = None
        try:
            request = json.loads(line)
            if not isinstance(request, dict):
                raise HelperError("bad_request", "Request must be an object")
            request_id = request.get("id")
            if not isinstance(request_id, int):
                raise HelperError("bad_request", "Request needs an integer id")
            cmd = request.get("cmd")
            args = request.get("args") or {}
            route = self._routes.get(cmd) if isinstance(cmd, str) else None
            if route is None or not isinstance(args, dict):
                raise HelperError("bad_request", f"Unknown command {cmd!r}")
            if cmd in SERIAL_COMMANDS:
                async with self._serial:
                    result = await asyncio.wait_for(route(args), SERIAL_TIMEOUT)
            else:
                result = await route(args)
            self._write({"id": request_id, "ok": True, "result": result})
        except json.JSONDecodeError:
            self._write(error_reply(None, HelperError("bad_request", "Request isn't JSON")))
        except Exception as error:  # every failure must reach the app as a reply
            LOG.warning("request %s failed: %s", request_id, error, exc_info=LOG.isEnabledFor(logging.DEBUG))
            self._write(error_reply(request_id, error))

    async def shutdown(self) -> None:
        await self.session.pair_cancel()
        await self.session.disconnect()


def _write_stdout(message: Dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(message, separators=(",", ":")) + "\n")
    sys.stdout.flush()


async def main() -> None:
    logging.basicConfig(level=logging.INFO, stream=sys.stderr, format="%(name)s: %(message)s")
    helper = Helper(_write_stdout)
    loop = asyncio.get_running_loop()
    helper.emit("ready", {})
    while True:
        line = await loop.run_in_executor(None, sys.stdin.readline)
        if not line:  # the app closed our stdin: it quit or crashed
            break
        if line.strip():
            helper.submit(line)
    await helper.shutdown()


if __name__ == "__main__":
    asyncio.run(main())
