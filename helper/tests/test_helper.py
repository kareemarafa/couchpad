"""Tests for the helper's request handling, using a fake Apple TV."""

from __future__ import annotations

import asyncio
import json
import os
import sys
from types import SimpleNamespace
from typing import Any, Dict, List

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from pyatv.const import FeatureState, InputAction  # noqa: E402

import couchpad_helper  # noqa: E402
from tv_session import REMOTE_COMMANDS, HelperError, magic_packet  # noqa: E402

SWIFT_COMMANDS = [
    "up", "down", "left", "right", "select", "back", "home", "controlCenter", "appSwitcher",
    "playPause", "previous", "next", "skipBackward", "skipForward", "volumeUp", "volumeDown",
    "mute", "wake", "sleep", "screensaver", "tvSettings", "channelUp", "channelDown",
]


class Recorder:
    """Stands in for pyatv's interfaces, recording every awaited call."""

    def __init__(self, log: List[Any], prefix: str) -> None:
        self._log = log
        self._prefix = prefix

    def __getattr__(self, name: str):
        async def call(*args, **kwargs):
            self._log.append((f"{self._prefix}.{name}", args, kwargs))
        return call


class FakeFeatures:
    def __init__(self, available: bool = True) -> None:
        self._state = FeatureState.Available if available else FeatureState.Unavailable

    def get_feature(self, _name):
        return SimpleNamespace(state=self._state)


def fake_atv(log: List[Any], volume: float = 40.0) -> SimpleNamespace:
    audio = Recorder(log, "audio")
    audio.volume = volume
    audio.output_devices = [SimpleNamespace(identifier="K", name="Kitchen")]
    apps = Recorder(log, "apps")

    async def app_list():
        return [SimpleNamespace(identifier="com.netflix.Netflix", name="Netflix"),
                SimpleNamespace(identifier="com.x", name=None)]
    apps.app_list = app_list
    return SimpleNamespace(
        remote_control=Recorder(log, "rc"), power=Recorder(log, "power"), apps=apps,
        keyboard=Recorder(log, "keyboard"), audio=audio, touch=Recorder(log, "touch"),
        metadata=SimpleNamespace(app=SimpleNamespace(identifier="com.netflix.Netflix", name="Netflix")),
        features=FakeFeatures(), close=lambda: log.append(("close", (), {})),
    )


def run(helper: couchpad_helper.Helper, request: Dict[str, Any]) -> None:
    asyncio.run(helper.handle(json.dumps(request)))


@pytest.fixture
def setup():
    out: List[Dict[str, Any]] = []
    log: List[Any] = []
    helper = couchpad_helper.Helper(out.append)
    helper.session._atv = fake_atv(log)
    return helper, out, log


def test_every_swift_command_is_handled():
    special = {"mute", "wake", "skipForward", "skipBackward"}
    assert set(SWIFT_COMMANDS) - special == set(REMOTE_COMMANDS)


@pytest.mark.parametrize("name, expected", [
    ("back", ("rc.menu", (), {})),
    ("controlCenter", ("rc.home", (), {"action": InputAction.Hold})),
    ("appSwitcher", ("rc.home", (), {"action": InputAction.DoubleTap})),
    ("sleep", ("power.turn_off", (), {})),
    ("volumeUp", ("audio.volume_up", (), {})),
    ("volumeDown", ("audio.volume_down", (), {})),
    ("tvSettings", ("apps.launch_app", ("com.apple.TVSettings",), {})),
])
def test_command_mapping(setup, name, expected):
    helper, out, log = setup
    run(helper, {"id": 1, "cmd": "command", "args": {"name": name}})
    assert out[0]["ok"] is True
    assert log == [expected]


