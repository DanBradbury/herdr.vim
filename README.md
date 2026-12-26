<div align="center">
  <h1>herdr.vim</h1>
</div>

<p align="center">
  <a href="https://github.com/DanBradbury/herdr.vim/actions/workflows/tests.yaml" target="_blank"><img src="https://img.shields.io/github/actions/workflow/status/DanBradbury/herdr.vim/tests.yaml?branch=main&event=push&style=flat-square&logo=vim&logoColor=ffffff&label=CI&labelColor=1E40AF&color=347D39" alt="CI status" /></a>
  <a href="https://github.com/DanBradbury/herdr.vim/actions/workflows/lint.yaml" target="_blank"><img src="https://img.shields.io/github/actions/workflow/status/DanBradbury/herdr.vim/lint.yaml?branch=main&event=push&style=flat-square&logo=vim&logoColor=ffffff&label=vinter&labelColor=FAAF3F&color=347D39" alt="vinter lint status" /></a>
  <a href="https://www.vim.org" target="_blank"><img src="https://img.shields.io/badge/Vim-9.1%2B-019733?style=flat-square&logo=vim&logoColor=ffffff" alt="Requires Vim 9.1 or later" /></a>
  <a href="https://github.com/DanBradbury/herdr.vim/blob/main/LICENSE" target="_blank"><img src="https://img.shields.io/github/license/DanBradbury/herdr.vim?style=flat-square" alt="License" /></a>
</p>

**herdr.vim** is a Vim 9 dashboard for the Herdr Core CLI, tested with hc 0.1.23 on Windows.
Load this directory as a Vim plugin and run `:Herdr`. The dashboard
opens in a separate tab and polls `hc ls --json` every five seconds.
Configure machines with `hc machine`. Herdr Desktop is optional.

The dashboard groups sessions by machine. The header shows agent totals and the time of the last refresh. Each machine lists its connection state and session counts, including hidden shells. In narrow splits, the dashboard makes room for the session state and project by hiding the location column.

| Key | Action |
| --- | --- |
| j / k or ↓ / ↑ | Select the next or previous machine or session. |
| d | Open the dispatch popup for the selected machine or terminal. |
| p | Submit a follow-up to an idle or done agent after checking its current state. |
| Space | Preview the selected session beside the dashboard. Press again to close. |
| Enter | Read the terminal screen and recent history in a split. Close with q. |
| a | Attach interactively in a Vim terminal. Detach with Ctrl-]. |
| n | Jump to the next session that needs review. |
| x | Dismiss the selected session’s notification. |
| i | Request an interrupt after confirmation. |
| s | Show or hide ordinary shells. |
| r | Refresh immediately. |
| q | Close the dashboard. |

`:HerdrRefresh` refreshes an open dashboard. `:HerdrDispatch` opens the composer directly and loads the dashboard first if needed.

### Review notifications

When a session changes to `done`, `blocked` or `error`, the dashboard shows a **Needs review** count and marks its row with **!**. The first time a session appears, its current state is treated as the starting point. When Core reports a turn number, Vim can also detect a new turn that finished between refreshes.

Press **n** to cycle through flagged sessions. **Enter** opens the output, **a** attaches, and **x** dismisses the notification without opening anything. All three clear the flag. It also clears if the agent resumes work or the session disappears.

Notifications are visual by default. To play one system sound per refresh with new notifications, set `g:herdr_bell = true` in a Vim9 vimrc or `let g:herdr_bell = 1` in a legacy vimrc. Sound requires Vim with `+sound` and an available system sound. With automatic refresh disabled, press **r** to check for changes.

### Quick preview

Press **Space** on a session to see its live screen, in its own colors and text styles, without leaving the dashboard. The preview opens on the right, or over half the window when it's narrower than 96 columns. It updates as the session prints and follows the selection as you press **j** and **k**.

