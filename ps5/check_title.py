"""Check the fixed title against live public records. Do not allocate a new ID on update."""
import json
import re
import subprocess

from prepare import PROJECT, TITLE


CATALOG = "darkxex/ps5-homebrew-catalog"
STORE = "Ephellon/game-store-catalog"


def fetch(url):
    # Only public catalog data. Do not send any workflow or service credentials.
    return subprocess.check_output(["curl", "-fsSL", "--proto", "=https", "--retry", "3",
                                    "--max-time", "45", "--max-filesize", "16777216", url])


def check_catalog(title, tree, get_record):
    if not re.fullmatch(r"PPSA[0-9]{5}", title) or title == "PPSA99999":
        raise ValueError(f"Invalid or reserved ID {title}")
    if tree["truncated"] or not re.fullmatch("[a-f0-9]{40}", tree["sha"]):
        raise ValueError("Incomplete homebrew catalog")
    paths = [x["path"] for x in tree["tree"] if x["type"] == "blob"
             and re.fullmatch(r"apps/[A-Z]{4}[0-9]{5}(?:-[^/]+)?\.json", x["path"])]
    if len(paths) < 200:
        raise ValueError("Missing homebrew listings or changed catalog schema")
    for path in paths:
        if not path.startswith("apps/" + title):
            continue
        record = get_record(path)
        if record["titleid"] != title or record.get("source_repo") != "https://" + PROJECT:
            raise ValueError(f"{title} is already listed or reserved in {path}. Do not install or publish.")
    return len(paths)


def check_store(title, data):
    # The store's !.json is a line-oriented export of [name, details] pairs,
    # not a JSON array. Scan all product references, including alternate SKUs.
    ids = set(re.findall(rb"PPSA[0-9]{5}", data))
    if len(ids) < 5000:
        raise ValueError("Incomplete retail index or changed store schema")
    if title.encode() in ids:
        raise ValueError(f"{title} is already used in the retail index. Do not install or publish.")
    return len(ids)


def main():
    tree = json.loads(fetch(f"https://api.github.com/repos/{CATALOG}/git/trees/main?recursive=1"))

    def record(path):
        return json.loads(fetch(f"https://raw.githubusercontent.com/{CATALOG}/{tree['sha']}/{path}"))

    count = check_catalog(TITLE, tree, record)
    print(f"{TITLE} checked against {count} homebrew entries including reservations at {tree['sha']}")
    entries = fetch(f"https://raw.githubusercontent.com/{STORE}/main/ps5/!.json")
    print(f"{TITLE} checked against {check_store(TITLE, entries)} distinct retail title IDs")


if __name__ == "__main__":
    main()
