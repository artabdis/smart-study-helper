#!/usr/bin/env bash
set -e
mkdir -p ~/smart-study-helper/static
cd ~/smart-study-helper

cat << 'EOF_SMART_APP_PY' > app.py
"""Smart Study Helper - Lightweight web app for Google Cloud Shell & Cloud Run."""

from __future__ import annotations

from http.server import HTTPServer, BaseHTTPRequestHandler
import json
import math
import os
import random
import re
import urllib.error
import urllib.request
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
STATIC_DIR = BASE_DIR / "static"

STOPWORDS_ID_EN = {
    "yang", "dan", "di", "ke", "dari", "untuk", "pada", "dengan", "adalah",
    "ini", "itu", "atau", "juga", "oleh", "sebagai", "dalam", "akan", "tidak",
    "bisa", "dapat", "ada", "karena", "agar", "serta", "jika", "maka", "saat",
    "hal", "seperti", "antara", "lebih", "sudah", "telah", "kita", "kami",
    "mereka", "anda", "saya", "tersebut", "bahwa", "namun", "tetapi", "hanya",
    "satu", "dua", "tiga", "secara", "yaitu", "yakni", "hingga", "sampai",
    "the", "and", "for", "that", "with", "this", "from", "are", "was", "were",
    "have", "has", "had", "not", "but", "can", "will", "into", "about", "more",
    "when", "where", "which", "their", "there", "these", "those", "such", "also",
    "than", "then", "them", "they", "been", "being", "each", "other", "some",
    "most", "very", "just", "only", "over", "after", "before", "between",
}

CONTENT_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".js": "application/javascript; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".svg": "image/svg+xml",
    ".png": "image/png",
}


def tokenize_words(text: str) -> list[str]:
    """Extract lowercase alphabetic tokens with length >= 3."""
    return re.findall(r"[a-zA-ZÀ-ÿ]{3,}", text.lower())


def split_sentences(text: str) -> list[str]:
    """Split text into clean, non-empty sentences."""
    cleaned = re.sub(r"\s+", " ", text.strip())
    if not cleaned:
        return []
    parts = re.split(r"(?<=[.!?])\s+", cleaned)
    return [s.strip() for s in parts if len(s.strip()) > 15]


def extract_keywords(text: str, limit: int = 6) -> list[str]:
    """Return top frequent non-stopword terms from text."""
    freq: dict[str, int] = {}
    for word in tokenize_words(text):
        if word not in STOPWORDS_ID_EN:
            freq[word] = freq.get(word, 0) + 1
    ranked = sorted(freq.items(), key=lambda item: (-item[1], -len(item[0]), item[0]))
    return [word for word, _ in ranked[:limit]]


def local_summarize(text: str, max_points: int = 4) -> dict:
    """Summarize notes using sentence frequency scoring (zero dependencies)."""
    sentences = split_sentences(text)
    words = tokenize_words(text)
    word_count = len(text.split())
    reading_minutes = max(1, math.ceil(word_count / 180))

    if not sentences:
        summary_points = [text.strip()] if text.strip() else []
        return {
            "mode": "Smart Offline Engine",
            "summary": summary_points,
            "keywords": extract_keywords(text),
            "stats": {
                "words": word_count,
                "sentences": len(sentences),
                "reading_minutes": reading_minutes,
            },
        }

    freq: dict[str, int] = {}
    for w in words:
        if w not in STOPWORDS_ID_EN:
            freq[w] = freq.get(w, 0) + 1

    max_freq = max(freq.values(), default=1)
    norm_freq = {k: v / max_freq for k, v in freq.items()}

    scored: list[tuple[int, float, str]] = []
    for idx, sent in enumerate(sentences):
        sent_words = tokenize_words(sent)
        if not sent_words:
            continue
        score = sum(norm_freq.get(w, 0.0) for w in sent_words) / math.sqrt(len(sent_words))
        # Slight boost for opening sentences that introduce the topic
        if idx == 0:
            score *= 1.15
        scored.append((idx, score, sent))

    top_count = min(max_points, max(1, len(scored)))
    top_scored = sorted(scored, key=lambda x: x[1], reverse=True)[:top_count]
    # Restore original reading order
    ordered_summary = [item[2] for item in sorted(top_scored, key=lambda x: x[0])]

    return {
        "mode": "Smart Offline Engine",
        "summary": ordered_summary,
        "keywords": extract_keywords(text, limit=6),
        "stats": {
            "words": word_count,
            "sentences": len(sentences),
            "reading_minutes": reading_minutes,
        },
    }


