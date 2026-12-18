# EasyBuggy Boot / Killercoda 管理者向け手順

## 登録

ZIPを展開し、easybuggy4sbフォルダごと既存のKillercoda連携済みGitHubリポジトリに配置する。既存のstructure.jsonがある場合は既存形式に合わせてシナリオを登録する。更新時は既存のeasybuggy4sbフォルダに上書きする。他の演習フォルダは変更しない。

```bash
git add easybuggy4sb/
git commit -m "Add EasyBuggy Boot training scenario"
git push
```

Killercoda Creator画面で反映を確認し、演習を開始する。

## 起動と確認

Ubuntu 4GB上でEasyBuggy (2GB上限、Docker認識CPU数の80%を上限) とChromium (1GB上限) を起動する。初期構築ログは `/tmp/easybuggy-training/setup.log`。Dockerイメージ取得の進捗も表示される。起動完了後、ブラウザリンクを開き、traineeと画面に表示されたランダムパスワードで認証する。外側のブラウザのURLがHTTPSであることを確認してから認証する。内側のChromiumでは https://easybuggy/ の演習用自己署名証明書を確認して続行する。

| 段階 | 内容 |
|---|---|
| 1 | Docker・CPU・メモリ・ディスク確認 |
| 2 | EasyBuggyイメージ取得 |
| 3 | Chromiumイメージ取得 |
| 4 | 内部ネットワーク作成・EasyBuggy起動 |
| 5 | EasyBuggy HTTPS応答確認 |
| 6 | 認証付きChromium起動 |
| 7 | 画面転送ポート公開確認・両IPのHTTP応答・コンテナ状態確認 |

## トラブルシューティング

```bash
cat /tmp/easybuggy-training/setup.log
docker ps -a
docker logs --tail 100 easybuggy
docker logs --tail 100 chromium
docker network inspect easybuggy-net
docker port chromium
ip -4 -br addr
curl --noproxy '*' -I http://127.0.0.1:5800/
curl --noproxy '*' -I http://172.30.1.2:5800/
docker stats --no-stream
```

構築失敗時はログ、コンテナ、内部ネットワークを保持する。再実行時は演習専用コンテナ easybuggy / chromium を削除して再作成する（コンテナ内の変更は失われる）。既存の内部ネットワークは再利用する。画面転送のHTTP応答確認はログイン画面までであり、WebSocketや画面描画の正常性は保証しない。実際のリンクから認証・操作できることを確認する。GUIが開かない場合はCreator Debugとブラウザの開発者ツールで通信エラーを確認する。

### CPU制限・起動待ち・再実行

Dockerが認識するCPU数を取得し、その80%をEasyBuggyのCPU上限に設定する。1 CPU環境では0.80となる。HTTPSのGET応答を最大300秒待ち、約10秒ごとに経過時間、接続エラー、HTTP応答コード、最新のアプリログを表示する。HTTPは診断用で、HTTPSが成功するまで準備完了にはしない。コンテナの異常終了は待機中に検出する。

同じ演習環境で再構築する場合は、更新済みの資材が配布された演習環境で、初期構築処理が終了していることを確認してから実行する。既存の演習コンテナは再作成される。

```bash
bash /root/setup.sh &
tail -F /tmp/easybuggy-training/setup.log
```

GitHub上の資材を更新した場合は、新しいKillercodaセッションで起動する方法が確実。HTTPS接続が失敗する場合は以下で確認する。

```bash
docker info --format '{{.NCPU}}'
docker logs --tail 100 easybuggy
APP_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' easybuggy)
curl --noproxy '*' -v --max-time 10 "http://$APP_IP/"
curl --noproxy '*' -kv --max-time 10 "https://$APP_IP/"
docker exec easybuggy cat /proc/net/tcp /proc/net/tcp6
```

## セキュリティと制約

EasyBuggyは意図的に脆弱なアプリケーション。ホストにアプリのポートを公開せず、内部Dockerネットワークだけに接続する。Chromiumは画面転送用のbridgeにも接続するため外向き通信が可能であり、完全な閉域ではない。5800のみループバックとKillercodaの既定host1アドレス（172.30.1.2、必須）にバインドする。画面転送はWeb認証を使用するが、KillercodaのHTTPバックエンド仕様に合わせて内部区間は平文HTTPとなる。外側がHTTPSでも完全なエンドツーエンド暗号化ではない。URLやパスワードの共有、実データ・社内資格情報の入力は禁止。社内のセキュリティ要件でこの構成が許容されない場合は使用しない。

ChromiumのVNC直結、Webターミナル、ファイルマネージャー、リモートデバッグは無効化。特権コンテナ、Dockerソケット・ホストディレクトリのマウントは行わない。Chromiumのサンドボックスはイメージの既定構成では無効になる可能性があるため、演習サイト以外の閲覧は禁止。

単体EasyBuggyのため外部依存サービスを必要とする一部機能は使えない。イメージは初回検証用にlatestを使用している。検証後、assets/setup.shのAPP_IMAGEとBROWSER_IMAGEを確認済みタグまたはダイジェストに固定する。障害は受講者が画面から再現する形式で、自動発生や自動採点は含まない。

## 検証状況

JSON構文、シェル構文、参照ファイルの存在を静的確認。Docker実行環境がないため実際の起動、Killercodaの画面転送、WebSocket、認証、Chromiumの画面描画は未検証。公開前に必ず実環境で確認する。

## 参考

- https://killercoda.com/creators
- https://github.com/k-tamura/easybuggy4sb
- https://github.com/jlesage/docker-chromium

## 起動スクリプトの配置

`background.sh` は短い起動用スクリプトで、実処理は `assets/setup.sh` に配置する。Killercoda の assets 機能で `/root/setup.sh` に転送し、構文と末尾マーカーを確認してから実行する。

## 日本語表示と接続情報の再確認

Chromiumに `LANG=ja_JP.UTF-8`、`ENABLE_CJK_FONT=1`、`CHROMIUM_CUSTOM_ARGS=--lang=ja --accept-lang=ja-JP,ja,en-US,en` を設定する。EasyBuggy側にも Spring Boot MVC の固定ロケール `ja_JP` を指定する（独自のLocaleResolverがある場合は適用されない可能性がある）。日本語表示は実環境で確認する。

```bash
APP_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' easybuggy)
curl -ksS --noproxy '*' -H 'Accept-Language: ja-JP,ja;q=0.9' "https://$APP_IP/" | head -c 3000
cat /tmp/easybuggy-training/browser-connection.txt
```

接続情報ファイルは構築成功時に生成し、権限600で保存する。intro.mdのクリック実行コマンドで再表示できる。パスワードを公開HTTPサービスやGitHubには配置しない。

今回の変更は静的検証のみ。v3の起動・画面アクセス成功は利用者による確認結果であり、v4の日本語表示は未検証。

## v5: 502 Bad Gateway 対策

Chromiumは127.0.0.1と172.30.1.2の5800番に明示的に公開する。ホストIPの出現を最大約60秒待ち、未検出ならエラー終了する。Dockerの公開設定を確認し、両IPからHTTP 2xx/3xxが返るまでREADYにしない。認証リダイレクト302は正常とする。外部プロキシ、WebSocket、ログイン後の表示は受講者のブラウザで別途確認する。172.30.1.2以外の構成には設定変更が必要。

v4で確認されたループバック限定公開の原因自体は未確定。今回の変更はその状態を許容しないための対策。日本語設定、認証、接続情報再表示はv4から維持。
