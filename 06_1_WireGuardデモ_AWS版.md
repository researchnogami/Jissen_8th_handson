# 6時間目：WireGuardデモ（AWS版）

テーマ：local ― AWS ― Raspberry Pi をVPNでつなぎ、起動／停止の前後と、**踏み台（AWS）から見えるもの**を観察する。

構成:

```
外側（インターネット）
├── local   VPN内: 10.10.N.3（wgaws）
├── Pi      VPN内: 10.10.N.2（wgaws）── 内部Web (10.10.N.2:8000 … VPN内IPにバインド)
└── AWS・踏み台  外側: <踏み台のIP>  VPN内: 10.10.0.1（wg0） UDP 51820 で待ち受け

VPN内ネットワーク 10.10.0.0/16（WireGuardが作る）
local ⇔ Pi の通信は、踏み台が中継する
```

**前提**:

- 5時間目（AWS版）の Step 3〜5 が済んでいること（Pi と local に `~/security-lab/wg-aws/wgaws.conf` と `publickey` がある）
- 踏み台側の準備が済んでいること（末尾の「講師の事前準備」）

`<踏み台のIP>`・`jissenNN`・`N` の読み替えは、5時間目（AWS版）と同じです（`N` は先頭の0を取った番号）。
各コマンドの前の【local】【Pi】【AWS】は、**どのマシンで打つか**を表します。

---

## Step 1. 【Pi】【local】自分の公開鍵を踏み台に登録する

踏み台に「この公開鍵の相手は、このVPN内IPを使う」と教えます。
`$(cat ...)` の部分は手元で公開鍵に置き換わってから、踏み台へ送られます。

【Pi】:

```bash
ssh -t jissenNN@<踏み台のIP> \
  "sudo wg set wg0 peer $(cat ~/security-lab/wg-aws/publickey) allowed-ips 10.10.N.2/32"
```

【local】:

```bash
ssh -t jissenNN@<踏み台のIP> \
  "sudo wg set wg0 peer $(cat ~/security-lab/wg-aws/publickey) allowed-ips 10.10.N.3/32"
```

✅ 確認: パスワードを2回（ログインと sudo）入力すると、何も表示されずに終わる。

登録できたかを確かめます。

```bash
# 【local】
ssh -t jissenNN@<踏み台のIP> "sudo wg show wg0 allowed-ips | grep '10.10.N\.'"
```

✅ 確認: 公開鍵と `10.10.N.2/32` の行、公開鍵と `10.10.N.3/32` の行の、2行が表示される。

## Step 2. 【local】VPN OFF の状態を確認する

```bash
ip -br addr
ip route
ping -c 3 -W 2 10.10.0.1
```

✅ 確認:

- `ip -br addr` に **wgaws は存在しない**
- `ip route` に 10.10.0.0/16 の経路は**ない**
- ping は**失敗する**（`100% packet loss`）

ここが起点。「仮想NICも経路も、相手への道もない」状態。

## Step 3. 【Pi】【local】VPNを起動する（up）

Pi と local の**両方**で実行します。設定ファイルを置いてから起動します。

```bash
sudo install -m 600 ~/security-lab/wg-aws/wgaws.conf /etc/wireguard/wgaws.conf
sudo wg-quick up wgaws
```

✅ 確認: 次のようなログが流れる（Pi では `10.10.N.2`、local では `10.10.N.3`）。

```
[#] ip link add wgaws type wireguard
[#] wg setconf wgaws /dev/fd/63
[#] ip -4 address add 10.10.N.3/16 dev wgaws
[#] ip link set mtu 1420 up dev wgaws
```

【local】もう一度同じ3コマンドで観察:

```bash
ip -br addr
ip route
ping -c 3 10.10.0.1
```

✅ 確認:

- `wgaws` が現れ、`10.10.N.3/16` が付いている
- `ip route` に `10.10.0.0/16 dev wgaws proto kernel scope link src 10.10.N.3` が**追加されている**
- 踏み台 `10.10.0.1` への ping が**通る**

