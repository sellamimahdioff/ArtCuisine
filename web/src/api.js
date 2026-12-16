async function req(path, opts = {}) {
  const res = await fetch('/api' + path, {
    credentials: 'include',
    headers: opts.body ? { 'Content-Type': 'application/json' } : undefined,
    ...opts,
    body: opts.body ? JSON.stringify(opts.body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw Object.assign(new Error(data.error || 'ERROR'), { status: res.status, data });
  return data;
}

export const api = {
  get: (p) => req(p),
  post: (p, body) => req(p, { method: 'POST', body: body ?? {} }),
  patch: (p, body) => req(p, { method: 'PATCH', body }),
  put: (p, body) => req(p, { method: 'PUT', body }),
  del: (p) => req(p, { method: 'DELETE' }),
};

export const dt = (n) => {
  const v = Number(n || 0);
  return `${Number.isInteger(v) ? v : v.toFixed(3).replace(/0+$/, '').replace(/\.$/, '')} DT`;
};
