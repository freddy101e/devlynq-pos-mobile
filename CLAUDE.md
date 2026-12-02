# CLAUDE.md — DevLynq POS mobile app

The same instructions are in `AGENTS.md` (read by Codex and other tools). Keep both in sync.

## Start here

Before starting any task in this repository, read:

1. `HANDOFF.md`: where the app stands right now (version, what is live, signing, what is pending, the owner's rules).
2. `README.md`: screens, printing, how to run, build and release.
3. For anything that touches the server API, also read the web POS repository's `HANDOFF.md` and `DEVLYNQ_POS_GUIDE.md`, one folder up at `C:\wamp64\www\mixsip-studio`. That is a separate repository; commit there separately.

Naming rule: the app is "DevLynq POS". Never add the web POS's original upstream product name (code, files, docs, UI).

Secrets: never commit `android/key.properties` or `*.jks`. The signing key lives in `%USERPROFILE%\.devlynq`.

## Keep the handoff current (owner rule)

Update `HANDOFF.md` in the same commit as each finished piece of work: the date, the version, what was done, and the pending list. Don't wait until hand-off.

## Before handing off

1. Delete temp files you created.
2. Commit (`git status` clean). Push only when the owner says so.
3. Update `HANDOFF.md` here, and the web POS `HANDOFF.md` if the server side changed.
