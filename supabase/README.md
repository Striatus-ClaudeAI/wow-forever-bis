# Online profiles with Supabase (free)

Without this, profiles are kept only in your own browser (test mode). Follow these steps once to share them with friends.

## 1. Create the database
1. Go to https://supabase.com and sign up (free plan).
2. **New project** → any name (e.g. `wow-forever-bis`), set a database password (you will not need it again), and pick the region closest to you.
3. Wait about a minute until the project is ready.

## 2. Create the tables and rules
1. Open `setup.sql` (in this folder) in a text editor.
2. At the bottom, replace:
   - `CHANGE-ME-group-code`: the code your friends type when they create a profile.
   - `CHANGE-ME-admin-password`: your own admin password (8+ characters). It resets forgotten codes and deletes profiles.
3. In Supabase: **SQL Editor → New query**, paste the whole file, and click **Run**. It should say *Success*.
   - Running it again later is safe. To change the codes, edit them and run the file again.
   - Don't keep the real codes in the copy you upload to GitHub. Change them back to the placeholders after running it.

## 3. Connect the page
1. In Supabase: **Project Settings → API** (or **Connect**).
2. Copy the **Project URL** and the **publishable** key (starts with `sb_publishable_`; older projects call it the **anon public** key, starting with `eyJ`). Never use the **secret** / **service_role** key.
3. Paste them into `app/config.js`:
   ```js
   window.BIS_CONFIG = {
     supabaseUrl: 'https://xxxx.supabase.co',
     supabaseAnonKey: 'eyJ...'
   };
   ```
   The anon key is meant to be public. Every check (codes, group code, admin) runs inside the database, so nobody can change a profile without its code.

## 4. Good to know
- **Free projects pause after 7 days without use.** Once the site is on GitHub, a scheduled GitHub job will open the database regularly to keep it awake. Before then, a paused project can be resumed with one click in the Supabase dashboard.
- Profiles made in test mode stay in that browser and are **not** copied online. After connecting, create your profile again. If this browser still has its pre-profile collected items, the "Bring over" option copies them.
- 5 wrong codes lock a profile for 15 minutes.
