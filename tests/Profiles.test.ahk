#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off

; 提取实际配置函数到临时脚本，避免启动主程序、加载驱动或改动用户配置。
source := FileRead(A_ScriptDir "\..\Biubiu按键小工具.ahk", "UTF-8")
functions := ""
for name in ["LoadProfiles", "ProfileExists", "ProfileSection", "SaveProfiles", "RemoveProfile"] {
	if !RegExMatch(source, "ms)^" name "\([^\r\n]*\) \{\r?\n.*?^\}", &match)
		throw Error("Missing function: " name)
	functions .= match[0] "`n"
}
testSource := FileRead(A_ScriptFullPath, "UTF-8")
marker := "`n; --- Test body ---"
body := SubStr(testSource, InStr(testSource, marker) + StrLen(marker))
script := A_Temp "\BiubiuProfilesTest-" DllCall("GetCurrentProcessId") ".ahk"
resultFile := script ".log"
try {
	FileAppend("#Requires AutoHotkey v2.0`n" functions body, script, "UTF-8")
	code := RunWait('"' A_AhkPath '" /ErrorStdOut=UTF-8 "' script '" "' resultFile '"', A_ScriptDir, "Hide")
	if FileExist(resultFile)
		FileAppend(FileRead(resultFile, "UTF-8"), "*", "UTF-8")
} finally {
	if FileExist(script)
		FileDelete(script)
	if FileExist(resultFile)
		FileDelete(resultFile)
}
ExitApp(code)

; --- Test body ---
CfgFile := A_Temp "\BiubiuProfilesData-" DllCall("GetCurrentProcessId") ".ini"
Profiles := ["默认", "法师", "弓手"]
CurrentProfile := "法师"
Running := false
Selling := false
Potioning := false
Partying := false
answer := "Yes"
startDuringConfirm := false
prompts := 0
loads := 0
hotkeyUpdates := 0
message := ""
testGui := Gui()
ddlProfile := testGui.Add("DropDownList", "Choose2", Profiles)
try {
	for name in Profiles
		for group in ["Main", "Keys", "Mouse", "SellCoords", "Sell", "Potion", "Party"]
			IniWrite(name, CfgFile, ProfileSection(name, group), "Value")
	IniWrite("legacy", CfgFile, "Main", "Value")
	IniWrite("unrelated", CfgFile, "Profile.法师.Main.extra", "Value")
	SaveProfiles()
	original := FileRead(CfgFile)

	Running := true
	RemoveProfile()
	Assert(prompts = 0 && FileRead(CfgFile) = original, "连点运行中禁止移除")
	Running := false
	Selling := true
	RemoveProfile()
	Assert(prompts = 0 && FileRead(CfgFile) = original, "贩卖运行中禁止移除")
	Selling := false
	Partying := true
	RemoveProfile()
	Assert(prompts = 0 && FileRead(CfgFile) = original, "自动接受组队运行中禁止移除")
	Partying := false
	answer := "No"
	RemoveProfile()
	Assert(prompts = 1 && FileRead(CfgFile) = original && Profiles.Length = 3, "取消确认不改变配置")

	answer := "Yes"
	startDuringConfirm := true
	RemoveProfile()
	Assert(FileRead(CfgFile) = original && Profiles.Length = 3, "确认期间开始任务也禁止移除")
	Running := false
	startDuringConfirm := false
	RemoveProfile()
	Assert(Profiles.Length = 2 && !ProfileExists("法师"), "移除当前配置")
	Assert(CurrentProfile = "默认" && ddlProfile.Text = "默认", "下拉框切换到剩余配置")
	Assert(loads = 1 && hotkeyUpdates = 1, "读取剩余配置并更新热键")
	for group in ["Main", "Keys", "Mouse", "SellCoords", "Sell", "Potion", "Party"] {
		Assert(IniRead(CfgFile, ProfileSection("法师", group), "Value", "missing") = "missing", "删除全部配置分组")
		Assert(IniRead(CfgFile, ProfileSection("弓手", group), "Value") = "弓手", "保留其他角色数据")
	}
	Assert(IniRead(CfgFile, "Main", "Value") = "legacy", "保留旧格式设置")
	Assert(IniRead(CfgFile, "Profile.法师.Main.extra", "Value") = "unrelated", "只删除准确的配置分组")
	Assert(IniRead(CfgFile, "Profiles", "List") = "默认|弓手", "持久化剩余配置列表")
	Profiles := []
	CurrentProfile := "法师"
	LoadProfiles()
	Assert(Profiles.Length = 2 && CurrentProfile = "默认" && !ProfileExists("法师"), "重新加载后不会恢复已移除配置")

	FileSetAttrib("+R", CfgFile)
	RemoveProfile()
	Assert(Profiles.Length = 2 && CurrentProfile = "默认" && ddlProfile.Text = "默认", "文件不可写时保留当前选择")
	Assert(InStr(message, "移除配置失败"), "文件不可写时报告失败")
	FileSetAttrib("-R", CfgFile)
	RemoveProfile()
	Assert(Profiles.Length = 1 && CurrentProfile = "弓手" && ddlProfile.Text = "弓手", "允许移除默认配置并切换")
	before := FileRead(CfgFile)
	previousPrompts := prompts
	RemoveProfile()
	Assert(Profiles.Length = 1 && FileRead(CfgFile) = before && prompts = previousPrompts, "保留最后一个配置")
	FileAppend("Profile removal tests passed.`n", A_Args[1], "UTF-8")
} catch as e {
	FileAppend("FAIL: " e.Message " (line " e.Line ")`n", A_Args[1], "UTF-8")
	ExitApp(1)
} finally {
	testGui.Destroy()
	if FileExist(CfgFile) {
		FileSetAttrib("-R", CfgFile)
		FileDelete(CfgFile)
	}
}
ExitApp(0)

Assert(condition, description) {
	if !condition
		throw Error(description)
}

MsgBox(text, title := "", options := "") {
	global prompts, Running, message
	prompts++
	message := text
	if startDuringConfirm
		Running := true
	return answer
}

LoadConfig(*) {
	global loads
	Assert(IniRead(CfgFile, ProfileSection(CurrentProfile, "Main"), "Value") = CurrentProfile, "读取正确的剩余配置")
	loads++
}

ApplyHotkeys() {
	global hotkeyUpdates
	hotkeyUpdates++
}

SetStatus(text) {
	global message := text
}
