# 6時間目：WireGuardデモ（3台版）― ちょっと足すだけで、届かない2台がつながる

テーマ：[6時間目](06_WireGuardデモ.md)の環境に**少しだけ足して**、互いに直接は届かない2台の client が、
server を介したVPNで相互に通信できるようにする。

## 6時間目との差分

足すのは、次の3つだけです。

| | やること | 中身 |
|---|---|---|
| ① | Compose ファイルを1枚重ねる | client2 を追加し、server を client2 側のネットワークにもつなぐ |
| ② | client2 の設定を作る | client の設定をコピーして **3行**変える |
| ③ | server に **1コマンド** | client2 の公開鍵を Peer として登録する |

**変えないもの**: `docker-compose.yml`、`setup-keys.sh`、server と client の `wg0.conf`。
特に **client（1台目）は、設定を1文字も変えません**。

```
 6時間目                         3台版で足す部分
 ─────────────────────────      ─────────────────────────
 ネットワーク outside             ネットワーク outside2
 10.20.0.0/24                     10.30.0.0/24

 wg-client ──────── wg-server ─ ─ ─ ─ ─ ─ wg-client2
 10.20.0.10      10.20.0.20 / 10.30.0.20    10.30.0.10
 wg0: 10.10.0.2     wg0: 10.10.0.1          wg0: 10.10.0.3

 wg-client --✕-- wg-client2                      ← 外側では直接届かない
 wg-client ==VPN== wg-server ==VPN== wg-client2  ← server が中継する
```

この手順では、`wg-client` を **client1**、`wg-client2` を **client2** と呼びます。

---

## Step 0. 差分を読む

```bash
cd ~/security-lab/files/wireguard

cat docker-compose.3node.yml
```

✅ 確認: 書かれているのは次の2つだけ。

```diff
  services:
    wg-server:
+     sysctls:
+       net.ipv4.ip_forward: "1"        # 届いたパケットを別の相手へ転送してよい
+     networks:
+       outside2:                       # client2 側のネットワークにも接続
+         ipv4_address: 10.30.0.20

+   wg-client2:                         # 追加する1台（wg-client とほぼ同じ）
+     ...

  networks:
+   outside2:                           # client2 側のネットワーク 10.30.0.0/24
+     ...
```

ファイルが見つからないときは、setup スクリプトをもう一度実行してコピーしてください。

## Step 1. client2 の設定を作る

6時間目の Step 1 で作った鍵と設定を、そのまま使います。
まだ作っていない場合は、先に `bash setup-keys.sh` を実行します。

```bash
bash add-client2.sh
```

client1 と client2 の設定の違いを見ます（秘密鍵の行は表示しません）。

```bash
diff <(grep -v PrivateKey client/wg0.conf) <(grep -v PrivateKey client2/wg0.conf)
```

✅ 確認: 違うのは `Address` と `Endpoint` の2行（これに秘密鍵を加えて3行）。

```
< Address    = 10.10.0.2/24
> Address    = 10.10.0.3/24
< Endpoint   = 10.20.0.20:51820
> Endpoint   = 10.30.0.20:51820
```

（`<` と `>` のほかに、行番号や `---` の行も表示されます）

注目する点:

- `AllowedIPs = 10.10.0.0/24` は同じ。**6時間目の client は、最初から「VPN内の全員宛は server へ送る」設定だった**
- どちらの設定にも、**相手の client の公開鍵や IP アドレスは書かれていない**
- server の `wg0.conf` には、まだ client2 のことは何も書かれていない

## Step 2. 3つのコンテナを起動する

6時間目のコンテナが残っていたら、先に `docker compose down` で止めます。

```bash
# このターミナルでは、2枚の Compose ファイルを重ねて使う
export COMPOSE_FILE=docker-compose.yml:docker-compose.3node.yml

# ここから先は6時間目と同じコマンド
docker compose up -d
docker ps
```

✅ 確認: `wg-server`、`wg-client`、`wg-client2` の3つが `Up`。

インストールが終わるまで待ちます（回線によって数十秒〜3分）。

```bash
docker compose logs | grep ready
docker exec wg-server wg show
```

