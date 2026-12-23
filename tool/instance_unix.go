//go:build linux || darwin

package main

import (
	"errors"
	"os"
	"path/filepath"
	"syscall"
	"time"
)

// The kernel drops the lock on exit, including abnormal termination. Neither
// the permanent lock inode nor the FIFO contains any account information.
func claim(cache string) (func() bool, func(), error) {
	dir := filepath.Join(cache, "codex-shift")
	if err := os.Mkdir(dir, 0700); err != nil && !os.IsExist(err) {
		return nil, nil, err
	}
	info, err := os.Lstat(dir)
	if err != nil || !info.IsDir() || info.Mode().Perm()&0077 != 0 ||
		info.Sys().(*syscall.Stat_t).Uid != uint32(os.Getuid()) {
		return nil, nil, os.ErrPermission
	}
	lock, err := os.OpenFile(filepath.Join(dir, "instance.lock"), os.O_CREATE|os.O_RDWR|syscall.O_NOFOLLOW, 0600)
	if err != nil {
		return nil, nil, err
	}
	path := filepath.Join(dir, "activate")
	if err := syscall.Mkfifo(path, 0600); err != nil && !os.IsExist(err) {
		lock.Close()
		return nil, nil, err
	}
	info, err = os.Lstat(path)
	if err != nil || info.Mode()&os.ModeNamedPipe == 0 {
		lock.Close()
		return nil, nil, os.ErrInvalid
	}
	for i := 0; i < 100; i++ {
		err = syscall.Flock(int(lock.Fd()), syscall.LOCK_EX|syscall.LOCK_NB)
		if err == nil {
			reader, err := syscall.Open(path, syscall.O_RDWR|syscall.O_NOFOLLOW, 0)
			if err != nil {
				lock.Close()
				return nil, nil, err
			}
			return func() bool {
					var batch [128]byte
					n, err := syscall.Read(reader, batch[:])
					return n > 0 && err == nil
				}, func() {
					// Leave the blocking reader to process teardown.
					lock.Close()
				}, nil
		}
		if !errors.Is(err, syscall.EWOULDBLOCK) {
			break
		}
		// The other launcher may still be opening its reader.
		fd, openErr := syscall.Open(path, syscall.O_WRONLY|syscall.O_NONBLOCK|syscall.O_NOFOLLOW, 0)
		if openErr == nil {
			_, err = syscall.Write(fd, []byte{1})
			syscall.Close(fd)
			lock.Close()
			return nil, nil, err
		}
		time.Sleep(20 * time.Millisecond)
	}
	lock.Close()
	return nil, nil, err
}
