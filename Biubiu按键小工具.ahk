/*
Biubiu按键小工具 (基于 AutoHotInterception)
- 每一行是一个独立的按键/鼠标点击, 按自己的间隔循环触发
- 勾选 "浮动间隔" 后, 每次间隔会额外随机加 0~浮动 ms
- 鼠标行 X/Y 留空 = 在当前位置点击; 点 "取点" 后把鼠标移到目标按 F9 记录坐标
- 自动贩卖 (另一个分页): 依次点 ITEM 1 / ITEM 2 页面, 逐格检查第 1~64 格,
  空格子跳过, 有东西就右键, 等格子变成空格子再换下一格;
  确认框用 Enter 处理: 贩卖运行期间每隔 N 毫秒 (界面可设) 自动按一次 Enter, 直到结束
- 自动药水 (第三个分页): 血条 / 蓝条上指定位置变成空血颜色 (POTION_COLOR) 就按吃红 / 吃蓝的按键;
  只用键盘, 可以和连点 / 贩卖同时运行
- 自动接受组队 (第四个分页): 在目标窗口里找「OK」按钮, 上方还有组队关键字 (例如 XP) 才点 OK;
  可以和连点 / 贩卖 / 药水同时运行, 鼠标动作会错开
- F7 开始连点 / F12 开始贩卖 / F10 开关药水 / F11 开关组队 / F8 全部停止 (可修改)
- 所有输入都通过 Interception 驱动发送 (模拟硬件输入)
*/
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent

; 编译成 exe 时的设置 (Ahk2Exe)
;@Ahk2Exe-SetMainIcon icon.ico
;@Ahk2Exe-SetName Biubiu按键小工具
;@Ahk2Exe-SetDescription Biubiu按键小工具
;@Ahk2Exe-SetVersion 1.0.0
;@Ahk2Exe-UpdateManifest 1

; 以管理员身份运行, 否则在以管理员运行的游戏窗口里热键可能无效
if !A_IsAdmin {
	try {
		if A_IsCompiled
			Run('*RunAs "' A_ScriptFullPath '" /restart')
		else
			Run('*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"')
		ExitApp
	}
}

#include Lib\AutoHotInterception.ahk
#include Lib\InterceptionStatus.ahk
#include Lib\TargetWindow.ahk

SetWorkingDir A_ScriptDir
; 图标: exe 直接用自己内嵌的图标 (Icon1), 不释放成文件; 直接运行 .ahk 时用 icon.png
IconFile := A_IsCompiled ? A_ScriptFullPath : A_ScriptDir "\icon.png"
IconOpt := A_IsCompiled ? "Icon1" : ""
if (!A_IsCompiled && FileExist(IconFile))
	TraySetIcon(IconFile) ; 托盘图标, 之后创建的窗口也会用它 (exe 本身已经带这个图标)
CoordMode "Mouse", "Screen"
CoordMode "Pixel", "Screen"
InstallKeybdHook
InstallMouseHook
DllCall("winmm\timeBeginPeriod", "UInt", 1) ; 让间隔精确到 1ms 左右

AHI := 0
AHIInitError := ""
try AHI := AutoHotInterception()
catch as e
	AHIInitError := e.Message
CfgFile := A_ScriptDir "\Biubiu按键小工具.ini"
Profiles := []
CurrentProfile := "默认"
KEY_ROWS := 14
MOUSE_ROWS := 4
HOLD_MS := 30 ; 每次按下到松开的时间
BtnNames := ["左键", "右键", "中键"] ; AHI 鼠标按键代码 0 / 1 / 2
DefaultKeys := ["1", "2", "3", "4", "5", "6", "7", "F1", "F2", "F3", "F4", "F5", "F6", "F7"]

; 自动贩卖
SellCoordNames := ["sellGrid1", "sellGrid64", "sell1", "sell2", "park"]
SellLabels := Map("sellGrid1", "贩卖 第 1 格", "sellGrid64", "贩卖 第 64 格"
	, "sell1", "ITEM 1 页面", "sell2", "ITEM 2 页面", "park", "鼠标停放位置")
PageNames := ["ITEM 1", "ITEM 2"]
SlotEmptyFile := A_ScriptDir "\images\slot_empty.bmp" ; 和 Biubiu强化小工具 共用同一张
TOTAL_SLOTS := 64
SLOT_MARGIN := 8 ; 判断格子是否为空时, 只在格子中心 ± (图片一半 + 这么多像素) 内找, 避免找到隔壁格子
CLICK_GAP := 80 ; "每次点击 N 下" 时, 每下之间间隔的毫秒
SC_ENTER := GetKeySC("Enter") ; 贩卖的确认 = 按 Enter
ENTER_SPAM_MS := 100 ; 「Enter 每隔 N 毫秒按一次」的默认值 (贩卖运行期间一直按, 直到结束)
ENTER_MIN_MS := 50 ; Enter 间隔下限 (每次按住 HOLD_MS, 太小会按不过来)
BTN_LEFT := 0
BTN_RIGHT := 1

; 自动药水
PotionNames := ["吃红", "吃蓝"]
PotionDefaultKeys := ["F1", "F2"]
POTION_COLOR := 0xAC978B ; 血条 / 蓝条空掉时的颜色: 侦测点变成这个颜色就吃药
NUDGE_STEP := 1 ; X / Y 旁边 - / + 按钮每点一下移动的像素

; 自动接受组队
PartyShots := [ ; 侦测图片: OK 按钮 + 关键字 (关键字任一张符合就算组队邀请)
	{file: A_ScriptDir "\images\party_ok.bmp", label: "OK 按钮", hint: "框选 OK 按钮里面 (不要框到按钮外的背景)"},
	{file: A_ScriptDir "\images\party_text1.bmp", label: "关键字 1", hint: "框选文字「XP」"},
	{file: A_ScriptDir "\images\party_text2.bmp", label: "关键字 2", hint: "框选文字「equal」(可不设)"}
]
PARTY_TEXT_DX := 200, PARTY_TEXT_UP := 170 ; 只在 OK 按钮中心左右 / 上方这么多像素内找关键字
PARTY_CONFIRM_MS := 120 ; 第一次侦测到后, 隔这么久再确认一次 (等弹窗动画结束) 才点
PARTY_HOLD_MS := 60 ; 点 OK 时按住的时间
PARTY_OV_W := 230, PARTY_OV_H := 22 ; 「开启中」标签的大小
PARTY_AWAY := 80 ; 光标原本就在 OK 附近时, 点完移到按钮下方这么多像素, 免得挡住下次侦测

LoadProfiles()

Running := false ; 连点运行中
Selling := false ; 自动贩卖运行中 (两者不能同时运行, 都要用鼠标)
Potioning := false ; 自动药水运行中 (只用键盘, 可以和上面两个同时运行)
Partying := false ; 自动接受组队运行中 (可以和上面三个同时运行, 鼠标用 MouseBusy 错开)
PartySeen := 0 ; 上一次侦测到、等待再次确认的 OK 位置
PartyClicks := 0 ; 当前这个邀请已经点了几次 (弹窗消失后才算接受成功)
PartyCount := 0 ; 本次运行已接受几次
PartyOverlay := 0 ; 游戏窗口顶部的「开启中」标签 (第一次开启时才创建)
PotionJobs := []
PotionMarkers := [0, 0] ; 屏幕上的药水侦测点标记 (勾「显示标记」时才创建)
MARK_DX := 4, MARK_DY := 6 ; 侦测点 (小方框中心) 在标记窗口里的位置
MARK_ON := "00E5FF" ; 药水开启中 (青色, 在红 / 蓝条上都看得清)
MARK_OFF := "A0A0A0" ; 药水没开 / 这一行没勾 (灰色)
MARK_HIT := "FF2D2D" ; 现在会吃药 (红色)
PotionCfg := {tol: 20, cd: 1000}
MouseBusy := false ; 鼠标正在移动/按下中, 其他鼠标动作要等它完成
Jobs := []
PickTarget := 0 ; 正在取点的坐标框 {x, y, label}
StartKey := ""
SellKey := ""
PotionKey := ""
PartyKey := ""
StopKey := ""

; 使用第一个键盘 / 鼠标设备发送输入
KbId := 0
MouseId := 0
try for id, dev in AHI.GetDeviceList() {
	if (dev.IsMouse && !MouseId)
		MouseId := id
	else if (!dev.IsMouse && !KbId)
		KbId := id
}
catch as e {
	if (AHIInitError = "")
		AHIInitError := "查询 Interception 设备失败：" e.Message
}
DriverStatus := InterceptionStatus(AHI, AHIInitError, KbId, MouseId, StopAll)
Target := TargetWindow(StopAll, SetStatus, () => Running || Selling || Potioning || Partying)

; ---------------- 界面 ----------------
g := Gui(, "Biubiu按键小工具")
g.SetFont("s10", "Microsoft YaHei UI")
g.OnEvent("Close", (*) => ExitApp())

; 标题栏: 图标 + 名称
TOP := 98 ; 标题栏和窗口选择区高度
if FileExist(IconFile)
	g.Add("Picture", "x15 y8 w42 h42 " IconOpt, IconFile)
g.SetFont("s16 Bold c303030")
g.Add("Text", "x66 y12", "Biubiu按键小工具")
g.SetFont("s10 Norm cDefault")
g.Add("Text", "x305 y23", "配置:")
ddlProfile := g.Add("DropDownList", "x340 y15 w100 Choose1", Profiles)
ddlProfile.Text := CurrentProfile
ddlProfile.OnEvent("Change", ProfileChanged)
g.Add("Button", "x446 y15 w74 h26", "新增配置").OnEvent("Click", AddProfile)
g.Add("Button", "x526 y15 w74 h26", "移除配置").OnEvent("Click", RemoveProfile)
Target.Attach(g, 58, 600)
g.Add("Text", "x15 y" TOP - 4 " w590 h1 0x10") ; 分隔线

; 按钮先创建, 让窗口打开时焦点落在按钮上, 而不是按键框 (按键框一获得焦点就会开始录键)
btnSave := g.Add("Button", "x408 y" TOP + 11 " w92 h30", "保存设置")
btnSave.OnEvent("Click", SaveConfig)
g.Add("Button", "x508 y" TOP + 11 " w92 h30", "读取配置").OnEvent("Click", LoadConfig)
; 热键: 开始连点 / 开始贩卖 / 开关药水 / 停止 (停止对全部都有效)
g.Add("Text", "x15 y" TOP + 17, "连点")
edStart := g.Add("Edit", "x46 y" TOP + 13 " w58 Center ReadOnly", "F7")
g.Add("Text", "x112 y" TOP + 17, "贩卖")
edSell := g.Add("Edit", "x143 y" TOP + 13 " w58 Center ReadOnly", "F12")
g.Add("Text", "x209 y" TOP + 17, "药水")
edPotion := g.Add("Edit", "x240 y" TOP + 13 " w58 Center ReadOnly", "F10")
g.Add("Text", "x306 y" TOP + 17, "停止")
edStop := g.Add("Edit", "x337 y" TOP + 13 " w58 Center ReadOnly", "F8")
for ed in [edStart, edSell, edPotion, edStop]
	ed.OnEvent("Focus", CaptureKey.Bind(ed, btnSave))

