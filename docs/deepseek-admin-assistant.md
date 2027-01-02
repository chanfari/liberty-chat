# DeepSeek assistant for Liberty Chat

This integration adds an administrator-only AI copilot through a Supabase Edge Function.
The DeepSeek API key stays on the server and is never placed in browser or Android code.

## 1. Configure the server secret

Create an API key in the DeepSeek platform, then set it in the existing Supabase project:

```bash
npx supabase@latest secrets set DEEPSEEK_API_KEY="YOUR_DEEPSEEK_API_KEY" --project-ref fjnvqvrsproerlywghge
```

Do not commit the key to GitHub, put it in `index.html`, or send it in chat.

## 2. Deploy the Edge Function

From the repository root, after checking out this branch:

```bash
npx supabase@latest functions deploy liberty-deepseek-assistant --project-ref fjnvqvrsproerlywghge
```

Keep JWT verification enabled. The function independently validates the signed-in user and checks that their UUID exists in `public.liberty_admins` with role `owner` or `admin`.

## 3. Call it from the authenticated admin interface

Use the existing Supabase client after an administrator has signed in:

```js
const { data: { session } } = await db.auth.getSession();
if (!session) throw new Error("Please sign in first.");

const { data, error } = await db.functions.invoke("liberty-deepseek-assistant", {
  body: {
    messages: [
      { role: "user", content: "راجع سبب فشل تسجيل الدخول عبر Google واقترح خطوات آمنة." }
    ]
  }
});
if (error) throw error;
console.log(data.answer);
```

Only send the conversation messages needed for the current support request. Do not send passwords, OAuth client secrets, service-role keys, or private member information.

## 4. Admin dashboard

The `admin.html` dashboard now has a **مساعد DeepSeek AI** tab. It uses the existing signed-in Supabase client to invoke `liberty-deepseek-assistant`, shows the model response, and keeps a short conversation in page memory only. It does not persist chat history or execute suggested database/admin actions. The UI is available after the dashboard changes are merged and published.

## 5. Current scope and safety

- Supports Arabic, French, and English responses.
- Uses the DeepSeek Chat API on the server.
- Only the authenticated owner (`liberty_admins.role = owner`) can call it; admins, moderators, and regular users receive HTTP 403.
- Accepts 1–12 user/assistant messages, each up to 6,000 characters.
- Limits each owner to 10 requests per rolling 60 seconds per Edge Function isolate; the 11th rapid request returns HTTP 429. This in-memory limiter is best-effort and is not a distributed production-grade quota across multiple isolates.
- The assistant can explain and propose changes; it cannot execute admin actions or database writes.
- The function has request-size limits but production deployments should add per-user rate limiting and usage monitoring before broad rollout.

## 6. Smoke test

After deployment, call the function from the authenticated admin page with a simple request such as `Reply in Arabic with: Liberty Chat AI is connected.`. Verify that a moderator or regular account receives HTTP 403, and that the 11th rapid owner request receives HTTP 429. Confirm no API key appears in browser network responses or repository files.
