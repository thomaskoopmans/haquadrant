#!/usr/bin/env python3
"""Render the official Lyrion repository XML for HAQuadrant.

The input packages are inspected rather than trusted by filename.  The plugin
zip must have its Perl metadata at archive root; the applet zip must remain
flat.  Only Python's standard library is used.
"""

import argparse
import hashlib
from pathlib import Path
import re
import sys
import urllib.parse
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape
import zipfile


DEFAULT_BASE_URL = "https://example.invalid/haquadrant"
APPLET_FILES = (
    "HAQuadrantApplet.lua",
    "HAQuadrantMeta.lua",
    "HAQuadrantUtil.lua",
    "strings.txt",
)
APPLET_TARGET = "baby|fab4|jive|squeezeplay|jivelite"
DESCRIPTION = (
    "Four rotating screen types: quadrants, a price-colored clock, a Wattson "
    "power display and a large Home Assistant energy dashboard, designed for "
    "reading at two meters."
)
TITLE_NL = "HA Quadrant-screensaver"
DESCRIPTION_NL = (
    "Vier roterende schermtypes: quadranten, een klok die meekleurt met de "
    "stroomprijs, een Wattson-vermogensweergave en een groot Home "
    "Assistant-energiedashboard, ontworpen om op twee meter afstand te lezen."
)
REPOSITORY_TITLE_NL = "HAQuadrant-repository"
PLUGIN_REQUIRED_FILES = {
    "Plugin.pm",
    "Settings.pm",
    "Util.pm",
    "install.xml",
    "strings.txt",
    "HTML/EN/plugins/HAQuadrant/settings/basic.html",
    "AppletDist/HAQuadrant.zip",
}
PLUGIN_ALLOWED_FILES = PLUGIN_REQUIRED_FILES | {
    "AppletDist/HAQuadrant.zip.sha1",
}


class RepositoryError(Exception):
    """An input package or repository setting is invalid."""


def sha1_file(path):
    digest = hashlib.sha1()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def xml_attribute(value):
    return escape(str(value), {'"': "&quot;", "'": "&apos;"})


def xml_text(value):
    return escape(str(value))


def normalized_base_url(value):
    parsed = urllib.parse.urlsplit(value)
    if (
        parsed.scheme not in ("http", "https")
        or not parsed.netloc
        or parsed.query
        or parsed.fragment
    ):
        raise RepositoryError(
            "base URL must be an HTTP(S) URL without a query or fragment"
        )
    return value.rstrip("/")


def github_latest_repository_url(base_url):
    """Return the stable LMS URL for a GitHub Releases download base."""
    match = re.match(
        r"^(https://github\.com/[^/]+/[^/]+)/releases/download/[^/]+$",
        base_url.rstrip("/"),
    )
    if not match:
        return None
    return match.group(1) + "/releases/latest/download/repo.xml"


def plugin_metadata(plugin_zip, expected_version):
    try:
        with zipfile.ZipFile(str(plugin_zip)) as archive:
            name_list = archive.namelist()
            names = set(name_list)
            if len(name_list) != len(names):
                raise RepositoryError("plugin zip contains duplicate entries")
            missing = sorted(PLUGIN_REQUIRED_FILES - names)
            if missing:
                raise RepositoryError(
                    "plugin zip is missing required files: "
                    + ", ".join(missing)
                )
            unexpected = []
            for name in names:
                if name.startswith("/") or ".." in Path(name).parts:
                    raise RepositoryError("plugin zip contains an unsafe path")
                if name.endswith("/"):
                    if not any(
                        allowed.startswith(name) for allowed in PLUGIN_ALLOWED_FILES
                    ):
                        unexpected.append(name)
                elif name not in PLUGIN_ALLOWED_FILES:
                    unexpected.append(name)
            if unexpected:
                raise RepositoryError(
                    "plugin zip contains unexpected files: "
                    + ", ".join(sorted(unexpected))
                )
            install_root = ET.fromstring(archive.read("install.xml"))
            plugin_pm = archive.read("Plugin.pm").decode("utf-8")
    except zipfile.BadZipFile as error:
        raise RepositoryError("plugin download is not a valid zip") from error
    except KeyError as error:
        raise RepositoryError("plugin zip metadata cannot be read") from error
    except ET.ParseError as error:
        raise RepositoryError("plugin install.xml is invalid") from error

    def install_text(path):
        value = install_root.findtext(path, default="")
        return value.strip()

    version = install_text("version")
    creator = install_text("creator")
    min_target = install_text("targetApplication/minVersion")
    max_target = install_text("targetApplication/maxVersion")
    if not version or not creator or not min_target or not max_target:
        raise RepositoryError("plugin install.xml lacks version, creator or target")
    if version != expected_version:
        raise RepositoryError(
            "plugin install.xml version %s does not match build version %s"
            % (version, expected_version)
        )
    version_match = re.search(
        r"our\s+\$VERSION\s*=\s*['\"]([^'\"]+)['\"]", plugin_pm
    )
    if not version_match or version_match.group(1) != version:
        raise RepositoryError("Plugin.pm and install.xml versions do not match")
    return {
        "version": version,
        "creator": creator,
        "min_target": min_target,
        "max_target": max_target,
    }