; 分页: 连点 / 自动贩卖 / 自动药水 / 自动接受组队
BODY := TOP + 30 ; 分页标签的高度, 分页里的控件整体再下移这么多
tabs := g.Add("Tab3", "x10 y" TOP + 50 " w600 h455", ["连点", "自动贩卖", "自动药水", "自动接受组队"])

; ===== 分页 1: 连点 =====
tabs.UseTab(1)
chkJitter := g.Add("CheckBox", "x18 y" BODY + 52 " Checked", "浮动间隔")

; 按键 (两列, 每列 7 行)
for col in [0, 300] {
	g.Add("Text", Format("x{} y{} w80 Center", 95 + col, BODY + 52), "按键")
	g.Add("Text", Format("x{} y{} w55 Center", 183 + col, BODY + 52), "间隔")
	g.Add("Text", Format("x{} y{} w55 Center", 246 + col, BODY + 52), "浮动")
}
KeyRows := []
Loop KEY_ROWS {
	col := A_Index <= 7 ? 0 : 300
	y := BODY + 76 + Mod(A_Index - 1, 7) * 32
	KeyRows.Push(r := {
		chk: g.Add("CheckBox", Format("x{} y{} w80", 15 + col, y + 3), "_按键" A_Index),
		key: g.Add("Edit", Format("x{} y{} w80 Center ReadOnly", 95 + col, y), DefaultKeys[A_Index]),
		int: g.Add("Edit", Format("x{} y{} w55 Center Number cBlue", 183 + col, y), 300),
		jit: g.Add("Edit", Format("x{} y{} w55 Center Number cBlue", 246 + col, y), 15)
	})
	r.key.OnEvent("Focus", CaptureKey.Bind(r.key, r.chk))
}

; 鼠标点击
g.Add("Text", "x15 y" BODY + 308 " w590 h1 0x10") ; 分隔线
g.Add("Text", "x95 y" BODY + 318 " w80 Center", "鼠标")
g.Add("Text", "x183 y" BODY + 318 " w55 Center", "X")
g.Add("Text", "x246 y" BODY + 318 " w55 Center", "Y")
g.Add("Text", "x309 y" BODY + 318 " w55 Center", "间隔")
g.Add("Text", "x372 y" BODY + 318 " w55 Center", "浮动")
MouseRows := []
Loop MOUSE_ROWS {
	y := BODY + 342 + (A_Index - 1) * 32
	MouseRows.Push(r := {
		chk: g.Add("CheckBox", Format("x15 y{} w80", y + 3), "_鼠标" A_Index),
		btn: g.Add("DropDownList", Format("x95 y{} w80 Choose1", y), BtnNames),
		x: g.Add("Edit", Format("x183 y{} w55 Center", y)),
		y: g.Add("Edit", Format("x246 y{} w55 Center", y)),
		int: g.Add("Edit", Format("x309 y{} w55 Center Number cBlue", y), 1000),
		jit: g.Add("Edit", Format("x372 y{} w55 Center Number cBlue", y), 15)
	})
	btnPick := g.Add("Button", Format("x435 y{} w60 h27", y), "取点")
	btnPick.OnEvent("Click", StartPick.Bind({x: r.x, y: r.y, label: "_鼠标" A_Index}))
}

; ===== 分页 2: 自动贩卖 =====
tabs.UseTab(2)
; 坐标
g.Add("GroupBox", "x20 y" BODY + 52 " w300 h214", "贩卖坐标   (点「取点」后按 F9)")
SellCoords := Map()
for i, name in SellCoordNames {
	y := BODY + 78 + (i - 1) * 30
	g.Add("Text", Format("x30 y{} w100", y + 4), SellLabels[name])
	SellCoords[name] := {
		x: g.Add("Edit", Format("x134 y{} w54 Center", y)),
		y: g.Add("Edit", Format("x192 y{} w54 Center", y))
	}
	btnPick := g.Add("Button", Format("x252 y{} w56 h26", y), "取点")
	btnPick.OnEvent("Click", StartPick.Bind({x: SellCoords[name].x, y: SellCoords[name].y, label: SellLabels[name]}))
}
g.Add("Button", "x30 y" BODY + 228 " w70 h26", "检查").OnEvent("Click", ShowSellCoords)
g.Add("Text", "x108 y" BODY + 232 " cGray", "在屏幕上标出格子和坐标 4 秒")

; 空格子截图
g.Add("GroupBox", "x330 y" BODY + 52 " w270 h70", "空格子截图   (格子没东西的样子)")
g.Add("Button", "x344 y" BODY + 78 " w90 h30", "框选截图").OnEvent("Click", ShotSlotEmpty)
picSlotEmpty := g.Add("Picture", "x444 y" BODY + 76 " w34 h34 Border")
txtSlotEmpty := g.Add("Text", "x486 y" BODY + 84 " w110", "未截图")

; 贩卖设置
g.Add("GroupBox", "x330 y" BODY + 130 " w270 h136", "贩卖设置")
g.Add("Text", "x344 y" BODY + 158, "每步间隔ms:")
edSellStep := g.Add("Edit", "x430 y" BODY + 154 " w56 Center Number", 300)
g.Add("Text", "x344 y" BODY + 188, "从第几格开始:")
edSellStart := g.Add("Edit", "x440 y" BODY + 184 " w44 Center Number", 1)
g.Add("Text", "x490 y" BODY + 188 " cGray", "(1-64)")
g.Add("Text", "x344 y" BODY + 218, "不卖第")
edSkip1 := g.Add("Edit", "x390 y" BODY + 214 " w40 Center Number", 63)
g.Add("Text", "x434 y" BODY + 218, "格和第")
edSkip2 := g.Add("Edit", "x478 y" BODY + 214 " w40 Center Number", 64)
g.Add("Text", "x522 y" BODY + 218, "格")
g.Add("Text", "x344 y" BODY + 246, "页面:")
chkSellP1 := g.Add("CheckBox", "x392 y" BODY + 244 " Checked", "ITEM 1")
chkSellP2 := g.Add("CheckBox", "x470 y" BODY + 244 " Checked", "ITEM 2")

; 其他
g.Add("GroupBox", "x20 y" BODY + 276 " w580 h64", "其他")
g.Add("Text", "x34 y" BODY + 304, "找图容差:")
edSellTol := g.Add("Edit", "x102 y" BODY + 300 " w44 Center Number", 30)
g.Add("Text", "x176 y" BODY + 304, "每次点击")
edSellClicks := g.Add("Edit", "x236 y" BODY + 300 " w44 Center Number", 1)
g.Add("Text", "x284 y" BODY + 304, "下")
g.Add("Text", "x330 y" BODY + 304, "Enter 每隔")
edSellEnterMs := g.Add("Edit", "x406 y" BODY + 300 " w54 Center Number", ENTER_SPAM_MS)
g.Add("Text", "x466 y" BODY + 304, "毫秒按一次")

g.Add("Text", "x24 y" BODY + 354 " w570 cGray"
	, "流程: 依次点 ITEM 1 / ITEM 2 页面, 逐格检查第 1~64 格 (跳过「不卖」的两格):`n"
	. "空格子直接跳过; 有东西就右键, 等格子变成空格子再换下一格。`n"
	. "贩卖期间会持续按 Enter 处理确认框, 直到结束。虚拟机漏点时「每次点击」可设 2~3 下。")

; ===== 分页 3: 自动药水 =====
tabs.UseTab(3)
g.Add("GroupBox", "x20 y" BODY + 52 " w580 h132", "侦测位置   (点「取点」后按 F9)")
g.Add("Text", "x118 y" BODY + 76 " w48 Center", "X")
g.Add("Text", "x216 y" BODY + 76 " w48 Center", "Y")
g.Add("Text", "x354 y" BODY + 76 " w80 Center", "按键")
g.Add("Text", "x446 y" BODY + 76 " w146 cGray", "变成这个颜色就吃")
; 色块用 Progress (值 100 = 填满): Tab3 里的 Text 背景色不会显示
g.Add("Progress", Format("x446 y{} w22 h24 c{:06X} Background{:06X}", BODY + 106, POTION_COLOR, POTION_COLOR), 100)
g.Add("Text", "x474 y" BODY + 110 " cGray", FormatColor(POTION_COLOR))
PotionRows := []
for i, name in PotionNames {
	y := BODY + 100 + (i - 1) * 38
	PotionRows.Push(r := {
		chk: g.Add("CheckBox", Format("x30 y{} w62", y + 3), name),
		x: g.Add("Edit", Format("x118 y{} w48 Center", y)),
		y: g.Add("Edit", Format("x216 y{} w48 Center", y)),
		key: g.Add("Edit", Format("x354 y{} w80 Center ReadOnly", y), PotionDefaultKeys[i])
	})
	; X / Y 两边的 - / + 按钮: 每点一下移动 NUDGE_STEP 像素
	for spec in [[96, "x", -1], [168, "x", 1], [194, "y", -1], [266, "y", 1]] {
		btnNudge := g.Add("Button", Format("x{} y{} w20 h26", spec[1], y), spec[3] < 0 ? "-" : "+")
		btnNudge.OnEvent("Click", NudgePotion.Bind(i, spec[2], spec[3] * NUDGE_STEP))
	}
	btnPick := g.Add("Button", Format("x294 y{} w52 h26", y), "取点")
	btnPick.OnEvent("Click", StartPick.Bind({x: r.x, y: r.y, label: name " 侦测位置", row: r}))
	r.x.OnEvent("Change", PotionPosChanged.Bind(i))
	r.y.OnEvent("Change", PotionPosChanged.Bind(i))
	r.key.OnEvent("Focus", CaptureKey.Bind(r.key, r.chk))
}

g.Add("GroupBox", "x20 y" BODY + 194 " w580 h64", "药水设置   (用上面的「药水」热键开关)")
g.Add("Text", "x34 y" BODY + 222, "侦测间隔ms:")
edPotionInt := g.Add("Edit", "x118 y" BODY + 218 " w56 Center Number", 100)
g.Add("Text", "x196 y" BODY + 222, "颜色容差:")
edPotionTol := g.Add("Edit", "x264 y" BODY + 218 " w44 Center Number", 20)
g.Add("Text", "x330 y" BODY + 222, "吃药后等待ms:")
edPotionCd := g.Add("Edit", "x428 y" BODY + 218 " w60 Center Number", 1000)
chkPotionMark := g.Add("CheckBox", "x500 y" BODY + 221, "显示标记")
chkPotionMark.OnEvent("Click", UpdateMarkers)

g.Add("Text", "x24 y" BODY + 272 " w570 cGray"
	, "用法: 在血条 / 蓝条上选一个点 (例如一半的位置), 点「取点」按 F9 记录位置。`n"
	. "血 / 蓝掉到这个点以下时, 这里会变成空血颜色 " FormatColor(POTION_COLOR) ", 就会按吃药的键。`n"
	. "勾「显示标记」会在屏幕上标出侦测点 (小方框中心), 拖动标签可以移动位置; 灰 = 关闭, 青 = 开启, 红 = 正在吃药。`n"
	. "吃药后等待这么久才会再吃同一种药。`n"
	. "药水只用键盘, 可以和连点 / 贩卖同时运行; 按药水键开关, 按停止键全部停止。")

