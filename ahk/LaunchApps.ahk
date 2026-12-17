#Requires AutoHotkey v2.0

; This script's process runs elevated on this machine, and anything started with
; Run() inherits that elevation. ShellRun() asks the (non-elevated) Explorer
; desktop to launch the program instead, so it starts with normal user rights.

; --- Launch Windows Terminal with Win + T ---
#t::
{
    try
        ShellRun("wt.exe")
    catch
        MsgBox("Couldn't launch Windows Terminal. Make sure it's installed.")
}

; --- Launch Chrome with Win + B ---
#b::
{
    try
        ShellRun("C:\Program Files\Google\Chrome\Application\chrome.exe")
    catch
        MsgBox("Couldn't launch Chrome. Make sure it's installed.")
}

; ShellRun(file [, args, dir, verb, show]) - from the AutoHotkey v2 docs (Run, example "ShellRun").
; Runs a program through Explorer's desktop shell view, so it inherits Explorer's token.
ShellRun(prms*)
{
    shellWindows := ComObject("Shell.Application").Windows
    desktop := shellWindows.FindWindowSW(0, 0, 8, 0, 1) ; SWC_DESKTOP, SWFO_NEEDDISPATCH

    ; IShellBrowser via IServiceProvider::QueryService(SID_STopLevelBrowser)
    tlb := ComObjQuery(desktop, "{4C96BE40-915C-11CF-99D3-00AA004AE837}", "{000214E2-0000-0000-C000-000000000046}")

    ; IShellBrowser::QueryActiveShellView -> IShellView
    ComCall(15, tlb, "ptr*", sv := ComValue(13, 0))

    ; IShellView::GetItemObject(SVGIO_BACKGROUND, IID_IDispatch) -> IShellFolderViewDual
    IID_IDispatch := Buffer(16)
    NumPut("int64", 0x20400, "int64", 0x46000000000000C0, IID_IDispatch)
    ComCall(15, sv, "uint", 0, "ptr", IID_IDispatch, "ptr*", sfvd := ComValue(9, 0))

    ; IShellDispatch2::ShellExecute runs in Explorer's process
    shell := sfvd.Application
    shell.ShellExecute(prms*)
}
