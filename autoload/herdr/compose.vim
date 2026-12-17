vim9script

import autoload 'herdr/projects.vim' as Projects

# One composer at a time. The dashboard keeps polling paused until Closed.
const MACHINE = 0
const SPACE = 1
const SESSION = 2
const DIRECTORY = 3
const TASK = 4
const SUBMIT = 5
const SESSIONS = ['codex', 'claude', 'terminal']

def IsShell(f: dict<any>): bool
    return !f.follow && f.app == 'terminal'
enddef

# Glyph sets, chosen with g:herdr_glyphs. The default sticks to characters
# that ship in common Windows and terminal fonts. 'nerd' needs a Nerd Font,
# and 'ascii' works anywhere.
const GLYPHS: dict<dict<any>> = {
    unicode: {border: ['─', '│', '─', '│', '┌', '┐', '┘', '└'], caret: '│', more: '…',
        left: '‹', right: '›', point: '›', up: '↑', down: '↓', back: '←', forward: '→'},
    nerd: {border: ['─', '│', '─', '│', '╭', '╮', '╯', '╰'], caret: '▏', more: '…',
        left: "\uf104", right: "\uf105", point: "\uf105", up: '↑', down: '↓', back: '←', forward: '→'},
    ascii: {border: ['-', '|', '-', '|', '+', '+', '+', '+'], caret: '|', more: '...',
        left: '<', right: '>', point: '>', up: '^', down: 'v', back: '<-', forward: '->'},
}

def Glyph(name: string): any
    var glyphSet: string = get(g:, 'herdr_glyphs', 'unicode')
    if &encoding != 'utf-8' || !has_key(GLYPHS, glyphSet)
        glyphSet = &encoding != 'utf-8' ? 'ascii' : 'unicode'
    endif
    return GLYPHS[glyphSet][name]
enddef

def ContainsTerminal(space: dict<any>, address: string): bool
    for tab in space.tabs
        for term in tab.terminals
            if term.terminal == address
                return true
            endif
        endfor
    endfor
    return false
enddef

def SelectSpace(f: dict<any>, step: number): void
    if empty(f.spaces)
        return
    endif
    var target: string = f.machines[f.index].name
    var choices: list<any> = f.spaces[target]
    var size: number = len(choices)
    var idx: number = (f.selected[target] + step + size) % size
    f.selected[target] = idx
    f.space = choices[idx]
enddef

def SpacesLoaded(id: number, f: dict<any>, code: number, out: string, err: string): void
    if empty(popup_getpos(id))
        return
    endif
    f.space = {action: 'background', name: 'Background only (desktop unavailable)'}
    if code != 0
        Paint(id, f)
        return
    endif
    try
        var spaces: list<any> = json_decode(out).spaces
        for m in f.machines
            var choices: list<any> = []
            var preferred: number = -1
            for space in spaces
                if (space.machine ?? '') != m.name
                    continue
                endif
                if (preferred < 0 && space.active) || (!empty(f.address) && ContainsTerminal(space, f.address))
                    preferred = len(choices)
                endif
                add(choices, {action: 'tab.new', id: space.id, name: space.name})
            endfor
            f.selected[m.name] = preferred < 0 ? len(choices) : preferred
            add(choices, {action: 'space.new', name: 'New space'})
            add(choices, {action: 'background', name: 'Background only'})
            f.spaces[m.name] = choices
        endfor
        SelectSpace(f, 0)
    catch
        f.spaces = {}
        f.error = 'Could not read desktop spaces.'
    endtry
    Paint(id, f)
enddef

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
    f.field = field == TASK && IsShell(f) ? SUBMIT : field
    f.pos = strchars(field == DIRECTORY ? f.query : f.task)
enddef

def Change(f: dict<any>, step: number): void
    if f.field == MACHINE
        var size: number = len(f.machines)
        f.paths[f.machines[f.index].name] = f.path
        f.index = (f.index + step + size) % size
        f.path = get(f.paths, f.machines[f.index].name, '')
        SelectSpace(f, 0)
    elseif f.field == SPACE
        SelectSpace(f, step)
    elseif f.field == SESSION
        f.app = SESSIONS[(index(SESSIONS, f.app) + step + len(SESSIONS)) % len(SESSIONS)]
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
        f.scans[target] = 'Searching' .. Glyph('more')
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
    f.firstMatch = len(lines) + 1
    for i in range(height)
        var n: number = f.top + i
        var path: string = get(f.matches, n, '')
        if n >= count
            add(lines, n == 0 ? '    No matches. Try an absolute path.' : '')
        else
            var label: string = matchstr(path, '[^/\\]*$')
            add(lines, (n == f.choice ? '  ' .. Glyph('point') .. ' ' : '    ') .. label .. '    ' .. path)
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
    var marked: string = pos < 0 ? value : strcharpart(value, 0, pos) .. Glyph('caret') .. strcharpart(value, pos)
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
        shown[0] = Glyph('more') ..  strcharpart(shown[0], 1)
    endif
    if len(lines) > first + height
        shown[-1] ..= Glyph('more')
    endif
    return shown
