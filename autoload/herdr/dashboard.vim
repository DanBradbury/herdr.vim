vim9script

# Keep the editor background and CursorLine. Use semantic accents even with
# syntax highlighting disabled, and respect user overrides of Herd* groups.
export def Colors(): void
    highlight default HerdTitle term=bold,reverse cterm=bold ctermfg=White ctermbg=DarkBlue gui=bold guifg=#ffffff guibg=#4753ba
    highlight default HerdHost term=bold cterm=bold gui=bold
    highlight default HerdColumn term=bold cterm=bold gui=bold
    if &background == 'dark'
        highlight default HerdReady ctermfg=LightGreen guifg=#64d6ab
        highlight default HerdActive ctermfg=LightCyan guifg=#62caff
        highlight default HerdWarning cterm=bold ctermfg=Yellow gui=bold guifg=#ffb86b
        highlight default HerdKey cterm=bold ctermfg=LightMagenta gui=bold guifg=#b5a6ff
        highlight default HerdMuted ctermfg=LightGray guifg=#9baac2
        highlight default HerdRule ctermfg=DarkGray guifg=#495775
    else
        highlight default HerdReady ctermfg=DarkGreen guifg=#067556
        highlight default HerdActive ctermfg=DarkCyan guifg=#016995
        highlight default HerdWarning cterm=bold ctermfg=DarkRed gui=bold guifg=#af440b
        highlight default HerdKey cterm=bold ctermfg=DarkMagenta gui=bold guifg=#5841b5
        highlight default HerdMuted ctermfg=DarkGray guifg=#53627b
        highlight default HerdRule ctermfg=Gray guifg=#b4bdd0
    endif
enddef

# Buffer-local properties keep words like "working" in a project name neutral.
export def Setup(): void
    Colors()
    for name in ['Title', 'Host', 'Ready', 'Active', 'Warning', 'Key', 'Muted', 'Rule', 'Column']
        var group: string = 'Herd' .. name
        prop_type_add(group, {bufnr: bufnr(), highlight: group})
    endfor
enddef

def Clip(value: string, width: number, more: string): string
    if strdisplaywidth(value) <= width
        return value
    endif
    var n: number = max([0, width - strdisplaywidth(more)])
    var part: string = strcharpart(value, 0, n, true)
    while strdisplaywidth(part .. more) > width && n > 0
        n -= 1
        part = strcharpart(value, 0, n, true)
    endwhile
    return part .. strcharpart(more, 0, width)
enddef

def Line(v: dict<any>): void
    add(v.lines, '')
enddef

# Text properties use byte offsets, while column alignment uses screen cells.
def Put(v: dict<any>, text: string, style: string = '', cells: number = 0): void
    var avail: number = v.width - strdisplaywidth(v.lines[-1])
    if avail <= 0
        return
    endif
    var width: number = cells > 0 ? min([cells, avail]) : avail
    var limit: number = cells > 0 ? max([1, width - 1]) : width
    var value: string = Clip(substitute(text, '[[:cntrl:]]', ' ', 'g'), limit, v.more)
    if !empty(style) && !empty(value)
        var col: number = strlen(v.lines[-1]) + 1
        var lnum: number = len(v.lines)
        if !has_key(v.spans, style)
            v.spans[style] = []
        endif
        add(v.spans[style], [lnum, col, lnum, col + strlen(value)])
    endif
    v.lines[-1] ..= value .. repeat(' ', cells > 0 ? width - strdisplaywidth(value) : 0)
enddef

def Rule(v: dict<any>): void
    Line(v)
    Put(v, '  ' .. repeat(v.ascii ? '-' : '─', v.width - 2), 'Rule')
enddef

