vim9script

import autoload 'herdr/projects.vim' as Projects

# One composer at a time. The dashboard keeps polling paused until Closed.
const MACHINE = 0
const AGENT = 1
const DIRECTORY = 2
const TASK = 3
const SUBMIT = 4

def Insert(f: dict<any>, text: string): void
    var name: string = f.field == DIRECTORY ? 'query' : 'task'
    var value: string = f[name]
    var chunk: string = substitute(text, '\r\n\?', "\n", 'g')
    if name == 'query' && chunk =~ "\n"
        f.error = 'Choose a single directory.'
        return
    endif
    f[name] = strcharpart(value, 0, f.pos) .. chunk .. strcharpart(value, f.pos)
    f.pos += strchars(chunk)
enddef

def Focus(f: dict<any>, field: number): void
    if field == DIRECTORY && f.field != DIRECTORY
        f.query = ''
        f.choice = 0
    endif
    f.field = field
    f.pos = strchars(field == DIRECTORY ? f.query : f.task)
enddef

def Change(f: dict<any>, step: number): void
    if f.field == MACHINE
        var size: number = len(f.machines)
        f.paths[f.machines[f.index].name] = f.path
        f.index = (f.index + step + size) % size
        f.path = get(f.paths, f.machines[f.index].name, '')
    elseif f.field == AGENT
        f.app = f.app == 'codex' ? 'claude' : 'codex'
    endif
enddef

def Pick(f: dict<any>): bool
    if empty(f.matches)
        f.error = 'No matching project. Enter an absolute path.'
        return false
    endif
    f.path = f.matches[f.choice]
    Focus(f, TASK)
    return true
enddef

def Found(id: number, f: dict<any>, target: string, paths: list<string>, ok: bool): void
    if empty(popup_getpos(id))
        return
    endif
    f.dirs[target] = Projects.Unique(get(f.dirs, target, []) + paths)
    f.scans[target] = ok ? '' : 'Lookup failed. Showing known paths.'
    if f.field == DIRECTORY && f.machines[f.index].name == target
        Paint(id, f)
    endif
enddef

def Search(id: number, f: dict<any>, lines: list<string>, height: number): void
    var m: dict<any> = f.machines[f.index]
    var target: string = m.name
    var known: list<string> = get(f.dirs, target, [])
    if !has_key(f.scans, target)
        f.scans[target] = 'Searching…'
        if m.state != 'connected'
            f.scans[target] = 'Machine unavailable'
        else
            timer_start(0, (_) => {
                if !empty(popup_getpos(id))
                    Projects.ListDirs(target, known, f.run, (paths, ok) => Found(id, f, target, paths, ok))
                endif
            })
        endif
    endif
    if !empty(f.path)
        known = [f.path] + filter(copy(known), (_, p) => p != f.path)
    endif
    f.matches = Projects.Matches(known, f.query)
    var count: number = len(f.matches)
    f.choice = max([0, min([f.choice, count - 1])])
    f.top = max([0, min([count - height, f.choice - height / 2])])
    add(lines, printf('  Projects   %d   %s', count, f.scans[target]))
    for i in range(height)
        var n: number = f.top + i
        var path: string = get(f.matches, n, '')
        if n >= count
            add(lines, n == 0 ? '    No matches. Try an absolute path.' : '')
        else
            var label: string = matchstr(path, '[^/\\]*$')
            add(lines, (n == f.choice ? '  › ' : '    ') .. label .. '    ' .. path)
        endif
    endfor
enddef

def Edit(f: dict<any>, key: string): void
    var name: string = f.field == DIRECTORY ? 'query' : 'task'
    var value: string = f[name]
    var left: string = strcharpart(value, 0, f.pos)
    var right: string = strcharpart(value, f.pos)
    if key == "\<Left>"
        f.pos = max([0, f.pos - 1])
    elseif key == "\<Right>"
        f.pos = min([strchars(value), f.pos + 1])
    elseif key == "\<Home>" || key == "\<C-A>"
        f.pos -= strchars(matchstr(left, '[^\n]*$'))
    elseif key == "\<End>" || key == "\<C-E>"
        f.pos += strchars(matchstr(right, '^[^\n]*'))
    elseif key == "\<BS>" || key == "\<C-H>" || key == "\x7f"
        if f.pos > 0
            f.pos -= 1
            f[name] = strcharpart(left, 0, f.pos) .. right
        endif
    elseif key == "\<Del>"
        f[name] = left .. strcharpart(right, 1)
    elseif key == "\<C-U>"
        f[name] = right
        f.pos = 0
    elseif key == "\<C-W>"
        var before: string = substitute(left, '\S*\s*$', '', '')
        f[name] = before .. right
        f.pos = strchars(before)
    elseif key == "\<C-V>" || key == "\<S-Insert>"
        Insert(f, getreg(get(g:, 'herdr_paste_register', has('clipboard') ? '+' : '"')))
    elseif key == "\<S-CR>" || key == "\<NL>" || (key == "\<CR>" && and(getcharmod(), 2) != 0)
        if f.field == TASK
            Insert(f, "\n")
        endif
    elseif strchars(key) == 1 && key =~ '[[:print:]]'
        Insert(f, key)
    endif
