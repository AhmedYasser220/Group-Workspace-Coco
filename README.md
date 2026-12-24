# ☕ Cocoa Quest

A cozy winter task tracker for friends. Finish a task, and a gift appears in the room. 🎁

> A vibe-coded fun project, built in under an hour with help from Claude.

**Live:** `https://ahmedyasser220.github.io/Group-Workspace-Coco/`

![The Cocoa Quest room](screenshot.png)

## What's inside

- 🎄 A pixel-art room with snow, a fireplace and a huge mug of hot chocolate
- 🎁 Every finished task adds a gift and earns 10 points
- 🏆 Leaderboard and overview board for up to 10 friends
- 🤫 A mystery present: the team creator hides a reward, and it opens when everyone hits the goal
- 🏇 A second scene, a rich wooden stable: feed, pet, lift and ride a black Persian horse and a white horse
- 📝 A private task backlog: drag a task to Finished when it's done
- ⏱️ A wall clock that opens a Pomodoro, countdown, stopwatch or plain clock
- 💬 Little characters that say your sentences
- 🖐️ Drag friends and gifts, shake the tree, close the curtains and blow out candles

## Built with

HTML, CSS and JavaScript (no frameworks) · Supabase (Postgres) · GitHub Pages

PINs are stored hashed, the tables are locked behind database functions, and members can't read the reward before it opens.

## How to play

1. Join with the invite code, a nickname and a PIN. The first to join is the creator 👑
2. Tap the **notebook** to log a task
3. Tap the **present**, **trophy**, **sign** and **board** to explore

## Run your own

To just try it, download `index.html` and `config.js` and open `index.html` (demo mode, saved in your browser).

To play with friends:

1. Create a free [Supabase](https://supabase.com) project.
2. In **SQL Editor**, run `setup.sql`, `update.sql`, then `update3.sql`, `update4.sql`, `update5.sql` and `update6.sql`. Change the invite code in `setup.sql` before running it.
3. Put your Project URL and **publishable** (anon) key in `config.js`. Never use the secret key.
4. Upload the files to GitHub and turn on **Settings → Pages**.

Keep your real invite code out of the repository.

To name the horses, add this line to `config.js`:
`window.CQ_CONFIG.horses = {black: "Name", white: "Name"};`

## Good to know

It runs on the honor system and is meant for a small group of friends, so don't put private details in your tasks.
