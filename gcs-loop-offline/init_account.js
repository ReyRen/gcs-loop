// Copyright (c) 2025 coze-dev Authors
// SPDX-License-Identifier: Apache-2.0

const registerURL = "http://127.0.0.1:8888/api/foundation/v1/users/register";

export async function initAccount(email, password, send = fetch) {
  if (!email?.trim() || !password) {
    return { ok: false, message: "An email and password are required." };
  }

  let result;
  try {
    const response = await send(registerURL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: email.trim(), password }),
      redirect: "error",
      signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) {
      return { ok: false, message: `Registration failed (HTTP ${response.status}).` };
    }
    result = await response.json();
  } catch {
    return { ok: false, message: "Could not reach the registration API or read its response." };
  }

  const code = result?.code;
  // The native success response does not always include a code field.
  if ((code === undefined || code === 0) && result?.user_info?.user_id) {
    return { ok: true, message: "Loop account and personal workspace created." };
  }
  if (code === 602002002) {
    return { ok: true, message: "Account already exists; its password and workspace were not changed." };
  }
  if (code === 602002008) {
    return { ok: false, message: "This email is not allowed by the site's Loop registration policy." };
  }
  return {
    ok: false,
    message: Number.isInteger(code) && code !== 0
      ? `Registration failed (code ${code}).`
      : "The registration API did not confirm account creation.",
  };
}

if (import.meta.main) {
  const [email, password] = (await new Response(Deno.stdin.readable).text()).split("\n");
  const { ok, message } = await initAccount(email, password);
  if (ok) console.log(message);
  else console.error(message);
  Deno.exit(ok ? 0 : 1);
}