enddef

# Keep the insertion point in view even for long paths and wrapped tasks.
def View(value: string, pos: number, width: number, height: number): list<string>
    var lines: list<string> = []
    var line: string = ''
    var cursor: number = 0
    var i: number = 0
    var marked: string = pos < 0 ? value : strcharpart(value, 0, pos) .. '▏' .. strcharpart(value, pos)
    for ch in split(marked, '\zs')
        if ch == "\n" || strdisplaywidth(line .. ch) > width
            add(lines, line)
            line = ''
        endif
        if i == pos
            cursor = len(lines)
        endif
        if ch != "\n"
            line ..= ch
        endif
        i += 1
    endfor
    add(lines, line)
    var first: number = max([0, cursor - height + 1])
    var shown: list<string> = lines[first : first + height - 1]
    if first > 0 && height > 1
        shown[0] = '…' .. strcharpart(shown[0], 1)
    endif
    if len(lines) > first + height
        shown[-1] ..= '…'
    endif
    return shown
enddef

def Paint(id: number, f: dict<any>): void
    var m: dict<any> = f.machines[f.index]
    var width: number = f.width
    var lines: list<string> = []
    var active: number = 1
    if f.follow
        add(lines, '  ' .. f.app .. '    ' .. f.address)
    else
        var host: string = get(f.hosts, m.name, get(m, 'host', ''))
        add(lines, '  Machine     ‹ ' .. (m.name ?? 'Local') .. ' ›   ' .. m.state .. '   ' .. host)
        add(lines, '  Agent       ‹ ' .. (f.app == 'codex' ? 'Codex' : 'Claude') .. ' ›')
        var path: string = f.field == DIRECTORY ? f.query : f.path
        var caret: number = f.field == DIRECTORY ? f.pos : strchars(path)
        var offset: number = max([0, caret - width + 17])
        while offset < caret && strdisplaywidth(strcharpart(path, offset, caret - offset)) > width - 17
            offset += 1
        endwhile
        path = (offset > 0 ? '…' : '') .. strcharpart(path, offset, caret - offset)
            .. (f.field == DIRECTORY ? '▏' : '') .. strcharpart(path, caret)
        add(lines, '  Directory   ' .. (path ?? 'Enter a path on this machine'))
        active = f.field + 1
    endif
    add(lines, '')
    var height: number = max([1, min([7, &lines - 15])])
    if f.field == DIRECTORY
        Search(id, f, lines, height)
        active = 3
    else
        add(lines, '  ' .. (f.follow ? 'Message' : 'Task'))
        if f.field == TASK
            active = len(lines)
        endif
        f.taskLine = len(lines)
        var body: list<string> = View(f.task, f.field == TASK ? f.pos : -1, width - 6, height)
        extend(lines, mapnew(body, (_, line) => '    ' .. line))
        extend(lines, repeat([''], height - len(body)))
    endif
    add(lines, '')
    add(lines, '  [ ' .. (f.follow ? 'Send message' : 'Start ' .. (f.app == 'codex' ? 'Codex' : 'Claude') .. ' on ' .. (m.name ?? 'Local')) .. ' ]')
    f.submitLine = len(lines)
    if f.field == DIRECTORY
        lines[-1] = '  Type a project name or absolute path'
    elseif f.field == SUBMIT
        active = len(lines)
    endif
    var hint: string = f.field == SUBMIT ? 'Enter submit' : '← → change'
    var help: string = hint .. '   Tab next   Ctrl-S submit   Esc cancel'
    if f.field == DIRECTORY
        help = '↑ ↓ select   Enter choose   Shift-Tab back   Esc return'
    elseif f.field == TASK
        help = (f.follow ? '' : 'Ctrl-F projects   ') .. 'Shift-Enter newline   Ctrl-V paste   Enter submit'
    endif
    add(lines, '  ' .. (f.error ?? help))
    lines[active - 1] = '›' .. strpart(lines[active - 1], 1)
    popup_settext(id, lines)
    if f.field == DIRECTORY && !empty(f.matches)
        win_execute(id, ':match PmenuSel /\%' .. (6 + f.choice - f.top) .. 'l.*/')
    else
        win_execute(id, ':match none')
    endif
    win_execute(id, ':2match ' .. (empty(f.error) ? 'Comment' : 'WarningMsg') .. ' /\%' .. len(lines) .. 'l.*/')
    win_execute(id, ':3match Title /\%' .. active .. 'l.*/')
enddef

