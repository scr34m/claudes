# Claudes

A lightweight native macOS wrapper around the [Claude Code](https://claude.com/claude-code) CLI: tabs, a status bar, quick-action buttons, recent folders, and a sidebar with sessions and configuration.

## Credits

The behavior and look of this app are based on [Caudex](https://caudex.dev) (`com.caudex.dev`). Claudes reimplements the parts of it we use day to day as a smaller native Swift app.

## Features

- Status bar with context usage, cost, model, tokens, duration, changed lines and rate limits, per tab
- Tabs that show whether Claude is working, waiting for input or done
- Quick buttons: `esc`, mode switch, `/clear`, `/compact`, `/model`, `/effort`, `/resume`, `/remote-control`
- Profiles: open a folder with any Claude config folder (`CLAUDE_CONFIG_DIR`), so several Claude accounts can be used side by side; `~/.claude-*` folders are found automatically, others can be added
- Recent folders, unlimited, one entry per folder and profile, each one removable
- Sidebar with the folder's past sessions (click to resume) and its hooks, permissions, MCP servers, skills, agents and plugins
- Remote Control support (`claude --remote-control`)
- Forces a UTF-8 locale so accented characters display correctly when the app is launched from Finder

## Build

```sh
./build.sh           # builds build/Claudes.app
./build.sh install   # also copies it to ~/Applications
```

Requires macOS 14+ and the `claude` CLI on the login shell's `PATH`.
