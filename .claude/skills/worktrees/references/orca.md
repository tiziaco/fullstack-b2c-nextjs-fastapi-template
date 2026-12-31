# Orca workspaces

For people who create worktrees with Orca. Nothing here is needed otherwise.

`orca.yaml` at the repo root tells Orca to run `make worktree-setup` when it creates a
workspace and `make worktree-clean` when it deletes one, and to start the agent after
setup has finished. So every Orca workspace starts light, on its own ports; promote it
with `make worktree-init` as the skill says.

- Orca reads `orca.yaml` from the workspace's branch: a branch cut before the file
  existed gets no setup. Merge main into it, then run `make worktree-setup`.
- Orca asks you to approve `orca.yaml` once, and again whenever it changes.
- Orca stops a delete when the archive script fails. `worktree-clean` fails for a
  promoted worktree while Docker is down: start Docker and retry, or choose "Delete
  Anyway" and remove the volume by hand.
- With "Auto-rename branch & worktree" on, Orca renames the branch and the folder after
  the first prompt, so after setup has run. The Compose project keeps its first name on
  purpose, so its database is still found. Restart dev servers that were already running.
- Don't add the env files to Orca's symlink paths. Setup replaces such a link with a copy.
- Orca's scheduled workspace cleanup skips a repository that has an archive script, so
  delete finished workspaces yourself.
