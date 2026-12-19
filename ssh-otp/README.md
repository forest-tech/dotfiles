# ssh-otp

Miyabi など、公開鍵と TOTP（Google Authenticator の 6 桁）で認証する SSH 接続先に、OTP を自動入力して接続するコマンドです。

```sh
ssh-otp miyabi-g          # Touch ID で承認 → OTP 自動入力 → 通常の対話セッション
ssh-otp miyabi-c
ssh miyabi-g              # 従来どおり手入力でも接続できる
```

## 仕組み

```text
ssh-otp miyabi-g
  │ 1. ~/.config/ssh-otp/config に miyabi-g があるか確認
  │ 2. ssh -G miyabi-g で実際の HostName / User を解決し、許可した glob と照合
  │ 3. SSH_ASKPASS=ssh-otp-askpass, SSH_ASKPASS_REQUIRE=force を付けて ssh を起動
  ▼
ssh（~/.ssh/config に従い、公開鍵認証のあと keyboard-interactive へ）
  │ 4. 認証プロンプトごとに ssh-otp-askpass "(u12345@miyabi-g2.jcahpc.jp) Verification code: " を呼ぶ
  ▼
ssh-otp-askpass
  │ 5. 接頭辞 (user@host) が手順 2 の値と完全一致し、残りが prompt 正規表現に一致し、
  │    この接続でまだ送っていない場合だけ ↓ を実行。それ以外は端末で手入力
  ▼
ssh-otp-totp code miyabi（Swift 製ヘルパー）
  │ 6. Touch ID（使えなければ macOS のパスワード）で本人確認
  │ 7. Keychain からシークレットを読み、TOTP を計算（周期の残りが 3 秒以下なら次の周期を待つ）
  │ 8. 6 桁だけを stdout（= ssh へのパイプ）に書く
  ▼
認証が済むと ssh は普通の対話セッションになる（ssh-otp は間に入らない）
```

### 仕様書の構成（Expect + oathtool + security）から変えた点

| 仕様書 | 採用 | 理由 |
|---|---|---|
| Expect でプロンプトを検出 | OpenSSH 標準の `SSH_ASKPASS`（`SSH_ASKPASS_REQUIRE=force`、OpenSSH 8.4 以降） | Expect は端末との間に PTY を 1 枚挟むので、ウィンドウサイズの変更、終了コード、tmux や Vim の操作に影響が出る。askpass は認証中にしか呼ばれないため、セッション開始後のリモート出力に OTP を送る経路がない。ssh がプロンプトに付ける `(user@host)` で宛先も検証できる |
| `security find-generic-password` + `oathtool` | Swift のヘルパー 1 つ（Keychain 読み出しと TOTP 計算） | `security` で読む方式は、本人確認を残すと毎回ログインパスワードの入力ダイアログが出る。「常に許可」にすると無承認で誰でも読めてしまう。ヘルパーは Touch ID で本人確認し、シークレットはヘルパーのプロセスから外に出ない。oathtool のように引数や pipe でシークレットを受け渡す必要もない |

## ファイル

```text
ssh-otp/
├── README.md
├── install.sh                 インストール / アンインストール
├── bin/ssh-otp                ラッパー（~/.local/bin/ssh-otp からリンク）
├── libexec/ssh-otp-askpass    SSH_ASKPASS として ssh から呼ばれる
├── src/ssh-otp-totp.swift     Keychain と Touch ID と TOTP 計算を担うヘルパー
├── zsh/_ssh-otp               zsh の補完
├── config.example             設定の雛形（秘密情報なし）
└── tests/                     偽の ssh とヘルパーを使ったテスト
```

インストール後の配置:

| パス | 内容 |
|---|---|
| `~/.local/bin/ssh-otp` | `bin/ssh-otp` へのシンボリックリンク |
| `~/.local/libexec/ssh-otp/ssh-otp-totp` | ビルドしたヘルパー（リポジトリには入れない） |
| `~/.local/share/zsh/site-functions/_ssh-otp` | `zsh/_ssh-otp` へのシンボリックリンク（`.zshrc` で fpath に追加済み） |
| `~/.config/ssh-otp/config` | 設定（接続先と Keychain の account 名だけ） |
| login キーチェーン | service `ssh-otp`、account `<account>` の汎用パスワード項目 |

## 初期セットアップ

### 0. 利用規程の確認（必須）

