# 5時間目：SSHトンネルからVPNへ（AWS版）

テーマ：local ― AWS ― Raspberry Pi を、ポート1本ずつではなく**ネットワークごと**つなぎたくなったら？

4時間目（AWS版）では、`-R` と `-L` の2本のSSHトンネルで、Pi の8000番**だけ**に届きました。
この時間は、同じ3台を WireGuard でつなぐための**鍵と設定ファイルを用意**します。
実際に起動するのは6時間目（AWS版）です。

```
local (10.10.N.3) ====\                         /==== Pi (10.10.N.2)
                       >== AWS・踏み台 (10.10.0.1) ==<
   UDP 51820・暗号化  /      VPNの中継点          \  UDP 51820・暗号化
```

| 使うもの | 値 |
|---|---|
| 踏み台（AWS）のIPアドレス | 講師から伝えられたIPアドレス（以下 `<踏み台のIP>` と書く） |
| ユーザー名・パスワード | 4時間目（AWS版）と同じ `jissenNN` |
| 自分の番号 `N` | `NN` から先頭の0を取った数（例：`jissen07` なら `7`、`jissen12` なら `12`） |
| VPN内のIP | 踏み台 `10.10.0.1`、自分の Pi `10.10.N.2`、自分の local `10.10.N.3` |

⚠️ IPアドレスに `07` のような先頭の0は書けません。`10.10.7.2` のように書きます。
各コマンドの前の【local】【Pi】【AWS】は、**どのマシンで打つか**を表します。

---

## Step 0. 発想の拡張

- SSHトンネル（4時間目）: Pi の**8000番という1本のTCP**を、踏み台経由で運んだ
- VPN（この時間）: Pi と local を**同じネットワーク（10.10.0.0/16）**に入れ、IPアドレスで直接呼べるようにする

どちらも**安全な通信路に別の通信を通す**という同じ考え方で、違うのは「運ぶ単位」。

## Step 1. SSHトンネル vs VPN 比較表（AWS経由の場合）

| 比較軸 | SSHトンネル（4時間目 AWS版） | VPN（WireGuard） |
|---|---|---|
| 運ぶ単位 | 1本のTCPポート（8000番） | ネットワーク全体（10.10.0.0/16） |
| 踏み台までの通信の形 | TCP 22番の中に包む | UDP 51820番にIPパケットを包む |
| Pi の呼び方 | `127.0.0.1:8080`（トンネルの入口） | `10.10.N.2`（Pi のVPN内IP） |
| 張るもの | Pi から `-R`、local から `-L` の2本 | 各マシンで仮想NICを1つ起動 |
| 別のポートも使いたいとき | トンネルを張り足す | そのまま届く |
| ping（ICMP） | 通せない | 通る |
| 相手の識別 | ユーザー名とパスワード（または鍵） | 公開鍵 |

## Step 2. VPNの5つの言葉（今回の構成で）

1. **仮想NIC（wgaws）** … Pi と local に、もう1枚のNICとして現れる（踏み台側は wg0）
2. **トンネル** … IPパケットをUDP 51820番で包み直して、踏み台へ送る
3. **ルーティング** … 「10.10.0.0/16 宛は仮想NICへ流す」とOSに教える
4. **Peer** … VPNの相手。**公開鍵**で識別する。Pi と local にとっての Peer は踏み台
5. **VPN内IP** … 仮想NICに振る、外とは別のIP帯（今回は 10.10.0.0/16）

Pi と local は、互いを直接は知りません。どちらも踏み台だけを Peer として登録し、
**踏み台が Pi と local の間を中継**します（4時間目の踏み台と同じ役割）。

## Step 3. 【Pi】【local】WireGuardの鍵ペアを作る

Pi と local の**両方**で実行します。

```bash
# wireguard-tools が必要（未導入なら sudo apt install -y wireguard-tools）
mkdir -p ~/security-lab/wg-aws
cd ~/security-lab/wg-aws

# 秘密鍵を作り、そこから公開鍵を導出する
# umask 077 で、秘密鍵ファイルを自分だけが読める権限で作る
(umask 077; wg genkey | tee privatekey | wg pubkey > publickey)

cat publickey
```

