const CATEGORIES = [
  'history', 'culture', 'nature', 'food', 'shopping', 'adventure', 'spiritual'
];

// ---------- Helpers ----------
const esc = (s) => String(s ?? '')
  .replace(/&/g, '&amp;')
  .replace(/</g, '&lt;')
  .replace(/>/g, '&gt;')
  .replace(/"/g, '&quot;');

const hhmm = (min) => {
  const h = String(Math.floor(min / 60)).padStart(2, '0');
  const m = String(min % 60).padStart(2, '0');
  return `${h}:${m}`;
};

const timeRange = (s) => `${hhmm(s.start_min)}-${hhmm(s.start_min + s.duration_min)}`;
const todayIso = () => new Date().toISOString().slice(0, 10);

function updateClock() {
  const d = new Date();
  const el = document.getElementById('statusClock');
  if (el) el.textContent = `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
}
setInterval(updateClock, 15000);
updateClock();

// Studio theme toggle
document.getElementById('themeToggle').addEventListener('click', () => {
  const frame = document.getElementById('phoneFrame');
  const dark = frame.dataset.theme === 'dark';
  frame.dataset.theme = dark ? 'light' : 'dark';
  document.getElementById('themeIcon').textContent = dark ? 'dark_mode' : 'light_mode';
  document.getElementById('themeLabel').textContent = dark ? 'Dark mode' : 'Light mode';
});

// Snackbar
let snackTimer = null;
function showMessage(msg) {
  const el = document.getElementById('snackbar');
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(snackTimer);
  snackTimer = setTimeout(() => el.classList.add('hidden'), 3200);
}

// Overlay (Dialog / Bottom Sheet)
function closeOverlay() {
  const ov = document.getElementById('overlay');
  ov.className = 'overlay hidden';
  ov.innerHTML = '';
}

function showDialog({ title, bodyHtml, actions, barrierDismiss = true }) {
  return new Promise((resolve) => {
    const ov = document.getElementById('overlay');
    ov.className = 'overlay';
    ov.innerHTML = `
      <div class="dialog">
        <div style="font-size:18px;font-weight:600">${esc(title)}</div>
        <div>${bodyHtml}</div>
        <div class="dialog-actions" id="dlgActions"></div>
      </div>`;
    const actEl = ov.querySelector('#dlgActions');
    for (const a of actions) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = `btn ${a.cls || 'btn-text'}`;
      btn.textContent = a.label;
      btn.onclick = () => {
        if (a.onClick) a.onClick();
        if (a.close !== false) {
          closeOverlay();
          resolve(a.value);
        }
      };
      actEl.appendChild(btn);
    }
    ov.onclick = (e) => {
      if (e.target === ov && barrierDismiss) {
        closeOverlay();
        resolve(null);
      }
    };
  });
}

function showSheet(innerHtml, onMount) {
  const ov = document.getElementById('overlay');
  ov.className = 'overlay bottom';
  ov.innerHTML = `<div class="sheet">${innerHtml}</div>`;
  ov.onclick = (e) => {
    if (e.target === ov) closeOverlay();
  };
  if (onMount) onMount(ov.querySelector('.sheet'));
}

async function confirmDialog(title, message, actionLabel = 'Confirm') {
  const res = await showDialog({
    title,
    bodyHtml: `<div style="font-size:14px;color:var(--muted)">${esc(message)}</div>`,
    actions: [
      { label: 'Cancel', value: false, cls: 'btn-text' },
      { label: actionLabel, value: true, cls: 'btn-primary' },
    ],
  });
  return res === true;
}

// ---------- API Client ----------
class ApiClient {
  constructor() {
    this.access = localStorage.getItem('tg_access');
    this.refresh = localStorage.getItem('tg_refresh');
    this.refreshing = null;
  }

  get signedIn() {
    return Boolean(this.access && this.refresh);
  }

  async adopt(tokens) {
    this.access = tokens.access_token;
    this.refresh = tokens.refresh_token;
    localStorage.setItem('tg_access', this.access);
    localStorage.setItem('tg_refresh', this.refresh);
  }

  async clearSession() {
    this.access = null;
    this.refresh = null;
    localStorage.removeItem('tg_access');
    localStorage.removeItem('tg_refresh');
    localStorage.removeItem('tg_trips_cache');
  }

  async request(method, path, { params, body, retry = true } = {}) {
    const url = new URL(`/api${path}`, window.location.origin);
    if (params) {
      Object.entries(params).forEach(([k, v]) => url.searchParams.set(k, v));
    }
    const headers = {};
    if (this.access) headers['Authorization'] = `Bearer ${this.access}`;
    if (body !== undefined) headers['Content-Type'] = 'application/json';

    let res;
    try {
      res = await fetch(url.toString(), {
        method,
        headers,
        body: body !== undefined ? JSON.stringify(body) : undefined,
      });
    } catch {
      const err = new Error("Can't reach the server.");
      err.isOffline = true;
      throw err;
    }

    if (res.status === 401 && retry && this.refresh && !path.startsWith('/auth/')) {
      const ok = await this._tryRefresh();
      if (ok) return this.request(method, path, { params, body, retry: false });
      await this.clearSession();
      renderRoot();
      throw new Error('Session expired, please sign in again');
    }

    if (res.status === 204) return null;
    const text = await res.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch {}
    if (!res.ok) {
      throw new Error(data?.detail || `Request failed (${res.status})`);
    }
    return data;
  }

  async _tryRefresh() {
    if (!this.refreshing) {
      this.refreshing = (async () => {
        try {
          const data = await this.request('POST', '/auth/refresh', {
            body: { refresh_token: this.refresh },
            retry: false,
          });
          await this.adopt(data);
          return true;
        } catch {
          return false;
        } finally {
          this.refreshing = null;
        }
      })();
    }
    return this.refreshing;
  }

  get(path, params) { return this.request('GET', path, { params }); }
  post(path, body) { return this.request('POST', path, { body }); }
  put(path, body) { return this.request('PUT', path, { body }); }
  del(path) { return this.request('DELETE', path); }

  async logout() {
    try { await this.post('/auth/logout'); } catch {}
    await this.clearSession();
    navStack = [];
    activeTab = 0;
    renderRoot();
  }
}

const api = new ApiClient();

// ---------- Navigation State ----------
let activeTab = 0;
let navStack = []; // pushed sub-screens: { render: (container) => void }
let tripsBinMode = false;

function pushScreen(renderFn) {
  navStack.push(renderFn);
  renderRoot();
}

function popScreen() {
  navStack.pop();
  renderRoot();
}

// ---------- Root Renderer ----------
function renderRoot() {
  const root = document.getElementById('appRoot');
  root.innerHTML = '';

  if (!api.signedIn) {
    renderAuthScreen(root);
    return;
  }

  if (navStack.length > 0) {
    const screen = document.createElement('div');
    screen.className = 'screen';
    root.appendChild(screen);
    navStack[navStack.length - 1](screen);
    return;
  }

  const screen = document.createElement('div');
  screen.className = 'screen';
  root.appendChild(screen);

  if (activeTab === 0) renderTripsScreen(screen);
  if (activeTab === 1) renderExploreScreen(screen);
  if (activeTab === 2) renderPriceScreen(screen);
  if (activeTab === 3) renderAccountScreen(screen);

  const nav = document.createElement('div');
  nav.className = 'nav-bar';
  const tabs = [
    { icon: 'map', label: 'Trips' },
    { icon: 'explore', label: 'Explore' },
    { icon: 'currency_rupee', label: 'Price check' },
    { icon: 'person', label: 'Account' },
  ];
  tabs.forEach((t, idx) => {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = `nav-item ${activeTab === idx ? 'active' : ''}`;
    btn.innerHTML = `
      <span class="nav-pill"><span class="material-symbols-rounded">${t.icon}</span></span>
      <span>${t.label}</span>`;
    btn.onclick = () => {
      activeTab = idx;
      renderRoot();
    };
    nav.appendChild(btn);
  });
  root.appendChild(nav);
}

// ---------- 1. Auth Screen ----------
let authMode = 'signIn'; // signIn | register | reset

function renderAuthScreen(root) {
  const title = authMode === 'signIn' ? 'Sign in' : authMode === 'register' ? 'Create account' : 'Reset password';
  root.innerHTML = `
    <div class="auth-wrap">
      <div class="auth-logo">
        <span class="material-symbols-rounded">shield_moon</span>
        <h1>TravelGuard AI</h1>
      </div>
      <div style="font-size:18px;font-weight:600">${title}</div>
      <form id="authForm" style="display:flex;flex-direction:column;gap:12px">
        ${authMode === 'register' ? `
          <div class="field">
            <label>Your name</label>
            <input class="input" id="authName" maxlength="60" required />
          </div>` : ''}
        <div class="field">
          <label>Email</label>
          <input class="input" id="authEmail" type="email" required />
        </div>
        ${authMode === 'reset' ? `
          <div class="field">
            <label>Recovery code</label>
            <input class="input" id="authCode" maxlength="40" required />
          </div>` : ''}
        <div class="field">
          <label>${authMode === 'reset' ? 'New password' : 'Password'}</label>
          <input class="input" id="authPass" type="password" maxlength="128" required />
        </div>
        <button class="btn btn-primary" type="submit" id="authSubmit">${title}</button>
      </form>
      ${authMode === 'signIn' ? `
        <button class="btn btn-outlined" type="button" id="demoLoginBtn">
          <span class="material-symbols-rounded">bolt</span> Try Demo Account (1-Click)
        </button>` : ''}
      <div style="display:flex;flex-direction:column;align-items:center;gap:2px">
        ${authMode !== 'register' ? `<button class="btn btn-text" id="toReg">New here? Create an account</button>` : ''}
        ${authMode !== 'signIn' ? `<button class="btn btn-text" id="toSign">Back to sign in</button>` : ''}
        ${authMode === 'signIn' ? `<button class="btn btn-text" id="toReset">Forgot password?</button>` : ''}
      </div>
    </div>`;

  root.querySelector('#toReg')?.addEventListener('click', () => { authMode = 'register'; renderRoot(); });
  root.querySelector('#toSign')?.addEventListener('click', () => { authMode = 'signIn'; renderRoot(); });
  root.querySelector('#toReset')?.addEventListener('click', () => { authMode = 'reset'; renderRoot(); });
  root.querySelector('#demoLoginBtn')?.addEventListener('click', async () => {
    try {
      const data = await api.post('/auth/login', {
        email: 'demo@travelguard.app',
        password: 'TravelGuardDemo123!',
      });
      await api.adopt(data);
      renderRoot();
    } catch (err) {
      showMessage(err.message);
    }
  });

  root.querySelector('#authForm').addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = root.querySelector('#authSubmit');
    const email = root.querySelector('#authEmail').value.trim();
    const password = root.querySelector('#authPass').value;
    if (authMode !== 'signIn' && password.length < 10) {
      showMessage('Use at least 10 characters for password');
      return;
    }
    btn.disabled = true;
    try {
      if (authMode === 'signIn') {
        const data = await api.post('/auth/login', { email, password });
        await api.adopt(data);
        renderRoot();
      } else if (authMode === 'register') {
        const name = root.querySelector('#authName').value.trim();
        const data = await api.post('/auth/register', { name, email, password });
        await showRecoveryCode(data.recovery_code);
        await api.adopt(data);
        renderRoot();
      } else {
        const recovery_code = root.querySelector('#authCode').value.trim();
        const data = await api.post('/auth/reset-password', { email, recovery_code, new_password: password });
        await showRecoveryCode(data.recovery_code);
        authMode = 'signIn';
        showMessage('Password changed. Please sign in.');
        renderRoot();
      }
    } catch (err) {
      showMessage(err.message);
    } finally {
      btn.disabled = false;
    }
  });
}

function showRecoveryCode(code) {
  return showDialog({
    title: 'Save your recovery code',
    barrierDismiss: false,
    bodyHtml: `
      <div style="font-size:13.5px;color:var(--muted);margin-bottom:10px">
        This is the only way to reset a forgotten password. It is shown once.
      </div>
      <div class="code-box">${esc(code)}</div>`,
    actions: [
      {
        label: 'Copy',
        cls: 'btn-text',
        close: false,
        onClick: () => {
          navigator.clipboard?.writeText(code);
          showMessage('Recovery code copied');
        },
      },
      { label: 'I have saved it', cls: 'btn-primary', value: true },
    ],
  });
}

// ---------- 2. Trips Screen ----------
async function createFromTemplate(tpl) {
  try {
    const created = await api.post('/trips', {
      title: tpl.title,
      city: tpl.city,
      trip_date: todayIso(),
      stops: tpl.stops,
    });
    showMessage(`Created "${tpl.title}"`);
    pushScreen((s) => renderTripDetail(s, created));
  } catch (err) {
    showMessage(err.message);
  }
}

async function openTemplatesDialog() {
  try {
    const templates = await api.get('/trips/templates');
    showDialog({
      title: 'Sample trip templates',
      bodyHtml: `
        <div style="font-size:13px;color:var(--muted);margin-bottom:8px">
          Start with a ready-made itinerary and test TripShield replanning in 1 click.
        </div>
        <div id="tplList" style="display:flex;flex-direction:column;gap:8px">
          ${templates.map((t, i) => `
            <div class="card clickable tpl-pick" data-idx="${i}">
              <div class="list-tile-title">${esc(t.title)}</div>
              <div class="list-tile-sub">${esc(t.city)} • ${t.stops.length} stops</div>
            </div>`).join('')}
        </div>`,
      actions: [{ label: 'Close', value: null, cls: 'btn-text' }],
    });
    document.querySelectorAll('.tpl-pick').forEach((el) => {
      el.onclick = () => {
        closeOverlay();
        createFromTemplate(templates[Number(el.dataset.idx)]);
      };
    });
  } catch (err) {
    showMessage(err.message);
  }
}

async function renderTripsScreen(screen) {
  screen.innerHTML = `
    <div class="app-bar">
      <div class="app-bar-title">${tripsBinMode ? 'Bin' : 'My trips'}</div>
      ${tripsBinMode ? '' : `
        <button class="icon-btn" id="autoBuildBtn" title="Auto-Build Day">
          <span class="material-symbols-rounded">wand_stars</span>
        </button>
        <button class="icon-btn" id="tplBtn" title="Sample templates">
          <span class="material-symbols-rounded">auto_awesome</span>
        </button>`}
      <button class="icon-btn" id="binToggle" title="${tripsBinMode ? 'Back to trips' : 'Open bin'}">
        <span class="material-symbols-rounded">${tripsBinMode ? 'map' : 'delete_outline'}</span>
      </button>
    </div>
    <div class="scroll-body with-fab" id="tripsBody">
      <div class="empty-state">Loading trips...</div>
    </div>
    ${tripsBinMode ? '' : `
      <button class="fab" id="newTripBtn">
        <span class="material-symbols-rounded">add</span>
        <span>New trip</span>
      </button>`}`;

  screen.querySelector('#autoBuildBtn')?.addEventListener('click', openAutoBuildDialog);
  screen.querySelector('#tplBtn')?.addEventListener('click', openTemplatesDialog);
  screen.querySelector('#binToggle').onclick = () => {
    tripsBinMode = !tripsBinMode;
    renderRoot();
  };
  screen.querySelector('#newTripBtn')?.addEventListener('click', () => {
    pushScreen((s) => renderTripForm(s, null));
  });

  const body = screen.querySelector('#tripsBody');
  try {
    let trips;
    let offline = false;
    try {
      trips = await api.get('/trips', { deleted: String(tripsBinMode) });
      if (!tripsBinMode) localStorage.setItem('tg_trips_cache', JSON.stringify(trips));
    } catch (err) {
      const cached = !tripsBinMode && err.isOffline ? localStorage.getItem('tg_trips_cache') : null;
      if (!cached) throw err;
      trips = JSON.parse(cached);
      offline = true;
    }

    body.innerHTML = '';
    if (offline) {
      body.insertAdjacentHTML('beforeend', `
        <div class="notice"><span class="material-symbols-rounded">cloud_off</span>
        <span>You are offline. Showing your last saved trips.</span></div>`);
    }
    if (trips.length === 0) {
      body.insertAdjacentHTML('beforeend', `
        <div class="empty-state">${tripsBinMode ? 'The bin is empty.' : 'No trips yet. Tap "New trip" or pick a quick template below.'}</div>`);
      if (!tripsBinMode) {
        body.insertAdjacentHTML('beforeend', `
          <div style="display:flex;gap:8px;justify-content:center;flex-wrap:wrap">
            <button class="btn btn-primary btn-sm" id="emptyAutoBtn" type="button">
              <span class="material-symbols-rounded" style="font-size:16px">wand_stars</span> Auto-build my day
            </button>
            <button class="btn btn-outlined btn-sm" id="emptyTplBtn" type="button">
              <span class="material-symbols-rounded" style="font-size:16px">auto_awesome</span> Sample templates
            </button>
          </div>`);
        body.querySelector('#emptyAutoBtn').onclick = openAutoBuildDialog;
        body.querySelector('#emptyTplBtn').onclick = openTemplatesDialog;
      }
      return;
    }
    let lastGroup = null;
    for (const trip of trips) {
      if (!tripsBinMode && trip.group_name && trip.group_name !== lastGroup) {
        lastGroup = trip.group_name;
        body.insertAdjacentHTML('beforeend', `
          <div style="font-size:12px;font-weight:700;color:var(--primary);margin-top:6px;padding-left:2px">
            ${esc(trip.group_name)}
          </div>`);
      }
      const card = document.createElement('div');
      card.className = `card ${tripsBinMode ? '' : 'clickable'}`;
      card.innerHTML = `
        <div class="list-tile">
          <div class="list-tile-body">
            <div class="list-tile-title">${esc(trip.title)}</div>
            <div class="list-tile-sub">${esc(trip.city)} • ${esc(trip.trip_date)} • ${trip.stops.length} stops</div>
          </div>
          ${tripsBinMode
            ? `<button class="btn btn-text restore-btn">Restore</button>`
            : `<span class="material-symbols-rounded" style="color:var(--muted)">chevron_right</span>`}
        </div>`;
      if (tripsBinMode) {
        card.querySelector('.restore-btn').onclick = async () => {
          try {
            await api.post(`/trips/${trip.id}/restore`);
            showMessage('Trip restored');
            renderRoot();
          } catch (err) { showMessage(err.message); }
        };
      } else {
        card.onclick = () => pushScreen((s) => renderTripDetail(s, trip));
      }
      body.appendChild(card);
    }
  } catch (err) {
    body.innerHTML = `<div class="empty-state">${esc(err.message)}<br><br><button class="btn btn-outlined" id="retryBtn">Try again</button></div>`;
    body.querySelector('#retryBtn').onclick = () => renderRoot();
  }
}

// ---------- 3. Trip Form & Stop Form ----------
async function openAutoBuildDialog() {
  try {
    const cities = await api.get('/cities');
    if (!cities.length) return showMessage('No cities available yet');
    const selectedInterests = new Set();
    showDialog({
      title: 'Auto-Build My Day',
      bodyHtml: `
        <div style="display:flex;flex-direction:column;gap:10px">
          <div class="field"><label>City</label>
            <select class="select" id="abCity">${cities.map((c) => `<option value="${esc(c)}">${esc(c)}</option>`).join('')}</select>
          </div>
          <div class="field"><label>Trip group (optional, for multi-day)</label>
            <input class="input" id="abGroup" maxlength="60" placeholder="e.g. Golden Triangle" />
          </div>
          <div class="field"><label>Date</label>
            <input class="input" id="abDate" type="date" value="${todayIso()}" />
          </div>
          <div style="display:flex;gap:8px">
            <div class="field" style="flex:1"><label>Start</label><input class="input" id="abStart" type="time" value="09:00" /></div>
            <div class="field" style="flex:1"><label>End</label><input class="input" id="abEnd" type="time" value="19:00" /></div>
          </div>
          <div class="field"><label>Budget (₹)</label><input class="input" id="abBudget" type="number" min="0" value="1500" /></div>
          <div class="chips" id="abChips">
            ${CATEGORIES.map((c) => `<button type="button" class="chip" data-cat="${c}">${c}</button>`).join('')}
          </div>
          <label class="switch-row">
            <span>Prefer indoor (rainy day)</span>
            <span class="switch"><input type="checkbox" id="abRain"><span class="switch-slider"></span></span>
          </label>
        </div>`,
      actions: [
        { label: 'Cancel', value: null, cls: 'btn-text' },
        {
          label: 'Build Trip',
          cls: 'btn-primary',
          close: false,
          onClick: async () => {
            const [sh, sm] = document.getElementById('abStart').value.split(':').map(Number);
            const [eh, em] = document.getElementById('abEnd').value.split(':').map(Number);
            try {
              const built = await api.post('/trips/auto-build', {
                city: document.getElementById('abCity').value,
                trip_date: document.getElementById('abDate').value,
                group_name: document.getElementById('abGroup').value.trim(),
                start_min: (sh || 0) * 60 + (sm || 0),
                end_min: (eh || 0) * 60 + (em || 0),
                budget: parseInt(document.getElementById('abBudget').value || '0', 10),
                interests: [...selectedInterests],
                rain: document.getElementById('abRain').checked,
              });
              closeOverlay();
              showMessage(`Built "${built.title}" with ${built.stops.length} stops`);
              pushScreen((s) => renderTripDetail(s, built));
            } catch (err) { showMessage(err.message); }
          },
        },
      ],
    });
    document.querySelectorAll('#abChips .chip').forEach((ch) => {
      ch.onclick = () => {
        const cat = ch.dataset.cat;
        if (selectedInterests.has(cat)) { selectedInterests.delete(cat); ch.classList.remove('selected'); }
        else { selectedInterests.add(cat); ch.classList.add('selected'); }
      };
    });
  } catch (err) { showMessage(err.message); }
}

function renderTripForm(screen, existingTrip) {
  const state = {
    title: existingTrip?.title || '',
    city: existingTrip?.city || '',
    trip_date: existingTrip?.trip_date || todayIso(),
    group_name: existingTrip?.group_name || '',
    stops: existingTrip ? existingTrip.stops.map((s) => ({ ...s })) : [],
    dirty: false,
  };

  const draw = () => {
    screen.innerHTML = `
      <div class="app-bar has-back">
        <button class="icon-btn" id="backBtn"><span class="material-symbols-rounded">arrow_back</span></button>
        <div class="app-bar-title">${existingTrip ? 'Edit trip' : 'New trip'}</div>
      </div>
      <div class="scroll-body">
        <div class="field">
          <label>Trip name</label>
          <input class="input" id="tfTitle" maxlength="80" value="${esc(state.title)}" placeholder="e.g. Jaipur Day 1" />
        </div>
        <div class="field">
          <label>City</label>
          <input class="input" id="tfCity" maxlength="60" value="${esc(state.city)}" placeholder="e.g. Jaipur" />
        </div>
        <div class="field">
          <label>Trip group (optional, for multi-day trips)</label>
          <input class="input" id="tfGroup" maxlength="60" value="${esc(state.group_name)}" placeholder="e.g. Golden Triangle" />
        </div>
        <div class="field">
          <label>Date</label>
          <input class="input" id="tfDate" type="date" value="${esc(state.trip_date)}" />
        </div>
        <div style="font-size:13px;font-weight:600;margin-top:6px">Stops (${state.stops.length}/30)</div>
        <div id="stopsList" style="display:flex;flex-direction:column;gap:8px"></div>
        <button class="btn btn-text" id="addStopBtn" type="button">
          <span class="material-symbols-rounded">add_location_alt</span> Add stop
        </button>
        <button class="btn btn-primary" id="saveTripBtn" type="button">Save trip</button>
      </div>`;

    screen.querySelector('#tfTitle').oninput = (e) => { state.title = e.target.value; state.dirty = true; };
    screen.querySelector('#tfCity').oninput = (e) => { state.city = e.target.value; state.dirty = true; };
    screen.querySelector('#tfGroup').oninput = (e) => { state.group_name = e.target.value; state.dirty = true; };
    screen.querySelector('#tfDate').onchange = (e) => { state.trip_date = e.target.value; state.dirty = true; };

    screen.querySelector('#backBtn').onclick = async () => {
      if (!state.dirty || await confirmDialog('Discard changes?', 'Your unsaved changes will be lost.', 'Discard')) {
        popScreen();
      }
    };

    const list = screen.querySelector('#stopsList');
    state.stops.forEach((stop, i) => {
      const card = document.createElement('div');
      card.className = 'card clickable';
      card.innerHTML = `
        <div class="list-tile">
          <div class="list-tile-body">
            <div class="list-tile-title">${esc(stop.name)}</div>
            <div class="list-tile-sub">${timeRange(stop)}</div>
          </div>
          <button class="icon-btn rm-btn" type="button"><span class="material-symbols-rounded">close</span></button>
        </div>`;
      card.onclick = (e) => {
        if (e.target.closest('.rm-btn')) return;
        openStopForm(stop, (updated) => {
          state.stops[i] = updated;
          state.stops.sort((a, b) => a.start_min - b.start_min);
          state.dirty = true;
          draw();
        });
      };
      card.querySelector('.rm-btn').onclick = async () => {
        if (await confirmDialog('Remove stop?', `Remove ${stop.name} from this plan?`, 'Remove')) {
          state.stops.splice(i, 1);
          state.dirty = true;
          draw();
        }
      };
      list.appendChild(card);
    });

    screen.querySelector('#addStopBtn').onclick = () => {
      openStopForm(null, (created) => {
        state.stops.push(created);
        state.stops.sort((a, b) => a.start_min - b.start_min);
        state.dirty = true;
        draw();
      });
    };

    screen.querySelector('#saveTripBtn').onclick = async () => {
      if (!state.title.trim() || !state.city.trim()) {
        showMessage('Trip name and city are required');
        return;
      }
      const payload = {
        title: state.title.trim(),
        city: state.city.trim(),
        trip_date: state.trip_date,
        group_name: state.group_name.trim(),
        stops: state.stops,
      };
      try {
        if (!existingTrip) {
          await api.post('/trips', payload);
        } else {
          await api.put(`/trips/${existingTrip.id}`, { ...payload, version: existingTrip.version });
        }
        popScreen();
      } catch (err) {
        showMessage(err.message);
      }
    };
  };
  draw();
}

function openStopForm(existingStop, onSave) {
  const startMin = existingStop?.start_min ?? 600;
  showDialog({
    title: existingStop ? 'Edit stop' : 'Add stop',
    bodyHtml: `
      <div style="display:flex;flex-direction:column;gap:10px">
        <div class="field">
          <label>Place or activity</label>
          <input class="input" id="sfName" maxlength="80" value="${esc(existingStop?.name || '')}" />
        </div>
        <div class="field">
          <label>Starts at</label>
          <input class="input" id="sfStart" type="time" value="${hhmm(startMin)}" />
        </div>
        <div class="field">
          <label>Duration (minutes)</label>
          <input class="input" id="sfDur" type="number" min="5" max="1440" value="${existingStop?.duration_min ?? 60}" />
        </div>
        <div class="field">
          <label>Booking ref / Notes (saved offline)</label>
          <input class="input" id="sfNotes" maxlength="200" value="${esc(existingStop?.notes || '')}" placeholder="e.g. PNR 4821, Gate 2" />
        </div>
        <label class="switch-row">
          <span>Indoors</span>
          <span class="switch"><input type="checkbox" id="sfIndoor" ${existingStop?.indoor ? 'checked' : ''}><span class="switch-slider"></span></span>
        </label>
        <label class="switch-row">
          <span>Fixed booking <span style="font-size:11px;color:var(--muted)">(Never moved)</span></span>
          <span class="switch"><input type="checkbox" id="sfFixed" ${existingStop?.fixed ? 'checked' : ''}><span class="switch-slider"></span></span>
        </label>
      </div>`,
    actions: [
      { label: 'Cancel', value: null, cls: 'btn-text' },
      {
        label: 'Done',
        cls: 'btn-primary',
        close: false,
        onClick: () => {
          const name = document.getElementById('sfName').value.trim();
          const [h, m] = document.getElementById('sfStart').value.split(':').map(Number);
          const start_min = (h || 0) * 60 + (m || 0);
          const duration_min = parseInt(document.getElementById('sfDur').value, 10);
          if (!name) return showMessage('Place name is required');
          if (!duration_min || duration_min < 5) return showMessage('Duration must be at least 5 minutes');
          if (start_min + duration_min > 1440) return showMessage('Stop must end by midnight');
          const indoor = document.getElementById('sfIndoor').checked;
          const fixed = document.getElementById('sfFixed').checked;
          const notes = document.getElementById('sfNotes').value.trim();
          closeOverlay();
          onSave({ name, start_min, duration_min, indoor, fixed, notes });
        },
      },
    ],
  });
}

// ---------- 4. Trip Detail + TripShield ----------
function renderTripDetail(screen, initialTrip) {
  let trip = initialTrip;
  let rainChance = null;
  let menuOpen = false;

  const reload = async () => {
    trip = await api.get(`/trips/${trip.id}`);
    draw();
  };

  let cityPlaces = [];
  let expenses = [];
  const loadMeta = async () => {
    try {
      const [pls, exps] = await Promise.all([
        api.get('/places', { city: trip.city }),
        api.get(`/trips/${trip.id}/expenses`),
      ]);
      cityPlaces = pls;
      expenses = exps;
      draw();
    } catch {}
  };
  loadMeta();

  api.get(`/trips/${trip.id}/weather`).then((w) => {
    if (w?.rain_likely) {
      rainChance = w.rain_chance;
      draw();
    }
  }).catch(() => {});

  const estEntryFees = () => {
    let total = 0;
    for (const s of trip.stops) {
      const match = cityPlaces.find((p) => p.name.toLowerCase() === s.name.toLowerCase());
      if (match) total += match.cost;
    }
    return total;
  };

  const loggedTotal = () => expenses.reduce((acc, e) => acc + e.amount, 0);

  const openMap = (name) => {
    const match = cityPlaces.find((p) => p.name.toLowerCase() === name.toLowerCase());
    const q = match?.latitude != null && match?.longitude != null
      ? `${match.latitude},${match.longitude}`
      : encodeURIComponent(`${name}, ${trip.city}`);
    window.open(`https://www.google.com/maps/search/?api=1&query=${q}`, '_blank', 'noopener');
  };

  const openBudgetModal = () => {
    const renderDlg = () => {
      const est = estEntryFees();
      const logged = loggedTotal();
      showDialog({
        title: 'Trip Budget & Expenses',
        bodyHtml: `
          <div style="display:flex;flex-direction:column;gap:10px">
            <div class="budget-grid">
              <div class="budget-stat"><div class="lbl">Est. Entry Fees</div><div class="val">₹${est}</div></div>
              <div class="budget-stat"><div class="lbl">Logged Spend</div><div class="val">₹${logged}</div></div>
            </div>
            <div style="font-size:12.5px;font-weight:600">Add Expense</div>
            <div style="display:flex;gap:6px">
              <input class="input" id="expTitle" placeholder="e.g. Auto ride" style="flex:2" />
              <input class="input" id="expAmt" type="number" min="1" placeholder="₹" style="flex:1" />
            </div>
            <div style="display:flex;gap:6px">
              <select class="select" id="expCat" style="flex:1">
                <option value="transport">Transport</option>
                <option value="food">Food</option>
                <option value="tickets">Tickets</option>
                <option value="shopping">Shopping</option>
                <option value="other">Other</option>
              </select>
              <button class="btn btn-primary btn-sm" id="addExpBtn" type="button">Add</button>
            </div>
            <div style="display:flex;flex-direction:column;gap:6px;max-height:160px;overflow-y:auto">
              ${expenses.length === 0 ? '<div style="font-size:12px;color:var(--muted)">No expenses logged yet.</div>' : ''}
              ${expenses.map((e) => `
                <div class="card" style="padding:8px 10px">
                  <div class="list-tile">
                    <div class="list-tile-body">
                      <div class="list-tile-title" style="font-size:13px">${esc(e.title)}</div>
                      <div class="list-tile-sub">${esc(e.category)} • ₹${e.amount}</div>
                    </div>
                    <button class="icon-btn del-exp" data-id="${e.id}" type="button" style="width:30px;height:30px">
                      <span class="material-symbols-rounded" style="font-size:18px">delete</span>
                    </button>
                  </div>
                </div>`).join('')}
            </div>
          </div>`,
        actions: [{ label: 'Close', value: true, cls: 'btn-text' }],
      });
      document.getElementById('addExpBtn').onclick = async () => {
        const title = document.getElementById('expTitle').value.trim();
        const amount = parseInt(document.getElementById('expAmt').value, 10);
        const category = document.getElementById('expCat').value;
        if (!title || !amount || amount <= 0) return showMessage('Enter title and amount');
        try {
          const added = await api.post(`/trips/${trip.id}/expenses`, { title, category, amount });
          expenses.unshift(added);
          draw();
          renderDlg();
        } catch (err) { showMessage(err.message); }
      };
      document.querySelectorAll('.del-exp').forEach((b) => {
        b.onclick = async () => {
          const eid = Number(b.dataset.id);
          try {
            await api.del(`/trips/${trip.id}/expenses/${eid}`);
            expenses = expenses.filter((x) => x.id !== eid);
            draw();
            renderDlg();
          } catch (err) { showMessage(err.message); }
        };
      });
    };
    renderDlg();
  };

  const openChecklistModal = async () => {
    let items = [];
    try {
      items = await api.get(`/trips/${trip.id}/checklist`, {
        rain_likely: String(rainChance !== null),
      });
    } catch (err) {
      return showMessage(err.message);
    }
    const renderDlg = () => {
      showDialog({
        title: 'Smart Packing Checklist',
        bodyHtml: `
          <div style="display:flex;flex-direction:column;gap:8px">
            <div style="display:flex;gap:6px">
              <input class="input" id="chkInput" maxlength="80" placeholder="Add packing item..." style="flex:1" />
              <button class="btn btn-primary btn-sm" id="chkAddBtn" type="button">Add</button>
            </div>
            <div style="display:flex;flex-direction:column;gap:6px;max-height:220px;overflow-y:auto">
              ${items.map((it) => `
                <div class="card" style="padding:8px 10px">
                  <div class="list-tile">
                    <input type="checkbox" class="chk-box" data-id="${it.id}" ${it.done ? 'checked' : ''} style="width:18px;height:18px;accent-color:var(--primary)" />
                    <div class="list-tile-body" style="${it.done ? 'text-decoration:line-through;color:var(--muted)' : ''}">${esc(it.item)}</div>
                    <button class="icon-btn chk-del" data-id="${it.id}" type="button" style="width:28px;height:28px">
                      <span class="material-symbols-rounded" style="font-size:17px">close</span>
                    </button>
                  </div>
                </div>`).join('')}
            </div>
          </div>`,
        actions: [{ label: 'Close', value: true, cls: 'btn-text' }],
      });
      document.getElementById('chkAddBtn').onclick = async () => {
        const val = document.getElementById('chkInput').value.trim();
        if (!val) return;
        try {
          const added = await api.post(`/trips/${trip.id}/checklist`, { item: val });
          items.push(added);
          renderDlg();
        } catch (err) { showMessage(err.message); }
      };
      document.querySelectorAll('.chk-box').forEach((cb) => {
        cb.onchange = async () => {
          const id = Number(cb.dataset.id);
          try {
            const upd = await api.post(`/trips/${trip.id}/checklist/${id}/toggle`);
            items = items.map((x) => (x.id === id ? upd : x));
            renderDlg();
          } catch (err) { showMessage(err.message); }
        };
      });
      document.querySelectorAll('.chk-del').forEach((b) => {
        b.onclick = async () => {
          const id = Number(b.dataset.id);
          try {
            await api.del(`/trips/${trip.id}/checklist/${id}`);
            items = items.filter((x) => x.id !== id);
            renderDlg();
          } catch (err) { showMessage(err.message); }
        };
      });
    };
    renderDlg();
  };

  const openShareModal = () => {
    const lines = [
      `TravelGuard AI — ${trip.title}`,
      `${trip.city} • ${trip.trip_date}${trip.group_name ? ` (${trip.group_name})` : ''}`,
      `Est. Entry Fees: ₹${estEntryFees()} | Logged Spend: ₹${loggedTotal()}`,
      '',
      ...trip.stops.map((s) => `• ${timeRange(s)}  ${s.name} (${s.indoor ? 'Indoor' : 'Outdoor'}${s.fixed ? ', Fixed' : ''})${s.notes ? ` — Note: ${s.notes}` : ''}`),
    ];
    const summary = lines.join('\n');
    showDialog({
      title: 'Shareable Trip Summary',
      bodyHtml: `<pre style="font-size:12px;white-space:pre-wrap;background:var(--surface-variant);padding:10px;border-radius:10px;margin:0">${esc(summary)}</pre>`,
      actions: [
        { label: 'Print / PDF', cls: 'btn-text', close: false, onClick: () => window.print() },
        { label: 'Copy', cls: 'btn-primary', close: false, onClick: () => { navigator.clipboard?.writeText(summary); showMessage('Summary copied'); } },
        { label: 'Close', cls: 'btn-text', value: true },
      ],
    });
  };

  const draw = () => {
    const totalCost = estEntryFees() + loggedTotal();
    screen.innerHTML = `
      <div class="app-bar has-back">
        <button class="icon-btn" id="backBtn"><span class="material-symbols-rounded">arrow_back</span></button>
        <div class="app-bar-title">${esc(trip.title)}</div>
        <div class="menu-wrap">
          <button class="icon-btn" id="menuBtn"><span class="material-symbols-rounded">more_vert</span></button>
          ${menuOpen ? `
            <div class="menu-dropdown">
              <button class="menu-item" data-act="edit">Edit</button>
              <button class="menu-item" data-act="undo">Undo last change</button>
              <button class="menu-item" data-act="share">Share summary</button>
              <button class="menu-item" data-act="delete">Move to bin</button>
            </div>` : ''}
        </div>
      </div>
      <div class="scroll-body">
        <div style="font-size:15px;font-weight:600">${esc(trip.city)} • ${esc(trip.trip_date)}${trip.group_name ? ` • <span style="color:var(--primary)">${esc(trip.group_name)}</span>` : ''}</div>
        <div class="action-row">
          <button class="action-pill" id="pillBudget" type="button">
            <span class="material-symbols-rounded">account_balance_wallet</span> Budget ₹${totalCost}
          </button>
          <button class="action-pill" id="pillChecklist" type="button">
            <span class="material-symbols-rounded">checklist</span> Checklist
          </button>
          <button class="action-pill" id="pillSafety" type="button">
            <span class="material-symbols-rounded">sos</span> Safety & Phrases
          </button>
          <button class="action-pill" id="pillShare" type="button">
            <span class="material-symbols-rounded">share</span> Share
          </button>
        </div>
        ${rainChance !== null ? `
          <div class="notice warn">
            <span class="material-symbols-rounded">umbrella</span>
            <span>Rain is likely (${rainChance}%). Tap a stop and choose bad weather to see indoor options.</span>
          </div>` : ''}
        ${trip.stops.length === 0
          ? `<div class="empty-state">No stops yet. Use Edit to add some.</div>`
          : `<div class="notice"><span class="material-symbols-rounded">info</span><span>Something changed? Tap any stop to replan with TripShield.</span></div>`}
        <div id="tdStops" class="timeline"></div>
      </div>`;

    screen.querySelector('#backBtn').onclick = () => popScreen();
    screen.querySelector('#pillBudget').onclick = openBudgetModal;
    screen.querySelector('#pillChecklist').onclick = openChecklistModal;
    screen.querySelector('#pillSafety').onclick = () => openSafetyModal(trip.city);
    screen.querySelector('#pillShare').onclick = openShareModal;
    screen.querySelector('#menuBtn').onclick = () => { menuOpen = !menuOpen; draw(); };
    screen.querySelectorAll('.menu-item').forEach((btn) => {
      btn.onclick = async () => {
        menuOpen = false;
        const act = btn.dataset.act;
        try {
          if (act === 'edit') {
            await reload();
            pushScreen((s) => renderTripForm(s, trip));
          } else if (act === 'undo') {
            await api.post(`/trips/${trip.id}/undo`);
            await reload();
            showMessage('Previous plan restored');
          } else if (act === 'share') {
            openShareModal();
          } else if (act === 'delete') {
            if (await confirmDialog('Move to bin?', 'You can restore this trip from the bin at any time.', 'Move to bin')) {
              await api.del(`/trips/${trip.id}`);
              popScreen();
            }
          }
        } catch (err) { showMessage(err.message); }
      };
    });

    const list = screen.querySelector('#tdStops');
    trip.stops.forEach((s, idx) => {
      const icon = s.fixed ? 'lock' : s.indoor ? 'museum' : 'park';
      const isLast = idx === trip.stops.length - 1;
      const item = document.createElement('div');
      item.innerHTML = `
        <div class="tl-item">
          <div class="tl-rail">
            <div class="tl-dot"></div>
            ${isLast ? '' : '<div class="tl-line"></div>'}
          </div>
          <div class="card clickable" style="flex:1;margin-bottom:4px">
            <div class="list-tile">
              <span class="material-symbols-rounded" style="color:var(--primary)">${icon}</span>
              <div class="list-tile-body">
                <div class="list-tile-title">${esc(s.name)}</div>
                <div class="list-tile-sub">${timeRange(s)} (${s.duration_min} min)</div>
                ${s.notes ? `<div class="list-tile-sub" style="color:var(--primary);margin-top:2px">📝 ${esc(s.notes)}</div>` : ''}
                <div class="tl-badges">
                  <span class="badge">${s.indoor ? 'Indoor' : 'Outdoor'}</span>
                  ${s.fixed ? '<span class="badge fixed">Fixed booking</span>' : ''}
                </div>
              </div>
              <button class="icon-btn map-btn" type="button" title="Open on map" style="width:34px;height:34px">
                <span class="material-symbols-rounded" style="font-size:19px;color:var(--primary)">location_on</span>
              </button>
              <span class="material-symbols-rounded" style="color:#d97706">warning</span>
            </div>
          </div>
        </div>`;
      item.querySelector('.card').onclick = (e) => {
        if (e.target.closest('.map-btn')) return;
        openDisruptionSheet(idx);
      };
      item.querySelector('.map-btn').onclick = () => openMap(s.name);
      list.appendChild(item);

      if (!isLast) {
        const next = trip.stops[idx + 1];
        const gap = next.start_min - (s.start_min + s.duration_min);
        if (gap > 0) {
          list.insertAdjacentHTML('beforeend', `<div class="tl-gap">↓ ${gap} min buffer / travel</div>`);
        }
      }
    });
  };

  const openDisruptionSheet = (idx) => {
    const stop = trip.stops[idx];
    const delays = [30, 60, 120, 180];
    showSheet(`
      <div style="font-weight:600;font-size:15px;padding:4px 8px">What happened at ${esc(stop.name)}?</div>
      ${delays.map((m) => `
        <button class="menu-item" data-kind="delay" data-min="${m}" style="display:flex;align-items:center;gap:10px;border-radius:10px">
          <span class="material-symbols-rounded">timer</span> Running ${m} minutes late
        </button>`).join('')}
      <button class="menu-item" data-kind="closure" style="display:flex;align-items:center;gap:10px;border-radius:10px">
        <span class="material-symbols-rounded">block</span> It is closed
      </button>
      <button class="menu-item" data-kind="weather" style="display:flex;align-items:center;gap:10px;border-radius:10px">
        <span class="material-symbols-rounded">umbrella</span> Bad weather from here on
      </button>
    `, (sheet) => {
      sheet.querySelectorAll('.menu-item').forEach((btn) => {
        btn.onclick = async () => {
          closeOverlay();
          const body = { kind: btn.dataset.kind, stop_index: idx };
          if (btn.dataset.min) body.delay_min = Number(btn.dataset.min);
          try {
            const plan = await api.post(`/trips/${trip.id}/replan`, body);
            const accept = await showDialog({
              title: 'Suggested new plan',
              bodyHtml: `
                <div style="font-size:13px;display:flex;flex-direction:column;gap:4px">
                  ${plan.changes.map((c) => `<div>• ${esc(c)}</div>`).join('')}
                  ${plan.warnings.map((w) => `<div style="color:#d97706">⚠ ${esc(w)}</div>`).join('')}
                  <hr style="border:none;border-top:1px solid var(--border);margin:6px 0;width:100%">
                  ${plan.stops.map((s) => `<div style="font-family:monospace">${timeRange(s)}  ${esc(s.name)}</div>`).join('')}
                </div>`,
              actions: [
                { label: 'Keep my plan', value: false, cls: 'btn-text' },
                { label: 'Use new plan', value: true, cls: 'btn-primary' },
              ],
            });
            if (accept === true) {
              await api.post(`/trips/${trip.id}/apply`, {
                version: plan.version,
                stops: plan.stops,
                reason: `Disruption: ${body.kind}`,
              });
              await reload();
              showMessage('Plan updated. You can undo it.');
            }
          } catch (err) { showMessage(err.message); }
        };
      });
    });
  };

  draw();
}

