#!/bin/sh
# ssh-otp のテスト。偽の ssh とヘルパーを使い、Keychain・Touch ID・ネットワークには触れない。
#   sh tests/run.sh            ラッパーと askpass のテスト
#   sh tests/run.sh --helper   上に加えて Swift ヘルパーをビルドして selftest を走らせる
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(dirname "$here")
work=$(mktemp -d "${TMPDIR:-/tmp}/ssh-otp-test.XXXXXX")
trap 'rm -rf "$work"' EXIT

export PATH="$here/fake-bin:$PATH"
export SSH_OTP_HELPER="$here/fake-helper"
export SSH_OTP_CONFIG="$work/config"
export SSH_OTP_TTY=/dev/null       # 手入力に回ったら空入力で失敗させる
export TMPDIR="$work/tmp"
mkdir -p "$TMPDIR"
cp "$root/config.example" "$SSH_OTP_CONFIG"

pass=0 fail=0
check() { # name, condition...
  name=$1; shift
  if "$@"; then pass=$((pass + 1)); printf 'ok   %s\n' "$name"
  else fail=$((fail + 1)); printf 'FAIL %s\n' "$name"; sed 's/^/     | /' "$FAKE_LOG" 2>/dev/null; fi
}
has() { grep -q -- "$1" "$FAKE_LOG"; }
lacks() { ! grep -q -- "$1" "$FAKE_LOG" 2>/dev/null; }
no_tmp() { [ -z "$(ls -A "$TMPDIR")" ]; }

run() { # 環境変数を付けて ssh-otp を実行し、rc を返す
  export FAKE_LOG="$work/log.$pass.$fail"; : >"$FAKE_LOG"
  env "$@" "$root/bin/ssh-otp" miyabi-g >/dev/null 2>"$work/stderr"
}
reset() { unset FAKE_HOSTNAME FAKE_PROMPTS FAKE_PROMPT_HOST FAKE_RC FAKE_HELPER_FAIL FAKE_HOSTKEYALIAS FAKE_SELF_INT; }

run; rc=$?
check "正常系: OTP が送られ rc=0" [ $rc -eq 0 ]
check "正常系: ヘルパーが 1 回だけ呼ばれる" [ "$(grep -c '^helper:code' "$FAKE_LOG")" -eq 1 ]
check "正常系: SSH_ASKPASS_REQUIRE=force" has 'require:force'
check "正常系: 一時ディレクトリが残らない" no_tmp

run FAKE_PROMPTS='Verification code:'; rc=$?
check "末尾の空白なしのプロンプトも一致" [ $rc -eq 0 ]

run FAKE_RC=42; rc=$?
check "ssh の終了コードを伝える" [ $rc -eq 42 ]

run FAKE_HOSTNAME=evil.example.com; rc=$?
check "HostName が glob 外なら接続しない" [ $rc -eq 2 ]
check "HostName が glob 外なら ssh もヘルパーも呼ばない" lacks 'argv:'

run FAKE_PROMPT_HOST=jump.example.com; rc=$?
check "別ホスト (ProxyJump 等) のプロンプトに OTP を送らない" lacks 'helper:code'
check "別ホストのプロンプトでは認証失敗 rc=255" [ $rc -eq 255 ]

run FAKE_PROMPTS='Password: '; rc=$?
check "想定外のプロンプトに OTP を送らない" lacks 'helper:code'

run FAKE_PROMPTS='Verification code: |Verification code: ' FAKE_EXPECT=never; rc=$?
check "OTP の自動送信は 1 接続 1 回まで" [ "$(grep -c '^helper:code' "$FAKE_LOG")" -eq 1 ]
check "2 回目は手入力に回る (空応答)" has 'answer2:$'
check "拒否時も一時ディレクトリが残らない" no_tmp

run FAKE_HELPER_FAIL=1; rc=$?
check "ヘルパー失敗時は OTP を送らず手入力に回る" has 'answer1:$'
check "ヘルパー失敗時は rc=255" [ $rc -eq 255 ]

run FAKE_HOSTKEYALIAS=miyabi.alias; rc=$?
check "HostKeyAlias があればそれを接頭辞に使う" [ $rc -eq 0 ]

run FAKE_SELF_INT=1; rc=$?
check "ssh が SIGINT で終わっても後始末する" no_tmp
check "SIGINT 終了時は rc=130" [ $rc -eq 130 ]

export FAKE_LOG="$work/log.unreg"; : >"$FAKE_LOG"
"$root/bin/ssh-otp" cocoa >/dev/null 2>&1; rc=$?
check "未登録の接続先は拒否 rc=2" [ $rc -eq 2 ]
check "未登録の接続先では ssh を呼ばない" lacks 'argv:'

: >"$FAKE_LOG"
"$root/bin/ssh-otp" miyabi-g -L 8888:localhost:8888 hostname >/dev/null 2>&1
check "ssh のオプションとコマンドをそのまま渡す" has 'argv:miyabi-g -L 8888:localhost:8888 hostname'

# askpass を ssh-otp の外で直接呼んだ場合は自動入力しない
: >"$FAKE_LOG"
out=$(env -u SSH_OTP_STATE SSH_OTP_ACCOUNT=miyabi SSH_OTP_PROMPT=. SSH_OTP_EXPECT_PREFIX='(u12345@miyabi-g2.jcahpc.jp) ' \
  "$root/libexec/ssh-otp-askpass" '(u12345@miyabi-g2.jcahpc.jp) Verification code: ')
check "ssh-otp 外からの askpass 呼び出しでは OTP を出さない" [ -z "$out" ]
check "ssh-otp 外からの askpass 呼び出しではヘルパーを呼ばない" lacks 'helper:'

# 複数行のプロンプト
mkdir -p "$work/st"
out=$(SSH_OTP_STATE="$work/st" SSH_OTP_ACCOUNT=miyabi SSH_OTP_PROMPT='^verification code: ?$' \
  SSH_OTP_EXPECT_PREFIX='(u12345@miyabi-g2.jcahpc.jp) ' \
  "$root/libexec/ssh-otp-askpass" "(u12345@miyabi-g2.jcahpc.jp) hello
Verification code: ")
check "複数行のプロンプトには OTP を出さない" [ -z "$out" ]

if [ "${1-}" = --helper ]; then
  swiftc -O -o "$work/ssh-otp-totp" "$root/src/ssh-otp-totp.swift" 2>"$work/swiftc.log"
  check "Swift ヘルパーのビルド" [ -x "$work/ssh-otp-totp" ]
  check "TOTP selftest (RFC 6238)" "$work/ssh-otp-totp" selftest >/dev/null
  "$work/ssh-otp-totp" check ssh-otp-test-nonexistent; rc=$?
  check "未登録 account の check は rc=3" [ $rc -eq 3 ]
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
