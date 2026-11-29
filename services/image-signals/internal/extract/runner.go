package extract

import (
	"bytes"
	"context"
	"errors"
	"os/exec"
	"time"
)

const (
	maxStdout = 1 << 20
	maxStderr = 8 << 10
	waitDelay = 2 * time.Second
)

var ErrTimeout = errors.New("command timed out")

type Command struct {
	Path string
	Args []string
	Env  []string
	Dir  string
}

type Output struct {
	Stdout    []byte
	ExitCode  int
	Truncated bool
}

type Runner interface {
	Run(ctx context.Context, cmd Command) (Output, error)
}

type ExecRunner struct{}

func (ExecRunner) Run(ctx context.Context, c Command) (Output, error) {
	cmd := exec.CommandContext(ctx, c.Path, c.Args...)
	cmd.Env = c.Env
	cmd.Dir = c.Dir
	cmd.WaitDelay = waitDelay
	stdout := &limitedBuffer{limit: maxStdout}
	cmd.Stdout = stdout
	cmd.Stderr = &limitedBuffer{limit: maxStderr}
	err := cmd.Run()
	out := Output{Stdout: stdout.buf.Bytes(), Truncated: stdout.truncated}
	if ctx.Err() != nil {
		return out, ErrTimeout
	}
	var exit *exec.ExitError
	if errors.As(err, &exit) {
		out.ExitCode = exit.ExitCode()
		return out, nil
	}
	return out, err
}

type limitedBuffer struct {
	buf       bytes.Buffer
	limit     int
	truncated bool
}

func (b *limitedBuffer) Write(p []byte) (int, error) {
	room := b.limit - b.buf.Len()
	if room <= 0 {
		b.truncated = b.truncated || len(p) > 0
		return len(p), nil
	}
	if len(p) > room {
		b.buf.Write(p[:room])
		b.truncated = true
		return len(p), nil
	}
	b.buf.Write(p)
	return len(p), nil
}
