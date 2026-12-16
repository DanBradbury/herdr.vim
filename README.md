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
| d | Start Codex or Claude on the selected machine. Local dispatch defaults to the current Vim window’s `:pwd`. Selecting a remote terminal prefills its directory. Check the directory and task before confirming. |
| p | Submit a follow-up to an idle or done agent after checking its current state. |
| Enter | Read the terminal screen and recent history in a split. Close with q. |
| a | Attach interactively in a Vim terminal. Detach with Ctrl-backslash. |
| i | Request an interrupt after confirmation. |
| s | Show or hide ordinary shells. |
| r | Refresh immediately. |
| q | Close the dashboard. |

`:HerdrRefresh` refreshes an open dashboard. `:HerdrDispatch` uses the active row or offers a machine picker when no row is selected. Open the dashboard once to populate the machine list.

In a Vim9 vimrc, set `g:herdr_refresh_interval = 10000` for ten seconds or 0 for manual refresh. Set `g:herdr_executable` to an absolute hc path if needed. Windows defaults to the Herdr Core installation under LocalAppData, then PATH.

The selected machine must already have the directory, repository and agent CLI. Dispatch starts a separate background terminal in that directory. It does not copy files or create a worktree. Concurrent agents can edit the same files. For independent changes, choose separate worktrees. A successful start means Herdr created a terminal. Inspect its output for sign-in or trust requests.

Run the mock tests from this directory with Python on PATH and `vim -Nu NONE -i NONE -n -es -V1 -S test/test.vim`.
