# NotchPeek

Notch macOS yang menampilkan **quota Claude** (sesi 5 jam dan mingguan), **meeting berikutnya** dari Kalender, dan **pengingat** dari aplikasi Pengingat, langsung di notch MacBook.

🇬🇧 [English version](README.md)

![Notch ringkas](docs/collapsed.png)
![Diperluas: quota dan agenda](docs/expanded.png)
![Tugas selesai](docs/toast-done.png)
![Butuh persetujuan](docs/toast-approval.png)

> **Disclaimer:** proyek komunitas, **tidak berafiliasi dengan Anthropic**. "Claude" adalah merek dagang Anthropic.
> Dibagikan apa adanya, tanpa jaminan.

## Fitur

- **Collapsed:** kiri = maskot dan status koneksi (diganti meeting atau pengingat terdekat bila jatuh tempo dalam 30 menit), kanan = bar kecil sesi 5 jam. Hijau < 60%, kuning < 85%, merah di atasnya.
- **Expanded (arahkan kursor ke notch):** cincin sesi dan mingguan beserta waktu reset, ditambah agenda hari ini berupa timeline horizontal yang jarak jamnya menyesuaikan otomatis (3–6 jam terlihat): rapat bila semua judul muat, diperlebar bila ada yang terpotong.
  - Meeting berupa blok berwarna (yang bentrok turun ke baris kedua). Klik untuk detail dan tombol **Gabung** (Zoom, Google Meet, Teams, Webex).
  - Pengingat tampil sebagai lonceng di baris bawah. Klik untuk melihat dan menandainya **Selesai**.
  - Garis oranye transparan menandai waktu sekarang. Panah kiri/kanan menggeser jendela 2 jam.
