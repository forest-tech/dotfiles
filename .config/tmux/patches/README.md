# tmux-pane-tree patch

`tmux-pane-tree.patch` changes [tmux-pane-tree](https://github.com/sandudorogan/tmux-pane-tree)
(base commit on the patch's second line). `.tmux.conf` applies it after TPM loads
the plugin, and skips it when it is already applied.

## What it adds

- **modern theme** (`@tmux_pane_tree_theme modern`): no tree lines. A
  `SESSIONS` heading, sessions and windows by indentation, a faint line between
  sessions, and each agent's status on the line under it.
  - `⌄` / `›`: unfolded / folded session or window. A folded item shows a count
    per status on the right (`◇1 ●2`).
  - A window with one pane (one agent pane with `hide_panes`) shows no pane row;
    its status goes under the window.
  - `@tmux_pane_tree_fold_windows on`: windows start folded, so the sidebar
    lists sessions and windows only, with each window's status counts. Open
    one with `l`, `Space` or a click on `›`; opened windows are kept in
    `@tmux_pane_tree_expanded_windows` (otherwise folded ones are kept in
    `@tmux_pane_tree_collapsed_windows`).
  - The cursor's item, with its status line, gets a full-width background. `▎`
    on the left marks the pane you are on.
- **status colors in the classic theme**: pane rows take the color of their status.
- **status fixes** (both themes): a working Claude shows as running, and `Done`
  / `Waiting` stay until seen, plus a while (see Statuses).
- **sidebar out of synchronize-panes**: the sidebar pane sets
  `synchronize-panes off` for itself, so with `prefix + a` on, the keys you type
  (arrow keys for shell history, `j`, `k`) no longer move the sidebar too.
- **faster redraw after a focus change**: the focus hook signals the sidebar,
  which otherwise waited for its 2-second refresh, and a refresh reads the
  plugin's options with one `show-options -g` instead of one call each. A pane
  switch shows in the sidebar in about 0.3 s instead of 1.4–2 s.

`@tmux_pane_tree_theme classic` (or unset) brings back the plugin's tree view.

## Statuses

The patch only shows what the plugin detects, for Codex and Claude Code: agent
hooks, pane titles and the agent's screen. Idle or unknown panes have no status
line. Claude keeps its ✳ title while it runs tools, so the patch also takes
"esc to interrupt" in Claude's footer as running (the plugin itself drops a
running state under a ✳ title as stale).

`Done` and `Waiting` stay until you have seen them, then for 30 more seconds
(`@tmux_pane_tree_seen_delay`, in seconds), or until the agent's next turn
changes them.

- `Done` counts as seen once its window is on screen in tmux: with several
  agents split in one window, you see their `Done` without focusing each pane.
  The sidebar notes the time in `seen-<pane>.json`, tied to that `Done`, and
  never rewrites the state file the agent hooks write.
- `Waiting` counts as seen when you focus that pane, since it needs an answer.
  The focus hook notes the time as `seen_at` in the pane's state file.

The plugin itself dropped both when the agent sent its idle prompt, about a
minute after it stopped, cleared a `Waiting` the moment the pane was focused,
and kept a Codex `Done` even after that.

| Status | Shown as | Color role |
|---|---|---|
| running, subagent-running | `● Working`, `● Working · subagents` | working |
| needs-input | `◇ Waiting` | waiting |
| done | `✓ Done` | done |
| error | `× Error` | error |

## Keys (in the sidebar)

| Key | Action |
|---|---|
| `j` / `k` | Move between items (headers, lines and status lines are skipped) |
| `Enter` | Go to the session, window or pane |
| `h` | Fold the item, or go to its parent |
| `l` | Unfold the item, or go to its first child |
| `Space` | Fold or unfold (on a pane: fold its window) |
| Click | Go to the item; a click on `⌄` / `›` folds instead |
| `p` | Show all panes / only agent panes (`@tmux_pane_tree_hide_panes`) |

The plugin's other keys (`/`, `aw`, `rs`, `x`, `?` and so on) work as before.
Folded sessions and windows are kept in `@tmux_pane_tree_collapsed_sessions` and
`@tmux_pane_tree_collapsed_windows`.

## Colors

Set `@tmux_pane_tree_modern_<role>` to `#rrggbb`, a palette number `0`–`255`,
or `default`. curses here (macOS ncurses 6.0) has no 24-bit color, so `#rrggbb`
becomes the nearest of colors 16–255. Palette numbers 0–15 show in the
terminal theme's exact colors, which is why the defaults use them where
Iceberg Dark has the color.

| Role | Default | Shows as |
|---|---|---|
| `bg` | `default` | terminal background (keeps Ghostty's opacity) |
| `text` | `7` | #c6c8d1 |
| `muted` | `8` | #6b7089 |
| `heading` | `#8b92a8` | 103 (#8787af) |
| `selection_bg` | `#2e3b4d` | 237 (#3a3a3a) |
| `selection_fg` | `12` | #91acd1 |
| `separator` | `#333744` | 237 (#3a3a3a) |
| `working` | `2` | #b4be82 |
| `waiting` | `3` | #e2a478 |
| `done` | `#a0c49d` | 151 (#afd7af) |
| `error` | `1` | #e27878 |

On terminals with fewer than 256 colors the theme falls back to the basic colors.

## Changing the patch

Edit the plugin in `~/.tmux/plugins/tmux-pane-tree`, then write the patch again
(new files need `git add -N` to show in the diff):

```sh
d=~/.tmux/plugins/tmux-pane-tree
git -C "$d" add -N scripts/ui/sidebar_ui_lib/modern.py tests/ui/modern_theme_test.sh \
  tests/ui/claude_footer_status_test.sh tests/hooks/keep_unseen_status_test.sh \
  tests/ui/option_snapshot_test.sh
{ printf 'tmux-pane-tree local patch: modern theme, status colors (see README.md).\nBase: https://github.com/sandudorogan/tmux-pane-tree commit %s\n\n' "$(git -C "$d" rev-parse --short HEAD)"
  git -C "$d" diff; } > tmux-pane-tree.patch
git -C "$d" reset -q
```

Run the tests with `HOME` and the state directory pointed elsewhere. Some
upstream tests reset `TMUX_PANE_TREE_STATE_DIR` and `XDG_STATE_HOME`, fall back
to `~/.local/state/tmux-sidebar`, and delete the live agent states there.

```sh
t=$(mktemp -d)
cd ~/.tmux/plugins/tmux-pane-tree
env -u TMUX -u TMUX_PANE HOME="$t" XDG_STATE_HOME="$t/state" TMUX_TMPDIR="$t" \
  TMUX_PANE_TREE_STATE_DIR="$t/state" bash tests/run.sh
```

`tests/ui/modern_theme_test.sh` holds the snapshot tests for the modern theme.

## Updating the plugin

TPM's update (`prefix + U`) runs `git pull`, which stops when the patch changed
the same files. Undo the patch first, update, then reload tmux to apply it again:

```sh
# in this directory
git -C ~/.tmux/plugins/tmux-pane-tree apply -R "$PWD/tmux-pane-tree.patch"
# then prefix + U to update, and prefix + r to reload
```

When upstream changed the patched lines, the reload shows
`tmux-pane-tree: local patch did not apply` and the plugin runs unpatched
(the modern theme is then unknown, so it shows the classic view). Port the
changes and write the patch again.

## Rolling back

- Classic view, patch kept: `set -g @tmux_pane_tree_theme classic`, reload, and
  reopen the sidebar (`prefix + t` twice).
- No patch: delete the `run '... tmux-pane-tree.patch ...'` line in
  `.tmux.conf`, then undo the patch as in "Updating the plugin" above.

The sidebar reads the code and colors when it starts: after a change, close and
reopen it.

## Remote hosts

The patch is plain Python and curses, so it runs on Linux too. The remote tmux
config (`ssh.tmux.conf`) has no TPM and no tmux-pane-tree yet. Using it there
needs the plugin, this patch and the agent hooks installed on that host.