def Header(v: dict<any>, totals: list<number>, synced: string): void
    Put(v, '  ')
    Put(v, ' HERDR ', 'Title')
    if empty(synced)
        if v.unavailable
            Put(v, '   Machines unavailable', 'Warning')
        else
            Put(v, '   Loading machines' .. v.more, 'Muted')
        endif
        return
    endif
    var labels: list<string> = ['Machines', 'Agents', 'Working', 'Blocked']
    var colors: list<string> = ['', '', 'Active', 'Warning']
    for i in range(4)
        var label: string = labels[i] .. ' '
        var count: string = string(totals[i])
        var gap: number = i == 0 ? 3 : 4
        if (i == 2 && v.width < 60) || strdisplaywidth(v.lines[-1]) + gap + len(label .. count) > v.width
            Line(v)
            gap = 2
        endif
        Put(v, repeat(' ', gap) .. label, 'Muted')
        Put(v, count, totals[i] > 0 ? colors[i] : 'Muted')
    endfor
    var space: number = v.width - strdisplaywidth(v.lines[-1]) - len(synced)
    if space >= 2
        Put(v, repeat(' ', space) .. synced, 'Muted')
    endif
enddef

def Machine(v: dict<any>, m: dict<any>): void
    Line(v)
    var online: bool = m.state == 'connected'
    Put(v, '  ')
    Put(v, online ? (v.ascii ? '* ' : '● ') : (v.ascii ? 'o ' : '○ '), online ? 'Ready' : 'Warning')
    var stats: string = printf('%d agent%s   %d shell%s', m.agents, m.agents == 1 ? '' : 's',
        m.shells, m.shells == 1 ? '' : 's')
    var right: number = v.width >= 58 ? v.width - len(stats) - 3 : v.width
    var nameWidth: number = max([8, right - len(m.state) - 6])
    Put(v, Clip(m.name ?? 'Local', nameWidth, v.more), 'Host')
    Put(v, '  ' .. m.state, online ? 'Ready' : 'Warning')
    var room: number = right - strdisplaywidth(v.lines[-1])
    if room >= 8 && !empty(m.host) && m.host != m.name
        Put(v, '   ' .. Clip(m.host, room - 3, v.more), 'Muted')
    endif
    if right < v.width
        Put(v, repeat(' ', v.width - len(stats) - strdisplaywidth(v.lines[-1])) .. stats, 'Muted')
    endif
    v.rows[string(len(v.lines))] = {key: 'machine:' .. m.name, machine: m.name}
    if empty(m.sessions)
        Line(v)
        Put(v, v.tail, 'Rule')
        if !online
            Put(v, 'Machine unavailable', 'Muted')
        elseif m.shells > 0
            Put(v, printf('%d shell%s hidden', m.shells, m.shells == 1 ? '' : 's'), 'Muted')
            Put(v, '   [s] Show shells', 'Key')
        else
            Put(v, 'No sessions yet', 'Muted')
            Put(v, '   [d] Dispatch', 'Key')
        endif
    endif
enddef

def State(v: dict<any>, status: string): void
    var style: string = 'Muted'
    var mark: string = v.ascii ? '- ' : '· '
    if status == 'blocked' || status == 'error'
        style = 'Warning'
        mark = '! '
    elseif index(['working', 'live', 'starting'], status) >= 0
        style = 'Active'
        mark = v.ascii ? '* ' : '● '
    elseif index(['idle', 'done'], status) >= 0
        style = 'Ready'
        mark = v.ascii ? 'o ' : '○ '
    endif
    Put(v, mark .. (status ?? 'shell'), style, v.state)
enddef

def Short(path: string): string
    return fnamemodify(substitute(path, '\\', '/', 'g'), ':t')
enddef