def Handle(id: number, key: string, f: dict<any>): bool
    f.error = ''
    var first: number = f.follow ? TASK : MACHINE
    if key == "\<LeftMouse>"
        var mouse: dict<any> = getmousepos()
        var pos: dict<any> = popup_getpos(id)
        var line: number = mouse.screenrow - pos.core_line + 1
        var col: number = mouse.screencol - pos.core_col + 1
        if col < 1 || col > f.width
            return true
        endif
        if !f.follow && line >= 1 && line <= 3
            Focus(f, line - 1)
            if f.field < DIRECTORY && col >= 15
                Change(f, col == 15 ? -1 : 1)
            endif
        elseif f.field == DIRECTORY
            var index: number = f.top + line - 6
            if line >= 6 && line < f.submitLine - 1 && index < len(f.matches)
                f.choice = index
                Pick(f)
            endif
        elseif line >= f.taskLine && line < f.submitLine
            Focus(f, TASK)
        elseif line == f.submitLine
            Focus(f, SUBMIT)
            return Handle(id, "\<CR>", f)
        endif
    elseif f.field == DIRECTORY
        if key == "\<Esc>"
            Focus(f, TASK)
        elseif key == "\<C-C>"
            popup_close(id, 0)
            return true
        elseif key == "\<S-Tab>"
            Focus(f, AGENT)
        elseif key == "\<CR>" || key == "\<C-S>" || key == "\<Tab>"
            if key == "\<Tab>" && empty(f.query)
                Focus(f, TASK)
            else
                Pick(f)
            endif
        elseif key == "\<Down>" || key == "\<C-N>"
            f.choice += 1
        elseif key == "\<Up>" || key == "\<C-P>"
            if f.choice == 0 && key == "\<Up>" && empty(f.query)
                Focus(f, AGENT)
            else
                f.choice -= 1
            endif
        else
            var old: string = f.query
            Edit(f, key)
            if old != f.query
                f.choice = 0
            endif
        endif
    elseif key == "\<C-F>" && !f.follow
        Focus(f, DIRECTORY)
    elseif key == "\<Esc>" || key == "\<C-C>"
        popup_close(id, 0)
        return true
    elseif key == "\<C-S>" || (f.field >= TASK && key == "\<CR>" && and(getcharmod(), 2) == 0)
        if !f.follow && f.machines[f.index].state != 'connected'
            Focus(f, MACHINE)
            f.error = 'Machine unavailable. Select a connected machine.'
        elseif !f.follow && empty(trim(f.path))
            Focus(f, DIRECTORY)
            f.error = 'Enter a directory on the selected machine.'
        elseif empty(trim(f.task))
            Focus(f, TASK)
            f.error = 'Enter a message before submitting.'
        else
            popup_close(id, 1)
            return true
        endif
    elseif key == "\<Tab>" || key == "\<Down>" || (key == "\<CR>" && f.field < DIRECTORY)
        Focus(f, f.field == SUBMIT ? first : f.field + 1)
    elseif key == "\<S-Tab>" || key == "\<Up>"
        Focus(f, f.field == first ? SUBMIT : f.field - 1)
    elseif f.field < DIRECTORY
        if index(["\<Left>", 'h'], key) >= 0
            Change(f, -1)
        elseif index(["\<Right>", 'l', ' '], key) >= 0
            Change(f, 1)
        endif
    elseif f.field != SUBMIT
        Edit(f, key)
    endif
    Paint(id, f)
    return true
enddef

export def Open(machines: list<any>, hosts: dict<string>, dirs: dict<list<string>>, row: dict<any>, follow: bool, Run: func, Done: func): void
    var target: string = get(row, 'machine', '')
    var idx: number = index(mapnew(machines, (_, m) => m.name), target)
    if idx < 0
        Done(false, {})
        return
    endif
    var path: string = empty(target) ? getcwd() : get(row, 'cwd', '')
    var width: number = min([80, &columns - 6])
    if width < 36 || &lines < 16
        throw 'Enlarge Vim to at least 42 columns and 16 lines.'
    endif
    var f: dict<any> = {
        field: -1, scans: {}, run: Run, matches: [], query: '', choice: 0,
        machines: machines, dirs: dirs, hosts: hosts, index: idx, path: path, paths: {'': getcwd()},
        app: follow ? row.agent : 'codex', address: get(row, 'address', ''),
        follow: follow, task: '', width: width, error: '',
    }
    Focus(f, follow ? TASK : empty(row) ? MACHINE : empty(path) ? DIRECTORY : TASK)
    var id: number = popup_create('', {
        title: follow ? '  HERDR   /   Follow up  ' : '  HERDR   /   New dispatch  ',
        border: [], borderchars: ['─', '│', '─', '│', '╭', '╮', '╯', '╰'],
        borderhighlight: ['Directory'], highlight: 'Normal', padding: [1, 1, 1, 1],
        minwidth: width, maxwidth: width, wrap: false, mapping: false,
        filter: (win, key) => Handle(win, key, f),
        callback: (_, result) => Done(result == 1, f),
    })
    try
        Paint(id, f)
    catch
        popup_close(id, 0)
        throw 'Composer: ' .. v:exception
    endtry
enddef
