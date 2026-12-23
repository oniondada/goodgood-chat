"""Offline shape and marker checks only. Does not implement encryption."""
import copy
import sys
from pathlib import Path

import yaml


def check(event, marker):
    content = event["content"]
    if event["type"] != "m.room.encrypted":
        raise ValueError("unexpected event")
    if content.get("algorithm") != "m.megolm.v1.aes-sha2":
        raise ValueError("unexpected algorithm")
    for field in ("session_id", "ciphertext"):
        if not isinstance(content.get(field), str) or not content[field]:
            raise ValueError("missing field")
    if {"body", "formatted_body", "msgtype"} & content.keys() or marker in str(event):
        raise ValueError("plaintext marker")


def main(root):
    def load(name):
        return yaml.safe_load((root / (name + ".yaml")).read_text(encoding="utf-8"))

    encrypted = load("m.room.encrypted$megolm")
    text = load("m.room.message$m.text")
    marker = "synthetic-gg-control"
    check(encrypted, marker)
    missing = copy.deepcopy(encrypted)
    del missing["content"]["ciphertext"]
    exposed = copy.deepcopy(encrypted)
    exposed["content"]["body"] = text["content"]["body"]
    for event in (text, missing, exposed, dict(encrypted, unsigned={"preview": marker})):
        try:
            check(event, marker)
        except ValueError:
            continue
        raise RuntimeError("negative control accepted")
    print("PASS: official example shape and four negative controls")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
