#!/bin/bash
# 6_2（3台版）用: client の設定をもとに client2 の設定を作る
# 実行場所: このスクリプトのあるディレクトリ（先に setup-keys.sh を実行しておく）
# 注意: 生成される client2/wg0.conf には秘密鍵が入る。git に追加したり、人に渡したりしない
# server の設定は変えない（server への登録は手順書の中で手で行う）
set -eu
cd "$(dirname "$0")"

[ -f client/wg0.conf ] || { echo "client/wg0.conf がありません。先に bash setup-keys.sh を実行してください" >&2; exit 1; }
command -v wg >/dev/null 2>&1 || { echo "wg コマンドがありません。wireguard-tools をインストールしてください" >&2; exit 1; }

# 秘密鍵入りのファイルは、最初から自分だけが読める権限で作る
umask 077
mkdir -p client2

PRIV=$(wg genkey)
echo "$PRIV" | wg pubkey > client2/publickey

# client/wg0.conf を1行ずつ写し、3行だけ置き換える
# （シェル組み込みの echo を使うので、秘密鍵はプロセス一覧に出ない）
while IFS= read -r line; do
  case "$line" in
    PrivateKey*) echo "PrivateKey = $PRIV" ;;
    Address*)    echo "Address    = 10.10.0.3/24" ;;
    Endpoint*)   echo "Endpoint   = 10.30.0.20:51820" ;;
    *)           printf '%s\n' "$line" ;;
  esac
done < client/wg0.conf > client2/wg0.conf

echo "生成しました:"
echo "  client2/wg0.conf  (client/wg0.conf との違いは PrivateKey / Address / Endpoint の3行)"
echo "  client2/publickey (server に登録する公開鍵)"