// ---------- 5. Explore Screen (LocalLens) ----------
async function openSafetyModal(city) {
  try {
    const s = await api.get('/safety', { city });
    showDialog({
      title: `Safety & Phrases (${s.city})`,
      bodyHtml: `
        <div style="display:flex;flex-direction:column;gap:10px">
          <div class="emergency-grid">
            ${s.emergency.map((e) => `
              <div class="emergency-box">
                <div style="font-size:11px;color:var(--muted)">${esc(e.label)}</div>
                <div style="font-size:16px;font-weight:700;color:var(--danger)">${esc(e.number)}</div>
              </div>`).join('')}
          </div>
          <div class="notice"><span class="material-symbols-rounded">tips_and_updates</span><span>${esc(s.tip)}</span></div>
          <div style="font-size:13px;font-weight:600">Useful ${esc(s.language)} phrases</div>
          <div>
            ${s.phrases.map((p) => `
              <div class="phrase-row">
                <b>${esc(p.phrase)}</b>
                <span style="color:var(--muted)">${esc(p.meaning)}</span>
              </div>`).join('')}
          </div>
        </div>`,
      actions: [{ label: 'Close', value: true, cls: 'btn-primary' }],
    });
  } catch (err) {
    showMessage(err.message);
  }
}

async function addPlaceToTrip(place, city, startMin) {
  try {
    const trips = await api.get('/trips', { deleted: 'false' });
    const cityTrips = trips.filter((t) => t.city.toLowerCase() === city.toLowerCase());
    const newStop = {
      name: place.name,
      start_min: startMin,
      duration_min: Math.min(place.minutes, 1440 - startMin),
      indoor: Boolean(place.indoor),
      fixed: false,
    };
    showDialog({
      title: `Add "${place.name}"`,
      bodyHtml: `
        <div style="display:flex;flex-direction:column;gap:8px">
          <button class="btn btn-primary" id="newTripAdd" type="button">Create new ${esc(city)} trip with this stop</button>
          ${cityTrips.length ? `<div style="font-size:12px;color:var(--muted);margin-top:4px">Or add to an existing trip:</div>` : ''}
          ${cityTrips.map((t, i) => `
            <div class="card clickable pick-trip" data-idx="${i}">
              <div class="list-tile-title">${esc(t.title)}</div>
              <div class="list-tile-sub">${esc(t.trip_date)} • ${t.stops.length} stops</div>
            </div>`).join('')}
        </div>`,
      actions: [{ label: 'Cancel', value: null, cls: 'btn-text' }],
    });
    document.getElementById('newTripAdd').onclick = async () => {
      try {
        await api.post('/trips', {
          title: `${city} Trip`,
          city,
          trip_date: todayIso(),
          stops: [newStop],
        });
        closeOverlay();
        showMessage(`Added "${place.name}" to new ${city} trip`);
      } catch (err) { showMessage(err.message); }
    };
    document.querySelectorAll('.pick-trip').forEach((el) => {
      el.onclick = async () => {
        const t = cityTrips[Number(el.dataset.idx)];
        try {
          await api.put(`/trips/${t.id}`, {
            title: t.title,
            city: t.city,
            trip_date: t.trip_date,
            stops: [...t.stops, newStop],
            version: t.version,
          });
          closeOverlay();
          showMessage(`Added "${place.name}" to ${t.title}`);
        } catch (err) { showMessage(err.message); }
      };
    });
  } catch (err) {
    showMessage(err.message);
  }
}

