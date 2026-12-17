/* Cycle App — интерактив сайта */
"use strict";

/* ---------- Маленькие помощники ---------- */

function esc(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  }[c]));
}

const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

/* ---------- Год в футере ---------- */

$("#year").textContent = new Date().getFullYear();

/* ---------- Мобильное меню ---------- */

const navToggle = $(".nav-toggle");
const navLinks = $(".nav-links");
navToggle.addEventListener("click", () => {
  const open = navLinks.classList.toggle("open");
  navToggle.setAttribute("aria-expanded", String(open));
});

/* ---------- Появление блоков при скролле ---------- */

const revealObserver = new IntersectionObserver(
  (entries) => {
    entries.forEach((entry) => {
      if (entry.isIntersecting) {
        entry.target.classList.add("visible");
        revealObserver.unobserve(entry.target);
      }
    });
  },
  { threshold: 0.12 }
);
$$(".reveal").forEach((el) => revealObserver.observe(el));

/* ---------- Кнопки «Копировать» ---------- */

$$(".copy-btn").forEach((btn) => {
  btn.addEventListener("click", async () => {
    const code = btn.closest(".code-block")?.querySelector("code");
    if (!code) return;
    try {
      await navigator.clipboard.writeText(code.textContent.trim());
      const old = btn.textContent;
      btn.textContent = "Скопировано ✓";
      btn.classList.add("copied");
      setTimeout(() => {
        btn.textContent = old;
        btn.classList.remove("copied");
      }, 1800);
    } catch {
      btn.textContent = "Ошибка";
    }
  });
});

/* ---------- Анимация «Профиль трассы» в hero ---------- */

(function terrainDemo() {
  const canvas = $("#terrainCanvas");
  const badge = $("#gradeBadge");
  const speedEl = $("#speedVal");
  const gradeEl = $("#gradeVal");
  const surfaceEl = $("#surfaceVal");
  if (!canvas) return;

  const ctx = canvas.getContext("2d");
  const dpr = Math.min(window.devicePixelRatio || 1, 2);

  let width = 0;
  let height = 0;
  let progress = 0;

  const surfaces = [
    { name: "Гравий", factor: 0.85, color: "#9b7e5a" },
    { name: "Лес", factor: 0.72, color: "#3f6b3a" },
    { name: "Луг", factor: 0.92, color: "#6a9e4e" },
    { name: "Камень", factor: 0.64, color: "#77828a" },
  ];

  function resize() {
    const rect = canvas.getBoundingClientRect();
    width = Math.max(rect.width, 320);
    height = rect.height;
    canvas.width = Math.round(width * dpr);
    canvas.height = Math.round(height * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }
  resize();
  window.addEventListener("resize", resize);

  function profileY(x) {
    // Плавные холмы, как у процедурного мира игры
    const n =
      Math.sin(x / 90) * 0.45 +
      Math.sin(x / 41 + 1.7) * 0.28 +
      Math.sin(x / 17 + 4.2) * 0.14;
    return height * (0.32 + 0.28 * n);
  }

  function draw() {
    ctx.clearRect(0, 0, width, height);

    // линия профиля
    ctx.beginPath();
    for (let x = 0; x <= width; x += 3) {
      const y = profileY(x);
      x === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y);
    }
    ctx.lineWidth = 3;
    ctx.strokeStyle = "#7acb6e";
    ctx.lineJoin = "round";
    ctx.stroke();

    // заливка под линией
    ctx.lineTo(width, height);
    ctx.lineTo(0, height);
    ctx.closePath();
    const fill = ctx.createLinearGradient(0, 0, 0, height);
    fill.addColorStop(0, "rgba(87, 200, 77, 0.28)");
    fill.addColorStop(1, "rgba(87, 200, 77, 0.02)");
    ctx.fillStyle = fill;
    ctx.fill();

    // велосипедист (маркер)
    const bx = width * 0.18 + ((progress * 0.62 * width) % (width * 0.72));
    const by = profileY(bx);
    ctx.beginPath();
    ctx.arc(bx, by - 16, 7, 0, Math.PI * 2);
    ctx.fillStyle = "#b7ef9e";
    ctx.shadowColor = "#57c84d";
    ctx.shadowBlur = 14;
    ctx.fill();
    ctx.shadowBlur = 0;
    ctx.strokeStyle = "#57c84d";
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(bx, by - 9);
    ctx.lineTo(bx, by - 2);
    ctx.stroke();

    // локальный градиент под маркером
    const local =
      (profileY(bx + 18) - profileY(bx - 18)) / 36;
    const grade = Math.max(-6, Math.min(6, Math.round(local * 1000) / 10));

    badge.textContent = (grade >= 0 ? "+" : "") + grade.toFixed(1) + " %";
    gradeEl.innerHTML = (grade >= 0 ? "+" : "") + grade.toFixed(1) + " <small>%</small>";

    const si = Math.floor(progress * 4) % surfaces.length;
    const surface = surfaces[si];
    surfaceEl.textContent = surface.name;

    const speed = 15 + 12 * Math.abs(local) + 8 * surface.factor;
    speedEl.innerHTML = speed.toFixed(1) + " <small>км/ч</small>";

    progress += 0.004;
    requestAnimationFrame(draw);
  }
  draw();
})();

