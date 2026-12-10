import { useEffect, useState } from 'react';

async function api(path, { token, ...options } = {}) {
  const res = await fetch(path, {
    ...options,
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw Object.assign(new Error(body.error || `Request failed (${res.status})`), { status: res.status });
  return body;
}

function Row({ label, value }) {
  return (
    <div className="row">
      <span>{label}</span>
      <code>{Array.isArray(value) ? value.join(', ') : String(value ?? '—')}</code>
    </div>
  );
}

export default function App() {
  const [health, setHealth] = useState(null);
  const [whoami, setWhoami] = useState(null);
  const [token, setToken] = useState(() => sessionStorage.getItem('token'));
  const [user, setUser] = useState(() => sessionStorage.getItem('user'));
  const [notes, setNotes] = useState([]);
  const [error, setError] = useState('');

  useEffect(() => {
    api('/api/health').then(setHealth).catch(() => setHealth({ status: 'error' }));
    api('/api/whoami').then(setWhoami).catch(() => {});
  }, []);

  useEffect(() => {
    if (token) loadNotes();
  }, [token]);

  async function loadNotes() {
    try {
      setNotes(await api('/api/notes', { token }));
    } catch (e) {
      if (e.status === 401) signOutLocal();
      setError(e.message);
    }
  }

  function signOutLocal() {
    sessionStorage.clear();
    setToken(null);
    setUser(null);
    setNotes([]);
  }

  async function signIn(e) {
    e.preventDefault();
    setError('');
    const form = new FormData(e.target);
    try {
      const r = await api('/api/login', {
        method: 'POST',
        body: JSON.stringify({ username: form.get('username'), password: form.get('password') }),
      });
      sessionStorage.setItem('token', r.token);
      sessionStorage.setItem('user', r.username);
      setToken(r.token);
      setUser(r.username);
    } catch (e) {
      setError(e.message);
    }
  }

  async function addNote(e) {
    e.preventDefault();
    const input = e.target.elements.text;
    setError('');
    try {
      await api('/api/notes', { method: 'POST', token, body: JSON.stringify({ text: input.value }) });
      input.value = '';
      loadNotes();
    } catch (e) {
      setError(e.message);
    }
  }

  async function deleteNote(id) {
    await api(`/api/notes/${id}`, { method: 'DELETE', token }).catch((e) => setError(e.message));
    loadNotes();
  }

  async function signOut() {
    await api('/api/logout', { method: 'POST', token }).catch(() => {});
    signOutLocal();
  }

  const ok = health?.status === 'ok';

  return (
    <main>
      <header>
        <h1>Server Lab</h1>
        <span className={`pill ${ok ? 'ok' : 'bad'}`}>{health ? (ok ? 'API + database OK' : 'API or database down') : 'Checking…'}</span>
      </header>

      <section>
        <h2>How the server sees you</h2>
        {whoami ? (
          <>
            <Row label="Your IP (as the server sees it)" value={whoami.yourIpAsSeenByServer} />
            <Row label="Address you typed" value={whoami.hostYouTyped} />
            <Row label="Protocol" value={whoami.protocol} />
            <Row label="Nginx container IP" value={whoami.nginxContainerIp} />
            <Row label="API container" value={`${whoami.apiContainer} (${whoami.apiContainerIps.join(', ')})`} />
            <Row label="Database time" value={health?.serverTime} />
          </>
        ) : (
          <p className="muted">Loading…</p>
        )}
      </section>

      <section>
        <h2>Notes {user && <small className="muted">signed in as {user}</small>}</h2>
        {error && <p className="error">{error}</p>}
        {!token ? (
          <form onSubmit={signIn} className="stack">
            <label>
              Username
              <input name="username" autoComplete="username" required />
            </label>
            <label>
              Password
              <input name="password" type="password" autoComplete="current-password" required />
            </label>
            <button type="submit">Sign in</button>
          </form>
        ) : (
          <>
            <form onSubmit={addNote} className="inline">
              <label className="grow">
                New note
                <input name="text" maxLength={500} required placeholder="e.g. Tested from my phone on office Wi-Fi" />
              </label>
              <button type="submit">Add note</button>
            </form>
            <ul>
              {notes.map((n) => (
                <li key={n.id}>
                  <div>
                    {n.text}
                    <div className="muted small">
                      {n.created_by} · from {n.created_from_ip} · {new Date(n.created_at).toLocaleString()}
                    </div>
                  </div>
                  <button className="ghost" onClick={() => deleteNote(n.id)}>Delete</button>
                </li>
              ))}
              {notes.length === 0 && <li className="muted">No notes yet. Add one, then add one from your phone and compare the IPs.</li>}
            </ul>
            <button className="ghost" onClick={signOut}>Sign out</button>
          </>
        )}
      </section>
    </main>
  );
}