let exploreState = {
  city: null,
  hours: 3,
  budget: 500,
  group: 1,
  startMin: 660,
  interests: new Set(),
  rain: false,
  results: null,
};

async function renderExploreScreen(screen) {
  screen.innerHTML = `
    <div class="app-bar"><div class="app-bar-title">LocalLens</div></div>
    <div class="scroll-body" id="exploreBody"><div class="empty-state">Loading cities...</div></div>`;
  const body = screen.querySelector('#exploreBody');
  try {
    const cities = await api.get('/cities');
    if (cities.length === 0) {
      body.innerHTML = `<div class="empty-state">No cities yet. Ask an admin to add places.</div>`;
      return;
    }
    if (!exploreState.city || !cities.includes(exploreState.city)) exploreState.city = cities[0];

    const draw = () => {
      body.innerHTML = `
        <div style="display:flex;gap:8px;align-items:flex-end">
          <div class="field" style="flex:1">
            <label>City</label>
            <select class="select" id="exCity">
              ${cities.map((c) => `<option value="${esc(c)}" ${c === exploreState.city ? 'selected' : ''}>${esc(c)}</option>`).join('')}
            </select>
          </div>
          <button class="btn btn-outlined btn-sm" id="exSafetyBtn" type="button" style="height:42px">
            <span class="material-symbols-rounded" style="font-size:17px">sos</span> Safety
          </button>
        </div>
        <div class="field">
          <label>Time available: <b>${exploreState.hours} hours</b></label>
          <input type="range" id="exHours" min="1" max="12" step="1" value="${exploreState.hours}" />
        </div>
        <div class="field">
          <label>Total budget: <b>₹${exploreState.budget}</b></label>
          <input type="range" id="exBudget" min="0" max="5000" step="100" value="${exploreState.budget}" />
        </div>
        <div class="switch-row">
          <span>People: <b>${exploreState.group}</b></span>
          <div style="display:flex;gap:4px">
            <button class="icon-btn" id="grpMinus" ${exploreState.group <= 1 ? 'disabled' : ''}><span class="material-symbols-rounded">remove_circle_outline</span></button>
            <button class="icon-btn" id="grpPlus" ${exploreState.group >= 50 ? 'disabled' : ''}><span class="material-symbols-rounded">add_circle_outline</span></button>
          </div>
        </div>
        <div class="field">
          <label>Start time</label>
          <input class="input" id="exStart" type="time" value="${hhmm(exploreState.startMin)}" />
        </div>
        <div class="chips" id="exChips">
          ${CATEGORIES.map((c) => `<button type="button" class="chip ${exploreState.interests.has(c) ? 'selected' : ''}" data-cat="${c}">${c}</button>`).join('')}
        </div>
        <label class="switch-row">
          <span>It is raining</span>
          <span class="switch"><input type="checkbox" id="exRain" ${exploreState.rain ? 'checked' : ''}><span class="switch-slider"></span></span>
        </label>
        <button class="btn btn-primary" id="exSearch"><span class="material-symbols-rounded">search</span> Find places</button>
        <div id="exResults" style="display:flex;flex-direction:column;gap:8px"></div>`;

      body.querySelector('#exSafetyBtn').onclick = () => openSafetyModal(exploreState.city);
      body.querySelector('#exCity').onchange = (e) => { exploreState.city = e.target.value; exploreState.results = null; draw(); };
      body.querySelector('#exHours').oninput = (e) => { exploreState.hours = Number(e.target.value); draw(); };
      body.querySelector('#exBudget').oninput = (e) => { exploreState.budget = Number(e.target.value); draw(); };
      body.querySelector('#grpMinus').onclick = () => { if (exploreState.group > 1) { exploreState.group--; draw(); } };
      body.querySelector('#grpPlus').onclick = () => { if (exploreState.group < 50) { exploreState.group++; draw(); } };
      body.querySelector('#exStart').onchange = (e) => {
        const [h, m] = e.target.value.split(':').map(Number);
        exploreState.startMin = (h || 0) * 60 + (m || 0);
      };
      body.querySelector('#exRain').onchange = (e) => { exploreState.rain = e.target.checked; };
      body.querySelectorAll('#exChips .chip').forEach((ch) => {
        ch.onclick = () => {
          const cat = ch.dataset.cat;
          if (exploreState.interests.has(cat)) exploreState.interests.delete(cat);
          else exploreState.interests.add(cat);
          draw();
        };
      });

      body.querySelector('#exSearch').onclick = async () => {
        try {
          exploreState.results = await api.get('/recommendations', {
            city: exploreState.city,
            minutes: String(exploreState.hours * 60),
            budget: String(exploreState.budget),
            start_min: String(exploreState.startMin),
            group: String(exploreState.group),
            interests: [...exploreState.interests].join(','),
            rain: String(exploreState.rain),
          });
          drawResults();
        } catch (err) { showMessage(err.message); }
      };

      const drawResults = () => {
        const resEl = body.querySelector('#exResults');
        const list = exploreState.results;
        if (!list) return;
        if (list.length === 0) {
          resEl.innerHTML = `<div class="notice"><span class="material-symbols-rounded">info</span><span>Nothing fits. Try more time, budget or another start time.</span></div>`;
          return;
        }
        resEl.innerHTML = '';
        for (const p of list) {
          const lines = [
            ...p.reasons,
            `Open ${hhmm(p.open_min)} to ${hhmm(p.close_min)}`,
            ...(p.is_sample === 1 ? ['Sample data, please verify'] : []),
          ];
          const card = document.createElement('div');
          card.className = 'card';
          card.innerHTML = `
            <div class="list-tile-title">${esc(p.name)}</div>
            <div class="list-tile-sub">${esc(lines.join('\n'))}</div>
            <div class="card-actions">
              <button class="btn btn-primary btn-sm add-trip-btn" type="button">
                <span class="material-symbols-rounded" style="font-size:15px">add</span> Add to Trip
              </button>
              <button class="btn btn-outlined btn-sm crowd-btn" type="button">
                <span class="material-symbols-rounded" style="font-size:15px">groups</span> Crowd
              </button>
              <button class="btn btn-outlined btn-sm map-btn" type="button">
                <span class="material-symbols-rounded" style="font-size:15px">location_on</span> Map
              </button>
            </div>`;
          card.querySelector('.add-trip-btn').onclick = () => addPlaceToTrip(p, exploreState.city, exploreState.startMin);
          card.querySelector('.crowd-btn').onclick = () => pushScreen((s) => renderCrowdScreen(s, p.id, p.name));
          card.querySelector('.map-btn').onclick = () => {
            const q = p.latitude != null && p.longitude != null
              ? `${p.latitude},${p.longitude}`
              : encodeURIComponent(`${p.name}, ${exploreState.city}`);
            window.open(`https://www.google.com/maps/search/?api=1&query=${q}`, '_blank', 'noopener');
          };
          resEl.appendChild(card);
        }
      };
      drawResults();
    };
    draw();
  } catch (err) {
    body.innerHTML = `<div class="empty-state">${esc(err.message)}</div>`;
  }
}

