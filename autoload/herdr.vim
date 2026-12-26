vim9script

import autoload 'herdr/compose.vim' as Composer
import autoload 'herdr/dashboard.vim' as Dashboard
import autoload 'herdr/preview.vim' as Preview
import autoload 'herdr/worktrees.vim' as Trees

var board: number = -1
var timer: number = -1
var busy: bool = false
var composing: bool = false
var pendingDispatch: bool = false
var shells: bool = false
var rows: dict<dict<any>> = {}
var machines: list<any> = []
var hosts: dict<string> = {}
var terminals: list<any> = []
var launched: dict<string> = {}
var newAddress: string = ''
var notice: string = ''
var synced: string = ''
var jobs: dict<job> = {}
var nextJob: number = 0

def Hc(): list<string>
    var hcPath: string = expand('$LOCALAPPDATA/Programs/herdr-core/hc.exe')
    var cmd: any = get(g:, 'herdr_executable', has('win32') && executable(hcPath) ? hcPath : 'hc')
    return type(cmd) == v:t_list ? cmd : [cmd]
enddef

def Run(args: list<string>, Callback: func): void
    Job(Hc() + args, Callback)
enddef

# Wait for both process exit and channel close, including buffered output.
def Job(cmd: list<string>, Callback: func): void
    nextJob += 1
    var id: string = string(nextJob)
    var output: list<string> = []
    var errors: list<string> = []
    var closed: bool = false
    var code: number = -1
    var Finish: func = () => {
        if closed && code != -1
            remove(jobs, id)
            Callback(code, join(output, "\n"), join(errors, ' '))
        endif
    }
    jobs[id] = job_start(cmd, {
        in_io: 'null',
        out_cb: (_, msg) => add(output, msg),
        err_cb: (_, msg) => add(errors, msg),
        close_cb: (_) => {
            closed = true
            Finish()
        },
        exit_cb: (_, status) => {
            code = status == -1 ? 1 : status
            Finish()
        },
    })
    if job_status(jobs[id]) == 'fail'
        remove(jobs, id)
        Callback(1, '', 'Cannot start ' .. cmd[0])
    endif
enddef

def Selected(): dict<any>
    return bufnr() == board ? get(rows, string(line('.')), {}) : {}
enddef

def Host(addr: string): string
    return stridx(addr, '/') < 0 ? '' : split(addr, '/')[0]
enddef

def Move(step: number, count: number): void
    var n: number = line('.')
    var left: number = count
    while left > 0
        n += step
        if n < 1 || n > line('$')
            break
        endif
        if has_key(rows, string(n))
            cursor(n, 1)
            left -= 1
        endif
    endwhile
enddef

def NextReview(): void
    var last: number = line('$')
    for step in range(1, last)
        var n: number = (line('.') - 1 + step) % last + 1
        if get(get(rows, string(n), {}), 'review', false)
            cursor(n, 1)
            return
        endif
    endfor
enddef

