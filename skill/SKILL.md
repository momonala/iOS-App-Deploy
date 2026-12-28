---
name: ios-deploy
description: Builds the user's own iOS apps (Hub, Trace, Urban Sports Club, FiidoRide and others) and installs them on their iPhone with the `ios-deploy` command. Use when asked to deploy or install an app on the phone, deploy a branch or worktree, check what is deployed, explain a failed deploy, or fetch crash reports. Not for Raspberry Pi projects, which use `deploy`.
---

# ios-deploy

Deploy only when the user asks. Finishing an edit is not a request.

```bash
ios-deploy status                   # app ids, installed versions, commits not deployed
ios-deploy run hub                  # build the main checkout and install; exit 0 means installed
ios-deploy run hub --source PATH    # build a worktree instead
ios-deploy log hub                  # why the last run failed; --full for the build log
ios-deploy crashes hub              # list crash reports, copy the newest here
ios-deploy doctor                   # check phone, signing and tools
```

- In a worktree, always pass `--source`, or the user gets the app without your change.
- Uncommitted changes are built too, including another agent's. Check `git status` first and tell the user.
- `--launch` takes over the phone's screen. Use it only when asked.
- Errors print a fix. For a build error, fix the code and run again. For an unreachable phone, signing or
  account problem, tell the user instead of retrying.
- To add an app, see Configuration in `~/code/projects/iOS-App-Deploy/README.md`.