// ---------- 6. Crowd Screen (CrowdSense) ----------
function nextSaturdayIso() {
  const d = new Date();
  const diff = (6 - d.getDay() + 7) % 7 || 7;
  d.setDate(d.getDate() + diff);
  return d.toISOString().slice(0, 10);
}

async function renderCrowdScreen(screen, placeId, name) {
  let weekend = false;
  screen.innerHTML = `
    <div class="app-bar has-back">
      <button class="icon-btn" id="backBtn"><span class="material-symbols-rounded">arrow_back</span></button>
      <div class="app-bar-title">${esc(name)}</div>
    </div>
    <div class="scroll-body" id="crowdBody"><div class="empty-state">Loading crowd forecast...</div></div>`;
  screen.querySelector('#backBtn').onclick = () => popScreen();
  const body = screen.querySelector('#crowdBody');

  const load = async () => {
    try {
      const day = weekend ? nextSaturdayIso() : todayIso();
      const data = await api.get(`/places/${placeId}/crowd`, { day });
      const now = data.reported_now;
      body.innerHTML = `
        <div class="chips" id="dayToggle">
          <button type="button" class="chip ${!weekend ? 'selected' : ''}" data-w="0">Today</button>
          <button type="button" class="chip ${weekend ? 'selected' : ''}" data-w="1">This Weekend</button>
        </div>
        <div class="notice"><span class="material-symbols-rounded">info</span><span>Hourly levels are estimates, not live counts.</span></div>
        ${now ? `<div class="notice"><span class="material-symbols-rounded">groups</span><span>Visitors report now: <b>${esc(now.label)}</b> (${now.reports} reports)</span></div>` : ''}
        ${data.best_hour !== null ? `<div style="font-size:15px;font-weight:600">Quietest time: ${hhmm(data.best_hour * 60)}</div>` : ''}
        <div style="display:flex;flex-direction:column;gap:8px;margin:4px 0">
          ${data.hours.map((h) => `
            <div class="crowd-row">
              <span>${hhmm(h.hour * 60)}</span>
              <div class="crowd-track"><div class="crowd-fill ${h.level >= 65 ? 'high' : h.level >= 40 ? 'mod' : ''}" style="width:${h.level}%"></div></div>
              <span style="text-align:right;color:var(--muted)">${esc(h.label)}</span>
            </div>`).join('')}
        </div>
        <hr style="border:none;border-top:1px solid var(--border);margin:6px 0">
        <div style="font-size:13.5px;font-weight:600">There now? How crowded is it?</div>
        <div class="chips" id="reportChips">
          ${[
            [1, 'Empty'], [2, 'Quiet'], [3, 'Moderate'], [4, 'Busy'], [5, 'Packed']
          ].map(([lvl, lbl]) => `<button type="button" class="chip" data-lvl="${lvl}">${lbl}</button>`).join('')}
        </div>`;

      body.querySelectorAll('#dayToggle .chip').forEach((b) => {
        b.onclick = () => { weekend = b.dataset.w === '1'; load(); };
      });
      body.querySelectorAll('#reportChips .chip').forEach((btn) => {
        btn.onclick = async () => {
          try {
            await api.post(`/places/${placeId}/crowd`, { level: Number(btn.dataset.lvl) });
            showMessage('Thank you for the report');
            load();
          } catch (err) { showMessage(err.message); }
        };
      });
    } catch (err) {
      body.innerHTML = `<div class="empty-state">${esc(err.message)}</div>`;
    }
  };
  load();
}

