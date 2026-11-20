#Requires AutoHotkey v2.0
#SingleInstance Off
#Include ..\Lib\TargetWindow.ahk

; 用真实测试窗口验证焦点切换、关闭、同名窗口及进程身份，不发送键鼠输入。
stops := 0
running := false
message := ""
previousWindow := WinExist("A")
owner := Gui()
first := Gui(, "Biubiu target test")
second := Gui(, "Biubiu target test")
try {
	target := TargetWindow(StopTask, SetStatus, () => running)
	target.Attach(owner, 10, 400, (*) => 0)
	Assert(!target.EnsureExists() && stops = 1, "未选取时阻止任务")
	Assert(!target.Select(owner.Hwnd), "不能选取工具本身")
	Assert(!target.Select(0), "不能选取无效窗口")
	first.Show("Hide w100 h100")
	second.Show("Hide w100 h100")
	DetectHiddenWindows true
	Assert(target.Select(first.Hwnd), "选取指定窗口")
	Assert(target.EnsureExists(), "指定窗口存在时允许任务")
	WinSetTitle("Biubiu renamed target", first.Hwnd)
	Assert(target.EnsureExists(), "标题变化仍绑定原窗口")
	first.Show("w120 h80")
	WinActivate(first.Hwnd)
	Assert(WinWaitActive(first.Hwnd, , 2), "激活目标测试窗口")
	running := true
	Assert(target.EnsureActive() && running, "目标窗口在前台时允许任务")
	second.Show("w120 h80")
	WinActivate(second.Hwnd)
	Assert(WinWaitActive(second.Hwnd, , 2), "切到另一个测试窗口")
	WaitForStop()
	Assert(!running, "失焦事件直接停止，不必等待下一次发送输入")
	Assert(!target.EnsureActive() && !running, "切到其他窗口会停止任务")
	Assert(InStr(message, "未激活"), "提示失焦停止原因")
	WinActivate(first.Hwnd)
	Assert(WinWaitActive(first.Hwnd, , 2), "切回目标测试窗口")
	Assert(target.EnsureActive() && !running, "切回目标窗口不自动恢复任务")
	running := true
	Assert(target.EnsureActive() && running, "切回后可以手动重新开始")
	WinActivate(second.Hwnd)
	WinActivate(first.Hwnd)
	Assert(WinWaitActive(first.Hwnd, , 2), "快速切走再切回")
	WaitForStop()
	Assert(!running, "两次操作之间快速切走再切回也不会自动继续")
	running := true
	first.Minimize()
	Assert(WinWaitNotActive(first.Hwnd, , 2), "最小化目标测试窗口")
	Assert(!target.EnsureActive() && !running, "最小化目标窗口会停止任务")
	target.picking := true
	Assert(!target.EnsureExists(), "选取过程中禁止任务")
	target.picking := false
	target.pid += 1
	Assert(!target.EnsureExists(), "不能使用不同进程的窗口句柄")
	Assert(target.Select(first.Hwnd), "可以重新选取")
	WinSetTitle("Biubiu target test", first.Hwnd)
	first.Destroy()
	Assert(!target.EnsureExists(), "关闭后阻止任务，不匹配其他同名窗口")
	Assert(InStr(target.label.Value, "已关闭"), "显示窗口关闭状态")
	Assert(target.Select(second.Hwnd) && target.EnsureExists(), "手动重新选取后允许开始")
	Assert(!target.Select(0) && !target.EnsureExists(), "选取失败后清除旧目标")
	FileAppend("Target window tests passed.`n", "*", "UTF-8")
} catch as e {
	FileAppend("FAIL: " e.Message " (line " e.Line ")`n", "*", "UTF-8")
	ExitApp(1)
} finally {
	try first.Destroy()
	second.Destroy()
	owner.Destroy()
	if (previousWindow && WinExist(previousWindow))
		try WinActivate(previousWindow)
}
ExitApp(0)

Assert(condition, description) {
	if !condition
		throw Error(description)
}

WaitForStop() {
	deadline := A_TickCount + 2000
	while (running && A_TickCount < deadline)
		Sleep 10
}

StopTask() {
	global stops
	global running := false
	stops++
}

SetStatus(text) {
	global message := text
}
