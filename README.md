<div align="center">
  <h1>herdr.vim</h1>
</div>

<p align="center">
  <a href="https://github.com/DanBradbury/herdr.vim/actions/workflows/tests.yaml" target="_blank"><img src="https://img.shields.io/github/actions/workflow/status/DanBradbury/herdr.vim/tests.yaml?branch=main&event=push&style=flat-square&logo=vim&logoColor=ffffff&label=CI&labelColor=1E40AF&color=347D39" alt="CI status" /></a>
  <a href="https://github.com/DanBradbury/herdr.vim/actions/workflows/lint.yaml" target="_blank"><img src="https://img.shields.io/github/actions/workflow/status/DanBradbury/herdr.vim/lint.yaml?branch=main&event=push&style=flat-square&logo=vim&logoColor=ffffff&label=vinter&labelColor=FAAF3F&color=347D39" alt="vinter lint status" /></a>
  <a href="https://www.vim.org" target="_blank"><img src="https://img.shields.io/badge/Vim-9.1%2B-019733?style=flat-square&logo=vim&logoColor=ffffff" alt="Requires Vim 9.1 or later" /></a>
</p>

**herdr.vim** is a Vim 9 dashboard for the Herdr App CLI, tested with hc 0.1.23 on Windows.
Load this directory as a Vim plugin and run `:Herdr`. The dashboard
opens in a separate tab and polls `hc ls --json` every five seconds.
Configure machines in Herdr. The dashboard uses the same core as hc.

| Key | Action |
| --- | --- |
| d | Open the dispatch popup for the selected machine or terminal. |
| p | Submit a follow-up to an idle or done agent after checking its current state. |
| Enter | Read the terminal screen and recent history in a split. Close with q. |
| a | Attach interactively in a Vim terminal. Detach with Ctrl-backslash. |
| i | Request an interrupt after confirmation. |
| s | Show or hide ordinary shells. |
| r | Refresh immediately. |
| q | Close the dashboard. |

`:HerdrRefresh` refreshes an open dashboard. `:HerdrDispatch` opens the composer directly and loads the dashboard first if needed.

### Dispatch

Press `d` on a terminal, type your task, then press **Enter** to start the agent. Local tasks default to the current Vim window’s `:pwd`. Remote terminals supply their own directory. Press `p` to write a follow-up in the same multiline editor.

| In the popup | Action |
| --- | --- |
| Tab / Shift-Tab or ↓ / ↑ | Move between fields and the submit button. |
| ← / → | Switch machines or agents, or move the cursor in text. |
| Ctrl-N / Ctrl-P | Move through fuzzy matches in Directory. |
| Enter | Choose a project or submit a task or follow-up. |
| Shift-Enter / Ctrl-J | Insert a newline in a task or follow-up. |
| Ctrl-V / Shift-Insert | Paste with line breaks, blank lines and indentation intact. |
| Ctrl-F | Search for a project on the selected machine. |
| Ctrl-U / Ctrl-W | Delete back to the start of the field or delete the previous word. |
| Ctrl-S | Submit from outside the finder. |
| Esc | Leave the finder without changing the directory, or cancel the composer. |

You can also click a field, the machine or agent arrows, or the submit button. Check the target and directory before submitting. The popup is the final review step.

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

Paste defaults to the clipboard when available and the unnamed register otherwise. Set `g:herdr_paste_register` to use another Vim register.

In a Vim9 vimrc, set `g:herdr_refresh_interval = 10000` for ten seconds or 0 for manual refresh. Set `g:herdr_executable` to an absolute hc path if needed. Windows defaults to the Herdr Core installation under LocalAppData, then PATH.

The selected machine must already have the directory, repository and agent CLI. Dispatch starts a separate background terminal in that directory. It does not copy files or create a worktree. Concurrent agents can edit the same files. For independent changes, choose separate worktrees. A successful start means Herdr created a terminal. Inspect its output for sign-in or trust requests.

Run the mock tests from this directory with Python on PATH and `vim -Nu NONE -i NONE -n -es -V1 -S test/test.vim`.