✅ 確認: 44文字のBase64文字列（公開鍵）が表示される。Pi と local で別の文字列になる。

⚠️ `privatekey` は表示しない・渡さない。渡すのは `publickey` だけ。

## Step 4. 【AWS】踏み台の公開鍵を調べる

Pi や local にとっての Peer は踏み台です。踏み台の公開鍵を調べます。

```bash
# 【local】または【Pi】から
ssh -t jissenNN@<踏み台のIP> sudo wg show wg0 public-key
```

✅ 確認: パスワードを2回（ログインと sudo）入力すると、44文字の文字列が表示される。
全員に同じ文字列が表示される（踏み台は1台なので）。この文字列を Step 5 で使います。

## Step 5. 【Pi】【local】設定ファイルを作る

`<踏み台の公開鍵>` と `<踏み台のIP>`、`N` を自分の値に置き換えて実行します。
**Address だけが Pi と local で違います**（Pi は `.2`、local は `.3`）。

【Pi】:

```bash
cd ~/security-lab/wg-aws
(umask 077; cat > wgaws.conf <<EOF
[Interface]
PrivateKey = $(cat privatekey)
Address    = 10.10.N.2/16

[Peer]
PublicKey  = <踏み台の公開鍵>
AllowedIPs = 10.10.0.0/16
Endpoint   = <踏み台のIP>:51820
PersistentKeepalive = 25
EOF
)
```

【local】: 同じコマンドで、`Address = 10.10.N.3/16` にする。

`$(cat privatekey)` と書いておくと、秘密鍵を画面に出さずに設定ファイルへ書き込めます。

## Step 6. 【読解】wgaws.conf を読めるようになる

```bash
grep -v PrivateKey ~/security-lab/wg-aws/wgaws.conf
```

| 項目 | 意味 |
|---|---|
| PrivateKey | 自分の秘密鍵（表示しない） |
| Address | VPN内の自分のIP。`/16` なので、10.10.0.0/16 が仮想NIC側のネットワークになる |
| PublicKey | **踏み台**の公開鍵（Peerの識別＝認証） |
| AllowedIPs | この Peer（踏み台）へ送ってよい／踏み台から来てよいIP帯。VPN全体を指定している |
| Endpoint | 踏み台の外側IPアドレスとUDPポート |
| PersistentKeepalive | 25秒ごとに空のパケットを送り、通り道を開けたままにする |

`PersistentKeepalive` は、4時間目に Pi から `-R` を張ったのと同じ理由で必要です。
Pi は外から直接つなげない場所にあるので、**Pi のほうから踏み台へ出ていき続ける**ことで、
踏み台からの返事が Pi に届くようにします。

踏み台側には、受講生1人につき2つの Peer を登録します（6時間目に自分で登録します）。

```ini
[Peer]                       # 自分の Pi
PublicKey  = <Pi の公開鍵>
AllowedIPs = 10.10.N.2/32

[Peer]                       # 自分の local
PublicKey  = <local の公開鍵>
AllowedIPs = 10.10.N.3/32
```

踏み台側の `AllowedIPs` は `/32`（1台だけ）です。
「この公開鍵の相手は、このIPアドレスだけを名乗ってよい」という意味になります。

---

## 今日わかったこと

- SSHトンネルとVPNは別物ではなく、「運ぶ単位」が違うだけ
- 踏み台を中継点にすれば、外から入れない Pi も同じVPNに入れる（Pi から出ていく）
- WireGuardのPeer認証は第7回の公開鍵暗号そのもの。秘密鍵は各自が持ち、公開鍵だけを登録し合う

## でも、まだ残る問い

> VPNを起動した瞬間、ネットワークには何が起きる？ 踏み台からは何が見える？
> → 6時間目「WireGuardデモ（AWS版）」へ