def local_generate_quiz(text: str, num_questions: int = 4) -> dict:
    """Create fill-in-the-blank multiple-choice questions from key sentences."""
    sentences = split_sentences(text)
    keywords = extract_keywords(text, limit=16)

    if len(sentences) < 1 or len(keywords) < 4:
        return {
            "mode": "Smart Offline Engine",
            "questions": [],
            "error": "Materi terlalu singkat. Masukkan minimal 2-3 kalimat lengkap agar kuis bisa dibuat.",
        }

    questions = []
    used_answers: set[str] = set()

    for sent in sentences:
        if len(questions) >= num_questions:
            break
        sent_tokens = re.findall(r"\b[a-zA-ZÀ-ÿ]{4,}\b", sent)
        candidates = [
            tok for tok in sent_tokens
            if tok.lower() not in STOPWORDS_ID_EN and tok.lower() not in used_answers
        ]
        if not candidates:
            continue

        # Prefer words present in top keywords
        target = next((c for c in candidates if c.lower() in keywords), candidates[0])
        used_answers.add(target.lower())

        masked = re.sub(rf"\b{re.escape(target)}\b", "______", sent, count=1)
        distractors = [
            kw.capitalize() if target[0].isupper() else kw
            for kw in keywords
            if kw != target.lower()
        ]
        random.shuffle(distractors)
        if len(distractors) < 3:
            fallback_pool = ["sistem", "proses", "metode", "analisis", "struktur", "konsep"]
            for fb in fallback_pool:
                if fb != target.lower() and fb not in [d.lower() for d in distractors]:
                    distractors.append(fb)

        options = [target] + distractors[:3]
        random.shuffle(options)
        answer_index = options.index(target)

        questions.append({
            "question": f"Lengkapi pernyataan berikut berdasarkan materi:\n\"{masked}\"",
            "options": options,
            "answer_index": answer_index,
            "explanation": f"Kata yang tepat sesuai materi adalah \"{target}\".",
        })

    return {
        "mode": "Smart Offline Engine",
        "questions": questions,
    }


def call_gemini_json(prompt: str) -> dict | None:
    """Call Gemini REST API when GEMINI_API_KEY is available; return None on fallback."""
    api_key = os.environ.get("GEMINI_API_KEY", "").strip()
    if not api_key:
        return None

    model = os.environ.get("GEMINI_MODEL", "gemini-2.5-flash")
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={api_key}"
    payload = {
        "contents": [{"parts": [{"text": prompt}]}],
        "generationConfig": {
            "responseMimeType": "application/json",
            "temperature": 0.4,
        },
    }
    req = urllib.request.Request(
        url,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            body = json.loads(resp.read().decode("utf-8"))
        text_out = body["candidates"][0]["content"]["parts"][0]["text"]
        return json.loads(text_out)
    except (urllib.error.URLError, KeyError, IndexError, json.JSONDecodeError, TimeoutError):
        return None


def summarize_notes(text: str) -> dict:
    """Summarize notes via Gemini if configured, else use local engine."""
    prompt = (
        "Ringkas materi kuliah berikut dalam bahasa Indonesia yang jelas. "
        "Kembalikan JSON dengan format persis: "
        '{"summary": ["poin 1", "poin 2", "poin 3", "poin 4"], '
        '"keywords": ["kata1", "kata2", "kata3", "kata4", "kata5"]}.\n\n'
        f"Materi:\n{text}"
    )
    ai_result = call_gemini_json(prompt)
    word_count = len(text.split())
    sentences = split_sentences(text)
    if ai_result and isinstance(ai_result.get("summary"), list):
        return {
            "mode": "Gemini AI",
            "summary": ai_result["summary"][:6],
            "keywords": ai_result.get("keywords", extract_keywords(text))[:6],
            "stats": {
                "words": word_count,
                "sentences": len(sentences),
                "reading_minutes": max(1, math.ceil(word_count / 180)),
            },
        }
    return local_summarize(text)


def generate_quiz(text: str) -> dict:
    """Generate quiz via Gemini if configured, else use local engine."""
    prompt = (
        "Buat 4 soal pilihan ganda berbahasa Indonesia berdasarkan materi berikut untuk menguji pemahaman mahasiswa. "
        "Kembalikan JSON dengan format persis: "
        '{"questions": [{"question": "...", "options": ["A", "B", "C", "D"], "answer_index": 0, "explanation": "..."}]}.\n\n'
        f"Materi:\n{text}"
    )
    ai_result = call_gemini_json(prompt)
    if ai_result and isinstance(ai_result.get("questions"), list) and ai_result["questions"]:
        return {
            "mode": "Gemini AI",
            "questions": ai_result["questions"][:5],
        }
    return local_generate_quiz(text)


def build_study_schedule(topics: list[dict], total_minutes: int) -> dict:
    """Allocate study time across topics weighted by priority with Pomodoro breaks."""
    priority_weights = {"high": 3, "medium": 2, "low": 1}
    valid_topics = [t for t in topics if str(t.get("name", "")).strip()]
    if not valid_topics or total_minutes < 15:
        return {"schedule": [], "total_focus": 0, "total_break": 0}

    total_weight = sum(priority_weights.get(t.get("priority", "medium"), 2) for t in valid_topics)
    # Reserve ~15% of time for short breaks when session > 45 minutes
    focus_budget = int(total_minutes * 0.85) if total_minutes >= 45 else total_minutes

    schedule = []
    current_minute = 0
    total_focus = 0
    total_break = 0

    for idx, topic in enumerate(valid_topics):
        weight = priority_weights.get(topic.get("priority", "medium"), 2)
        duration = max(15, round((weight / total_weight) * focus_budget / 5) * 5)
        if idx == len(valid_topics) - 1:
            remaining = focus_budget - total_focus
            if remaining >= 10:
                duration = remaining

        schedule.append({
            "type": "focus",
            "topic": topic["name"].strip(),
            "priority": topic.get("priority", "medium"),
            "minutes": duration,
            "start_offset": current_minute,
            "end_offset": current_minute + duration,
        })
        current_minute += duration
        total_focus += duration

        if idx < len(valid_topics) - 1 and total_minutes >= 45:
            break_min = 10 if duration >= 40 else 5
            schedule.append({
                "type": "break",
                "topic": "Istirahat Singkat & Peregangan",
                "priority": "break",
                "minutes": break_min,
                "start_offset": current_minute,
                "end_offset": current_minute + break_min,
            })
            current_minute += break_min
            total_break += break_min

    return {
        "schedule": schedule,
        "total_focus": total_focus,
        "total_break": total_break,
    }


class StudyHelperHandler(BaseHTTPRequestHandler):
    """HTTP request handler serving static UI and JSON API endpoints."""

    def _send_json(self, status: int, data: dict) -> None:
        raw = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def _read_json_body(self) -> dict:
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0 or length > 200_000:
            return {}
        raw = self.rfile.read(length)
        try:
            return json.loads(raw.decode("utf-8"))
        except json.JSONDecodeError:
            return {}

    def do_GET(self) -> None:
        clean_path = self.path.split("?")[0]
        if clean_path == "/api/health":
            self._send_json(200, {
                "status": "ok",
                "gemini_configured": bool(os.environ.get("GEMINI_API_KEY", "").strip()),
            })
            return

        rel_path = "index.html" if clean_path == "/" else clean_path.lstrip("/")
        target = (STATIC_DIR / rel_path).resolve()
        if not str(target).startswith(str(STATIC_DIR.resolve())) or not target.is_file():
            self.send_error(404, "File not found")
            return

        content_type = CONTENT_TYPES.get(target.suffix.lower(), "application/octet-stream")
        data = target.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self) -> None:
        clean_path = self.path.split("?")[0]
        body = self._read_json_body()

        if clean_path == "/api/summarize":
            text = str(body.get("text", "")).strip()
            if len(text) < 20:
                self._send_json(400, {"error": "Masukkan teks materi minimal 20 karakter."})
                return
            self._send_json(200, summarize_notes(text))
            return

        if clean_path == "/api/quiz":
            text = str(body.get("text", "")).strip()
            if len(text) < 30:
                self._send_json(400, {"error": "Masukkan teks materi minimal 30 karakter untuk membuat kuis."})
                return
            self._send_json(200, generate_quiz(text))
            return

        if clean_path == "/api/schedule":
            topics = body.get("topics", [])
            try:
                total_minutes = int(body.get("total_minutes", 90))
            except (TypeError, ValueError):
                total_minutes = 90
            result = build_study_schedule(topics, total_minutes)
            if not result["schedule"]:
                self._send_json(400, {"error": "Tambahkan minimal 1 topik dan durasi minimal 15 menit."})
                return
            self._send_json(200, result)
            return

        self._send_json(404, {"error": "Endpoint tidak ditemukan"})

    def log_message(self, format: str, *args) -> None:
        print(f"[SmartStudyHelper] {self.address_string()} - {format % args}")