enddef

def Paint(id: number, f: dict<any>): void
    var m: dict<any> = f.machines[f.index]
    var width: number = f.width
    var lines: list<string> = []
    var active: number = 1
    var label: string = toupper(f.app[0]) .. strpart(f.app, 1)
    if f.follow
        add(lines, '  ' .. f.app .. '    ' .. f.address)
    else
        var host: string = get(f.hosts, m.name, get(m, 'host', ''))
        add(lines, '  Machine     ' .. Glyph('left') .. ' ' .. (m.name ?? 'Local') .. ' ' .. Glyph('right') .. '   ' .. m.state .. '   ' .. host)
        if empty(f.spaces)
            add(lines, '  Space       ' .. f.space.name)
        else
            var counter: string = printf('%d/%d', f.selected[m.name] + 1, len(f.spaces[m.name]))
            add(lines, '  Space       ' .. Glyph('left') .. ' ' .. f.space.name .. ' ' .. Glyph('right') .. '   ' .. counter .. '   Ctrl-G')
        endif
        add(lines, '  Session     ' .. Glyph('left') .. ' ' .. label .. ' ' .. Glyph('right')
            .. (IsShell(f) ? '' : '   Ctrl-L terminal'))
        var path: string = f.field == DIRECTORY ? f.query : f.path
        var caret: number = f.field == DIRECTORY ? f.pos : strchars(path)
        var offset: number = max([0, caret - width + 17])
        while offset < caret && strdisplaywidth(strcharpart(path, offset, caret - offset)) > width - 17
            offset += 1
        endwhile
        path = (offset > 0 ? Glyph('more') : '') .. strcharpart(path, offset, caret - offset)
            .. (f.field == DIRECTORY ? Glyph('caret') : '') .. strcharpart(path, caret)
        add(lines, '  Directory   ' .. (path ?? 'Enter a path on this machine'))
        active = f.field + 1
    endif
    if !f.follow && f.field != DIRECTORY
        add(lines, '  Worktree    ' .. (f.isolate ? '[x] New branch  herdr/' .. f.token : '[ ] Create new worktree') .. '   Ctrl-T')
        add(lines, '  Attach      ' .. (f.attach ? '[x]' : '[ ]') .. ' Open in Vim   Ctrl-O')
    else
        add(lines, '')
    endif
    var height: number = max([1, min([7, &lines - 15])])
    if f.field == DIRECTORY
        Search(id, f, lines, height)
    elseif IsShell(f)
        add(lines, '')
        add(lines, '  Start the default shell.')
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
    var action: string = f.follow ? 'Send message' : 'Start ' .. label .. ' on ' .. (m.name ?? 'Local')
    add(lines, '  [ ' .. action .. (f.attach ? ' and attach' : '') .. ' ]')
    f.submitLine = len(lines)
    if f.field == DIRECTORY
        lines[-1] = '  Type a project name or absolute path'
    elseif f.field == SUBMIT
        active = len(lines)
    endif
    var hint: string = f.field == SUBMIT ? 'Enter submit' : Glyph('back') .. ' ' .. Glyph('forward') .. ' change'
    var help: string = hint .. '   Tab next   Ctrl-S submit   Esc cancel'
    if f.field == DIRECTORY
        help = Glyph('up') .. ' ' .. Glyph('down') .. ' select   Enter choose   Shift-Tab back   Esc return'
    elseif f.field == TASK
        help = (f.follow ? '' : 'Ctrl-F projects   ') .. 'Shift-Enter newline   Ctrl-V paste   Enter submit'
    endif
    add(lines, '  ' .. (f.error ?? help))
    lines[active - 1] = Glyph('point') .. strpart(lines[active - 1], 1)
    popup_settext(id, lines)
    if f.field == DIRECTORY && !empty(f.matches)
        win_execute(id, ':match PmenuSel /\%' .. (f.firstMatch + f.choice - f.top) .. 'l.*/')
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
        if !f.follow && line >= 1 && line <= DIRECTORY + 1
            Focus(f, line - 1)
            if f.field < DIRECTORY && col >= 15
                Change(f, col == 15 ? -1 : 1)
            endif
        elseif !f.follow && f.field != DIRECTORY && line == DIRECTORY + 2
            f.isolate = !f.isolate
        elseif !f.follow && f.field != DIRECTORY && line == DIRECTORY + 3
            f.attach = !f.attach
        elseif f.field == DIRECTORY
            var index: number = f.top + line - f.firstMatch
            if line >= f.firstMatch && line < f.submitLine - 1 && index < len(f.matches)
                f.choice = index
                Pick(f)
            endif
        elseif !IsShell(f) && line >= f.taskLine && line < f.submitLine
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
            Focus(f, SESSION)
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
                Focus(f, SESSION)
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
    elseif key == "\<C-T>" && !f.follow
        f.isolate = !f.isolate
    elseif key == "\<C-O>" && !f.follow
        f.attach = !f.attach
    elseif key == "\<C-L>" && !f.follow
        f.app = 'terminal'
        Focus(f, SUBMIT)
    elseif key == "\<C-G>" && !f.follow
        Focus(f, f.field == SPACE ? TASK : SPACE)
    elseif key == "\<C-F>" && !f.follow
        Focus(f, DIRECTORY)
    elseif key == "\<Esc>" || key == "\<C-C>"
        popup_close(id, 0)
        return true
    elseif key == "\<C-S>" || (f.field >= TASK && key == "\<CR>" && and(getcharmod(), 2) == 0)
        if !f.follow && empty(f.space.action)
            f.error = 'Check the space when loaded, then submit again.'
        elseif !f.follow && f.machines[f.index].state != 'connected'
            Focus(f, MACHINE)
            f.error = 'Machine unavailable. Select a connected machine.'
        elseif !f.follow && empty(trim(f.path))
            Focus(f, DIRECTORY)
            f.error = 'Enter a directory on the selected machine.'
        elseif !IsShell(f) && empty(trim(f.task))
            Focus(f, TASK)
            f.error = 'Enter a message before submitting.'
        else
            popup_close(id, 1)
            return true
        endif
    elseif key == "\<Tab>" || key == "\<Down>" || (key == "\<CR>" && f.field < DIRECTORY)
        Focus(f, f.field == SUBMIT ? first : f.field + 1)
    elseif key == "\<S-Tab>" || key == "\<Up>"
        var prev: number = f.field == first ? SUBMIT : f.field - 1
        Focus(f, prev == TASK && IsShell(f) ? DIRECTORY : prev)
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

