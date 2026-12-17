(()=>{
const $ = (s,r=document)=>r.querySelector(s);
const $$ = (s,r=document)=>[...r.querySelectorAll(s)];
function esc(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  }[c]));
}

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
      body: JSON.stringify({ email, username: fd.get("username").trim(), password }),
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
  setTab("register");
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

$("[data-download]").forEach(btn => btn.addEventListener("click", onDownloadClick));

/* --- Приветственный баннер после подтверждения --- */

if (new URLSearchParams(location.search).get("verified") === "1") {
  showBanner("Почта подтверждена — теперь можно скачать игру ✓");
}

/* --- Старт --- */

fetchMe();


})();