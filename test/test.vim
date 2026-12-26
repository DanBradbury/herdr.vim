set rtp^=.
runtime plugin/herdr.vim
let $HERDR_LOG = tempname()
let g:herdr_executable = ['python', 'test/mock.py']
let g:herdr_refresh_interval = 0
let g:herdr_worktree_state_dir = tempname()
function! Removals()
    return filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'index(v:val, "remove") >= 0')
endfunction
" Let timers, chained job callbacks and short-lived attach splits finish.
function! WaitForJobs()
    let start = reltime()
    let idle = 0
    while reltimefloat(reltime(start)) < 10
        sleep 75m
        let pending = filter(job_info(), 'job_status(v:val) == "run" || index(["open", "buffered"], ch_status(v:val)) >= 0')
        if empty(term_list()) && empty(pending)
            if idle
                return
            endif
            let idle = 1
        else
            let idle = 0
        endif
    endwhile
    call assert_report('Timed out waiting for mock Herdr commands')
endfunction
function! SelectLocal()
    call assert_true(search('Local  connected', 'cw') > 0)
endfunction
" With no remote machines, Core can omit the machines field.
let $MOCK_LOCAL_ONLY = 'yes'
let $MOCK_EMPTY = 'yes'
HerdrDispatch
call WaitForJobs()
call assert_match('Machines 1    Agents 0', getline(1))
call assert_match('Local  connected', getline('.'))
call assert_true(search('No sessions yet.*Dispatch', 'nw') > 0)
call assert_match('New space.*1/2', getbufline(winbufnr(popup_list()[0]), 2)[0])
call feedkeys("\<Esc>", 'xt')
unlet $MOCK_LOCAL_ONLY
unlet $MOCK_EMPTY
let $MOCK_FAIL = 'all'
HerdrRefresh
call WaitForJobs()
HerdrDispatch
call WaitForJobs()
call assert_equal(1, len(popup_list()))
call feedkeys("\<Esc>", 'xt')
call assert_match('Machines 2    Agents 1', getline(1))
call assert_equal(0, search('zsh', 'nw'))
call assert_true(search('1 shell hidden', 'nw') > 0)
normal j
call assert_match('mac  connected', getline('.'))
normal j
call assert_match('t1 .*codex .*idle .*a repo', getline('.'))
normal 2k
call assert_match('Local  connected', getline('.'))

" Column widths are in display cells, text properties are in bytes.
let $MOCK_DASHBOARD = 'yes'
HerdrRefresh
call WaitForJobs()
call assert_match('Working 1    Blocked 1', getline(1))
call assert_true(search('build  offline', 'nw') > 0)
call feedkeys("\<Down>", 'xt')
call assert_match('t10 .*working .*blocked .*main', getline('.'))
let location = strdisplaywidth(matchstr(getline('.'), '^.*\zemain'))
let styles = map(prop_list(line('.')), 'v:val.type')
call assert_true(index(styles, 'HerdActive') >= 0)
call assert_equal(-1, index(styles, 'HerdWarning'))
normal j
call assert_match('t12 .*blocked .*… feature', getline('.'))
call assert_equal(location, strdisplaywidth(matchstr(getline('.'), '^.*\zefeature')))
call assert_true(index(map(prop_list(line('.')), 'v:val.type'), 'HerdWarning') >= 0)

" Reflow a narrow split without moving off the selected session.
let g:herdr_glyphs = 'ascii'
vnew
wincmd p
vertical resize 42
doautocmd WinResized
call assert_equal(42, winwidth(0))
call assert_match('t12 .*blocked', getline('.'))
call assert_equal(0, search('LOCATION', 'nw'))
call assert_equal([], filter(getline(1, '$'), 'strdisplaywidth(v:val) > winwidth(0)'))
call assert_true(search('Interrupt.*Show shells', 'nw') > 0)

" An already blocked session is quiet. New reviews survive redraws without
" moving the selection, and n wraps between local and remote sessions.
call assert_equal(0, search('Needs review', 'nw'))
let $MOCK_TURN = '1'
let $MOCK_REMOTE_STATUS = 'blocked'
HerdrRefresh
call WaitForJobs()
call assert_match('t12 .*blocked', getline('.'))
call assert_true(search('Needs review  2', 'nw') > 0)
call assert_equal([], filter(getline(1, '$'), 'strdisplaywidth(v:val) > winwidth(0)'))
normal n
call assert_match('^  !   t1 .*blocked', getline('.'))
normal n
call assert_match('^  !   t10 .*done', getline('.'))
call assert_true(index(map(prop_list(line('.')), 'v:val.type'), 'HerdWarning') >= 0)
normal x
HerdrRefresh
call WaitForJobs()
call assert_true(search('Needs review  1', 'nw') > 0)
call assert_match('t10 .*done', getline('.'))
call assert_notmatch('^  !', getline('.'))
only
normal n
call feedkeys("\<CR>", 'xt')
call WaitForJobs()
call assert_equal('hello from mac', getline(1))
normal q
call assert_equal(0, search('Needs review', 'nw'))
call assert_match('t1 .*blocked', getline('.'))

