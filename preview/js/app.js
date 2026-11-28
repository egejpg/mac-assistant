// Önizleme arayüzü. Davranış mantığı js/core/ altındadır (Swift paketindeki AssistantCore'un aynası).
// Bu dosya yalnızca Mac'te AppKit/SwiftUI'nin yapacağı işi taklit eder: girdiyi motora verir
// (öndeki uygulama, boşta süresi, butonlar), motorun döndürdüğü olayları uygular ve karakteri çizer.
import { AssistantEngine } from './core/engine.js';
import { ACTIVITY_STATES } from './core/stateMachine.js';
import { frameIndex } from './core/animation.js';
import { TransitionPlayer } from './core/transition.js';
import { dayKey, heatmapDays } from './core/focusLog.js';
import { pickMessage, renderNotification } from './core/messages.js';
import { timerView, focusSummary, formatCountdown, formatElapsed } from './core/display.js';
import { daysBetween, nextExam } from './core/exams.js';

const $ = (sel) => document.querySelector(sel);
const setText = (el, text) => { if (el.textContent !== text) el.textContent = text; };

// ---------- Ayarlar ----------
async function loadConfig() {
  const names = ['app-mapping', 'behavior', 'animations', 'messages'];
  const data = await Promise.all(names.map(async (name) => {
    const res = await fetch(`../config/${name}.json`, { cache: 'no-store' });
    if (!res.ok) throw new Error(`${name}.json: HTTP ${res.status}`);
    return res.json();
  }));
  return Object.fromEntries(names.map((n, i) => [n, data[i]]));
}

let cfg;
try {
  cfg = await loadConfig();
} catch (err) {
  $('#boot-error').hidden = false;
  $('#boot-error-detail').textContent = String(err);
  throw err;
}

const mapping = cfg['app-mapping'];
const behavior = cfg.behavior;
const anim = cfg.animations;
const messages = cfg.messages;
const ui = messages.ui;

const STATE_LABELS = {
  reading: 'Okuyor', writing: 'Not alıyor', watching: 'İzliyor', listening: 'Dinliyor',
  focus: 'Çalışıyor', break: 'Molada', sleeping: 'Uyuyor', neutral: 'Uyanık',
};
const stateIcon = (s) => anim.states[s]?.placeholder?.icon ?? '';
const stateText = (s) => `${stateIcon(s)} ${STATE_LABELS[s] ?? s}`.trim();

// ---------- Kalıcı veri (Mac'te JSONFileStore) ----------
const store = {
  get(key, fallback) {
    try { return JSON.parse(localStorage.getItem(key)) ?? fallback; } catch { return fallback; }
  },
  set(key, value) { localStorage.setItem(key, JSON.stringify(value)); },
};
const KEYS = { notes: 'macAssistant.notes', focusLog: 'macAssistant.focusLog', petPos: 'macAssistant.petPos', engine: 'macAssistant.engine', exams: 'macAssistant.exams' };

// ---------- Çekirdek: motor ----------
// Simülasyon saati: mantık bununla yürür (hızlandırılabilir). Çizim gerçek zamanla.
const sim = { now: Date.now() / 1000, speed: 1, lastInput: Date.now() / 1000 };
const markInput = () => { sim.lastInput = sim.now; };

const engine = new AssistantEngine({
  mapping, behavior, now: sim.now,
  focusLog: store.get(KEYS.focusLog, { sessions: [] }),
  snapshot: store.get(KEYS.engine, null), // sayfa yenilenince kronometre kaldığı yerden (Mac'te: engine.json)
  exams: store.get(KEYS.exams, []), // Mac'te: exams.json
  ui, // süre metinleri (haftalık özet: "1 sa 30 dk")
});
const { machine } = engine;
const saveEngine = () => store.set(KEYS.engine, engine.snapshot());
window.addEventListener('pagehide', saveEngine);

