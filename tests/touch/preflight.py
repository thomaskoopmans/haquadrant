#!/usr/bin/env python3
"""HAQuadrant preflight for a real Squeezebox Touch.

Expects the five-screen test configuration from section 10 of the project
README. Uses only the Python standard library.

Required:
  LMS_URL=http://192.168.1.50:9000
Optional:
  TOUCH_MAC=aa:bb:cc:dd:ee:ff
  EXPECT_MODE=supervisor
  EXPECT_ROTATION=5
  HAQUADRANT_REPO_URL=https://example.invalid/haquadrant/repo.xml
  HAQUADRANT_REQUIRE_PLUGIN=1
  HA_URL=http://192.168.1.50:8123
  HA_TOKEN=token_used_only_to_change_the_dedicated_test_helpers
"""

import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

LMS_URL = os.environ.get("LMS_URL", "").rstrip("/")
HAQUADRANT_REPO_URL = os.environ.get("HAQUADRANT_REPO_URL", "").strip()
HAQUADRANT_REQUIRE_PLUGIN = os.environ.get(
    "HAQUADRANT_REQUIRE_PLUGIN", ""
).lower() in ("1", "true", "yes")
HA_URL = os.environ.get("HA_URL", "").rstrip("/")
HA_TOKEN = os.environ.get("HA_TOKEN", "")
TOUCH_MAC = os.environ.get("TOUCH_MAC", "")
EXPECT_MODE = os.environ.get("EXPECT_MODE", "supervisor")
EXPECT_ROTATION = int(os.environ.get("EXPECT_ROTATION", "5"))
REQUEST_ID = 0


class CheckFailure(Exception):
    pass


def require(condition, message):
    if not condition:
        raise CheckFailure(message)


