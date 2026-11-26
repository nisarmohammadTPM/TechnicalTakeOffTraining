# Nithub Learning

A polished, responsive LMS starter built with React, TypeScript, Vite, and Supabase. It includes Supabase email/password authentication, a searchable course catalogue, curriculum previews, free-course enrollment, a learner library, and saved lesson/course progress.

## Requirements

- Node.js 20.19+ (or 22.12+) and npm
- A Supabase project

## Run locally

1. Install the project dependencies:

   ```sh
   npm install
   ```

2. Copy `.env.example` to `.env.local` and add your Supabase **Project URL** and **anon/publishable key**. Never use a service-role key in this frontend.

3. In the Supabase SQL Editor, run `nithub_lms_schema.sql` once on a new project. **This original schema drops and recreates the `lms` schema; it permanently removes existing LMS data. Do not rerun it on a database with data you need to keep.**

4. Run `supabase_lms_setup.sql`. It adds the Auth-to-LMS profile trigger, restricted RPC endpoints, and sample courses without dropping the LMS schema.

5. In **Project Settings → API → Exposed schemas**, add `lms` and save. In **Authentication → URL Configuration**, set the local site URL to `http://localhost:5173` and add your production domain when deployed.

6. Review Supabase Authentication email settings. If email confirmation is enabled, new learners must confirm their email before they can sign in.

7. Start the development server:

   ```sh
   npm run dev
   ```

   Create a learner account in the app, confirm the email if requested, and explore the seeded free courses.

## Database and security

The supplied schema uses `lms.users` as the parent for learner records. The setup SQL links each Supabase Auth UUID to `lms.users.id`, keeping the existing foreign keys intact. Browser access is limited to five PostgreSQL RPC functions; the setup grants no direct table or sequence privileges to `anon` or `authenticated`. Course details reveal full lesson content only to enrolled learners (or for explicitly marked preview lessons). Free enrollment checks that a course is published and actually free; progress updates require an active enrollment.

Use the Supabase **anon/publishable** key in the browser. Do not expose the service-role key. Review and test schema changes before using them on a production database.

## Production notes

- Deploy the Vite `dist/` output to any static hosting provider and configure the same two `VITE_` environment variables at build time.
- Configure your production authentication redirect/site URLs in Supabase.
- Paid-course enrollment intentionally routes learners to `hello@nithub.in`; no payment provider or merchant credentials were supplied. Connect a verified server-side payment flow before taking payments.
- Course video playback supports trusted YouTube embed and Vimeo player URLs. Configure suitable CSP/frame policies and store private lesson media behind authenticated streaming or signed URLs before adding protected production video.

## Scripts

- `npm run dev` — local development
- `npm run build` — TypeScript checks and production build
- `npm run preview` — preview the production build
