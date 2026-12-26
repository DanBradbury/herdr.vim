vim9script

import autoload 'herdr/compose.vim' as Composer

# A glance at the selected session. The dashboard keeps focus, so its mappings
# keep working. A hidden terminal watches the session, because "hc read" returns
# text without colors. Watching never types into the session or resizes it.
const SETTLE = 40
const POLL = 2000
const FRAME = 60
const QUIET = 150
const LIMIT = 1.0
const FLAGS = ['bold', 'italic', 'underline', 'strike', 'reverse']
# Vim's default terminal palette, in the order of the 16 ANSI colors.
const ANSI = ['#000000', '#e00000', '#00e000', '#e0e000', '#0000e0', '#e000e0', '#00e0e0', '#e0e0e0',
    '#808080', '#ff4040', '#40ff40', '#ffff40', '#4040ff', '#ff40ff', '#40ffff', '#ffffff']

var popup: number = 0
var row: dict<any> = {}
# Each screen row is {text, spans}, with spans of [byte offset, length, type].
var screens: dict<list<dict<any>>> = {}
var styles: dict<string> = {}
var observer: dict<any> = {}
var watched: number = 0
var frame: number = -1
var pace: number = FRAME
var reading: dict<bool> = {}
var failure: string = ''
var offset: number = 0
var timer: number = -1
var width: number = 0
var height: number = 0
var Run: func
var Runner: func(): list<string>

export def IsOpen(): bool
    return popup > 0 && !empty(popup_getpos(popup))
enddef

# Columns left for the dashboard. Narrow windows stack the preview instead.
export def Columns(win: number): number
    var total: number = winwidth(win)
    return IsOpen() && total >= 96 ? max([48, min([60, total * 2 / 5])]) : total
enddef

def Plain(text: string): dict<any>
    return {text: text, spans: [], props: []}
enddef

# The nearest xterm color, for terminals without 'termguicolors'.
def Cterm(color: string): number
    var basic: number = index(ANSI, color)
    if basic >= 0
        return basic
    endif
    var rgb: list<number> = [1, 3, 5]->mapnew((_, n) => str2nr(color[n : n + 1], 16))
    if max(rgb) - min(rgb) < 10
        var gray: number = (rgb[0] - 3) / 10
        return gray < 0 ? 16 : gray > 23 ? 231 : 232 + gray
    endif
    var cube: list<number> = rgb->mapnew((_, n) => n < 48 ? 0 : n < 115 ? 1 : (n - 35) / 40)
    return 16 + 36 * cube[0] + 6 * cube[1] + cube[2]
enddef

# The text property type for a terminal cell, or '' for an unstyled one.
def Style(cell: dict<any>, base: list<string>): string
    var fg: string = cell.fg == base[0] ? '' : cell.fg
    var bg: string = cell.bg == base[1] ? '' : cell.bg
    var flags: list<string> = copy(FLAGS)->filter((_, flag) => term_getattr(cell.attr, flag) != 0)
    if empty(fg) && empty(bg) && empty(flags)
        return ''
    endif
    var name: string = 'HerdCell_' .. fg[1 :] .. '_' .. bg[1 :] .. '_' .. join(mapnew(flags, (_, flag) => flag[0]), '')
    if !has_key(styles, name)
        var attrs: string = empty(flags) ? 'NONE' : substitute(join(flags, ','), 'strike', 'strikethrough', '')
        var command: string = printf('highlight %s term=%s cterm=%s gui=%s', name, attrs, attrs, attrs)
        if !empty(fg)
            command ..= printf(' ctermfg=%d guifg=%s', Cterm(fg), fg)
        endif
        if !empty(bg)
            command ..= printf(' ctermbg=%d guibg=%s', Cterm(bg), bg)
        endif
        styles[name] = command
        execute command
        if empty(prop_type_get(name))
            prop_type_add(name, {highlight: name})
        endif
    endif
    return name
enddef

# A color scheme clears every highlight group, so define them again.
export def Colors(): void
    for definition in values(styles)
        execute definition
    endfor
enddef

