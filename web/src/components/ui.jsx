import { useEffect, useState } from 'react';

const P = {
  cart: 'M6 6h15l-1.5 9h-12zM6 6 5 3H2M9 20a1 1 0 1 0 0-.01M18 20a1 1 0 1 0 0-.01',
  wa: 'M3 21l1.6-4.8A8.5 8.5 0 1 1 8 19.6zM9 9c0 3 3 6 6 6l1.5-1.5-2-1-1 .8c-1-.4-2-1.4-2.4-2.4l.8-1-1-2z',
  check: 'M5 12.5l4.5 4.5L19 7.5',
  trash: 'M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3',
  home: 'M3 11l9-8 9 8v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z',
  list: 'M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01',
  box: 'M21 8l-9-5-9 5v8l9 5 9-5zM3 8l9 5 9-5M12 13v8',
  cal: 'M4 6h16v14H4zM4 10h16M8 3v4M16 3v4',
  gear: 'M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19 12l2-1-2-4-2 .7-1.5-1L15 4h-4l-.5 2.7-1.5 1L7 7 5 11l2 1v1.5L5 15l2 4 2-.7 1.5 1L11 22h4l.5-2.7 1.5-1 2 .7 2-4-2-1z',
  star: 'M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z',
  out: 'M15 4h4a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1h-4M10 17l5-5-5-5M15 12H3',
  menu: 'M4 7h16M4 12h16M4 17h16',
};
export const Icon = ({ name, ...p }) => (
  <svg className="icon" viewBox="0 0 24 24" aria-hidden="true" {...p}><path d={P[name]} /></svg>
);

export function useToast() {
  const [msg, setMsg] = useState('');
  useEffect(() => {
    if (!msg) return;
    const id = setTimeout(() => setMsg(''), 2600);
    return () => clearTimeout(id);
  }, [msg]);
  const node = msg ? <div className="toast" role="status">{msg}</div> : null;
  return [setMsg, node];
}

export function StatusBadge({ status, label }) {
  return <span className={`status st-${status}`}>{label}</span>;
}

export function Qty({ value, onChange, label = 'quantité' }) {
  return (
    <div className="qty" role="group" aria-label={label}>
      <button type="button" aria-label="−" onClick={() => onChange(value - 1)}>−</button>
      <span aria-live="polite">{value}</span>
      <button type="button" aria-label="+" onClick={() => onChange(value + 1)}>+</button>
    </div>
  );
}

export function Field({ id, label, error, children }) {
  return (
    <div className="field">
      <label htmlFor={id}>{label}</label>
      {children}
      {error && <span className="err" id={`${id}-err`} role="alert">{error}</span>}
    </div>
  );
}