【local】踏み台の先にいる、自分の Pi にも届くことを確認:

```bash
ping -c 3 10.10.N.2
```

✅ 確認: ping が**通る**。

4時間目のSSHトンネルでは、ping は通せませんでした（TCPのポート1本を運ぶ技術なので）。
VPNでは、Pi を**IPアドレスで直接**呼べます。

## Step 4. 【Pi】内部Webを立て、【local】VPN経由でアクセスする

【Pi】VPN内IPにバインドして、管理画面を立てます（`N` を読み替え）。

```bash
mkdir -p ~/security-lab/internal
cd ~/security-lab/internal

echo '<h1>Internal Admin</h1><p>token=secret-A3F9</p>' > index.html

python3 -m http.server 8000 --bind 10.10.N.2
# このターミナルは残す
```

`secret-A3F9` は、自分で決めた英数字に替えてもかまいません（ダミーの値にしてください）。

【local】:

```bash
curl http://10.10.N.2:8000/
```

✅ 確認:

```html
<h1>Internal Admin</h1><p>token=secret-A3F9</p>
```

`-L` も `-R` も張っていないのに、Pi の管理画面に届いた。
8000番に限らず、Pi のVPN内IPで待ち受けているサービスなら、同じように届きます。

⚠️ 区別: `10.10.N.2` はVPN内IP（wgaws側）。Pi の教室内でのIPアドレスとは別物。
pingやcurlは**VPN内IP宛**に打つ。

## Step 5. 【AWS】踏み台から見えるものを観察する

【local・別のターミナル】踏み台にログインします。

```bash
ssh jissenNN@<踏み台のIP>
```

### 観測①：踏み台の外側（UDP 51820番）

`GET` か `token` を含む行だけを表示するようにして、外側を観察します。
（51820番には全員のVPNが流れているので、そのまま表示すると画面が埋まります）

```bash
sudo tcpdump -l -i any -nn -A 'udp port 51820' | grep -a --line-buffered -E 'GET|token'
```

【local】通信を発生させる:

```bash
ping -c 3 10.10.N.2
curl -s http://10.10.N.2:8000/ > /dev/null
```

✅ 確認（踏み台の出力）:

- **何も表示されない**
- Ctrl+C で止めると、`packets captured` に0でない数が出る（パケットは流れている）

ICMP(ping)もHTTPも、**UDPのカプセルに包まれて**見えない。
インターネットを流れているのは、暗号化されたUDP 51820番のパケットだけ。

### 観測②：踏み台の中（wg0）

```bash
sudo tcpdump -l -i wg0 -nn -A 'tcp port 8000 and host 10.10.N.2' | grep -a --line-buffered -E 'GET|token'
```

【local】curl を2回:

```bash
curl -s http://10.10.N.2:8000/ > /dev/null
curl -s http://10.10.N.2:8000/ > /dev/null
```

✅ 確認（踏み台の出力）:

```
GET / HTTP/1.1
<h1>Internal Admin</h1><p>token=secret-A3F9</p>
```

（同じ行が2回ずつ出ます。local から入ってきたパケットと、Pi へ出ていくパケットの両方が見えるためです）
確認できたら Ctrl+C。

local と踏み台の間、踏み台と Pi の間は暗号化されていますが、
踏み台は local から来たパケットをいったん復号し、Pi 向けに暗号化し直して送ります。
その**中継点では、token が平文で見えている**ということです。
4時間目（AWS版）の「2本のトンネルのつなぎ目」と同じことが、VPNでも起きています。

## Step 6. 【local】VPNを停止する（down）

```bash
sudo wg-quick down wgaws

ip -br addr
ip route
ping -c 3 -W 2 10.10.N.2
```

✅ 確認:

- wgaws が**消えている**
- 10.10.0.0/16 の経路が**消えている**
- ping が再び**失敗する**

**upで開き、downで閉じる。** 仮想NICと経路がトグルで現れ、消える。

## Step 7. 後片付け

