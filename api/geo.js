// Jony Kids — returns ONLY the visitor's country code, read from the CDN edge header.
// No IP address is read, logged or stored anywhere; the analytics tables keep the
// two-letter country code and nothing else about where the visitor is.
export default function handler(req, res) {
  const c = (req.headers['x-vercel-ip-country'] || '').toString().slice(0, 2).toUpperCase();
  res.setHeader('Cache-Control', 'private, max-age=0, no-store');
  res.status(200).json({ c: /^[A-Z]{2}$/.test(c) ? c : null });
}