def http_request(url, payload=None, token=None, timeout=20):
    data = None
    headers = {"Accept": "*/*"}
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = "Bearer " + token
    request = urllib.request.Request(
        url, data=data, headers=headers,
        method="POST" if data is not None else "GET",
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        body = error.read()[:300].decode("utf-8", "replace")
        raise CheckFailure(f"HTTP {error.code} from {url}: {body}") from error
    except urllib.error.URLError as error:
        raise CheckFailure(f"Cannot reach {url}: {error.reason}") from error


def decode_json(body, context):
    try:
        return json.loads(body.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise CheckFailure(f"Invalid JSON in {context}: {error}") from error


def rpc(command, player="0"):
    global REQUEST_ID
    REQUEST_ID += 1
    payload = {
        "id": REQUEST_ID,
        "method": "slim.request",
        "params": [player, command],
    }
    _, body = http_request(LMS_URL + "/jsonrpc.js", payload, timeout=25)
    response = decode_json(body, "LMS JSON-RPC")
    require(isinstance(response, dict), "LMS JSON-RPC response is not an object")
    require(not response.get("error"), f"LMS JSON-RPC error: {response.get('error')}")
    result = response.get("result")
    require(isinstance(result, dict), f"LMS returned no result object: {response}")
    return result


def normalized_player(value):
    return "".join(character for character in value.lower() if character.isalnum())


def find_touch():
    result = rpc(["players", 0, 100])
    players = result.get("players_loop")
    require(isinstance(players, list), "LMS response has no players_loop array")
    connected = [
        player for player in players
        if isinstance(player, dict)
        and str(player.get("connected", "1")).lower() not in ("0", "false", "none")
    ]
    if TOUCH_MAC:
        wanted = normalized_player(TOUCH_MAC)
        matches = [
            player for player in connected
            if normalized_player(str(player.get("playerid", ""))) == wanted
        ]
        require(len(matches) == 1, f"Touch {TOUCH_MAC} is not connected to this LMS")
        return matches[0]

    candidates = []
    for player in connected:
        model = " ".join(
            str(player.get(key, ""))
            for key in ("model", "modelname", "displaytype")
        ).lower()
        if "fab4" in model or "touch" in model:
            candidates.append(player)
    names = ", ".join(
        f"{player.get('name', '?')} ({player.get('playerid', '?')})"
        for player in connected
    ) or "none"
    require(candidates, f"No connected Squeezebox Touch found. Players: {names}")
    require(
        len(candidates) == 1,
        "Multiple Touch players found; set TOUCH_MAC to select one",
    )
    return candidates[0]


def repository_value(element, tag):
    """Read official child elements and legacy XML attributes."""
    child = element.find(tag)
    if child is not None and child.text and child.text.strip():
        return child.text.strip()
    return element.attrib.get(tag, "").strip()


def check_zip_reference(element, repo_url, label, download_base_url=None):
    zip_url = repository_value(element, "url")
    require(zip_url, f"repo.xml has no {label} zip URL")
    zip_url = urllib.parse.urljoin(download_base_url or repo_url, zip_url)
    _, zip_body = http_request(zip_url)
    require(zip_body.startswith(b"PK"), f"{label} download is not a zip file")
    actual_sha = hashlib.sha1(zip_body).hexdigest()
    expected_sha = repository_value(element, "sha").lower()
    require(expected_sha, f"repo.xml has an empty {label} sha1")
    require(
        actual_sha == expected_sha,
        f"{label} zip sha1 does not match repo.xml",
    )
    return zip_body


def check_repository():
    repo_url = HAQUADRANT_REPO_URL or LMS_URL + "/plugins/HAQuadrant/repo.xml"
    # Preserve the legacy endpoint's root-relative links.  Hosted official
    # repositories resolve relative links against the XML location instead.
    download_base_url = repo_url if HAQUADRANT_REPO_URL else LMS_URL + "/"
    _, xml_body = http_request(repo_url)
    try:
        root = ET.fromstring(xml_body)
    except ET.ParseError as error:
        raise CheckFailure(f"Invalid repo.xml: {error}") from error
    applet = next(
        (
            element for element in root.iter("applet")
            if element.attrib.get("name") == "HAQuadrant"
        ),
        None,
    )
    require(applet is not None, "repo.xml does not advertise HAQuadrant")
    targets = applet.attrib.get("target", "").split("|")
    require("fab4" in targets, "repo.xml does not target fab4/Squeezebox Touch")
    zip_body = check_zip_reference(
        applet, repo_url, "Applet", download_base_url=download_base_url
    )
    print(f"PASS repository, fab4 target and zip sha1 ({len(zip_body)} bytes)")

    if HAQUADRANT_REQUIRE_PLUGIN:
        plugin = next(
            (
                element for element in root.iter("plugin")
                if element.attrib.get("name") == "HAQuadrant"
            ),
            None,
        )
        require(
            plugin is not None,
            "repo.xml does not advertise the HAQuadrant server plugin",
        )
        plugin_body = check_zip_reference(
            plugin, repo_url, "Plugin", download_base_url=download_base_url
        )
        print(f"PASS server plugin zip sha1 ({len(plugin_body)} bytes)")


def is_ok(value):
    return value is True or value == 1 or value == "1"


def get_screens(player_id):
    return rpc(["haquadrant", "screens"], player_id)


def check_screens(player_id):
    result = get_screens(player_id)
    require(
        result.get("mode") == EXPECT_MODE,
        f"Expected auth mode {EXPECT_MODE}, got {result.get('mode')}",
    )
    require(
        result.get("rotation") == EXPECT_ROTATION,
        f"Expected rotation {EXPECT_ROTATION}, got {result.get('rotation')}",
    )
    screens = result.get("screens")
    require(isinstance(screens, list), "Result has no screens array")
    require(len(screens) == 5, f"Expected 5 test screens, got {len(screens)}")
    expected_types = ("clock", "quadrants", "wattson", "energy", "quadrants")
    actual_types = tuple(screen.get("type") for screen in screens)
    require(actual_types == expected_types, f"Unexpected screen types: {actual_types}")
    require(
        len(screens[1].get("cells", [])) == 4,
        "Screen 2 does not contain four test cells",
    )

    wattson_cells = screens[2].get("cells", [])
    require(len(wattson_cells) == 1, "Screen 3 does not contain one Wattson cell")
    wattson = wattson_cells[0]
    require(wattson.get("label") == "Verbruik", "Wattson cell is not Verbruik")
    require(is_ok(wattson.get("ok")), "Wattson power sensor is not ok")
    band = wattson.get("band")
    require(
        isinstance(band, (int, float))
        and not isinstance(band, bool)
        and int(band) == band
        and 0 <= int(band) <= 4,
        f"Invalid Wattson band: {band}",
    )
    expected_colors = ("blue", "cyan", "purple", "magenta", "red")
    require(
        wattson.get("color") == expected_colors[int(band)],
        f"Wattson color {wattson.get('color')} does not match band {band}",
    )

    energy_cells = screens[3].get("cells", [])
    require(len(energy_cells) == 4, "Screen 4 does not contain four Energy cells")
    energy_labels = tuple(cell.get("label") for cell in energy_cells)
    require(
        energy_labels == ("Links", "Rechts", "Saldo", "Buiten"),
        f"Unexpected Energy role order: {energy_labels}",
    )
    require(
        all(is_ok(cell.get("ok")) for cell in energy_cells),
        "Energy screen has an unavailable test helper",
    )

    background = result.get("clock_background")
    require(
        background in (None, "red", "orange", "green"),
        f"Invalid clock_background value: {background}",
    )
    price_level = result.get("price_level")
    require(
        price_level is None
        or (
            isinstance(price_level, (int, float))
            and not isinstance(price_level, bool)
            and 0 <= price_level <= 100
        ),
        f"Invalid price_level value: {price_level}",
    )
    missing_cells = screens[4].get("cells", [])
    require(missing_cells, "Screen 5 has no missing-sensor test cell")
    missing = missing_cells[0]
    require(missing.get("label") == "Ontbreekt", "First cell on screen 5 is not Ontbreekt")
    require(missing.get("value") == "--", "Missing sensor does not return --")
    require(not is_ok(missing.get("ok")), "Missing sensor is marked ok")
    print(
        "PASS Touch JSON-RPC: mode=%s rotation=%ss screens=5 background=%s "
        "price_level=%s wattson=%s/band%s energy_cells=4"
        % (
            EXPECT_MODE,
            EXPECT_ROTATION,
            background or "default",
            price_level if price_level is not None else "default",
            wattson.get("color"),
            band,
        )
    )


def set_helper(entity_id, value):
    require(HA_URL and HA_TOKEN, "HA_URL and HA_TOKEN are both required")
    payload = {"entity_id": entity_id, "value": value}
    status, _ = http_request(
        HA_URL + "/api/services/input_number/set_value",
        payload,
        token=HA_TOKEN,
    )
    require(status in (200, 201), f"Unexpected HA status {status} for {entity_id}")


def wait_for_background(player_id, expected, expected_level=None):
    last = None
    for attempt in range(6):
        result = get_screens(player_id)
        last = (result.get("clock_background"), result.get("price_level"))
        if last[0] == expected and (
            expected_level is None or last[1] == expected_level
        ):
            return
        if attempt < 5:
            time.sleep(0.5)
    raise CheckFailure(
        f"Expected clock background {expected} and price_level {expected_level}, got {last}"
    )


def wait_for_value_color(player_id, expected):
    last = None
    for attempt in range(6):
        screens = get_screens(player_id).get("screens", [])
        cells = screens[1].get("cells", []) if len(screens) > 1 else []
        cell = next((item for item in cells if item.get("label") == "Waarde"), None)
        require(cell is not None, "Quadrant cell labelled Waarde was not found")
        last = cell.get("color")
        if last == expected:
            return
        if attempt < 5:
            time.sleep(0.5)
    raise CheckFailure(f"Expected Waarde color {expected}, got {last}")


def wait_for_wattson(player_id, expected_color, expected_band):
    last = None
    for attempt in range(6):
        screens = get_screens(player_id).get("screens", [])
        cells = screens[2].get("cells", []) if len(screens) > 2 else []
        cell = cells[0] if cells else {}
        require(cell.get("label") == "Verbruik", "Wattson cell Verbruik was not found")
        last = (cell.get("color"), cell.get("band"))
        if last == (expected_color, expected_band):
            return
        if attempt < 5:
            time.sleep(0.5)
    raise CheckFailure(
        f"Expected Wattson {expected_color}/band {expected_band}, got {last}"
    )


def check_ha_colors(player_id):
    level = "input_number.haquadrant_test_level"
    value = "input_number.haquadrant_test_value"
    power = "input_number.haquadrant_test_power"
    try:
        for raw, expected in (
            (20, "red"),
            (30, "red"),
            (50, "orange"),
            (70, "green"),
            (80, "green"),
        ):
            set_helper(level, raw)
            wait_for_background(player_id, expected, raw)
            print(f"PASS clock level {raw}: {expected}, price_level {raw}")
        for raw, expected in (
            (20, "green"),
            (50, "orange"),
            (80, "red"),
        ):
            set_helper(value, raw)
            wait_for_value_color(player_id, expected)
            print(f"PASS quadrant Waarde {raw}: {expected}")
        for raw, expected_color, expected_band in (
            (400, "blue", 0),
            (500, "blue", 0),
            (600, "cyan", 1),
            (1000, "purple", 2),
            (1200, "magenta", 3),
            (1500, "red", 4),
            (2000, "red", 4),
        ):
            set_helper(power, raw)
            wait_for_wattson(player_id, expected_color, expected_band)
            print(f"PASS Wattson power {raw}: {expected_color}, band {expected_band}")
    finally:
        for entity_id, restored in ((level, 50), (value, 50), (power, 1000)):
            try:
                set_helper(entity_id, restored)
            except CheckFailure as error:
                print(
                    f"WARN could not restore {entity_id} to {restored}: {error}"
                )


def main():
    require(LMS_URL, "Set LMS_URL, for example http://192.168.1.50:9000")
    check_repository()
    touch = find_touch()
    player_id = str(touch.get("playerid", ""))
    require(player_id, "Selected Touch has no playerid")
    print(f"PASS connected Touch: {touch.get('name', '?')} ({player_id})")
    check_screens(player_id)
    if HA_URL or HA_TOKEN:
        require(HA_URL and HA_TOKEN, "Set both HA_URL and HA_TOKEN, or neither")
        check_ha_colors(player_id)
    else:
        print("SKIP HA helper changes; set HA_URL and HA_TOKEN to enable color tests")
    print("PASS: automated Touch preflight completed")


if __name__ == "__main__":
    try:
        main()
    except CheckFailure as error:
        print(f"FAIL: {error}", file=sys.stderr)
        sys.exit(1)
    except (KeyError, TypeError, ValueError) as error:
        print(f"FAIL: unexpected response structure: {error}", file=sys.stderr)
        sys.exit(1)
