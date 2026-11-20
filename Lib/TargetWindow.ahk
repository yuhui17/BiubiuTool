; 只绑定本次选中的窗口；关闭后必须重新选取，避免误认同名窗口。
class TargetWindow {
	hwnd := 0
	pid := 0
	picking := false

	__New(stopCallback, statusCallback, isRunning) {
		this.stopCallback := stopCallback
		this.statusCallback := statusCallback
		this.isRunning := isRunning
	}

	Attach(gui, y, width, pickCallback) {
		this.owner := gui.Hwnd
		gui.Add("Button", Format("x15 y{} w85 h27", y), "选取窗口").OnEvent("Click", pickCallback)
		this.label := gui.Add("Text", Format("x110 y{} w{} h24 cGray", y + 4, width - 110), "未选取窗口（不执行操作）")
		; 监听前台切换，防止两次动作之间切走又切回而漏掉停止。
		this.foregroundCallback := CallbackCreate(this.ForegroundChanged.Bind(this), , 7)
		this.foregroundHook := DllCall("SetWinEventHook", "UInt", 3, "UInt", 3, "Ptr", 0
			, "Ptr", this.foregroundCallback, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
		if !this.foregroundHook {
			errorCode := A_LastError
			CallbackFree(this.foregroundCallback)
			throw OSError(errorCode)
		}
		OnExit(this.Dispose.Bind(this))
	}

	Select(hwnd) {
		try {
			if (!hwnd || hwnd = this.owner || WinGetClass(hwnd) ~= "^(Progman|WorkerW|Shell_TrayWnd)$")
				throw Error("请选择游戏或其他目标窗口")
			pid := WinGetPID(hwnd)
			title := WinGetTitle(hwnd)
		} catch {
			this.hwnd := 0
			this.pid := 0
			this.label.SetFont("cC00000")
			this.label.Value := "未选取窗口（不执行操作）"
			this.statusCallback.Call("选取失败，请重新选取目标窗口")
			return false
		}
		this.hwnd := hwnd
		this.pid := pid
		this.label.SetFont("c008000")
		this.label.Value := "目标：" (title != "" ? title : "（无标题窗口）")
		this.statusCallback.Call("已选取目标窗口")
		return true
	}

	EnsureExists() {
		if this.picking
			return false
		try {
			if (this.hwnd && WinExist(this.hwnd) && WinGetPID(this.hwnd) = this.pid)
				return true
		}
		this.stopCallback.Call()
		message := this.hwnd ? "目标窗口已关闭，请重新选取" : "请先选取目标窗口"
		this.label.SetFont("cC00000")
		this.label.Value := message "（不执行操作）"
		this.statusCallback.Call(message)
		return false
	}

	EnsureActive() {
		if !this.EnsureExists()
			return false
		if WinActive(this.hwnd)
			return true
		this.StopInactive()
		return false
	}

	ForegroundChanged(hook, event, hwnd, *) {
		if (this.isRunning.Call() && hwnd != this.hwnd)
			this.StopInactive()
	}

	StopInactive() {
		this.stopCallback.Call()
		this.statusCallback.Call("目标窗口未激活，任务已停止；切回后请手动开始")
	}

	Dispose(*) {
		DllCall("UnhookWinEvent", "Ptr", this.foregroundHook)
		CallbackFree(this.foregroundCallback)
	}
}
