#!/bin/sh
# ssh-otp のインストール / アンインストール。
#   ./install.sh             ヘルパーをビルドし、~/.local/bin/ssh-otp へリンク、設定の雛形を置く
#   ./install.sh uninstall   リンクとヘルパーを消す（設定と Keychain 項目は残す）
set -eu

DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN_DIR=$HOME/.local/bin
LIBEXEC_DIR=$HOME/.local/libexec/ssh-otp
HELPER=$LIBEXEC_DIR/ssh-otp-totp
CONF_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/ssh-otp
LINK=$BIN_DIR/ssh-otp
COMP_DIR=$HOME/.local/share/zsh/site-functions
COMP_LINK=$COMP_DIR/_ssh-otp

say() { printf '%s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

install() {
  [ "$(uname -s)" = Darwin ] || die "macOS 専用です"
  command -v swiftc >/dev/null 2>&1 || die "swiftc がありません。xcode-select --install を実行してください"

  mkdir -p "$LIBEXEC_DIR" "$BIN_DIR"
  chmod 700 "$LIBEXEC_DIR"
  # 署名の identifier が出力ファイル名になるので、一時ディレクトリ内で同じ名前でビルドする。
  tmpdir=$(mktemp -d "$LIBEXEC_DIR/.build.XXXXXX")
  trap 'rm -rf "$tmpdir"' EXIT
  tmp=$tmpdir/ssh-otp-totp
  swiftc -O -o "$tmp" "$DIR/src/ssh-otp-totp.swift"
  "$tmp" selftest >/dev/null || die "ヘルパーの selftest に失敗しました"

  # バイナリが変わると Keychain の ACL が一致しなくなるので、同一なら置き換えない。
  if [ -f "$HELPER" ] && cmp -s "$tmp" "$HELPER"; then
    say "skip: $HELPER は最新です"
  else
    if [ -f "$HELPER" ]; then
      say "note: ヘルパーが更新されました。次回の OTP 生成時に Keychain の確認ダイアログが出たら"
      say "      「常に許可」を選ぶか、ssh-otp --add <account> で登録し直してください"
    fi
    chmod 755 "$tmp"
    mv -f "$tmp" "$HELPER"
    say "build: $HELPER"
  fi

  if [ -L "$LINK" ] && [ "$(readlink "$LINK")" = "$DIR/bin/ssh-otp" ]; then
    say "skip: $LINK"
  elif [ -e "$LINK" ] || [ -L "$LINK" ]; then
    die "$LINK が既にあります。確認して削除してから再実行してください"
  else
    ln -s "$DIR/bin/ssh-otp" "$LINK"
    say "link: $LINK -> $DIR/bin/ssh-otp"
  fi

  if [ -L "$COMP_LINK" ] && [ "$(readlink "$COMP_LINK")" = "$DIR/zsh/_ssh-otp" ]; then
    say "skip: $COMP_LINK"
  elif [ -e "$COMP_LINK" ] || [ -L "$COMP_LINK" ]; then
    say "warn: $COMP_LINK が既にあるため、zsh の補完はリンクしませんでした"
  else
    mkdir -p "$COMP_DIR"
    ln -s "$DIR/zsh/_ssh-otp" "$COMP_LINK"
    say "link: $COMP_LINK -> $DIR/zsh/_ssh-otp"
  fi

  if [ -e "$CONF_DIR/config" ]; then
    say "skip: $CONF_DIR/config は既にあります"
  else
    mkdir -p "$CONF_DIR"
    cp "$DIR/config.example" "$CONF_DIR/config"
    say "copy: $CONF_DIR/config（必要に応じて編集してください）"
  fi

  say ""
  say "次に TOTP シークレットを登録してください: ssh-otp --add <account>"
  case " $(zsh -ic 'print -- $fpath' 2>/dev/null) " in
    *" $COMP_DIR "*) ;;
    *) say "zsh の補完を使うには、compinit より前で fpath に $COMP_DIR を追加してください" ;;
  esac
}

uninstall() {
  if [ -L "$LINK" ] && [ "$(readlink "$LINK")" = "$DIR/bin/ssh-otp" ]; then
    rm -f "$LINK"
    say "remove: $LINK"
  fi
  if [ -L "$COMP_LINK" ] && [ "$(readlink "$COMP_LINK")" = "$DIR/zsh/_ssh-otp" ]; then
    rm -f "$COMP_LINK"
    say "remove: $COMP_LINK"
  fi
  if [ -d "$LIBEXEC_DIR" ]; then
    rm -rf "$LIBEXEC_DIR"
    say "remove: $LIBEXEC_DIR"
  fi
  say ""
  say "残したもの（必要なら手で消してください）:"
  say "  設定:     rm -r '$CONF_DIR'"
  say "  Keychain: security delete-generic-password -s ssh-otp -a <account>"
  say "            （または「キーチェーンアクセス」で 'ssh-otp:' を検索して削除）"
}

case ${1-install} in
  install) install ;;
  uninstall) uninstall ;;
  *) die "usage: $0 [install|uninstall]" ;;
esac
