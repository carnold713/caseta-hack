"""A nudge moves only the lights that are on: python test_step.py

A button set to "a little brighter" or "a little dimmer" for a room should change the lights already
lit there, leave the off ones off, and stop dimming at 1% instead of turning a light off.
"""
import asyncio
import os
import tempfile

os.environ.setdefault("DATA_DIR", tempfile.mkdtemp(prefix="step-"))
os.environ.setdefault("HUB_URL", "wss://example.invalid/ws/agent")

import engine as E  # noqa: E402

FAILS = []


def check(name, got, want):
    ok = got == want
    print(f"{'ok  ' if ok else 'FAIL'} {name}: {got!r}" + ('' if ok else f'\n      wanted {want!r}'))
    if not ok:
        FAILS.append(name)


class FakeBridge:
    def __init__(self):
        self.devices = {
            "5": {"device_id": "5", "type": "WallDimmer", "zone": "2", "area": "20", "current_state": 50},
            "8": {"device_id": "8", "type": "CasetaFanSpeedController", "zone": "5", "area": "20", "current_state": 50},
        }
        self.calls = []

    async def set_value(self, d, level, fade_time=None): self.calls.append(("value", d, int(level)))
    async def set_fan(self, d, speed): self.calls.append(("fan", d, speed))


def runner(levels):
    b = FakeBridge()
    b.devices["6"] = {"device_id": "6", "type": "WallDimmer", "zone": "3", "area": "20", "current_state": 0}
    for d, v in levels.items():
        b.devices[d]["current_state"] = v
    cfg = {"settings": {"default_fade": 0}, "bindings": [], "presets": []}
    return b, E.ActionRunner(lambda: b, lambda: cfg)


async def main():
    b, r = runner({"5": 50, "6": 0})
    await r.run([{"type": "step", "target": ["d:5", "d:6"], "delta": 10}])
    check("brighter moves the lit light and leaves the off one off",
          [c for c in b.calls if c[0] == "value"], [("value", "5", 60)])

    b, r = runner({"5": 5, "6": 0})
    await r.run([{"type": "step", "target": ["d:5", "d:6"], "delta": -10}])
    check("dimmer stops at 1% rather than off", [c for c in b.calls if c[0] == "value"], [("value", "5", 1)])

    b, r = runner({"5": 0, "6": 0})
    await r.run([{"type": "step", "target": ["d:5", "d:6"], "delta": 10}])
    check("with everything off, a nudge changes nothing", [c for c in b.calls if c[0] == "value"], [])

    b, r = runner({})
    b.devices["8"]["fan_speed"] = "Low"
    await r.run([{"type": "step", "target": "d:8", "delta": 1}])
    check("a fan still steps a speed", [c for c in b.calls if c[0] == "fan"], [("fan", "8", "Medium")])


asyncio.run(main())
print("ALL OK" if not FAILS else f"{len(FAILS)} FAILED")
raise SystemExit(1 if FAILS else 0)