// ---------- 7. Price Screen (ScamShield) ----------
let priceState = { city: null, selectedId: null, quote: '', result: null };

async function openCurrencyGuide() {
  try {
    const g = await api.get('/prices/guide');
    const codes = Object.keys(g.rates_to_inr);
    let cur = codes[0];
    let amt = 100;
    const drawDlg = () => {
      const inr = Math.round(amt * g.rates_to_inr[cur]);
      showDialog({
        title: 'Currency Converter & Tipping',
        bodyHtml: `
          <div style="display:flex;flex-direction:column;gap:10px">
            <div style="display:flex;gap:8px">
              <input class="input" id="ccAmt" type="number" min="1" value="${amt}" style="flex:1" />
              <select class="select" id="ccCur" style="width:100px">
                ${codes.map((c) => `<option value="${c}" ${c === cur ? 'selected' : ''}>${c}</option>`).join('')}
              </select>
            </div>
            <div class="budget-stat">
              <div class="lbl">${amt} ${cur} ≈</div>
              <div class="val" id="ccOut">₹${inr.toLocaleString('en-IN')}</div>
            </div>
            <div style="font-size:13px;font-weight:600">India Tipping Guide</div>
            <div style="display:flex;flex-direction:column;gap:4px;font-size:12.5px;color:var(--muted)">
              ${g.tipping.map((t) => `<div>• ${esc(t)}</div>`).join('')}
            </div>
          </div>`,
        actions: [{ label: 'Close', value: true, cls: 'btn-primary' }],
      });
      const recalc = () => {
        amt = parseFloat(document.getElementById('ccAmt').value || '0') || 0;
        cur = document.getElementById('ccCur').value;
        document.getElementById('ccOut').textContent = `₹${Math.round(amt * g.rates_to_inr[cur]).toLocaleString('en-IN')}`;
      };
      document.getElementById('ccAmt').oninput = recalc;
      document.getElementById('ccCur').onchange = recalc;
    };
    drawDlg();
  } catch (err) { showMessage(err.message); }
}