def test_skip_uses_requested_seconds_or_default(setup):
    helper, out, log = setup
    run(helper, {"id": 1, "cmd": "command", "args": {"name": "skipForward", "seconds": 15}})
    run(helper, {"id": 2, "cmd": "command", "args": {"name": "skipBackward"}})
    assert log == [
        ("rc.skip_forward", (), {"time_interval": 15.0}),
        ("rc.skip_backward", (), {"time_interval": 30.0}),
    ]


def test_skip_rejects_bad_seconds(setup):
    helper, out, log = setup
    run(helper, {"id": 1, "cmd": "command", "args": {"name": "skipForward", "seconds": 9999}})
    assert out[0]["ok"] is False and out[0]["error"]["code"] == "bad_request"
    assert log == []


def test_mute_toggles_and_restores_volume(setup):
    helper, out, log = setup
    run(helper, {"id": 1, "cmd": "command", "args": {"name": "mute"}})
    helper.session._atv.audio.volume = 0.0
    run(helper, {"id": 2, "cmd": "command", "args": {"name": "mute"}})
    assert log == [("audio.set_volume", (0.0,), {}), ("audio.set_volume", (40.0,), {})]
    assert [o["result"] for o in out] == [{"muted": True}, {"muted": False}]


def test_mute_does_not_trust_a_zero_volume_reading(setup):
    # pyatv reports 0 when the TV doesn't publish volume; that isn't "muted".
    helper, out, log = setup
    helper.session._atv.audio.volume = 0.0
    run(helper, {"id": 1, "cmd": "command", "args": {"name": "mute"}})
    assert out[0]["result"] == {"muted": True}
    assert log == [("audio.set_volume", (0.0,), {})]
    run(helper, {"id": 2, "cmd": "command", "args": {"name": "mute"}})
    assert log[-1] == ("audio.set_volume", (30.0,), {})


def test_volume_step_clears_mute(setup):
    helper, out, log = setup
    run(helper, {"id": 1, "cmd": "command", "args": {"name": "mute"}})
    run(helper, {"id": 2, "cmd": "command", "args": {"name": "volumeUp"}})
    assert out[1]["result"] == {"muted": False}
    run(helper, {"id": 3, "cmd": "command", "args": {"name": "mute"}})
    assert out[2]["result"] == {"muted": True}


def test_mute_unavailable_is_explained(setup):
    helper, out, log = setup
    helper.session._atv.features = FakeFeatures(available=False)
    run(helper, {"id": 1, "cmd": "command", "args": {"name": "mute"}})
    assert out[0]["error"]["code"] == "unsupported"
    assert "volume" in out[0]["error"]["message"]
    assert log == []


def test_apps_use_identifier_when_name_missing(setup):
    helper, out, _ = setup
    run(helper, {"id": 5, "cmd": "apps"})
    assert out[0]["result"] == [{"id": "com.netflix.Netflix", "name": "Netflix"},
                                {"id": "com.x", "name": "com.x"}]


def test_current_app(setup):
    helper, out, _ = setup
    run(helper, {"id": 6, "cmd": "current_app"})
    assert out[0]["result"] == {"id": "com.netflix.Netflix", "name": "Netflix"}


def test_not_connected_is_a_coded_error():
    out: List[Dict[str, Any]] = []
    helper = couchpad_helper.Helper(out.append)
    run(helper, {"id": 9, "cmd": "command", "args": {"name": "up"}})
    assert out == [{"id": 9, "ok": False,
                    "error": {"code": "not_connected", "message": "Not connected to an Apple TV."}}]


@pytest.mark.parametrize("request_body", [
    {"id": 1, "cmd": "nope"},
    {"id": 1, "cmd": "launch", "args": {"bundle_id": ""}},
    {"id": 1, "cmd": "swipe", "args": {"start_x": 0, "start_y": 0, "end_x": 2000, "end_y": 0, "duration_ms": 10}},
    {"id": 1, "cmd": "set_outputs", "args": {"add": "K", "remove": []}},
    {"id": 1, "cmd": "text_set", "args": {"text": "x" * 1001}},
])
def test_bad_requests_are_rejected(setup, request_body):
    helper, out, log = setup
    run(helper, request_body)
    assert out[0]["ok"] is False
    assert out[0]["error"]["code"] == "bad_request"
    assert log == []


