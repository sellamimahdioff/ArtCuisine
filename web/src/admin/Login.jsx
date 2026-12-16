import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api } from '../api';
import { Field } from '../components/ui';

export default function Login() {
  const nav = useNavigate();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [err, setErr] = useState('');
  const [busy, setBusy] = useState(false);

  const submit = async (e) => {
    e.preventDefault(); setBusy(true); setErr('');
    try { await api.post('/admin/login', { email, password }); nav('/admin'); }
    catch (x) { setErr(x.status === 429 ? 'Trop de tentatives, réessayez plus tard.' : 'Email ou mot de passe incorrect.'); }
    finally { setBusy(false); }
  };

  return (
    <div className="login">
      <form className="card stack" onSubmit={submit}>
        <div className="logo center" style={{ marginInlineEnd: 0, fontSize: '2.6rem' }}>Arts Cuisine</div>
        <h1 className="center" style={{ fontSize: '1.6rem' }}>Espace administration</h1>
        <Field id="email" label="Email"><input id="email" className="input" type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} /></Field>
        <Field id="password" label="Mot de passe"><input id="password" className="input" type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} /></Field>
        {err && <p className="err" role="alert">{err}</p>}
        <button className="btn btn-primary btn-block" disabled={busy}>{busy ? '…' : 'Se connecter'}</button>
      </form>
    </div>
  );
}
