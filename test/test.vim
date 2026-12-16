set rtp^=.
runtime plugin/herdr.vim
let $HERDR_LOG = tempname()
let g:herdr_executable = ['python', 'test/mock.py']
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
call assert_match('/Users/me/a repo', form[2])
call feedkeys("\<C-S>", 'xt')
call assert_match('Enter a message', getbufline(winbufnr(popup_list()[0]), '$')[0])
call feedkeys("discard\<Esc>", 'xt')
call assert_equal([], popup_list())
call feedkeys("d\<Up>\<Up>\<Right>\<Tab>\<Tab>Review & test\<S-CR>line 2\<Tab>\<CR>", 'xt')
sleep 700m
call cursor(2, 1)
call feedkeys("d-local\<C-S>", 'xt')
sleep 700m
call feedkeys("d\<Up>\<Up>\<Up>\<Right>\<Tab>\<Tab>\<C-N>\<CR>repo\<C-S>", 'xt')
sleep 700m
let runs = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
let prefix = ['run', '--json', '--bg', '--no-parent', '--cwd']
let remote = prefix + ['/Users/me/a repo', '--on', 'mac', '--']
call assert_equal([remote + ['claude', "Review & test\nline 2"], prefix + [getcwd(), '--', 'codex', '--', '-local'], remote + ['codex', 'repo']], runs)
call search('codex')
call feedkeys("d\<C-F>pkvw", 'xt')
sleep 600m
let results = getbufline(winbufnr(popup_list()[0]), 1, '$')
call assert_match('packview.vim', results[5])
call feedkeys("\<CR>first\<S-CR>  next\<CR>", 'xt')
sleep 600m
let dispatches = filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == "run"')
call assert_equal(prefix + ['/Users/me/Documents/GitHub/packview.vim', '--on', 'mac', '--', 'codex', "first\n  next"], dispatches[-1])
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
normal q
call delete($HERDR_LOG)
if !empty(v:errors)
    for err in v:errors
        echomsg err
    endfor
    cquit
endif
qa!