/* ---------- Авторизация и скачивание ---------- */

const state = { me: null, pendingEmail: null };

function showBanner(msg, cls = "info") {
  let banner = $("#banner");
  if (!banner) {
    banner = document.createElement("div");
    banner.id = "banner";
    banner.className = "banner";
    document.body.appendChild(banner);
  }
  banner.textContent = msg;
  banner.className = "banner " + cls;
  banner.classList.remove("hidden");
  clearTimeout(showBanner._t);
  showBanner._t = setTimeout(() => banner.classList.add("hidden"), 6000);
}

async function fetchMe() {
  try {
    const res = await fetch("/api/me");
    state.me = await res.json();
  } catch {
    state.me = { logged_in: false };
  }
  renderAccount();
  renderDownloadNote();
}

function renderAccount() {
  const host = $("#navAccount");
  if (!host) return;
  if (state.me && state.me.logged_in) {
    host.innerHTML =
      `<span class="nav-user" title="${esc(state.me.email)}">${esc(state.me.email)}</span>` +
      `<button class="nav-logout" id="logoutBtn" type="button">Выйти</button>`;
    $("#logoutBtn").addEventListener("click", logout);
  } else {
    host.innerHTML = `<button class="nav-login" id="loginBtn" type="button">Войти</button>`;
    $("#loginBtn").addEventListener("click", () => openModal());
  }
}

function renderDownloadNote() {
  const note = $("#downloadNote");
  if (!note) return;
  const me = state.me || { logged_in: false };
  if (me.logged_in && me.verified) {
    note.innerHTML = "<strong>Вы вошли и подтвердили почту</strong> — нажмите «Скачать игру».";
  } else if (me.logged_in) {
    note.innerHTML = "Подтвердите почту по ссылке из письма — <strong>тогда откроется скачивание</strong>.";
  } else {
    note.innerHTML =
      "Скачивание бесплатное — нужна <strong>регистрация</strong> и подтверждение почты.";
  }
}

/* --- Модальное окно --- */

const modal = $("#authModal");

function openModal(tab = null, errorMsg = null) {
  if (tab) setTab(tab);
  modal.classList.remove("hidden");
  modal.setAttribute("aria-hidden", "false");
  document.body.style.overflow = "hidden";
  if (errorMsg) {
    showFormError($("#panel-" + currentTab), errorMsg);
  }
}

function closeModal() {
  modal.classList.add("hidden");
  modal.setAttribute("aria-hidden", "true");
  document.body.style.overflow = "";
}

let currentTab = "login";

function setTab(tab) {
  currentTab = tab;
  $$(".auth-tab").forEach((b) => b.classList.toggle("active", b.dataset.tab === tab));
  $("#panel-login").classList.toggle("hidden", tab !== "login");
  $("#panel-register").classList.toggle("hidden", tab !== "register");
}

function showFormError(panel, msg) {
  const el = panel.querySelector(".auth-error");
  el.textContent = msg;
  el.classList.remove("hidden");
}
function hideFormError(panel) {
  panel.querySelector(".auth-error").classList.add("hidden");
}
function showFormOk(panel, html) {
  const el = panel.querySelector(".auth-ok");
  el.innerHTML = html;
  el.classList.remove("hidden");
}

$("#authClose").addEventListener("click", closeModal);
$$(".auth-tab").forEach((b) => b.addEventListener("click", () => setTab(b.dataset.tab)));
modal.addEventListener("click", (e) => {
  if (e.target === modal) closeModal();
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") closeModal();
});

/* --- Регистрация --- */

