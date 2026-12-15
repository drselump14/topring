#!/usr/bin/env python3
"""Alfred script filter for TopRing: cameras from the app's cache + controls."""
import json
import os
import sys

CACHE = os.path.expanduser("~/Library/Application Support/TopRing/cameras.json")
APP = os.path.expanduser("~/Applications/TopRing.app")


def item(title, subtitle, arg, match=None, icon=None):
    it = {"title": title, "subtitle": subtitle, "arg": arg, "uid": "ringview-" + arg,
          "match": match or title}
    if icon:
        it["icon"] = {"path": icon}
    return it


def showing_now(cache):
    """Camera streaming now, or None when the app is stopped or gone."""
    try:
        os.kill(cache["pid"], 0)
    except (KeyError, TypeError, OSError):
        return None
    return cache.get("showing")


def main():
    try:
        with open(CACHE) as f:
            cache = json.load(f)
    except (OSError, ValueError):
        cache = {"cameras": [], "showing": None}

    showing = showing_now(cache)
    items = []
    if not os.path.isdir(APP):
        items.append({"title": "TopRing is not installed",
                      "subtitle": "Run scripts/bundle.sh --install in the topring repo",
                      "valid": False})

    for cam in cache.get("cameras", []):
        current = cam["id"] == showing
        items.append(item(cam["name"],
                          ("● Showing now — " if current else "Show ") + cam["id"],
                          "camera/" + cam["id"],
                          match=f'{cam["name"]} {cam["id"]} camera'))

    items += [
        item("Show / Hide", "Toggle the Ring window (hiding stops the stream)", "toggle", "show hide toggle"),
        item("Next camera", "Switch to the next camera", "next", "next"),
        item("Previous camera", "Switch to the previous camera", "prev", "previous prev"),
        item("Mute / Unmute", "Toggle camera audio", "mute", "mute unmute audio sound"),
        item("Reconnect", "Start a fresh live session", "reconnect", "reconnect refresh reload"),
        item("Hide and stop", "Hide the window and stop streaming", "hide", "hide stop"),
        item("Quit TopRing", "Quit the app", "quit", "quit exit close"),
    ]
    if not cache.get("cameras"):
        items.insert(0, item("Open TopRing", "Camera list appears after the first launch", "show", "open show"))

    json.dump({"items": items}, sys.stdout)


main()