def Sessions(v: dict<any>, m: dict<any>): void
    if empty(m.sessions)
        return
    endif
    Line(v)
    Put(v, v.rail, 'Rule')
    Put(v, 'ID', 'Column', v.id)
    Put(v, 'SESSION', 'Column', v.app)
    Put(v, 'STATE', 'Column', v.state)
    Put(v, 'PROJECT', 'Column', v.project)
    if v.location
        Put(v, 'LOCATION', 'Column')
    endif
    for t in m.sessions
        Line(v)
        if get(t, 'review', false)
            Put(v, '  !   ', 'Warning')
        else
            Put(v, t is m.sessions[-1] ? v.tail : v.rail, 'Rule')
        endif
        Put(v, split(t.address, '/')[-1], 'Muted', v.id)
        Put(v, Short(get(t, 'agent', '') ?? 'shell'), '', v.app)
        State(v, get(t, 'status', ''))
        Put(v, Short(get(t, 'cwd', '')), '', v.project)
        if v.location
            Put(v, get(t, 'where', ''), 'Muted')
        endif
        v.rows[string(len(v.lines))] = extend(copy(t), {key: t.address, machine: m.name})
    endfor
enddef

def Shortcuts(v: dict<any>, keys: list<string>): void
    for item in keys
        if !empty(v.lines[-1]) && strdisplaywidth(v.lines[-1]) + len(item) + 5 > v.width
            Line(v)
        endif
        Put(v, empty(v.lines[-1]) ? '  ' : '   ')
        var key: string = split(item)[0]
        Put(v, '[' .. key .. ']', 'Key')
        Put(v, strpart(item, len(key)), 'Muted')
    endfor
enddef

export def Render(buf: number, width: number, groups: list<dict<any>>, totals: list<number>, synced: string, shells: bool, notice: string): dict<dict<any>>
    var glyphs: string = get(g:, 'herdr_glyphs', 'unicode')
    var ascii: bool = &encoding != 'utf-8' || &ambiwidth == 'double' || glyphs == 'ascii'
    var v: dict<any> = {
        lines: [''], spans: {}, rows: {}, width: max([1, min([width - 2, 116])]),
        unavailable: empty(synced) && notice =~ '^Error:',
        ascii: ascii, more: ascii ? '...' : '…', rail: ascii ? '  |   ' : '  │   ',
        tail: ascii ? '  +   ' : glyphs == 'nerd' ? '  ╰   ' : '  └   ',
        id: width < 60 ? 5 : 8, app: width < 48 ? 11 : width < 60 ? 13 : 17, state: width < 60 ? 11 : 15,
        location: width >= 74 && indexof(groups, (_, m) => indexof(m.sessions, (_, t) => !empty(get(t, 'where', ''))) >= 0) >= 0,
    }
    var remaining: number = v.width - 6 - v.id - v.app - v.state
    v.project = v.location ? remaining / 2 : 0
    Header(v, totals, synced)
    if totals[4] > 0
        Line(v)
        Put(v, '  ! Needs review  ' .. totals[4], 'Warning')
        Shortcuts(v, ['n Next', 'x Dismiss'])
    endif
    Rule(v)
    for m in groups
        Line(v)
        Machine(v, m)
        Sessions(v, m)
    endfor
    if v.unavailable
        Line(v)
        Shortcuts(v, ['r Retry', 'q Close'])
    elseif !empty(groups)
        Line(v)
        Rule(v)
        Line(v)
        Shortcuts(v, ['d Dispatch', 'Enter Output', 'a Attach', 'p Prompt', 'i Interrupt'])
        if v.width >= 72
            Line(v)
        endif
        Shortcuts(v, ['s ' .. (shells ? 'Hide' : 'Show') .. ' shells', 'Space Preview', 'r Refresh', 'q Close'])
    endif
    if !empty(notice)
        Line(v)
        Put(v, '  ' .. notice, notice =~ '^Error:' ? 'Warning' : 'Active')
    endif
    setbufvar(buf, '&modifiable', 1)
    try
        setbufline(buf, 1, v.lines)
        deletebufline(buf, len(v.lines) + 1, '$')
        for [style, spans] in items(v.spans)
            prop_add_list({bufnr: buf, type: 'Herd' .. style}, spans)
        endfor
    finally
        setbufvar(buf, '&modifiable', 0)
    endtry
    return v.rows
enddef
