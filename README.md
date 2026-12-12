# Smart Study Helper

Aplikasi web inovasi simpel untuk membantu mahasiswa belajar lebih efektif:
1. **Ringkas Materi Cerdas**: Mengekstrak poin penting, kata kunci konsep, dan estimasi waktu baca (mendukung **Gemini AI** jika `GEMINI_API_KEY` diset, serta otomatis berjalan dengan **Smart Offline Engine** tanpa API key).
2. **Kuis Latihan Otomatis**: Mengubah catatan menjadi soal pilihan ganda interaktif lengkap dengan skor dan pembahasan.
3. **Perencana Jadwal & Timer Pomodoro**: Membagi waktu belajar berdasarkan prioritas topik lengkap dengan timer fokus.

## Cara Menjalankan di Google Cloud Shell

1. Buka folder `smart-study-helper` di Cloud Shell (upload folder ini ke Cloud Shell atau clone dari repo).
2. Jalankan server:
   ```bash
   cd smart-study-helper
   python3 app.py
   ```
3. Klik ikon **Web Preview** (kanan atas di Cloud Shell) -> **Preview on port 8080**.

### Opsional: Aktifkan Mode Gemini AI
Jika ingin menggunakan Gemini AI untuk ringkasan & kuis:
```bash
export GEMINI_API_KEY="API_KEY_KAMU"
python3 app.py
```

### Opsional: Deploy ke Google Cloud Run
```bash
gcloud run deploy smart-study-helper \
  --source . \
  --region asia-southeast2 \
  --allow-unauthenticated
```
