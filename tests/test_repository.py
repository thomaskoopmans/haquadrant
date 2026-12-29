#!/usr/bin/env python3
"""Tests for the local Lyrion repository builder and preflight XML reader."""

import contextlib
import hashlib
import importlib.util
import io
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
from unittest import mock
import xml.etree.ElementTree as ET
import zipfile


ROOT = Path(__file__).resolve().parents[1]


def load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, str(path))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


renderer = load_module(
    "haquadrant_render_repository", ROOT / "scripts" / "render_repository.py"
)
preflight = load_module(
    "haquadrant_touch_preflight", ROOT / "tests" / "touch" / "preflight.py"
)


INSTALL_XML = """<?xml version="1.0"?>
<extension>
  <version>1.2.0</version>
  <creator>Example &amp; Owner</creator>
  <targetApplication>
    <minVersion>8.0</minVersion>
    <maxVersion>*</maxVersion>
  </targetApplication>
</extension>
"""


class RepositoryTest(unittest.TestCase):
    def make_packages(self, directory, plugin_pm_version="1.2.0"):
        plugin_path = directory / "HAQuadrant-Plugin-1.2.0.zip"
        applet_path = directory / "HAQuadrant-Applet-1.2.0.zip"
        plugin_files = {
            "Plugin.pm": "our $VERSION = '%s';\n" % plugin_pm_version,
            "Settings.pm": "package Plugins::HAQuadrant::Settings;\n",
            "Util.pm": "package Plugins::HAQuadrant::Util;\n",
            "install.xml": INSTALL_XML,
            "strings.txt": "PLUGIN_HAQUADRANT\n",
            "HTML/EN/plugins/HAQuadrant/settings/basic.html": "settings\n",
            "AppletDist/HAQuadrant.zip": b"legacy applet bytes",
        }
        with zipfile.ZipFile(str(plugin_path), "w") as archive:
            for name, content in plugin_files.items():
                archive.writestr(name, content)
        with zipfile.ZipFile(str(applet_path), "w") as archive:
            for name in renderer.APPLET_FILES:
                archive.writestr(name, "test " + name)
        return plugin_path, applet_path

    def render(self, plugin_path, applet_path, output_path, base_url):
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(
            io.StringIO()
        ):
            result = renderer.main(
                [
                    "--version",
                    "1.2.0",
                    "--plugin-zip",
                    str(plugin_path),
                    "--applet-zip",
                    str(applet_path),
                    "--base-url",
                    base_url,
                    "--output",
                    str(output_path),
                ]
            )
        return result

    def test_official_xml_contains_both_packages_and_independent_sha1(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            plugin_path, applet_path = self.make_packages(directory)
            output_path = directory / "repo.xml"
            base_url = "https://example.test/a&b"
            self.assertEqual(
                self.render(plugin_path, applet_path, output_path, base_url), 0
            )

            raw_xml = output_path.read_text(encoding="utf-8")
            self.assertIn("a&amp;b", raw_xml)
            root = ET.fromstring(raw_xml)
            plugin = root.find("./plugins/plugin")
            applet = root.find("./applets/applet")
            self.assertIsNotNone(plugin)
            self.assertIsNotNone(applet)
            self.assertEqual(plugin.attrib["name"], "HAQuadrant")
            self.assertEqual(plugin.attrib["version"], "1.2.0")
            self.assertEqual(plugin.attrib["minTarget"], "8.0")
            self.assertEqual(plugin.attrib["maxTarget"], "*")
            self.assertEqual(
                applet.attrib["target"], "baby|fab4|jive|squeezeplay|jivelite"
            )
            self.assertIn("fab4", applet.attrib["target"].split("|"))
            self.assertEqual(plugin.findtext("creator"), "Example & Owner")
            self.assertEqual(
                plugin.findtext("url"),
                base_url + "/" + plugin_path.name,
            )
            self.assertEqual(
                applet.findtext("url"),
                base_url + "/" + applet_path.name,
            )
            self.assertEqual(
                plugin.findtext("sha"),
                hashlib.sha1(plugin_path.read_bytes()).hexdigest(),
            )
            self.assertEqual(
                applet.findtext("sha"),
                hashlib.sha1(applet_path.read_bytes()).hexdigest(),
            )
            self.assertNotIn("url", plugin.attrib)
            self.assertNotIn("sha", plugin.attrib)

    def test_trailing_slash_base_url_preserves_directory(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            plugin_path, applet_path = self.make_packages(directory)
            output_path = directory / "repo.xml"
            self.assertEqual(
                self.render(
                    plugin_path,
                    applet_path,
                    output_path,
                    "https://example.test/repository/",
                ),
                0,
            )
            root = ET.parse(str(output_path)).getroot()
            self.assertEqual(
                root.findtext("./plugins/plugin/url"),
                "https://example.test/repository/" + plugin_path.name,
            )

    def test_github_latest_repository_url_is_version_independent(self):
        expected = (
            "https://github.com/example/haquadrant/"
            "releases/latest/download/repo.xml"
        )
        for version in ("1.2.2", "1.2.3", "2.0.0"):
            base_url = (
                "https://github.com/example/haquadrant/"
                "releases/download/" + version
            )
            self.assertEqual(
                renderer.github_latest_repository_url(base_url), expected
            )
        self.assertIsNone(
            renderer.github_latest_repository_url(
                "https://example.test/releases/download/1.2.2"
            )
        )

    def test_non_flat_applet_is_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            plugin_path, applet_path = self.make_packages(directory)
            with zipfile.ZipFile(str(applet_path), "a") as archive:
                archive.writestr("directory/", b"")
            output_path = directory / "repo.xml"
            self.assertEqual(
                self.render(
                    plugin_path,
                    applet_path,
                    output_path,
                    "https://example.test/repository",
                ),
                1,
            )
            self.assertFalse(output_path.exists())

    def test_plugin_version_mismatch_is_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            plugin_path, applet_path = self.make_packages(
                directory, plugin_pm_version="9.9.9"
            )
            output_path = directory / "repo.xml"
            self.assertEqual(
                self.render(
                    plugin_path,
                    applet_path,
                    output_path,
                    "https://example.test/repository",
                ),
                1,
            )
            self.assertFalse(output_path.exists())

    def test_unexpected_plugin_file_is_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            plugin_path, applet_path = self.make_packages(directory)
            with zipfile.ZipFile(str(plugin_path), "a") as archive:
                archive.writestr("unexpected.txt", "not part of the runtime")
            output_path = directory / "repo.xml"
            self.assertEqual(
                self.render(
                    plugin_path,
                    applet_path,
                    output_path,
                    "https://example.test/repository",
                ),
                1,
            )
            self.assertFalse(output_path.exists())

    def test_build_script_creates_fresh_official_artifacts(self):
        with tempfile.TemporaryDirectory() as temporary:
            checkout = Path(temporary) / "checkout"
            checkout.mkdir()
            for name in ("scripts", "radio-applet", "server-plugin"):
                shutil.copytree(
                    str(ROOT / name),
                    str(checkout / name),
                    ignore=shutil.ignore_patterns(
                        "AppletDist", "__pycache__", "*.pyc"
                    ),
                )
            version = ET.parse(
                str(checkout / "server-plugin" / "HAQuadrant" / "install.xml")
            ).getroot().findtext("version")
            artifact_base_url = (
                "https://github.com/example/haquadrant/releases/download/"
                + version
            )
            environment = os.environ.copy()
            environment["HAQUADRANT_REPO_BASE_URL"] = artifact_base_url
            result = subprocess.run(
                ["bash", "scripts/build.sh"],
                cwd=str(checkout),
                env=environment,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                universal_newlines=True,
                timeout=120,
            )
            self.assertEqual(
                result.returncode, 0, result.stdout + result.stderr
            )
            self.assertIn(
                "Stable LMS repository URL: "
                "https://github.com/example/haquadrant/"
                "releases/latest/download/repo.xml",
                result.stdout,
            )

            dist = checkout / "dist"
            legacy_applet = dist / "HAQuadrant.zip"
            versioned_applet = dist / ("HAQuadrant-Applet-%s.zip" % version)
            plugin_path = dist / ("HAQuadrant-Plugin-%s.zip" % version)
            for applet_path in (legacy_applet, versioned_applet):
                with zipfile.ZipFile(str(applet_path)) as archive:
                    names = archive.namelist()
                self.assertEqual(len(names), 4)
                self.assertEqual(set(names), set(renderer.APPLET_FILES))
                self.assertTrue(all("/" not in name for name in names))

            with zipfile.ZipFile(str(plugin_path)) as archive:
                plugin_names = set(archive.namelist())
                embedded_applet = archive.read("AppletDist/HAQuadrant.zip")
            self.assertTrue(renderer.PLUGIN_REQUIRED_FILES <= plugin_names)
            self.assertIn("Plugin.pm", plugin_names)
            self.assertNotIn("HAQuadrant/Plugin.pm", plugin_names)
            self.assertEqual(embedded_applet, versioned_applet.read_bytes())

            root = ET.parse(str(dist / "repo.xml")).getroot()
            for section, tag, artifact in (
                ("plugins", "plugin", plugin_path),
                ("applets", "applet", versioned_applet),
            ):
                element = root.find("./%s/%s" % (section, tag))
                self.assertIsNotNone(element)
                self.assertEqual(
                    element.findtext("url"),
                    artifact_base_url + "/" + artifact.name,
                )
                self.assertEqual(
                    element.findtext("sha"),
                    hashlib.sha1(artifact.read_bytes()).hexdigest(),
                )
                titles = {
                    item.get("lang"): item.text
                    for item in element.findall("title")
                }
                descriptions = {
                    item.get("lang"): item.text
                    for item in element.findall("desc")
                }
                self.assertEqual(titles.get("NL"), renderer.TITLE_NL)
                self.assertEqual(descriptions.get("NL"), renderer.DESCRIPTION_NL)

            details_titles = {
                item.get("lang"): item.text
                for item in root.findall("./details/title")
            }
            self.assertEqual(
                details_titles.get("NL"), renderer.REPOSITORY_TITLE_NL
            )

    def test_applet_zip_build_is_deterministic(self):
        # The Touch verifies the downloaded applet zip against the SHA-1
        # advertised by LMS/repo.xml, and the installer deletes the old
        # applet before verifying. Extra fields (UT atime) used to make the
        # zip SHA change on every rebuild with an identical payload, so a
        # rebuild between advertisement and download caused a sha mismatch
        # that left the applet deleted. build.sh must strip extra fields so
        # identical sources always produce identical bytes.
        build_script = (ROOT / "scripts" / "build.sh").read_text(encoding="utf-8")
        self.assertIn("zip -rqX", build_script)

        with tempfile.TemporaryDirectory() as temporary:
            checkout = Path(temporary) / "checkout"
            checkout.mkdir()
            for name in ("scripts", "radio-applet", "server-plugin"):
                shutil.copytree(
                    str(ROOT / name),
                    str(checkout / name),
                    ignore=shutil.ignore_patterns(
                        "AppletDist", "__pycache__", "*.pyc"
                    ),
                )
            environment = os.environ.copy()
            environment["HAQUADRANT_REPO_BASE_URL"] = "https://example.test/repo"

            def build():
                result = subprocess.run(
                    ["bash", "scripts/build.sh"],
                    cwd=str(checkout),
                    env=environment,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    universal_newlines=True,
                    timeout=120,
                )
                self.assertEqual(
                    result.returncode, 0, result.stdout + result.stderr
                )
                version = ET.parse(
                    str(checkout / "server-plugin" / "HAQuadrant" / "install.xml")
                ).getroot().findtext("version")
                applet_zip = checkout / "dist" / ("HAQuadrant-Applet-%s.zip" % version)
                return applet_zip.read_bytes()

            first = build()
            # Change only the access times of the sources: a build that embeds
            # atime would produce different bytes here.
            applet_dir = checkout / "radio-applet" / "HAQuadrant"
            for source in applet_dir.iterdir():
                if source.is_file():
                    stat = source.stat()
                    os.utime(str(source), (stat.st_atime + 3600, stat.st_mtime))
            second = build()

            self.assertEqual(first, second)
            # First local file header: extra field length at bytes 28-29 must
            # be zero (no UT/ux extra fields embedded).
            extra_length = int.from_bytes(first[28:30], "little")
            self.assertEqual(extra_length, 0)

    def test_preflight_reads_child_elements_and_legacy_attributes(self):
        official = ET.fromstring(
            "<applet><url>https://example.test/applet.zip</url>"
            "<sha>abc123</sha></applet>"
        )
        legacy = ET.fromstring(
            '<applet url="https://example.test/legacy.zip" sha="def456" />'
        )
        self.assertEqual(
            preflight.repository_value(official, "url"),
            "https://example.test/applet.zip",
        )
        self.assertEqual(preflight.repository_value(official, "sha"), "abc123")
        self.assertEqual(
            preflight.repository_value(legacy, "url"),
            "https://example.test/legacy.zip",
        )
        self.assertEqual(preflight.repository_value(legacy, "sha"), "def456")

    def test_preflight_resolves_relative_official_zip_url(self):
        body = b"PK\x03\x04test zip bytes"
        digest = hashlib.sha1(body).hexdigest()
        element = ET.fromstring(
            "<applet><url>HAQuadrant-Applet-1.2.0.zip</url>"
            "<sha>%s</sha></applet>" % digest
        )
        with mock.patch.object(
            preflight, "http_request", return_value=(200, body)
        ) as request:
            self.assertEqual(
                preflight.check_zip_reference(
                    element, "https://example.test/repository/repo.xml", "Applet"
                ),
                body,
            )
        request.assert_called_once_with(
            "https://example.test/repository/HAQuadrant-Applet-1.2.0.zip"
        )

    def test_legacy_repository_keeps_lms_root_relative_links(self):
        body = b"PK\x03\x04legacy zip"
        digest = hashlib.sha1(body).hexdigest()
        repo_url = "http://lms.example:9000/plugins/HAQuadrant/repo.xml"
        xml_body = (
            '<extensions><applets><applet name="HAQuadrant" target="fab4" '
            'url="HAQuadrant.zip" sha="%s" /></applets></extensions>' % digest
        ).encode("utf-8")
        responses = {
            repo_url: (200, xml_body),
            "http://lms.example:9000/HAQuadrant.zip": (200, body),
        }

        def fake_request(url):
            return responses[url]

        with mock.patch.object(preflight, "HAQUADRANT_REPO_URL", ""), mock.patch.object(
            preflight, "LMS_URL", "http://lms.example:9000"
        ), mock.patch.object(
            preflight, "HAQUADRANT_REQUIRE_PLUGIN", False
        ), mock.patch.object(
            preflight, "http_request", side_effect=fake_request
        ) as request, contextlib.redirect_stdout(io.StringIO()):
            preflight.check_repository()
        self.assertEqual(request.call_count, 2)

    def test_preflight_checks_stable_repository_with_versioned_packages(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            plugin_path, applet_path = self.make_packages(directory)
            repo_path = directory / "repo.xml"
            base_url = (
                "https://github.com/example/haquadrant/releases/download/1.2.0"
            )
            repo_url = (
                "https://github.com/example/haquadrant/"
                "releases/latest/download/repo.xml"
            )
            self.assertEqual(
                self.render(plugin_path, applet_path, repo_path, base_url), 0
            )
            responses = {
                repo_url: (200, repo_path.read_bytes()),
                base_url + "/" + plugin_path.name: (
                    200,
                    plugin_path.read_bytes(),
                ),
                base_url + "/" + applet_path.name: (
                    200,
                    applet_path.read_bytes(),
                ),
            }

            def fake_request(url):
                return responses[url]

            with mock.patch.object(
                preflight, "HAQUADRANT_REPO_URL", repo_url
            ), mock.patch.object(
                preflight, "HAQUADRANT_REQUIRE_PLUGIN", True
            ), mock.patch.object(
                preflight, "http_request", side_effect=fake_request
            ) as request, contextlib.redirect_stdout(io.StringIO()):
                preflight.check_repository()
            self.assertEqual(request.call_count, 3)

    def test_plugin_default_matches_actionable_forecast_example(self):
        plugin = (ROOT / "server-plugin" / "HAQuadrant" / "Plugin.pm").read_text(
            encoding="utf-8"
        )
        match = re.search(
            r"my \$DEFAULT_CONFIG = <<'EOF';\n(.*?)\nEOF", plugin, re.S
        )
        self.assertIsNotNone(match)
        embedded = match.group(1) + "\n"
        expected = (ROOT / "examples" / "forecast.conf").read_text(
            encoding="utf-8"
        )
        self.assertEqual(embedded, expected)
        self.assertIn("virtual.price_advice", embedded)
        self.assertIn("virtual.current_cost", embedded)
        self.assertIn(
            "sensor.electricity_meter_power_consumption | Huidig gebruik | W | 0",
            embedded,
        )
        self.assertIn(
            "sensor.electricity_meter_power_consumption | Huidig verbruik | W | 0",
            embedded,
        )
        self.assertIn(
            "sensor.electricity_meter_power_production | Huidige zonneopbrengst | W | 0",
            embedded,
        )
        self.assertNotIn("sensor.electricity_meter_active_tariff", embedded)
        self.assertRegex(plugin, r"rotation_seconds\s*=>\s*10,")
        self.assertRegex(
            plugin,
            r"power_entity\s*=>\s*'sensor\.electricity_meter_power_consumption'",
        )
        settings = (ROOT / "server-plugin" / "HAQuadrant" / "Settings.pm").read_text(
            encoding="utf-8"
        )
        self.assertIn("power_entity", settings)
        template = (ROOT / "server-plugin" / "HAQuadrant" / "HTML" / "EN" /
                    "plugins" / "HAQuadrant" / "settings" / "basic.html").read_text(
            encoding="utf-8"
        )
        self.assertIn("pref_power_entity", template)

    def test_settings_template_opens_and_closes_the_standard_form(self):
        # settings/header.html opens the settings form; settings/footer.html
        # provides the Save submit button (name="saveSettings"), the CSRF
        # token and the closing </form>. Without the footer include the page
        # renders but cannot be saved, as the Nornode reference templates do.
        template = (ROOT / "server-plugin" / "HAQuadrant" / "HTML" / "EN" /
                    "plugins" / "HAQuadrant" / "settings" / "basic.html").read_text(
            encoding="utf-8"
        )
        self.assertTrue(
            template.lstrip().startswith("[% PROCESS settings/header.html %]"),
            "settings template must open the standard settings form",
        )
        self.assertTrue(
            template.rstrip().endswith("[% PROCESS settings/footer.html %]"),
            "settings template must close with the footer that renders Save",
        )

    def test_applet_localization_tokens_are_defined(self):
        strings = {}
        dutch = {}
        token = None
        strings_path = ROOT / "radio-applet" / "HAQuadrant" / "strings.txt"
        for line in strings_path.read_text(encoding="utf-8").splitlines():
            if not line:
                continue
            if not line.startswith("\t"):
                token = line
            elif line.startswith("\tEN\t"):
                strings[token] = line.split("\t", 2)[2]
            elif line.startswith("\tNL\t"):
                dutch[token] = line.split("\t", 2)[2]

        self.assertEqual(strings.get("HA_QUADRANT"), "HA Quadrant")
        self.assertEqual(
            strings.get("HA_QUADRANT_WATTSUN_CONFIG"),
            "Wattson: configure a power sensor",
        )
        self.assertEqual(
            strings.get("HA_QUADRANT_NEXT_IN"), "%d/%d  next in %ds"
        )
        price_tokens = {
            "HA_QUADRANT_PRICE_CHEAP": ("Cheap", "Goedkoop"),
            "HA_QUADRANT_PRICE_EXPENSIVE": ("Expensive", "Duur"),
            "HA_QUADRANT_PRICE_REMAINING": ("%d min left", "nog %d min"),
            "HA_QUADRANT_PRICE_UNTIL": ("in %d min", "over %d min"),
            "HA_QUADRANT_PRICE_UNKNOWN": ("time unknown", "tijd onbekend"),
            "HA_QUADRANT_PRICE_FROM": ("from %s", "vanaf %s"),
            "HA_QUADRANT_PRICE_UNTIL_TIME": ("until %s", "tot %s"),
        }
        for token, (english, nl) in price_tokens.items():
            self.assertEqual(strings.get(token), english, token)
            self.assertEqual(dutch.get(token), nl, token)

        status_tokens = {
            "HA_QUADRANT_UNCONFIGURED": (
                "HAQuadrant: set screens in LMS settings",
                "HAQuadrant: stel schermen in via de LMS-instellingen",
            ),
            "HA_QUADRANT_WAITING": (
                "HAQuadrant: waiting for data",
                "HAQuadrant: wachten op gegevens",
            ),
        }
        for token, (english, nl) in status_tokens.items():
            self.assertEqual(strings.get(token), english, token)
            self.assertEqual(dutch.get(token), nl, token)

        applet_path = ROOT / "radio-applet" / "HAQuadrant" / "HAQuadrantApplet.lua"
        meta_path = ROOT / "radio-applet" / "HAQuadrant" / "HAQuadrantMeta.lua"
        applet = applet_path.read_text(encoding="utf-8")
        meta = meta_path.read_text(encoding="utf-8")
        all_used_tokens = []
        for source in (applet, meta):
            used_tokens = re.findall(
                r'(?:self|meta):string\("([A-Z0-9_]+)"', source
            )
            used_tokens += re.findall(
                r'localeText\(self,\s*"([A-Z0-9_]+)"', source
            )
            all_used_tokens.extend(used_tokens)
            for used_token in used_tokens:
                self.assertIn(used_token, strings)
                self.assertIn(used_token, dutch)
        for token in price_tokens:
            self.assertIn(token, all_used_tokens, token)
        for token in status_tokens:
            self.assertIn(token, all_used_tokens, token)

        self.assertIn(
            'self:string("HA_QUADRANT_NEXT_IN", self.screenIndex, count, remaining)',
            applet,
        )
        self.assertNotIn('"Wattson: configure a power sensor"', applet)
        self.assertNotIn('string.format("%d/%d  next in %ds"', applet)
        self.assertNotIn('"HAQuadrant: set screens in LMS settings"', applet)
        self.assertNotIn('"HAQuadrant: waiting for data"', applet)

    def test_server_ui_strings_and_metadata_have_dutch_translations(self):
        strings_path = ROOT / "server-plugin" / "HAQuadrant" / "strings.txt"
        translations = {"EN": {}, "NL": {}}
        token = None
        for line in strings_path.read_text(encoding="utf-8").splitlines():
            if not line:
                continue
            if not line.startswith("\t"):
                token = line
            elif line.startswith("\tEN\t"):
                translations["EN"][token] = line.split("\t", 2)[2]
            elif line.startswith("\tNL\t"):
                translations["NL"][token] = line.split("\t", 2)[2]

        template_path = (
            ROOT / "server-plugin" / "HAQuadrant" / "HTML" / "EN" /
            "plugins" / "HAQuadrant" / "settings" / "basic.html"
        )
        template = template_path.read_text(encoding="utf-8")
        tokens = set(re.findall(r'"([A-Z0-9_]+)"\s*\|\s*string', template))
        tokens.update(re.findall(r'title="([A-Z0-9_]+)"', template))
        tokens.update(re.findall(r'desc="([A-Z0-9_]+)"', template))
        self.assertIn("PLUGIN_HAQUADRANT", translations["EN"])
        self.assertIn("PLUGIN_HAQUADRANT_DESC", translations["EN"])
        tokens.update(("PLUGIN_HAQUADRANT", "PLUGIN_HAQUADRANT_DESC"))
        for token in tokens:
            self.assertIn(token, translations["EN"], token)
            self.assertIn(token, translations["NL"], token)
            self.assertTrue(translations["NL"][token].strip(), token)
        for token in translations["EN"]:
            self.assertIn(token, translations["NL"], token)

        plugin = (ROOT / "server-plugin" / "HAQuadrant" / "Plugin.pm").read_text(
            encoding="utf-8"
        )
        self.assertIn("string('PLUGIN_HAQUADRANT')", plugin)
        self.assertIn("string('PLUGIN_HAQUADRANT_DESC')", plugin)
        self.assertIn("string('PLUGIN_HAQUADRANT_COST_WARNING')", plugin)
        self.assertEqual(
            translations["EN"].get("PLUGIN_HAQUADRANT_COST_WARNING"),
            "Expensive at this rate",
        )
        self.assertEqual(
            translations["NL"].get("PLUGIN_HAQUADRANT_COST_WARNING"),
            "Duur als je zo doorgaat",
        )
        for token in (
            "PLUGIN_HAQUADRANT_COUNTDOWN_DAY",
            "PLUGIN_HAQUADRANT_COUNTDOWN_HOUR",
            "PLUGIN_HAQUADRANT_COUNTDOWN_MINUTE",
        ):
            self.assertIn("string('%s')" % token, plugin)
        self.assertEqual(
            translations["EN"].get("PLUGIN_HAQUADRANT_COUNTDOWN_DAY"), "%dd"
        )
        self.assertEqual(
            translations["NL"].get("PLUGIN_HAQUADRANT_COUNTDOWN_DAY"), "%dd"
        )
        self.assertEqual(
            translations["EN"].get("PLUGIN_HAQUADRANT_COUNTDOWN_HOUR"), "%dh"
        )
        self.assertEqual(
            translations["NL"].get("PLUGIN_HAQUADRANT_COUNTDOWN_HOUR"), "%du"
        )
        self.assertEqual(
            translations["EN"].get("PLUGIN_HAQUADRANT_COUNTDOWN_MINUTE"), "%d min"
        )
        self.assertEqual(
            translations["NL"].get("PLUGIN_HAQUADRANT_COUNTDOWN_MINUTE"), "%d min"
        )
        self.assertIn('<title lang="NL">HA Quadrant-screensaver</title>', plugin)
        self.assertIn('<desc lang="NL">Vier roterende schermtypes:', plugin)
        for hardcoded in (
            "Home Assistant connection",
            "Seconds per screen",
            "Relative cheapness color",
            "Screen configuration",
            "Applet installer",
        ):
            self.assertNotIn(hardcoded, template)


class AppletSourceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        applet_dir = ROOT / "radio-applet" / "HAQuadrant"
        cls.applet = (applet_dir / "HAQuadrantApplet.lua").read_text(
            encoding="utf-8"
        )
        cls.util = (applet_dir / "HAQuadrantUtil.lua").read_text(
            encoding="utf-8"
        )
        cls.plugin = (ROOT / "server-plugin" / "HAQuadrant" / "Plugin.pm").read_text(
            encoding="utf-8"
        )
        cls.plugin_util = (ROOT / "server-plugin" / "HAQuadrant" / "Util.pm").read_text(
            encoding="utf-8"
        )

    def test_squeezeplay_sandbox_globals_are_explicitly_captured(self):
        for name in ("pcall", "tonumber", "tostring", "type"):
            pattern = r"(?m)^local\s+" + name + r"\s*=\s*" + name + r"\s*$"
            self.assertRegex(self.applet, pattern)
        for name in ("tonumber", "tostring", "type", "pcall"):
            pattern = r"(?m)^local\s+" + name + r"\s*=\s*" + name + r"\s*$"
            self.assertRegex(self.util, pattern)
        for name in ("math", "string", "os"):
            pattern = (
                r'(?m)^local\s+'
                + name
                + r'\s*=\s*require\("'
                + name
                + r'"\)\s*$'
            )
            self.assertRegex(self.util, pattern)
        # The meta runs inside the same module()/oo.class sandbox: globals
        # used inside its functions (pcall, require) must be captured as
        # locals too, or they resolve to nil on the device.
        meta_path = ROOT / "radio-applet" / "HAQuadrant" / "HAQuadrantMeta.lua"
        meta = meta_path.read_text(encoding="utf-8")
        for name in ("pcall", "require"):
            pattern = r"(?m)^local\s+" + name + r"\s*=\s*" + name + r"\s*$"
            self.assertRegex(meta, pattern)

    def test_meta_registers_the_screensaver_with_the_framework(self):
        # The Touch Screensavers list is built at boot: discover() runs each
        # applet meta's configureApplet(), which must call the ScreenSavers
        # service addScreenSaver with the applet name and its open/close
        # methods. If that registration breaks, the applet silently
        # disappears from the Screensavers list while still being installed.
        meta_path = ROOT / "radio-applet" / "HAQuadrant" / "HAQuadrantMeta.lua"
        meta = meta_path.read_text(encoding="utf-8")
        applet_path = ROOT / "radio-applet" / "HAQuadrant" / "HAQuadrantApplet.lua"
        applet = applet_path.read_text(encoding="utf-8")
        self.assertIn("function configureApplet", meta)
        self.assertIn('"addScreenSaver"', meta)
        self.assertIn('"HAQuadrant"', meta)
        self.assertIn('"openScreensaver"', meta)
        self.assertIn('"closeScreensaver"', meta)
        self.assertIn("function openScreensaver", applet)
        self.assertIn("function closeScreensaver", applet)

    def test_server_resolution_uses_real_squeezeplay_api(self):
        # AppletManager has no getCurrentPlayer method; the framework exposes
        # the current player as a service and the server through the player's
        # documented getSlimServer() method, as in the Nornode/lms-ha-screensaver
        # reference. Calling nonexistent methods crashed openScreensaver
        # before window:show().
        self.assertNotIn("appletManager:getCurrentPlayer", self.applet)
        self.assertNotIn(":getServer(", self.applet)
        self.assertNotIn("player.slimServer", self.applet)
        self.assertIn('appletManager:callService("getCurrentPlayer")', self.applet)
        self.assertIn("player:getSlimServer()", self.applet)

    def test_fit_ladder_jumps_to_estimated_size(self):
        # Rendering every ladder candidate allocated a full text surface per
        # candidate on the Touch; an unfittable value (e.g. an ISO timestamp
        # cell) allocated megabytes per redraw until the player ran out of
        # memory and restarted about a minute after activation. The loop must
        # jump to Util.fitEstimate's estimate after one measurement while
        # still walking the legacy candidate list from there.
        body = self.applet.split("function _drawFitted", 1)[1].split(
            "function _drawCell", 1
        )[0]
        self.assertIn("Util.fitEstimate(", body)
        self.assertIn("Util.nextFitSize(size, minSize, alignParity)", body)
        self.assertIn("function _M.fitEstimate", self.util)

    def test_fetch_response_is_contained_and_shape_checked(self):
        # Comet calls the response callback with the raw event as the only
        # argument and without pcall; a non-table payload used to raise an
        # uncaught error inside the network dispatch. The handler must be
        # pcall-contained, shape-checked and session-guarded.
        self.assertIn("function _handleScreensResponse", self.applet)
        self.assertIn('type(chunk) ~= "table"', self.applet)
        self.assertIn('type(chunk.data) ~= "table"', self.applet)
        self.assertIn("session ~= self.sessionSeq", self.applet)
        callback = self.applet.split("function(chunk, err)", 1)[1].split(
            "playerId or ", 1
        )[0]
        self.assertIn("pcall(function()", callback)
        self.assertIn("self:_handleScreensResponse(chunk, err, token, session)", callback)

    def test_entry_points_are_contained(self):
        # The framework dispatches window listeners and the screensaver
        # open/close calls without pcall; an escaping error kills the jive
        # event task and restarts the player.
        self.assertIn("local function guardedListener", self.applet)
        open_body = self.applet.split("function openScreensaver", 1)[1].split(
            "function _openScreensaver", 1
        )[0]
        self.assertIn("pcall(function()", open_body)
        close_body = self.applet.split("function closeScreensaver", 1)[1].split(
            "function _closeScreensaver", 1
        )[0]
        self.assertIn("pcall(function()", close_body)
        cleanup_body = self.applet.split("function _cleanup", 1)[1].split(
            "function _requestRedraw", 1
        )[0]
        self.assertIn("if self.cleanedUp then", cleanup_body)

    def test_remaining_seconds_tolerates_missing_rotation(self):
        self.assertIn(
            "rotationSeconds = tonumber(rotationSeconds) or 10", self.util
        )

    def test_draw_fitted_normalizes_locale_tables_before_draw_text(self):
        body = self.applet.split("function _drawFitted", 1)[1].split(
            "function _drawCell", 1
        )[0]
        normalize = body.index("text = tostring(text)")
        draw_text = body.index("Surface:drawText")
        self.assertLess(normalize, draw_text)
        self.assertNotIn('if not text or text == "" then', body)

    def test_renderer_rectangles_use_inclusive_coordinate_helper(self):
        self.assertNotRegex(self.applet, r"\.filledRectangle\s*\(")
        self.assertIn("Util.fillRect", self.applet)
        self.assertIn("Util.fillGradient", self.applet)
        self.assertIn("function _M.fillGradient", self.util)
        self.assertIn("function _M.mixColor", self.util)
        self.assertIn("rect.x + rect.w - 1", self.util)
        self.assertIn("rect.y + rect.h - 1", self.util)

    def test_fibonacci_fit_helper_preserves_legacy_text_contracts(self):
        self.assertIn(
            "local FIBONACCI = { 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144 }",
            self.util,
        )
        self.assertIn("function _M.nextFitSize", self.util)
        self.assertIn(
            "Util.nextFitSize(size, minSize, alignParity)", self.applet
        )
        # The visual layer must not silently shrink the established text
        # regions while introducing the new type scale and cards.
        self.assertIn("math.floor(inner.h * 0.22)", self.applet)
        self.assertIn("math.floor(inner.h * 0.18)", self.applet)
        self.assertIn("DESIGN.minFont.quadrantValue", self.applet)
        self.assertIn("DESIGN.minFont.wattsonValue", self.applet)

    def test_locale_fallback_preserves_missing_tokens(self):
        self.assertIn("function _M.normalizeText", self.util)
        self.assertIn("if value == nil then", self.util)
        self.assertIn("pcall(self.string, self, token, ...)", self.applet)
        self.assertIn("return Util.normalizeText(value)", self.applet)
        self.assertIn("if value == nil then", self.applet)

    def test_clock_fields_are_additive_and_legacy_clock_stays_unchanged(self):
        # Without fields the legacy full-body text rect and accent positions
        # return pixel-for-pixel; with fields the digits own a
        # Fibonacci-capped top band and the values a display-height row.
        self.assertIn("text = { x = 0, y = 0, w = w, h = h }", self.util)
        self.assertIn("function _M.clockFieldRect", self.util)
        self.assertIn("FONT_BOLD, DESIGN.font.clock, DESIGN.minFont.clock", self.applet)
        self.assertIn("DESIGN.space.mega", self.util)
        self.assertIn("DESIGN.font.clockFieldLabel", self.applet)
        self.assertIn("DESIGN.font.clockFieldValue", self.applet)
        self.assertIn("DESIGN.minFont.clockFieldValue", self.applet)
        self.assertIn(
            "self:_drawClock(surf, w, bodyH, background, priceAccent)\n"
            "        _drawClockFields(self, surf, cells, w, bodyH)",
            self.applet,
        )
        clock = self.applet.split("function _drawClock", 1)[1].split(
            "local function valueColorForCell", 1
        )[0]
        self.assertNotIn("clockField", clock)
        self.assertIn("Util.cellText(cell, false)", self.applet)

    def test_config_color_override_is_plumbed(self):
        # A config line may name a color for a cell; the plugin validates it,
        # flags it with color_override, and the applet prefers it over
        # derived colors and the shared price background in clock and
        # quadrant cells.
        self.assertIn("sub _parseCellOptions", self.plugin_util)
        self.assertIn("VALID_CELL_COLORS", self.plugin_util)
        self.assertIn("color_override", self.plugin)
        self.assertIn("color_override", self.applet)

    def test_color_names_are_consistent_everywhere(self):
        # The documented color names must match the plugin validation list
        # and the applet COLORS table exactly. The applet resolves tokens
        # case-sensitively, so a name that is valid in one place but not
        # another fails silently on the Touch.
        m = re.search(
            r"%VALID_CELL_COLORS = map \{ \$_ => 1 \} qw\((.*?)\);",
            self.plugin_util,
            re.S,
        )
        self.assertIsNotNone(m, "plugin color list not found")
        perl_colors = set(m.group(1).split())
        colors_block = self.util.split("local COLORS = {", 1)[1].split("}", 1)[0]
        lua_colors = set(re.findall(r"^\s*(\w+)\s*=", colors_block, re.M))
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        m = re.search(r"Valid colors.*?:(.*?)\. Unknown names", readme, re.S)
        self.assertIsNotNone(m, "README color list not found")
        readme_colors = set(re.findall(r"`(\w+)`", m.group(1)))
        self.assertEqual(perl_colors, lua_colors)
        self.assertEqual(perl_colors, readme_colors)

    def test_publishable_ui_has_no_parallel_web_renderer(self):
        self.assertEqual(
            set(renderer.APPLET_FILES),
            {
                "HAQuadrantApplet.lua",
                "HAQuadrantMeta.lua",
                "HAQuadrantUtil.lua",
                "strings.txt",
            },
        )
        self.assertFalse(
            any(name.endswith((".html", ".css", ".js")) for name in renderer.APPLET_FILES)
        )


if __name__ == "__main__":
    unittest.main()
