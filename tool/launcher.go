// Codex Shift's native entry point. Only the current process owns this tree.
package main

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	_ "embed"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
)

//go:embed payload.zip
var payload []byte

var digest string

func extract(dir string) error {
	archive, err := zip.NewReader(bytes.NewReader(payload), int64(len(payload)))
	if err != nil {
		return err
	}
	root, err := os.OpenRoot(dir)
	if err != nil {
		return err
	}
	defer root.Close()
	for _, member := range archive.File {
		name, err := filepath.Localize(member.Name)
		if err != nil || !filepath.IsLocal(name) {
			return os.ErrInvalid
		}
		if err := root.MkdirAll(filepath.Dir(name), 0700); err != nil {
			return err
		}
		if err := unpack(root, name, member); err != nil {
			return err
		}
	}
	return nil
}

func unpack(root *os.Root, name string, member *zip.File) error {
	src, err := member.Open()
	if err != nil {
		return err
	}
	defer src.Close()
	if member.Mode()&os.ModeSymlink != 0 {
		link, err := io.ReadAll(src)
		if err != nil || filepath.IsAbs(string(link)) ||
			!filepath.IsLocal(filepath.Join(filepath.Dir(name), string(link))) {
			return os.ErrInvalid
		}
		return root.Symlink(string(link), name)
	}
	if !member.Mode().IsRegular() {
		return os.ErrInvalid
	}
	dst, err := root.OpenFile(name, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600|member.Mode().Perm()&0100)
	if err != nil {
		return err
	}
	_, err = io.Copy(dst, src)
	closeErr := dst.Close()
	if err != nil {
		return err
	}
	return closeErr
}

func launch() error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	self, err = filepath.EvalSymlinks(self)
	if err != nil {
		return err
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(cache, 0700); err != nil {
		return err
	}
	wait, release, err := claim(cache)
	if err != nil || wait == nil {
		return err
	}
	defer release()
	if fmt.Sprintf("%x", sha256.Sum256(payload)) != digest {
		return os.ErrInvalid
	}
	dir, err := os.MkdirTemp(cache, "shift-"+digest[:12]+"-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(dir)
	if err = extract(dir); err != nil {
		return err
	}
	entry := map[string]string{
		"darwin":  "Codex Shift.app/Contents/MacOS/Codex Shift",
		"windows": "codex_shift.exe",
		"linux":   "codex_shift",
	}[runtime.GOOS]
	args, err := json.Marshal(os.Args[1:])
	if err != nil {
		return err
	}
	app := exec.Command(filepath.Join(dir, entry), os.Args[1:]...)
	app.Env = append(os.Environ(), "CODEX_SHIFT_DIR="+filepath.Dir(self), "CODEX_SHIFT_ARGS="+string(args))
	if runtime.GOOS == "darwin" && os.Getenv("CODEX_HOME") == "" {
		app.Env = append(app.Env, "CODEX_HOME="+filepath.Join(os.Getenv("HOME"), ".codex"))
	}
	app.Stdout, app.Stderr = os.Stdout, os.Stderr
	input, err := app.StdinPipe()
	if err != nil {
		return err
	}
	if err := app.Start(); err != nil {
		return err
	}
	if os.Getenv("CODEX_SHIFT_TEST_DIR") != "" {
		fmt.Fprintln(os.Stdout, "launcher-ready")
	}
	go func() {
		for wait() {
			if _, err := input.Write([]byte{1}); err != nil {
				return
			}
		}
	}()
	return app.Wait()
}

func main() {
	if err := launch(); err != nil {
		if status, ok := err.(*exec.ExitError); ok && status.ExitCode() > 0 {
			os.Exit(status.ExitCode())
		}
		fmt.Fprintln(os.Stderr, "Codex Shift could not start. Check package integrity and cache permissions.")
		os.Exit(1)
	}
}
