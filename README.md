# metabase-alb-oidc

ALB の `authenticate-oidc` で、Google アカウントでログインしないと通れない入口を作る素振り用の構成。
裏側は Metabase の代わりに `fixed-response` を置いている(OIDC の確認が目的なので)。

```
ブラウザ ──HTTPS──▶ ALB (bi.okmkm.dev)
                     ├─ 未ログイン → Google へ 302 → ログイン → /oauth2/idpresponse に戻る
                     └─ ログイン済み → fixed-response "logged in via Google OIDC"
```

## 構成

| パス | 作るもの |
|---|---|
| `envs/dev` | provider 設定と module の呼び出し(state は local) |
| `modules/network` | VPC 10.0.0.0/16、IGW、public subnet ×2 (1a / 1c)、route table |
| `modules/alb` | security group (in 443 / out 443)、ALB、ACM 証明書、HTTPS listener (`authenticate-oidc` → `fixed-response`)、Cloudflare の CNAME ×2 (ACM 検証用、`bi.okmkm.dev` → ALB) |

- security group の outbound 443 は、ALB が Google の token / userinfo endpoint を呼ぶために必要
- Cloudflare の CNAME は DNS only (proxied = false)

## 料金

ALB 本体と public IPv4 ×2 で約 $0.035/時間。使い終わったら必ず `terraform destroy` する。
VPC、ACM、Cloudflare DNS、Google OAuth は無料。

## 事前準備

### 1. AWS

```sh
aws sso login --profile okm321
export AWS_PROFILE=okm321
```

### 2. Cloudflare API Token

1. https://dash.cloudflare.com/profile/api-tokens → **Create Token**
2. **Start from scratch** → **Start with a Zone policy**
3. `Include` / `Specific zone` / `okmkm.dev`
4. **DNS & Zones** を開き、`Zone` の Read と `DNS` の Edit を選ぶ
5. Token expiration は 30 days 程度にして作成し、表示された token を控える

```sh
export CLOUDFLARE_API_TOKEN=...
```

zone ID は Terraform が zone 名から引くので不要。

### 3. Google OAuth client (project `okmkm-dev`)

1. https://console.cloud.google.com/auth/overview?project=okmkm-dev
2. 未設定なら初期設定をする(対象 = 外部、テストユーザーに自分の Gmail を追加)
3. **クライアント** → **クライアントを作成** → 種類は **ウェブ アプリケーション**
4. 承認済みのリダイレクト URI に `https://bi.okmkm.dev/oauth2/idpresponse` を追加して作成
5. クライアント ID とシークレットを控える(シークレットは作成時しか全文が見えない)

```sh
export TF_VAR_oidc_client_id=...
export TF_VAR_oidc_client_secret=...
```

シークレットはコードやチャットに書かない。`terraform.tfstate` には平文で入るので、state は git に入れない(`.gitignore` 済み)。

## 作る・確かめる・消す

```sh
cd envs/dev
terraform init
terraform plan      # Plan: 14 to add
terraform apply     # ACM の DNS 検証で数分止まるのは正常
```

1. シークレットウィンドウで https://bi.okmkm.dev を開く
2. Google のログイン画面に飛ばされ、ログインすると `logged in via Google OIDC` が表示される
3. DevTools の Cookies に `AWSELBAuthSessionCookie` があれば、ALB がセッションを持っている

```sh
terraform destroy   # 削除だけなら TF_VAR_* はダミー値でよい
```

destroy の後、不要なら Google の OAuth client と Cloudflare の token も削除する。

## うまくいかないとき

| 症状 | 原因 |
|---|---|
| `bi.okmkm.dev` が開けない | DNS の反映待ち。1〜2分待つ |
| Google の画面で `redirect_uri_mismatch` | Google に登録した redirect URI が `https://bi.okmkm.dev/oauth2/idpresponse` と違う |
| テストユーザー以外でログインできない | 対象が「外部」かつ「テスト中」のときは、テストユーザーしかログインできない |
| ログイン後に 500 | ALB が Google の endpoint と通信できない(security group の outbound 443 を確認) |
| ログイン後に 561 | Google がエラーを返した(client ID / シークレットの誤りなど) |

## ログインが外れるタイミング

ALB の session cookie の有効期間(既定 7日、listener の `session_timeout`)が切れたとき。
Google 側のログインが残っていれば、パスワードを聞かれずにそのまま戻ってくる。