def test_non_json_line_gets_an_error_reply(setup):
    helper, out, _ = setup
    asyncio.run(helper.handle("{oops"))
    assert out[0]["error"]["code"] == "bad_request"


def test_unexpected_exceptions_do_not_leak_details(setup):
    helper, out, _ = setup

    async def explode(_args):
        raise RuntimeError("secret-ish internals")
    helper._routes["ping"] = explode
    run(helper, {"id": 3, "cmd": "ping"})
    assert out[0]["error"] == {"code": "internal", "message": "Unexpected error: RuntimeError"}


def test_credentials_only_keep_known_string_keys():
    creds = couchpad_helper._credentials({"credentials": {"companion": "c", "airplay": 3, "other": "x"}})
    assert creds == {"companion": "c"}


def test_magic_packet():
    packet = magic_packet("aa:bb:cc:dd:ee:ff")
    assert packet[:6] == b"\xff" * 6
    assert packet[6:12] == bytes.fromhex("aabbccddeeff")
    assert len(packet) == 102
    with pytest.raises(HelperError):
        magic_packet("not-a-mac")


def test_connection_loss_is_reported_and_closes_the_connection(setup):
    helper, out, log = setup
    atv = helper.session._atv
    helper.session.on_disconnect(atv, "lost", "timeout")
    assert out == [{"event": "connection_lost", "data": {"kind": "lost", "reason": "timeout"}}]
    assert ("close", (), {}) in log
    assert helper.session._atv is None


def test_late_callbacks_from_an_old_connection_are_ignored(setup):
    helper, out, _ = setup
    stale = SimpleNamespace(close=lambda: None)
    helper.session.on_disconnect(stale, "closed", "")
    assert out == []
    assert helper.session._atv is not None


def test_a_hung_command_times_out_and_frees_the_queue(setup, monkeypatch):
    helper, out, _ = setup
    monkeypatch.setattr(couchpad_helper, "SERIAL_TIMEOUT", 0.05)

    async def hang(_args):
        await asyncio.sleep(10)
    helper._routes["launch"] = hang
    run(helper, {"id": 1, "cmd": "launch", "args": {"bundle_id": "x"}})
    assert out[0]["error"]["code"] == "connection"


def test_pairing_errors_say_what_went_wrong():
    from pyatv import exceptions as pyatv_exceptions

    try:
        raise pyatv_exceptions.PairingError("x") from TypeError("bad signature")
    except pyatv_exceptions.PairingError as error:
        reply = couchpad_helper.error_reply(4, error)
    assert reply["error"]["code"] == "pairing_failed"
    assert "bad signature" in reply["error"]["message"]


def test_disconnect_during_a_connect_leaves_it_disconnected(setup, monkeypatch):
    # Disconnect must wait for an in-flight connect, then close what it opened.
    helper, _, log = setup
    session = helper.session
    session._atv = None
    release = asyncio.Event()

    async def slow_find(identifier, address):
        await release.wait()
        return SimpleNamespace(
            name="TV", address="1.2.3.4", device_info=SimpleNamespace(mac=None),
            set_credentials=lambda *a: None,
        )

    async def fake_connect(conf, loop):
        return fake_atv(log)

    monkeypatch.setattr(session, "_find", slow_find)
    monkeypatch.setattr("tv_session.pyatv.connect", fake_connect)

    async def scenario():
        connecting = asyncio.create_task(session.connect("id", None, {"companion": "c"}))
        await asyncio.sleep(0)
        disconnecting = asyncio.create_task(session.disconnect())
        await asyncio.sleep(0)
        release.set()
        await connecting
        await disconnecting

    asyncio.run(scenario())
    assert session._atv is None
    assert ("close", (), {}) in log