" Another turn completed between polls. Clear reviews when work resumes
" or a session disappears.
let $MOCK_TURN = '2'
let $MOCK_REMOTE_STATUS = 'error'
HerdrRefresh
call WaitForJobs()
call assert_true(search('Needs review  2', 'nw') > 0)
call assert_match('^  !   t1 .*error', getline('.'))
normal n
call assert_match('^  !   t10 .*done', getline('.'))
let $MOCK_REMOTE_STATUS = 'working'
HerdrRefresh
call WaitForJobs()
call assert_true(search('Needs review  1', 'nw') > 0)
unlet $MOCK_REMOTE_STATUS $MOCK_TURN
call search('t12 .*blocked', 'cw')
unlet $MOCK_DASHBOARD
HerdrRefresh
call WaitForJobs()
call assert_equal(0, search('Needs review', 'nw'))
call assert_equal([], filter(getline(1, '$'), 'v:val =~ "[^\\x00-\\x7f]"'))
call assert_match('Local  connected', getline('.'))
unlet g:herdr_glyphs
normal s
call assert_true(search('zsh', 'nw') > 0)
call assert_true(search('Hide shells', 'nw') > 0)
call search('codex')
HerdrDispatch
call WaitForJobs()
call assert_equal(1, len(popup_list()))
let form = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('mac', form[0])
call assert_match('Background only', form[1])
call assert_match('/Users/me/a repo', form[3])
call feedkeys("\<C-S>", 'xt')
call assert_match('Enter a message', getbufline(winbufnr(popup_list()[0]), '$')[0])
call feedkeys("discard\<Esc>", 'xt')
call assert_equal([], popup_list())
HerdrDispatch
call WaitForJobs()
call feedkeys("\<Up>\<Up>\<Right>\<Tab>\<Tab>Review & test\<S-CR>line 2\<Tab>\<CR>", 'xt')
call WaitForJobs()
call SelectLocal()
HerdrDispatch
call WaitForJobs()
call feedkeys("-local\<C-S>", 'xt')
call WaitForJobs()
HerdrDispatch
call WaitForJobs()
call feedkeys("\<Up>\<Up>\<Up>\<Up>\<Right>\<Tab>\<Tab>\<Tab>\<C-N>\<CR>repo\<C-S>", 'xt')
call WaitForJobs()
let runs = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
let prefix = ['run', '--json', '--bg', '--no-parent', '--cwd']
let remote = prefix + ['/Users/me/a repo', '--on', 'mac', '--']
call assert_equal([remote + ['claude', "Review & test\nline 2"], prefix + [getcwd(), '--', 'codex', '--', '-local'], remote + ['codex', 'repo']], runs)
call search('codex')
call feedkeys("d\<C-F>pkvw", 'xt')
call WaitForJobs()
let results = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('packview.vim', results[6])
call feedkeys("\<CR>first\<S-CR>  next\<CR>", 'xt')
call WaitForJobs()
let dispatches = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
call assert_equal(prefix + ['/Users/me/Documents/GitHub/packview.vim', '--on', 'mac', '--', 'codex', "first\n  next"], dispatches[-1])
HerdrDispatch
call WaitForJobs()
call feedkeys("\<C-T>", 'xt')
let checkbox = getbufline(winbufnr(popup_list()[0]), 5)[0]
let branch = matchstr(checkbox, 'herdr/[-0-9a-f]*')
call assert_match('\[x\] New branch  herdr/', checkbox)
let $MOCK_LIVE = 'mac/t4'
call feedkeys("isolated\<CR>", 'xt')
call WaitForJobs()
let calls = map(readfile($HERDR_LOG), 'json_decode(v:val)')
let adds = filter(copy(calls), 'index(v:val, "worktree") >= 0')
let dest = '/Users/me/a repo-herdr-' . split(branch, '/')[-1]
call assert_equal(['worktree', 'add', '-b', branch, '--', dest, repeat('a', 40)], adds[-1][-7:])
let starts = filter(calls, 'v:val[0] == "run"')
call assert_equal(prefix + [dest, '--on', 'mac', '--', 'codex', 'isolated'], starts[-1])
" A done agent is still live, even after changing directories.
call assert_match('t4 .*codex .*done', getline('.'))
call assert_equal([], Removals())
call assert_equal([split(branch, '/')[-1]], readdir(g:herdr_worktree_state_dir))
let $MOCK_LIVE = 'mac/t5'
let $MOCK_CWD = dest . '/src'
HerdrRefresh
call WaitForJobs()
call assert_equal([], Removals())
unlet $MOCK_LIVE $MOCK_CWD
let $MOCK_NO_TERMINALS = 'yes'
HerdrRefresh
call WaitForJobs()
call assert_equal([], Removals())
unlet $MOCK_NO_TERMINALS
let $MOCK_OFFLINE = 'yes'
HerdrRefresh
call WaitForJobs()
call assert_equal([], Removals())
unlet $MOCK_OFFLINE
normal q
Herdr
call WaitForJobs()
call assert_equal([['exec', '--cwd', '/Users/me/a repo', '--timeout', '120', '--on', 'mac', '--', 'git', 'worktree', 'remove', '--', dest]], Removals())
call assert_equal([], readdir(g:herdr_worktree_state_dir))
call search('codex')
let $MOCK_ADD_FAIL = 'yes'
HerdrDispatch
call WaitForJobs()
call feedkeys("\<C-T>must not launch\<CR>", 'xt')
call WaitForJobs()
call assert_match('worktree refused', getline('$'))
call assert_equal(starts, filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"'))
unlet $MOCK_ADD_FAIL
unlet $MOCK_FAIL
function! SpaceLine()
    return getbufline(winbufnr(popup_list()[0]), 2)[0]
endfunction
function! Launches()
    return filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
endfunction
function! Attachments()
    return filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "attach"')
endfunction
function! WaitForAttachments(count)
    let start = reltime()
    while len(Attachments()) < a:count && reltimefloat(reltime(start)) < 10
        sleep 75m
    endwhile
endfunction
let $MOCK_DELAY = 'yes'
HerdrDispatch
call feedkeys("draft\<C-S>", 'xt')
call assert_match('Check the space', getbufline(winbufnr(popup_list()[0]), '$')[0])
call feedkeys("\<Esc>", 'xt')
unlet $MOCK_DELAY
HerdrDispatch
call WaitForJobs()
call assert_match('Remote', SpaceLine())
call feedkeys("review \"this\"\<S-CR>next\<C-G>\<Left>", 'xt')
call assert_match('Other', SpaceLine())
call feedkeys("\<Up>\<Right>", 'xt')
call assert_match('New space', SpaceLine())
call feedkeys("\<Down>\<Left>", 'xt')
call assert_match('Home', SpaceLine())
call feedkeys("\<Up>\<Left>\<Down>", 'xt')
call assert_match('Other', SpaceLine())
call feedkeys("\<Tab>\<Right>\<C-S>", 'xt')
call WaitForJobs()
let labeled = ['/Users/me/a repo', '--on', 'mac', '--keep', '--label']
call assert_equal(prefix + labeled + ['herdr.space=b', '--', 'claude', "review \"this\"\nnext"], Launches()[-1])
call SelectLocal()
HerdrDispatch
call WaitForJobs()
call assert_match('New space', SpaceLine())
call feedkeys("local\<CR>", 'xt')
call WaitForJobs()
let newcall = Launches()[-1]
call assert_match('^herdr.space=sp\x\{32}$', newcall[8])
call assert_equal(prefix + [getcwd(), '--keep', '--label', newcall[8], '--', 'codex', 'local'], newcall)
call search('codex')
call assert_equal([], Attachments())
let $MOCK_LIVE = 'mac/t4'
call feedkeys("d\<C-T>\<C-O>isolated", 'xt')
call WaitForJobs()
call feedkeys("\<CR>", 'xt')
call WaitForJobs()
let isolated = Launches()[-1]
call assert_match('^/Users/me/a repo-herdr-', isolated[5])
call assert_equal(prefix + [isolated[5]] + labeled[1:] + ['herdr.space=a', '--', 'codex', 'isolated'], isolated)
call assert_equal([['attach', 'mac/t4']], Attachments())
call assert_equal(1, len(readdir(g:herdr_worktree_state_dir)))
unlet $MOCK_LIVE
let $MOCK_DIRTY = 'yes'
HerdrRefresh
call WaitForJobs()
call assert_match('Worktree kept', getline('$'))
call assert_equal(1, len(Removals()))
unlet $MOCK_DIRTY
call assert_equal(0, delete(g:herdr_worktree_state_dir, 'd'))
call search('t1 .*codex', 'cw')
let $MOCK_RUN_FAIL = 'yes'
let before = len(Launches())
HerdrDispatch
call WaitForJobs()
call feedkeys("failed\<C-O>\<CR>", 'xt')
call WaitForJobs()
call assert_match('launch refused', getline('$'))
call assert_equal([['attach', 'mac/t4']], Attachments())
call assert_equal(before + 1, len(Launches()))
unlet $MOCK_RUN_FAIL
HerdrDispatch
call WaitForJobs()
call feedkeys("draft\<Up>\<Up>\<Left>", 'xt')
let form = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('Session.*Terminal', form[2])
call assert_notmatch('Task\|draft', join(form))
call feedkeys("\<Tab>\<Tab>\<CR>", 'xt')
call WaitForJobs()
call assert_equal(prefix + labeled + ['herdr.space=a'], Launches()[-1])
call assert_equal([['attach', 'mac/t4']], Attachments())
HerdrDispatch
call WaitForJobs()
call feedkeys("\<C-G>\<Right>", 'xt')
call assert_match('pending-project', SpaceLine())
call feedkeys("\<Right>\<Right>", 'xt')
call assert_match('Background only', SpaceLine())
call feedkeys("\<C-L>\<CR>", 'xt')
call WaitForJobs()
call assert_equal(prefix + labeled[:2], Launches()[-1])
let $MOCK_EMPTY = 'yes'
HerdrDispatch
call WaitForJobs()
call assert_match('New space', SpaceLine())
call feedkeys("\<Esc>", 'xt')
unlet $MOCK_EMPTY
let $MOCK_FAIL = 'remote'
HerdrDispatch
call WaitForJobs()
call assert_match('spaces unavailable', SpaceLine())
call feedkeys("\<C-G>\<Up>\<Right>\<Down>\<Left>", 'xt')
call assert_match('Home', SpaceLine())
call feedkeys("\<Up>\<Left>\<Down>", 'xt')
call assert_match('spaces unavailable', SpaceLine())
call feedkeys("\<Tab>\<Right>\<Right>\<C-O>\<C-F>/tmp\<CR>", 'xt')
call assert_match('Start Terminal on mac and attach', getbufline(winbufnr(popup_list()[0]), 1, '$')[-2])
call feedkeys("\<CR>", 'xt')
call WaitForJobs()
let starts = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
call assert_equal(prefix + ['/tmp', '--on', 'mac'], starts[-1])
call assert_equal([['attach', 'mac/t4'], ['attach', 'mac/t4']], Attachments())
let $MOCK_NO_ADDRESS = 'yes'
HerdrDispatch
call WaitForJobs()
call feedkeys("test\<C-O>\<CR>", 'xt')
call WaitForJobs()
call assert_match('no terminal address', getline('$'))
call assert_equal(2, len(Attachments()))
unlet $MOCK_NO_ADDRESS
unlet $MOCK_FAIL
let g:herdr_paste_register = 'a'
call setreg('a', "alpha\r\n\r\n  beta\nlast\n", 'v')
call feedkeys("p\<C-V>\<CR>", 'xt')
call WaitForJobs()
let sent = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "send"')
call assert_equal("alpha\n\n  beta\nlast\n", sent[-1][-1])
call feedkeys("pCheck a & b\<C-S>", 'xt')
call WaitForJobs()
call assert_true(index(map(readfile($HERDR_LOG), 'json_decode(v:val)'), ['send', '--json', '--if', 'idle', '--', 'mac/t1', 'Check a & b']) >= 0)
let $MOCK_STATE = 'working'
call feedkeys("pDo not send\<C-S>", 'xt')
call WaitForJobs()
call assert_match('Prompt cancelled', getline('$'))
call feedkeys("\<CR>", 'xt')
call WaitForJobs()
call assert_equal('hello from mac', getline(1))
let g:herdr_glyphs = 'ascii'
HerdrDispatch
let form = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('Machine     < \w\+ >', form[0])
call assert_equal('-', popup_getoptions(popup_list()[0]).borderchars[0])
call assert_equal([], filter(copy(form), 'v:val =~ "[^\\x00-\\x7f]"'))
call feedkeys("\<C-L>", 'xt')
let form = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('Session     < Terminal >', form[2])
call assert_equal([], filter(copy(form), 'v:val =~ "[^\\x00-\\x7f]"'))
call feedkeys("\<Esc>", 'xt')
let g:herdr_glyphs = 'nerd'
HerdrDispatch
call assert_match("Machine     \uf104 \\w\\+ \uf105", getbufline(winbufnr(popup_list()[0]), 1)[0])
call feedkeys("\<Esc>", 'xt')
unlet g:herdr_glyphs
HerdrDispatch
call assert_equal('┌', popup_getoptions(popup_list()[0]).borderchars[4])
call feedkeys("\<Esc>", 'xt')
normal q
let $MOCK_FAIL = 'all'
normal s
call SelectLocal()
let $MOCK_SESSION = 'shell'
HerdrDispatch
call WaitForJobs()
call feedkeys("\<C-L>\<C-O>\<CR>", 'xt')
call WaitForJobs()
let starts = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
call assert_equal(prefix + [getcwd()], starts[-1])
call assert_equal(['attach', 't4'], Attachments()[-1])
call assert_true(search('t4 .*pwsh.exe .*shell', 'nw') > 0)
call assert_equal(0, search('zsh', 'nw'))
normal s
normal s
call assert_equal(0, search('t4 .*pwsh.exe', 'nw'))

" A background agent can look like a plain shell until Core reports its status.
call SelectLocal()
let $MOCK_SESSION = 'unreported'
HerdrDispatch
call WaitForJobs()
call feedkeys("\<Up>\<Up>\<Right>\<Tab>\<Tab>review\<C-S>", 'xt')
call WaitForJobs()
call assert_match('Agents 2', getline(1))
call assert_match('t4 .*claude .*live .*project', getline('.'))
call assert_equal(0, search('zsh', 'nw'))
let $MOCK_SESSION = 'done'
HerdrRefresh
call WaitForJobs()
call assert_match('t4 .*claude-code .*done', getline('.'))
unlet $MOCK_SESSION
HerdrRefresh
call WaitForJobs()
call assert_equal(0, search('t4 .*claude', 'nw'))
call assert_match('Agents 1', getline(1))

" Detach directly in Terminal-Job mode, then reattach to the same session.
let $MOCK_HOLD_ATTACH = 'yes'
let $MOCK_REMOTE_STATUS = 'done'
HerdrRefresh
call WaitForJobs()
call assert_true(search('^  !   t1 .*codex', 'cw') > 0)
unlet $MOCK_REMOTE_STATUS
let previous = len(Attachments())
normal a
call WaitForAttachments(previous + 1)
let client = term_getjob(bufnr())
call assert_equal('run', job_status(client))
call assert_equal(1, len(filter(maplist(), 'v:val.mode == "t" && v:val.buffer && v:val.lhs == "<C-]>"')))
call feedkeys("\<C-]>", 'xt')
call WaitForJobs()
call assert_equal('dead', job_status(client))
call assert_equal('herdr', &filetype)
call assert_equal(0, search('Needs review', 'nw'))
call assert_match('t1 .*codex', getline('.'))

let g:mapleader = ','
let g:herdr_detach_key = '<Leader>hd'
normal a
call WaitForAttachments(previous + 2)
call assert_equal([['attach', 'mac/t1'], ['attach', 'mac/t1']], Attachments()[previous:])
call assert_equal(1, maparg(',hd', 't', 0, 1).buffer)
call feedkeys(",hd", 'xt')
call WaitForJobs()
call assert_equal('herdr', &filetype)
unlet g:herdr_detach_key g:mapleader

" With the shortcut disabled, keep the client until its last window closes.
let g:herdr_detach_key = ''
normal a
call assert_equal([], filter(maplist(), 'v:val.mode == "t" && v:val.buffer'))
unlet g:herdr_detach_key
let client = term_getjob(bufnr())
call assert_equal('run', job_status(client))
split
quit
call assert_equal('run', job_status(client))
close
call WaitForJobs()
call assert_equal('dead', job_status(client))
call assert_equal('herdr', &filetype)

" Quit with a dashboard attachment and a shell opened on launch.
let previous = len(Attachments())
normal a
wincmd p
call SelectLocal()
HerdrDispatch
let start = reltime()
while SpaceLine() =~ 'Loading' && reltimefloat(reltime(start)) < 10
    sleep 75m
endwhile
call feedkeys("\<C-L>\<C-O>\<CR>", 'xt')
call WaitForAttachments(previous + 2)
call assert_equal(2, len(term_list()))
for buf in term_list()
    call assert_equal('run', job_status(term_getjob(buf)))
endfor
call assert_equal([['attach', 'mac/t1'], ['attach', 't4']], sort(Attachments()[previous:]))
call delete($HERDR_LOG)
if !empty(v:errors)
    for err in v:errors
        echomsg err
    endfor
    cquit
endif
try
    qa
catch
    echomsg v:exception
    cquit
endtry
