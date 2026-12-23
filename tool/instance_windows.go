package main

import (
	"syscall"
	"unsafe"
)

// A named auto-reset event elects the first launcher and queues a wake-up
// even when another double-click arrives before Flutter is ready.
func claim(_ string) (func() bool, func(), error) {
	token, err := syscall.OpenCurrentProcessToken()
	if err != nil {
		return nil, nil, err
	}
	defer token.Close()
	user, err := token.GetTokenUser()
	if err != nil {
		return nil, nil, err
	}
	sid, err := user.User.Sid.String()
	if err != nil {
		return nil, nil, err
	}
	name, err := syscall.UTF16PtrFromString("Local\\CodexShift-" + sid)
	if err != nil {
		return nil, nil, err
	}
	kernel := syscall.NewLazyDLL("kernel32.dll")
	event, _, result := kernel.NewProc("CreateEventW").Call(0, 0, 0, uintptr(unsafe.Pointer(name)))
	if event == 0 {
		return nil, nil, result
	}
	closeEvent := func() { syscall.CloseHandle(syscall.Handle(event)) }
	if result == syscall.ERROR_ALREADY_EXISTS {
		defer closeEvent()
		if ok, _, err := kernel.NewProc("SetEvent").Call(event); ok == 0 {
			return nil, nil, err
		}
		return nil, nil, nil
	}
	return func() bool {
		status, err := syscall.WaitForSingleObject(syscall.Handle(event), syscall.INFINITE)
		return err == nil && status == syscall.WAIT_OBJECT_0
	}, func() {}, nil // The OS closes the primary handle when its waiter exits with the process.
}