# Read the rows that changed since the last frame. A working agent redraws a
# line or two many times a second, and a whole screen is slow to convert.
def Scrape(buf: number, rows: number, base: list<string>, cells: list<any>, screen: list<dict<any>>): bool
    var changed: bool = false
    var known: dict<string> = {}
    for n in range(1, rows)
        var line: list<dict<any>> = term_scrape(buf, n)
        if n <= len(cells) && cells[n - 1] == line
            continue
        endif
        changed = true
        var text: string = ''
        var spans: list<list<any>> = []
        var last: string = ''
        var style: string = ''
        var start: number = 0
        for cell in line
            var look: string = cell.fg .. cell.bg .. cell.attr
            if look != last
                last = look
                if !has_key(known, look)
                    known[look] = Style(cell, base)
                endif
                if known[look] != style
                    if !empty(style)
                        add(spans, [start, strlen(text) - start, style])
                    endif
                    style = known[look]
                    start = strlen(text)
                endif
            endif
            text ..= cell.chars ?? ' '
        endfor
        if !empty(style)
            add(spans, [start, strlen(text) - start, style])
        endif
        var item: dict<any> = {text: text, spans: spans}
        if n <= len(cells)
            cells[n - 1] = line
            screen[n - 1] = item
        else
            add(cells, line)
            add(screen, item)
        endif
    endfor
    return changed
enddef

# The popup line for part of a row, with its styles as text properties.
def Slice(source: dict<any>, start: number, text: string): dict<any>
    var props: list<dict<any>> = []
    var end: number = start + strlen(text)
    for [from, size, type] in source.spans
        var first: number = max([from, start])
        var last: number = min([from + size, end])
        if first < last
            add(props, {col: first - start + 1, length: last - first, type: type})
        endif
    endfor
    return {text: text, props: props}
enddef

def Wrap(source: list<dict<any>>): list<dict<any>>
    var body: list<dict<any>> = []
    for raw in source
        if get(raw, 'width', 0) == width
            body += raw.wrapped
            continue
        endif
        var result: list<dict<any>> = []
        var line: string = substitute(raw.text, '\s\+$', '', '')
        var trimmed: number = strlen(line)
        var start: number = 0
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
            add(result, Slice(raw, start, part))
            start += strlen(part)
            line = rule ? '' : strpart(line, strlen(part))
        endwhile
        if !rule || !empty(line)
            var item: dict<any> = Slice(raw, start, line)
            # Keep the blank end of a colored bar, up to the edge of the preview.
            for [from, size, type] in raw.spans
                var room: number = min([width - strdisplaywidth(line), from + size - trimmed])
                if from <= trimmed && room > 0 && type !~ '^HerdCell_\x*__[^ur]*$'
                    add(item.props, {col: strlen(line) + 1, length: room, type: type})
                    item.text ..= repeat(' ', room)
                    break
                endif
            endfor
            add(result, item)
        endif
        raw.width = width
        raw.wrapped = result
        body += result
    endfor
    while !empty(body) && empty(body[-1].text)
        remove(body, -1)
    endwhile
    return body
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
    var body: list<dict<any>>
    if empty(address)
        body = [Plain('Select a session to preview.')]
    elseif !empty(failure)
        body = Wrap([Plain('Error: ' .. failure)])
    elseif has_key(screens, address)
        body = Wrap(screens[address])
        if empty(body)
            body = [Plain('The screen is empty.')]
        endif
    else
        body = [Plain('Loading' .. Composer.Glyph('more'))]
    endif
    # Stay at the newest output unless the user scrolls up.
    offset = max([0, min([offset, len(body) - room])])
    var last: number = len(body) - offset
    var lines: list<dict<any>> = body[max([0, last - room]) : last - 1]
    for text in repeat([''], room - len(lines)) + ['', Footer()]
        add(lines, {text: text})
    endfor
    popup_settext(popup, lines)
    win_execute(popup, ':match HerdKey /\%' .. len(lines) .. 'l\[\a\+\]/')
enddef

def Schedule(delay: number): void
    timer_stop(timer)
    timer = timer_start(delay, (_) => Read())
enddef

def Live(): bool
    return get(g:, 'herdr_refresh_interval', 5000) > 0
enddef

# Stop watching. The session itself keeps running.
def Release(): void
    timer_stop(frame)
    frame = -1
    if empty(observer)
        return
    endif
    var buf: number = observer.buf
    observer = {}
    job_stop(term_getjob(buf))
    # Buffers cannot always be wiped from the event that closed the preview.
    timer_start(0, (_) => {
        if bufexists(buf)
            execute 'silent! bwipeout! ' .. buf
        endif
    })
enddef