def Draw(focus: string = ''): void
    if board < 0 || composing
        return
    endif
    var win: number = bufwinid(board)
    if win < 0
        return
    endif
    var selected: dict<any> = get(rows, string(getcurpos(win)[1]), {})
    var key: string = bufnr() == board && !empty(focus) ? focus : get(selected, 'key', '')
    var first: bool = empty(rows)
    var groups: list<dict<any>> = []
    var agents: number = 0
    var working: number = 0
    var blocked: number = 0
    var reviews: number = 0
    for m in machines
        var group: list<any> = filter(copy(terminals), (_, t) => Host(t.address) == m.name)
        var count: number = len(filter(copy(group), (_, t) => !empty(get(t, 'status', ''))))
        agents += count
        var host: string = get(m, 'host', get(hosts, m.name, ''))
        var sessions: list<any> = []
        for t in group
            var status: string = get(t, 'status', '')
            if empty(status) && !shells && !has_key(launched, t.address)
                continue
            endif
            if status == 'working'
                working += 1
            elseif status == 'blocked'
                blocked += 1
            endif
            if get(t, 'review', false)
                reviews += 1
            endif
            add(sessions, t)
        endfor
        add(groups, {name: m.name, state: m.state, host: host, agents: count,
            shells: len(group) - count, sessions: sessions})
    endfor
    var totals: list<number> = [len(machines), agents, working, blocked, reviews]
    rows = Dashboard.Render(board, Preview.Columns(win), groups, totals, synced, shells, notice)
    if !first && empty(key)
        Peek()
        return
    endif
    # If a session disappears, stay on its machine.
    var target: number = 0
    for [n, row] in items(rows)
        if row.key == key
            target = str2nr(n)
            break
        elseif row.key == 'machine:' .. get(selected, 'machine', '')
            target = str2nr(n)
        endif
    endfor
    if target > 0
        win_execute(win, 'call cursor(' .. target .. ', 1)')
    endif
    Peek()
enddef

def Peek(): void
    var win: number = bufwinid(board)
    if win > 0 && Preview.IsOpen()
        Preview.Sync(win, get(rows, string(getcurpos(win)[1]), {}))
    endif
enddef

def TogglePreview(): void
    if Preview.IsOpen()
        Preview.Close()
    elseif !has_key(Selected(), 'address')
        Message('Select a terminal row first.')
    elseif winwidth(0) < 40 || winheight(0) < 12
        Message('Enlarge this window to preview a session.')
    else
        # Restore the full width once the event that closed the preview is over.
        Preview.Open(Run, Hc, () => timer_start(0, (_) => Draw()))
        Draw()
    endif
enddef

def Quit(): void
    if Preview.IsOpen()
        Preview.Close()
    else
        bwipeout
    endif
enddef

def Dismiss(address: string): void
    for t in terminals
        if t.address == address && get(t, 'review', false)
            t.review = false
            Draw()
            return
        endif
    endfor
enddef

def Message(msg: string): void
    notice = msg
    Draw()
    echomsg 'Herdr: ' .. msg
enddef

def Failed(code: number, out: string, err: string): bool
    if code == 0
        return false
    endif
    Message('Error: ' .. (err ?? out ?? 'hc exited ' .. code))
    return true
enddef

def Names(code: number, out: string, err: string): void
    if code == 0
        for m in get(json_decode(out), 'machines', [])
            hosts[m.name] = m.host ?? ''
        endfor
        Draw()
    endif
enddef

# Compare successful polls only. A turn can finish between polls without
# the dashboard ever seeing "working".
def UpdateReviews(previous: list<any>): void
    var prior: dict<any> = {}
    for t in previous
        prior[t.address] = t
    endfor
    var ring: bool = false
    for t in terminals
        var old: dict<any> = get(prior, t.address, {})
        var status: string = get(t, 'status', '')
        t.review = false
        if empty(old) || index(['done', 'blocked', 'error'], status) < 0
            continue
        endif
        if status != get(old, 'status', '') || get(t, 'turn', 0) > get(old, 'turn', 0)
            t.review = true
            ring = true
        else
            t.review = get(old, 'review', false)
        endif
    endfor
    if ring && board >= 0 && get(g:, 'herdr_bell', false) && has('sound')
        # Call by name so that Vim builds without +sound can compile this.
        call('sound_playevent', [has('win32') ? 'SystemAsterisk' : has('mac') ? 'Tink' : 'bell'])
    endif
enddef

