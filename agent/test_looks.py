"""Gradients and effects: what a gradient light and a lamp with built in effects are sent, what the queue folds,
and what the lamp is remembered as showing afterwards.
Run: python test_looks.py  (needs aiohttp, which hue.py imports)"""
import asyncio

from color import GAMUT_C
from hue import Hue, _effect_now, _effects_of, _fold, _gradient_of, spread_points


def lamp(**kw):
    d = {"name": "Strip", "type": "HueLight", "zone": "z1", "current_state": 0, "_bri": 80,
         "color": {"gamut": GAMUT_C, "xy": [0.3, 0.3]}, "ct": {"min": 153, "max": 500, "mirek": 300},
         "segments": 5, "effects": ["candle", "fire"], "effect": None, "gradient": None}
    d.update(kw)
    return d


async def main():
    assert spread_points(["#ff0000"], 5) == ["#ff0000", "#ff0000"]
    assert spread_points(["#ff0000", "#0000ff"], 5) == ["#ff0000", "#0000ff"]
    assert spread_points(["a", "b", "c", "d", "e", "f", "g"], 3) == ["a", "d", "g"]
    assert _effects_of({"effect_values": ["no_effect", "candle", "fire"], "status": "no_effect"}) == ["candle", "fire"]
    assert _effects_of({"action": {"effect_values": ["no_effect", "prism"]}, "status": {"effect": "prism"}}) == ["prism"]
    assert _effects_of(None) == []
    assert _effect_now({"status": "candle"}) == "candle" and _effect_now({"status": "no_effect"}) is None
    assert _effect_now({"status": {"effect": "prism"}}) == "prism"
    assert _gradient_of({"points": []}, None) is None
    g = _gradient_of({"points": [{"color": {"xy": {"x": 0.68, "y": 0.31}}}, {"color": {"xy": {"x": 0.15, "y": 0.06}}}]}, {"gamut": GAMUT_C})
    assert g and len(g) == 2 and all(h.startswith("#") and len(h) == 7 for h in g), g

    # a white after a gradient replaces it in the queue, and a gradient replaces a colour
    assert "gradient" not in _fold({"on": {"on": True}, "gradient": {"points": []}}, {"color_temperature": {"mirek": 300}})
    assert "color" not in _fold({"on": {"on": True}, "color": {"xy": {}}}, {"gradient": {"points": []}})

    hue = Hue.__new__(Hue)
    sent = []

    async def put(device_id, body):
        sent.append((device_id, body))
    hue._put_light = put          # noqa: SLF001
    hue._on_state = None          # noqa: SLF001
    hue.devices = {"s": lamp(), "bulb": lamp(segments=1, effects=[])}

    await hue.set_color("s", gradient=["#ff0000", "#00ff00", "#0000ff"], level=40)
    body = sent[-1][1]
    assert body["on"] == {"on": True} and body["dimming"] == {"brightness": 40}, body
    assert len(body["gradient"]["points"]) == 3 and set(body["gradient"]["points"][0]["color"]["xy"]) == {"x", "y"}, body
    assert "color" not in body and "color_temperature" not in body and "effects" not in body, body
    assert hue.devices["s"]["gradient"] == ["#ff0000", "#00ff00", "#0000ff"] and hue.devices["s"]["current_state"] == 40

    await hue.set_color("s", effect="candle")
    assert sent[-1][1] == {"on": {"on": True}, "effects": {"effect": "candle"}}, sent[-1]
    assert hue.devices["s"]["effect"] == "candle" and hue.devices["s"]["gradient"] is not None   # an effect leaves the colours be

    # a plain white while the candle plays ends it, and the lamp is one colour again
    await hue.set_color("s", kelvin=4000)
    assert sent[-1][1] == {"on": {"on": True}, "color_temperature": {"mirek": 250}, "effects": {"effect": "no_effect"}}, sent[-1]
    assert hue.devices["s"]["effect"] is None and hue.devices["s"]["gradient"] is None

    # ending an effect on a lamp that is off does not turn it on
    hue.devices["s"]["current_state"] = 0
    hue.devices["s"]["effect"] = "fire"
    await hue.set_color("s", effect="none")
    assert sent[-1][1] == {"effects": {"effect": "no_effect"}}, sent[-1]
    assert hue.devices["s"]["current_state"] == 0 and hue.devices["s"]["effect"] is None

    for bad in ({"effect": "sparkle"}, ):
        try:
            await hue.set_color("s", **bad); raise AssertionError("expected an error")
        except RuntimeError:
            pass
    for bad in ({"gradient": ["#ff0000", "#00ff00"]}, {"effect": "candle"}):
        try:
            await hue.set_color("bulb", **bad); raise AssertionError("expected an error")
        except RuntimeError:
            pass
    print("looks: ok")


asyncio.run(main())
