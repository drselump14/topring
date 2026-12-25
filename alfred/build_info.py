"""Generates workflow/info.json. Run after editing; install.sh converts it.

With --cameras CACHE --out FILE it also adds one root-search keyword per camera
from TopRing's camera cache (install.sh does this, so the committed info.json
stays free of anyone's camera names).
"""
import argparse
import json
import uuid

FILTER, ACTION, NOTIFY = (
    "6C73131E-AC4F-4C14-8BA9-0077740CFE17",
    "E2FED3D1-14C5-4DF4-B4C4-12BBFF84F301",
    "14A5FAB2-2DFE-4CF8-AF3A-4B120F55878C",
)

info = {
    "bundleid": "com.drselump14.ringview",
    "name": "TopRing",
    "category": "Productivity",
    "description": "Control the TopRing live camera window",
    "createdby": "drselump14",
    "webaddress": "",
    "version": "0.1.0",
    "disabled": False,
    "readme": "Keyword: ring. Pick a camera or a control. Talks to TopRing through ringview:// URLs.",
    "objects": [
        {
            "uid": FILTER,
            "type": "alfred.workflow.input.scriptfilter",
            "version": 3,
            "config": {
                "keyword": "ring",
                "withspace": True,
                "argumenttype": 1,
                "argumenttrimmode": 0,
                "argumenttreatemptyqueryasnil": True,
                "alfredfiltersresults": True,
                "alfredfiltersresultsmatchmode": 0,
                "title": "Ring cameras",
                "subtext": "Show a camera or control TopRing",
                "runningsubtext": "loading",
                "type": 0,
                "script": "/usr/bin/python3 filter.py \"$1\"",
                "scriptargtype": 1,
                "scriptfile": "",
                "escaping": 102,
                "queuedelaycustom": 3,
                "queuedelayimmediatelyinitially": True,
                "queuedelaymode": 0,
                "queuemode": 1,
            },
        },
        {
            "uid": ACTION,
            "type": "alfred.workflow.action.script",
            "version": 2,
            "config": {
                "type": 0,
                "script": (
                    "cmd=\"$1\"\n"
                    "if ! open -g \"ringview://$cmd\" 2>/dev/null; then\n"
                    "  echo \"TopRing not installed (run scripts/bundle.sh --install)\"\n"
                    "fi"
                ),
                "scriptfile": "",
                "scriptargtype": 1,
                "escaping": 102,
                "concurrently": False,
            },
        },
        {
            "uid": NOTIFY,
            "type": "alfred.workflow.output.notification",
            "version": 1,
            "config": {
                "output": 0,
                "sticky": False,
                "title": "TopRing",
                "text": "{query}",
                "lastpathcomponent": False,
                "onlyshowifquerypopulated": True,
                "removeextension": False,
            },
        },
    ],
    "connections": {
        FILTER: [{"destinationuid": ACTION, "modifiers": 0, "modifiersubtext": "", "vitoclose": False}],
        ACTION: [{"destinationuid": NOTIFY, "modifiers": 0, "modifiersubtext": "", "vitoclose": False}],
    },
    "uidata": {
        FILTER: {"xpos": 50, "ypos": 50},
        ACTION: {"xpos": 300, "ypos": 50},
        NOTIFY: {"xpos": 550, "ypos": 50},
    },
}


def add_camera_keywords(info, cameras):
    """One keyword per camera: typing its name in Alfred's main search shows it."""
    for i, cam in enumerate(cameras):
        kw = str(uuid.uuid5(uuid.NAMESPACE_URL, "topring-kw-" + cam["id"])).upper()
        arg = str(uuid.uuid5(uuid.NAMESPACE_URL, "topring-arg-" + cam["id"])).upper()
        info["objects"] += [
            {
                "uid": kw,
                "type": "alfred.workflow.input.keyword",
                "version": 1,
                "config": {
                    "keyword": cam["name"],
                    "withspace": False,
                    "argumenttype": 2,
                    "text": cam["name"] + " camera",
                    "subtext": "Show in TopRing",
                },
            },
            {
                "uid": arg,
                "type": "alfred.workflow.utility.argument",
                "version": 1,
                "config": {"argument": "camera/" + cam["id"], "passthroughargument": False, "variables": {}},
            },
        ]
        info["connections"][kw] = [{"destinationuid": arg, "modifiers": 0, "modifiersubtext": "", "vitoclose": False}]
        info["connections"][arg] = [{"destinationuid": ACTION, "modifiers": 0, "modifiersubtext": "", "vitoclose": False}]
        info["uidata"][kw] = {"xpos": 50, "ypos": 200 + i * 120}
        info["uidata"][arg] = {"xpos": 220, "ypos": 230 + i * 120}


ap = argparse.ArgumentParser()
ap.add_argument("--cameras", help="TopRing cameras.json; adds root-search keywords")
ap.add_argument("--out", default="workflow/info.json")
ap.add_argument("--keyword", help="keyword for the camera/control list (default: ring)")
opts = ap.parse_args()
if opts.keyword:
    info["objects"][0]["config"]["keyword"] = opts.keyword
if opts.cameras:
    try:
        with open(opts.cameras) as f:
            add_camera_keywords(info, json.load(f).get("cameras", []))
    except (OSError, ValueError):
        pass

with open(opts.out, "w") as f:
    json.dump(info, f, indent=2)
    f.write("\n")
