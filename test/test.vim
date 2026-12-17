set rtp^=.
runtime plugin/herdr.vim
let $HERDR_LOG = tempname()
let g:herdr_executable = ['python', 'test/mock.py']
let g:herdr_app_executable = ''
let g:herdr_refresh_interval = 0
HerdrDispatch
sleep 800m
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
sleep 700m
call cursor(2, 1)
call feedkeys("d-local\<C-S>", 'xt')
sleep 700m
call feedkeys("d\<Up>\<Up>\<Up>\<Up>\<Right>\<Tab>\<Tab>\<Tab>\<C-N>\<CR>repo\<C-S>", 'xt')
sleep 700m
let runs = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
let prefix = ['run', '--json', '--bg', '--no-parent', '--cwd']
let remote = prefix + ['/Users/me/a repo', '--on', 'mac', '--']
call assert_equal([remote + ['claude', "Review & test\nline 2"], prefix + [getcwd(), '--', 'codex', '--', '-local'], remote + ['codex', 'repo']], runs)
call search('codex')
call feedkeys("d\<C-F>pkvw", 'xt')
sleep 600m
let results = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('packview.vim', results[6])
call feedkeys("\<CR>first\<S-CR>  next\<CR>", 'xt')
sleep 600m
let dispatches = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
call assert_equal(prefix + ['/Users/me/Documents/GitHub/packview.vim', '--on', 'mac', '--', 'codex', "first\n  next"], dispatches[-1])
call feedkeys("d\<C-T>", 'xt')
let checkbox = getbufline(winbufnr(popup_list()[0]), 5)[0]
let branch = matchstr(checkbox, 'herdr/[-0-9a-f]*')
call assert_match('\[x\] New branch  herdr/', checkbox)
call feedkeys("isolated\<CR>", 'xt')
sleep 1100m
let calls = map(readfile($HERDR_LOG), 'json_decode(v:val)')
let adds = filter(copy(calls), 'index(v:val, "worktree") >= 0')
let dest = '/Users/me/a repo-herdr-' . split(branch, '/')[-1]
call assert_equal(['worktree', 'add', '-b', branch, '--', dest, repeat('a', 40)], adds[-1][-7:])
let starts = filter(calls, 'v:val[0] == "run"')
call assert_equal(prefix + [dest, '--on', 'mac', '--', 'codex', 'isolated'], starts[-1])
let $MOCK_ADD_FAIL = 'yes'
call feedkeys("d\<C-T>must not launch\<CR>", 'xt')
sleep 1000m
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
HerdrDispatch
sleep 500m
call assert_match('Remote', SpaceLine())
call feedkeys("review \"this\"\<S-CR>next\<C-G>\<Right>", 'xt')
call assert_match('Other', SpaceLine())
call feedkeys("\<Up>\<Right>", 'xt')
call assert_match('Home', SpaceLine())
call feedkeys("\<Left>\<Down>", 'xt')
call assert_match('Other', SpaceLine())
call feedkeys("\<Tab>\<Right>\<C-S>", 'xt')
sleep 700m
let tabcall = DesktopLaunches()[-1]
call assert_equal('tab.new', tabcall[2])
call assert_equal({'space': 'mac/b', 'argv': ['claude'], 'task': "review \"this\"\nnext", 'folder': '/Users/me/a repo', 'focus': v:false}, json_decode(tabcall[3]))
call cursor(2, 1)
HerdrDispatch
sleep 500m
call assert_match('Home', SpaceLine())
call feedkeys("loc\<C-G>\<Right>\<C-G>al\<CR>", 'xt')
sleep 700m
let newcall = DesktopLaunches()[-1]
call assert_equal('space.new', newcall[2])
call assert_equal({'machine': '', 'argv': ['codex'], 'task': 'local', 'folder': getcwd(), 'focus': v:false}, json_decode(newcall[3]))
call search('codex')
call feedkeys("d\<C-T>isolated", 'xt')
sleep 500m
call feedkeys("\<CR>", 'xt')
sleep 1100m
let options = json_decode(DesktopLaunches()[-1][3])
call assert_equal('mac/a', options.space)
call assert_match('^/Users/me/a repo-herdr-', options.folder)
let $MOCK_TAB_FAIL = 'yes'
HerdrDispatch
sleep 500m
call feedkeys("failed\<CR>", 'xt')
sleep 600m
call assert_match('space closed', getline('$'))
call assert_equal(starts, filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"'))
unlet $MOCK_TAB_FAIL
let $MOCK_CLOSED = 'yes'
HerdrDispatch
sleep 500m
call assert_match('desktop unavailable', SpaceLine())
call feedkeys("\<Esc>", 'xt')
unlet $MOCK_CLOSED
let g:herdr_paste_register = 'a'
call setreg('a', "alpha\r\n\r\n  beta\nlast\n", 'v')
call feedkeys("p\<C-V>\<CR>", 'xt')
sleep 800m
let sent = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "send"')
call assert_equal("alpha\n\n  beta\nlast\n", sent[-1][-1])
call feedkeys("pCheck a & b\<C-S>", 'xt')
sleep 900m
call assert_true(index(map(readfile($HERDR_LOG), 'json_decode(v:val)'), ['send', '--json', '--if', 'idle', '--', 'mac/t1', 'Check a & b']) >= 0)
let $MOCK_STATE = 'working'
call feedkeys("pDo not send\<C-S>", 'xt')
sleep 600m
call assert_match('Prompt cancelled', getline('$'))
call feedkeys("\<CR>", 'xt')
sleep 600m
call assert_equal('hello from mac', getline(1))
let g:herdr_glyphs = 'ascii'
HerdrDispatch
let form = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('Machine     < \w\+ >', form[0])
call assert_equal('-', popup_getoptions(popup_list()[0]).borderchars[0])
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
call delete($HERDR_LOG)
if !empty(v:errors)
    for err in v:errors
        echomsg err
    endfor
    cquit
endif
qa!