def Loaded(pending: list<string>, focus: string, code: number, out: string, err: string): void
    busy = false
    # A snapshot requested before dispatch may not contain the new terminal.
    if !empty(newAddress)
        Refresh()
        return
    endif
    var dispatch: bool = pendingDispatch
    pendingDispatch = false
    if Failed(code, out, err)
        return
    endif
    try
        var data: dict<any> = json_decode(out)
        var local: dict<any> = {name: '', host: hostname(), state: 'connected'}
        machines = [local] + get(data, 'machines', [])
        var previous: list<any> = terminals
        terminals = get(data, 'terminals', [])
        var live: dict<string> = {}
        for t in terminals
            var app: string = get(launched, t.address, '')
            if !empty(app)
                live[t.address] = app
                # Core can list a live agent before its first status event.
                if app != 'terminal' && empty(get(t, 'status', ''))
                    t.agent = app
                    t.status = 'live'
                endif
            endif
        endfor
        launched = live
        UpdateReviews(previous)
        if (empty(synced) && notice =~ '^Error:') || notice =~ '^Error:.*hc exited'
            notice = ''
        endif
        synced = strftime('%H:%M:%S')
        Draw(has_key(live, focus) ? focus : '')
        # An omitted terminal list cannot confirm that a checkout is unused.
        if has_key(data, 'terminals')
            Trees.Cleanup(pending, machines, terminals, Run, Message)
        endif
        if dispatch && bufnr() == board
            Dispatch()
        endif
    catch
        echomsg 'Herdr: ' .. v:exception .. ' at ' .. v:throwpoint
    endtry
enddef

export def Refresh(): void
    Preview.Read()
    if busy || composing || board < 0 || bufwinid(board) < 0
        return
    endif
    busy = true
    # A dispatch that finishes during this poll must wait for the next snapshot.
    var pending: list<string> = Trees.Pending()
    var focus: string = newAddress
    newAddress = ''
    Run(['ls', '--json'], (c, o, e) => Loaded(pending, focus, c, o, e))
enddef

def Result(code: number, out: string, err: string): void
    if !Failed(code, out, err)
        var data: dict<any> = json_decode(out)
        Message('Request completed   ' .. get(data, 'address', ''))
        Refresh()
    endif
enddef

def Output(target: string, code: number, out: string, err: string): void
    if Failed(code, out, err) || bufnr() != board
        return
    endif
    Dismiss(target)
    botright new
    setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted
    execute 'file ' .. fnameescape('Herdr-output-' .. substitute(target, '/', '-', 'g') .. '-' .. bufnr())
    setline(1, split(out, "\n"))
    setlocal nomodifiable nomodified
    nnoremap <buffer> q <Cmd>close<CR>
    normal! G
enddef

def Send(row: dict<any>, prompt: string, code: number, out: string, err: string): void
    if Failed(code, out, err)
        return
    endif
    var current: dict<any> = json_decode(out)
    var status: any = get(current, 'status', {})
    if current.state != 'live' || type(status) != v:t_dict
            || get(status, 'app', '') != row.agent
            || index(['idle', 'done'], get(status, 'state', '')) < 0
        Message('Agent changed or busy. Prompt cancelled.')
        return
    endif
    var guard: list<string> = status.state == 'idle' ? ['--if', 'idle'] : []
    Run(['send', '--json'] + guard + ['--', row.address, prompt], Result)
enddef

def Attach(address: string): void
    try
        # Vim owns only the attach client. Herdr Core keeps the session running.
        if term_start(Hc() + ['attach', address], {term_finish: 'close', term_kill: 'term'}) <= 0
            Message('Error: could not attach to ' .. address)
            return
        endif
        # A single :quit or :close checks 'bufhidden' before consulting term_kill.
        setlocal bufhidden=hide
        autocmd BufHidden <buffer> ++once job_stop(term_getjob(str2nr(expand('<abuf>'))))
        var key: string = get(g:, 'herdr_detach_key', '<C-]>')
        if !empty(key)
            execute 'tnoremap <buffer> ' .. key .. ' <ScriptCmd>job_stop(term_getjob(bufnr()))<CR>'
        endif
        Dismiss(address)
    catch
        Message('Error: could not attach to ' .. address .. '  ' .. v:exception)
    endtry
enddef