✅ 確認:

- `wg-client ready` と `wg-client2 ready` が表示される
- server に `interface: wg0` があり、`peer` は **1つだけ**（client1）

## Step 3. VPN OFF：2台の client は互いに届かない

```bash
# client1 → client2（外側のIPアドレス）
docker exec wg-client ping -c 3 -W 2 10.30.0.10

# client1 → client2（名前）
docker exec wg-client ping -c 1 -W 2 wg-client2

# client2 → client1
docker exec wg-client2 ping -c 3 -W 2 10.20.0.10
```

✅ 確認:

- IPアドレス宛は、どちら向きも `100% packet loss`
- 名前宛は、名前が解決できないエラーになる

ここが起点。**2台は別のネットワークにいて、互いに相手を認識できていません。**

## Step 4. 2台とも VPN を起動する（server はまだ client2 を知らない）

```bash
docker exec wg-client  wg-quick up wg0
docker exec wg-client2 wg-quick up wg0

docker exec wg-client  ping -c 3 -W 2 10.10.0.1
docker exec wg-client2 ping -c 3 -W 2 10.10.0.1
docker exec wg-client  ping -c 3 -W 2 10.10.0.3
```

✅ 確認:

| 通信 | 結果 |
|---|---|
| client1 → server | **通る**（6時間目と同じ） |
| client2 → server | `100% packet loss` |
| client1 → client2 | `100% packet loss`（`From 10.10.0.1 ... Destination Host Unreachable`） |

最後の行は、パケットが server までは届き、**server が「10.10.0.3 の相手を知らない」と返している**ことを表します。

client2 は `wg0` を起動して server に接続を試みていますが、
server は**登録されていない公開鍵には応答しません**。

## Step 5. server に1コマンド足す

client2 の公開鍵と、client2 が使うVPN内IPを、server に登録します。

```bash
docker exec wg-server wg set wg0 peer "$(cat client2/publickey)" allowed-ips 10.10.0.3/32
```

再起動も、client1 の変更も要りません。そのまま試します。

```bash
# client2 → server（最初の数発は遅れたり失敗したりすることがある。接続のやり直しに数秒かかるため）
docker exec wg-client2 ping -c 10 -W 2 10.10.0.1

# client どうし
docker exec wg-client  ping -c 3 10.10.0.3
docker exec wg-client2 ping -c 3 10.10.0.2
```

✅ 確認: **client1 と client2 が、両方向とも通る**。

server が2台をどう認識しているかを見ます。

```bash
docker exec wg-server wg show
```

✅ 確認:

- `peer` が2つあり、どちらにも `latest handshake` がある
- `endpoint` は `10.20.0.10:xxxxx` と `10.30.0.10:xxxxx`。
  設定していなくても、**client のほうから接続してきたので server が覚えた**

## Step 6. 本当に server を経由しているか

```bash
docker exec wg-client ping -c 1 10.10.0.1
docker exec wg-client ping -c 1 10.10.0.3
docker exec wg-client wg show
```

✅ 確認:

- server からの応答は `ttl=64`、client2 からの応答は `ttl=63`（途中の1台が中継した）
- client1 の `peer` は、**server の1つだけ**のまま

client1 は、client2 の公開鍵も外側のIPアドレスも知らないまま、client2 と通信しています。

client2 の中では Web サーバーが動いています。VPN経由で開きます。

```bash
docker exec wg-client curl -s --max-time 5 http://10.10.0.3:8000/
```

✅ 確認: `Client2 Private Page` の HTML が返る。

中継できているのは、次の4つがそろっているからです。

| 必要なもの | どこで用意したか |
|---|---|
| client が VPN内の全員宛を server へ送る | client の `AllowedIPs = 10.10.0.0/24`（6時間目から） |
| server が、どの公開鍵がどのVPN内IPかを知っている | Step 5 の `wg set`（**足した③**） |
| server の OS が転送を許す | `ip_forward=1`（**足した①**。Docker の既定でも 1 のことがあるが、明示している） |
| server のファイアウォールが転送を止めない | このコンテナには、転送を止めるルールがない |

