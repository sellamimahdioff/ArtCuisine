import jwt from 'jsonwebtoken';

const SECRET = process.env.JWT_SECRET || 'dev-secret';
const COOKIE = 'ac_session';

export function setSession(res, user) {
  const token = jwt.sign({ id: user.id, role: user.role, email: user.email }, SECRET, { expiresIn: '8h' });
  res.cookie(COOKIE, token, {
    httpOnly: true,
    sameSite: 'lax',
    secure: process.env.NODE_ENV === 'production',
    maxAge: 8 * 3600 * 1000,
  });
}

export const clearSession = (res) => res.clearCookie(COOKIE);

export function requireAuth(req, res, next) {
  try {
    req.user = jwt.verify(req.cookies[COOKIE], SECRET);
    next();
  } catch {
    res.status(401).json({ error: 'UNAUTHORIZED' });
  }
}

export function requireOwner(req, res, next) {
  if (req.user?.role !== 'owner') return res.status(403).json({ error: 'FORBIDDEN' });
  next();
}
