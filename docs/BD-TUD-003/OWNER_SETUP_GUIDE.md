# BD-TUD-003 owner setup guide (Shawn)

These are the steps only you can do, in order. Each takes a few minutes. **Never paste a password,
connection string or key into chat.** They go into Supabase or GitHub settings and nowhere else.
The project ref and the region are not secret, and you can tell me those.

Time needed: about 20 minutes. Cost: $0. Everything stays on free plans.

---

## Part A. Supabase: a free organization and the `usual-dinks-dev` project

### A1. Create the free organization
1. Sign in at https://supabase.com/dashboard.
2. Open the organization switcher (top left, it shows your current organization's name) and choose **New organization**.
3. Fill in:
   - **Name:** `Usual Dinks`
   - **Type:** Personal (or whatever fits; it has no effect on cost)
   - **Plan:** **Free - $0/month**
4. Click **Create organization**. Do **not** add a payment method.

> Why a separate org? Your existing organization is on a paid plan and holds AoEAuthority and other
> businesses. Supabase bills and grants access per organization, so a separate free org keeps the
> Usual Dinks dev project away from those projects and off any bill.
>
> Supabase allows **two free projects per person**, counted across every organization where you are
> an Owner or Admin (paused projects don't count). If Supabase says you've reached the limit,
> stop and tell me. Don't upgrade anything.

### A2. Create the project `usual-dinks-dev`
1. Make sure the switcher now shows **Usual Dinks**, then click **New project**.
2. Fill in:
   - **Project name:** `usual-dinks-dev`
   - **Database password:** click **Generate a password**. Save it in your password manager now.
     If you type one yourself, use only **letters and digits** (24+ characters) so it never needs URL-encoding.
   - **Region:** **East US (North Virginia)** (`us-east-1`). It's the closest Supabase region to Central Florida.
     If it isn't offered, pick **East US (Ohio)** (`us-east-2`).
   - Leave the security and Data API options at their defaults. Don't enable any paid add-on (compute size, IPv4, PITR).
3. Click **Create new project** and wait 1–2 minutes until the dashboard says it's ready.

Free projects can be **paused after a period of inactivity**. Supabase currently says about a week.
Pausing is harmless. Restore it from the dashboard and the deploy workflow will connect again.

### A3. Get the project ref (not secret)
The project ref is the 20-character ID in the dashboard address:
`https://supabase.com/dashboard/project/`**`abcdefghijklmnopqrst`**. It's also under
**Project Settings → General → Project ID**. You'll use it in A5 and B3, and you can tell me it in chat.

### A4. Copy the database connection string (secret)
1. On the project page, click **Connect** at the top.
2. Choose **Session pooler**. Don't choose Direct connection or Transaction pooler.
3. Copy the **URI**. It looks like this:
   `postgresql://postgres.<project-ref>:[YOUR-PASSWORD]@aws-0-us-east-1.pooler.supabase.com:5432/postgres`
4. Replace `[YOUR-PASSWORD]`, including the brackets, with the password from A2. Keep the result
   in your password manager. It goes into GitHub in B3 and nowhere else.

**Why the session pooler?** GitHub's hosted runners only have IPv4. Supabase's direct connection
(`db.<ref>.supabase.co`) is IPv6-only unless you buy the IPv4 add-on. The session pooler is IPv4,
free, and supports migrations. The transaction pooler (port 6543) isn't suitable for migrations.
The deploy workflow checks all of this and refuses anything that isn't a session-pooler string for this exact project.

### A5. Copy the publishable key (public, but still goes into settings, not chat)
**Project Settings → API Keys**. Copy the **Publishable key** (`sb_publishable_...`). If the page
offers only legacy keys, use the **anon** key. **Never** copy the secret key or the `service_role` key anywhere.

### A6. Authentication settings for the dev project
These are listed in full with reasons in `02_AUTHENTICATION_CONFIGURATION.md`. The short version is below.

**Authentication → Sign In / Providers**
- **Email:** enabled. **Confirm email:** ON. **Secure email change:** ON. **Secure password change:** ON.
- **Allow new users to sign up:** ON. Players need accounts, and club membership is still invitation-only in the database.
- **Allow anonymous sign-ins:** OFF.
- **Phone, Google, Apple and every other provider:** OFF.

**Authentication → Sign In / Providers → Email → Password requirements** (or **Authentication → Policies**, depending on the dashboard version)
- **Minimum password length:** 10
- **Password requirements:** lowercase, uppercase letters and digits

**Authentication → URL Configuration**
- **Site URL:** `http://localhost:3000`
- **Redirect URLs:** add exactly these two:
  - `http://localhost:3000/auth/callback`
  - `http://127.0.0.1:3000/auth/callback`
  Add the Readdy preview address later, once we know it, as `https://<preview-host>/auth/callback`.

**Authentication → Emails / SMTP:** leave the built-in email service as it is. It only delivers
to the members of your Supabase organization, which means only you, and at most about 2 emails an hour. So no real player can be emailed from dev.

**Database → Extensions:** after the first deployment, check that **pg_graphql** is OFF. Migration 0009 removes it.
If the hosted platform won't let the migration remove it, the verification step reports it and you turn it off here.

---

## Part B. GitHub: settings for the deploy, seed and verify workflows

### B1. Repository visibility (pending your decision in the thread)
The repo is **public** today. If you choose **private**, do this first:
**Settings → General → Danger Zone → Change repository visibility → Make private**.

What changes on GitHub Free:
- **Public repo:** environment secrets, the `main`-only branch rule and a required reviewer all work for free.
- **Private repo:** those environment features need a paid GitHub plan. So the credential goes in as a
  **repository secret** instead (B4). The workflows still refuse to run except from `main`, by you, with the
  typed project ref and the authorization box ticked.

### B2. Create the `development` environment (public repo)
1. Go to https://github.com/Aoeauthority/usualdinks/settings/environments and click **New environment**.
2. **Name:** `development`, then **Configure environment**.
3. **Required reviewers:** tick it and add yourself (`Aoeauthority`). Leave **Prevent self-review** unticked, since you are the only reviewer.
4. **Deployment branches and tags:** choose **Selected branches and tags** → **Add deployment branch or tag rule** → `main`.
5. Click **Save protection rules**.

### B3. Add the secret and the variables to the environment (public repo)
On the same `development` environment page:
1. **Environment secrets → Add environment secret**
   - **Name:** `SUPABASE_DEV_DB_URL`
   - **Value:** the full session-pooler URI from A4, with your password filled in.
2. **Environment variables → Add environment variable**
   - **Name:** `SUPABASE_DEV_PROJECT_REF`, **Value:** the 20-character ref from A3
3. **Add environment variable** again
   - **Name:** `SUPABASE_DEV_PUBLISHABLE_KEY`, **Value:** the publishable key from A5

### B4. If you made the repo private
Use **Settings → Secrets and variables → Actions** instead of the environment page:
- **Secrets** tab → **New repository secret** → `SUPABASE_DEV_DB_URL`
- **Variables** tab → **New repository variable** → `SUPABASE_DEV_PROJECT_REF`, then `SUPABASE_DEV_PUBLISHABLE_KEY`

Still create the `development` environment (B2 steps 1–2 only). The workflows refer to it by name.

---

## Part C. Merge the pull requests (your approval)

Merge in this order. For each one, use **Create a merge commit**, not "Squash and merge". The PRs are
stacked, and squashing PR #1 would make PR #2 and PR #3 show duplicate changes.

1. **PR #1** (`bd-tud-001/...` → `main`): click **Ready for review**, then **Merge pull request → Create a merge commit**.
2. **PR #2**: open it and click **Edit** next to the title. Change the base to `main` if GitHub hasn't
   already, then wait for the `backend-ci` checks to turn green. Then **Ready for review** → **Create a merge commit**.
3. **PR #3** (BD-TUD-003): same as PR #2.

Merging deploys nothing. `deploy-dev`, `seed-dev` and `verify-dev` start only when you run them by hand.

## Part D. Tell me it's ready
Send a message like: *"usual-dinks-dev is set up, ref abcdefghijklmnopqrst, region us-east-1, secrets
added, PRs merged. Authorized to deploy."* Don't include the password, the connection string or the key.

Before anything runs, I will:
1. Confirm through the Supabase connection that the project sits in a free organization that is
   **not** your paid AoEAuthority organization, and that its ref matches what you told me.
2. Open a one-line PR that adds the ref to the seed allow-list (`supabase/seed/00_guard.sql`), for you to merge.

## Part E. Running the workflows (you click, about 2 minutes each)
**Actions** tab → choose the workflow → **Run workflow** → branch `main` → type the project ref → tick
the authorization box → **Run workflow**. On a public repo, GitHub then asks you to **approve the
`development` deployment**.

1. `deploy-dev`: applies migrations 0001–0007 and 0009, records the environment marker, and verifies the schema.
2. `seed-dev`: loads the fictional dataset, then runs the live API, auth, exposure and statistics checks.
3. `verify-dev`: re-runs every check at any time without changing anything.