; ===== 分页 4: 自动接受组队 =====
tabs.UseTab(4)
g.Add("GroupBox", "x20 y" BODY + 52 " w580 h146", "侦测图片   (先让游戏里弹出组队邀请, 再点「框选截图」)")
for i, shot in PartyShots {
	y := BODY + 78 + (i - 1) * 38
	g.Add("Text", Format("x34 y{} w66", y + 5), shot.label)
	g.Add("Button", Format("x104 y{} w84 h28", y), "框选截图").OnEvent("Click", ShotParty.Bind(shot))
	shot.pic := g.Add("Picture", Format("x200 y{} w60 h28 Border", y))
	shot.txt := g.Add("Text", Format("x272 y{} w110", y + 5), "未截图")
	g.Add("Text", Format("x384 y{} w210 cGray", y + 5), ["按钮里面, 含 OK 字样", "文字「XP」", "文字「equal」(可不设)"][i])
}

g.Add("GroupBox", "x20 y" BODY + 208 " w580 h64", "组队设置")
g.Add("Text", "x34 y" BODY + 236, "开关热键:")
edParty := g.Add("Edit", "x102 y" BODY + 232 " w70 Center ReadOnly", "F11")
edParty.OnEvent("Focus", CaptureKey.Bind(edParty, btnSave))
g.Add("Text", "x190 y" BODY + 236, "侦测间隔ms:")
edPartyInt := g.Add("Edit", "x274 y" BODY + 232 " w56 Center Number", 500)
g.Add("Text", "x348 y" BODY + 236, "找图容差:")
edPartyTol := g.Add("Edit", "x416 y" BODY + 232 " w44 Center Number", 40)
g.Add("Button", "x484 y" BODY + 230 " w100 h28", "测试侦测").OnEvent("Click", TestParty)
txtParty := g.Add("Text", "x24 y" BODY + 284 " w570", "未开启")

g.Add("Text", "x24 y" BODY + 312 " w570 cGray"
	, "找到 OK 按钮, 而且它上方有关键字 (任一张), 才会点 OK; 其他也有 OK 的弹窗不会点。`n"
	. "弹窗在游戏窗口里的任何位置都可以, 不用取点。点完光标会回到原位, 没点到会自动再点。`n"
	. "关键字要截得越短越好: 对方名字长短不同, 文字会在不同位置换行。`n"
	. "「测试侦测」会在整个屏幕上找一次, 只显示结果, 不会点击。`n"
	. "可以和连点 / 贩卖 / 药水同时运行; 按开关热键开关, 按停止键全部停止。`n"
	. "开启时游戏窗口顶部会显示绿色标签「自动组队 开启中」, 停止后消失。")

tabs.UseTab()
txtStatus := g.Add("Text", "x15 y" TOP + 515 " w590 cGray")
DriverStatus.Attach(g, TOP + 545, 590)

LoadConfig()
ApplyHotkeys()
UpdateSlotEmptyPreview()
UpdatePartyPreview()
SetStatus("")
g.Show("w620 h" TOP + 615)
OnMessage(0x201, MarkerMouseDown) ; WM_LBUTTONDOWN: 按住药水标记就拖动
OnMessage(0x232, MarkerMoved) ; WM_EXITSIZEMOVE: 拖完更新坐标
return

; ---------------- 运行 ----------------
StartMacro(*) {
	global Running, Jobs
	if (Running || Selling)
		return
	if !Target.SelectActive() ; 开始时自动绑定当前前台窗口
		return
	if !Target.EnsureActive()
		return
	if !DriverStatus.EnsureReady()
		return
	errs := ""
	newJobs := []
	for i, r in KeyRows {
		if !r.chk.Value
			continue
		try codes := ParseKeys(r.key.Value)
		catch as e {
			errs .= "_按键" i ": " e.Message "`n"
			continue
		}
		newJobs.Push({mouse: false, codes: codes, int: Max(ToInt(r.int.Value), 10), jit: ToInt(r.jit.Value)})
	}
	for i, r in MouseRows {
		if !r.chk.Value
			continue
		xs := Trim(r.x.Value), ys := Trim(r.y.Value)
		hasPos := (xs != "" || ys != "")
		if (hasPos && !(IsInteger(xs) && IsInteger(ys))) {
			errs .= "_鼠标" i ": X / Y 要么都填整数, 要么都留空`n"
			continue
		}
		newJobs.Push({mouse: true, btn: r.btn.Value - 1, hasPos: hasPos, x: ToInt(xs), y: ToInt(ys)
			, int: Max(ToInt(r.int.Value), 10), jit: ToInt(r.jit.Value)})
	}
	if (errs != "") {
		MsgBox(errs, "Biubiu按键小工具", "Icon!")
		return
	}
	if !newJobs.Length {
		MsgBox("请至少勾选一个按键或鼠标", "Biubiu按键小工具")
		return
	}
	Jobs := newJobs
	for job in Jobs
		job.fn := RunJob.Bind(job)
	Running := true
	for job in Jobs {
		SetTimer(job.fn, -1) ; 立即执行第一次
	}
	SetStatus("运行中…   按 " StopKey " 停止")
}

StopMacro(*) {
	global Running
	if !Running
		return
	Running := false
	for job in Jobs
		SetTimer(job.fn, 0)
	SetStatus("已停止")
}

; 停止键: 连点 / 贩卖 / 药水 / 组队 全部停止
StopAll(*) {
	global Selling
	StopMacro()
	Selling := false
	SetTimer(SpamEnter, 0)
	StopPotion()
	StopParty()
}

; 开始键的热键回调 (mode: "macro" 连点 / "sell" 贩卖);
; 开始键和停止键设成同一个键时 (toggles), 运行中再按一次就停止
HotkeyStart(mode, toggles, *) {
	global Selling
	if (Running || Selling) {
		if toggles {
			StopMacro() ; 只停连点 / 贩卖, 药水 / 组队继续
			Selling := false
			SetTimer(SpamEnter, 0)
		}
		return
	}
	if (mode = "sell")
		StartSell()
	else
		StartMacro()
}

