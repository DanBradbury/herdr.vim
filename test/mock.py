import json
import os
import sys
import time

args = sys.argv[1:]
# Dashboard refreshes run concurrently with attach. Only log actions under test.
if args[0] in ("run", "attach", "send") or args[:2] == ["desktop", "do"] or "worktree" in args:
    with open(os.environ["HERDR_LOG"], "a", encoding="utf8") as f:
        print(json.dumps(args), file=f)
if args[0] == "desktop":
    if args[1] == "ls":
        if os.getenv("MOCK_CLOSED"):
            sys.exit("no window")
        print(json.dumps(dict(spaces=[
            dict(id="local", name="Home", machine=None, active=True, tabs=[]),
            dict(id="mac/a", name="Remote", machine="mac", active=False,
                 tabs=[dict(terminals=[dict(terminal="mac/t1")])]),
            dict(id="mac/b", name="Other", machine="mac", active=False, tabs=[]),
        ])))
    else:
        assert args[1] == "do" and len(args) == 4
        options = json.loads(args[3])
        if os.getenv("MOCK_TAB_FAIL"):
            sys.exit("space closed")
        remote = options.get("space", "").startswith("mac/") or options.get("machine") == "mac"
        print(json.dumps(dict(terminal="mac/t3" if remote else "t3", tab="tb3")))
    sys.exit()

machine = dict(name="mac", host="studio", state="connected")
agent = dict(address="mac/t1", cwd="/Users/me/a repo", agent="codex", status="idle")
shell = dict(address="t2", cwd="/tmp", agent="zsh")
if args[0] == "exec" and "git" in args:
    assert args[args.index("--on") + 1] == "mac"
    assert args[args.index("--cwd") + 1] == "/Users/me/a repo"
    if "rev-parse" in args:
        print("/Users/me/a repo\n\n" + "a" * 40)
    elif "status" in args:
        assert "--ignored" in args
        root = args[args.index("-C") + 1]
        print("# branch.head herdr/" + root.split("-herdr-")[-1])
        if os.getenv("MOCK_DIRTY"):
            print("! ignored.log")
    elif os.getenv("MOCK_ADD_FAIL"):
        sys.exit("worktree refused")
    else:
        print("HEAD is now at aaaaaaa")
elif args[0] == "exec":
    assert args[1:3] == ["--on", "mac"]
    print("/Users/me/Documents/GitHub/packview.vim")
    print("/Users/me/Documents/GitHub/other")
elif args[0] == "read":
    print("hello from mac")
elif args[0] in ("machine", "ls"):
    if os.getenv("MOCK_OFFLINE"):
        machine["state"] = "unreachable"
    terminals = [agent, shell]
    if os.getenv("MOCK_LIVE"):
        terminals.append(dict(address=os.environ["MOCK_LIVE"], status="done",
                              agent="codex", cwd=os.getenv("MOCK_CWD", "/tmp")))
    print(json.dumps(dict(machines=[machine], terminals=terminals)))
elif args[0] == "get":
    print(json.dumps(dict(state="live", status=dict(app="codex", state=os.getenv("MOCK_STATE", "idle")))))
elif args[0] == "run":
    address = "mac/t4" if "--on" in args else "t4"
    print(json.dumps({} if os.getenv("MOCK_NO_ADDRESS") else dict(address=address)))
elif args[0] == "attach":
    assert len(args) == 2 and args[1]
    if os.getenv("MOCK_HOLD_ATTACH"):
        time.sleep(30)
else:
    print(json.dumps(dict(address="mac/t1")))
