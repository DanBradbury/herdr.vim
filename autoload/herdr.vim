vim9script

import autoload 'herdr/compose.vim' as Composer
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

def Desktop(): list<string>
    var path: string = expand('$LOCALAPPDATA/Programs/herdr-app/herdr-app.exe')
    var cmd: any = get(g:, 'herdr_app_executable', has('win32') && executable(path) ? path : 'herdr-app')
    return type(cmd) == v:t_list ? cmd : [cmd]
enddef

def ListSpaces(Callback: func): void
    var cmd: list<string> = Desktop()
    if empty(cmd) || !executable(cmd[0])
        Callback(1, '', '')
    else
        Job(cmd + ['ls'], Callback)
    endif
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

def Short(path: string): string
    return fnamemodify(substitute(path, '\\', '/', 'g'), ':t')
enddef

def Draw(): void
    if board < 0 || !bufloaded(board) || composing
        return
    endif
    var key: string = get(Selected(), 'key', '')
    var lines: list<string> = ['']
    var agents: number = 0
    var working: number = 0
    var blocked: number = 0
    rows = {}
    for m in machines
        var group: list<any> = filter(copy(terminals), (_, t) => Host(t.address) == m.name)
        var count: number = len(filter(copy(group), (_, t) => !empty(get(t, 'status', ''))))
        agents += count
        var label: string = empty(m.name) ? 'Local' : m.name
        var host: string = get(m, 'host', get(hosts, m.name, ''))
        add(lines, printf('  + %-21s %-16s Agents %2d   Shells %2d   %s', label, m.state, count, len(group) - count, host))
        rows[string(len(lines))] = {key: 'machine:' .. label, machine: m.name}
        for t in group
            var status: string = get(t, 'status', '')
            if empty(status) && !shells
                continue
            endif
            if status == 'working'
                working += 1
            elseif status == 'blocked'
                blocked += 1
            endif
            var app: string = Short(get(t, 'agent', '') ?? 'shell')
            var path: string = get(t, 'cwd', '')
            var id: string = split(t.address, '/')[-1]
            add(lines, printf('    %-6s %-14s %-11s %-25s %s', id, app, status ?? 'shell', Short(path), get(t, 'where', '')))
            rows[string(len(lines))] = extend(copy(t), {key: t.address, machine: m.name})
        endfor
        add(lines, '')
    endfor
    lines[0] = printf('  HERDR    Machines %d    Agents %d    Working %d    Blocked %d      %s', len(machines), agents, working, blocked, synced)
    extend(lines, ['  d dispatch    p prompt    <Enter> output    a attach    i interrupt',
                   '  s toggle shells    r refresh    q close', '  ' .. notice])
    setbufvar(board, '&modifiable', 1)
    setbufline(board, 1, lines)
    deletebufline(board, len(lines) + 1, '$')
    setbufvar(board, '&modifiable', 0)
    if bufnr() == board && key != ''
        for [n, row] in items(rows)
            if row.key == key
                cursor(str2nr(n), 1)
                return
            endif
        endfor
        cursor(1, 1)
    endif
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
        for m in json_decode(out).machines
            hosts[m.name] = m.host ?? ''
        endfor
        Draw()
    endif
enddef

def Loaded(pending: list<string>, code: number, out: string, err: string): void
    busy = false
    var dispatch: bool = pendingDispatch
    pendingDispatch = false
    if Failed(code, out, err)
        return
    endif
    try
        var data: dict<any> = json_decode(out)
        var local: dict<any> = {name: '', host: hostname(), state: 'connected'}
        machines = [local] + data.machines
        terminals = data.terminals
        synced = strftime('%H:%M:%S')
        if notice =~ '^Error:.*hc exited'
            notice = ''
        endif
        Draw()
        Trees.Cleanup(pending, machines, terminals, Run, Message)
        if dispatch && bufnr() == board
            Dispatch()
        endif
    catch
        echomsg 'Herdr: ' .. v:exception .. ' at ' .. v:throwpoint
    endtry
enddef

