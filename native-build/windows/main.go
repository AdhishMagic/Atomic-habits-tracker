package main

import (
 "fmt"
 "os"
 "path/filepath"
 "runtime"
 "syscall"
 "unsafe"

 webview2 "github.com/jchv/go-webview2"
)

const site = "https://atomic-habit-personal-tracker.humblecrown128.chatgpt.site"
func alert(title, content string) {
 u := syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW")
 t, _ := syscall.UTF16PtrFromString(title)
 c, _ := syscall.UTF16PtrFromString(content)
 u.Call(0, uintptr(unsafe.Pointer(c)), uintptr(unsafe.Pointer(t)), 0x00000030)
}
func main() {
 runtime.LockOSThread()
 dir,err:=os.UserConfigDir()
 if err!=nil { alert("Atomic Habit","Cannot locate your user profile folder.");return}
 dir=filepath.Join(dir,"AtomicHabit","WebView2")
 if err=os.MkdirAll(dir,0700);err!=nil{alert("Atomic Habit",fmt.Sprintf("Could not open app profile: %v",err));return}
 // A real Windows app window, not an external browser shortcut.
 // The app does not embed account tokens or expose native RPC bindings.
 w:=webview2.NewWithOptions(webview2.WebViewOptions{
  Debug:false,AutoFocus:true,DataPath:dir,
  WindowOptions:webview2.WindowOptions{Title:"Atomic Habit — Web-Slinger Edition",Width:1260,Height:850,Center:true,IconId:1},
 })
 if w==nil{alert("Atomic Habit","Microsoft Edge WebView2 Runtime is required. Download it from developer.microsoft.com/en-us/microsoft-edge/webview2/ and reopen the app.");return}
 defer w.Destroy()
 w.SetSize(780,540,webview2.HintMin)
 w.Navigate(site+"/?native=windows")
 w.Run()
}
