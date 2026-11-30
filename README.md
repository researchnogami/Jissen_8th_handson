# 第8回ハンズオン：セキュア通信・ネットワーク

このディレクトリは、第8回（6時間）のハンズオンを
**上から順にコマンドを実行すればなぞれる**ように作成したコマンド集です。

## ファイル構成

```
第8回ハンズオン/
├── README.md               … このファイル
├── 01_通信を見る.md
├── 02_暗号化通信を見る.md
├── 03_SSHトンネル.md
├── 04_SSHトンネル応用.md
├── 04_1_SSHトンネル応用_AWS版.md … 4時間目の AWS 版（local ― AWS ― Raspberry Pi）
├── 05_VPNの考え方.md
├── 05_1_VPNの考え方_AWS版.md … 5時間目の AWS 版（鍵と設定ファイルを用意する）
├── 06_WireGuardデモ.md
├── 06_1_WireGuardデモ_AWS版.md … 6時間目の AWS 版（local ― AWS ― Raspberry Pi をVPNでつなぐ）
├── 06_2_WireGuardデモ_3台版.md … 6時間目の 3台版（直接届かない2台を server 経由でつなぐ）
├── setup_wsl.sh            … 準備スクリプト（WSL の Ubuntu 用）
├── setup_pi.sh             … 準備スクリプト（Raspberry Pi OS 用）
└── files/
    └── wireguard/
        ├── docker-compose.yml  … WireGuardデモ用の2コンテナ
        ├── setup-keys.sh       … 鍵生成と設定ファイル作成（初回1回）
        ├── server/             … サーバー側 wg0.conf（setup-keys.shが生成）
        ├── client/             … クライアント側 wg0.conf（同上）
        ├── internal/index.html … VPN内側のWebコンテンツ
        ├── docker-compose.3node.yml … 3台版の差分（docker-compose.yml に重ねる）
        ├── add-client2.sh      … 3台版の client2 の鍵と設定ファイル作成
        ├── client2/            … client2 側 wg0.conf（add-client2.shが生成）
        └── internal2/index.html … client2 のWebコンテンツ
```

## 準備（setup スクリプト）

第7回の setup とハンズオンが済んだ環境で、WSL または Raspberry Pi のターミナルから次を実行します。

```bash
cd ~ && git clone https://github.com/yasuyuki-nogami/Jissen_8th_handson.git
cd Jissen_8th_handson
bash setup_pi.sh    # WSL なら bash setup_wsl.sh
```

setup は、tcpdump・wireguard-tools などのインストール、`files/` の `~/security-lab/files` へのコピー（CRLF の除去も含む）、
第7回の環境（`ssh localhost` の鍵認証、`https://localhost/`）が残っているかの確認を行います。
`[注意]` が出たら、その指示に従ってください。

## 前提環境

- WSL（Ubuntu 22.04 / 24.04）または Raspberry Pi OS（一般ユーザー + sudo可）
- インストール済みであること:
  - openssh-client / openssh-server（sshdが起動していること）
  - docker（`docker compose` が使えること）
  - curl / tcpdump
  - wireguard-tools（5時間目で使用。`sudo apt install -y wireguard-tools`）
- ホストPC（Windows）に Wireshark（1時間目のGUI確認用。任意）
- **手元のマシンで80/443/8000/8080番ポートが空いていること**

## 【重要】第7回の演習環境が残っていること

2時間目は**第7回で構築したHTTPS環境をそのまま使います**。
以下の3点が揃っていることを事前に確認してください。

1. Docker Nginx一式: `~/crypto-handson/files/nginx`
2. CA署名済み証明書: `files/nginx/ssl/server.crt` / `server.key`
3. CA証明書の信頼ストア登録済み

確認コマンド:

```bash
cd ~/crypto-handson/files/nginx
docker compose up -d
curl https://localhost/
```

HTMLが返れば（証明書エラーが出なければ）OK。
エラーになる場合は、**第7回の `05_証明書とPKI.md` の Part B**
（CA構築→証明書発行→信頼ストア登録）を先に実施してください。

また、3・4時間目のSSH接続は第7回2時間目で設定した
公開鍵認証（`ssh localhost` がパスワードなしで通る状態）を利用します。

## 進め方

- 各MDファイルの先頭から順にコマンドを実行してください。
- 複数ターミナルを使う手順が多くあります。
  各コマンドの前の「ターミナル1/2/3」の表記に従ってください。
- 作業ディレクトリは `~/security-lab/` 配下を使います。
- 6時間目は `~/security-lab/files/wireguard/` を使用します（setup がコピーします）。

## 注意（改行コード）

Windowsからファイルをコピーした場合はCRLF除去を実施:

```bash
find ~/security-lab/files -type f \( -name '*.sh' -o -name '*.conf' -o -name '*.yml' \) \
  -exec sed -i 's/\r$//' {} + 2>/dev/null
```

## 注意（tcpdumpの扱い）

- tcpdumpで観測するのは**自分のマシン内の通信だけ**です。
  他人の通信を無断で観測することは不正行為になり得ます。
- 演習で見える token 等はすべてダミー値です。
