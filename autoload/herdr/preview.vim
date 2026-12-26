vim9script

import autoload 'herdr/compose.vim' as Composer

# A glance at the selected session. The dashboard keeps focus, so its mappings
# keep working. Only the live screen is read, since history can take seconds.
const SETTLE = 40
const POLL = 1000

var popup: number = 0
var row: dict<any> = {}
var screens: dict<list<string>> = {}
var reading: dict<bool> = {}
var failure: string = ''
var offset: number = 0
var timer: number = -1
var width: number = 0
var height: number = 0
var Run: func

export def IsOpen(): bool
    return popup > 0 && !empty(popup_getpos(popup))
enddef

# Columns left for the dashboard. Narrow windows stack the preview instead.
export def Columns(win: number): number
    var total: number = winwidth(win)
    return IsOpen() && total >= 96 ? max([48, min([60, total * 2 / 5])]) : total
enddef

def Wrap(lines: list<string>): list<string>
    var result: list<string> = []
    for raw in lines
        var line: string = substitute(substitute(raw, '\t', '    ', 'g'), '[[:cntrl:]]', '', 'g')
        line = substitute(line, '\s\+$', '', '')
        # Terminal rules are as wide as the original screen. Clip, don't wrap.
        var rule: bool = line =~ '\([─━═_=-]\)\1\{9,}$'
        while strdisplaywidth(line) > width
            var n: number = width
            while n > 1 && strdisplaywidth(strcharpart(line, 0, n)) > width
                n -= 1
            endwhile
            var part: string = strcharpart(line, 0, n)
            # Break at a space unless that would waste most of the line.
            var space: number = rule ? -1 : strridx(part, ' ')
            if space > strlen(part) / 2
                part = strpart(part, 0, space + 1)
            endif
            add(result, part)
            line = rule ? '' : strpart(line, strlen(part))
        endwhile
        if !rule || !empty(line)
            add(result, line)
        endif
    endfor
    while !empty(result) && empty(result[-1])
        remove(result, -1)
    endwhile
    return result
enddef

def Footer(): string
    var status: string = get(row, 'status', '')
    var keys: list<string> = []
    if has_key(row, 'address')
        add(keys, '[a] Attach')
        if index(['idle', 'done'], status) >= 0
            add(keys, '[p] Prompt')
        endif
        if !empty(status)
            add(keys, '[i] Interrupt')
        endif
        if get(row, 'review', false)
            add(keys, '[x] Dismiss')
        endif
        add(keys, '[Enter] Output')
    endif
    add(keys, '[Space] Close')
    var line: string = keys[0]
    for key in keys[1 :]
        if strlen(line) + strlen(key) + 3 <= width
            line ..= '   ' .. key
        endif
    endfor
    return line
enddef

def Paint(): void
    if !IsOpen()
        return
    endif
    var address: string = get(row, 'address', '')
    var room: number = height - 2
    var body: list<string>
    if empty(address)
        body = ['Select a session to preview.']
    elseif !empty(failure)
        body = Wrap(['Error: ' .. failure])
    elseif has_key(screens, address)
        body = Wrap(screens[address])
        if empty(body)
            body = ['The screen is empty.']
        endif
    else
        body = ['Loading' .. Composer.Glyph('more')]
    endif
    # Stay at the newest output unless the user scrolls up.
    offset = max([0, min([offset, len(body) - room])])
    var last: number = len(body) - offset
    var lines: list<string> = body[max([0, last - room]) : last - 1]
    lines += repeat([''], room - len(lines)) + ['', Footer()]
    popup_settext(popup, lines)
    win_execute(popup, ':match HerdKey /\%' .. len(lines) .. 'l\[\a\+\]/')
enddef

def Schedule(delay: number): void
    timer_stop(timer)
    timer = timer_start(delay, (_) => Read())
enddef

def Loaded(address: string, code: number, out: string, err: string): void
    remove(reading, address)
    var current: bool = IsOpen() && get(row, 'address', '') == address
    if code == 0
        var lines: list<string> = split(out, "\n", true)
        var changed: bool = !has_key(screens, address) || screens[address] != lines
        screens[address] = lines
        if current && (changed || !empty(failure))
            failure = ''
            Paint()
        endif
    elseif current
        failure = err ?? out ?? 'hc exited ' .. code
        Paint()
    endif
    # Poll from the last reply so that slow machines never build up a queue.
    if current && get(g:, 'herdr_refresh_interval', 5000) > 0
        Schedule(POLL)
    endif
enddef

export def Read(): void
    var address: string = get(row, 'address', '')
    if !IsOpen() || empty(address) || has_key(reading, address)
        return
    endif
    reading[address] = true
    Run(['read', address], (c, o, e) => Loaded(address, c, o, e))
enddef

def Scroll(step: number): void
    offset += step
    Paint()
enddef

# Dashboard mappings run before this filter. Only take keys it does not map.
def Handle(id: number, key: string): bool
    if key == "\<Esc>"
        popup_close(id)
    elseif key == "\<C-U>"
        Scroll(height / 2)
    elseif key == "\<C-D>"
        Scroll(-height / 2)
    elseif key == "\<ScrollWheelUp>" && getmousepos().winid == id
        Scroll(3)
    elseif key == "\<ScrollWheelDown>" && getmousepos().winid == id
        Scroll(-3)
    else
        return false
    endif
    return true
enddef

# Follow the selection and the window size. Called after every cursor move.
export def Sync(win: number, selected: dict<any>): void
    if !IsOpen()
        return
    endif
    var origin: list<number> = win_screenpos(win)
    var top: number = origin[0]
    var left: number = origin[1]
    var total: number = winwidth(win)
    var side: number = Columns(win)
    var rows: number = winheight(win)
    if side == total
        # Use the bottom half, or the top half when the selection is down there.
        var tall: number = rows
        rows = max([6, rows / 2])
        if screenpos(win, getcurpos(win)[1], 1).row < top + tall - rows
            top += tall - rows
        endif
    else
        left += side
        total -= side
    endif
    width = max([1, total - 4])
    height = max([3, rows - 2])
    if get(selected, 'key', '') != get(row, 'key', '')
        offset = 0
        failure = ''
        # Holding j or k should not start a process for every row it passes.
        Schedule(SETTLE)
    endif
    row = selected
    var title: string = 'No session selected'
    if has_key(row, 'address')
        var app: string = matchstr(get(row, 'agent', '') ?? 'shell', '[^/\\]*$')
        title = join([app, row.address, get(row, 'status', '') ?? 'shell'], '   ')
    endif
    popup_setoptions(popup, {
        line: top, col: left, title: ' ' .. strcharpart(title, 0, max([1, width - 2])) .. ' ',
        minwidth: width, maxwidth: width, minheight: height, maxheight: height,
    })
    Paint()
enddef

export def Close(): void
    if IsOpen()
        popup_close(popup)
    endif
enddef

export def Open(Runner: func, Closed: func): void
    Run = Runner
    row = {}
    popup = popup_create('', {
        border: [], borderchars: Composer.Glyph('border'), borderhighlight: ['HerdRule'],
        highlight: 'Normal', padding: [0, 1, 0, 1], wrap: false, scrollbar: false,
        # Stay below the composer, so a prompt can be written while watching.
        zindex: 40, pos: 'topleft', fixed: true, filter: Handle, filtermode: 'n',
        callback: (_, _) => {
            timer_stop(timer)
            popup = 0
            Closed()
        },
    })
enddef

export def Forget(): void
    Close()
    screens = {}
enddef

defcompile