def main() -> None:
    port = int(os.environ.get("PORT", "8080"))
    server = HTTPServer(("0.0.0.0", port), StudyHelperHandler)
    mode = "Gemini AI + Offline Fallback" if os.environ.get("GEMINI_API_KEY") else "Smart Offline Engine"
    print(f"Smart Study Helper berjalan di http://0.0.0.0:{port} ({mode})")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nServer dihentikan.")
        server.server_close()


if __name__ == "__main__":
    main()

EOF_SMART_APP_PY

cat << 'EOF_SMART_INDEX_HTML' > static/index.html
<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Smart Study Helper — Asisten Belajar Inovatif</title>
  <link rel="stylesheet" href="/style.css" />
</head>
<body>
  <div class="app-shell">
    <header class="topbar">
      <div class="brand">
        <div class="logo">SS</div>
        <div>
          <h1>Smart Study Helper</h1>
          <p>Ringkas materi, latihan kuis otomatis, dan atur fokus belajar dalam satu tempat</p>
        </div>
      </div>
      <div id="engine-badge" class="badge">Memeriksa mode...</div>
    </header>

    <nav class="tabs" aria-label="Menu Utama">
      <button class="tab active" data-tab="notes">1. Ringkas & Kuis Materi</button>
      <button class="tab" data-tab="planner">2. Jadwal & Timer Fokus</button>
    </nav>

    <main>
      <!-- TAB 1: NOTES & QUIZ -->
      <section id="tab-notes" class="tab-panel active">
        <div class="grid-two">
          <div class="card">
            <div class="card-head">
              <h2>Catatan / Materi Kuliah</h2>
              <button id="btn-sample" class="btn btn-ghost" type="button">Muat Contoh Materi</button>
            </div>
            <textarea id="notes-input" rows="11" placeholder="Tempel catatan kuliah, ringkasan artikel, atau teks pembelajaran di sini..."></textarea>
            <div class="actions">
              <button id="btn-summarize" class="btn btn-primary" type="button">Ringkas Materi</button>
              <button id="btn-quiz" class="btn btn-accent" type="button">Buat Kuis Latihan</button>
              <button id="btn-clear" class="btn btn-ghost" type="button">Bersihkan</button>
            </div>
            <p id="notes-error" class="error-msg" hidden></p>
          </div>

          <div class="card">
            <div class="card-head">
              <h2>Hasil Ringkasan Cerdas</h2>
              <span id="summary-mode" class="pill" hidden></span>
            </div>
            <div id="summary-empty" class="empty-state">
              Klik <strong>Ringkas Materi</strong> untuk melihat poin penting, kata kunci konsep, dan estimasi waktu baca.
            </div>
            <div id="summary-result" hidden>
              <div class="stats-row" id="summary-stats"></div>
              <h3>Poin Penting</h3>
              <ul id="summary-points" class="summary-list"></ul>
              <h3>Kata Kunci Utama</h3>
              <div id="summary-keywords" class="keywords"></div>
            </div>
          </div>
        </div>

        <div class="card quiz-card" id="quiz-section" hidden>
          <div class="card-head">
            <h2>Kuis Latihan Otomatis</h2>
            <span id="quiz-mode" class="pill"></span>
          </div>
          <div id="quiz-list" class="quiz-list"></div>
          <div class="actions">
            <button id="btn-check-quiz" class="btn btn-primary" type="button">Periksa Jawaban</button>
            <span id="quiz-score" class="score-badge" hidden></span>
          </div>
        </div>
      </section>

      <!-- TAB 2: STUDY PLANNER & POMODORO -->
      <section id="tab-planner" class="tab-panel">
        <div class="grid-two">
          <div class="card">
            <div class="card-head">
              <h2>Perencana Jadwal Belajar</h2>
            </div>
            <div class="field-row">
              <label for="total-minutes">Total Waktu Tersedia (menit)</label>
              <input id="total-minutes" type="number" min="15" max="480" value="90" />
            </div>

            <div class="topic-form">
              <input id="topic-name" type="text" placeholder="Contoh: Cloud Computing / Basis Data" />
              <select id="topic-priority" aria-label="Prioritas">
                <option value="high">Prioritas Tinggi</option>
                <option value="medium" selected>Prioritas Sedang</option>
                <option value="low">Prioritas Rendah</option>
              </select>
              <button id="btn-add-topic" class="btn btn-ghost" type="button">+ Tambah</button>
            </div>

            <ul id="topic-list" class="topic-list"></ul>

            <div class="actions">
              <button id="btn-generate-schedule" class="btn btn-primary" type="button">Buat Jadwal Belajar</button>
            </div>
            <p id="planner-error" class="error-msg" hidden></p>

            <div id="schedule-result" class="schedule-result" hidden></div>
          </div>

          <div class="card timer-card">
            <div class="card-head">
              <h2>Timer Fokus Pomodoro</h2>
              <span id="timer-phase" class="pill">Sesi Fokus</span>
            </div>
            <div class="timer-display" id="timer-display">25:00</div>
            <div class="timer-presets">
              <button class="btn btn-ghost preset-btn active" data-mins="25" data-label="Sesi Fokus" type="button">25m Fokus</button>
              <button class="btn btn-ghost preset-btn" data-mins="5" data-label="Istirahat Singkat" type="button">5m Istirahat</button>
              <button class="btn btn-ghost preset-btn" data-mins="15" data-label="Review Cepat" type="button">15m Review</button>
            </div>
            <div class="actions center">
              <button id="btn-timer-toggle" class="btn btn-primary" type="button">Mulai</button>
              <button id="btn-timer-reset" class="btn btn-ghost" type="button">Reset</button>
            </div>
            <p class="timer-tip">Tip: Gunakan tombol di jadwal sebelah kiri atau preset di atas untuk langsung memulai sesi belajar.</p>
          </div>
        </div>
      </section>
    </main>
  </div>

  <script src="/app.js"></script>
