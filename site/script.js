// Мобильное меню
const toggle = document.querySelector('.nav-toggle');
const links = document.querySelector('.nav-links');

if (toggle && links) {
  toggle.addEventListener('click', () => {
    const open = links.classList.toggle('open');
    toggle.setAttribute('aria-expanded', String(open));
  });
  links.querySelectorAll('a').forEach((a) => {
    a.addEventListener('click', () => {
      links.classList.remove('open');
      toggle.setAttribute('aria-expanded', 'false');
    });
  });
}

// Копирование команд
document.querySelectorAll('.copy-btn').forEach((btn) => {
  btn.addEventListener('click', async () => {
    const code = btn.parentElement.querySelector('code');
    if (!code) return;
    const text = code.textContent;
    try {
      await navigator.clipboard.writeText(text);
    } catch {
      const ta = document.createElement('textarea');
      ta.value = text;
      document.body.appendChild(ta);
      ta.select();
      document.execCommand('copy');
      ta.remove();
    }
    const prev = btn.textContent;
    btn.textContent = 'Готово ✓';
    btn.classList.add('copied');
    setTimeout(() => {
      btn.textContent = prev;
      btn.classList.remove('copied');
    }, 1600);
  });
});

// Год в футере
const yearEl = document.getElementById('year');
if (yearEl) yearEl.textContent = String(new Date().getFullYear());

// Демо-показания HUD: медленно «едем» по рельефу
(() => {
  const speedEl = document.getElementById('speedVal');
  const gradeEl = document.getElementById('gradeVal');
  const surfaceEl = document.getElementById('surfaceVal');
  if (!speedEl || !gradeEl || !surfaceEl) return;

  const surfaces = ['Гравий', 'Трава', 'Песок', 'Асфальт'];
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  let phase = 0;

  function height(t) {
    return (
      Math.sin(t) * 0.42 +
      Math.sin(t * 2.13 + 1.3) * 0.22 +
      Math.sin(t * 4.7 + 0.4) * 0.09 +
      Math.cos(t * 0.55) * 0.25
    );
  }

  function tick() {
    phase += 0.012;
    const h = height(phase);
    const slope = height(phase + 0.15) - h;
    const grade = Math.max(-6, Math.min(6, slope * 38));
    const speed = Math.max(8, 27 - grade * 1.1 + Math.sin(phase * 1.7) * 1.4);
    const sign = grade >= 0 ? '+' : '';

    gradeEl.innerHTML = `${sign}${grade.toFixed(1)} <small>%</small>`;
    speedEl.innerHTML = `${speed.toFixed(1)} <small>км/ч</small>`;
    surfaceEl.textContent = surfaces[Math.floor((Math.sin(phase * 0.22) * 0.5 + 0.5) * 3.99)];
  }

  tick();
  if (!reduceMotion) {
    setInterval(tick, 900);
  }
})();