export def Open(machines: list<any>, hosts: dict<string>, dirs: dict<list<string>>, row: dict<any>, follow: bool, Run: func, ListSpaces: func, Done: func): void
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
        isolate: false, token: strftime('%Y%m%d-%H%M%S') .. '-' .. printf('%06x', and(rand(), 0xffffff)),
        field: -1, scans: {}, run: Run, matches: [], query: '', choice: 0,
        machines: machines, dirs: dirs, hosts: hosts, index: idx, path: path, paths: {'': getcwd()},
        app: follow ? row.agent : 'codex', address: get(row, 'address', ''),
        spaces: {}, selected: {}, space: {action: '', name: 'Loading...'},
        follow: follow, attach: false, task: '', width: width, error: '',
    }
    Focus(f, follow ? TASK : empty(row) ? MACHINE : empty(path) ? DIRECTORY : TASK)
    var id: number = popup_create('', {
        title: follow ? '  HERDR   /   Follow up  ' : '  HERDR   /   New dispatch  ',
        border: [], borderchars: Glyph('border'),
        borderhighlight: ['Directory'], highlight: 'Normal', padding: [1, 1, 1, 1],
        minwidth: width, maxwidth: width, wrap: false, mapping: false,
        filter: (win, key) => Handle(win, key, f),
        callback: (_, result) => Done(result == 1, f),
    })
    try
        Paint(id, f)
        if !follow
            ListSpaces((code, out, err) => SpacesLoaded(id, f, code, out, err))
        endif
    catch
        popup_close(id, 0)
        throw 'Composer: ' .. v:exception
    endtry
enddef