/** Motorun döndürdüğü olayları uygula (Mac'te: balon, UNUserNotification, JSONFileStore). */
function applyEvents(events) {
  for (const ev of events) {
    switch (ev.type) {
      case 'say': say(ev.event, ev.values); break;
      case 'notify': {
        const n = renderNotification(messages, ev.kind, ev.values);
        if (n) notify(n.title, n.body);
        break;
      }
      case 'sessionRecorded':
        store.set(KEYS.focusLog, engine.focusLog);
        renderHeatmap();
        break;
      // stateChanged: görsel geçişi TransitionPlayer yönetir
    }
  }
}

// ---------- Simülasyon kontrolleri ----------
const appChoices = [
  ...mapping.apps.map((a) => ({ label: `${a.name} → ${a.state}`, bundleId: a.bundleId, appName: a.name, browser: false, group: 'Uygulamalar' })),
  ...mapping.browsers.map((b) => ({ label: b.name, bundleId: b.bundleId, appName: b.name, browser: true, group: 'Tarayıcılar' })),
  { label: 'Finder (eşleşmesiz)', bundleId: 'com.apple.finder', appName: 'Finder', browser: false, group: 'Diğer' },
];
const appSelect = $('#app-select');
for (const group of ['Uygulamalar', 'Tarayıcılar', 'Diğer']) {
  const og = document.createElement('optgroup');
  og.label = group;
  appChoices.forEach((c, i) => {
    if (c.group !== group) return;
    og.append(new Option(c.label, String(i)));
  });
  appSelect.append(og);
}
appSelect.value = String(appChoices.findIndex((c) => c.appName === 'Preview'));

const titleInput = $('#title-input');
const titlePresets = ['Farmakoloji_Hafta5.pdf', 'Biyokimya ders 3 - YouTube', 'Staj raporu - Google Dokümanlar', 'PubMed', 'Instagram', 'YouTube Music'];
for (const t of titlePresets) {
  const b = document.createElement('button');
  b.textContent = t;
  b.addEventListener('click', () => { titleInput.value = t; markInput(); });
  $('#title-presets').append(b);
}

const currentChoice = () => appChoices[Number(appSelect.value)];
const currentInput = () => {
  const c = currentChoice();
  return { bundleId: c.bundleId ?? undefined, appName: c.appName, windowTitle: titleInput.value || undefined };
};
const refreshTitleHint = () => {
  const browser = currentChoice().browser;
  titleInput.disabled = !browser;
  setText($('#title-hint'), browser ? '' : '(yalnızca tarayıcılarda okunur)');
};
appSelect.addEventListener('change', () => { markInput(); refreshTitleHint(); });
titleInput.addEventListener('input', markInput);
refreshTitleHint();

$('#btn-input').addEventListener('click', markInput);
$('#btn-idle-1').addEventListener('click', () => { sim.lastInput -= 60; });
$('#btn-idle-5').addEventListener('click', () => { sim.lastInput -= 300; });

for (const b of document.querySelectorAll('#speed button')) {
  b.addEventListener('click', () => {
    sim.speed = Number(b.dataset.speed);
    document.querySelectorAll('#speed button').forEach((x) => x.classList.toggle('active', x === b));
  });
}

// ---------- Karakter çizimi ----------
const pet = $('#pet');
const canvas = $('#pet-canvas');
const ctx = canvas.getContext('2d');
canvas.width = anim.frameWidth;
canvas.height = anim.frameHeight;
canvas.style.width = `${anim.frameWidth * anim.scale}px`;
canvas.style.height = `${anim.frameHeight * anim.scale}px`;
ctx.imageSmoothingEnabled = false;

/** Gerçek sprite şeritleri; yüklenemeyenler için yer tutucu çizilir. */
const sheets = {};
for (const [state, spec] of Object.entries(anim.states)) {
  const img = new Image();
  img.onload = () => { sheets[state] = img; };
  img.src = `../assets/${spec.sheet}`;
}
/** Ayakta ↔ oturma geçiş bulutu (karakterin üstüne çizilir). */
let transitionSheet = null;
if (anim.transition?.sheet) {
  const img = new Image();
  img.onload = () => { transitionSheet = img; };
  img.src = `../assets/${anim.transition.sheet}`;
}

function shade(hex, amount) {
  const n = parseInt(hex.slice(1), 16);
  const c = (v) => Math.max(0, Math.min(255, Math.round(v + 255 * amount)));
  return `rgb(${c(n >> 16)}, ${c((n >> 8) & 255)}, ${c(n & 255)})`;
}