def Capture(): void
    frame = -1
    if empty(observer) || !IsOpen()
        return
    endif
    var address: string = observer.address
    var began: list<any> = reltime()
    var changed: bool = Scrape(observer.buf, observer.size[0], observer.base, observer.cells, observer.screen)
    screens[address] = observer.screen
    if !Live()
        Release()
    endif
    if changed || !empty(failure)
        failure = ''
        Paint()
    endif
    # Leave Vim most of its time for typing, however large the screen is.
    pace = max([FRAME, float2nr(reltimefloat(reltime(began)) * 4000)])
enddef

# Output arrives in bursts. Draw at most once per frame. A single snapshot waits
# for the first burst to end, but not forever, since some sessions never pause.
def Changed(id: number): void
    if get(observer, 'id', 0) != id
        return
    endif
    if !Live() && frame >= 0 && reltimefloat(reltime(observer.started)) < LIMIT
        timer_stop(frame)
        frame = -1
    endif
    if frame < 0
        frame = timer_start(Live() ? pace : QUIET, (_) => Capture())
    endif
enddef

def Ended(id: number, code: number): void
    if get(observer, 'id', 0) != id
        return
    endif
    var text: string = range(1, observer.size[0])->mapnew((_, n) => trim(term_getline(observer.buf, n)))
        ->filter((_, line) => !empty(line))->join(' ')
    Release()
    if code != 0
        failure = text ?? 'hc exited ' .. code
        Paint()
    endif
enddef

def Observe(address: string, size: list<number>): void
    Release()
    # Unusual defaults tell unstyled cells from those the program colored.
    highlight HerdScreen ctermfg=255 ctermbg=232 guifg=#fefdfc guibg=#010203
    if &background == 'light'
        highlight HerdScreen ctermfg=232 ctermbg=255 guifg=#010203 guibg=#fefdfc
    endif
    watched += 1
    var id: number = watched
    var buf: number = 0
    try
        noautocmd buf = term_start(Runner() + ['attach', '--observe', address], {
            hidden: true, term_rows: size[0], term_cols: size[1], term_highlight: 'HerdScreen',
            term_kill: 'term', term_name: 'Herdr-preview-' .. id,
            callback: (_, _) => Changed(id), exit_cb: (_, code) => Ended(id, code),
        })
    catch
        failure = v:exception
    endtry
    if buf <= 0
        failure = failure ?? 'could not watch ' .. address
        Paint()
        return
    endif
    setbufvar(buf, '&buflisted', false)
    # Nothing is drawn yet, so any cell shows the defaults Vim chose.
    var blank: dict<any> = get(term_scrape(buf, 1), 0, {fg: '', bg: ''})
    var base: list<string> = [blank.fg, blank.bg]
    observer = {id: id, buf: buf, address: address, size: size, base: base,
        cells: [], screen: [], started: reltime()}
enddef

def Loaded(address: string, code: number, out: string, err: string): void
    remove(reading, address)
    if !IsOpen() || get(row, 'address', '') != address
        return
    endif
    var data: dict<any> = {}
    var problem: string = ''
    if code != 0
        problem = err ?? out ?? 'hc exited ' .. code
    else
        try
            data = json_decode(out)
        catch
            problem = 'hc returned an invalid reply'
        endtry
        if empty(problem) && get(data, 'state', 'live') != 'live'
            problem = 'This session has ended.'
        endif
    endif
    if !empty(problem)
        Release()
        failure = problem
        Paint()
    else
        # A smaller terminal would garble the screen, so match the session.
        var size: list<number> = [max([1, get(data, 'rows', 120)]), max([1, get(data, 'cols', 200)])]
        if empty(observer) || observer.address != address || observer.size != size
            Observe(address, size)
        endif
    endif
    # Check for a new size or a lost connection. Output itself is streamed.
    if Live()
        Schedule(POLL)
    endif
enddef

export def Read(): void
    var address: string = get(row, 'address', '')
    if !IsOpen() || empty(address) || has_key(reading, address)
        return
    endif
    reading[address] = true
    Run(['get', '--json', address], (c, o, e) => Loaded(address, c, o, e))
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
        Release()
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

export def Open(Job: func, Command: func(): list<string>, Closed: func): void
    Run = Job
    Runner = Command
    Colors()
    row = {}
    popup = popup_create('', {
        border: [], borderchars: Composer.Glyph('border'), borderhighlight: ['HerdRule'],
        highlight: 'Normal', padding: [0, 1, 0, 1], wrap: false, scrollbar: false,
        # Stay below the composer, so a prompt can be written while watching.
        zindex: 40, pos: 'topleft', fixed: true, filter: Handle, filtermode: 'n',
        callback: (_, _) => {
            timer_stop(timer)
            Release()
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
