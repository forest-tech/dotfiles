#!/bin/sh

set -eu

DOTFILES_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BACKUP_DIR="$HOME/.dotfiles-backup/$(date '+%Y%m%d-%H%M%S')"
BACKED_UP=0

# link SRC DEST
#   SRC:  path in this repository (no leading dot, so `ls` shows it)
#   DEST: path under $HOME
link() {
  src="$DOTFILES_DIR/$1"
  dest="$HOME/$2"

  if [ ! -e "$src" ]; then
    printf 'error: source does not exist: %s\n' "$src" >&2
    exit 1
  fi

  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
    printf 'skip: %s already links to %s\n' "$dest" "$src"
    return
  fi

  if [ -L "$dest" ]; then
    case "$(readlink "$dest")" in
      "$DOTFILES_DIR"/*)
        # An old link into this repository (e.g. before a rename): replace it.
        rm -- "$dest"
        printf 'relink: %s\n' "$dest"
        ;;
    esac
  fi

  if [ -e "$dest" ] || [ -L "$dest" ]; then
    backup="$BACKUP_DIR/$2"
    mkdir -p "$(dirname -- "$backup")"
    mv -- "$dest" "$backup"
    BACKED_UP=1
    printf 'backup: %s -> %s\n' "$dest" "$backup"
  fi

  mkdir -p "$(dirname -- "$dest")"
  ln -s "$src" "$dest"
  printf 'link: %s -> %s\n' "$dest" "$src"
}

link zshrc                          .zshrc
link vimrc                          .vimrc
link config/starship.toml           .config/starship.toml
link config/alacritty/alacritty.toml .config/alacritty/alacritty.toml
link config/ghostty/config.ghostty  .config/ghostty/config.ghostty
link config/gwq                     .config/gwq
link config/nvim                    .config/nvim
link config/tmux/tmux.conf          .config/tmux/.tmux.conf
link config/wezterm/wezterm.lua     .config/wezterm/wezterm.lua
link config/zsh                     .config/zsh

if [ "$BACKED_UP" -eq 1 ]; then
  printf '\nExisting files were backed up to: %s\n' "$BACKUP_DIR"
fi
