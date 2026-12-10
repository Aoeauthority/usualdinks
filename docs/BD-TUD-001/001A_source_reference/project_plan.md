# The Usual Dinks — League Platform

## 1. Project Description
Digital home and league management app for The Usual Dinks Pickleball Club (~20 players, Central Florida, Saturday sessions). Long-term goal: reusable multi-club pickleball league platform. The Usual Dinks is tenant #1.

## 2. Page Structure
- `/` Home
- `/schedule` Schedule (Court Dates)
- `/sessions/:id` Session detail
- `/players` Player directory (The Usual Suspects)
- `/players/:slug` Player profile (The Record)
- `/standings` Standings (Most Wanted)
- `/stats` Statistics hub
- `/matches` Match history (Case Files)
- `/dashboard` Player dashboard (demo preview)
- `/about` About
- `/profile`, `/settings`, `/sign-in` Account placeholders (noindex)
- `/privacy`, `/terms` Legal drafts (pending review)

## 3. Core Features
- [x] Brand system, centralized club config (001A)
- [x] Player-facing pages with demo data layer (001A)
- [x] Pure statistics module (records, partners, opponents, H2H, standings) (001A)
- [ ] Database schema, auth, roles (001B)
- [ ] Organizer workflows: sessions, RSVP, matchups, courts, byes, scoring (001B+)
- [ ] Email communications (later)
- [ ] Multi-club tenancy (later)

## 4. Data Model Design
Deferred to Prompt 001B. Frontend types live in `src/types/league.ts` and are not a production schema.

## 5. Backend / Third-party Integration Plan
- Database/Auth: not connected — demo data only (001B)
- Payments, SMS, ratings: out of scope

## 6. Development Phase Plan
### Phase 001A: Brand + player-facing app (current)
### Phase 001B: Backend architecture + organizer workflows
### Phase 002+: Live scoring, matchmaking algorithm, notifications, PWA