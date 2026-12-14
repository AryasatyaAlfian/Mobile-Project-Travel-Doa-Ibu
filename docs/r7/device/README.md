# Device evidence — W5 QA (R7)

Status: **BLOCKED** — perangkat tidak dapat dihubungi pada sesi audit (15 Des 2026, 05:27–06:15 WIB).

## Log percobaan

```
[LUCIFER] C:\Users\syahr\AppData\Local\Android\Sdk\platform-tools\adb.exe devices
List of devices attached
(kosong)

[LUCIFER] adb connect 192.168.110.143:5555
cannot connect to 192.168.110.143:5555: A connection attempt failed because the
connected party did not properly respond after a period of time, or established
connection failed because connected host has failed to respond. (10060)

[LUCIFER] Test-Connection 192.168.110.143 -Count 1 -Quiet
False

[Pi] ping -c 1 192.168.110.143
1 packets transmitted, 0 received, 100% packet loss
```

Percobaan diulang 05:31, 05:55, 06:00, 06:05, 06:10 WIB — hasil sama.

## APK master R7

Tidak ada APK kandidat R7 di `C:\Users\syahr` saat audit. APK terbaru yang ditemukan
hanya artefak lama 10 Des 2026 (`protein-candidate.apk`, `protein-mapfix.apk`,
`protein-mapfix3.apk`, `evidence/protein-muthawwif-fix-debug.apk`) — bukan kandidat
yang akan diserahkan, sehingga tidak diinstal.

## Pengaturan layar

`wm size` / `wm density` tidak diubah pada sesi ini (tidak ada override yang perlu
dipulihkan). Saat perangkat tersedia kembali, periksa dan pulihkan dengan:

```
adb -s 192.168.110.143:5555 shell wm size
adb -s 192.168.110.143:5555 shell wm density
adb -s 192.168.110.143:5555 shell wm size reset
adb -s 192.168.110.143:5555 shell wm density reset
```

## Screenshot

Belum ada screenshot smoke test (login, chat, tiket) yang dapat diambil.
Direktori ini akan diisi PNG dari APK kandidat yang sama setelah perangkat
terjangkau dan APK master tersedia.
