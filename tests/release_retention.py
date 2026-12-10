"""Exercise the publishing script against a local, disposable GitHub CLI double."""

import json
import os
from pathlib import Path
import subprocess
import tempfile

MOCK = '''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
file = Path(os.environ["WOW_TEST_RELEASE_STATE"])
state = json.loads(file.read_text())
rows = state["releases"]
def write():
    file.write_text(json.dumps(state))
if args[0] == "api":
    if "--paginate" in args:
        print(json.dumps([rows]))
    elif "--method" in args:
        release_id = int(next(x for x in args if "/releases/" in x).split("/")[-1])
        state["deleted"].append(release_id)
        rows[:] = [x for x in rows if x["id"] != release_id]
        write()
    else:
        release_id = int(args[-1].split("/")[-1])
        print(json.dumps(next(x for x in rows if x["id"] == release_id)))
elif args[:2] == ["release","view"]:
    match = next((x for x in rows if x["tag_name"] == args[2]), None)
    if match is None:
        sys.exit(1)
    print("true" if "world-of-war:managed-android-v1" in match["body"] else "false")
elif args[:2] == ["release","create"]:
    rows.append({"id":1000,"tag_name":args[2],"body":args[args.index("--notes")+1],
                 "draft":False,"prerelease":False,"assets":[{"name":"World-of-War-RTS.apk"}]})
    write()
elif args[:2] == ["release","edit"]:
    state["latest"] = args[2]
    write()
elif args[:2] != ["release","upload"]:
    raise RuntimeError(args)
'''

def release(i, tag=None, managed=True, draft=False):
    return {"id":i,"tag_name":tag or f"android-v1.1.{i}","draft":draft,"prerelease":False,
            "body":"<!-- world-of-war:managed-android-v1 -->" if managed else "Hand-curated",
            "assets":[{"name":"World-of-War-RTS.apk"}]}

with tempfile.TemporaryDirectory() as tmp:
    base = Path(tmp)
    gh = base / "gh"
    gh.write_text(MOCK)
    gh.chmod(0o755)
    (base/"fake.apk").write_bytes(b"fixture")
    state = base / "state.json"
    state.write_text(json.dumps({"releases":[release(i) for i in range(10,17)]+[
        release(80,"pinned",False),release(81,managed=False),release(82,draft=True)],"deleted":[]}))
    env = os.environ | {"PATH": str(base)+":"+os.environ["PATH"], "WOW_TEST_RELEASE_STATE":str(state),
        "GITHUB_REPOSITORY":"fixture/fixture","GITHUB_SHA":"a"*40,"GITHUB_RUN_NUMBER":"17","RUNNER_TEMP":str(base)}
    subprocess.run(["bash","tools/publish_android.sh",str(base/"fake.apk")],env=env,check=True)
    now = json.loads(state.read_text())
    assert set(now["deleted"])=={10,11,12}
    assert {r["id"] for r in now["releases"]}=={13,14,15,16,1000,80,81,82}
    assert now["latest"]=="android-v1.1.17"
    env["GITHUB_RUN_NUMBER"]="12"
    subprocess.run(["bash","tools/publish_android.sh",str(base/"fake.apk")],env=env,check=True)
    assert json.loads(state.read_text())==now
print("Verified newest-five retention, manual/draft protection, and no republishing expired runs.")