公開資料で確認できたのは、2026 年度の「東京大学情報基盤センタースーパーコンピューターシステム利用規程」第 7 条だけです（「ユーザ ID 及びパスワードを適切に管理し，不正利用の防止に努めなければならない」「第三者に利用させてはならない」）。OTP 入力の自動化を明示的に許可または禁止する記述は見つかりませんでした。
ログイン手順を書いた「Miyabi システム利用手引書」は[利用支援ポータル](https://miyabi-www.jcahpc.jp/)にログインしないと読めず、まだ確認できていません。実運用の前に、手引書を読むか[センターへ問い合わせ](https://www.cc.u-tokyo.ac.jp/supports/contact/)て、自動化してよいかを確かめてください。

### 1. インストール

前提: macOS と Xcode Command Line Tools（`swiftc`）。Homebrew のパッケージは要りません。

```sh
cd ~/ghq/github.com/forest-tech/dotfiles/ssh-otp
./install.sh
```

既存のファイルは上書きしません（`~/.local/bin/ssh-otp` に別のものがある場合は中止します）。`~/.ssh/config` も変更しません。

### 2. TOTP シークレットの用意

Google Authenticator には登録済みのシークレットを表示する機能がありません。OTP を（再）発行するときに表示される**シークレットキー（base32 の文字列）**、または QR コードが表す `otpauth://...` URI を手元に用意してください。

- 再発行した場合は、同じシークレットを Google Authenticator にも登録し直してください。そうすれば手入力でも引き続きログインできます。
- 再発行の手順は Miyabi の手引書を参照してください。ポータルの「Reissue one time password (User Portal/Open OnDemand)」が SSH 用の OTP と同じものかどうかは未確認です。

### 3. Keychain への登録（本人が端末で実行）

```sh
ssh-otp --add miyabi
```

1. シークレットを貼り付けます（画面には表示されず、シェル履歴にも残りません）。
2. 計算した現在のコードが表示されるので、Google Authenticator の表示と一致すれば `y` を押します。一致しなければ保存しません。
3. クリップボードから貼った場合は、終わったらクリップボードを消してください: `pbcopy </dev/null`

account 名（ここでは `miyabi`）は `~/.config/ssh-otp/config` の 3 列目と合わせます。miyabi-g と miyabi-c は同じアカウントなので、1 つの account を共有する設定にしています。

### 4. 初回接続とプロンプトの確認

```sh
ssh-otp --list            # registered になっているか確認
ssh-otp miyabi-g
```

Touch ID のダイアログで承認すると、OTP が自動で入力されます。
**手入力を求められた場合**は、サーバーのプロンプトが設定の `prompt` 正規表現に一致していません（Miyabi の実際の文言はまだ確認できていません）。そのときは表示された OTP を手で入力し、`(u12345@miyabi-g2.jcahpc.jp) ` の後ろに表示された文言に合わせて `~/.config/ssh-otp/config` の `prompt` 行を書き換えてください。

## 日常の使い方

```sh
ssh-otp miyabi-g                          # 対話ログイン
ssh-otp miyabi-g -L 8888:localhost:8888   # ssh のオプションは接続先の後ろに書く
ssh-otp miyabi-g 'qstat'                  # リモートコマンド
```

`~/.ssh/config` で miyabi-g / miyabi-c に `ControlPersist 1d` を付けています。最初の接続で Touch ID の承認と OTP の入力を済ませると、その後 1 日は `ssh-otp miyabi-g` も `ssh miyabi-g` もマスター接続を使い、Touch ID も OTP も求められません。

scp や rsync には直接対応していません。先にマスター接続を開いておくと、その接続を再利用できます（`~/.ssh/config` の `ControlMaster auto` を利用）:

```sh
ssh-otp miyabi-g -fN      # 認証してバックグラウンドにマスター接続を残す
scp file miyabi-g:~/      # 以降は OTP なしで接続できる
ssh -O exit miyabi-g      # 使い終わったら閉じる
```

Tab 補完: `ssh-otp <Tab>` で設定済みの接続先、`ssh-otp --<Tab>` でオプション、`ssh-otp --add <Tab>` で account 名、
`ssh-otp miyabi-g -<Tab>` で ssh のオプションが補完されます。リモートコマンドの位置は補完しません。

zsh の alias に入れる場合（任意）:

```sh
alias miyabi='ssh-otp miyabi-g'
```

### シークレットの更新・削除

```sh
ssh-otp --add miyabi      # 登録済みなら置き換えるか確認してから上書き
ssh-otp --delete miyabi
```

「キーチェーンアクセス」.app で `ssh-otp:` を検索しても確認・削除できます。

## 設定ファイル

`~/.config/ssh-otp/config`（[config.example](config.example)）:

```text
host miyabi-g  miyabi  *.jcahpc.jp      # host <ssh の Host 名> <Keychain の account> <許可する HostName の glob>
host miyabi-c  miyabi  *.jcahpc.jp
prompt ^(verification code|one[- ]time password[^:]*|otp|passcode|token code): ?$
```

- ここに書いた接続先以外では、ssh-otp は何もせずに終了します。
- `ssh -G` で解決した HostName が glob に一致しない場合は接続しません（`~/.ssh/config` を書き換えて別ホストを指すようにした場合など）。
- `prompt` は ERE で、大文字と小文字を区別しません。ssh が付ける `(user@host) ` を除いた部分と照合します。

## エラー時の動作

| 状況 | 動作 |
|---|---|
| 設定にない接続先 | `'<host>' は … 登録されていません` を表示して終了（rc=2）。ssh は起動しない |
| HostName が glob と一致しない | 接続せずに終了（rc=2） |
| ヘルパーや askpass がない | `install.sh を実行してください` を表示して終了（rc=1） |
| Keychain に未登録 | ヘルパーがエラーを表示し、OTP の手入力に切り替える |
| Touch ID をキャンセルした / 使えない（クラムシェル運用、リモートからの操作など） | 本人確認エラーを表示し、OTP の手入力に切り替える |
| Touch ID のダイアログが 60 秒以内に承認されない（別の画面や他のウィンドウの後ろに出ている場合など） | 承認待ちであることを端末に表示し、60 秒で打ち切って OTP の手入力に切り替える |
| Keychain へのアクセスが拒否された（ヘルパー更新後の確認ダイアログで「拒否」など） | エラーを表示し、OTP の手入力に切り替える |
| OTP の周期が残り 3 秒以下 | 次の周期まで待ってから生成する |
| 自動入力した OTP が拒否された | 自動では送り直さない（1 接続につき 1 回まで）。2 回目以降は手入力 |
| 想定外のプロンプト（鍵のパスフレーズ、ホスト鍵の確認、別ホストの OTP、複数行） | OTP を送らず、プロンプトを表示して手入力してもらう |
| ssh の接続失敗・ネットワーク切断 | ssh の終了コード（255）をそのまま返し、手動接続のコマンドを表示する |
| Ctrl+C（認証中） | ssh と一緒に終了し、一時ディレクトリを消す（rc=130） |

ssh-otp で解決できない問題があるときは、いつでも `ssh miyabi-g` で手入力の接続に戻れます。

## セキュリティ

### 守っていること

- シークレットは login キーチェーンにだけ保存します。ソース、設定ファイル、Git、ログ、シェル履歴、環境変数、コマンドライン引数には出しません（登録時は端末からエコーなしで読みます）。
- Keychain 項目の ACL で復号を許すのは、ヘルパーのバイナリ（cdhash で特定）だけです。`security find-generic-password -w` など他のプログラムが読もうとすると、macOS がパスワードの確認ダイアログを出します。ヘルパー自身も、読み出しの前に毎回 Touch ID（またはパスワード）で本人確認します。このため、エージェントや他のプログラムが無人で OTP やシークレットを取り出すことはできません。
- OTP はヘルパーの stdout から ssh へのパイプに直接流れ、変数やファイルを経由しません。
- 自動入力するのは、設定に登録した接続先について、ssh が付ける `(user@host)` が `ssh -G` の解決結果と完全に一致し、かつ `prompt` に一致するプロンプトに対して、1 接続 1 回だけです。
- Keychain のアクセス制御、`StrictHostKeyChecking` などのホスト鍵検証、`~/.ssh/config` は変更しません。
- 一時ディレクトリ（`$TMPDIR/ssh-otp.XXXXXX`、mode 700、中身は「送信済み」の印の空ファイル 1 つ）は終了時に削除します。

### トレードオフ（理解した上で使ってください）

- **二要素が同じ端末に集まります。** 本来は「SSH 秘密鍵（この Mac）」と「TOTP（スマートフォン）」が別々の機器にあることで二要素になっています。ssh-otp を使うと両方がこの Mac に入るので、Mac を乗っ取られた場合は両方の要素を同時に失います。Touch ID の承認は、遠隔の攻撃者や無人のプログラムに対する防御にはなりますが、ログイン済みの Mac を物理的に操作できる人に対しては、Mac のパスワードを知っているかどうか以上の防御にはなりません。
- 対策として、SSH 秘密鍵にパスフレーズを付ける、FileVault を有効にする、画面ロックを短くする、使わなくなった接続先のシークレットは `--delete` で消す、を推奨します。
- ヘルパーを更新すると cdhash が変わり、Keychain が確認ダイアログを出します。自分で `install.sh` を実行した直後でなければ「拒否」を選んでください。身に覚えのないダイアログは、ヘルパーが差し替えられた兆候です。
- `ControlMaster`/`ControlPersist` で残した接続は、認証なしで再利用できます。共有の Mac では使い終わったら `ssh -O exit` で閉じてください。
- 登録時に確認のため現在の OTP を画面に表示します（30 秒で失効します）。

## テスト

```sh
sh tests/run.sh            # 偽の ssh とヘルパーで、ラッパーと askpass を検査（Keychain やネットワークには触れない）
sh tests/run.sh --helper   # 加えてヘルパーをビルドし、RFC 6238 のテストベクタで TOTP を検査
```

## アンインストール

```sh
ssh-otp --delete miyabi          # Keychain の項目（ヘルパーを消す前に）
./install.sh uninstall           # リンクとヘルパーを削除
rm -r ~/.config/ssh-otp          # 設定
```

ヘルパーを先に消してしまった場合は、`security delete-generic-password -s ssh-otp -a miyabi` を実行するか、キーチェーンアクセス.app から項目を削除してください。