【Pi】管理画面を Ctrl+C で止め、VPNを停止します。

```bash
sudo wg-quick down wgaws
```

【Pi】【local】設定ファイルを消します（秘密鍵が入っているため）。

```bash
sudo rm /etc/wireguard/wgaws.conf
rm -r ~/security-lab/wg-aws
```

【AWS】踏み台から `exit` でログアウトします。踏み台に登録した公開鍵は、講師が踏み台ごと片付けます。

## うまくいかないとき

| 症状 | 原因と対処 |
|---|---|
| up したのに `ping 10.10.0.1` が通らない | Step 1 の登録ができていない、`wgaws.conf` の `PublicKey`（踏み台の公開鍵）や `Endpoint` の書き間違い。`sudo wg show wgaws` で `latest handshake` が出ているかを見る |
| `10.10.0.1` には届くが `10.10.N.2` に届かない | Pi 側が up していない、Pi の公開鍵の登録（Step 1）ができていない |
| ping は通るが curl が `(7) Failed to connect` | Pi の管理画面が止まっている、`--bind` のIPアドレスが違う |
| Step 4 で `OSError: [Errno 99] Cannot assign requested address` | Pi 側が up していない（VPN内IPがまだない）、`N` の読み替え違い |
| `wg-quick: 'wgaws' already exists` | すでに起動している。`sudo wg-quick down wgaws` してからやり直す |
| IPアドレスの書き方でエラーになる | `10.10.07.2` のように先頭の0を付けている。`10.10.7.2` と書く |
| local（WSL）で `ip link add ... type wireguard` が失敗する | その環境では WireGuard が使えない。local の役は省き、Step 4 と Step 5 の curl を踏み台の上（`ssh` でログインした先）で実行する |

---

## 講師の事前準備（踏み台側）

踏み台で、1回だけ実行しておきます。あわせて、AWS のセキュリティグループで **UDP 51820番**を（会場のIPアドレスから）通してください。

```bash
sudo apt install -y wireguard-tools tcpdump

# 踏み台の鍵と wg0（VPN内IP 10.10.0.1、UDP 51820 で待ち受け）
sudo sh -c 'umask 077; cd /etc/wireguard && wg genkey | tee server.key | wg pubkey > server.pub
printf "[Interface]\nPrivateKey = %s\nAddress = 10.10.0.1/16\nListenPort = 51820\n" "$(cat server.key)" > wg0.conf'

# local ⇔ Pi を中継できるようにする
sudo sysctl -w net.ipv4.ip_forward=1

sudo wg-quick up wg0
sudo wg show wg0
```

✅ 確認: `interface: wg0` と `listening port: 51820` が表示される。

- 受講生は Step 1 で `sudo wg set wg0 peer ...` を使い、自分の公開鍵を登録します。再起動すると登録は消えます（演習用なので保存していません）。
- 踏み台で Docker などが転送を止めている場合は、`sudo iptables -I FORWARD -i wg0 -o wg0 -j ACCEPT` を足してください。
- 片付けは `sudo wg-quick down wg0`。踏み台ごと削除するなら不要です。

---

## 第8回のまとめ（AWS版）

```
SSHトンネル（-R と -L で、Pi の8000番を踏み台経由で運ぶ）
    ↓
VPN（発想をポート単位からネットワーク単位へ拡張）
    ↓
WireGuard（up/downで仮想NICと経路が現れ、消える。Pi をIPアドレスで直接呼べる）
```

## 今日わかったこと

- WireGuardのupで仮想NICと経路が追加され、downで消える
- 踏み台を中継点にすれば、外から入れない Pi とも、IPアドレスで直接やりとりできる
- 外側から見えるのはUDP 51820だけ。中身は保護される
- ただし中継点の踏み台では平文が見える。「VPNが安全」と「VPNの中継点・終端後が安全」は別問題

**最重要**: SSHトンネル・VPN・WireGuardは別々の用語ではなく、
**安全なトンネルを作り、その中に通信を通す**という
共通の考え方である。
