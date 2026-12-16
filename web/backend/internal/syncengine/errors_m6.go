package syncengine

import (
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"syscall"
	"time"
)

var (
	ErrEpochChanged      = errors.New("远端仓库已重建（epoch 变更），已保留本机修改，请重新核对连接")
	ErrFolderUnavailable = errors.New("同步文件夹不可用或已卸载，已保留待发送记录")
)

// RateLimitError wraps ErrRateLimited while preserving the server's Retry-After duration.
type RateLimitError struct {
	RetryAfter time.Duration
	StatusCode int
}

func (e *RateLimitError) Error() string {
	if e.RetryAfter > 0 {
		return fmt.Sprintf("远端存储限流（HTTP %d），请在 %s 后重试", e.StatusCode, e.RetryAfter.Round(time.Second))
	}
	return fmt.Sprintf("远端存储限流（HTTP %d），请稍后重试", e.StatusCode)
}

func (e *RateLimitError) Unwrap() error { return ErrRateLimited }

func parseRetryAfter(val string, now time.Time) time.Duration {
	s := strings.TrimSpace(val)
	if s == "" {
		return 0
	}
	if secs, err := strconv.Atoi(s); err == nil && secs > 0 {
		return time.Duration(secs) * time.Second
	}
	if t, err := http.ParseTime(s); err == nil {
		if d := t.Sub(now); d > 0 {
			return d
		}
	}
	return 0
}

func RetryAfterDuration(err error) time.Duration {
	var rl *RateLimitError
	if errors.As(err, &rl) {
		return rl.RetryAfter
	}
	return 0
}

func mapLocalIOError(err error) error {
	if err == nil {
		return nil
	}
	if errors.Is(err, syscall.ENOSPC) || errors.Is(err, syscall.EDQUOT) {
		return fmt.Errorf("%w: %v", ErrQuotaExceeded, err)
	}
	return err
}
