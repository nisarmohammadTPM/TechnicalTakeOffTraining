# Nithub Learning

Nithub Learning is a responsive learning-management application built with React, TypeScript, Vite, and Supabase. It provides email/password authentication, a published-course catalogue, course previews, free enrollment, a learner library, and persisted lesson progress.

## What is implemented

- Supabase email/password sign-up and sign-in
- Optional sign-up email confirmation and password-reset email flow
- Auth-to-LMS profile synchronization through `auth.users`
- Published-course discovery with category, search, and level filtering
- Featured course presentation and course summary cards
- Course detail view with modules, lessons, learning outcomes, and requirements
- Preview lessons for unauthenticated-course visitors
- Free-course enrollment for authenticated learners
- My Learning view with enrollment status and course completion data
- Learner progress calculations based on mandatory published lessons
- Saved `lesson_progress` records and course `progress_pct` updates
- Responsive desktop and mobile navigation
- Setup and configuration screens when Supabase is not connected
- Trusted YouTube/Vimeo lesson embed rendering

## Technology

| Area | Technology |
| --- | --- |
| Frontend | React 18, TypeScript |
| Build and development | Vite 6 |
| Authentication and data | Supabase Auth and PostgreSQL |
| Styling | Custom responsive CSS |
| Icons | Lucide React |
| Database | PostgreSQL with the `lms` schema |

## Application structure

```text
src/
  App.tsx             Application screens, state, auth flows, and LMS actions
  index.css           Global styles and responsive layouts
  lib/supabase.ts     Supabase client and configuration guard
  main.tsx            React entry point
supabase_lms_setup.sql # Auth trigger, LMS RPC functions, seeds, and grants
nithub_lms_schema.sql  # Complete LMS data model
```

The frontend is intentionally mostly server-data rather than direct-table access. `src/App.tsx` calls five setup RPCs:

| RPC | Access | Purpose |
| --- | --- | --- |
| `get_course_catalog` | Anonymous/authenticated | Returns published courses and catalogue counts |
| `get_course_detail` | Anonymous/authenticated | Returns course modules, previews, and learner-specific progress |
| `get_my_learning` | Authenticated | Returns the learner's enrollment library |
| `enroll_in_free_course` | Authenticated | Enrolls in a published free course |
| `update_lesson_progress` | Authenticated | Validates and saves lesson/course progress |

## Requirements

- Node.js 20.19+ or 22.12+
- npm
- A Supabase project
- Supabase SQL Editor access

## Local setup

1. Install dependencies:

   ```sh
   npm install
   ```

2. Create a local environment file:

   ```sh
   cp .env.example .env.local
   ```

   On Windows PowerShell:

   ```powershell
   Copy-Item .env.example .env.local
   ```

3. Set the following values in `.env.local`:

   ```dotenv
   VITE_SUPABASE_URL=https://YOUR_PROJECT_ID.supabase.co
   VITE_SUPABASE_ANON_KEY=YOUR_SUPABASE_PUBLISHABLE_OR_ANON_KEY
   ```

   Use the browser-safe anon/publishable key. Never place the Supabase service-role key in this repository or any `VITE_` variable.

4. In a new or development Supabase project, run `nithub_lms_schema.sql` once in the Supabase SQL Editor.

   > **Destructive schema reset:** this script drops the entire `lms` schema and recreates it. Do not run it against a database containing LMS data you need to keep.

5. Run `supabase_lms_setup.sql` after the base schema. This script is additive and:
   - Links Supabase Auth user UUIDs to `lms.users`
   - Backfills existing Auth users
   - Creates the restricted LMS RPC functions
   - Adds grants and schema permissions
   - Seeds categories, courses, modules, and lessons

6. In Supabase, open **Project Settings → API → Exposed schemas**, expose `lms`, and save.

7. Configure **Authentication → URL Configuration**:
   - Site URL: `http://localhost:5173`
   - Add `http://localhost:5173/**` to redirect URLs if it is required by the active redirect configuration
   - Add the deployed site URL before production deployment

8. Start the app:

   ```sh
   npm run dev
   ```

   Open the URL printed by Vite, create an account, confirm your email if confirmation is enabled, and explore the seeded free courses.

## Seeded content

The setup script creates three free, self-paced courses:

- AI, Made Practical
- Python for the Curious
- Think Like a Product Builder

Each course includes published modules and lessons. The first lesson and explainer video in every seeded course are marked as previews.

## Database model

`nithub_lms_schema.sql` creates a broad LMS domain under `lms`, including:

- User identity, profiles, roles, media, and organization records
- Categories, courses, modules, lessons, catalogs, and learning paths
- Batches, live sessions, attendance, and learning materials
- Orders, plans, payments, invoices, refunds, and payouts
- Enrollment and lesson-progress records
- Labs, assessments, assignments, projects, certificates, reviews, and discussions
- Notifications, support tickets, CRM leads, placements, and audit records

The original schema currently acts as a full foundation/data model. The browser application uses only the setup RPC surface described above. Many additional LMS tables are provisioned for future features but do not yet have corresponding frontend flows.

## Security and access

- The browser receives only the Supabase URL and anon/publishable key.
- The setup script revokes direct LMS table and sequence access from `anon` and `authenticated`.
- Learner functions use `auth.uid()` to tie actions to the signed-in Supabase user.
- Full lesson content and external URLs are returned only for active/completed enrollments or preview lessons.
- Free enrollment verifies that the course is published and has no price.
- Progress updates require an active enrollment and verify that the lesson belongs to the published course.
- Database secrets and private service credentials must remain outside the frontend.

Before production use, review Row Level Security/RPC requirements for every new database surface and test authorization with anonymous and authenticated accounts.

## Scripts

| Command | Purpose |
| --- | --- |
| `npm run dev` | Start the Vite development server |
| `npm run build` | Run strict TypeScript checks and create `dist/` |
| `npm run preview` | Preview the production build locally |

## Deployment

1. Configure `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` in the deployment environment.
2. Run `npm run build`.
3. Deploy the generated `dist/` directory to a static host.
4. Add the production domain to Supabase Authentication site and redirect URL settings.
5. Verify course catalogue loading, sign-up/sign-in, enrollment, and progress persistence against the production database.

## Current limitations

- Paid-course checkout and payment processing are not implemented. Paid course actions should not be enabled until a server-side payment flow is added.
- The notification bell and support controls are display or external-contact elements only; no notification or support-ticket backend UI is connected yet.
- Learner progress is updated explicitly through the **Complete lesson** action; there is no position tracking for text or embedded video playback.
- Video playback is limited to trusted YouTube-nocookie and Vimeo embed URLs. Private production media should use authenticated streaming or signed URLs with suitable CSP/frame policies.
- `nithub_lms_schema.sql` is a reset-style first-install script, not a migration history. Schema changes after production use should be managed as reviewed migrations.
