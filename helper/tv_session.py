"""Couchpad's connection to one Apple TV, built on pyatv.

All methods are coroutines that return JSON-ready values or raise HelperError.
"""

from __future__ import annotations

import asyncio
import logging
import socket
from typing import Any, Awaitable, Callable, Dict, List, Optional

import pyatv
from pyatv import exceptions
from pyatv.const import FeatureName, FeatureState, InputAction, OperatingSystem, Protocol
from pyatv.interface import DeviceListener

LOG = logging.getLogger("couchpad.session")

SCAN_TIMEOUT = 5
PROTOCOLS = {"companion": Protocol.Companion, "airplay": Protocol.AirPlay}
TV_SETTINGS_BUNDLE = "com.apple.TVSettings"
DEFAULT_UNMUTE_LEVEL = 30.0
SKIP_SECONDS = 30.0


class HelperError(Exception):
    """An error with a stable code the app can react to."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


def _rc_command(method: str, **kwargs: Any) -> Callable[[Any], Awaitable[None]]:
    return lambda atv: getattr(atv.remote_control, method)(**kwargs)


# Remote command name (as sent by the app) -> coroutine taking the connected AppleTV.
REMOTE_COMMANDS: Dict[str, Callable[[Any], Awaitable[None]]] = {
    "up": _rc_command("up"),
    "down": _rc_command("down"),
    "left": _rc_command("left"),
    "right": _rc_command("right"),
    "select": _rc_command("select"),
    "back": _rc_command("menu"),
    "home": _rc_command("home"),
    "controlCenter": _rc_command("home", action=InputAction.Hold),
    "appSwitcher": _rc_command("home", action=InputAction.DoubleTap),
    "playPause": _rc_command("play_pause"),
    "previous": _rc_command("previous"),
    "next": _rc_command("next"),
    "volumeUp": lambda atv: atv.audio.volume_up(),
    "volumeDown": lambda atv: atv.audio.volume_down(),
    "screensaver": _rc_command("screensaver"),
    "channelUp": _rc_command("channel_up"),
    "channelDown": _rc_command("channel_down"),
    "sleep": lambda atv: atv.power.turn_off(),
    "tvSettings": lambda atv: atv.apps.launch_app(TV_SETTINGS_BUNDLE),
}


def magic_packet(mac: str) -> bytes:
    """Wake-on-LAN packet for a MAC like 'aa:bb:cc:dd:ee:ff'."""
    digits = mac.replace(":", "").replace("-", "")
    if len(digits) != 12:
        raise HelperError("bad_request", f"Not a MAC address: {mac}")
    try:
        raw = bytes.fromhex(digits)
    except ValueError as error:
        raise HelperError("bad_request", f"Not a MAC address: {mac}") from error
    return b"\xff" * 6 + raw * 16


def describe(conf: Any) -> Dict[str, Any]:
    """JSON description of a scanned device."""
    airplay = conf.get_service(Protocol.AirPlay)
    companion = conf.get_service(Protocol.Companion)
    info = conf.device_info
    is_apple_tv = companion is not None and info.operating_system == OperatingSystem.TvOS
    return {
        "id": conf.identifier,
        "name": conf.name,
        "address": str(conf.address),
        "model": str(info.model_str if hasattr(info, "model_str") else info.model),
        "mac": info.mac,
        "is_apple_tv": is_apple_tv,
        "airplay_id": airplay.identifier if airplay else None,
    }


class _Listener(DeviceListener):
    """One per connection, so late callbacks from an old connection are ignored."""

    def __init__(self, session: "TVSession", atv: Any) -> None:
        self._session = session
        self._atv = atv

    def connection_lost(self, exception: Exception) -> None:
        self._session.on_disconnect(self._atv, "lost", str(exception))

    def connection_closed(self) -> None:
        self._session.on_disconnect(self._atv, "closed", "")


class TVSession:
    """Holds the pairing handler and the live connection."""

    def __init__(self, emit: Callable[[str, Dict[str, Any]], None]) -> None:
        self._emit = emit
        self._atv: Optional[Any] = None
        self._pairing: Optional[Any] = None
        self._listener: Optional[_Listener] = None
        self._volume_before_mute: Optional[float] = None
        self._muted = False
        self._connect_lock = asyncio.Lock()

    # ---- discovery and pairing -------------------------------------------------

    async def scan(self, timeout: float = SCAN_TIMEOUT) -> List[Dict[str, Any]]:
        loop = asyncio.get_running_loop()
        confs = await pyatv.scan(loop, timeout=int(timeout))
        return [describe(conf) for conf in confs]

    async def _find(self, identifier: str, address: Optional[str]) -> Any:
        loop = asyncio.get_running_loop()
        confs = await pyatv.scan(loop, identifier=identifier, timeout=SCAN_TIMEOUT)
        if not confs and address:
            confs = await pyatv.scan(loop, hosts=[address], timeout=SCAN_TIMEOUT)
            confs = [c for c in confs if identifier in c.all_identifiers] or confs
        if not confs:
            raise HelperError("not_found", "Couldn't find that Apple TV on the network.")
        return confs[0]

    async def pair_begin(self, identifier: str, protocol: str, address: Optional[str] = None) -> Dict[str, Any]:
        proto = PROTOCOLS.get(protocol)
        if proto is None:
            raise HelperError("bad_request", f"Unknown protocol {protocol}")
        await self.pair_cancel()
        conf = await self._find(identifier, address)
        if conf.get_service(proto) is None:
            raise HelperError("unsupported", f"This device doesn't offer {protocol} pairing.")
        self._pairing = await pyatv.pair(conf, proto, asyncio.get_running_loop())
        await self._pairing.begin()
        return {"device_provides_pin": bool(self._pairing.device_provides_pin)}

    async def pair_finish(self, pin: str) -> Dict[str, Any]:
        if self._pairing is None:
            raise HelperError("bad_request", "Pairing hasn't started.")
        pairing = self._pairing
        try:
            pairing.pin(pin)
            await pairing.finish()
            if not pairing.has_paired:
                raise HelperError("pairing_failed", "The code didn't match. Try again.")
            return {"credentials": pairing.service.credentials}
        finally:
            self._pairing = None
            await pairing.close()

    async def pair_cancel(self) -> None:
        if self._pairing is not None:
            pairing, self._pairing = self._pairing, None
            await pairing.close()

    # ---- connection --------------------------------------------------------------

    async def connect(self, identifier: str, address: Optional[str], credentials: Dict[str, str]) -> Dict[str, Any]:
        # A retry after an app-side timeout must not race the first attempt.
        async with self._connect_lock:
            return await self._connect(identifier, address, credentials)

    async def _connect(self, identifier: str, address: Optional[str], credentials: Dict[str, str]) -> Dict[str, Any]:
        self._close()
        conf = await self._find(identifier, address)
        if credentials.get("companion"):
            conf.set_credentials(Protocol.Companion, credentials["companion"])
        if credentials.get("airplay"):
            conf.set_credentials(Protocol.AirPlay, credentials["airplay"])
            conf.set_credentials(Protocol.RAOP, credentials["airplay"])
        atv = await pyatv.connect(conf, asyncio.get_running_loop())
        self._listener = _Listener(self, atv)  # pyatv holds listeners weakly; keep a reference
        atv.listener = self._listener
        self._atv = atv
        self._muted = False
        self._volume_before_mute = None
        LOG.info("connected; volume control: %s", self.volume_support())
        return {"name": conf.name, "address": str(conf.address), "mac": conf.device_info.mac}

    async def disconnect(self) -> None:
        # Waits for an in-flight connect, so the user's Disconnect always wins.
        async with self._connect_lock:
            self._close()

    def _close(self) -> None:
        if self._atv is not None:
            atv, self._atv = self._atv, None
            atv.close()

    def on_disconnect(self, atv: Any, kind: str, reason: str) -> None:
        if atv is not self._atv:
            return  # an old connection, or one we closed ourselves
        self._atv = None
        atv.close()
        self._emit("connection_lost", {"kind": kind, "reason": reason})

    def _require(self) -> Any:
        if self._atv is None:
            raise HelperError("not_connected", "Not connected to an Apple TV.")
        return self._atv

    # ---- control -------------------------------------------------------------

    async def command(self, name: str, seconds: Optional[int] = None) -> Optional[Dict[str, Any]]:
        if name in ("skipForward", "skipBackward"):
            interval = float(seconds if seconds is not None else SKIP_SECONDS)
            remote = self._require().remote_control
            skip = remote.skip_forward if name == "skipForward" else remote.skip_backward
            await skip(time_interval=interval)
            return None
        if name == "mute":
            return await self._toggle_mute()
        if name == "wake":
            await self.wake(None)
            return None
        handler = REMOTE_COMMANDS.get(name)
        if handler is None:
            raise HelperError("bad_request", f"Unknown command {name}")
        await handler(self._require())
        if name in ("volumeUp", "volumeDown"):
            # Stepping the volume unmutes on the TV, so forget our mute.
            self._muted = False
            self._volume_before_mute = None
            return {"muted": False}
        return None

    def volume_support(self) -> Dict[str, Any]:
        """What the Apple TV currently allows for volume, for logs and mute."""
        atv = self._require()
        features = atv.features
        return {
            "set_volume": features.get_feature(FeatureName.SetVolume).state.name,
            "volume": features.get_feature(FeatureName.Volume).state.name,
            "level": atv.audio.volume,
        }

    async def _toggle_mute(self) -> Dict[str, Any]:
        """Mute by setting volume to 0, remembering the level to restore.

        Mute state is tracked here rather than inferred from the level, because
        pyatv reports 0 whenever the Apple TV doesn't publish its volume.
        """
        atv = self._require()
        support = self.volume_support()
        LOG.info("mute requested; volume control: %s", support)
        if atv.features.get_feature(FeatureName.SetVolume).state != FeatureState.Available:
            raise HelperError(
                "unsupported",
                "This Apple TV doesn't let apps set its volume right now (your TV's own "
                "volume is probably controlled over HDMI). Use volume down instead.",
            )
        audio = atv.audio
        if not self._muted:
            self._volume_before_mute = audio.volume if audio.volume > 0 else None
            await audio.set_volume(0.0)
            self._muted = True
        else:
            await audio.set_volume(self._volume_before_mute or DEFAULT_UNMUTE_LEVEL)
            self._muted = False
            self._volume_before_mute = None
        return {"muted": self._muted}

    async def wake(self, mac: Optional[str]) -> None:
        if mac:
            self._send_magic_packet(mac)
        if self._atv is not None:
            await self._atv.power.turn_on()

    @staticmethod
    def _send_magic_packet(mac: str) -> None:
        packet = magic_packet(mac)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
            sock.sendto(packet, ("255.255.255.255", 9))

    async def apps(self) -> List[Dict[str, str]]:
        apps = await self._require().apps.app_list()
        return [{"id": app.identifier, "name": app.name or app.identifier} for app in apps]

    async def launch(self, bundle_id: str) -> None:
        await self._require().apps.launch_app(bundle_id)

    async def text_set(self, text: str) -> None:
        await self._require().keyboard.text_set(text)

    async def text_get(self) -> Optional[str]:
        return await self._require().keyboard.text_get()

    async def current_app(self) -> Optional[Dict[str, str]]:
        try:
            app = self._require().metadata.app
        except exceptions.NotSupportedError:
            return None
        if app is None:
            return None
        return {"id": app.identifier, "name": app.name or app.identifier}

    async def outputs(self) -> List[Dict[str, str]]:
        devices = self._require().audio.output_devices
        return [{"id": d.identifier, "name": d.name or d.identifier} for d in devices]

    async def set_outputs(self, add: List[str], remove: List[str]) -> List[Dict[str, str]]:
        audio = self._require().audio
        if add:
            await audio.add_output_devices(*add)
        if remove:
            await audio.remove_output_devices(*remove)
        return await self.outputs()

    async def swipe(self, start_x: int, start_y: int, end_x: int, end_y: int, duration_ms: int) -> None:
        await self._require().touch.swipe(start_x, start_y, end_x, end_y, duration_ms)