</body>
</html>

EOF_SMART_INDEX_HTML

cat << 'EOF_SMART_STYLE_CSS' > static/style.css
:root {
  --bg: #0f172a;
  --surface: #1e293b;
  --surface-soft: #26334a;
  --border: #334155;
  --text: #f8fafc;
  --muted: #94a3b8;
  --primary: #3b82f6;
  --primary-hover: #2563eb;
  --accent: #10b981;
  --accent-hover: #059669;
  --danger: #ef4444;
  --warn: #f59e0b;
}

* {
  box-sizing: border-box;
}

body {
  margin: 0;
  font-family: "Segoe UI", system-ui, -apple-system, sans-serif;
  background: radial-gradient(circle at top right, #1e3a8a 0%, var(--bg) 48%);
  color: var(--text);
  min-height: 100vh;
}

.app-shell {
  max-width: 1120px;
  margin: 0 auto;
  padding: 24px 18px 48px;
}

.topbar {
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 16px;
  flex-wrap: wrap;
  margin-bottom: 20px;
}

.brand {
  display: flex;
  align-items: center;
  gap: 14px;
}

.logo {
  width: 46px;
  height: 46px;
  border-radius: 12px;
  background: linear-gradient(135deg, var(--primary), var(--accent));
  display: grid;
  place-items: center;
  font-weight: 800;
  font-size: 18px;
  letter-spacing: 0.5px;
}

.brand h1 {
  margin: 0;
  font-size: 1.45rem;
}

.brand p {
  margin: 4px 0 0;
  color: var(--muted);
  font-size: 0.92rem;
}

.badge, .pill {
  padding: 6px 12px;
  border-radius: 999px;
  background: var(--surface);
  border: 1px solid var(--border);
  color: #cbd5e1;
  font-size: 0.82rem;
  font-weight: 600;
}

.tabs {
  display: flex;
  gap: 10px;
  margin-bottom: 18px;
  flex-wrap: wrap;
}

.tab {
  padding: 10px 18px;
  border-radius: 10px;
  border: 1px solid var(--border);
  background: var(--surface);
  color: var(--muted);
  font-weight: 600;
  cursor: pointer;
  transition: 0.15s ease;
}

.tab.active {
  background: var(--primary);
  border-color: var(--primary);
  color: #fff;
}

.tab-panel {
  display: none;
}

.tab-panel.active {
  display: block;
}

.grid-two {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(320px, 1fr));
  gap: 18px;
}