The dashboard keeps focus, so its keys act on the session you're viewing. Press **a** to attach, **p** to prompt, **i** to interrupt or **Enter** to open the output with history. The preview stays visible while you write a prompt. Use **Ctrl-U** and **Ctrl-D** or the mouse wheel to scroll. A preview leaves the review flag in place, so press **x** to dismiss it. Press **Space**, **Esc** or **q** to close it.

If `g:herdr_refresh_interval` is 0, press **r** to update the preview.

### Detaching and reattaching

Press **Ctrl-]** directly in Terminal mode to close the attachment and leave the Herdr session running in the background. To reconnect, select the session in `:Herdr` and press **a**. Press **s** if shells are hidden.

The shortcut applies only to Herdr attachments. To use your leader key followed by `hd` instead, add this to your vimrc before attaching.

```vim
let g:herdr_detach_key = '<Leader>hd'
```

In a Vim9 vimrc, omit `let`. Set `g:herdr_detach_key` to `''` to disable the shortcut. Closing the last window showing an attachment or quitting Vim also detaches it.

### Dispatch

Press `d` on a machine or terminal. Choose **Codex**, **Claude** or **Terminal** in the Session field. Local sessions default to the current Vim window’s `:pwd`. Remote terminals supply their own directory.

The dashboard shows sessions you launch from Vim even when Herdr Desktop is closed. It selects the new row on refresh if you're still in the dashboard. An agent shows `starting` until Core lists it, then `live` until it reports a status such as `working` or `done`. Newly launched shells stay visible until you hide shells with `s`.

- **Start an agent** by typing a task and pressing **Enter**. Press `p` on an idle or done agent to send a follow-up.
- **Start a shell** with **Ctrl-L** then **Enter**. Terminal uses the selected machine’s default shell in the chosen directory. It skips the task field and ignores any draft.
- **Attach on launch** by pressing **Ctrl-O** or clicking **Open in Vim** before submitting. This opens the new agent or shell in a Vim terminal split. Press **Ctrl-]** to detach and leave the session running. Attach starts off for each dispatch.

For example, press `d`, **Ctrl-L**, **Ctrl-O**, **Enter** to start a shell and attach immediately. To reattach later, press `s` if shells are hidden, select the shell and press `a`.

| In the popup | Action |
| --- | --- |
| Tab / Shift-Tab or ↓ / ↑ | Move between fields and the submit button. |
| ← / → | Switch machines, spaces or session types, or move the cursor in text. |
| Ctrl-N / Ctrl-P | Move through fuzzy matches in Directory. |
| Enter | Choose a project, start a session or send a follow-up. |
| Shift-Enter / Ctrl-J | Insert a newline in a task or follow-up. |
| Ctrl-V / Shift-Insert | Paste with line breaks, blank lines and indentation intact. |
| Ctrl-G | Jump between Space and Task, or the start button for a shell. |
| Ctrl-L | Select Terminal and focus the start button. |
| Ctrl-O | Toggle attachment in Vim for this dispatch. |
| Ctrl-T | Toggle a new Git worktree for this dispatch. |
| Ctrl-F | Search for a project on the selected machine. |
| Ctrl-U / Ctrl-W | Delete back to the start of the field or delete the previous word. |
| Ctrl-S | Submit from outside the finder. |
| Esc | Leave the finder without changing the directory, or cancel the composer. |

You can also click a field, the machine, space or session arrows, or the submit button. Check the target and directory before submitting. The popup is the final review step.

### Choosing a space

Press **Ctrl-G** and use **← / →** to choose a space on the selected machine. Press **Ctrl-G** again to return to your task or the shell’s start button. The Directory field controls where the session starts.

The composer selects the current terminal’s space when it has one. Otherwise it defaults to **New space**, since the active Desktop view is local to that window. Choose **Background only** for a session outside any space.

