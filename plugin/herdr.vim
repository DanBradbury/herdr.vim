vim9script

if exists('g:loaded_herdr')
    finish
endif
g:loaded_herdr = true
import autoload 'herdr.vim' as Herd
command! Herdr Herd.Open()
command! HerdrDispatch Herd.Dispatch()
command! HerdrRefresh Herd.Refresh()