async function renderPriceScreen(screen) {
  screen.innerHTML = `
    <div class="app-bar">
      <div class="app-bar-title">ScamShield</div>
      <button class="icon-btn" id="ccBtn" title="Currency & Tipping">
        <span class="material-symbols-rounded">currency_exchange</span>
      </button>
    </div>
    <div class="scroll-body" id="priceBody"><div class="empty-state">Loading cities...</div></div>`;
  screen.querySelector('#ccBtn').onclick = openCurrencyGuide;
  const body = screen.querySelector('#priceBody');
  try {
    const cities = await api.get('/cities');
    if (cities.length === 0) {
      body.innerHTML = `<div class="empty-state">No cities yet.</div>`;
      return;
    }
    if (!priceState.city || !cities.includes(priceState.city)) priceState.city = cities[0];

    const loadPrices = async () => {
      const prices = await api.get('/prices', { city: priceState.city });
      const draw = () => {
        body.innerHTML = `
          <div class="field">
            <label>City</label>
            <select class="select" id="prCity">
              ${cities.map((c) => `<option value="${esc(c)}" ${c === priceState.city ? 'selected' : ''}>${esc(c)}</option>`).join('')}
            </select>
          </div>
          ${prices.length === 0 ? `<div class="notice"><span>No prices for this city yet.</span></div>` : ''}
          <div id="prList" style="display:flex;flex-direction:column;gap:8px"></div>
          <div class="field">
            <label>Price you were quoted (₹)</label>
            <input class="input" id="prQuote" type="number" min="1" value="${esc(priceState.quote)}" placeholder="e.g. 250" />
          </div>
          <button class="btn btn-primary" id="prCheckBtn">Check price</button>
          <div id="prResult"></div>`;

        body.querySelector('#prCity').onchange = (e) => {
          priceState.city = e.target.value;
          priceState.selectedId = null;
          priceState.result = null;
          loadPrices();
        };

        const list = body.querySelector('#prList');
        for (const p of prices) {
          const sel = priceState.selectedId === p.id;
          const card = document.createElement('div');
          card.className = `card clickable ${sel ? 'selected' : ''}`;
          card.innerHTML = `
            <div class="list-tile">
              <span class="material-symbols-rounded" style="color:var(--primary)">${sel ? 'radio_button_checked' : 'radio_button_unchecked'}</span>
              <div class="list-tile-body">
                <div class="list-tile-title">${esc(p.service)}</div>
                <div class="list-tile-sub">per ${esc(p.unit)}${p.community_avg ? ` • Community avg ₹${p.community_avg} (${p.report_count})` : ''}</div>
              </div>
            </div>`;
          card.onclick = () => {
            priceState.selectedId = p.id;
            priceState.result = null;
            draw();
          };
          list.appendChild(card);
        }

        body.querySelector('#prQuote').oninput = (e) => {
          priceState.quote = e.target.value;
          priceState.result = null;
        };

        body.querySelector('#prCheckBtn').onclick = async () => {
          const amount = parseInt(priceState.quote, 10);
          if (!priceState.selectedId || !amount || amount <= 0) {
            showMessage('Choose a service and enter the price in rupees');
            return;
          }
          try {
            priceState.result = await api.post('/prices/check', {
              price_id: priceState.selectedId,
              quoted: amount,
            });
            drawResult();
          } catch (err) { showMessage(err.message); }
        };

        const drawResult = () => {
          const r = priceState.result;
          const el = body.querySelector('#prResult');
          if (!r) { el.innerHTML = ''; return; }
          el.innerHTML = `
            <div class="card" style="display:flex;flex-direction:column;gap:6px">
              <div class="score-big">Fairness score: ${r.score}/100</div>
              <div style="font-size:16px;font-weight:600">${esc(r.verdict)}</div>
              <div style="font-size:13.5px">Expected: ₹${r.expected_low} to ₹${r.expected_high}</div>
              ${r.community_avg ? `<div style="font-size:13px;color:var(--primary)">Community avg paid: ₹${r.community_avg} (${r.report_count} reports)</div>` : ''}
              <div style="font-size:12.5px;color:var(--muted)">How it is scored: ${esc(r.method)}</div>
              ${r.is_sample ? `<div class="notice warn"><span class="material-symbols-rounded">info</span><span>This range is sample data, not a verified market price.</span></div>` : ''}
              <div style="font-size:12px;color:var(--muted)">A high quote is not proof of a scam. Ask what is included before deciding.</div>
              <div style="display:flex;gap:6px;margin-top:4px">
                <input class="input" id="prPaid" type="number" min="1" placeholder="What did you pay? (₹)" style="flex:1" />
                <button class="btn btn-outlined btn-sm" id="prRepBtn" type="button">Report paid</button>
              </div>
            </div>`;
          el.querySelector('#prRepBtn').onclick = async () => {
            const paid = parseInt(el.querySelector('#prPaid').value, 10);
            if (!paid || paid <= 0) return showMessage('Enter the amount you paid');
            try {
              const rep = await api.post(`/prices/${priceState.selectedId}/report`, { paid });
              priceState.result.community_avg = rep.community_avg;
              priceState.result.report_count = rep.report_count;
              showMessage('Thanks! Community price updated.');
              loadPrices();
            } catch (err) { showMessage(err.message); }
          };
        };
        drawResult();
      };
      draw();
    };
    await loadPrices();
  } catch (err) {
    body.innerHTML = `<div class="empty-state">${esc(err.message)}</div>`;
  }
}

