// Copyright (c) 2025 coze-dev Authors
// SPDX-License-Identifier: Apache-2.0
import { useNavigate, useSearchParams } from 'react-router-dom';
import { useState, useEffect, useRef } from 'react';

import { I18n } from '@cozeloop/i18n-adapter';
import { $notification } from '@cozeloop/api-schema';
import { useLogin, useLoginStatus, useRegister } from '@cozeloop/account';
import { Button, Spin, Toast } from '@coze-arch/coze-design';

import { LoginPanel } from '@/components';

const isWujieEnv = () =>
  typeof window !== 'undefined' &&
  Boolean((window as unknown as Record<string, unknown>).__POWERED_BY_WUJIE__);

export function LoginPage() {
  const navigate = useNavigate();
  const login = useLogin();
  const register = useRegister();
  const loginStatus = useLoginStatus();
  const [loading, setLoading] = useState(false);
  const [searchParams] = useSearchParams();
  const autoLoginRef = useRef(false);
  const inWujie = isWujieEnv();

  const onRegister = async (email: string, password: string) => {
    try {
      setLoading(true);
      await register(email, password);
    } finally {
      setLoading(false);
    }
  };

  const onLogin = async (email: string, password: string) => {
    try {
      setLoading(true);
      await login(email, password);
    } finally {
      setLoading(false);
    }
  };

  // URL 参数自动登录：?email=xxx&password=xxx
  useEffect(() => {
    const email = searchParams.get('email');
    const password = searchParams.get('password');
    if (email && password) {
      autoLoginRef.current = true;
      onLogin(email, password);
    }
  }, [searchParams]);

  useEffect(() => {
    const onApiError = (msg: string) => {
      Toast.error({
        className: 'api-error-toast',
        content: (
          <span className="inline-block max-w-[100%] break-all whitespace-normal">
            {msg || I18n.t('register_or_login_failed')}
          </span>
        ),
      });
    };

    $notification.addListener('apiError', onApiError);

    return () => {
      $notification.removeListener('apiError', onApiError);
    };
  }, []);

  useEffect(() => {
    loginStatus === 'logined' && navigate('/');
  }, [loginStatus]);

  if (inWujie) {
    const hasAutoLoginParams = Boolean(
      searchParams.get('email') && searchParams.get('password'),
    );
    return (
      <div className="flex h-screen w-screen flex-col items-center justify-center gap-4">
        {loading || hasAutoLoginParams ? (
          <>
            <Spin spinning size="large" />
            <div className="text-sm coz-fg-secondary">
              正在同步主平台登录状态...
            </div>
          </>
        ) : (
          <>
            <div className="text-sm coz-fg-secondary">
              请通过主平台重新进入提示词工厂
            </div>
            <Button
              color="primary"
              onClick={() => {
                window.location.reload();
              }}
            >
              重新加载
            </Button>
          </>
        )}
      </div>
    );
  }

  return (
    <LoginPanel onLogin={onLogin} onRegister={onRegister} loading={loading} />
  );
}