; 按下后不在这里等待, 松开交给一次性定时器, 这样键盘和鼠标动作可以同时进行
RunJob(job) {
	global MouseBusy
	if (!Running || !CanSendInput())
		return
	hold := Min(HOLD_MS, job.int // 2) ; 间隔很短时缩短按住时间, 避免还没松开就又按下
	if job.mouse {
		; 光标只有一个: 上一个鼠标动作还没松开时稍后再试
		if MouseBusy {
			SetTimer(job.fn, -5)
			return
		}
		MouseBusy := true
		if job.hasPos
			MoveTo(job.x, job.y)
		if !CanSendInput() {
			MouseBusy := false
			return
		}
		AHI.SendMouseButtonEvent(MouseId, job.btn, 1)
		SetTimer(MouseRelease.Bind(job.btn), -hold)
	} else {
		pressed := []
		for sc in job.codes {
			if !CanSendInput()
				break
			AHI.SendKeyEvent(KbId, sc, 1)
			pressed.Push(sc)
		}
		if pressed.Length
			SetTimer(KeyRelease.Bind(pressed), -hold)
	}
	if Running
		SetTimer(job.fn, -(job.int + (chkJitter.Value && job.jit > 0 ? Random(0, job.jit) : 0)))
}

MouseRelease(btn) {
	global MouseBusy
	AHI.SendMouseButtonEvent(MouseId, btn, 0)
	MouseBusy := false
}

; 松开顺序与按下相反 (先松 a 再松 ctrl)
KeyRelease(codes) {
	Loop codes.Length
		AHI.SendKeyEvent(KbId, codes[codes.Length - A_Index + 1], 0)
}

; ---------------- 自动药水 ----------------
TogglePotion(*) {
	if Potioning {
		StopPotion()
		SetStatus("自动药水已停止")
	} else {
		StartPotion()
	}
}

StartPotion() {
	global Potioning, PotionJobs, PotionCfg
	if Potioning
		return
	if !Target.SelectActive() ; 开始时自动绑定当前前台窗口
		return
	if !Target.EnsureActive()
		return
	if !DriverStatus.EnsureReady()
		return
	errs := ""
	jobs := []
	for i, r in PotionRows {
		if !r.chk.Value
			continue
		name := PotionNames[i]
		xs := Trim(r.x.Value), ys := Trim(r.y.Value)
		if !(IsInteger(xs) && IsInteger(ys)) {
			errs .= name ": 请先设置侦测位置`n"
			continue
		}
		try codes := ParseKeys(r.key.Value)
		catch as e {
			errs .= name ": " e.Message "`n"
			continue
		}
		jobs.Push({idx: i, name: name, x: Integer(xs), y: Integer(ys), codes: codes, next: 0})
	}
	if (errs != "") {
		MsgBox(errs, "Biubiu按键小工具", "Icon!")
		return
	}
	if !jobs.Length {
		MsgBox("请至少勾选「吃红」或「吃蓝」", "Biubiu按键小工具")
		return
	}
	PotionJobs := jobs
	PotionCfg := {tol: ToInt(edPotionTol.Value), cd: ToInt(edPotionCd.Value)}
	Potioning := true
	SetTimer(PotionTick, Max(ToInt(edPotionInt.Value), 20))
	SetStatus("自动药水运行中…   按 " PotionKey " 或 " StopKey " 停止")
	ResetMarkers() ; 没勾的行保持「关闭」, 勾了的行马上由 PotionTick 变成「开启」
	PotionTick()
}

StopPotion() {
	global Potioning
	if !Potioning
		return
	Potioning := false
	SetTimer(PotionTick, 0)
	ResetMarkers()
}

; 每次侦测: 读每个勾选位置的颜色, 变成空血颜色且过了等待时间就按键
PotionTick() {
	if !Potioning
		return
	if !Target.EnsureActive() ; 目标窗口不在前台 -> 全部停止
		return
	for job in PotionJobs {
		hit := ColorNear(ScreenPixel(job.x, job.y), POTION_COLOR, PotionCfg.tol)
		SetMarkerState(job.idx, true, hit)
		if (hit && A_TickCount >= job.next) {
			PressKeysAsync(job.codes)
			job.next := A_TickCount + PotionCfg.cd
		}
	}
}

; 按下后交给定时器松开, 不阻塞其他任务
PressKeysAsync(codes) {
	pressed := []
	for sc in codes {
		AHI.SendKeyEvent(KbId, sc, 1)
		pressed.Push(sc)
	}
	SetTimer(KeyRelease.Bind(pressed), -HOLD_MS)
}

; ---- 屏幕标记: 小方框中心 = 侦测点 (中心透明, 看得到底下的像素); 拖动标签可以移动 ----
; 方框中心留空 (透明), 所以标记不会挡住侦测点, 不影响读颜色
UpdateMarkers(*) {
	for i, r in PotionRows {
		xs := Trim(r.x.Value), ys := Trim(r.y.Value)
		m := PotionMarkers[i]
		if !(chkPotionMark.Value && IsInteger(xs) && IsInteger(ys)) {
			if m
				m.gui.Hide()
			continue
		}
		if !m
			PotionMarkers[i] := m := CreateMarker(i)
		m.gui.Show(Format("x{} y{} w74 h15 NA", Integer(xs) - MARK_DX, Integer(ys) - MARK_DY))
		if !m.shown {
			WinSetTransColor("010101", m.gui)
			m.shown := true
		}
	}
}

CreateMarker(i) {
	; +E0x08000000 = 点击标记不会抢走游戏窗口的焦点 (否则药水会因为目标窗口失去焦点而停止)
	mg := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x08000000")
	mg.BackColor := "010101"
	mg.MarginX := 0, mg.MarginY := 0
	mg.SetFont("s8 Bold", "Microsoft YaHei UI")
	parts := []
	; 9x9 的空心小方框 (框线 2px), 中心 (4, 6) 就是侦测点
	for opt in ["x0 y2 w9 h2", "x0 y9 w9 h2", "x0 y2 w2 h9", "x7 y2 w2 h9"]
		parts.Push(mg.Add("Text", opt " Background" MARK_OFF))
	label := mg.Add("Text", "x12 y0 w62 h15 Center 0x200 c000000 Background" MARK_OFF, PotionNames[i] " 关闭")
	parts.Push(label)
	return {gui: mg, parts: parts, label: label, idx: i, on: false, hit: false, shown: false}
}

; 标记状态 (on = 这一行的药水正在运行, hit = 现在会吃药):
;   没开: 灰色「关闭」     开启中: 青色「开启」/ 红色「吃药!」
SetMarkerState(i, on, hit) {
	m := PotionMarkers[i]
	hit := on && hit
	if (!m || (m.on = on && m.hit = hit))
		return
	m.on := on, m.hit := hit
	for ctrl in m.parts {
		ctrl.Opt("+Background" (hit ? MARK_HIT : on ? MARK_ON : MARK_OFF))
		ctrl.Redraw()
	}
	m.label.Value := PotionNames[i] (hit ? " 吃药!" : on ? " 开启" : " 关闭")
}

; 全部标记设成「关闭」(开始时没勾的行 / 停止后)
ResetMarkers() {
	Loop PotionMarkers.Length
		SetMarkerState(A_Index, false, false)
}

MarkerOf(hwnd) {
	root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") ; GA_ROOT
	for m in PotionMarkers
		if (m && m.gui.Hwnd = root)
			return m
	return 0
}

MarkerMouseDown(wParam, lParam, msg, hwnd) {
	if !(m := MarkerOf(hwnd))
		return
	PostMessage(0xA1, 2, 0, , m.gui) ; WM_NCLBUTTONDOWN + HTCAPTION: 让系统帮忙拖动窗口
	return 0
}

MarkerMoved(wParam, lParam, msg, hwnd) {
	if !(m := MarkerOf(hwnd))
		return
	WinGetPos(&wx, &wy, , , m.gui)
	x := wx + MARK_DX, y := wy + MARK_DY
	r := PotionRows[m.idx]
	r.x.Value := x
	r.y.Value := y
	PotionPosChanged(m.idx)
	SetStatus(PotionNames[m.idx] " 侦测位置已移到 " x ", " y)
}

; X / Y 旁边的 - / + 按钮 (axis: "x" / "y")
NudgePotion(i, axis, delta, *) {
	r := PotionRows[i]
	v := Trim(r.%axis%.Value)
	if !IsInteger(v) {
		SetStatus("请先「取点」设置" PotionNames[i] "的侦测位置")
		return
	}
	r.%axis%.Value := Integer(v) + delta
	PotionPosChanged(i)
	SetStatus(PotionNames[i] " 侦测位置: " Trim(r.x.Value) ", " Trim(r.y.Value))
}

; 侦测位置改了 (输入 / - + / 拖动标记): 移动标记, 运行中也立刻用新位置
PotionPosChanged(i, *) {
	r := PotionRows[i]
	xs := Trim(r.x.Value), ys := Trim(r.y.Value)
	if (IsInteger(xs) && IsInteger(ys))
		for job in PotionJobs
			if (job.idx = i)
				job.x := Integer(xs), job.y := Integer(ys)
	UpdateMarkers()
}

; 读屏幕上 (x, y) 的颜色, 返回 0xRRGGBB。
; 用 BitBlt 截 1x1 像素 (和找图 / 截空格子同一种方式): PixelGetColor 用的 GetPixel
; 在 DirectX 游戏 / 虚拟机窗口里常常只会读到黑色 0x000000
ScreenPixel(x, y) {
	hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
	mdc := DllCall("CreateCompatibleDC", "Ptr", hdc, "Ptr")
	bi := Buffer(40, 0) ; BITMAPINFOHEADER, 1x1, 32 位
	NumPut("UInt", 40, "Int", 1, "Int", 1, "UShort", 1, "UShort", 32, bi)
	hbm := DllCall("CreateDIBSection", "Ptr", mdc, "Ptr", bi, "UInt", 0, "Ptr*", &bits := 0, "Ptr", 0, "UInt", 0, "Ptr")
	obm := DllCall("SelectObject", "Ptr", mdc, "Ptr", hbm, "Ptr")
	DllCall("BitBlt", "Ptr", mdc, "Int", 0, "Int", 0, "Int", 1, "Int", 1, "Ptr", hdc, "Int", x, "Int", y, "UInt", 0x00CC0020) ; SRCCOPY
	c := NumGet(bits, "UInt") & 0xFFFFFF ; 内存里是 B G R A, 按 UInt 读出来正好是 0xRRGGBB
	DllCall("SelectObject", "Ptr", mdc, "Ptr", obm)
	DllCall("DeleteObject", "Ptr", hbm)
	DllCall("DeleteDC", "Ptr", mdc)
	DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)
	return c
}

; 每个颜色通道 (R / G / B) 相差都不超过 tol 就算同一种颜色
ColorNear(a, b, tol) {
	return Abs((a >> 16 & 0xFF) - (b >> 16 & 0xFF)) <= tol
		&& Abs((a >> 8 & 0xFF) - (b >> 8 & 0xFF)) <= tol
		&& Abs((a & 0xFF) - (b & 0xFF)) <= tol
}

FormatColor(c) => Format("0x{:06X}", c)

; ---------------- 自动接受组队 ----------------
ToggleParty(*) {
	if Partying {
		StopParty()
		SetStatus("自动接受组队已停止")
	} else {
		StartParty()
	}
}

StartParty() {
	global Partying, PartySeen, PartyClicks, PartyCount
	if Partying
		return
	if !Target.SelectActive() ; 开始时自动绑定当前前台窗口
		return
	if !Target.EnsureActive()
		return
	if !DriverStatus.EnsureReady()
		return
	if (err := ValidateParty()) != "" {
		MsgBox(err, "Biubiu按键小工具", "Icon!")
		return
	}
	PartySeen := 0, PartyClicks := 0, PartyCount := 0
	Partying := true
	txtParty.Value := "运行中, 等待组队邀请…"
	ShowPartyOverlay()
	SetStatus("自动接受组队运行中…   按 " PartyKey " 或 " StopKey " 停止")
	SetTimer(PartyTick, -1)
}

StopParty() {
	global Partying
	if !Partying
		return
	Partying := false
	SetTimer(PartyTick, 0)
	HidePartyOverlay()
	txtParty.Value := "已停止, 本次接受了 " PartyCount " 次"
}