// ---------- 8. Account Screen ----------
async function renderAccountScreen(screen) {
  screen.innerHTML = `
    <div class="app-bar"><div class="app-bar-title">Account</div></div>
    <div class="scroll-body" id="accBody"><div class="empty-state">Loading...</div></div>`;
  const body = screen.querySelector('#accBody');
  try {
    const me = await api.get('/auth/me');
    body.innerHTML = `
      <div class="card">
        <div class="list-tile">
          <span class="material-symbols-rounded" style="color:var(--primary)">person</span>
          <div class="list-tile-body">
            <div class="list-tile-title">${esc(me.name)}</div>
            <div class="list-tile-sub">${esc(me.email)} (${esc(me.role)})</div>
          </div>
        </div>
      </div>
      ${me.role === 'admin' ? `
        <div class="card clickable" id="openAdmin">
          <div class="list-tile">
            <span class="material-symbols-rounded" style="color:var(--primary)">admin_panel_settings</span>
            <div class="list-tile-body"><div class="list-tile-title">Admin</div></div>
            <span class="material-symbols-rounded" style="color:var(--muted)">chevron_right</span>
          </div>
        </div>` : ''}
      <div class="card clickable" id="exportBtn">
        <div class="list-tile">
          <span class="material-symbols-rounded">download</span>
          <div class="list-tile-body"><div class="list-tile-title">Export my data</div></div>
        </div>
      </div>
      <div class="card clickable" id="logoutBtn">
        <div class="list-tile">
          <span class="material-symbols-rounded">logout</span>
          <div class="list-tile-body"><div class="list-tile-title">Sign out</div></div>
        </div>
      </div>
      <div class="card clickable" id="deleteBtn">
        <div class="list-tile">
          <span class="material-symbols-rounded" style="color:var(--danger)">delete_forever</span>
          <div class="list-tile-body"><div class="list-tile-title" style="color:var(--danger)">Delete my account</div></div>
        </div>
      </div>`;

    body.querySelector('#openAdmin')?.addEventListener('click', () => {
      pushScreen((s) => renderAdminScreen(s));
    });

    body.querySelector('#exportBtn').onclick = async () => {
      try {
        const data = await api.get('/auth/export');
        const json = JSON.stringify(data, null, 2);
        showDialog({
          title: 'My data',
          bodyHtml: `<pre style="font-size:11px;overflow:auto;max-height:280px;background:var(--surface-variant);padding:10px;border-radius:10px;margin:0">${esc(json)}</pre>`,
          actions: [
            { label: 'Copy', cls: 'btn-text', close: false, onClick: () => { navigator.clipboard?.writeText(json); showMessage('Copied'); } },
            { label: 'Close', cls: 'btn-primary', value: true },
          ],
        });
      } catch (err) { showMessage(err.message); }
    };

    body.querySelector('#logoutBtn').onclick = () => api.logout();

    body.querySelector('#deleteBtn').onclick = () => {
      showDialog({
        title: 'Delete account permanently?',
        bodyHtml: `
          <div style="font-size:13.5px;color:var(--muted);margin-bottom:10px">
            Your account and trips will be erased. This cannot be undone. Enter your password to confirm.
          </div>
          <input class="input" id="delPass" type="password" placeholder="Password" />`,
        actions: [
          { label: 'Cancel', cls: 'btn-text', value: false },
          {
            label: 'Delete forever',
            cls: 'btn-danger',
            close: false,
            onClick: async () => {
              const password = document.getElementById('delPass').value;
              try {
                await api.post('/auth/delete-account', { password });
                closeOverlay();
                await api.clearSession();
                renderRoot();
              } catch (err) { showMessage(err.message); }
            },
          },
        ],
      });
    };
  } catch (err) {
    body.innerHTML = `<div class="empty-state">${esc(err.message)}</div>`;
  }
}

