vim9script

export def Git(target: string, cwd: string): list<string>
    var args: list<string> = ['exec', '--cwd', cwd, '--timeout', '120']
    if !empty(target)
        extend(args, ['--on', target])
    endif
    return args + ['--', 'git']
enddef

# One record per launch survives quitting Vim and avoids sharing a writable
# index between Vim instances. Never infer ownership from a folder name alone.
def StateDir(): string
    return get(g:, 'herdr_worktree_state_dir', expand('~/.vim/herdr/worktrees'))
enddef

export def Track(token: string, repo: string, target: string, address: string, Message: func): void
    var dir: string = StateDir()
    if empty(dir)
        return
    endif
    try
        mkdir(dir, 'p', 0o700)
        var record: dict<string> = {repo: repo, target: target, address: address}
        writefile([json_encode(record)], dir .. '/' .. token)
    catch
        Message('Cannot record worktree for cleanup: ' .. v:exception)
    endtry
enddef

# Skip in-flight checks and defer Git failures until the next Vim session.
var checking: dict<bool> = {}

export def Pending(): list<string>
    var dir: string = StateDir()
    if empty(dir) || !isdirectory(dir)
        return []
    endif
    var pending: list<string>
    try
        pending = readdir(dir, (name) => name =~# '^\d\{8}-\d\{6}-\x\{6}$' && !has_key(checking, name))
    catch /^Vim\%((\a\+)\)\=:E484/
        return []
    endtry
    return pending
enddef

def Normalize(path: string): string
    return path =~ '^\a:[/\\]' ? tolower(substitute(path, '\\', '/', 'g')) : path
enddef

def InUse(tree: dict<string>, root: string, terminals: list<any>): bool
    var prefix: string = empty(tree.target) ? '' : tree.target .. '/'
    var path: string = Normalize(root) .. '/'
    for t in terminals
        if t.address ==# tree.address
            return true
        endif
        var host: string = matchstr(t.address, '^.*/')
        if host ==# prefix && stridx(Normalize(get(t, 'cwd', '')) .. '/', path) == 0
            return true
        endif
    endfor
    return false
enddef

def Remove(tree: dict<string>, token: string, root: string, file: string, Run: func, Message: func): void
    var git: list<string> = Git(tree.target, tree.repo)
    # Git can silently remove ignored files. Require a clean status including
    # those files, and the original branch, before asking Git to remove it.
    var status: list<string> = ['-C', root, 'status', '--porcelain=v2', '--branch',
        '--ignored', '--untracked-files=normal', '--ignore-submodules=none']
    checking[token] = true
    Run(git + status, (code, out, err) => {
        var lines: list<string> = split(out, '\r\?\n')
        if code != 0
            Message('Cannot check worktree ' .. root .. '  ' .. err)
        elseif index(lines, '# branch.head herdr/' .. token) < 0 || match(lines, '^[^#]') >= 0
            Message('Worktree kept (files or branch changed): ' .. root)
            delete(file)
            remove(checking, token)
        else
            Run(git + ['worktree', 'remove', '--', root], (rc, output, errors) => {
                if rc == 0
                    delete(file)
                    remove(checking, token)
                    Message('Removed worktree ' .. root .. '  Branch kept: herdr/' .. token)
                else
                    Message('Worktree kept: ' .. root .. '  ' .. (errors ?? output))
                endif
            })
        endif
    })
enddef

export def Cleanup(pending: list<string>, machines: list<any>, terminals: list<any>, Run: func, Message: func): void
    for token in pending
        var file: string = StateDir() .. '/' .. token
        if !filereadable(file)
            continue
        endif
        try
            var tree: dict<string> = json_decode(readfile(file)[0])
            var root: string = tree.repo .. '-herdr-' .. token
            if !empty(tree.repo) && !empty(tree.address)
                    && indexof(machines, (_, m) => m.name ==# tree.target && m.state ==# 'connected') >= 0
                    && !InUse(tree, root, terminals)
                Remove(tree, token, root, file, Run, Message)
            endif
        catch
            Message('Cannot check ' .. file .. '  ' .. v:exception)
        endtry
    endfor
enddef

defcompile