; 开启期间在游戏窗口顶部中间显示的小标签; 鼠标可以穿透, 不会抢走游戏的焦点
ShowPartyOverlay() {
	global PartyOverlay
	if !PartyOverlay {
		og := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x08000020") ; WS_EX_NOACTIVATE + WS_EX_TRANSPARENT
		og.BackColor := "103018"
		og.MarginX := 0, og.MarginY := 0
		og.SetFont("s9 Bold c50FF80", "Microsoft YaHei UI")
		label := og.Add("Text", Format("x0 y0 w{} h{} Center 0x200", PARTY_OV_W, PARTY_OV_H))
		WinSetTransparent(210, og)
		PartyOverlay := {gui: og, label: label, pos: ""}
	}
	text := "● 自动组队 开启中   已接受 " PartyCount " 次"
	if (PartyOverlay.label.Value != text)
		PartyOverlay.label.Value := text
	WinGetClientPos(&wx, &wy, &ww, , Target.hwnd)
	pos := Format("x{} y{}", wx + (ww - PARTY_OV_W) // 2, wy + 4)
	if (PartyOverlay.pos != pos) {
		PartyOverlay.gui.Show(pos Format(" w{} h{} NA", PARTY_OV_W, PARTY_OV_H))
		PartyOverlay.pos := pos
	}
}

HidePartyOverlay() {
	if !PartyOverlay
		return
	PartyOverlay.gui.Hide()
	PartyOverlay.pos := "" ; 下次开启时重新显示
}

ValidateParty() {
	if !FileExist(PartyShots[1].file)
		return "请先截图「OK 按钮」"
	if !(FileExist(PartyShots[2].file) || FileExist(PartyShots[3].file))
		return "请先截图至少一张「关键字」, 否则分不出组队邀请和其他弹窗"
	return ""
}

CanSendParty() => Partying && Target.EnsureActive()

; 每次跑完自己安排下一次 (不用固定周期, 避免上一次还没点完又进来)
PartyTick() {
	global Partying
	if !CanSendParty()
		return
	try delay := PartyStep()
	catch as e {
		StopParty()
		SetStatus("自动接受组队出错: " e.Message)
		return
	}
	if Partying
		SetTimer(PartyTick, -delay)
}

; 侦测一次, 需要时点 OK; 返回隔多少毫秒再侦测
PartyStep() {
	global PartySeen, PartyClicks, PartyCount, MouseBusy
	interval := Max(ToInt(edPartyInt.Value), 100)
	ShowPartyOverlay() ; 跟着游戏窗口移动, 并更新次数
	WinGetClientPos(&wx, &wy, &ww, &wh, Target.hwnd)
	if (FindParty(wx, wy, wx + ww - 1, wy + wh - 1, &x, &y) < 2) {
		PartySeen := 0
		if PartyClicks { ; 点过之后弹窗不见了 = 接受成功
			PartyClicks := 0
			PartyCount++
			ShowPartyOverlay()
			txtParty.Value := "运行中, 已接受 " PartyCount " 次   (最近: " FormatTime(, "HH:mm:ss") ")"
		}
		return interval
	}
	; 连续两次都在同一位置才点
	if !(PartySeen && Abs(PartySeen.x - x) <= 2 && Abs(PartySeen.y - y) <= 2) {
		PartySeen := {x: x, y: y}
		return PARTY_CONFIRM_MS
	}
	Critical "On" ; 检查和占用鼠标之间不能被连点的定时器插进来
	if MouseBusy ; 连点 / 贩卖正在按着鼠标, 等它松开
		return 15
	MouseBusy := true
	Critical "Off"
	try {
		MouseGetPos(&ox, &oy)
		MoveTo(x, y, CanSendParty)
		if CanSendParty() {
			AHI.SendMouseButtonEvent(MouseId, BTN_LEFT, 1)
			Sleep PARTY_HOLD_MS
			AHI.SendMouseButtonEvent(MouseId, BTN_LEFT, 0)
			PartyClicks++
			Sleep 30
			; 回到原位; 原位就在按钮附近的话移到下方, 免得光标挡住按钮
			size := ImageSize(PartyShots[1].file)
			if (Abs(ox - x) <= size.w && Abs(oy - y) <= size.h * 2)
				ox := x, oy := y + PARTY_AWAY
			MoveTo(ox, oy, CanSendParty)
		}
	} finally {
		MouseBusy := false
	}
	PartySeen := 0
	if (PartyClicks >= 5)
		txtParty.Value := "已点了 " PartyClicks " 次 OK, 弹窗还在, 继续重试…"
	return Max(interval, 300) ; 给弹窗一点时间关闭
}

; 在范围内找组队邀请: 返回 2 = 找到 (x, y 是 OK 按钮中心), 1 = 只有 OK 按钮 (其他弹窗), 0 = 没有
FindParty(x1, y1, x2, y2, &x, &y) {
	; 只在屏幕范围内找
	x1 := Max(x1, SysGet(76)), y1 := Max(y1, SysGet(77))
	x2 := Min(x2, SysGet(76) + SysGet(78) - 1), y2 := Min(y2, SysGet(77) + SysGet(79) - 1)
	return FindPartyIn(x1, y1, x2, y2, x1, y1, x2, y2, &x, &y)
}

; 在 (l, t)-(r, b) 里逐个找 OK 按钮并检查关键字; 同时有几个弹窗时, 不是组队的跳过继续找
; ImageSearch 由上往下、每行由左往右找, 所以剩下的只会在「同一行的右边」和「下面的行」
FindPartyIn(l, t, r, b, x1, y1, x2, y2, &x, &y) {
	size := ImageSize(PartyShots[1].file)
	best := 0
	while (r - l + 1 >= size.w && b - t + 1 >= size.h
		&& ImageSearch(&fx, &fy, l, t, r, b, "*" ToInt(edPartyTol.Value) " " PartyShots[1].file)) {
		x := fx + size.w // 2, y := fy + size.h // 2
		if PartyTextNear(x, y, x1, y1, x2, y2)
			return 2
		best := 1
		if (FindPartyIn(fx + 1, fy, r, fy + size.h - 1, x1, y1, x2, y2, &x, &y) = 2)
			return 2
		t := fy + 1
	}
	return best
}

; OK 按钮上方有没有关键字
PartyTextNear(x, y, x1, y1, x2, y2) {
	l := Max(x - PARTY_TEXT_DX, x1), r := Min(x + PARTY_TEXT_DX, x2)
	t := Max(y - PARTY_TEXT_UP, y1), b := Min(y, y2)
	for i, shot in PartyShots {
		if (i = 1 || !FileExist(shot.file))
			continue
		size := ImageSize(shot.file)
		if (r - l + 1 >= size.w && b - t + 1 >= size.h
			&& ImageSearch(&fx, &fy, l, t, r, b, "*" ToInt(edPartyTol.Value) " " shot.file))
			return true
	}
	return false
}

; 「测试侦测」: 在整个屏幕上找一次, 只显示结果
TestParty(*) {
	if (err := ValidateParty()) != "" {
		MsgBox(err, "Biubiu按键小工具", "Icon!")
		return
	}
	vx := SysGet(76), vy := SysGet(77)
	try found := FindParty(vx, vy, vx + SysGet(78) - 1, vy + SysGet(79) - 1, &x, &y)
	catch as e {
		SetStatus("测试侦测出错: " e.Message)
		return
	}
	SetStatus(found = 2 ? "测试: 找到组队邀请, OK 按钮在 " x ", " y
		: found = 1 ? "测试: 找到 OK 按钮, 但上方没有关键字 (不会点)"
		: "测试: 没有找到 OK 按钮 (弹窗要露出来, 不要被本工具或光标挡住)")
}

ShotParty(shot, *) {
	if Partying {
		SetStatus("请先停止自动接受组队, 再重新截图")
		return
	}
	g.Hide()
	Sleep 200
	try r := CaptureRegion(shot.file, shot.hint, true)
	catch as e {
		r := ""
		MsgBox("截图失败: " e.Message, "Biubiu按键小工具", "Icon!")
	}
	g.Show()
	if !r
		return
	UpdatePartyPreview()
	SetStatus(shot.label " 图片已保存, 可以点「测试侦测」确认")
}

UpdatePartyPreview() {
	for shot in PartyShots {
		if FileExist(shot.file) {
			sz := GetImageSize(shot.file)
			k := Min(60 / sz.w, 28 / sz.h, 1) ; 太大才缩小, 保持比例
			shot.pic.Value := Format("*w{} *h{} {}", Max(Round(sz.w * k), 1), Max(Round(sz.h * k), 1), shot.file)
			shot.txt.Value := "已截图 (" sz.w " x " sz.h ")"
		} else {
			shot.txt.Value := "未截图"
		}
	}
}

; ---------------- 自动贩卖 ----------------
StartSell(*) {
	global Selling
	if (Running || Selling)
		return
	if !Target.SelectActive() ; 开始时自动绑定当前前台窗口
		return
	if !Target.EnsureActive()
		return
	if !DriverStatus.EnsureReady()
		return
	if (err := ValidateSell()) != "" {
		MsgBox(err, "Biubiu按键小工具", "Icon!")
		return
	}
	Selling := true
	SetTimer(SpamEnter, ToInt(edSellEnterMs.Value)) ; 贩卖期间持续按 Enter, 所有确认框都靠它
	SetTimer(RunSell, -1)
}

; 贩卖期间由计时器反复调用: 按一下 Enter; 停止后自己关掉计时器
SpamEnter() {
	if !Selling {
		SetTimer(SpamEnter, 0)
		return
	}
	if !CanSendInput()
		return
	AHI.SendKeyEvent(KbId, SC_ENTER, 1)
	Sleep HOLD_MS
	AHI.SendKeyEvent(KbId, SC_ENTER, 0)
}

ValidateSell() {
	if (!chkSellP1.Value && !chkSellP2.Value)
		return "请至少勾选一个贩卖页面"
	need := ["sellGrid1", "sellGrid64", "park"]
	if chkSellP1.Value
		need.Push("sell1")
	if chkSellP2.Value
		need.Push("sell2")
	for name in need
		if !HasSellCoord(name)
			return "请先设置贩卖坐标: " SellLabels[name]
	if !FileExist(SlotEmptyFile)
		return "请先截图「空格子」"
	s := ToInt(edSellStart.Value)
	if (s < 1 || s > TOTAL_SLOTS)
		return "从第几格开始 要填 1 到 " TOTAL_SLOTS
	if (ToInt(edSellEnterMs.Value) < ENTER_MIN_MS)
		return "Enter 间隔至少要 " ENTER_MIN_MS " 毫秒"
	return ""
}

; 依次处理勾选的页面, 每页第 1~64 格 (跳过「不卖」的两格):
; 空格子跳过; 有东西就右键 (Enter 由 SpamEnter 持续按), 等格子变成空格子再换下一格
RunSell() {
	global Selling
	step := ToInt(edSellStep.Value)
	pages := []
	if chkSellP1.Value
		pages.Push(1)
	if chkSellP2.Value
		pages.Push(2)
	sold := 0
	where := ""
	try {
		for pi, pg in pages {
			SetStatus("切换到 " PageNames[pg] " 页…")
			ClickPos(GetSellCoord("sell" pg))
			SleepSell(step)
			slot := (pi = 1) ? ToInt(edSellStart.Value) : 1 ; "从第几格开始" 只对第一页有效
			while (Selling && slot <= TOTAL_SLOTS) {
				where := PageNames[pg] " 页 第 " slot " 格"
				p := SlotPos(slot)
				ParkMouse() ; 侦测前先把光标移开, 免得挡住格子
				if (!IsSkipSlot(slot) && !SlotIsEmpty(p)) {
					SetStatus(where " / " TOTAL_SLOTS ":  贩卖中…   (按 " StopKey " 停止)")
					ClickPos(p, BTN_RIGHT) ; 确认框由 SpamEnter 持续按 Enter 处理
					SleepSell(step)
					ParkMouse() ; 右键后光标还停在格子上, 移开再等格子变空
					SetStatus(where " / " TOTAL_SLOTS ":  等待格子变空…   (按 " StopKey " 停止)")
					while (Selling && !SlotIsEmpty(p))
						SleepSell(100)
					if !Selling
						break
					sold++
				}
				slot++
			}
			if !Selling
				break
		}
	} catch as e {
		MsgBox("运行出错: " e.Message, "Biubiu按键小工具", "Icon!")
		Selling := false
	}
	if Selling
		SetStatus("贩卖完成! 共卖出 " sold " 格")
	else
		SetStatus("已停止在 " where "  (本次卖出 " sold " 格)")
	Selling := false
}

; 把光标移到「鼠标停放位置」, 侦测图片时不让游戏里的光标 / 提示框挡住格子
ParkMouse() {
	p := GetSellCoord("park")
	MoveTo(p.x, p.y)
}

; 在 p 点击 "每次点击" 设定的次数 (虚拟机卡顿时单次点击可能没被游戏收到)
ClickPos(p, btn := 0) { ; btn: BTN_LEFT / BTN_RIGHT
	global MouseBusy
	MouseBusy := true ; 点完之前不让自动接受组队移动鼠标
	try {
		MoveTo(p.x, p.y)
		Loop Max(ToInt(edSellClicks.Value), 1) {
			if (A_Index > 1)
				Sleep CLICK_GAP
			if !CanSendInput()
				return
			AHI.SendMouseButtonEvent(MouseId, btn, 1)
			Sleep HOLD_MS
			AHI.SendMouseButtonEvent(MouseId, btn, 0)
		}
	} finally {
		MouseBusy := false
	}
}

; 贩卖用的等待, 按停止键会立刻中断
SleepSell(ms) {
	end := A_TickCount + ms
	while (Selling && CanSendInput() && A_TickCount < end)
		Sleep Min(10, end - A_TickCount)
}

CanSendInput() => (Running || Selling) && Target.EnsureActive()

; 「不卖」的两格 (填 0 表示不跳过)
IsSkipSlot(slot) => slot = ToInt(edSkip1.Value) || slot = ToInt(edSkip2.Value)

SlotIsEmpty(p) => FindImageAround(SlotEmptyFile, p.x, p.y, SLOT_MARGIN, &cx, &cy)

HasSellCoord(name) => IsInteger(Trim(SellCoords[name].x.Value)) && IsInteger(Trim(SellCoords[name].y.Value))

GetSellCoord(name) {
	return {x: ToInt(SellCoords[name].x.Value), y: ToInt(SellCoords[name].y.Value)}
}

; 由贩卖第 1 格 (左上) 和第 64 格 (右下) 按等距算出第 i 格的中心
SlotPos(i) {
	a := GetSellCoord("sellGrid1"), b := GetSellCoord("sellGrid64")
	col := Mod(i - 1, 8), row := (i - 1) // 8
	return {x: Round(a.x + (b.x - a.x) * col / 7), y: Round(a.y + (b.y - a.y) * row / 7)}
}

; 在屏幕上把贩卖坐标标出来 4 秒: 橙 = 格子 (灰 = 不卖的格子), 绿 = 其他坐标
ShowSellCoords(*) {
	static ov := 0
	if ov
		try ov.Destroy()
	vx := SysGet(76), vy := SysGet(77), vw := SysGet(78), vh := SysGet(79)
	ov := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x20")
	ov.BackColor := "010101"
	ov.SetFont("s8 Bold", "Microsoft YaHei UI")
	marks := 0
	if (HasSellCoord("sellGrid1") && HasSellCoord("sellGrid64")) {
		Loop TOTAL_SLOTS {
			p := SlotPos(A_Index)
			Mark(ov, p.x - vx, p.y - vy, IsSkipSlot(A_Index) ? "A0A0A0" : "FFA000", A_Index)
		}
		marks += TOTAL_SLOTS
	}
	for name in ["sell1", "sell2", "park"] {
		if HasSellCoord(name) {
			p := GetSellCoord(name)
			Mark(ov, p.x - vx, p.y - vy, "30D030", SellLabels[name])
			marks++
		}
	}
	if !marks {
		ov.Destroy()
		ov := 0
		SetStatus("还没有设置任何贩卖坐标")
		return
	}
	ov.Show(Format("x{} y{} w{} h{} NA", vx, vy, vw, vh))
	WinSetTransColor("010101", ov)
	SetTimer(DestroyQuiet.Bind(ov), -4000)
	SetStatus("已在屏幕上标出贩卖坐标 (4 秒)")
}

DestroyQuiet(gui) {
	try gui.Destroy() ; 可能已经被再次点「检查」时关掉了
}

Mark(gui, x, y, color, label) {
	gui.Add("Text", Format("x{} y{} w10 h10 Background{}", x - 5, y - 5, color))
	gui.Add("Text", Format("x{} y{} c{} BackgroundTrans", x + 7, y - 9, color), label)
}

; ---------------- 找图 / 截图 ----------------
; 在 (x, y) 附近找图: 范围 = 以 (x, y) 为中心, 图片大小再往外扩 margin 像素; 找到时 cx, cy 返回图片中心
FindImageAround(file, x, y, margin, &cx, &cy) {
	size := ImageSize(file)
	mx := size.w // 2 + margin, my := size.h // 2 + margin
	if !ImageSearch(&fx, &fy, x - mx, y - my, x + mx, y + my, "*" ToInt(edSellTol.Value) " " file)
		return false
	cx := fx + size.w // 2
	cy := fy + size.h // 2
	return true
}

; 带缓存的图片大小, 重新截图 (文件时间 / 大小变了) 后自动更新
ImageSize(file) {
	static sizes := Map()
	stamp := FileGetTime(file) FileGetSize(file)
	if (!sizes.Has(file) || sizes[file].stamp != stamp)
		sizes[file] := {stamp: stamp, size: GetImageSize(file)}
	return sizes[file].size
}

GetImageSize(path) {
	hbm := LoadPicture(path)
	if !hbm
		throw Error("无法读取图片: " path)
	bm := Buffer(32, 0)
	DllCall("GetObject", "Ptr", hbm, "Int", bm.Size, "Ptr", bm)
	DllCall("DeleteObject", "Ptr", hbm)
	return {w: NumGet(bm, 4, "Int"), h: NumGet(bm, 8, "Int")}
}

ShotSlotEmpty(*) {
	g.Hide()
	Sleep 200
	try r := CaptureRegion(SlotEmptyFile, "框选一个空格子")
	catch as e {
		r := ""
		MsgBox("截图失败: " e.Message, "Biubiu按键小工具", "Icon!")
	}
	g.Show()
	if !r
		return
	UpdateSlotEmptyPreview()
	SetStatus("空格子图片已保存")
}

UpdateSlotEmptyPreview() {
	if FileExist(SlotEmptyFile) {
		sz := GetImageSize(SlotEmptyFile)
		picSlotEmpty.Value := "*w34 *h34 " SlotEmptyFile
		txtSlotEmpty.Value := "已截图 (" sz.w " x " sz.h ")"
	} else {
		txtSlotEmpty.Value := "未截图"
	}
}

; 全屏半透明遮罩, 按住左键拖动框选, 松开后保存为 BMP; Esc 取消
; freeze = true: 用遮罩出现之前的画面, 这样按钮不会因为光标停在上面而变色, 也不会拍到游戏光标
CaptureRegion(file, hint := "框选图片", freeze := false) {
	vx := SysGet(76), vy := SysGet(77), vw := SysGet(78), vh := SysGet(79)
	SplitPath(file, , &dir)
	DirCreate(dir)
	snap := freeze ? ScreenSnap(vx, vy, vw, vh) : 0
	try return CaptureRegionFrom(snap, file, hint, vx, vy, vw, vh)
	finally {
		if snap {
			DllCall("SelectObject", "Ptr", snap.dc, "Ptr", snap.old)
			DllCall("DeleteObject", "Ptr", snap.bmp)
			DllCall("DeleteDC", "Ptr", snap.dc)
		}
	}
}

; 把屏幕范围复制到内存里
ScreenSnap(x, y, w, h) {
	hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
	mdc := DllCall("CreateCompatibleDC", "Ptr", hdc, "Ptr")
	hbm := DllCall("CreateCompatibleBitmap", "Ptr", hdc, "Int", w, "Int", h, "Ptr")
	obm := DllCall("SelectObject", "Ptr", mdc, "Ptr", hbm, "Ptr")
	DllCall("BitBlt", "Ptr", mdc, "Int", 0, "Int", 0, "Int", w, "Int", h, "Ptr", hdc, "Int", x, "Int", y, "UInt", 0x00CC0020) ; SRCCOPY
	DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)
	return {dc: mdc, bmp: hbm, old: obm}
}

