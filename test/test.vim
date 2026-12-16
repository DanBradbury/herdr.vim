set rtp^=.
runtime plugin/herdr.vim
let $HERDR_LOG = tempname()
let g:herdr_executable = ['python', 'test/mock.py']
let g:herdr_refresh_interval = 0
Herdr
sleep 800m
call assert_match('Machines 2    Agents 1', getline(1))
call assert_equal(0, search('zsh', 'nw'))
normal s
call assert_true(search('zsh', 'nw') > 0)
call search('codex')
call feedkeys("pCheck a & b\<CR>", 'xt')
sleep 900m
call assert_true(index(map(readfile($HERDR_LOG), 'json_decode(v:val)'), ['send', '--json', '--if', 'idle', '--', 'mac/t1', 'Check a & b']) >= 0)
let $MOCK_STATE = 'working'
call feedkeys("pDo not send\<CR>", 'xt')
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
