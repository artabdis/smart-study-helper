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