CaptureRegionFrom(snap, file, hint, vx, vy, vw, vh) {
	ov := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale")
	ov.BackColor := "000000"
	ov.Show(Format("x{} y{} w{} h{}", vx, vy, vw, vh))
	WinSetTransparent(70, ov)
	sel := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x20 +Owner" ov.Hwnd)
	sel.BackColor := "FF3030"
	ToolTip("按住左键拖动, " hint "   (Esc 取消)")

	Loop {
		if GetKeyState("Esc", "P") {
			ToolTip()
			ov.Destroy()
			return ""
		}
		if GetKeyState("LButton", "P")
			break
		Sleep 10
	}
	MouseGetPos(&x1, &y1)
	shown := false
	while GetKeyState("LButton", "P") {
		MouseGetPos(&x2, &y2)
		sel.Show(Format("x{} y{} w{} h{} NA", Min(x1, x2), Min(y1, y2), Abs(x2 - x1) + 1, Abs(y2 - y1) + 1))
		if !shown {
			WinSetTransparent(90, sel)
			shown := true
		}
		Sleep 15
	}
	MouseGetPos(&x2, &y2)
	ToolTip()
	sel.Destroy()
	ov.Destroy()

	r := {x: Min(x1, x2), y: Min(y1, y2), w: Abs(x2 - x1) + 1, h: Abs(y2 - y1) + 1}
	if (r.w < 4 || r.h < 4)
		return ""
	if snap {
		SaveScreenBmp(r.x - vx, r.y - vy, r.w, r.h, file, snap.dc)
	} else {
		Sleep 150 ; 等遮罩完全消失再截图
		SaveScreenBmp(r.x, r.y, r.w, r.h, file)
	}
	return r
}

; srcDC: 从这个 DC 复制 (0 = 直接截屏幕)
SaveScreenBmp(x, y, w, h, file, srcDC := 0) {
	hdc := DllCall("GetDC", "Ptr", 0, "Ptr")
	mdc := DllCall("CreateCompatibleDC", "Ptr", hdc, "Ptr")
	bi := Buffer(40, 0) ; BITMAPINFOHEADER, 24 位
	NumPut("UInt", 40, "Int", w, "Int", h, "UShort", 1, "UShort", 24, bi)
	hbm := DllCall("CreateDIBSection", "Ptr", mdc, "Ptr", bi, "UInt", 0, "Ptr*", &bits := 0, "Ptr", 0, "UInt", 0, "Ptr")
	obm := DllCall("SelectObject", "Ptr", mdc, "Ptr", hbm, "Ptr")
	DllCall("BitBlt", "Ptr", mdc, "Int", 0, "Int", 0, "Int", w, "Int", h, "Ptr", srcDC ? srcDC : hdc, "Int", x, "Int", y, "UInt", 0x00CC0020) ; SRCCOPY

	size := ((w * 3 + 3) & ~3) * h
	hdr := Buffer(14, 0) ; BITMAPFILEHEADER
	NumPut("UShort", 0x4D42, "UInt", 54 + size, "UInt", 0, "UInt", 54, hdr)
	f := FileOpen(file, "w", "UTF-8-RAW")
	f.RawWrite(hdr)
	f.RawWrite(bi)
	f.RawWrite(bits, size)
	f.Close()

	DllCall("SelectObject", "Ptr", mdc, "Ptr", obm)
	DllCall("DeleteObject", "Ptr", hbm)
	DllCall("DeleteDC", "Ptr", mdc)
	DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdc)
}

; ---------------- 鼠标移动 ----------------
; 用 Interception 相对移动把鼠标移到屏幕坐标 (x, y)
; 每次都把剩余距离一步瞬移过去 (不是慢慢移动); 系统鼠标加速可能让落点偏一点, 偏了就再瞬移一次修正
; 万一加速让它来回过冲, 几次之后改成逐像素收尾
; canSend: 每一步之前检查还能不能发送 (自动接受组队用自己的 CanSendParty)
MoveTo(x, y, canSend := CanSendInput) {
	Loop 30 {
		if !canSend()
			return
		MouseGetPos(&cx, &cy)
		dx := x - cx, dy := y - cy
		if (dx = 0 && dy = 0)
			break
		if (A_Index > 4) {
			dx := (dx > 0) - (dx < 0)
			dy := (dy > 0) - (dy < 0)
		}
		AHI.SendMouseMove(MouseId, dx, dy)
		Sleep 5
	}
	Sleep 20 ; 光标到位后等一下, 让游戏反应过来再点击
}

; "ctrl+a" -> [ctrl 扫描码, a 扫描码]; 扩展键 (方向键等) GetKeySC 已带 0x100, 正好是 AHI 的格式
ParseKeys(str) {
	codes := []
	for name in StrSplit(str, "+", " `t") {
		if (name = "")
			continue
		if (name = "win")
			name := "LWin"
		sc := GetKeySC(name)
		if !sc
			throw ValueError("无法识别的按键 " name)
		codes.Push(sc)
	}
	if !codes.Length
		throw ValueError("按键为空")
	return codes
}

ToInt(v) => IsInteger(Trim(v)) ? Integer(Trim(v)) : 0

