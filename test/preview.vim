set rtp^=. columns=140 lines=40 encoding=utf-8
scriptencoding utf-8
runtime plugin/herdr.vim
let $HERDR_LOG = tempname()
let g:herdr_executable = ['python', 'test/mock.py']
let g:herdr_refresh_interval = 0
let g:herdr_worktree_state_dir = ''
function! WaitFor(Check)
    let start = reltime()
    while !a:Check() && reltimefloat(reltime(start)) < 10
        sleep 20m
    endwhile
    call assert_true(a:Check(), 'Timed out: ' . string(a:Check) . ' ' . join(Text(), '|'))
endfunction
function! Text()
    return empty(popup_list()) ? [] : getbufline(winbufnr(popup_list()[-1]), 1, '$')
endfunction
function! Shows(text)
    call WaitFor({-> join(Text(), "\n") =~ a:text})
endfunction
function! Title()
    return popup_getoptions(popup_list()[0]).title
endfunction
function! Calls(name)
    return filereadable($HERDR_LOG) ? filter(map(readfile($HERDR_LOG), 'json_decode(v:val)'), 'v:val[0] == a:name') : []
endfunction
let $MOCK_DASHBOARD = 'yes'
Herdr
call WaitFor({-> search('t1 .*codex', 'nw') > 0})

" A machine has nothing to preview.
call cursor(search('mac  connected', 'nw'), 1)
call feedkeys(' ', 'xt')
call assert_equal([], popup_list())
call assert_match('Select a terminal', getline('$'))

" The preview sits beside the dashboard, at the newest output.
call search('t1 .*codex', 'cw')
call feedkeys(' ', 'xt')
call assert_match('Loading', Text()[0])
call Shows('screen one')
let pos = popup_getpos(popup_list()[0])
call assert_equal(&columns, pos.col + pos.width - 1)
call assert_true(max(map(getline(1, '$'), 'strdisplaywidth(v:val)')) < pos.col)
call assert_equal(winheight(0), pos.height)
call assert_match('codex   mac/t1   idle', Title())
call assert_match('\[a\] Attach.*\[p\] Prompt.*\[i\] Interrupt', Text()[-1])
call assert_equal([], filter(Text(), 'strdisplaywidth(v:val) > pos.core_width'))
call assert_equal(1, len(filter(Text(), 'v:val =~ "^─"')))
call assert_match('end$', Text()[-5])
call assert_equal('herdr', &filetype)

" Scroll, then refresh in place.
call feedkeys("\<C-U>\<C-U>\<C-U>\<C-U>\<C-U>\<C-U>\<C-U>\<C-U>", 'xt')
call assert_equal('mac/t1 line 1', Text()[0])
call feedkeys(repeat("\<C-D>", 8), 'xt')
call assert_match('screen one', join(Text()))
let $MOCK_SCREEN = 'two'
call feedkeys('r', 'xt')
call Shows('screen two')

" Follow the selection. Return to a session's last screen without waiting.
call feedkeys('gg', 'xt')
call search('t10 .*codex', 'cw')
doautocmd CursorMoved
call assert_match('t10   working', Title())
call assert_notmatch('Prompt', Text()[-1])
call Shows('t10 line 80')
call search('t1 .*codex', 'cw')
doautocmd CursorMoved
call assert_match('mac/t1 line 80', join(Text()))
let $MOCK_READ_FAIL = 'yes'
call search('t12 .*claude', 'cw')
doautocmd CursorMoved
call Shows('read refused')
unlet $MOCK_READ_FAIL
call feedkeys('r', 'xt')
call Shows('t12 line 80')

" Jump to a session that needs review, and dismiss it from the preview.
let $MOCK_TURN = '1'
" A refresh is skipped while another is running, so ask until it lands.
call WaitFor({-> feedkeys('r', 'xt') || search('t10 .*done', 'nw') > 0})
call feedkeys('n', 'xt')
doautocmd CursorMoved
call assert_match('t10   done', Title())
call assert_match('\[x\] Dismiss', Text()[-1])
call feedkeys('x', 'xt')
call assert_notmatch('Dismiss', Text()[-1])
unlet $MOCK_TURN

" Every closing key leaves the dashboard open at full width.
for key in [' ', "\<Esc>", 'q']
    if empty(popup_list())
        call feedkeys(' ', 'xt')
    endif
    call assert_equal(1, len(popup_list()))
    call feedkeys(key, 'xt')
    call assert_equal([], popup_list())
    call assert_equal('herdr', &filetype)
endfor
call WaitFor({-> max(map(getline(1, '$'), 'strdisplaywidth(v:val)')) > 100})

" Prompt over the preview. Cancelling returns to it.
call search('t1 .*codex', 'cw')
call feedkeys(' ', 'xt')
call feedkeys('p', 'xt')
call assert_equal(2, len(popup_list()))
call feedkeys("\<Esc>", 'xt')
call assert_equal(1, len(popup_list()))
call feedkeys("pship it\<CR>", 'xt')
call WaitFor({-> len(Calls('send')) == 1})
call assert_equal(['mac/t1', 'ship it'], Calls('send')[0][-2:])
call assert_equal(1, len(popup_list()))

" Attach replaces the preview.
let $MOCK_HOLD_ATTACH = 'yes'
call feedkeys('a', 'xt')
call assert_equal([], popup_list())
call WaitFor({-> len(Calls('attach')) == 1})
call assert_equal(['attach', 'mac/t1'], Calls('attach')[0])
call feedkeys("\<C-]>", 'xt')
call WaitFor({-> empty(term_list())})
call assert_equal('herdr', &filetype)

" A narrow window stacks the preview away from the selection.
vnew
wincmd p
vertical resize 80
doautocmd WinResized
call search('t1 .*codex', 'cw')
call feedkeys(' ', 'xt')
let pos = popup_getpos(popup_list()[0])
call assert_equal(80, pos.width)
let row = screenpos(win_getid(), line('.'), 1).row
call assert_true(row < pos.line || row >= pos.line + pos.height)
call Shows('screen two')

" Poll while open, and stop when the preview closes.
let g:herdr_refresh_interval = 5000
let $MOCK_SCREEN = 'three'
call feedkeys('r', 'xt')
call Shows('screen three')
let $MOCK_SCREEN = 'four'
call Shows('screen four')
only
call feedkeys('qq', 'xt')
call assert_equal([], popup_list())
call assert_notequal('herdr', &filetype)
sleep 300m
call assert_equal([], timer_info())
call delete($HERDR_LOG)
if !empty(v:errors)
    for err in v:errors
        echomsg err
    endfor
    cquit
endif
qa!