export def Refresh(): void
    if busy || composing || board < 0 || bufwinid(board) < 0
        return
    endif
    busy = true
    # A dispatch that finishes during this poll must wait for the next snapshot.
    var pending: list<string> = Trees.Pending()
    Run(['ls', '--json'], (c, o, e) => Loaded(pending, c, o, e))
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
    catch
        Message('Error: could not attach to ' .. address .. '  ' .. v:exception)
    endtry
enddef

def Launch(form: dict<any>, target: string, path: string, repo: string = ''): void
    var cmd: list<string>
    var space: dict<any> = form.space
    if space.action == 'background'
        cmd = Hc() + ['run', '--json', '--bg', '--no-parent', '--cwd', path]
        if !empty(target)
            extend(cmd, ['--on', target])
        endif
        if form.app != 'terminal'
            extend(cmd, ['--', form.app] + (form.task =~ '^-' ? ['--'] : []) + [form.task])
        endif
    else
        var options: dict<any> = {folder: path, focus: false}
        if form.app != 'terminal'
            options.argv = [form.app]
            options.task = form.task
        endif
        if space.action == 'tab.new'
            options.space = space.id
        else
            options.machine = target
        endif
        cmd = Desktop() + ['do', space.action, json_encode(options)]
    endif
    Job(cmd, (code, out, err) => {
        var info: string = form.isolate ? 'herdr/' .. form.token .. '  ' .. path : ''
        if code != 0
            var kept: string = form.isolate ? ' Worktree kept at ' .. info : ''
            Message('Error: launch failed.' .. kept .. '  ' .. (err ?? out ?? 'exit ' .. code))
            return
        endif
        var address: any
        try
            var data: dict<any> = json_decode(out)
            address = get(data, 'terminal', get(data, 'address', ''))
        catch
            address = ''
        endtry
        if type(address) != v:t_string || empty(trim(address))
            Message('Error: launch returned no terminal address. Check the dashboard.  ' .. info)
        else
            var hint: string = form.app == 'terminal' && !shells ? '  Press s to show shells.' : ''
            Message('Started ' .. address .. '  ' .. space.name .. '  ' .. info .. hint)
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
        Composer.Open(machines, hosts, dirs, row, follow, Run, ListSpaces, (submit, form) => Closed(row, submit, form))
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
    setlocal nonumber norelativenumber nowrap cursorline signcolumn=no foldcolumn=0
    setlocal filetype=herdr
    setline(1, ['  HERDR   Loading machines...', ''])
    setlocal nomodifiable nomodified
    cursor(2, 1)
    syntax match HerdTitle /^  HERDR.*$/
    syntax match HerdHost /^  + .*$/
    syntax match HerdReady /\<\%(done\|idle\)\>/
    syntax match HerdActive /\<working\>/
    syntax match HerdWarning /\<blocked\>\|^  Error:.*/
    syntax match HerdKey /^  [ds] .*$/
    highlight default link HerdTitle Title
    highlight default link HerdHost Directory
    highlight default link HerdReady String
    highlight default link HerdActive Special
    highlight default link HerdWarning WarningMsg
    highlight default link HerdKey Comment
    nnoremap <buffer> d <ScriptCmd>Dispatch()<CR>
    nnoremap <buffer> p <ScriptCmd>Action('prompt')<CR>
    nnoremap <buffer> a <ScriptCmd>Action('attach')<CR>
    nnoremap <buffer> i <ScriptCmd>Action('interrupt')<CR>
    nnoremap <buffer> s <ScriptCmd>Action('shells')<CR>
    nnoremap <buffer> <CR> <ScriptCmd>Action('output')<CR>
    nnoremap <buffer> r <Cmd>HerdrRefresh<CR>
    nnoremap <buffer> q <Cmd>bwipeout<CR>
    autocmd BufWipeout <buffer> ++once Stop()
    Run(['machine', 'ls', '--json'], Names)
    var interval = get(g:, 'herdr_refresh_interval', 5000)
    if interval > 0
        timer = timer_start(interval, (_) => Refresh(), {repeat: -1})
    endif
    Refresh()
enddef

defcompile
