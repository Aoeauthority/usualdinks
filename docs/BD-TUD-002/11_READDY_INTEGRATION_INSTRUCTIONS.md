# 11 · Readdy Integration Instructions

BD-TUD-002 · December 10, 2026 · Claude Code
**Status: ready to apply once `usual-dinks-dev` exists.** Until then, apply nothing; the preview keeps its demo data.

## 0. Ground rules for Readdy

- Readdy owns pages, components, styling, navigation and UX. Keep the design exactly as it is.
- Copy the files in §1 **verbatim**. Do not rewrite, "improve" or regenerate them. If a change is needed, ask for it; the canonical copies live in `Aoeauthority/usualdinks/contract/frontend/`.
- **Do not** use Readdy's Supabase integration to create tables, policies, functions or storage. The database is managed only through migrations in `usualdinks`.
- **Never** connect Readdy's GitHub Push to `Aoeauthority/usualdinks`. A Push replaces the whole repository.
- Keep the global `<meta name="robots" content="noindex, nofollow">` in `index.html`.
- Never paste a secret or service_role key anywhere in Readdy.

## 1. Files to add or replace (exact)

| Action | Frontend path | Copy from `usualdinks` |
|---|---|---|
| Add | `src/lib/supabase.ts` | `contract/frontend/src/lib/supabase.ts` |
| Add | `src/data/dataSource.ts` | `contract/frontend/src/data/dataSource.ts` |
| Add | `src/data/errors.ts` | `contract/frontend/src/data/errors.ts` |
| Replace | `src/data/repository.ts` | `contract/frontend/src/data/repository.ts` |
| Add | `src/data/adapters/supabase.ts` | `contract/frontend/src/data/adapters/supabase.ts` |
| Add | `src/data/adapters/demo.ts` | `contract/frontend/src/data/adapters/demo.ts` |
| Replace | `src/hooks/useClubData.ts` | `contract/frontend/src/hooks/useClubData.ts` |
| Add | `.env.example` | `contract/frontend/.env.example` |

No package changes (`@supabase/supabase-js` 2.57.4 is already installed).

## 2. Environment / preview configuration

Set in Readdy's environment settings for the preview (all values are public):

```
VITE_SUPABASE_URL=https://<usual-dinks-dev ref>.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=<publishable key from the dev project's API Keys page>
VITE_LEAGUE_SLUG=usual-dinks
VITE_DATA_SOURCE=supabase
```

Then tell Claude Code the preview URL so its `/auth/callback` can be added to the dev redirect allow-list.

## 3. Page changes Readdy makes (design-preserving)

`useClubData()` keeps every field pages use today and adds `status`, `error`, `retry`.

1. **Loading:** while `status === 'loading'`, show a skeleton in place of each data section (not the empty-state text).
2. **Error:** when `status === 'error'`, show a small panel in the page's existing style:
   - `error.kind` `unauthorized` or `not_found` → "This club's pages are for members. Sign in with your invited account." + link to `/sign-in`
   - `network` → "We can't reach the server right now." + **Try again** button calling `retry()`
   - `rate_limited` → "Too many requests. Please try again in a minute."
   - anything else → "Something went wrong." + **Try again**
3. **Empty:** existing empty states unchanged (`status === 'ready'` with no rows).
4. **Demo banner:** in `src/components/feature/Layout.tsx` and anywhere else, replace `CLUB.demoMode` with `isDemo` from `useClubData()`. Then set `demoMode: false` in `src/config/club.ts` (it no longer controls data).
5. **Standings ties:** update `computeStandings()` in `src/lib/stats.ts` so players with identical win %, average differential and games share a rank (1, 1, 3 …), matching the database (see 10 §3).

## 4. Verification checklist (Readdy preview)

- [ ] Signed out, `/standings` shows the members-only message, not demo data and not an empty table.
- [ ] Signed in as a member (on remote dev, `@example.test` mail is undeliverable, so Shawn uses his own address, invited to the demo league as a member), standings show 8 ranked players identical to today's demo numbers (Alpha #1 6-3 2.33 … Echo #8 1-8 −2.67).
- [ ] Player profiles, partners, head-to-head and match history show the same numbers as the demo.
- [ ] Turning off the network shows the error panel with **Try again**; it never shows demo data.
- [ ] No demo banner when `VITE_DATA_SOURCE=supabase`.
- [ ] `index.html` still contains `noindex, nofollow`.
- [ ] Browser devtools → Network: requests go to `…supabase.co/rest/v1/…` with the publishable key only.
- [ ] Claude Code runs the secret scan on the built `out/` folder before any deployment.
