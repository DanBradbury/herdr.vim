vim9script

# Core stores the layout per machine. Terminals started while the window is
# closed can already have a space label before they appear in that document.
def Choices(target: string, address: string, saved: list<any>, terminals: list<any>): dict<any>
    var names: dict<string> = {}
    var ids: list<string> = []
    var preferred: string = ''
    for space in saved
        var key: string = space.id
        if !empty(key) && !has_key(names, key)
            add(ids, key)
            names[key] = get(space, 'name', '') ?? matchstr(get(space, 'folder', ''), '[^/\\]\+\ze[/\\]*$')
        endif
    endfor
    for term in terminals
        var key: string = get(get(term, 'labels', {}), 'herdr.space', '')
        if empty(key) || matchstr(term.address, '^[^/]\+\ze/') !=# target
            continue
        endif
        if term.address ==# address
            preferred = key
        endif
        if !has_key(names, key)
            add(ids, key)
            names[key] = matchstr(get(term, 'cwd', ''), '[^/\\]\+\ze[/\\]*$')
        endif
    endfor
    var choices: list<any> = []
    for key in ids
        add(choices, {id: key, name: names[key] ?? key})
    endfor
    var selected: number = empty(preferred) ? len(choices) : index(ids, preferred)
    var fresh: string = printf('sp%08x%08x%08x%08x', rand(), rand(), rand(), rand())
    add(choices, {id: fresh, name: 'New space'})
    add(choices, {id: '', name: 'Background only'})
    return {choices: choices, selected: selected}
enddef

export def Stop(state: dict<any>): void
    if empty(state) || state.done
        return
    endif
    state.done = true
    timer_stop(state.timer)
    if job_status(state.job) == 'run'
        job_stop(state.job)
    endif
enddef

# Each machine becomes usable as soon as its layout and the shared list
# arrive. A slow or unsupported remote must not block the local composer.
def Deliver(state: dict<any>, finished: bool): void
    if state.done
        return
    endif
    for [key, target] in items(state.pending)
        if !finished && (!has_key(state, 'terminals') || !has_key(state.layouts, key))
            continue
        endif
        remove(state.pending, key)
        var menu: dict<any> = {}
        var layout: dict<any> = get(state.layouts, key, {})
        if has_key(layout, 'value')
            try
                # An unwritten document has a null value. A malformed layout
                # should only affect the machine that returned it.
                var saved: list<any> = type(layout.value) == v:t_none ? [] : layout.value.spaces
                menu = Choices(target, state.address, saved, get(state, 'terminals', []))
            catch
                menu = {}
            endtry
        endif
        if empty(menu)
            menu = {choices: [{id: '', name: 'Background only (spaces unavailable)'}], selected: 0}
        endif
        state.ready(target, menu)
    endfor
    if empty(state.pending)
        Stop(state)
    endif
enddef

def Received(state: dict<any>, line: string): void
    if state.done
        return
    endif
    try
        var reply: dict<any> = json_decode(line)
        var key: string = string(reply.id)
        var result: dict<any> = get(reply, 'result', {})
        if key == '1'
            state.terminals = get(result, 'terminals', [])
        elseif has_key(state.pending, key)
            state.layouts[key] = result
        endif
    catch
        Deliver(state, true)
        return
    endtry
    Deliver(state, false)
enddef

export def Load(hc: list<string>, machines: list<any>, address: string, Ready: func): dict<any>
    var state: dict<any> = {pending: {}, layouts: {}, address: address, ready: Ready, done: false}
    var requests: list<string> = [json_encode({jsonrpc: '2.0', id: 1, method: 'terminal.list', params: {}})]
    for machine in machines
        if machine.state != 'connected'
            continue
        endif
        var params: dict<string> = {name: 'herdr-app'}
        if !empty(machine.name)
            params.on = machine.name
        endif
        var id: number = len(requests) + 1
        state.pending[string(id)] = machine.name
        add(requests, json_encode({jsonrpc: '2.0', id: id, method: 'doc.get', params: params}))
    endfor
    state.job = job_start(hc + ['connect'], {
        out_cb: (_, line) => Received(state, line),
        err_io: 'null',
        close_cb: (_) => Deliver(state, true),
    })
    state.timer = timer_start(5000, (_) => Deliver(state, true))
    try
        if job_status(state.job) == 'fail'
            Deliver(state, true)
        else
            ch_sendraw(state.job, join(requests, "\n") .. "\n")
        endif
    catch
        Deliver(state, true)
    endtry
    return state
enddef
