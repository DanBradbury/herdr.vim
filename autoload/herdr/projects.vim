vim9script

# Enumerate one level only. Remote roots are data, never shell expressions.
const ROOTS = ['Documents/GitHub', 'Documents/Github', 'Projects', 'projects', 'src', 'code']
const UNIX = 'for root do case "$root" in /*) ;; *) root="$HOME/$root";; esac; '
    .. 'if [ -d "$root" ]; then if [ -n "$prev" ] && [ "$prev" -ef "$root" ]; then continue; fi; '
    .. 'prev=$root; for d in "$root"/*; do if [ -d "$d" ]; then printf "%s\n" "$d"; fi; done; fi; done'
const WINDOWS = '[Console]::OutputEncoding = [Text.Encoding]::UTF8; '
    .. 'foreach ($root in $env:HERDR_PROJECT_ROOTS.Split([char]10)) { '
    .. '$dir = if ([IO.Path]::IsPathRooted($root)) { $root } else { Join-Path $HOME $root }; '
    .. 'if (Test-Path -LiteralPath $dir -PathType Container) { '
    .. 'Get-ChildItem -LiteralPath $dir -Directory | ForEach-Object { $_.FullName } } }; exit 0'

def Local(roots: list<string>): list<string>
    var paths: list<string> = []
    for root in roots
        var dir: string = root =~ '^\%([A-Za-z]:\|[/\\]\)' ? root : expand('~') .. '/' .. root
        if isdirectory(dir)
            for name in readdir(dir)
                var path: string = dir .. '/' .. name
                if name !~ '^\.' && isdirectory(path)
                    add(paths, has('win32') ? substitute(simplify(path), '/', '\\', 'g') : simplify(path))
                endif
            endfor
        endif
    endfor
    return paths
enddef

def Remote(target: string, roots: list<string>, windows: bool, retry: bool, Run: func, Done: func): void
    var args: list<string> = ['exec', '--on', target, '--timeout', '8']
    if windows
        extend(args, ['--env', 'HERDR_PROJECT_ROOTS=' .. join(roots, "\n"), '--', 'powershell.exe', '-NoProfile', '-NonInteractive', '-Command', WINDOWS])
    else
        extend(args, ['--', 'sh', '-c', UNIX, 'herdr-projects'] + roots)
    endif
    Run(args, (code, out, err) => {
        if code != 0 && retry
            Remote(target, roots, !windows, false, Run, Done)
        else
            Done(code == 0 ? split(out, '\r\?\n') : [], code == 0)
        endif
    })
enddef

export def ListDirs(target: string, known: list<string>, Run: func, Done: func): void
    var roots: list<string> = get(get(g:, 'herdr_project_roots', {}), target == '' ? 'local' : target, ROOTS)
    if empty(roots)
        Done([], true)
    elseif empty(target)
        try
            var paths: list<string> = Local(roots)
            Done(paths, true)
        catch /^Vim\%((\a\+)\)\=:E484/
            Done([], false)
        endtry
    else
        var sample: string = get(known, 0, '')
        Remote(target, roots, sample =~ '^\a:[/\\]', empty(sample), Run, Done)
    endif
enddef

export def Unique(paths: list<string>): list<string>
    var seen: dict<bool> = {}
    var result: list<string> = []
    for path in paths
        var key: string = path =~ '^\a:[/\\]' ? tolower(substitute(path, '\\', '/', 'g')) : path
        if !empty(path) && !has_key(seen, key)
            add(result, path)
            seen[key] = true
        endif
    endfor
    return result
enddef

export def Matches(paths: list<string>, query: string): list<string>
    if empty(query)
        return paths
    endif
    if query =~ '^\%(\a:[/\\]\|[/\\]\)'
        return [query]
    endif
    var items: list<dict<string>> = mapnew(paths, (_, p) => ({path: p, name: matchstr(p, '[^/\\]*$')}))
    var results: list<any> = matchfuzzy(items, query, {key: 'name'})
    return mapnew(results, (_, item) => item.path)
enddef
