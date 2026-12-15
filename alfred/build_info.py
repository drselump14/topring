"""Generates workflow/info.json. Run after editing; install.sh converts it."""
import json

FILTER, ACTION, NOTIFY = (
    "6C73131E-AC4F-4C14-8BA9-0077740CFE17",
    "E2FED3D1-14C5-4DF4-B4C4-12BBFF84F301",
    "14A5FAB2-2DFE-4CF8-AF3A-4B120F55878C",
)

info = {
    "bundleid": "com.drselump14.ringview",
    "name": "RingView",
    "category": "Productivity",
    "description": "Control the RingView live camera window",
    "createdby": "drselump14",
    "webaddress": "",
    "version": "0.1.0",
    "disabled": False,
    "readme": "Keyword: ring. Pick a camera or a control. Talks to RingView through ringview:// URLs.",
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
                "subtext": "Show a camera or control RingView",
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
                    "  echo \"RingView not installed (run scripts/bundle.sh --install)\"\n"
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
                "title": "RingView",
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

with open("workflow/info.json", "w") as f:
    json.dump(info, f, indent=2)
    f.write("\n")