## Step 7. server から何が見えるか

### 観測①：外側（UDP 51820番）

【ターミナル1】

```bash
# server は NIC が2枚になったので、-i any で両方を見る
docker exec -it wg-server tcpdump -i any -nn 'udp port 51820'
```

【ターミナル2】

```bash
docker exec wg-client ping -c 3 10.10.0.3
```

✅ 確認（ターミナル1）:

- `10.20.0.10 ↔ 10.20.0.20` と `10.30.0.20 ↔ 10.30.0.10` の UDP だけが流れる
- `10.20.0.10` と `10.30.0.10` の間を**直接流れるパケットはない**
- ICMP は見えない（UDP のカプセルに包まれている）

確認できたら Ctrl+C。

### 観測②：中継点の中（wg0）

【ターミナル1】`GET` か `token` を含む行だけを表示します。

```bash
docker exec -it wg-server bash -c "tcpdump -l -i wg0 -nn -A 'tcp port 8000' | grep -a --line-buffered -E 'GET|token'"
```

【ターミナル2】

```bash
docker exec wg-client curl -s --max-time 5 http://10.10.0.3:8000/
```

✅ 確認: `GET / HTTP/1.1` と `token=client2-demo-8f41` が**平文で見える**
（server に入ってきた分と出ていく分で、2回ずつ表示されます）。

server は client1 から来たパケットをいったん復号し、client2 向けに暗号化し直して送ります。
**中継点の server では中身が見える**ので、中継点は信頼できるものでなければなりません。
中継点にも見せたくない場合は、HTTPS や SSH のように client どうしで暗号化します。
確認できたら Ctrl+C。

## Step 8. 足した1つを引くと、届かなくなる

server から client2 の登録を消します。

```bash
docker exec wg-server wg set wg0 peer "$(cat client2/publickey)" remove

docker exec wg-client ping -c 3 -W 2 10.10.0.1
docker exec wg-client ping -c 3 -W 2 10.10.0.3
```

✅ 確認: server には届くが、client2 には届かない。

もう一度 Step 5 の `wg set` を実行すると、数秒でまた通るようになります。

## Step 9. 後片付け

```bash
docker compose down
unset COMPOSE_FILE

# 秘密鍵が入っているので消す
rm client2/wg0.conf client2/publickey
```

`unset` すると、`docker compose` は6時間目の構成（2台）に戻ります。

## うまくいかないとき

| 症状 | 原因と対処 |
|---|---|
| `docker ps` に `wg-client2` がない | `export COMPOSE_FILE=...` をしたターミナルで `docker compose up -d` する |
| `wg-client2` がすぐ終了する | `bash add-client2.sh` を実行していない。実行してから `docker compose up -d` |
| `Pool overlaps with other one on this address space` | `10.30.0.0/24` を別の Docker ネットワークが使っている。使っていない方を止める |
| client1 も server に届かない | コンテナ起動後に鍵を作り直した。`docker compose down` してから、`bash add-client2.sh` と `docker compose up -d` |
| Step 5 のあとも client2 が届かない | `wg set` の公開鍵や IP の打ち間違い。`docker exec wg-server wg show` で確認する。`setup-keys.sh` を作り直した場合は `add-client2.sh` もやり直す |
| コンテナを作り直したら client2 だけ届かない | `wg set` の登録は保存されない。Step 5 をもう一度実行する |
| Step 3 で外側のIPアドレスに ping が通ってしまう | その環境の Docker が、ネットワーク間の通信を遮断していない。講師に相談する |

---

## 今日わかったこと

- 6時間目の2台構成に少し足すだけで、直接届かない2台がVPNで相互に通信できる
- 足したのは、ネットワークと1台、server の転送設定、server への Peer 登録だけ
- client が登録する Peer は server だけでよい。相手の公開鍵や外側IPは知らなくてよい
- 外側から見えるのは UDP 51820 だけ。ただし中継点の server では中身が見える

**最重要**: 台数が増えても考え方は同じです。
**それぞれが server との間に安全なトンネルを作り、server が受け渡す**ことで成り立っています。