function drawPlaceholder(state, spec, i) {
  const color = spec.placeholder?.color ?? '#8a9bb0';
  const phase = spec.frames > 1 ? i / spec.frames : 0;
  const bob = state === 'sleeping' ? 0 : Math.round(Math.sin(phase * Math.PI * 2) * 2);
  const breathe = state === 'sleeping' ? (i % 2) : 0;

  // gölge
  ctx.fillStyle = 'rgba(0,0,0,0.25)';
  ctx.fillRect(18, 58, 28, 3);
  // ayaklar
  ctx.fillStyle = shade(color, -0.25);
  ctx.fillRect(22, 52, 7, 5);
  ctx.fillRect(35, 52, 7, 5);
  // gövde
  const top = 18 + bob - breathe;
  ctx.fillStyle = shade(color, -0.3);
  ctx.beginPath(); ctx.roundRect(14, top, 36, 38 - bob + breathe, 10); ctx.fill();
  ctx.fillStyle = color;
  ctx.beginPath(); ctx.roundRect(15, top + 1, 34, 36 - bob + breathe, 9); ctx.fill();
  ctx.fillStyle = shade(color, 0.15);
  ctx.fillRect(19, top + 4, 8, 3);

  // gözler
  const eyeY = top + 13;
  const blink = (state === 'neutral' || state === 'reading') && i === spec.frames - 1;
  if (state === 'sleeping' || blink) {
    ctx.fillStyle = '#1b1d22';
    ctx.fillRect(22, eyeY + 2, 6, 1);
    ctx.fillRect(36, eyeY + 2, 6, 1);
  } else {
    const look = state === 'reading' || state === 'writing' ? 1 + (state === 'writing' ? i % 2 : 0) : 0;
    ctx.fillStyle = '#fff';
    ctx.fillRect(22, eyeY, 6, 6);
    ctx.fillRect(36, eyeY, 6, 6);
    ctx.fillStyle = '#1b1d22';
    ctx.fillRect(24, eyeY + 2 + look, 3, 3);
    ctx.fillRect(38, eyeY + 2 + look, 3, 3);
  }
  // ağız
  ctx.fillStyle = '#1b1d22';
  if (state === 'focus') ctx.fillRect(29, eyeY + 10, 6, 1);
  else if (state !== 'sleeping') { ctx.fillRect(29, eyeY + 10, 1, 1); ctx.fillRect(30, eyeY + 11, 4, 1); ctx.fillRect(34, eyeY + 10, 1, 1); }

  // durum simgesi
  ctx.font = '12px "Segoe UI Emoji", "Apple Color Emoji", sans-serif';
  ctx.textBaseline = 'top';
  if (state === 'sleeping') {
    ctx.fillStyle = '#e7e9ee';
    ctx.font = 'bold 9px sans-serif';
    ctx.fillText('z', 48, 14 - i * 2);
    if (i >= 2) ctx.fillText('z', 53, 8 - (i - 2) * 2);
  } else if (spec.placeholder?.icon) {
    ctx.fillText(spec.placeholder.icon, 47, 2 + (i % 2));
  }
}

let realClock = 0;
/** @param {{pose: string, poseSince: number, overlayFrame: number|null}} view */
function drawCharacter(view) {
  const { pose, poseSince, overlayFrame } = view;
  const spec = anim.states[pose];
  const i = frameIndex(spec, realClock - poseSince, anim.defaultFps);
  const fw = anim.frameWidth, fh = anim.frameHeight;
  ctx.clearRect(0, 0, canvas.width, canvas.height);
  const sheet = sheets[pose];
  if (sheet) {
    ctx.drawImage(sheet, i * fw, 0, fw, fh, 0, 0, fw, fh);
  } else {
    // Yer tutucu 64×64 ızgarada çizilir; kare boyutuna ölçeklenir.
    ctx.save();
    ctx.scale(fw / 64, fh / 64);
    drawPlaceholder(pose, spec, i);
    ctx.restore();
  }
  // Geçiş bulutu pozun ÜSTÜNE.
  if (overlayFrame !== null && transitionSheet) {
    ctx.drawImage(transitionSheet, overlayFrame * fw, 0, fw, fh, 0, 0, fw, fh);
  }
}

