#Requires AutoHotkey v2.0
#SingleInstance Off
#Include ..\Lib\InterceptionStatus.ahk

; 无需驱动或真实输入：验证异常会停任务、不会重复通知，也不会自动恢复任务。
installed := false
stops := 0
notices := 0
try {
	ahi := FakeAHI()
	status := MakeStatus(ahi)
	Assert(status.Check(), "初始设备就绪")
	Assert(InStr(status.label.Value, "就绪"), "显示就绪")
	Assert(stops = 0, "正常检查不停止任务")
	ahi.devices.Delete(11)
	Assert(!status.Check(), "鼠标断开不能继续运行")
	Assert(stops = 1 && notices = 1, "断开停止任务并通知一次")
	status.Check()
	Assert(stops = 1 && notices = 1, "持续异常不重复通知")
	ahi.devices[11] := {IsMouse: true, Handle: "mouse-a"}
	Assert(status.Check(), "原设备恢复可重新开始")
	Assert(stops = 1, "恢复只更新状态")
	ahi.devices[11].Handle := "mouse-b"
	Assert(!status.Check(), "同一编号更换设备需要重启")
	Assert(InStr(status.detail, "变更"), "提示设备变更")
	Assert(!status.Check(), "重新检测不能忽略设备变更")
	ahi.devices := Map()
	Assert(!status.Check(), "无驱动设备不能运行")
	Assert(InStr(status.label.Value, "未检测到"), "未安装状态")
	installed := true
	status.Check()
	Assert(InStr(status.label.Value, "未生效"), "已安装不等于生效")
	ahi.fail := true
	Assert(!status.Check() && InStr(status.detail, "查询失败"), "设备查询异常可见")
	status := MakeStatus(0, "DLL 加载失败")
	Assert(!status.Check() && status.detail = "DLL 加载失败", "初始化失败仍能显示状态")
	; 实际创建隐藏窗口，验证字体、控件初始化；不显示界面。
	testGui := Gui()
	status := InterceptionStatus(FakeAHI(), "", 1, 11, StopTask)
	status.Attach(testGui, 10, 390)
	Assert(status.ready && InStr(status.label.Value, "就绪"), "界面状态初始化")
	testGui.Destroy()
	FileAppend("Interception status tests passed.`n", "*", "UTF-8")
} catch as e {
	FileAppend("FAIL: " e.Message " (line " e.Line ")`n", "*", "UTF-8")
	ExitApp(1)
}
ExitApp(0)

MakeStatus(ahi, initError := "") {
	status := InterceptionStatus(ahi, initError, 1, 11, StopTask)
	status.label := FakeControl()
	status.info := FakeControl()
	return status
}

Assert(condition, message) {
	if !condition
		throw Error(message)
}

StopTask() {
	global stops
	stops++
}

DriverInstalled() => installed

; 替代系统通知，不弹窗、不发送键鼠输入。
TrayTip(*) {
	global notices
	notices++
}

class FakeControl {
	Value := ""
	SetFont(*) {
	}
}

class FakeAHI {
	devices := Map(1, {IsMouse: false, Handle: "keyboard-a"}, 11, {IsMouse: true, Handle: "mouse-a"})
	fail := false
	GetDeviceList() {
		if this.fail
			throw Error("设备查询失败")
		return this.devices
	}
}
