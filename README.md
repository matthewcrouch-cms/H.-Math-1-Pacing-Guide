# Honors Math 1 Spring 2027 Pacing Guide

A calendar and day-by-day view of the Honors Math 1 spring pacing plan, with editing for teachers.

- **Students:** the site's main link. Read-only calendar and day-by-day list; today is highlighted.
- **Teachers:** add `?view=teacher` to the link and sign in with your **Math 1 EOC Review** email and password. Then you can:
  - drag a lesson onto another class day (everything after it shifts to fit)
  - select a day to mark no school, pin an event, add a note, insert a flex day, or move a lesson (works on touchscreens)
  - reorder lessons or whole unit blocks on **Lesson order**
  - change dates, days off, events, notes and units on **School days**
  - see every saved version and restore one on **History**

Changes stay on your screen until you click **Save for everyone**. If another teacher saved while you were editing, the page asks you to load their version first, so nobody's changes are overwritten.

## Where the data lives

The plan is stored in the **Math 1 EOC Review** Supabase project, in the `pace_versions` table (one row per saved version). Teacher logins and the department no-school days come from that same project; lessons skip those no-school days automatically.

## One-time setup

In the Math 1 EOC Review Supabase project: **SQL Editor → New query**, paste all of [`supabase/pacing.sql`](supabase/pacing.sql), click **Run**. It adds one table and a few functions, changes nothing else, and is safe to re-run. It also adds the starting spring plan if there isn't one yet.

The Google Sheet "Honors Math 1 Spring 2027 Pacing" was the earlier version of this guide and is no longer read by the page.