def Launch(form: dict<any>, target: string, path: string, repo: string = ''): void
    var args: list<string> = ['run', '--json', '--bg', '--no-parent', '--cwd', path]
    var space: dict<any> = form.space
    if !empty(target)
        extend(args, ['--on', target])
    endif
    if !empty(space.id)
        # IDs are local to the target machine. Omitting herdr.tab requests a new tab.
        extend(args, ['--keep', '--label', 'herdr.space=' .. space.id])
    endif
    if form.app != 'terminal'
        extend(args, ['--', form.app] + (form.task =~ '^-' ? ['--'] : []) + [form.task])
    endif
    Run(args, (code, out, err) => {
        var info: string = form.isolate ? 'herdr/' .. form.token .. '  ' .. path : ''
        if code != 0
            var kept: string = form.isolate ? ' Worktree kept at ' .. info : ''
            Message('Error: launch failed.' .. kept .. '  ' .. (err ?? out ?? 'exit ' .. code))
            return
        endif
        var address: any
        try
            var data: dict<any> = json_decode(out)
            address = get(data, 'address', '')
        catch
            address = ''
        endtry
        if type(address) != v:t_string || empty(trim(address))
            Message('Error: launch returned no terminal address. Check the dashboard.  ' .. info)
        else
            launched[address] = form.app
            if indexof(terminals, (_, t) => t.address == address) < 0
                var session: dict<any> = {address: address, cwd: path, agent: form.app}
                if form.app != 'terminal'
                    session.status = 'starting'
                endif
                add(terminals, session)
            endif
            newAddress = address
            Message('Started ' .. address .. '  ' .. space.name .. '  ' .. info)
            if form.isolate
                Trees.Track(form.token, repo, target, address, Message)
            endif
            if form.attach
                Attach(address)
            endif
        endif
        Refresh()
    })
enddef

def Worktree(form: dict<any>, target: string): void
    var git: list<string> = Trees.Git(target, form.path)
    var branch: string = 'herdr/' .. form.token
    Message('Preparing ' .. branch .. ' on ' .. (target ?? 'Local'))
    # Resolve the root, subdirectory and exact commit on the worker, not the Vim host.
    Run(git + ['rev-parse', '--show-toplevel', '--show-prefix', '--verify', 'HEAD'], (code, out, err) => {
        if Failed(code, out, err)
            return
        endif
        var repo: list<string> = split(out, '\r\?\n', true)
        if len(repo) != 3 || empty(repo[0]) || repo[2] !~ '^\x\{40,64}$'
            Message('Error: cannot resolve a committed Git checkout at ' .. form.path)
            return
        endif
        var root: string = repo[0] .. '-herdr-' .. form.token
        var cwd: string = empty(repo[1]) ? root : root .. '/' .. substitute(repo[1], '/$', '', '')
        Run(git + ['worktree', 'add', '-b', branch, '--', root, repo[2]], (status, output, errors) => {
            if !Failed(status, output, errors)
                Launch(form, target, cwd, repo[0])
            endif
        })
    })
enddef

def Closed(row: dict<any>, submit: bool, form: dict<any>): void
    composing = false
    Draw()
    if !submit
        return
    endif
    var prompt: string = form.task
    if form.follow
        Run(['get', '--json', row.address], (c, o, e) => Send(row, prompt, c, o, e))
        return
    endif
    var target: string = form.machines[form.index].name
    if form.isolate
        Worktree(form, target)
    else
        Launch(form, target, form.path)
    endif
enddef

def Compose(row: dict<any>, follow: bool): void
    if composing
        return
    endif
    composing = true
    try
        var dirs: dict<list<string>> = {'': [getcwd()]}
        for t in terminals
            var name: string = Host(t.address)
            var path: string = get(t, 'cwd', '')
            if !empty(path) && index(get(dirs, name, []), path) < 0
                dirs[name] = get(dirs, name, []) + [path]
            endif
        endfor
        Composer.Open(machines, hosts, dirs, row, follow, Run, Hc(), (submit, form) => Closed(row, submit, form))
    catch
        composing = false
        Message(v:exception .. ' at ' .. v:throwpoint)
    endtry
