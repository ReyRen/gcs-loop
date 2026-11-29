// Copyright (c) 2025 coze-dev Authors
// SPDX-License-Identifier: Apache-2.0

import { initAccount } from "./init_account.js";

function equal(actual, expected) {
  if (actual !== expected) throw new Error("Unexpected account setup result.");
}

Deno.test("registers through the app loopback and does not return its token", async () => {
  const email = "offline@example.test";
  const password = 'fixture with "quote" and \\ slash';
  let requests = 0;
  const result = await initAccount(email, password, (url, options) => {
    requests++;
    equal(url, "http://127.0.0.1:8888/api/foundation/v1/users/register");
    equal(options.method, "POST");
    equal(options.redirect, "error");
    equal(JSON.parse(options.body).email, email);
    equal(JSON.parse(options.body).password, password);
    return Response.json({ user_info: { user_id: "25" }, token: "test-session-token" });
  });
  equal(requests, 1);
  equal(result.ok, true);
  equal(result.message.includes("test-session-token"), false);
});

Deno.test("existing account is kept without making a second request", async () => {
  let requests = 0;
  const result = await initAccount("offline@example.test", "fixture", () => {
    requests++;
    return Response.json({ code: 602002002 });
  });
  equal(requests, 1);
  equal(result.ok, true);
  equal(result.message.includes("were not changed"), true);
});

Deno.test("registration restrictions and API errors do not expose the response body", async () => {
  for (const code of [602002008, 602000801]) {
    const result = await initAccount("offline@example.test", "fixture", () =>
      Response.json({ code, msg: "response-with-sensitive-content" })
    );
    equal(result.ok, false);
    equal(result.message.includes("response-with-sensitive-content"), false);
  }
});

Deno.test("empty input is rejected before the registration call", async () => {
  let contacted = false;
  const result = await initAccount("", "", () => {
    contacted = true;
    return Response.json({});
  });
  equal(contacted, false);
  equal(result.ok, false);
});

Deno.test("invalid JSON and empty success responses cannot report account creation", async () => {
  for (const response of [new Response("bad response"), Response.json({ code: 0 })]) {
    const result = await initAccount("offline@example.test", "fixture", () => response);
    equal(result.ok, false);
  }
});
