import json
import os
import sys

args = sys.argv[1:]
with open(os.environ["HERDR_LOG"], "a", encoding="utf8") as f:
    print(json.dumps(args), file=f)
machine = dict(name="mac", host="studio", state="connected")
agent = dict(address="mac/t1", cwd="/Users/me/a repo", agent="codex", status="idle")
shell = dict(address="t2", cwd="/tmp", agent="zsh")
if args[0] == "exec":
    assert args[1:3] == ["--on", "mac"]
    print("/Users/me/Documents/GitHub/packview.vim")
    print("/Users/me/Documents/GitHub/other")
elif args[0] == "read":
    print("hello from mac")
elif args[0] in ("machine", "ls"):
    print(json.dumps(dict(machines=[machine], terminals=[agent, shell])))
elif args[0] == "get":
    print(json.dumps(dict(state="live", status=dict(app="codex", state=os.getenv("MOCK_STATE", "idle")))))
else:
    print(json.dumps(dict(address="mac/t1")))
