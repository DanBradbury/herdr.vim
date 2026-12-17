set rtp^=.
runtime plugin/herdr.vim
let $HERDR_LOG = tempname()
let g:herdr_executable = ['python', 'test/mock.py']
let g:herdr_app_executable = ''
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
HerdrDispatch
call WaitForJobs()
call assert_equal(1, len(popup_list()))
call feedkeys("\<Esc>", 'xt')
call assert_match('Machines 2    Agents 1', getline(1))
call assert_equal(0, search('zsh', 'nw'))
normal s
call assert_true(search('zsh', 'nw') > 0)
call search('codex')
HerdrDispatch
call assert_equal(1, len(popup_list()))
let form = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('mac', form[0])
call assert_match('Background only', form[1])
call assert_match('/Users/me/a repo', form[3])
call feedkeys("\<C-S>", 'xt')
call assert_match('Enter a message', getbufline(winbufnr(popup_list()[0]), '$')[0])
call feedkeys("discard\<Esc>", 'xt')
call assert_equal([], popup_list())
call feedkeys("d\<Up>\<Up>\<Right>\<Tab>\<Tab>Review & test\<S-CR>line 2\<Tab>\<CR>", 'xt')
call WaitForJobs()
call cursor(2, 1)
call feedkeys("d-local\<C-S>", 'xt')
call WaitForJobs()
call feedkeys("d\<Up>\<Up>\<Up>\<Up>\<Right>\<Tab>\<Tab>\<Tab>\<C-N>\<CR>repo\<C-S>", 'xt')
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
call feedkeys("d\<C-T>", 'xt')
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
call assert_equal([], Removals())
call assert_equal([split(branch, '/')[-1]], readdir(g:herdr_worktree_state_dir))
let $MOCK_LIVE = 'mac/t5'
let $MOCK_CWD = dest . '/src'
HerdrRefresh
call WaitForJobs()
call assert_equal([], Removals())
unlet $MOCK_LIVE $MOCK_CWD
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
call feedkeys("d\<C-T>must not launch\<CR>", 'xt')
call WaitForJobs()
call assert_match('worktree refused', getline('$'))
call assert_equal(starts, filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"'))
unlet $MOCK_ADD_FAIL
let g:herdr_app_executable = ['python', 'test/mock.py', 'desktop']
function! SpaceLine()
    return getbufline(winbufnr(popup_list()[0]), 2)[0]
endfunction
function! DesktopLaunches()
    return filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[:1] == ["desktop", "do"]')
endfunction
function! Attachments()
    return filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "attach"')
endfunction
HerdrDispatch
call WaitForJobs()
call assert_match('Remote', SpaceLine())
call feedkeys("review \"this\"\<S-CR>next\<C-G>\<Right>", 'xt')
call assert_match('Other', SpaceLine())
call feedkeys("\<Up>\<Right>", 'xt')
call assert_match('Home', SpaceLine())
call feedkeys("\<Left>\<Down>", 'xt')
call assert_match('Other', SpaceLine())
call feedkeys("\<Tab>\<Right>\<C-S>", 'xt')
call WaitForJobs()
let tabcall = DesktopLaunches()[-1]
call assert_equal('tab.new', tabcall[2])
call assert_equal({'space': 'mac/b', 'argv': ['claude'], 'task': "review \"this\"\nnext", 'folder': '/Users/me/a repo', 'focus': v:false}, json_decode(tabcall[3]))
call cursor(2, 1)
HerdrDispatch
call WaitForJobs()
call assert_match('Home', SpaceLine())
call feedkeys("loc\<C-G>\<Right>\<C-G>al\<CR>", 'xt')
call WaitForJobs()
let newcall = DesktopLaunches()[-1]
call assert_equal('space.new', newcall[2])
call assert_equal({'machine': '', 'argv': ['codex'], 'task': 'local', 'folder': getcwd(), 'focus': v:false}, json_decode(newcall[3]))
call search('codex')
call assert_equal([], Attachments())
let $MOCK_LIVE = 'mac/t3'
call feedkeys("d\<C-T>\<C-O>isolated", 'xt')
call WaitForJobs()
call feedkeys("\<CR>", 'xt')
call WaitForJobs()
let options = json_decode(DesktopLaunches()[-1][3])
call assert_equal('mac/a', options.space)
call assert_match('^/Users/me/a repo-herdr-', options.folder)
call assert_equal([['attach', 'mac/t3']], Attachments())
call assert_equal(1, len(readdir(g:herdr_worktree_state_dir)))
unlet $MOCK_LIVE
let $MOCK_DIRTY = 'yes'
HerdrRefresh
call WaitForJobs()
call assert_match('Worktree kept', getline('$'))
call assert_equal(1, len(Removals()))
unlet $MOCK_DIRTY
call assert_equal(0, delete(g:herdr_worktree_state_dir, 'd'))
let $MOCK_TAB_FAIL = 'yes'
HerdrDispatch
call WaitForJobs()
call feedkeys("failed\<C-O>\<CR>", 'xt')
call WaitForJobs()
call assert_match('space closed', getline('$'))
call assert_equal([['attach', 'mac/t3']], Attachments())
call assert_equal(starts, filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"'))
unlet $MOCK_TAB_FAIL
HerdrDispatch
call WaitForJobs()
call feedkeys("draft\<Up>\<Up>\<Left>", 'xt')
let form = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('Session.*Terminal', form[2])
call assert_notmatch('Task\|draft', join(form))
call feedkeys("\<Tab>\<Tab>\<CR>", 'xt')
call WaitForJobs()
call assert_equal({'space': 'mac/a', 'folder': '/Users/me/a repo', 'focus': v:false}, json_decode(DesktopLaunches()[-1][3]))
call assert_equal([['attach', 'mac/t3']], Attachments())
let $MOCK_CLOSED = 'yes'
HerdrDispatch
call WaitForJobs()
call assert_match('desktop unavailable', SpaceLine())
call feedkeys("\<C-G>\<Tab>\<Right>\<Right>\<C-O>\<C-F>/tmp\<CR>", 'xt')
call assert_match('Start Terminal on mac and attach', getbufline(winbufnr(popup_list()[0]), 1, '$')[-2])
call feedkeys("\<CR>", 'xt')
call WaitForJobs()
let starts = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
call assert_equal(prefix + ['/tmp', '--on', 'mac'], starts[-1])
call assert_equal([['attach', 'mac/t3'], ['attach', 'mac/t4']], Attachments())
let $MOCK_NO_ADDRESS = 'yes'
HerdrDispatch
call WaitForJobs()
call feedkeys("test\<C-O>\<CR>", 'xt')
call WaitForJobs()
call assert_match('no terminal address', getline('$'))
call assert_equal(2, len(Attachments()))
unlet $MOCK_NO_ADDRESS
unlet $MOCK_CLOSED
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
let g:herdr_app_executable = ''
normal s
call cursor(2, 1)
call feedkeys("d\<C-L>\<C-O>\<CR>", 'xt')
call WaitForJobs()
let starts = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
call assert_equal(prefix + [getcwd()], starts[-1])
call assert_equal(['attach', 't4'], Attachments()[-1])
call assert_match('Press s to show shells', getline('$'))

" Keep the client until its last window closes.
let $MOCK_HOLD_ATTACH = 'yes'
call search('codex', 'c')
normal a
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
call cursor(2, 1)
call feedkeys("d\<C-L>\<C-O>\<CR>", 'xt')
let start = reltime()
while len(Attachments()) < previous + 2 && reltimefloat(reltime(start)) < 10
    sleep 75m
endwhile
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