// ---------- Sürükleme, kilit, konum ----------
const desktop = $('#desktop');
function placePet(x, y) {
  const r = desktop.getBoundingClientRect();
  const pw = pet.offsetWidth, ph = pet.offsetHeight;
  x = Math.max(0, Math.min(r.width - pw, x));
  y = Math.max(28, Math.min(r.height - ph, y));
  pet.style.left = `${x}px`;
  pet.style.top = `${y}px`;
  if (!notesEl.hidden) placeNotes();
  return { x, y };
}

let drag = null;
pet.addEventListener('pointerdown', (e) => {
  pet.setPointerCapture(e.pointerId);
  drag = { sx: e.clientX, sy: e.clientY, ox: pet.offsetLeft, oy: pet.offsetTop, moved: false };
  markInput();
});
pet.addEventListener('pointermove', (e) => {
  if (!drag) return;
  const dx = e.clientX - drag.sx, dy = e.clientY - drag.sy;
  if (!drag.moved && Math.hypot(dx, dy) < 4) return;
  drag.moved = true;
  pet.classList.add('dragging');
  placePet(drag.ox + dx, drag.oy + dy);
});
pet.addEventListener('pointerup', () => {
  if (!drag) return;
  pet.classList.remove('dragging');
  if (drag.moved) store.set(KEYS.petPos, { x: pet.offsetLeft, y: pet.offsetTop });
  else onPetClick();
  drag = null;
});

// Tek tıklama: not defteri. Çift tıklama: dürt (karakter tepki verir). Tek tıklama, ikinci tık gelmeyeceği
// anlaşılınca (DOUBLE_CLICK_MS) uygulanır; böylece çift tıklama not defterini açıp kapatmaz. Mac'te de aynı.
const DOUBLE_CLICK_MS = 250;
let clickTimer = null;
function onPetClick() {
  if (clickTimer) {
    clearTimeout(clickTimer);
    clickTimer = null;
    poke();
    return;
  }
  clickTimer = setTimeout(() => { clickTimer = null; toggleNotes(); }, DOUBLE_CLICK_MS);
}
function poke() {
  markInput();
  canvas.animate(
    [{ transform: 'translateY(0)' }, { transform: 'translateY(-10px)' }, { transform: 'translateY(0)' }],
    { duration: 260, easing: 'ease-out' },
  );
  applyEvents(engine.poke(sim.now));
}

$('#click-through').addEventListener('change', (e) => pet.classList.toggle('locked', e.target.checked));

// ---------- Konuşma balonu ve bildirim ----------
// Balonlar sıraya girer: arka arkaya gelen mesajlar (ör. selam + sınav geri sayımı) birbirini silmez.
// Mac'te de aynı kural: bir balon BUBBLE_MS kadar görünür, sıradaki BUBBLE_GAP_MS sonra gelir.
const bubble = $('#bubble');
const BUBBLE_MS = 4500, BUBBLE_GAP_MS = 300, BUBBLE_QUEUE_MAX = 3;
const bubbleQueue = [];
let bubbleBusy = false;
function say(event, values = {}) {
  const text = pickMessage(messages, event, values);
  if (!text) return;
  if (bubbleQueue.length >= BUBBLE_QUEUE_MAX) bubbleQueue.shift(); // en eskisini düşür, birikmesin
  bubbleQueue.push(text);
  if (!bubbleBusy) showNextBubble();
}
function showNextBubble() {
  const text = bubbleQueue.shift();
  if (text === undefined) { bubbleBusy = false; return; }
  bubbleBusy = true;
  bubble.textContent = text;
  bubble.classList.add('show');
  setTimeout(() => {
    bubble.classList.remove('show');
    setTimeout(showNextBubble, BUBBLE_GAP_MS);
  }, BUBBLE_MS);
}

const toast = $('#toast');
let toastTimer;
function notify(title, body) {
  setText($('#toast-title'), title);
  setText($('#toast-body'), body);
  toast.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toast.classList.remove('show'), 4500);
}

