package main

import (
 _ "embed"
 "fmt"
 "os"
 "os/exec"
 "path/filepath"
 "syscall"
 "unsafe"

 "golang.org/x/sys/windows/registry"
)

//go:embed AtomicHabit.exe
var application []byte

const keyPath = `Software\Microsoft\Windows\CurrentVersion\Uninstall\AtomicHabitPersonal`

func message(title,text string,flags uintptr) uintptr {
 proc:=syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW");t,_:=syscall.UTF16PtrFromString(title);v,_:=syscall.UTF16PtrFromString(text)
 r,_,_:=proc.Call(0,uintptr(unsafe.Pointer(v)),uintptr(unsafe.Pointer(t)),flags);return r
}
func programDir()(string,error){p:=os.Getenv("LOCALAPPDATA");if p==""{return "",fmt.Errorf("LOCALAPPDATA unavailable")};return filepath.Join(p,"Programs","AtomicHabit"),nil}
func shortcut(app string,remove bool)error{
 const create=`$ErrorActionPreference='Stop'; $w=New-Object -ComObject WScript.Shell; foreach($folder in @($w.SpecialFolders.Item('Desktop'),$w.SpecialFolders.Item('Programs'))){ $s=$w.CreateShortcut((Join-Path $folder 'Atomic Habit.lnk')); $s.TargetPath=$env:ATOMIC_HABIT_EXE; $s.WorkingDirectory=(Split-Path -Parent $env:ATOMIC_HABIT_EXE); $s.Description='Atomic Habit personal tracker'; $s.IconLocation=$env:ATOMIC_HABIT_EXE+',0'; $s.Save() }`
 const del=`$ErrorActionPreference='Stop'; $w=New-Object -ComObject WScript.Shell; foreach($folder in @($w.SpecialFolders.Item('Desktop'),$w.SpecialFolders.Item('Programs'))){ $p=Join-Path $folder 'Atomic Habit.lnk'; if(Test-Path -LiteralPath $p){Remove-Item -LiteralPath $p -Force} }`
 script:=create;if remove{script=del}
 cmd:=exec.Command("powershell.exe","-NoProfile","-NonInteractive","-Command",script)
 cmd.Env=append(os.Environ(),"ATOMIC_HABIT_EXE="+app)
 cmd.SysProcAttr=&syscall.SysProcAttr{HideWindow:true};return cmd.Run()
}
func install(dir string){
 if message("Atomic Habit Setup","Install Atomic Habit for this Windows user?\n\nCreates a desktop and Start menu shortcut. No administrator rights required.",0x00000024)!=6{return}
 if err:=os.MkdirAll(dir,0700);err!=nil{message("Installation failed",err.Error(),0x10);return}
 app:=filepath.Join(dir,"AtomicHabit.exe");uninstall:=filepath.Join(dir,"Uninstall.exe")
 if err:=os.WriteFile(app,application,0755);err!=nil{message("Installation failed","Close Atomic Habit if it is running and retry.\n"+err.Error(),0x10);return}
 self,err:=os.Executable();if err!=nil{message("Atomic Habit","App installed, but could not register uninstaller.",0x30);return}
 raw,err:=os.ReadFile(self);if err!=nil{message("Atomic Habit","App installed, but could not copy uninstaller.",0x30);return}
 if err=os.WriteFile(uninstall,raw,0755);err!=nil{message("Atomic Habit","App installed, but could not copy uninstaller.",0x30);return}
 k,_,err:=registry.CreateKey(registry.CURRENT_USER,keyPath,registry.SET_VALUE)
 if err==nil{
  _=k.SetStringValue("DisplayName","Atomic Habit");_=k.SetStringValue("DisplayVersion","1.1.0");_=k.SetStringValue("Publisher","Atomic Habit Personal")
  _=k.SetStringValue("DisplayIcon",app);_=k.SetStringValue("InstallLocation",dir);_=k.SetStringValue("UninstallString","\""+uninstall+"\" --uninstall");_=k.SetDWordValue("NoModify",1);_=k.SetDWordValue("NoRepair",1);k.Close()
 }
 if err:=shortcut(app,false);err!=nil{message("Atomic Habit installed","Installed to: "+app+"\nCould not create shortcuts. Run AtomicHabit.exe from this folder.",0x30);return}
 if message("Atomic Habit installed","Installation complete. Open Atomic Habit now?",0x24)==6{_ = exec.Command(app).Start()}
}
func uninstall(dir string){
 if message("Remove Atomic Habit","Remove the installed application and shortcuts?\nYour online tracker data and local sign-in profile will not be deleted.",0x24)!=6{return}
 app:=filepath.Join(dir,"AtomicHabit.exe")
 if err:=os.Remove(app);err!=nil&&!os.IsNotExist(err){message("Cannot uninstall","Close Atomic Habit and try again.",0x30);return}
 _=shortcut(app,true);_=registry.DeleteKey(registry.CURRENT_USER,keyPath)
 message("Atomic Habit removed","App and shortcuts removed. The uninstaller file may remain in the installation folder; you can delete that leftover file after closing this dialog.",0x40)
}
func main(){dir,err:=programDir();if err!=nil{message("Atomic Habit Setup",err.Error(),0x10);return};if len(os.Args)>1&&os.Args[1]=="--uninstall"{uninstall(dir);return};install(dir)}