; ---------------- 录键 ----------------
; 按键框获得焦点后, 读取下一次按下的键 (支持 ctrl/alt/shift/win 组合); Esc 取消, 10 秒无操作自动取消
CaptureKey(ctrl, nextFocus, *) {
	static busy := false
	if busy
		return
	busy := true
	old := ctrl.Value
	ctrl.Value := "请按键…"
	held := Map()
	st := {lone: ""}
	mods := "{LCtrl}{RCtrl}{LAlt}{RAlt}{LShift}{RShift}{LWin}{RWin}"
	ih := InputHook("L0 T10")
	ih.KeyOpt("{All}", "E")
	ih.KeyOpt(mods, "-E")
	ih.KeyOpt(mods, "N")
	ih.OnKeyDown := (ih, vk, sc) => held[ModName(vk, sc)] := true
	ih.OnKeyUp := ModUp
	Suspend true ; 录键期间暂停开始/停止热键
	ih.Start()
	ih.Wait()
	Suspend false

	result := old
	if (ih.EndReason = "EndKey" && ih.EndKey != "Escape") {
		key := ih.EndKey
		if (StrLen(key) = 1)
			key := StrUpper(key)
		result := ""
		for m in ["ctrl", "alt", "shift", "win"]
			if held.Has(m)
				result .= m "+"
		result .= key
	} else if (st.lone != "") {
		result := st.lone ; 只按了一个修饰键
	}
	ctrl.Value := result
	nextFocus.Focus() ; 移走焦点, 下次点击才能再次录键
	busy := false
	ApplyHotkeys()

	ModUp(ih, vk, sc) {
		st.lone := ModName(vk, sc)
		ih.Stop()
	}
}

ModName(vk, sc) {
	n := GetKeyName(Format("vk{:x}sc{:x}", vk, sc))
	return InStr(n, "Control") ? "ctrl" : InStr(n, "Alt") ? "alt" : InStr(n, "Shift") ? "shift" : "win"
}

; "ctrl+F7" -> "^F7" (AHK 热键写法)
ToHotkey(str) {
	static prefix := Map("ctrl", "^", "alt", "!", "shift", "+", "win", "#")
	parts := StrSplit(str, "+")
	if (parts.Length = 1)
		return str = "win" ? "LWin" : str
	key := parts.Pop()
	out := ""
	for m in parts
		out .= prefix.Has(m) ? prefix[m] : ""
	return out key
}

; ---------------- 热键 / 取点 ----------------
ApplyHotkeys() {
	global StartKey, SellKey, PotionKey, PartyKey, StopKey
	s := Trim(edStart.Value), b := Trim(edSell.Value), p := Trim(edPotion.Value), c := Trim(edParty.Value), t := Trim(edStop.Value)
	if (s = StartKey && b = SellKey && p = PotionKey && c = PartyKey && t = StopKey)
		return
	if (s = b || p = s || p = b || p = t || c = s || c = b || c = p || c = t) {
		MsgBox("连点 / 贩卖 / 药水 / 组队 的热键不能设成同一个键, 药水键和组队键也不能和停止键相同", "Biubiu按键小工具", "Icon!")
		edStart.Value := StartKey, edSell.Value := SellKey, edPotion.Value := PotionKey, edParty.Value := PartyKey, edStop.Value := StopKey
		return
	}
	for k in [StartKey, SellKey, PotionKey, PartyKey, StopKey]
		if (k != "")
			try Hotkey(ToHotkey(k), "Off")
	try {
		Hotkey(ToHotkey(s), HotkeyStart.Bind("macro", s = t), "On")
		Hotkey(ToHotkey(b), HotkeyStart.Bind("sell", b = t), "On")
		Hotkey(ToHotkey(p), TogglePotion, "On")
		Hotkey(ToHotkey(c), ToggleParty, "On")
		if (t != s && t != b)
			Hotkey(ToHotkey(t), StopAll, "On")
	} catch as e {
		MsgBox("热键设置无效: " e.Message, "Biubiu按键小工具", "Icon!")
	}
	StartKey := s, SellKey := b, PotionKey := p, PartyKey := c, StopKey := t
	if (!Running && !Selling && !Potioning && !Partying)
		SetStatus("")
}

; 组队热键的默认值: 旧配置里没有这一项, 选一个没被其他热键用掉的键 (F9 是取点键)
DefaultPartyKey() {
	for k in ["F11", "F6", "F5", "F4", "F3"]
		if (k != edStart.Value && k != edSell.Value && k != edPotion.Value && k != edStop.Value)
			return k
}

; coords: {x: X 坐标框, y: Y 坐标框, label: 显示名称}
StartPick(coords, *) {
	global PickTarget := coords
	SetPickHotkey("On")
	SetStatus(coords.HasOwnProp("hint") ? coords.hint : "把鼠标移到「" coords.label "」的位置, 按 F9 记录坐标")
}

DoPick(*) {
	global PickTarget
	SetPickHotkey("Off")
	if !PickTarget
		return
	MouseGetPos(&x, &y)
	PickTarget.x.Value := x
	PickTarget.y.Value := y
	if PickTarget.HasOwnProp("row") ; 药水侦测位置: 更新屏幕标记
		UpdateMarkers()
	SetStatus(PickTarget.label " 坐标已设为 " x ", " y)
	PickTarget := 0
}

IsPicking(*) => PickTarget

SetPickHotkey(state) {
	HotIf(IsPicking)
	Hotkey("F9", DoPick, state)
	HotIf()
}

SetStatus(text) {
	if (text = "")
		text := "点击按键框后按下要用的键。" StartKey " 连点 / " SellKey " 贩卖 / " PotionKey " 药水 / " PartyKey " 组队 / " StopKey " 全部停止"
	txtStatus.Value := text
}

; ---------------- 配置 ----------------
LoadProfiles() {
	global CfgFile, Profiles, CurrentProfile
	Profiles := []
	raw := FileExist(CfgFile) ? IniRead(CfgFile, "Profiles", "List", "") : ""
	for name in StrSplit(raw, "|") {
		name := Trim(name)
		if (name != "" && !ProfileExists(name))
			Profiles.Push(name)
	}
	if !Profiles.Length
		Profiles.Push("默认")
	current := FileExist(CfgFile) ? IniRead(CfgFile, "Profiles", "Current", "") : ""
	if ProfileExists(current)
		CurrentProfile := current
	else
		CurrentProfile := Profiles[1]
}

ProfileExists(name) {
	global Profiles
	for profile in Profiles
		if (StrLower(profile) = StrLower(name))
			return true
	return false
}

ProfileSection(name, group) {
	return "Profile." name "." group
}

SaveProfiles() {
	global CfgFile, Profiles, CurrentProfile
	list := ""
	for name in Profiles
		list .= (list = "" ? "" : "|") name
	IniWrite(list, CfgFile, "Profiles", "List")
	IniWrite(CurrentProfile, CfgFile, "Profiles", "Current")
}

SaveProfile(name) {
	global CfgFile, edStart, edSell, edStop, chkJitter, KeyRows, MouseRows, SellCoordNames, SellCoords
	main := ProfileSection(name, "Main")
	IniWrite(edStart.Value, CfgFile, main, "Start")
	IniWrite(edSell.Value, CfgFile, main, "Sell")
	IniWrite(edPotion.Value, CfgFile, main, "Potion")
	IniWrite(edParty.Value, CfgFile, main, "Party")
	IniWrite(edStop.Value, CfgFile, main, "Stop")
	IniWrite(chkJitter.Value, CfgFile, main, "Jitter")
	for i, r in KeyRows
		IniWrite(Format("{}|{}|{}|{}", r.chk.Value, r.key.Value, r.int.Value, r.jit.Value), CfgFile, ProfileSection(name, "Keys"), i)
	for i, r in MouseRows
		IniWrite(Format("{}|{}|{}|{}|{}|{}", r.chk.Value, r.btn.Value, r.x.Value, r.y.Value, r.int.Value, r.jit.Value), CfgFile, ProfileSection(name, "Mouse"), i)
	for coordName in SellCoordNames
		IniWrite(Trim(SellCoords[coordName].x.Value) "," Trim(SellCoords[coordName].y.Value), CfgFile, ProfileSection(name, "SellCoords"), coordName)
	IniWrite(ToInt(edSellStep.Value), CfgFile, ProfileSection(name, "Sell"), "Step")
	IniWrite(ToInt(edSellStart.Value), CfgFile, ProfileSection(name, "Sell"), "StartSlot")
	IniWrite(ToInt(edSkip1.Value), CfgFile, ProfileSection(name, "Sell"), "Skip1")
	IniWrite(ToInt(edSkip2.Value), CfgFile, ProfileSection(name, "Sell"), "Skip2")
	IniWrite(chkSellP1.Value, CfgFile, ProfileSection(name, "Sell"), "Page1")
	IniWrite(chkSellP2.Value, CfgFile, ProfileSection(name, "Sell"), "Page2")
	IniWrite(ToInt(edSellTol.Value), CfgFile, ProfileSection(name, "Sell"), "Tolerance")
	IniWrite(Max(ToInt(edSellClicks.Value), 1), CfgFile, ProfileSection(name, "Sell"), "Clicks")
	IniWrite(Max(ToInt(edSellEnterMs.Value), ENTER_MIN_MS), CfgFile, ProfileSection(name, "Sell"), "EnterMs")
	potion := ProfileSection(name, "Potion")
	for i, r in PotionRows
		IniWrite(Format("{}|{}|{}|{}", r.chk.Value, Trim(r.x.Value), Trim(r.y.Value), r.key.Value), CfgFile, potion, i)
	IniWrite(ToInt(edPotionInt.Value), CfgFile, potion, "Interval")
	IniWrite(ToInt(edPotionTol.Value), CfgFile, potion, "Tolerance")
	IniWrite(ToInt(edPotionCd.Value), CfgFile, potion, "Cooldown")
	party := ProfileSection(name, "Party")
	IniWrite(ToInt(edPartyInt.Value), CfgFile, party, "Interval")
	IniWrite(ToInt(edPartyTol.Value), CfgFile, party, "Tolerance")
}

CopyProfile(from, to) {
	global CfgFile, KEY_ROWS, MOUSE_ROWS, SellCoordNames, PotionNames
	CopyProfileKeys(from, to, "Main", ["Start", "Sell", "Potion", "Party", "Stop", "Jitter"])
	keys := []
	Loop KEY_ROWS
		keys.Push(A_Index)
	CopyProfileKeys(from, to, "Keys", keys)
	keys := []
	Loop MOUSE_ROWS
		keys.Push(A_Index)
	CopyProfileKeys(from, to, "Mouse", keys)
	CopyProfileKeys(from, to, "SellCoords", SellCoordNames)
	CopyProfileKeys(from, to, "Sell", ["Step", "StartSlot", "Skip1", "Skip2", "Page1", "Page2", "Tolerance", "Clicks", "EnterMs"])
	keys := ["Interval", "Tolerance", "Cooldown"]
	Loop PotionNames.Length
		keys.Push(A_Index)
	CopyProfileKeys(from, to, "Potion", keys)
	CopyProfileKeys(from, to, "Party", ["Interval", "Tolerance"])
}