Vim reads each connected machine’s saved layout and live terminal labels through `hc connect`. It starts a session with `hc run --keep --label herdr.space=<id>` for an existing or new space. Desktop picks up the live terminal as a new tab when it connects. Until then, Vim can find the space by its label. If a machine’s layout is unavailable, Vim still offers background dispatch there.

### Working in parallel

Press **Ctrl-T** or click **Create new worktree** before submitting. Turn it on for each agent that needs a separate checkout. The popup shows the new branch name. Leave it off to work directly in the selected directory.

Herdr runs Git on the selected machine. For a checkout named `app`, the plugin creates a sibling folder `app-herdr-<id>` and a branch `herdr/<id>` at the selected checkout’s current commit. Selecting `app/src` starts the agent in the new checkout’s `src` directory. Uncommitted changes and untracked files stay in the original checkout.

The repository needs at least one commit and a writable parent directory. If Git fails, the agent won't launch.

### Worktree cleanup

When you end a session, the next successful dashboard refresh removes its clean worktree on the worker. If Vim was closed, open `:Herdr` to catch up. Press `r` if automatic refresh is disabled. Detaching, closing the dashboard or reaching `done` leaves a live session and its checkout intact. Cleanup waits for the machine to reconnect and for other Herdr terminals in that checkout to close.

**The branch stays**, including any commits you haven't merged. Cleanup uses `git worktree remove` without force. If you switch branches or leave changes, untracked files or ignored files, the plugin leaves that checkout for you to review manually. Git errors such as a worktree lock are retried the next time Vim starts and you open the dashboard.

The plugin records successful worktree launches in `~/.vim/herdr/worktrees`. Set `g:herdr_worktree_state_dir` to `''` to disable tracking and cleanup. For older worktrees or failed launches, run `git worktree list` on the worker. After saving your work and stopping the session, use `git worktree remove <path>` to remove a clean checkout.

### Finding projects

Press **Ctrl-F** or focus Directory. Type part of a project name, such as `pkvw` for `packview.vim`. Use ↑ or ↓ to move and Enter to choose. You can also paste an absolute path and press Enter. Your draft stays in place while you search.

The finder combines open sessions with immediate subdirectories of `Documents/GitHub`, `Documents/Github`, `Projects`, `projects`, `src` and `code` under the selected user's home. Remote lookups run through `hc exec` using PowerShell on Windows and `sh` on Unix. The search text stays in Vim. Each machine is queried once per composer, when its finder opens.

Override the roots per machine with absolute paths or paths relative to home. An empty list disables folder discovery for that machine.

```vim
g:herdr_project_roots = {
    'local': ['Documents/GitHub', 'src'],
    'buildbox': ['/srv/repos'],
}
```

### Glyphs

The dashboard and dispatch popup use box-drawing characters found in common fonts. Set `g:herdr_glyphs` to change them: `'unicode'` (default), `'nerd'` for rounded corners and Nerd Font chevrons, or `'ascii'` for terminals and fonts with no Unicode support. Vim falls back to ASCII when `&encoding` is not UTF-8. `'nerd'` needs a [Nerd Font](https://www.nerdfonts.com) in your terminal or `guifont`.

Paste defaults to the clipboard when available and the unnamed register otherwise. Set `g:herdr_paste_register` to use another Vim register.

In a Vim9 vimrc, set `g:herdr_refresh_interval = 10000` for ten seconds or 0 for manual refresh. Set `g:herdr_executable` to an absolute hc path if needed. Windows defaults to the Herdr Core installation under LocalAppData, then PATH.

The selected directory must exist on the machine. Agent sessions also need the corresponding CLI, and worktrees need a Git repository. Each dispatch starts a separate terminal. Without the worktree option, concurrent agents in the same directory can edit the same files. A successful start means Herdr created a terminal. Inspect its output for sign-in or trust requests.

Run the mock tests from this directory with Python on PATH: `vim -Nu NONE -i NONE -n -es -V1 -S test/test.vim`, then the same command with `test/preview.vim`. They are independent and can run at the same time.