const msgSelect = $('#msg-event');
for (const ev of Object.keys(messages.events)) msgSelect.append(new Option(ev, ev));
$('#msg-show').addEventListener('click', () => say(msgSelect.value, { minutes: 50, exam: 'Farmakoloji', days: 12 }));

// ---------- Not defteri (Mac'te Notebook + JSONFileStore) ----------
const notesEl = $('#notes');
const notesList = $('#notes-list');
const newNote = $('#note-new');
let notebook = store.get(KEYS.notes, { notes: [] });
const saveNotes = () => store.set(KEYS.notes, notebook);

function autosize(t) { t.style.height = 'auto'; t.style.height = `${t.scrollHeight}px`; }

function renderNotes() {
  notesList.replaceChildren();
  const sorted = [...notebook.notes].sort((a, b) => b.updatedAt - a.updatedAt);
  for (const note of sorted) {
    const li = document.createElement('li');
    const t = document.createElement('textarea');
    t.rows = 1;
    t.value = note.text;
    t.addEventListener('input', () => {
      note.text = t.value;
      note.updatedAt = Date.now() / 1000;
      autosize(t);
      saveNotes();
    });
    const del = document.createElement('button');
    del.className = 'icon-btn';
    del.textContent = '×';
    del.setAttribute('aria-label', 'Notu sil');
    del.addEventListener('click', () => {
      notebook.notes = notebook.notes.filter((n) => n.id !== note.id);
      saveNotes();
      renderNotes();
    });
    li.append(t, del);
    notesList.append(li);
    requestAnimationFrame(() => autosize(t));
  }
}

function addNote() {
  const text = newNote.value.trim();
  if (!text) return;
  const now = Date.now() / 1000;
  notebook.notes.push({ id: crypto.randomUUID(), text, createdAt: now, updatedAt: now });
  newNote.value = '';
  saveNotes();
  renderNotes();
}

function placeNotes() {
  const r = desktop.getBoundingClientRect();
  const nw = notesEl.offsetWidth || 280, nh = notesEl.offsetHeight || 200;
  let x = pet.offsetLeft + pet.offsetWidth + 12;
  if (x + nw > r.width) x = pet.offsetLeft - nw - 12;
  const y = Math.max(36, Math.min(r.height - nh - 8, pet.offsetTop));
  notesEl.style.left = `${Math.max(8, x)}px`;
  notesEl.style.top = `${y}px`;
}

function toggleNotes(force) {
  const open = force ?? notesEl.hidden;
  notesEl.hidden = !open;
  if (open) { renderNotes(); placeNotes(); newNote.focus(); }
}

notesEl.addEventListener('input', markInput);
newNote.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); addNote(); }
});
$('#notes-close').addEventListener('click', () => toggleNotes(false));
document.addEventListener('keydown', (e) => {
  if ((e.ctrlKey || e.metaKey) && e.shiftKey && e.key.toLowerCase() === 'n') { e.preventDefault(); toggleNotes(); }
  if (e.key === 'Escape') {
    if (!menuEl.hidden) toggleMenu(false);
    else if (!examsWindow.hidden) toggleExamsWindow(false);
    else if (!notesEl.hidden) toggleNotes(false);
  }
});

// ---------- Zamanlayıcı: kronometre (varsayılan) ve pomodoro ----------
const modeButtons = document.querySelectorAll('#timer-mode button');
for (const b of modeButtons) {
  b.addEventListener('click', () => engine.setTimerMode(b.dataset.mode));
}

// Zamanlayıcıya tıklamak da klavye/fare girdisidir (Mac'te menü çubuğuna tıklamak boşta sayacını sıfırlar).
// Her düğmenin komutu görünümden gelir (ör. pomodoro duraklatılmışsa "Devam" → resume).
const timerCommand = (command) => { markInput(); applyEvents(engine.timer(command, sim.now)); saveEngine(); };
let currentView = null;
for (const key of ['start', 'pause', 'stop']) {
  $(`#timer-${key}`).addEventListener('click', () => { if (currentView?.[key].enabled) timerCommand(currentView[key].command); });
}

