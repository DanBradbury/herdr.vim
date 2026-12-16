vim9script

var board: number = -1
var timer: number = -1
var busy: bool = false
var composing: bool = false
var shells: bool = false
var rows: dict<dict<any>> = {}
var machines: list<any> = []
var hosts: dict<string> = {}
var terminals: list<any> = []
var notice: string = ''
var synced: string = ''
var jobs: list<job> = []

def Hc(): list<string>
    var hcPath: string = expand('$LOCALAPPDATA/Programs/herdr-core/hc.exe')
    var cmd: any = get(g:, 'herdr_executable', has('win32') && executable(hcPath) ? hcPath : 'hc')
    return type(cmd) == v:t_list ? cmd : [cmd]
enddef

# Wait for both process exit and channel close, including buffered output.
def Run(args: list<string>, Callback: func): void
    var output: list<string> = []
    var errors: list<string> = []
    var closed: bool = false
    var code: number = -1
    var Finish: func = () => {
        if closed && code != -1
            Callback(code, join(output, "\n"), join(errors, ' '))
        endif
    }
    filter(jobs, (_, j) => job_status(j) == 'run')
    var task: job = job_start(Hc() + args, {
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
    if job_status(task) == 'fail'
        Callback(1, '', 'Cannot start ' .. Hc()[0])
    else
        add(jobs, task)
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

def Loaded(code: number, out: string, err: string): void
    busy = false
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
    catch
        echomsg 'Herdr: ' .. v:exception .. ' at ' .. v:throwpoint
    endtry
enddef

export def Refresh(): void
    if busy || composing || board < 0 || bufwinid(board) < 0
        return
    endif
    busy = true
    Run(['ls', '--json'], Loaded)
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

def Compose(row: dict<any>): void
    var target: string = get(row, 'machine', '')
    if empty(row)
        var choices: list<string> = mapnew(machines, (i, m) => printf('%d. %s (%s)', i + 1, m.name ?? 'Local', m.state))
        var idx: number = inputlist(['Dispatch to:'] + choices) - 1
        if idx < 0 || idx >= len(machines)
            return
        endif
        target = machines[idx].name
    endif
    var label: string = target ?? 'Local'
    var kind: number = confirm('Start agent on ' .. label, "&Codex\nC&laude\n&Back", 3)
    if kind != 1 && kind != 2
        return
    endif
    var app: string = kind == 1 ? 'codex' : 'claude'
    var defaultPath: string = empty(target) ? getcwd() : get(row, 'cwd', '')
    var path: string = input('Directory on ' .. label .. ': ', defaultPath)
    if empty(trim(path))
        return
    endif
    var prompt: string = input('Task for ' .. app .. ': ')
    if empty(trim(prompt)) || confirm(printf("Start %s on %s?\n%s\n%s", app, label, path, prompt), "&Start\n&Cancel", 2) != 1
        return
    endif
    var args: list<string> = ['run', '--json', '--bg', '--no-parent', '--cwd', path]
    if !empty(target)
        extend(args, ['--on', target])
    endif
    Run(args + ['--', app] + (prompt =~ '^-' ? ['--'] : []) + [prompt], Result)
enddef

export def Dispatch(): void
    if empty(machines)
        Open()
        Message('Select a machine or agent and press d once loaded.')
        return
    endif
    composing = true
    try
        Compose(Selected())
    finally
        composing = false
        Draw()
    endtry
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
        term_start(Hc() + ['attach', id], {term_finish: 'close'})
    elseif op == 'interrupt'
        if confirm('Interrupt ' .. id .. ' (' .. row.agent .. ')?', "&Yes\n&No", 2) == 1
            Run(['interrupt', '--json', id], Result)
        endif
    elseif op == 'prompt'
        if index(['idle', 'done'], get(row, 'status', '')) < 0
            Message('Select an idle or done agent. Use a to attach for other states.')
            return
        endif
        composing = true
        try
            var prompt: string = input('Prompt ' .. id .. ' (' .. row.agent .. '): ')
            if !empty(trim(prompt))
                Run(['get', '--json', id], (c, o, e) => Send(row, prompt, c, o, e))
            endif
        finally
            composing = false
            Draw()
        endtry
    endif
enddef

def Stop(): void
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
    nnoremap <buffer> d <Cmd>call <SID>Dispatch()<CR>
    nnoremap <buffer> p <Cmd>call <SID>Action('prompt')<CR>
    nnoremap <buffer> a <Cmd>call <SID>Action('attach')<CR>
    nnoremap <buffer> i <Cmd>call <SID>Action('interrupt')<CR>
    nnoremap <buffer> s <Cmd>call <SID>Action('shells')<CR>
    nnoremap <buffer> <CR> <Cmd>call <SID>Action('output')<CR>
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
