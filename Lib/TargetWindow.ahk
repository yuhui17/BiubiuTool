; 按开始键时自动绑定当前前台窗口；之后只认这个窗口，避免误认同名窗口。
class TargetWindow {
	hwnd := 0
	pid := 0

	__New(stopCallback, statusCallback, isRunning) {
		this.stopCallback := stopCallback
		this.statusCallback := statusCallback
		this.isRunning := isRunning
	}

	Attach(gui, y, width) {
		this.owner := gui.Hwnd
		this.label := gui.Add("Text", Format("x15 y{} w{} h24 cGray", y + 4, width - 15), "未绑定窗口（切到游戏窗口后按开始键自动绑定）")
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
			this.label.Value := "未绑定窗口（切到游戏窗口后按开始键自动绑定）"
			this.statusCallback.Call("请先切换到游戏窗口，再按开始键")
			return false
		}
		this.hwnd := hwnd
		this.pid := pid
		this.label.SetFont("c008000")
		this.label.Value := "目标：" (title != "" ? title : "（无标题窗口）")
		return true
	}

	; 开始时调用: 绑定当前前台窗口 (若前台是本工具或桌面则失败)
	SelectActive() {
		return this.Select(WinExist("A"))
	}

	EnsureExists() {
		try {
			if (this.hwnd && WinExist(this.hwnd) && WinGetPID(this.hwnd) = this.pid)
				return true
		}
		this.stopCallback.Call()
		message := this.hwnd ? "目标窗口已关闭，切回游戏后请重新开始" : "请先切换到游戏窗口，再按开始键"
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