/** Görünüm core'da hesaplanır (Mac'te birebir aynısı: AssistantEngine.timerView); burada yalnızca DOM'a yazılır. */
function renderTimer() {
  const v = currentView = timerView(engine, ui, sim.now);
  modeButtons.forEach((b) => {
    b.classList.toggle('active', b.dataset.mode === v.mode);
    b.disabled = v.modeLocked && b.dataset.mode !== v.mode;
  });
  setText($('#timer-phase'), v.phase);
  setText($('#timer-time'), v.time);
  setText($('#timer-meta'), v.meta);
  for (const key of ['start', 'pause', 'stop']) {
    const el = $(`#timer-${key}`);
    setText(el, v[key].label);
    el.disabled = !v[key].enabled;
  }
  const mb = $('#mb-pomo');
  mb.hidden = v.menuBar === null;
  if (v.menuBar !== null) setText(mb, v.menuBar);
}

// ---------- Odak ısı haritası ----------
const WEEKS = 20;
function renderHeatmap() {
  const today = new Date(sim.now * 1000);
  const mondayIndex = (today.getDay() + 6) % 7;
  const weekEnd = new Date(today.getFullYear(), today.getMonth(), today.getDate() + (6 - mondayIndex));
  const sessions = engine.focusLog.sessions;
  const days = heatmapDays(sessions, weekEnd, WEEKS);
  const todayKey = dayKey(today);
  const todayStart = new Date(today.getFullYear(), today.getMonth(), today.getDate());

  const cells = days.map((d) => {
    const i = document.createElement('i');
    if (d.date > todayStart) i.className = 'future';
    else {
      i.className = `l${d.level}${d.key === todayKey ? ' today' : ''}`;
      i.title = `${d.key}: ${d.minutes} dk`;
    }
    return i;
  });
  $('#heatmap').replaceChildren(...cells);
  setText($('#heat-summary'), focusSummary(sessions, today, ui, behavior.streak?.minMinutes ?? 10).text);
}

$('#heat-demo').addEventListener('click', () => {
  const now = new Date(sim.now * 1000);
  const sessions = [];
  for (let back = 1; back < WEEKS * 7; back++) {
    if (Math.random() < 0.35) continue;
    const day = new Date(now.getFullYear(), now.getMonth(), now.getDate() - back, 9, 0, 0);
    const count = 1 + Math.floor(Math.random() * 4);
    for (let k = 0; k < count; k++) {
      const start = day.getTime() / 1000 + k * 5400;
      const focusedSeconds = (15 + Math.floor(Math.random() * 60)) * 60;
      sessions.push({ start, end: start + focusedSeconds, focusedSeconds, completed: true });
    }
  }
  engine.focusLog = { sessions };
  store.set(KEYS.focusLog, engine.focusLog);
  renderHeatmap();
});
$('#heat-clear').addEventListener('click', () => {
  engine.focusLog = { sessions: [] };
  store.set(KEYS.focusLog, engine.focusLog);
  renderHeatmap();
});

// ---------- Sınavlar (Mac'te: menüden açılan küçük bir liste, exams.json) ----------
const examList = $('#exam-list');
const saveExams = () => store.set(KEYS.exams, engine.exams);
const shortDate = (key) => new Date(`${key}T12:00:00`).toLocaleDateString('tr-TR', { day: 'numeric', month: 'short' });

function renderExams() {
  const today = dayKey(new Date(sim.now * 1000));
  const sorted = [...engine.exams].sort((a, b) => a.date.localeCompare(b.date));
  examList.replaceChildren(...sorted.map((exam) => {
    const days = daysBetween(today, exam.date);
    const li = document.createElement('li');
    if (days !== null && days < 0) li.className = 'past';
    const name = document.createElement('span');
    name.className = 'exam-name';
    name.textContent = `${exam.name} · ${shortDate(exam.date)}`;
    const left = document.createElement('span');
    left.className = `exam-days${days !== null && days >= 0 && days <= (behavior.exams?.remindWithinDays ?? 30) ? ' soon' : ''}`;
    left.textContent = days === null ? '?' : days < 0 ? 'geçti' : days === 0 ? 'bugün' : days === 1 ? 'yarın' : `${days} gün`;
    const del = document.createElement('button');
    del.className = 'icon-btn';
    del.textContent = '×';
    del.setAttribute('aria-label', `${exam.name} sınavını sil`);
    del.addEventListener('click', () => {
      engine.exams = engine.exams.filter((e) => e !== exam);
      saveExams();
      renderExams();
    });
    li.append(name, left, del);
    return li;
  }));
  $('#exam-empty').hidden = engine.exams.length > 0;
  const next = nextExam(engine.exams, today);
  setText($('#exam-next'), next
    ? `En yakın: ${next.exam.name} · ${next.days === 0 ? 'bugün' : next.days === 1 ? 'yarın' : `${next.days} gün`}`
    : 'Yaklaşan sınav yok.');
}

