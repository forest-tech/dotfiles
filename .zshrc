# ~/.zshrc
# Reconstructed from the running shell after the 2026-10-07 dotfiles loss.
# Known runtime state is preferred over guesses.
setopt interactivecomments

# -----------------------------------------------------------------------------
# PATH
# -----------------------------------------------------------------------------
# uv is installed here in the running shell.
export PATH="$HOME/.local/bin:$PATH"
# TinyTeX（platex・pbibtex・dvipdfmx・latexmk）
export PATH="$HOME/Library/TinyTeX/bin/universal-darwin:$PATH"

# -----------------------------------------------------------------------------
# History
# -----------------------------------------------------------------------------
HISTFILE="$HOME/.zsh_history"
HISTSIZE=2000
SAVEHIST=2000
setopt HIST_IGNORE_DUPS

# -----------------------------------------------------------------------------
# Completion
# -----------------------------------------------------------------------------
fpath=(
  $HOME/.local/share/zsh/site-functions  # 自作コマンドの補完（ssh-otp/install.sh などが置く）
  /opt/homebrew/share/zsh-completions
  /opt/homebrew/share/zsh/site-functions
  $fpath
)
typeset -U fpath

autoload -Uz compinit
compinit
zstyle ':completion:*' menu select
# シェル起動後に PATH へ追加したコマンドも、rehash なしで補完候補に出す。
zstyle ':completion:*' rehash true

# uv completion
# _uv in the surviving shell was defined directly from ~/.zshrc.
if command -v uv >/dev/null 2>&1; then
  eval "$(uv generate-shell-completion zsh)"
fi

# gwq completion. With cd.launch_shell = false in ~/.config/gwq/config.toml it
# also defines a gwq() wrapper so `gwq cd` changes this shell's directory.
if command -v gwq >/dev/null 2>&1; then
  source <(gwq completion zsh)
fi

# -----------------------------------------------------------------------------
# Aliases recovered from the running shell
# -----------------------------------------------------------------------------
alias ls='ls -G'
alias ll='ls -la'
alias proj='cd ~/projects/'

alias ga='git add'
alias gaa='git add -A'
alias gc='git commit -m'
alias gco='git checkout'
alias gdiff='git diff'
alias gl='git log --oneline --graph --decorate'
alias gp='git push'
alias gpl='git pull'
alias gs='git status'

alias tmux='tmux -f ~/.config/tmux/.tmux.conf'

# -----------------------------------------------------------------------------
# Clipboard
# -----------------------------------------------------------------------------
# Copy a PNG image to the macOS clipboard.
cpng() {
  if (( $# != 1 )); then
    print -u2 "Usage: cpng <file.png>"
    return 2
  fi

  local file="${1:A}"

  if [[ ! -f "$file" ]]; then
    print -u2 "cpng: file not found: $file"
    return 1
  fi

  osascript -e '
    on run argv
      set the clipboard to (read (POSIX file (item 1 of argv)) as «class PNGf»)
    end run
  ' "$file"
}

# -----------------------------------------------------------------------------
# fzf
# -----------------------------------------------------------------------------
# Values recovered from the live shell, plus the terminal's ANSI colors.
export FZF_DEFAULT_OPTS='--height=25% --layout=reverse --border --color=16'

# This recreates the observed Ctrl-T, Ctrl-R, Alt-C and completion bindings.
if command -v fzf >/dev/null 2>&1; then
  source <(fzf --zsh)
fi

# tmux popup settings and gcd / groot / fbr / fbrm / flog / fe, Ctrl-G.
if [[ -r ~/.config/zsh/functions/fzf.zsh ]]; then
  source ~/.config/zsh/functions/fzf.zsh
fi

# -----------------------------------------------------------------------------
# bat
# -----------------------------------------------------------------------------
# Exact value recovered from the live shell.
export BAT_THEME=ansi

# -----------------------------------------------------------------------------
# zsh-autosuggestions
# -----------------------------------------------------------------------------
# Exact source path recovered via functions_source.
if [[ -r /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]]; then
  source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
fi

# -----------------------------------------------------------------------------
# Prompt: Pure
# -----------------------------------------------------------------------------
# prompt_pure_setup is loaded from Homebrew's site-functions.
autoload -Uz promptinit
promptinit
# 既定の点線矢印 (⇣ ⇡) は JetBrainsMono Nerd Font に無く代替フォントで描かれて見づらいため、
# フォントに含まれる普通の矢印にする
PURE_GIT_DOWN_ARROW='↓'
PURE_GIT_UP_ARROW='↑'
prompt pure

# -----------------------------------------------------------------------------
# zoxide
# -----------------------------------------------------------------------------
# __zoxide_z was sourced from ~/.zshrc in the live shell, which is consistent
# with evaluating `zoxide init zsh` here.
if command -v zoxide >/dev/null 2>&1; then
  eval "$(zoxide init zsh)"
fi

# EOF

# Added by Antigravity CLI installer
export PATH="/Users/m.mori/.local/bin:$PATH"
