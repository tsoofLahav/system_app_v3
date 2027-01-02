# Development workflow

- **Working directory** — Use `/Users/tsoof/dev/system_app` on `main` for edits, tests, commits and builds. If a chat starts in a linked worktree, switch to the original checkout before editing. Use a separate worktree only when the user explicitly requests one. Follow the [checkout and release checks](DEVELOPMENT.md#checkout-and-release-checks).

- **Simple changes** — Skip both architecture skills and diagrams. Update only the relevant text file, such as the tool list, if the change makes it outdated. Otherwise, skip documentation updates.
- **Complex changes** — When changing unit responsibilities, contracts, stored data or workflows across units, use [$plan-with-architecture](.agents/skills/plan-with-architecture/SKILL.md) before editing and [$update-architecture-docs](.agents/skills/update-architecture-docs/SKILL.md) during implementation.
- **Verification** — Follow [DEVELOPMENT.md](DEVELOPMENT.md) for testing and deployment when applicable.
