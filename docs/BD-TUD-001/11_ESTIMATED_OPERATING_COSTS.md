# 11 · Estimated Operating Costs

**Verified** means read from the vendor's pricing or docs page during this Build Day (Dec 9–10, 2026). **Estimate** means my judgement. Prices change, so re-check before purchasing. Nothing has been purchased.

## 1. Recommended architecture: incremental monthly cost

| Item | Monthly | Basis |
|---|---|---|
| Supabase `usual-dinks-prod`, Micro compute in the **existing Pro org** | **$10** | Verified: Micro $10/mo. The org's Pro base ($25) and $10 compute credit are already used by existing projects. *Assumption:* those credits are fully used today |
| Supabase `usual-dinks-dev` in a **new Free org** | $0 | Verified: Free plan, 2 active projects, pauses after 1 week idle |
| Hostinger web hosting | $0 incremental | Already paid. Plan unknown (see §3) |
| Resend (auth + notification email) | $0 | Verified: free 3,000 emails/mo, 100/day, 3 domains |
| Cloudflare Turnstile | $0 | Estimate: free tier, no account limits expected at this scale |
| GitHub private repos + Actions | $0 | Estimate: free-plan Actions minutes are ample for this CI |
| Domain renewal | ≈ $1–2/mo amortised | Estimate: typical .com renewal $12–20/yr. Check the Hostinger invoice |
| **Total new spend** | **≈ $10–12 / month** | |

If Usual Dinks is moved to **its own Supabase Pro org** (the isolation recommendation in `08` §9): $25 base + $10 Micro − $10 credit = **$25/mo** for one project (verified formula from Supabase's pricing page).

## 2. Optional / conditional

| Item | Cost | When |
|---|---|---|
| Readdy Starter / **Pro** | $25 / **$40 per month** (verified) | Pro is needed only for GitHub sync. Shawn's current plan is unknown |
| Readdy hosting instead of Hostinger | Included in the Readdy plan (1–2 live sites) | Only if Option B is chosen |
| Supabase custom domain (api.<DOMAIN>) | $10/mo (verified) | Not needed |
| Supabase PITR | $100/mo per 7 days (verified) | Not recommended |
| Supabase branching | $0.01344/branch-hour (verified) | Not needed (local + dev project instead) |
| Supabase MAU overage | $0.00325/MAU over 100k (verified) | Not reachable |
| Resend Pro | $20/mo for 50k emails (verified) | Only past 3,000/mo or 100/day |
| Hostinger renewal | Premium $10.99, Unlimited $16.99, Pro $25.99 per month for 12 months (verified, post-promo) | At the current plan's renewal |

## 3. Unknowns that affect cost

- **Hostinger plan:** the Premium plan has **no daily backups** (verified). Unlimited and Pro do. Frontend backups are covered by Git either way.
- **Supabase credit usage:** if the existing org has spare compute credit, prod could cost $0 extra until credits run out.
- **Domain:** whether one or both of `usualdinks.com` / `theusualdinks.com` are owned.

## 4. Scaling outlook (estimate)

At about 20 players, and even at a few hundred, the platform stays on Micro compute and free email tiers. The first realistic cost step is Resend Pro (around 1,500 active email recipients) or Small compute ($15/mo, verified) if many clubs are added.

## Sources

[Supabase pricing](https://supabase.com/pricing) · [Readdy plans](https://docs.readdy.ai/account/plans) · [Hostinger pricing](https://www.hostinger.com/pricing) · [Hostinger Node.js/GitHub support](https://www.hostinger.com/support/1583661-is-node-js-supported-at-hostinger/) · [Resend pricing](https://resend.com/pricing) · [Readdy GitHub integration](https://docs.readdy.ai/integrations/github) · [Readdy Supabase integration](https://docs.readdy.ai/integrations/supabase)