- **Notifikasi Claude Code:** saat task selesai, notch menurunkan toast (project, durasi, pesan terakhir) dengan tombol **Buka terminal**. Bila Claude menunggu izin, toast kuning tetap tampil sampai dijawab. Di notch collapsed, sisi kiri menampilkan spinner dan nama tool yang sedang dipakai Claude (Edit, Bash, Baca, Cari...) saat bekerja, centang saat selesai, dan lonceng saat butuh kamu. Lompat ke terminal mendukung iTerm2 (tab yang tepat) dan IDE JetBrains seperti WebStorm (aplikasi dibawa ke depan).
- **Tab di notch expanded:** Agenda (acara & pengingat), plus tab opsional **Workflow**, **Status**, dan **Waktu Salat**, masing-masing punya switch aktif/nonaktif di Pengaturan.
- **Waktu Salat:** jadwal salat harian untuk kota yang diatur di Pengaturan, dengan toast hitung mundur saat waktu salat masuk.
- **Workflow:** memantau GitHub Actions untuk repo pilihanmu (token disimpan di Keychain) dan menampilkan toast saat run selesai atau gagal. Tab menampilkan run yang aktif dan dua run selesai terakhir, masing-masing bisa dihapus.
- **Status:** menampilkan monitor di status page [Uptime Kuma](https://github.com/louislam/uptime-kuma) (alamatnya diisi di Pengaturan) dan menampilkan toast saat layanan down atau pulih. Untuk Kuma yang hanya terbuka di `localhost` server, isi tujuan SSH dan NotchPeek menjaga tunnel tetap terbuka selama berjalan (hanya login dengan key).
- **Series & anime:** ikuti judul di Pengaturan (data dari TVMaze dan AniList, tanpa API key), lalu episode yang tayang hari ini muncul di timeline Agenda, ditandai *akan tayang* atau *siap ditonton* sesuai jam tayang.
- **Jendela Pengaturan** (ikon gear di notch expanded, atau menu bar › Pengaturan…), terdiri dari enam tab: *Umum* (bahasa, buka saat login, status izin Kalender/Pengingat), *Notifikasi* (opsi Claude Code, suara per kejadian, uji toast), *Series*, *Workflow*, *Status*, dan *Salat*.
- Maskot **Nano**, robot bergaya 3D yang mata dan cahayanya mengikuti status (online, memuat, cache/pemakaian tinggi, offline). Setiap kartu notifikasi menampilkan Nano dengan reaksinya sendiri (selesai, butuh izin, workflow lulus atau gagal, layanan down atau pulih, waktu salat); bergerak beberapa detik lalu diam. Di notch collapsed Nano diam supaya CPU saat idle tetap rendah.
- **Ikon power** (kanan atas saat expanded) menyembunyikan notch. Nyalakan lagi lewat ikon menu bar atau buka ulang app.
- Mac tanpa notch memakai notch virtual selebar 190 pt di tengah atas layar.

## Bahasa

Tampilan tersedia dalam **bahasa Inggris dan Indonesia**. Secara default mengikuti bahasa macOS; bisa diganti di Pengaturan › Umum (atau lewat ikon menu bar di *Bahasa / Language*).

## Kebutuhan

- macOS 13 atau lebih baru
- Xcode Command Line Tools (`xcode-select --install`)
- [Claude Code](https://claude.com/claude-code) terpasang dan sudah login (angka quota berasal dari sini)

## Pasang

Unduh `NotchPeek-x.y.z.zip` dari [rilis terbaru](https://github.com/zevenpixel/notchpeek/releases/latest), ekstrak, lalu pindahkan `NotchPeek.app` ke Applications. App belum dinotarisasi, jadi saat pertama dibuka klik kanan lalu pilih *Open* (atau lihat Pemecahan masalah). Setelah itu jalankan `./scripts/install.sh` dari repo ini untuk menghubungkannya ke Claude Code (lihat di bawah).

## Build dan jalankan

```bash
git clone <repo ini>
cd NotchPeek
chmod +x build-app.sh scripts/*.sh
./build-app.sh
open NotchPeek.app
```

`build-app.sh` membuat build release, membungkusnya jadi `.app` (hanya di menu bar, `LSUIElement`), dan menandatanganinya ad-hoc dengan aturan identitas tetap, supaya izin Kalender dan Pengingat tidak hilang setiap build ulang. Untuk debug cepat: `swift run`.

Saat pertama dijalankan, macOS meminta izin **Kalender** dan **Pengingat**. Pilih *Izinkan* (akses penuh).

## Sumber angka quota

Disarankan: **status line Claude Code.** Claude Code mengirim objek `rate_limits` (jendela 5 jam dan 7 hari) ke skrip status line. Satu skrip NotchPeek menyimpannya ke `~/.claude/notchpeek-usage.json`, lalu app membaca berkas itu. Tanpa panggilan jaringan dan tanpa token.

Satu pemasang menyiapkan semua yang dibutuhkan NotchPeek di Claude Code (kuota, notifikasi, dan chip nama tool):

```bash
./scripts/install.sh
```

- Skrip ini menyalin satu berkas, `notchpeek.py`, ke `~/.claude/` dan mengubah `~/.claude/settings.json` (cadangan: `settings.json.bak-notchpeek`). Aman dijalankan berulang. Pemasangan lama (`notchpeek-hook.py` / `notchpeek-statusline.sh`) dimigrasikan otomatis.
- Status line yang sudah kamu pakai tetap jalan (dibungkus). Hook milikmu yang lain tidak disentuh.
- Mulai ulang Claude Code dan kirim satu pesan, lalu cek: `cat ~/.claude/notchpeek-usage.json`.
- Angka diperbarui setiap Claude Code menerima respons. Bila lebih dari 30 menit tidak ada pembaruan, status menjadi **Cache**.
- Persentasenya milik akun (dibagi dengan Claude Desktop dan claude.ai), tetapi hanya diperbarui saat Claude Code dipakai.

Cadangan, hanya bila berkas di atas belum ada:

1. **Endpoint usage tidak resmi** (`RemoteUsageService.swift`), memakai token OAuth Claude Code dari Keychain (`Claude Code-credentials`, dibaca lewat `/usr/bin/security`, hanya di memori). Endpoint ini tidak terdokumentasi, bisa berubah kapan saja, dan sering membalas **HTTP 429**. App membatasi laju dan menunda sendiri.
2. **Log lokal** (`LocalUsageService.swift`) di `~/.claude/projects/**/*.jsonl` untuk jumlah token, dibaca hanya saat data salah satu jendela quota tidak ada. Hanya Claude Code di Mac ini, bukan persentase resmi.

## Notifikasi Claude Code

Claude Code bisa menjalankan perintah kecil ("hook") saat prompt dimulai, tool selesai, butuh izin, task berakhir, dan sesi ditutup. `./scripts/install.sh` (di atas) memasangnya juga; setelah itu mulai ulang Claude Code. Tiap sesi menulis berkas status kecil ke `~/.claude/notchpeek-events/` yang diamati app.

- Pengaturan › *Notifikasi*: matikan notifikasi, hanya task lebih dari 30 detik, sembunyikan toast bila terminal sudah di depan.
- **Buka terminal** di iTerm2 meminta izin Automation sekali, agar bisa memilih tab yang tepat.
- Hook hanya memberi tahu. Menyetujui izin tetap dilakukan di terminal.
- Hook `PreToolUse` dan `PostToolUse` berjalan di setiap tool call (±20 ms): yang pertama mencatat tool yang dipakai, yang kedua menghapus status "butuh izin". Hapus entri itu dari `settings.json` bila tidak mau; notch lalu menampilkan "Bekerja" dan toast kuning hilang saat task berakhir.

## Suara

**Mode senyap** (tombol lonceng di notch expanded, Pengaturan › *Notifikasi*, atau menu bar) mematikan semua kartu notifikasi dan suara. Yang masuk selama mode ini aktif tidak ditampilkan belakangan; label status di notch collapsed tetap tampil.

Pengaturan › *Notifikasi* (atau ikon menu bar › *Suara*) punya satu entri per kejadian, masing-masing dengan saklar dan pilihan 14 suara sistem macOS (memilih satu langsung memutar pratinjaunya):

- *Task Claude selesai*: diputar bersama toast "selesai".
- *Claude butuh izin*: diputar bersama toast kuning "butuh izin".
- *Meeting sebentar lagi*: diputar sekali sebelum meeting mulai. Pilih 1, 5, 10, 15, atau 30 menit sebelumnya (default 5).
- *Pengingat jatuh tempo*: diputar sekali saat pengingat berjam jatuh tempo. Pengingat yang sudah terlambat lebih dari 5 menit saat app dibuka tidak berbunyi.

Tiap item hanya berbunyi sekali, dan tidak ada yang berbunyi dalam 20 detik pertama setelah app dibuka.

## Kalender dan Pengingat

- Kalender membaca semua kalender di aplikasi Kalender macOS (tambahkan akun Google di Pengaturan Sistem › Akun Internet). Event seharian, dibatalkan, dan yang kamu tolak diabaikan.
- Pengingat membaca semua daftar di aplikasi Pengingat. Pengingat yang hanya punya tanggal (tanpa jam) tampil sebagai penanda putus-putus di tepi kiri, berlabel "Seharian".
- Atur batasnya di `CalendarStore.leadTime` serta `ReminderStore.leadTime` / `overdueChipWindow`.

## Privasi

Pemakaian Claude, aktivitas Claude Code, Kalender, dan Pengingat diproses lokal. NotchPeek membaca `~/.claude` (termasuk pesan terakhir Claude dari task yang selesai, hanya ditampilkan di toast dan tidak disimpan di tempat lain), Kalender, dan Pengingat di Mac kamu, dan tidak pernah mengirimnya ke mana pun.

Permintaan jaringan hanya terjadi untuk fitur opsional yang kamu aktifkan:

- **Waktu Salat:** `api.aladhan.com` menerima kota dan tanggal yang kamu atur di Pengaturan.
- **Series & anime:** `api.tvmaze.com` dan `graphql.anilist.co` menerima judul yang kamu cari dan ikuti.
- **Status:** hanya alamat Uptime Kuma yang kamu isi yang dihubungi, tanpa kredensial apa pun. Jika tujuan SSH diisi, NotchPeek menjalankan `ssh` bawaan sistem ke sana; key dan `~/.ssh/config` ditangani `ssh` sendiri, dan password tidak diminta atau disimpan.
- **Workflow:** `api.github.com` menerima nama repo dan token GitHub kamu (disimpan di Keychain).
- **Cadangan usage:** endpoint usage Anthropic dipanggil hanya bila berkas status line belum ada.

## Pemecahan masalah

| Masalah | Solusi |
|---|---|
| Header menulis "izin Kalender/Pengingat belum ada" | Beri izin di Pengaturan Sistem › Privasi & Keamanan, atau ketuk teks oranye untuk meminta lagi. |
| Dialog izin tidak muncul | `tccutil reset All id.web.nanio.notchpeek`, lalu buka ulang app. |
| Status tetap **Cache** | Kirim pesan di Claude Code, lalu `cat ~/.claude/notchpeek-usage.json` dan bandingkan `updated` dengan `date +%s`. |
| HTTP 429 dari endpoint cadangan | Pakai cara status line di atas; jangan membuka ulang app berulang kali. |
| Tidak ada toast saat task selesai | `ls ~/.claude/notchpeek-events/` harus menampilkan berkas setelah kamu mengirim prompt. Bila kosong, jalankan lagi `./scripts/install.sh` dan mulai ulang Claude Code. Task di bawah 30 detik dilewati secara default (Pengaturan › Notifikasi). |
| Notch hilang | Klik ikon gauge di menu bar › *Nyalakan notch*, atau `open NotchPeek.app`. |
| Gatekeeper memblokir app unduhan | Klik kanan `NotchPeek.app` › *Open*, atau `xattr -dr com.apple.quarantine NotchPeek.app`. App ditandatangani ad-hoc, tidak dinotarisasi. Bisa juga build dari source. |

## Lisensi

[MIT](LICENSE)