// ---------- Sınavlar penceresi (Mac'te: menüden açılan küçük pencere) ----------
const examsWindow = $('#exams-window');
function toggleExamsWindow(force) {
  const open = force ?? examsWindow.hidden;
  examsWindow.hidden = !open;
  if (open) { renderExams(); $('#exam-name').focus(); }
}
$('#exams-close').addEventListener('click', () => toggleExamsWindow(false));
$('#open-exams').addEventListener('click', () => toggleExamsWindow(true));

// ---------- Menü çubuğu açılır menüsü (Mac'te: MenuBarExtra) ----------
const menuEl = $('#menu');
const mbButton = $('#mb-button');
const lockBox = $('#click-through');
const LOGIN_KEY = 'macAssistant.launchAtLogin';
function toggleMenu(force) {
  const open = force ?? menuEl.hidden;
  menuEl.hidden = !open;
  mbButton.setAttribute('aria-expanded', String(open));
  if (open) renderMenu();
}
mbButton.addEventListener('click', (e) => { e.stopPropagation(); toggleMenu(); });
document.addEventListener('pointerdown', (e) => {
  if (!menuEl.hidden && !menuEl.contains(e.target) && !mbButton.contains(e.target)) toggleMenu(false);
});

/** Menü içeriği core'daki görünümden (timerView) ve motor durumundan çizilir. */
function renderMenu() {
  if (menuEl.hidden || !currentView) return;
  const v = currentView;
  setText($('#menu-state'), stateText(engine.state));
  setText($('#menu-phase'), v.phase);
  setText($('#menu-time'), v.time);
  for (const key of ['start', 'pause', 'stop']) {
    const el = $(`#menu-${key}`);
    setText(el, v[key].label);
    el.disabled = !v[key].enabled;
  }
  menuEl.querySelectorAll('[data-mode]').forEach((b) => {
    b.classList.toggle('checked', b.dataset.mode === v.mode);
    b.setAttribute('aria-checked', String(b.dataset.mode === v.mode));
    b.disabled = v.modeLocked && b.dataset.mode !== v.mode;
  });
  $('#menu-lock').classList.toggle('checked', lockBox.checked);
  $('#menu-login').classList.toggle('checked', store.get(LOGIN_KEY, true));
}

for (const key of ['start', 'pause', 'stop']) {
  $(`#menu-${key}`).addEventListener('click', () => {
    if (currentView?.[key].enabled) timerCommand(currentView[key].command);
    renderTimer();
    renderMenu();
  });
}
menuEl.querySelectorAll('[data-mode]').forEach((b) => b.addEventListener('click', () => {
  engine.setTimerMode(b.dataset.mode);
  renderTimer();
  renderMenu();
}));
$('#menu-notes').addEventListener('click', () => { toggleMenu(false); toggleNotes(true); });
$('#menu-exams').addEventListener('click', () => { toggleMenu(false); toggleExamsWindow(true); });
$('#menu-lock').addEventListener('click', () => {
  lockBox.checked = !lockBox.checked;
  lockBox.dispatchEvent(new Event('change'));
  renderMenu();
});
$('#menu-login').addEventListener('click', () => { store.set(LOGIN_KEY, !store.get(LOGIN_KEY, true)); renderMenu(); });
$('#menu-quit').addEventListener('click', () => {
  toggleMenu(false);
  notify('Önizleme', 'Mac\'te bu, uygulamayı kapatır (durum kaydedilir).');
});