enddef

export def Dispatch(): void
    if empty(machines)
        pendingDispatch = true
        Open()
        return
    endif
    Compose(Selected(), false)
enddef

def Action(op: string): void
    if op == 'shells'
        shells = !shells
        if !shells
            filter(launched, (_, app) => app != 'terminal')
        endif
        Draw()
        return
    endif
    var row: dict<any> = Selected()
    if !has_key(row, 'address')
        Message('Select a terminal row first.')
        return
    endif
    var id: string = row.address
    if op == 'output'
        Run(['read', '--lines', '120', id], (c, o, e) => Output(id, c, o, e))
    elseif op == 'dismiss'
        Dismiss(id)
    elseif op == 'attach'
        Attach(id)
    elseif op == 'interrupt'
        if confirm('Interrupt ' .. id .. ' (' .. row.agent .. ')?', "&Yes\n&No", 2) == 1
            Run(['interrupt', '--json', id], Result)
        endif
    elseif op == 'prompt'
        if index(['idle', 'done'], get(row, 'status', '')) < 0
            Message('Select an idle or done agent. Use a to attach for other states.')
            return
        endif
        Compose(row, true)
    endif
enddef

def Stop(): void
    pendingDispatch = false
    if timer >= 0
        timer_stop(timer)
    endif
    board = -1
    Preview.Forget()
enddef

export def Open(): void
    if board >= 0 && win_gotoid(win_findbuf(board)->get(0, -1))
        Refresh()
        return
    endif
    tabnew
    board = bufnr()
    file Herdr
    setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted
    setlocal nonumber norelativenumber nowrap cursorline signcolumn=no foldcolumn=0 nolist nospell
    setlocal filetype=herdr
    Dashboard.Setup()
    Draw()
    nnoremap <buffer> j <ScriptCmd>Move(1, v:count1)<CR>
    nnoremap <buffer> k <ScriptCmd>Move(-1, v:count1)<CR>
    nnoremap <buffer> <Down> <ScriptCmd>Move(1, v:count1)<CR>
    nnoremap <buffer> <Up> <ScriptCmd>Move(-1, v:count1)<CR>
    nnoremap <buffer> n <ScriptCmd>NextReview()<CR>
    nnoremap <buffer> x <ScriptCmd>Action('dismiss')<CR>
    nnoremap <buffer> d <ScriptCmd>Dispatch()<CR>
    nnoremap <buffer> p <ScriptCmd>Action('prompt')<CR>
    nnoremap <buffer> a <ScriptCmd>Action('attach')<CR>
    nnoremap <buffer> i <ScriptCmd>Action('interrupt')<CR>
    nnoremap <buffer> s <ScriptCmd>Action('shells')<CR>
    nnoremap <buffer> <CR> <ScriptCmd>Action('output')<CR>
    nnoremap <buffer> <nowait> <Space> <ScriptCmd>TogglePreview()<CR>
    nnoremap <buffer> r <Cmd>HerdrRefresh<CR>
    nnoremap <buffer> q <ScriptCmd>Quit()<CR>
    autocmd CursorMoved <buffer> Peek()
    autocmd BufLeave <buffer> Preview.Close()
    autocmd BufWipeout <buffer> ++once Stop()
    autocmd WinResized,VimResized <buffer> Draw()
    autocmd ColorScheme <buffer> Dashboard.Colors() | Preview.Colors()
    Run(['machine', 'ls', '--json'], Names)
    var interval = get(g:, 'herdr_refresh_interval', 5000)
    if interval > 0
        timer = timer_start(interval, (_) => Refresh(), {repeat: -1})
    endif
    Refresh()
enddef

defcompile