def validate_applet_zip(applet_zip):
    try:
        with zipfile.ZipFile(str(applet_zip)) as archive:
            names = archive.namelist()
    except zipfile.BadZipFile as error:
        raise RepositoryError("applet download is not a valid zip") from error
    if len(names) != len(set(names)) or set(names) != set(APPLET_FILES):
        raise RepositoryError(
            "applet zip must contain exactly: " + ", ".join(APPLET_FILES)
        )
    if any("/" in name for name in names):
        raise RepositoryError("applet zip must be flat (zero directory entries)")


def render_repository(args):
    version = args.version
    if not re.match(r"^[0-9A-Za-z][0-9A-Za-z._+-]*$", version):
        raise RepositoryError("version contains unsupported characters")
    if version not in args.plugin_zip.name or version not in args.applet_zip.name:
        raise RepositoryError("both package filenames must contain the version")

    metadata = plugin_metadata(args.plugin_zip, version)
    validate_applet_zip(args.applet_zip)
    base_url = normalized_base_url(args.base_url)
    plugin_url = base_url + "/" + args.plugin_zip.name
    applet_url = base_url + "/" + args.applet_zip.name
    plugin_sha = sha1_file(args.plugin_zip)
    applet_sha = sha1_file(args.applet_zip)

    lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        "<extensions>",
        "  <details>",
        '    <title lang="EN">HAQuadrant repository</title>',
        '    <title lang="NL">%s</title>' % xml_text(REPOSITORY_TITLE_NL),
        "  </details>",
        "  <plugins>",
        '    <plugin name="HAQuadrant" version="%s" minTarget="%s" maxTarget="%s">'
        % (
            xml_attribute(metadata["version"]),
            xml_attribute(metadata["min_target"]),
            xml_attribute(metadata["max_target"]),
        ),
        '      <title lang="EN">HA Quadrant Screensaver</title>',
        '      <title lang="NL">%s</title>' % xml_text(TITLE_NL),
        "      <desc lang=\"EN\">%s</desc>" % xml_text(DESCRIPTION),
        "      <desc lang=\"NL\">%s</desc>" % xml_text(DESCRIPTION_NL),
        "      <creator>%s</creator>" % xml_text(metadata["creator"]),
        "      <url>%s</url>" % xml_text(plugin_url),
        "      <sha>%s</sha>" % plugin_sha,
        "    </plugin>",
        "  </plugins>",
        "  <applets>",
        '    <applet name="HAQuadrant" version="%s" minTarget="7.7" maxTarget="*" target="%s">'
        % (xml_attribute(version), xml_attribute(APPLET_TARGET)),
        '      <title lang="EN">HA Quadrant Screensaver</title>',
        '      <title lang="NL">%s</title>' % xml_text(TITLE_NL),
        "      <desc lang=\"EN\">%s</desc>" % xml_text(DESCRIPTION),
        "      <desc lang=\"NL\">%s</desc>" % xml_text(DESCRIPTION_NL),
        "      <creator>%s</creator>" % xml_text(metadata["creator"]),
        "      <url>%s</url>" % xml_text(applet_url),
        "      <sha>%s</sha>" % applet_sha,
        "    </applet>",
        "  </applets>",
        "</extensions>",
    ]
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return plugin_sha, applet_sha


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", required=True)
    parser.add_argument("--plugin-zip", required=True, type=Path)
    parser.add_argument("--applet-zip", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--base-url", default=DEFAULT_BASE_URL)
    return parser.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)
    try:
        stable_url = github_latest_repository_url(
            normalized_base_url(args.base_url)
        )
        plugin_sha, applet_sha = render_repository(args)
    except (RepositoryError, OSError, UnicodeError) as error:
        print("ERROR: %s" % error, file=sys.stderr)
        return 1
    print("Wrote %s" % args.output)
    print("Plugin SHA-1: %s" % plugin_sha)
    print("Applet SHA-1: %s" % applet_sha)
    if stable_url:
        print("Stable LMS repository URL: %s" % stable_url)
    return 0


if __name__ == "__main__":
    sys.exit(main())
