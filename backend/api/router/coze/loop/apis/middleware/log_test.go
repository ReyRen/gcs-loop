// Copyright (c) 2025 coze-dev Authors
// SPDX-License-Identifier: Apache-2.0

package middleware

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/cloudwego/hertz/pkg/app"
	"github.com/cloudwego/hertz/pkg/protocol"
	"github.com/cloudwego/hertz/pkg/protocol/consts"
	"github.com/stretchr/testify/assert"

	"github.com/coze-dev/coze-loop/backend/pkg/lang/ptr"
	"github.com/coze-dev/coze-loop/backend/pkg/logs"
)

func TestAccessLogMW(t *testing.T) {
	tests := []struct {
		name           string
		statusCode     int
		responseBody   string
		expectedLog    string
		expectedHeader string
	}{
		{
			name:           "success response",
			statusCode:     http.StatusOK,
			responseBody:   `{"data":"test"}`,
			expectedHeader: "X-Tt-Logid",
		},
		{
			name:           "bad request",
			statusCode:     http.StatusBadRequest,
			responseBody:   `{"code":400,"msg":"bad request"}`,
			expectedHeader: "X-Tt-Logid",
		},
		{
			name:           "internal server error",
			statusCode:     http.StatusInternalServerError,
			responseBody:   `{"code":500,"msg":"internal error"}`,
			expectedHeader: "X-Tt-Logid",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			ctx := &app.RequestContext{}
			ctx.Request = ptr.From(protocol.AcquireRequest())
			ctx.Response = ptr.From(protocol.AcquireResponse())

			ctx.Request.SetRequestURI("/test")
			ctx.Request.Header.SetMethod(consts.MethodGet)
			ctx.Request.SetBodyString("")

			ctx.Response.SetStatusCode(tt.statusCode)
			ctx.Response.SetBodyString(tt.responseBody)

			c, cancel := context.WithTimeout(context.Background(), time.Second)
			defer cancel()

			assert.NotPanics(t, func() {
				AccessLogMW()(c, ctx)
			})
		})
	}
}

type credentialAccessRecorder struct {
	logs.Logger
	entries []string
}

func (l *credentialAccessRecorder) CtxError(_ context.Context, format string, args ...interface{}) {
	l.entries = append(l.entries, fmt.Sprintf(format, args...))
}

func (l *credentialAccessRecorder) CtxWarn(ctx context.Context, format string, args ...interface{}) {
	l.CtxError(ctx, format, args...)
}

func (l *credentialAccessRecorder) CtxDebug(ctx context.Context, format string, args ...interface{}) {
	l.CtxError(ctx, format, args...)
}

func TestCredentialAccessLogsKeepStatusOnly(t *testing.T) {
	original := logs.DefaultLogger()
	recorder := &credentialAccessRecorder{Logger: original}
	logs.SetLogger(recorder)
	t.Cleanup(func() { logs.SetLogger(original) })

	for _, tt := range []struct {
		path string
		body string
	}{
		{"register", `{"code":602002002,"msg":"fixture-response"}`},
		{"login_by_password", `{"token":"fixture-response"}`},
		{"reset_password", `{"code":0}`},
	} {
		ctx := &app.RequestContext{}
		ctx.Request.SetRequestURI("/api/foundation/v1/users/" + tt.path + "?value=fixture-query")
		ctx.Request.Header.SetMethod(consts.MethodPost)
		ctx.Request.SetBodyString(`{"password":"fixture-password"}`)
		ctx.Response.SetStatusCode(http.StatusOK)
		ctx.Response.SetBodyString(tt.body)
		AccessLogMW()(context.Background(), ctx)
	}

	output := strings.Join(recorder.entries, "\n")
	assert.Contains(t, output, "code=602002002")
	assert.Contains(t, output, "/api/foundation/v1/users/login_by_password")
	assert.NotContains(t, output, "fixture-query")
	assert.NotContains(t, output, "fixture-password")
	assert.NotContains(t, output, "fixture-response")
}
