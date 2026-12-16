package syncengine

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"time"
)

var ErrQuotaExceeded = errors.New("remote storage quota exceeded")

type ProbeResult struct {
	OK                       bool     `json:"ok"`
	Provider                 string   `json:"provider"`
	SupportsList             bool     `json:"supportsList"`
	SupportsIfNoneMatch      bool     `json:"supportsIfNoneMatch"`
	SupportsConditionalWrite bool     `json:"supportsConditionalWrite"`
	SupportsDelete           bool     `json:"supportsDelete"`
	LatencyMs                int64    `json:"latencyMs"`
	Warnings                 []string `json:"warnings,omitempty"`
	Error                    string   `json:"error,omitempty"`
}

// ProbeRemote tests read, write, list, conditional-write, and cleanup inside an isolated prefix.
// Only the probe objects created by this call are deleted.
func ProbeRemote(ctx context.Context, provider string, r RemoteStore) ProbeResult {
	start := time.Now()
	res := ProbeResult{Provider: provider}
	var rnd [6]byte
	_, _ = rand.Read(rnd[:])
	prefix := ".w2o-probe-" + hex.EncodeToString(rnd[:]) + "/"
	objPath := prefix + "probe.bin"
	payload1 := []byte("way2offer-probe-v1")
	payload2 := []byte("way2offer-probe-v2")
	payload3 := []byte("way2offer-probe-v3")
	defer func() {
		_ = r.Delete(ctx, objPath)
		_ = r.Delete(ctx, prefix)
		res.LatencyMs = time.Since(start).Milliseconds()
	}()

	etag1, err := r.PutImmutable(ctx, objPath, payload1)
	if err != nil {
		res.Error = fmt.Sprintf("写入测试对象失败：%v", err)
		return res
	}
	got, readETag, err := r.Get(ctx, objPath)
	if err != nil || !bytes.Equal(got, payload1) {
		res.Error = fmt.Sprintf("读回校验失败：%v", err)
		return res
	}
	if etag1 == "" {
		etag1 = readETag
	}

	// Probe list
	entries, err := r.List(ctx, prefix)
	if err != nil {
		res.Error = fmt.Sprintf("列举目录失败：%v", err)
		return res
	}
	for _, e := range entries {
		if e.Path == objPath {
			res.SupportsList = true
			break
		}
	}
	if !res.SupportsList {
		res.Error = "列举目录未返回刚写入的测试文件，无法可靠启用自动同步"
		return res
	}

	// Probe If-None-Match immutability guard
	if _, err := r.PutImmutable(ctx, objPath, payload2); errors.Is(err, ErrPreconditionFailed) {
		res.SupportsIfNoneMatch = true
	} else {
		res.Warnings = append(res.Warnings, "服务器未强制执行 If-None-Match，将依赖客户端摘要链与读回核验")
	}

	// Probe conditional write (matching vs stale ETag)
	if etag2, err := r.PutConditional(ctx, objPath, payload2, etag1); err == nil {
		if _, err := r.PutConditional(ctx, objPath, payload3, etag1); errors.Is(err, ErrPreconditionFailed) {
			res.SupportsConditionalWrite = true
		} else {
			res.Warnings = append(res.Warnings, "服务器未严格支持 If-Match 条件写，并发克隆检测能力降级")
		}
		_ = etag2
	} else {
		res.Warnings = append(res.Warnings, "服务器不支持 If-Match 条件更新，启用兼容发布模式")
	}

	// Probe delete cleanup
	if err := r.Delete(ctx, objPath); err == nil {
		res.SupportsDelete = true
	} else {
		res.Warnings = append(res.Warnings, "清理测试对象失败，请检查删除权限")
	}

	res.OK = true
	return res
}