CopyProfileKeys(from, to, group, keys) {
	global CfgFile
	fromSection := ProfileSection(from, group)
	toSection := ProfileSection(to, group)
	for key in keys {
		value := IniRead(CfgFile, fromSection, key, "")
		if (value != "")
			IniWrite(value, CfgFile, toSection, key)
	}
}

ProfileChanged(ctrl, *) {
	global CurrentProfile, Running, Selling, Potioning, Partying
	name := ctrl.Text
	if (name = "" || name = CurrentProfile)
		return
	if (Running || Selling || Potioning || Partying) {
		ctrl.Text := CurrentProfile
		SetStatus("任务运行中，暂时不能切换配置")
		return
	}
	ApplyHotkeys()
	SaveProfile(CurrentProfile)
	CurrentProfile := name
	SaveProfiles()
	LoadConfig()
	ApplyHotkeys()
	SetStatus("已切换到配置: " CurrentProfile)
}

AddProfile(*) {
	global Profiles, CurrentProfile, Running, Selling, Potioning, Partying, ddlProfile
	if (Running || Selling || Potioning || Partying) {
		SetStatus("任务运行中，暂时不能新增配置")
		return
	}
	result := InputBox("请输入新配置名称:", "新增配置")
	if (result.Result != "OK")
		return
	name := Trim(result.Value)
	if (name = "" || StrLen(name) > 32 || RegExMatch(name, "[|=\r\n\[\]]")) {
		MsgBox("名称不能为空，且不能包含 |、换行或方括号。", "Biubiu按键小工具", "Icon!")
		return
	}
	if ProfileExists(name) {
		MsgBox("这个配置已经存在。", "Biubiu按键小工具", "Icon!")
		return
	}
	ApplyHotkeys()
	SaveProfile(CurrentProfile)
	CopyProfile(CurrentProfile, name)
	Profiles.Push(name)
	CurrentProfile := name
	SaveProfiles()
	ddlProfile.Add([name])
	ddlProfile.Choose(Profiles.Length)
	LoadConfig()
	ApplyHotkeys()
	SetStatus("已新增并切换到配置: " CurrentProfile)
}

RemoveProfile(*) {
	global CfgFile, Profiles, CurrentProfile, Running, Selling, Potioning, Partying, ddlProfile
	if (Running || Selling || Potioning || Partying) {
		SetStatus("任务运行中，暂时不能移除配置")
		return
	}
	if (Profiles.Length <= 1) {
		SetStatus("至少需要保留一个配置，不能移除最后一个配置")
		return
	}
	name := CurrentProfile
	if (MsgBox("确定移除配置「" name "」吗？`n此配置的设置将被删除，无法撤销。", "移除配置", "YesNo Default2 Icon!") != "Yes")
		return
	if (Running || Selling || Potioning || Partying || CurrentProfile != name) {
		SetStatus("任务或当前配置已变化，请重新移除配置")
		return
	}
	try {
		for group in ["Main", "Keys", "Mouse", "SellCoords", "Sell", "Potion", "Party"]
			IniDelete(CfgFile, ProfileSection(name, group))
	} catch as e {
		MsgBox("移除配置失败：" e.Message, "Biubiu按键小工具", "Icon!")
		return
	}
	Profiles.RemoveAt(ddlProfile.Value)
	CurrentProfile := Profiles[1]
	SaveProfiles()
	ddlProfile.Delete()
	ddlProfile.Add(Profiles)
	ddlProfile.Choose(1)
	LoadConfig()
	ApplyHotkeys()
	SetStatus("已移除配置: " name "，已切换到: " CurrentProfile)
}

SaveConfig(*) {
	global CurrentProfile
	ApplyHotkeys()
	SaveProfile(CurrentProfile)
	SaveProfiles()
	SetStatus("设置已保存")
}

; 贩卖坐标: 自己的配置里没有时, 沿用同文件夹 Biubiu强化小工具 的贩卖坐标 (同名)
LoadSellCoords(profileName := "") {
	global CfgFile, SellCoordNames, SellCoords
	enhIni := A_ScriptDir "\Biubiu强化小工具.ini"
	for name in SellCoordNames {
		v := ""
		if (profileName != "")
			v := IniRead(CfgFile, ProfileSection(profileName, "SellCoords"), name, "")
		if (v = "")
			v := FileExist(CfgFile) ? IniRead(CfgFile, "SellCoords", name, "") : ""
		if (v = "" && FileExist(enhIni))
			v := IniRead(enhIni, "Coords", name, "")
		f := StrSplit(v, ",")
		if (f.Length = 2)
			SellCoords[name].x.Value := f[1], SellCoords[name].y.Value := f[2]
		else
			SellCoords[name].x.Value := "", SellCoords[name].y.Value := ""
	}
}

LoadConfig(ctrl := 0, *) {
	global CfgFile, CurrentProfile, edStart, edSell, edStop, edSellStep, edSellStart, edSkip1, edSkip2
	global chkSellP1, chkSellP2, edSellTol, edSellClicks, edSellEnterMs, chkJitter, KeyRows, MouseRows
	if !FileExist(CfgFile) {
		if ctrl
			MsgBox("还没有保存过设置", "Biubiu按键小工具")
		return
	}
	profileMain := ProfileSection(CurrentProfile, "Main")
	profileExists := IniRead(CfgFile, profileMain, "Start", "") != ""
	main := profileExists ? profileMain : "Main"
	sell := profileExists ? ProfileSection(CurrentProfile, "Sell") : "Sell"
	edStart.Value := IniRead(CfgFile, main, "Start", "F7")
	edSell.Value := IniRead(CfgFile, main, "Sell", "F12")
	edPotion.Value := IniRead(CfgFile, main, "Potion", "F10")
	edStop.Value := IniRead(CfgFile, main, "Stop", "F8")
	edParty.Value := IniRead(CfgFile, main, "Party", DefaultPartyKey())
	edSellStep.Value := IniRead(CfgFile, sell, "Step", 300)
	edSellStart.Value := IniRead(CfgFile, sell, "StartSlot", 1)
	edSkip1.Value := IniRead(CfgFile, sell, "Skip1", 63)
	edSkip2.Value := IniRead(CfgFile, sell, "Skip2", 64)
	chkSellP1.Value := ToInt(IniRead(CfgFile, sell, "Page1", 1))
	chkSellP2.Value := ToInt(IniRead(CfgFile, sell, "Page2", 1))
	edSellTol.Value := IniRead(CfgFile, sell, "Tolerance", 30)
	edSellClicks.Value := IniRead(CfgFile, sell, "Clicks", 1)
	edSellEnterMs.Value := IniRead(CfgFile, sell, "EnterMs", ENTER_SPAM_MS)
	chkJitter.Value := ToInt(IniRead(CfgFile, main, "Jitter", 1))
	for i, r in KeyRows {
		keysSection := profileExists ? ProfileSection(CurrentProfile, "Keys") : "Keys"
		f := StrSplit(IniRead(CfgFile, keysSection, i, ""), "|")
		if (f.Length = 4)
			r.chk.Value := ToInt(f[1]), r.key.Value := f[2], r.int.Value := f[3], r.jit.Value := f[4]
	}
	for i, r in MouseRows {
		mouseSection := profileExists ? ProfileSection(CurrentProfile, "Mouse") : "Mouse"
		f := StrSplit(IniRead(CfgFile, mouseSection, i, ""), "|")
		if (f.Length = 6)
			r.chk.Value := ToInt(f[1]), r.btn.Value := Max(ToInt(f[2]), 1), r.x.Value := f[3], r.y.Value := f[4], r.int.Value := f[5], r.jit.Value := f[6]
	}
	LoadSellCoords(profileExists ? CurrentProfile : "")
	potion := profileExists ? ProfileSection(CurrentProfile, "Potion") : "Potion"
	for i, r in PotionRows {
		f := StrSplit(IniRead(CfgFile, potion, i, ""), "|")
		if (f.Length >= 4) ; 旧版多存了颜色和条件 (6 项), 按键在最后一项
			r.chk.Value := ToInt(f[1]), r.x.Value := f[2], r.y.Value := f[3], r.key.Value := f[f.Length]
	}
	edPotionInt.Value := IniRead(CfgFile, potion, "Interval", 100)
	edPotionTol.Value := IniRead(CfgFile, potion, "Tolerance", 20)
	edPotionCd.Value := IniRead(CfgFile, potion, "Cooldown", 1000)
	party := profileExists ? ProfileSection(CurrentProfile, "Party") : "Party"
	edPartyInt.Value := IniRead(CfgFile, party, "Interval", 500)
	edPartyTol.Value := IniRead(CfgFile, party, "Tolerance", 40)
	UpdateMarkers()
	if ctrl {
		ApplyHotkeys()
		UpdateSlotEmptyPreview()
		UpdatePartyPreview()
		SetStatus("已读取配置")
	}
}

; ---------------- 驱动 ----------------
; 检测不到设备时调用: 驱动没装 -> 询问安装; 装了但没生效 -> 提示重启
CheckDriver() {
	title := "Biubiu按键小工具"
	if DriverInstalled() {
		if (MsgBox("Interception 驱动已经安装, 但还没有生效。`n需要重启电脑后才能使用, 现在重启吗?", title, "YesNo Icon!") = "Yes")
			Shutdown 2
		return
	}
	if (MsgBox("没有检测到 Interception 驱动 (本工具需要它来模拟键盘鼠标)。`n`n现在安装吗? 安装后需要重启电脑。", title, "YesNo Icon?") != "Yes")
		return

	installer := A_ScriptDir "\Lib\install-interception.exe"
	if A_IsCompiled {
		DirCreate("Lib")
		FileInstall("Lib\install-interception.exe", "Lib\install-interception.exe", 1)
	}
	if !FileExist(installer) {
		MsgBox("找不到驱动安装程序: " installer, title, "Icon!")
		return
	}
	try RunWait('"' installer '" /install', A_ScriptDir "\Lib", "Hide")
	catch as e {
		MsgBox("驱动安装失败: " e.Message, title, "Icon!")
		return
	}
	if !DriverInstalled() {
		MsgBox("驱动安装失败。`n请右键以管理员身份运行本程序后再试。", title, "Icon!")
		return
	}
	if (MsgBox("驱动安装完成! 需要重启电脑后才能使用。`n现在重启吗?", title, "YesNo Iconi") = "Yes")
		Shutdown 2
}

; Interception 安装后会在键盘/鼠标设备类的 UpperFilters 里注册 keyboard / mouse 过滤驱动
DriverInstalled() {
	static cls := "HKLM\SYSTEM\CurrentControlSet\Control\Class\"
	kb := RegRead(cls "{4D36E96B-E325-11CE-BFC1-08002BE10318}", "UpperFilters", "")
	ms := RegRead(cls "{4D36E96F-E325-11CE-BFC1-08002BE10318}", "UpperFilters", "")
	return InStr("`n" kb "`n", "`nkeyboard`n") && InStr("`n" ms "`n", "`nmouse`n")
}
