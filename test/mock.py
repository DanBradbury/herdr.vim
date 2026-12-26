import json
import os
import sys
import time

sys.stdout.reconfigure(encoding="utf8")

args = sys.argv[1:]
# Dashboard refreshes run concurrently with attach. Only log actions under test.
if args[0] in ("run", "attach", "send") and "--observe" not in args or "worktree" in args:
    with open(os.environ["HERDR_LOG"], "a", encoding="utf8") as f:
        print(json.dumps(args), file=f)
if args[0] == "connect":
    # Replies can arrive in a different order from the requests.
    local_only = os.getenv("MOCK_LOCAL_ONLY")
    requests = [json.loads(sys.stdin.readline()) for _ in range(2 if local_only else 3)]
    assert [r["method"] for r in requests] == ["terminal.list"] + ["doc.get"] * (len(requests) - 1)
    assert requests[1]["params"] == {"name": "herdr-app"}
    if not local_only:
        assert requests[2]["params"] == {"name": "herdr-app", "on": "mac"}
    if os.getenv("MOCK_DELAY"):
        time.sleep(0.5)
    terms = [
        dict(address="t2", labels={"herdr.space": "a"}),
        dict(address="mac/t1", labels={"herdr.space": "a"}),
        dict(address="mac/t5", labels={"herdr.space": "pending"}, cwd="/Users/me/pending-project"),
    ]
    local = dict(spaces=[dict(id="a", name="Home")])
    remote = dict(spaces=[dict(id="b", name="Other"), dict(id="a", name="", folder="/Users/me/Remote/")])
    for req in (requests if local_only else reversed(requests)):
        assert req["jsonrpc"] == "2.0"
        reply = dict(jsonrpc="2.0", id=req["id"])
        if req["method"] == "terminal.list":
            reply["result"] = dict(terminals=terms if not os.getenv("MOCK_EMPTY") else [])
        elif os.getenv("MOCK_FAIL") and (os.getenv("MOCK_FAIL") == "all" or "on" in req["params"]):
            reply["error"] = dict(code=-32000, message="unavailable")
        else:
            layout = remote if "on" in req["params"] else local
            reply["result"] = dict(value=None if os.getenv("MOCK_EMPTY") else layout, version=1)
        print(json.dumps(reply), flush=True)
    sys.stdin.read()
    sys.exit()

machine = dict(name="mac", host="studio", state="connected")
agent = dict(address="mac/t1", cwd="/Users/me/a repo", agent="codex",
             status=os.getenv("MOCK_REMOTE_STATUS", "idle"))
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
elif args[:2] == ["attach", "--observe"]:
    # The viewer must be as large as the session, or its screen is garbled.
    size = os.get_terminal_size()
    assert [size.columns, size.lines] == json.loads(os.getenv("MOCK_SIZE", "[210, 90]"))
    print("\n".join("%s line %d" % (args[2], n) for n in range(1, 81)))
    print("wide " * 40 + "end")
    print("\u2500" * 200)
    print("\x1b[38;2;10;200;250mtrue\x1b[0m \u754c \x1b[48;2;60;20;90mbar" + " " * 190 + "\x1b[0m")
    print("\x1b[31m" + "red " * 45 + "\x1b[0m")
    shown = ""
    while True:
        screen = os.getenv("MOCK_SCREEN", "one")
        if os.path.exists(os.environ["HERDR_LOG"] + ".screen"):
            with open(os.environ["HERDR_LOG"] + ".screen") as f:
                screen = f.read().strip() or screen
        if screen != shown:
            shown = screen
            print("\rscreen " + screen + "   ", end="", flush=True)
        time.sleep(0.05)
elif args[0] == "read":
    print("hello from mac")
elif args[0] in ("machine", "ls"):
    if os.getenv("MOCK_LOCAL_ONLY"):
        print(json.dumps(dict(terminals=[])))
        sys.exit()
    if os.getenv("MOCK_NO_TERMINALS"):
        print(json.dumps(dict(machines=[machine])))
        sys.exit()
    if os.getenv("MOCK_OFFLINE"):
        machine["state"] = "unreachable"
    terminals = [agent, shell]
    if os.getenv("MOCK_LIVE"):
        terminals.append(dict(address=os.environ["MOCK_LIVE"], status="done",
                              agent="codex", cwd=os.getenv("MOCK_CWD", "/tmp")))
    if os.getenv("MOCK_DASHBOARD"):
        turn = int(os.getenv("MOCK_TURN", "0"))
        terminals.extend([
            dict(address="t10", agent="codex", status="done" if turn else "working",
                 turn=turn, cwd="/tmp/blocked", where="main"),
            dict(address="t12", agent="claude-code", status="blocked", cwd="/tmp/" + "界" * 24, where="feature"),
        ])
        print(json.dumps(dict(machines=[machine, dict(name="build", host="build", state="offline")],
                              terminals=terminals)))
        sys.exit()
    if os.getenv("MOCK_SESSION"):
        session = dict(address="t4", cwd="/tmp/project", agent="pwsh.exe", state="live")
        if os.environ["MOCK_SESSION"] == "done":
            session.update(agent="claude-code", status="done")
        terminals.append(session)
    print(json.dumps(dict(machines=[machine], terminals=terminals)))
elif args[0] == "get":
    if os.getenv("MOCK_READ_FAIL"):
        sys.exit("read refused")
    cols, rows = json.loads(os.getenv("MOCK_SIZE", "[210, 90]"))
    print(json.dumps(dict(state=os.getenv("MOCK_LIFE", "live"), cols=cols, rows=rows, status=dict(app="codex", state=os.getenv("MOCK_STATE", "idle")))))
elif args[0] == "run":
    if os.getenv("MOCK_RUN_FAIL"):
        sys.exit("launch refused")
    address = "mac/t4" if "--on" in args else "t4"
    print(json.dumps({} if os.getenv("MOCK_NO_ADDRESS") else dict(address=address)))
elif args[0] == "attach":
    assert len(args) == 2 and args[1]
    if os.getenv("MOCK_HOLD_ATTACH"):
        time.sleep(30)
else:
    print(json.dumps(dict(address="mac/t1")))