.card {
  background: rgba(30, 41, 59, 0.92);
  border: 1px solid var(--border);
  border-radius: 14px;
  padding: 18px;
  box-shadow: 0 12px 30px rgba(0, 0, 0, 0.25);
}

.card-head {
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 10px;
  margin-bottom: 12px;
}

.card-head h2 {
  margin: 0;
  font-size: 1.1rem;
}

textarea, input, select {
  width: 100%;
  background: #0f172a;
  color: var(--text);
  border: 1px solid var(--border);
  border-radius: 10px;
  padding: 10px 12px;
  font-size: 0.95rem;
  font-family: inherit;
}

textarea:focus, input:focus, select:focus {
  outline: 2px solid var(--primary);
  border-color: transparent;
}

.actions {
  display: flex;
  gap: 10px;
  flex-wrap: wrap;
  margin-top: 12px;
  align-items: center;
}

.actions.center {
  justify-content: center;
}

.btn {
  border: none;
  border-radius: 10px;
  padding: 10px 16px;
  font-weight: 600;
  font-size: 0.9rem;
  cursor: pointer;
  transition: 0.15s ease;
}

.btn-primary {
  background: var(--primary);
  color: #fff;
}

.btn-primary:hover {
  background: var(--primary-hover);
}

.btn-accent {
  background: var(--accent);
  color: #fff;
}

.btn-accent:hover {
  background: var(--accent-hover);
}

.btn-ghost {
  background: var(--surface-soft);
  color: #e2e8f0;
  border: 1px solid var(--border);
}

.btn-ghost:hover {
  background: #334155;
}

.btn:disabled {
  opacity: 0.6;
  cursor: not-allowed;
}

.empty-state {
  color: var(--muted);
  padding: 28px 12px;
  text-align: center;
  border: 1px dashed var(--border);
  border-radius: 10px;
  line-height: 1.5;
}

.stats-row {
  display: flex;
  gap: 10px;
  flex-wrap: wrap;
  margin-bottom: 14px;
}

.stat-chip {
  background: var(--surface-soft);
  border: 1px solid var(--border);
  border-radius: 8px;
  padding: 6px 10px;
  font-size: 0.85rem;
  color: #cbd5e1;
}

.summary-list {
  padding-left: 20px;
  margin: 8px 0 16px;
  line-height: 1.6;
}

.summary-list li {
  margin-bottom: 8px;
}

.keywords {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
}

.kw-tag {
  background: rgba(59, 130, 246, 0.18);
  border: 1px solid rgba(59, 130, 246, 0.45);
  color: #93c5fd;
  padding: 5px 11px;
  border-radius: 999px;
  font-size: 0.85rem;
  font-weight: 600;
}

.quiz-card {
  margin-top: 18px;
}

.quiz-list {
  display: grid;
  gap: 14px;
}

.quiz-item {
  background: #0f172a;
  border: 1px solid var(--border);
  border-radius: 12px;
  padding: 14px;
}

.quiz-question {
  margin: 0 0 10px;
  white-space: pre-line;
  font-weight: 600;
  line-height: 1.5;
}

.quiz-options {
  display: grid;
  gap: 8px;
}

.quiz-option {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 9px 12px;
  border-radius: 8px;
  background: var(--surface);
  border: 1px solid var(--border);
  cursor: pointer;
}

.quiz-option input {
  width: auto;
}