// ---------- 9. Admin Screen ----------
function renderAdminScreen(screen) {
  let tab = 0;

  const draw = () => {
    screen.innerHTML = `
      <div class="app-bar has-back">
        <button class="icon-btn" id="backBtn"><span class="material-symbols-rounded">arrow_back</span></button>
        <div class="app-bar-title">Admin</div>
      </div>
      <div class="tabs">
        ${['Price', 'Place', 'Users', 'Log'].map((t, i) => `
          <button class="tab-btn ${tab === i ? 'active' : ''}" data-i="${i}">${t}</button>`).join('')}
      </div>
      <div class="scroll-body" id="adminBody"></div>`;

    screen.querySelector('#backBtn').onclick = () => popScreen();
    screen.querySelectorAll('.tab-btn').forEach((b) => {
      b.onclick = () => { tab = Number(b.dataset.i); draw(); };
    });

    const body = screen.querySelector('#adminBody');
    if (tab === 0) renderAdminForm(body, '/admin/prices', ['city', 'service', 'unit'], ['low', 'high'], false);
    if (tab === 1) renderAdminForm(body, '/admin/places', ['city', 'name', 'category'], ['cost', 'minutes', 'open_min', 'close_min', 'popularity'], true,
      `Category: ${CATEGORIES.join(', ')}. Opening/closing in minutes after midnight (09:00 = 540). Popularity 1–5.`);
    if (tab === 2) renderAdminList(body, '/admin/users', true);
    if (tab === 3) renderAdminList(body, '/admin/audit', false);
  };
  draw();
}

function renderAdminForm(body, path, textFields, numFields, hasIndoor, help) {
  body.innerHTML = `
    ${help ? `<div class="notice"><span class="material-symbols-rounded">info</span><span>${esc(help)}</span></div>` : ''}
    <form id="admForm" style="display:flex;flex-direction:column;gap:10px">
      ${[...textFields, ...numFields].map((f) => `
        <div class="field">
          <label>${esc(f)}</label>
          <input class="input" name="${esc(f)}" type="${numFields.includes(f) ? 'number' : 'text'}" required />
        </div>`).join('')}
      ${hasIndoor ? `
        <label class="switch-row">
          <span>Indoor</span>
          <span class="switch"><input type="checkbox" id="admIndoor"><span class="switch-slider"></span></span>
        </label>` : ''}
      <button class="btn btn-primary" type="submit">Add</button>
    </form>`;

  body.querySelector('#admForm').onsubmit = async (e) => {
    e.preventDefault();
    const payload = {};
    for (const f of textFields) payload[f] = e.target.elements[f].value.trim();
    for (const f of numFields) payload[f] = parseInt(e.target.elements[f].value, 10);
    if (hasIndoor) payload.indoor = body.querySelector('#admIndoor').checked;
    try {
      await api.post(path, payload);
      e.target.reset();
      showMessage('Saved');
    } catch (err) { showMessage(err.message); }
  };
}

async function renderAdminList(body, path, isUsers) {
  body.innerHTML = `<div class="empty-state">Loading...</div>`;
  try {
    const rows = await api.get(path);
    body.innerHTML = '';
    for (const r of rows) {
      const card = document.createElement('div');
      card.className = 'card';
      if (isUsers) {
        card.innerHTML = `
          <div class="switch-row" style="padding:0">
            <div>
              <div class="list-tile-title">${esc(r.email)}</div>
              <div class="list-tile-sub">${esc(r.role)}</div>
            </div>
            <span class="switch"><input type="checkbox" ${r.active === 1 ? 'checked' : ''}><span class="switch-slider"></span></span>
          </div>`;
        const chk = card.querySelector('input');
        chk.onchange = async () => {
          const next = chk.checked;
          if (!await confirmDialog(next ? 'Enable user?' : 'Disable user?', `${r.email} (their data is kept)`)) {
            chk.checked = !next;
            return;
          }
          try {
            await api.post(`/admin/users/${r.id}/active`, { active: next });
            renderAdminList(body, path, isUsers);
          } catch (err) {
            chk.checked = !next;
            showMessage(err.message);
          }
        };
      } else {
        card.innerHTML = `
          <div class="list-tile-title">${esc(r.action)} ${esc(r.detail)}</div>
          <div class="list-tile-sub">${esc(r.created_at)} • user ${esc(r.user_id)}</div>`;
      }
      body.appendChild(card);
    }
  } catch (err) {
    body.innerHTML = `<div class="empty-state">${esc(err.message)}</div>`;
  }
}

// Boot
renderRoot();
