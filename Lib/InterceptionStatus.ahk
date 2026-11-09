; 两个工具共用的设备状态。GetDeviceList 会通过当前 AHI 上下文重新查询驱动。
; 设备可用不代表游戏已接收到输入，因此界面只显示「就绪」。
class InterceptionStatus {
	__New(ahi, initError, keyboardId, mouseId, stopCallback) {
		this.ahi := ahi
		this.initError := initError
		this.keyboardId := keyboardId
		this.mouseId := mouseId
		this.stopCallback := stopCallback
		this.ready := false
		this.handles := Map()
		this.detail := ""
	}

	Attach(gui, y, width) {
		this.label := gui.Add("Text", Format("x15 y{} w{} h22 cGray", y, width - 92), "Interception：检测中…")
		gui.Add("Button", Format("x{} y{} w80 h25", width - 70, y - 3), "重新检测").OnEvent("Click", this.Check.Bind(this))
		this.info := gui.Add("Text", Format("x15 y{} w{} h38 cGray", y + 25, width))
		this.Check()
	}

	Check(*) {
		wasReady := this.ready
		this.ready := false
		state := "异常"
		color := "cC00000"
		try {
			if (this.initError != "" || !IsObject(this.ahi))
				throw Error(this.initError)
			devices := this.ahi.GetDeviceList()
			if !devices.Count {
				state := DriverInstalled() ? "已安装，未生效" : "未检测到驱动设备"
				throw Error("请运行「驱动安装」安装驱动并重启电脑；已安装时请先重启。")
			}
			for id, isMouse in Map(this.keyboardId, false, this.mouseId, true) {
				name := isMouse ? "鼠标" : "键盘"
				if (!id || !devices.Has(id) || devices[id].IsMouse != isMouse)
					throw Error(name "设备不可用，请连接设备后重启本工具。")
				if (this.handles.Has(id) && this.handles[id] != devices[id].Handle)
					throw Error(name "设备已变更，请重启本工具重新识别。")
				this.handles[id] := devices[id].Handle
			}
			this.ready := true
			state := "就绪（键盘 " this.keyboardId " / 鼠标 " this.mouseId "）"
			color := "c008000"
			this.detail := "设备可用；点「重新检测」刷新状态，游戏是否收到输入需实际确认。"
		} catch as e {
			this.detail := e.Message
		}
		this.label.SetFont(color)
		this.label.Value := "Interception：" state
		this.info.Value := this.detail
		if (wasReady && !this.ready) {
			this.stopCallback.Call()
			TrayTip(this.detail, "Interception 异常，已停止任务", "Icon!")
		}
		return this.ready
	}

	EnsureReady() {
		if this.Check()
			return true
		MsgBox(this.detail, "Interception 不可用", "Icon!")
		return false
	}
}