.quiz-option.correct {
  border-color: var(--accent);
  background: rgba(16, 185, 129, 0.16);
}

.quiz-option.wrong {
  border-color: var(--danger);
  background: rgba(239, 68, 68, 0.16);
}

.quiz-explanation {
  margin-top: 8px;
  font-size: 0.88rem;
  color: #cbd5e1;
}

.score-badge {
  font-weight: 700;
  padding: 8px 14px;
  border-radius: 10px;
  background: rgba(16, 185, 129, 0.2);
  color: #6ee7b7;
}

.error-msg {
  color: #fca5a5;
  margin: 10px 0 0;
  font-size: 0.9rem;
}

.field-row {
  margin-bottom: 14px;
}

.field-row label {
  display: block;
  margin-bottom: 6px;
  font-size: 0.9rem;
  color: #cbd5e1;
}

.topic-form {
  display: grid;
  grid-template-columns: 1fr auto auto;
  gap: 8px;
}

.topic-list {
  list-style: none;
  padding: 0;
  margin: 14px 0;
  display: grid;
  gap: 8px;
}

.topic-item {
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 10px;
  background: #0f172a;
  border: 1px solid var(--border);
  border-radius: 10px;
  padding: 8px 12px;
}

.priority-high { color: #fca5a5; }
.priority-medium { color: #fde68a; }
.priority-low { color: #86efac; }

.schedule-result {
  margin-top: 16px;
  display: grid;
  gap: 8px;
}

.schedule-block {
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 10px;
  padding: 10px 12px;
  border-radius: 10px;
  background: #0f172a;
  border-left: 4px solid var(--primary);
}

.schedule-block.break {
  border-left-color: var(--accent);
  opacity: 0.9;
}

.timer-card {
  text-align: center;
}

.timer-display {
  font-size: 4rem;
  font-weight: 800;
  letter-spacing: 2px;
  margin: 24px 0;
  font-variant-numeric: tabular-nums;
}

.timer-presets {
  display: flex;
  justify-content: center;
  gap: 8px;
  flex-wrap: wrap;
}

.preset-btn.active {
  border-color: var(--primary);
  color: #93c5fd;
}

.timer-tip {
  color: var(--muted);
  font-size: 0.88rem;
  margin-top: 18px;
}

@media (max-width: 640px) {
  .topic-form {
    grid-template-columns: 1fr;
  }
}

EOF_SMART_STYLE_CSS

cat << 'EOF_SMART_APP_JS' > static/app.js
const SAMPLE_TEXT = `Cloud Computing adalah penyediaan sumber daya komputasi seperti server, penyimpanan, basis data, jaringan, dan perangkat lunak melalui internet (cloud). Model utama cloud computing terbagi menjadi tiga layanan, yaitu Infrastructure as a Service (IaaS), Platform as a Service (PaaS), dan Software as a Service (SaaS). Keunggulan utama cloud computing meliputi skalabilitas otomatis, efisiensi biaya karena sistem bayar sesuai pemakaian, serta aksesibilitas dari mana saja. Dalam praktik pengembangan aplikasi modern, container seperti Docker dan layanan serverless seperti Cloud Run membantu developer men-deploy aplikasi lebih cepat tanpa harus mengelola server fisik secara manual.`;

const state = {
  quizQuestions: [],
  topics: [
    { name: "Cloud Computing", priority: "high" },
    { name: "Basis Data", priority: "medium" },
  ],
  timerSeconds: 25 * 60,
  timerInitialSeconds: 25 * 60,
  timerInterval: null,
};

function showError(elId, message) {
  const el = document.getElementById(elId);
  if (!message) {
    el.hidden = true;
    el.textContent = "";
    return;
  }
  el.textContent = message;
  el.hidden = false;
}

async function postJson(url, payload) {
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
  const data = await res.json();
  if (!res.ok) {
    throw new Error(data.error || "Terjadi kesalahan pada server.");
  }
  return data;
}

// Health check
fetch("/api/health")
  .then((r) => r.json())
  .then((data) => {
    const badge = document.getElementById("engine-badge");
    badge.textContent = data.gemini_configured
      ? "Mode: Gemini AI + Offline"
      : "Mode: Smart Offline Engine";
  })
  .catch(() => {
    document.getElementById("engine-badge").textContent = "Mode: Offline";
  });

// Tabs
document.querySelectorAll(".tab").forEach((tabBtn) => {
  tabBtn.addEventListener("click", () => {
    document.querySelectorAll(".tab").forEach((b) => b.classList.remove("active"));
    document.querySelectorAll(".tab-panel").forEach((p) => p.classList.remove("active"));
    tabBtn.classList.add("active");
    document.getElementById(`tab-${tabBtn.dataset.tab}`).classList.add("active");
  });
});

// Notes actions
const notesInput = document.getElementById("notes-input");

document.getElementById("btn-sample").addEventListener("click", () => {
  notesInput.value = SAMPLE_TEXT;
  showError("notes-error", "");
});

document.getElementById("btn-clear").addEventListener("click", () => {
  notesInput.value = "";
  showError("notes-error", "");
  document.getElementById("summary-result").hidden = true;
  document.getElementById("summary-empty").hidden = false;
  document.getElementById("summary-mode").hidden = true;
  document.getElementById("quiz-section").hidden = true;
});

document.getElementById("btn-summarize").addEventListener("click", async (e) => {
  const btn = e.currentTarget;
  showError("notes-error", "");
  btn.disabled = true;
  btn.textContent = "Meringkas...";
  try {
    const data = await postJson("/api/summarize", { text: notesInput.value });
    document.getElementById("summary-empty").hidden = true;
    document.getElementById("summary-result").hidden = false;

    const modeBadge = document.getElementById("summary-mode");
    modeBadge.textContent = data.mode;
    modeBadge.hidden = false;

    document.getElementById("summary-stats").innerHTML = `
      <span class="stat-chip">${data.stats.words} Kata</span>
      <span class="stat-chip">${data.stats.sentences} Kalimat</span>
      <span class="stat-chip">~${data.stats.reading_minutes} Menit Baca</span>
    `;

    const list = document.getElementById("summary-points");
    list.innerHTML = "";
    data.summary.forEach((pt) => {
      const li = document.createElement("li");
      li.textContent = pt;
      list.appendChild(li);
    });

    const kwWrap = document.getElementById("summary-keywords");
    kwWrap.innerHTML = "";
    data.keywords.forEach((kw) => {
      const span = document.createElement("span");
      span.className = "kw-tag";
      span.textContent = `#${kw}`;
      kwWrap.appendChild(span);
    });
  } catch (err) {
    showError("notes-error", err.message);
  } finally {
    btn.disabled = false;
    btn.textContent = "Ringkas Materi";
  }
});

document.getElementById("btn-quiz").addEventListener("click", async (e) => {
  const btn = e.currentTarget;
  showError("notes-error", "");
  btn.disabled = true;
  btn.textContent = "Membuat Kuis...";
  try {
    const data = await postJson("/api/quiz", { text: notesInput.value });
    if (!data.questions || data.questions.length === 0) {
      throw new Error(data.error || "Gagal membuat kuis dari teks ini.");
    }
    state.quizQuestions = data.questions;
    document.getElementById("quiz-mode").textContent = data.mode;
    document.getElementById("quiz-score").hidden = true;
    renderQuiz(data.questions);
    document.getElementById("quiz-section").hidden = false;
  } catch (err) {
    showError("notes-error", err.message);
  } finally {
    btn.disabled = false;
    btn.textContent = "Buat Kuis Latihan";
  }
});

function renderQuiz(questions) {
  const container = document.getElementById("quiz-list");
  container.innerHTML = "";
  questions.forEach((q, qIdx) => {
    const item = document.createElement("div");
    item.className = "quiz-item";

    const qText = document.createElement("p");
    qText.className = "quiz-question";
    qText.textContent = `${qIdx + 1}. ${q.question}`;
    item.appendChild(qText);

    const optsWrap = document.createElement("div");
    optsWrap.className = "quiz-options";
    q.options.forEach((opt, optIdx) => {
      const label = document.createElement("label");
      label.className = "quiz-option";
      label.dataset.q = qIdx;
      label.dataset.opt = optIdx;

      const radio = document.createElement("input");
      radio.type = "radio";
      radio.name = `quiz-${qIdx}`;
      radio.value = optIdx;

      const span = document.createElement("span");
      span.textContent = opt;

      label.appendChild(radio);
      label.appendChild(span);
      optsWrap.appendChild(label);
    });
    item.appendChild(optsWrap);

    const exp = document.createElement("p");
    exp.className = "quiz-explanation";
    exp.id = `quiz-exp-${qIdx}`;
    exp.hidden = true;
    item.appendChild(exp);

    container.appendChild(item);
  });
}

document.getElementById("btn-check-quiz").addEventListener("click", () => {
  let correct = 0;
  state.quizQuestions.forEach((q, qIdx) => {
    const selected = document.querySelector(`input[name="quiz-${qIdx}"]:checked`);
    const selectedIdx = selected ? Number(selected.value) : -1;
    const labels = document.querySelectorAll(`.quiz-option[data-q="${qIdx}"]`);
    labels.forEach((lbl) => {
      lbl.classList.remove("correct", "wrong");
      const optIdx = Number(lbl.dataset.opt);
      if (optIdx === q.answer_index) {
        lbl.classList.add("correct");
      } else if (optIdx === selectedIdx) {
        lbl.classList.add("wrong");
      }
    });
    if (selectedIdx === q.answer_index) {
      correct += 1;
    }
    const exp = document.getElementById(`quiz-exp-${qIdx}`);
    exp.textContent = q.explanation;
    exp.hidden = false;
  });

  const scoreEl = document.getElementById("quiz-score");
  const total = state.quizQuestions.length;
  const pct = Math.round((correct / total) * 100);
  scoreEl.textContent = `Skor: ${correct}/${total} (${pct}%)`;
  scoreEl.hidden = false;
});

// Study Planner
function renderTopics() {
  const list = document.getElementById("topic-list");
  list.innerHTML = "";
  const labels = { high: "Tinggi", medium: "Sedang", low: "Rendah" };

  state.topics.forEach((topic, idx) => {
    const li = document.createElement("li");
    li.className = "topic-item";

    const infoSpan = document.createElement("span");
    const strong = document.createElement("strong");
    strong.textContent = topic.name;
    const small = document.createElement("small");
    small.className = `priority-${topic.priority}`;
    small.textContent = ` (${labels[topic.priority] || "Sedang"})`;
    infoSpan.appendChild(strong);
    infoSpan.appendChild(small);

    const delBtn = document.createElement("button");
    delBtn.className = "btn btn-ghost";
    delBtn.type = "button";
    delBtn.textContent = "Hapus";
    delBtn.addEventListener("click", () => {
      state.topics.splice(idx, 1);
      renderTopics();
    });
    li.appendChild(infoSpan);
    li.appendChild(delBtn);
    list.appendChild(li);
  });
}

renderTopics();

document.getElementById("btn-add-topic").addEventListener("click", () => {
  const input = document.getElementById("topic-name");
  const priority = document.getElementById("topic-priority").value;
  const name = input.value.trim();
  if (!name) return;
  state.topics.push({ name, priority });
  input.value = "";
  showError("planner-error", "");
  renderTopics();
});

document.getElementById("btn-generate-schedule").addEventListener("click", async () => {
  showError("planner-error", "");
  const totalMinutes = Number(document.getElementById("total-minutes").value);
  try {
    const data = await postJson("/api/schedule", {
      topics: state.topics,
      total_minutes: totalMinutes,
    });
    const wrap = document.getElementById("schedule-result");
    wrap.innerHTML = `<h3>Rekomendasi Jadwal (${data.total_focus}m Fokus + ${data.total_break}m Istirahat)</h3>`;
    data.schedule.forEach((block) => {
      const div = document.createElement("div");
      div.className = `schedule-block ${block.type === "break" ? "break" : ""}`;

      const info = document.createElement("div");
      const title = document.createElement("strong");
      title.textContent = block.topic;
      const meta = document.createElement("div");
      meta.style.fontSize = "0.85rem";
      meta.style.color = "#94a3b8";
      meta.textContent = `Menit ke-${block.start_offset} s/d ${block.end_offset} (${block.minutes} menit)`;
      info.appendChild(title);
      info.appendChild(meta);

      const useBtn = document.createElement("button");
      useBtn.className = "btn btn-ghost";
      useBtn.type = "button";
      useBtn.textContent = "Set Timer";
      useBtn.addEventListener("click", () => {
        setTimer(block.minutes, block.topic);
      });
      div.appendChild(info);
      div.appendChild(useBtn);
      wrap.appendChild(div);
    });
    wrap.hidden = false;
  } catch (err) {
    showError("planner-error", err.message);
  }
});

// Pomodoro Timer
function formatSeconds(sec) {
  const m = String(Math.floor(sec / 60)).padStart(2, "0");
  const s = String(sec % 60).padStart(2, "0");
  return `${m}:${s}`;
}

function updateTimerUI() {
  document.getElementById("timer-display").textContent = formatSeconds(state.timerSeconds);
}

function stopTimer() {
  if (state.timerInterval) {
    clearInterval(state.timerInterval);
    state.timerInterval = null;
  }
  document.getElementById("btn-timer-toggle").textContent = "Mulai";
}

function setTimer(minutes, label) {
  stopTimer();
  state.timerInitialSeconds = minutes * 60;
  state.timerSeconds = minutes * 60;
  document.getElementById("timer-phase").textContent = label;
  updateTimerUI();
}

document.querySelectorAll(".preset-btn").forEach((btn) => {
  btn.addEventListener("click", () => {
    document.querySelectorAll(".preset-btn").forEach((b) => b.classList.remove("active"));
    btn.classList.add("active");
    setTimer(Number(btn.dataset.mins), btn.dataset.label);
  });
});

document.getElementById("btn-timer-toggle").addEventListener("click", () => {
  const toggleBtn = document.getElementById("btn-timer-toggle");
  if (state.timerInterval) {
    stopTimer();
    return;
  }
  toggleBtn.textContent = "Jeda";
  state.timerInterval = setInterval(() => {
    if (state.timerSeconds <= 0) {
      stopTimer();
      document.getElementById("timer-phase").textContent = "Selesai!";
      return;
    }
    state.timerSeconds -= 1;
    updateTimerUI();
  }, 1000);
});

document.getElementById("btn-timer-reset").addEventListener("click", () => {
  stopTimer();
  state.timerSeconds = state.timerInitialSeconds;
  updateTimerUI();
});

EOF_SMART_APP_JS

cat << 'EOF_SMART_DOCKERFILE' > Dockerfile
FROM python:3.12-slim

WORKDIR /app
COPY . .

ENV PORT=8080
EXPOSE 8080

CMD ["python3", "app.py"]

EOF_SMART_DOCKERFILE

echo "Smart Study Helper siap! Menjalankan server di port 8080..."
python3 app.py