$("#registerForm").addEventListener("submit", async (e) => {
  e.preventDefault();
  const panel = $("#panel-register");
  hideFormError(panel);
  panel.querySelector(".auth-ok").classList.add("hidden");

  const fd = new FormData(e.target);
  const email = fd.get("email").trim();
  const password = fd.get("password");
  const password2 = fd.get("password2");

  if (password !== password2) {
    showFormError(panel, "Пароли не совпадают.");
    return;
  }

  const btn = panel.querySelector('button[type="submit"]');
  btn.disabled = true;
  btn.textContent = "Отправляем…";
  try {
    const res = await fetch("/api/register", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, password }),
    });
    const data = await res.json();
    if (data.ok) {
      state.pendingEmail = email;
      let html = esc(data.message);
      if (data.dev_mode && data.dev_link) {
        html +=
          `<span class="dev-note">Dev-режим (SMTP не настроен): ` +
          `<a href="${esc(data.dev_link)}">открыть ссылку подтверждения</a></span>`;
      } else if (data.dev_mode) {
        html += `<span class="dev-note">Dev-режим: ссылка подтверждения — в консоли сервера.</span>`;
      }
      html += `<br><button class="auth-resend" id="resendBtn" type="button">Отправить письмо ещё раз</button>`;
      showFormOk(panel, html);
      $("#resendBtn").addEventListener("click", resend);
    } else {
      showFormError(panel, data.error || "Что-то пошло не так. Попробуйте ещё раз.");
    }
  } catch {
    showFormError(panel, "Нет связи с сервером. Попробуйте позже.");
  } finally {
    btn.disabled = false;
    btn.textContent = "Зарегистрироваться";
  }
});

/* --- Повторная отправка письма --- */

async function resend() {
  const panel = $("#panel-register");
  const email = state.pendingEmail || new FormData($("#registerForm")).get("email").trim();
  hideFormError(panel);
  panel.querySelector(".auth-ok").classList.add("hidden");
  try {
    const res = await fetch("/api/resend", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email }),
    });
    const data = await res.json();
    if (data.ok) {
      let html = esc(data.message);
      if (data.dev_link) {
        html +=
          `<span class="dev-note">Dev-режим: <a href="${esc(data.dev_link)}">` +
          `открыть ссылку подтверждения</a></span>`;
      }
      html += `<br><button class="auth-resend" id="resendBtn" type="button">Отправить письмо ещё раз</button>`;
      showFormOk(panel, html);
      $("#resendBtn").addEventListener("click", resend);
    } else {
      showFormError(panel, data.error || "Не получилось отправить письмо.");
    }
  } catch {
    showFormError(panel, "Нет связи с сервером.");
  }
}
/* --- Вход --- */

$("#loginForm").addEventListener("submit", async (e) => {
  e.preventDefault();
  const panel = $("#panel-login");
  hideFormError(panel);
  panel.querySelector(".auth-ok").classList.add("hidden");

  const fd = new FormData(e.target);
  const btn = panel.querySelector('button[type="submit"]');
  btn.disabled = true;
  btn.textContent = "Входим…";
  try {
    const res = await fetch("/api/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: fd.get("email").trim(), password: fd.get("password") }),
    });
    const data = await res.json();
    if (data.ok) {
      closeModal();
      e.target.reset();
      showBanner("Вы вошли. Почта подтверждена — можно скачивать игру ✓", "info");
      await fetchMe();
    } else {
      showFormError(panel, data.error || "Не получилось войти.");
      if (res.status === 403) {
        state.pendingEmail = fd.get("email").trim();
        showFormOk(
          panel,
          `Письмо подтверждения ещё не активировано.<br>` +
          `<button class="auth-resend" id="resendBtn2" type="button">Отправить письмо ещё раз</button>`
        );
        $("#resendBtn2").addEventListener("click", resend);
      }
    }
  } catch {
    showFormError(panel, "Нет связи с сервером.");
  } finally {
    btn.disabled = false;
    btn.textContent = "Войти";
  }
});

/* --- Выход --- */

async function logout() {
  try {
    await fetch("/api/logout", { method: "POST" });
  } catch {}
  state.me = { logged_in: false };
  renderAccount();
  renderDownloadNote();
  showBanner("Вы вышли из аккаунта.", "info");
}

/* --- Скачивание --- */

async function onDownloadClick(e) {
  e.preventDefault();
  let info;
  try {
    info = await (await fetch("/api/installer-info")).json();
  } catch {
    showBanner("Нет связи с сервером. Попробуйте позже.", "warn");
    return;
  }

  if (!info.logged_in) {
    openModal("register", "Чтобы скачать игру, зарегистрируйтесь — это займёт минуту.");
    return;
  }
  if (!info.verified) {
    openModal("login", "Почта ещё не подтверждена. Проверьте письмо или запросите его повторно.");
    return;
  }
  if (!info.available) {
    showBanner("Установщик ещё не выложен на сайт. Загляните позже.", "warn");
    return;
  }
  window.location.href = "/api/download";
}

$("#downloadBtn").addEventListener("click", onDownloadClick);
$("#ctaDownloadBtn").addEventListener("click", onDownloadClick);

/* --- Приветственный баннер после подтверждения --- */

if (new URLSearchParams(location.search).get("verified") === "1") {
  showBanner("Почта подтверждена — теперь можно скачать игру ✓");
}

/* --- Старт --- */

fetchMe();

