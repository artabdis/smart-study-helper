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