$('#exam-form').addEventListener('submit', (e) => {
  e.preventDefault();
  const name = $('#exam-name').value.trim();
  const date = $('#exam-date').value; // "yyyy-aa-gg"
  if (!name || !date) return;
  engine.exams = [...engine.exams, { name, date }];
  saveExams();
  $('#exam-name').value = '';
  renderExams();
});

// Mantıksal durum (motor) → ekrandaki poz. Animasyon gerçek zamanla oynar (simülasyon hızından bağımsız).
const player = new TransitionPlayer(anim.transition, engine.state, 0);

// ---------- Ana döngü ----------
const dbg = {
  activity: $('#dbg-activity'), target: $('#dbg-target'), current: $('#dbg-current'), pose: $('#dbg-pose'), pending: $('#dbg-pending'),
  idle: $('#idle-readout'), mbState: $('#mb-state'), mbClock: $('#mb-clock'),
};

let lastTs = performance.now();
let lastHeatDay = dayKey(new Date(sim.now * 1000));
let lastEngineSave = 0;
function frame(ts) {
  const dt = Math.min(0.25, (ts - lastTs) / 1000);
  lastTs = ts;
  realClock += dt;
  sim.now += dt * sim.speed;

  const idleSeconds = Math.max(0, sim.now - sim.lastInput);
  applyEvents(engine.tick(currentInput(), idleSeconds, sim.now));
  const state = engine.state;
  const activity = engine.activity;
  const input = { activity, idleSeconds, timer: engine.timerSignal };

  const view = player.update(state, realClock);
  // Aynı duruş grubunda bulut yok: kısa solma efekti.
  if (view.fade) canvas.animate([{ opacity: 0.35 }, { opacity: 1 }], { duration: anim.transitionMs, easing: 'ease-out' });
  drawCharacter(view);

  setText(dbg.activity, stateText(activity));
  setText(dbg.target, stateText(machine.target(input)));
  setText(dbg.current, stateText(state));
  setText(dbg.pose, view.overlayFrame !== null
    ? `${stateText(view.pose)} · ☁️ ${view.overlayFrame + 1}/${anim.transition.frames}`
    : stateText(view.pose));
  setText(dbg.pending, machine.pending
    ? `${stateText(machine.pending.state)} (${Math.max(0, behavior.switchDelaySeconds - (sim.now - machine.pending.since)).toFixed(1)} sn)`
    : '—');
  const threshold = machine.sleepThreshold(activity);
  const sleepIn = ACTIVITY_STATES.has(activity) && Number.isFinite(threshold)
    ? ` · uyumaya ${formatCountdown(Math.max(0, threshold - idleSeconds))}`
    : ' · bu durumda uyumaz';
  setText(dbg.idle, `${formatElapsed(idleSeconds)}${sleepIn}`);
  setText(dbg.mbState, stateText(state));
  const clock = new Date(sim.now * 1000);
  setText(dbg.mbClock, clock.toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' }));
  renderTimer();
  renderMenu();

  const k = dayKey(clock);
  if (k !== lastHeatDay) { lastHeatDay = k; renderHeatmap(); renderExams(); }
  // Mac'te dakikada bir; önizlemede 10 sn'de bir (gerçek zaman).
  if (realClock - lastEngineSave >= 10) { lastEngineSave = realClock; saveEngine(); }

  requestAnimationFrame(frame);
}

// ---------- Başlat ----------
const saved = store.get(KEYS.petPos, null);
requestAnimationFrame(() => {
  const r = desktop.getBoundingClientRect();
  if (saved) placePet(saved.x, saved.y);
  else placePet(r.width / 2 - pet.offsetWidth / 2, r.height / 2 - pet.offsetHeight / 2);
});
window.addEventListener('resize', () => placePet(pet.offsetLeft, pet.offsetTop));

renderHeatmap();
renderExams();
renderTimer();
// Selam ilk tick'ten ÖNCE hesaplanır: sınav geri sayımı selamdan sonra gelsin (tick bunu aynı gün tekrar etmez).
const greeting = engine.greet(new Date().getHours(), sim.now);
setTimeout(() => applyEvents(greeting), 600);
requestAnimationFrame(frame);
