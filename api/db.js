const crypto = require("crypto");

const SUPABASE_URL = String(process.env.SUPABASE_URL || "").replace(/\/$/, "");
const SUPABASE_SERVICE_ROLE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY || "";
const APP_SESSION_SECRET = process.env.APP_SESSION_SECRET || "";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
  "Access-Control-Allow-Methods": "POST, OPTIONS"
};

const tables = {
  Usuarios: { name: "tbUsuarios", key: "Codigo" },
  Equipos: { name: "tbEquipos", key: "EquipoID" },
  HitosEquipo: { name: "tbHitosEquipo", key: "HitoEquipoID" },
  LecturasHorometro: { name: "tbLecturasHorometro", key: "LecturaID" },
  CompensacionesHorometro: { name: "tbCompensacionesHorometro", key: "CompensacionID" },
  ServiciosMantenimiento: { name: "tbServiciosMantenimiento", key: "ServicioID" },
  ContactosWhatsApp: { name: "tbContactosWhatsApp", key: "ContactoID" },
  NotificacionesWhatsApp: { name: "tbNotificacionesWhatsApp", key: "NotificacionID" },
  Configuracion: { name: "tbConfiguracion", key: "Clave" }
};

function send(res, status, data) {
  Object.entries({ ...corsHeaders, "Content-Type": "application/json" }).forEach(([key, value]) => res.setHeader(key, value));
  res.status(status).json(data);
}

function ensureConfig() {
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY || !APP_SESSION_SECRET) {
    throw new Error("Configura SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY y APP_SESSION_SECRET en Vercel.");
  }
}

function base64url(value) {
  return Buffer.from(value).toString("base64url");
}

function signSession(user) {
  const payload = base64url(JSON.stringify({
    codigo: user.Codigo,
    rol: user.Rol,
    exp: Math.floor(Date.now() / 1000) + (30 * 24 * 60 * 60)
  }));
  const signature = crypto.createHmac("sha256", APP_SESSION_SECRET).update(payload).digest("base64url");
  return `${payload}.${signature}`;
}

function verifySession(req) {
  ensureConfig();
  const token = String(req.headers.authorization || "").replace(/^Bearer\s+/i, "");
  const [payload, signature] = token.split(".");
  if (!payload || !signature) throw new Error("Sesion requerida.");
  const expected = crypto.createHmac("sha256", APP_SESSION_SECRET).update(payload).digest("base64url");
  const valid = signature.length === expected.length && crypto.timingSafeEqual(Buffer.from(signature), Buffer.from(expected));
  if (!valid) throw new Error("Sesion no valida.");
  let session;
  try { session = JSON.parse(Buffer.from(payload, "base64url").toString("utf8")); } catch { throw new Error("Sesion no valida."); }
  if (!session.codigo || Number(session.exp) <= Math.floor(Date.now() / 1000)) throw new Error("La sesion vencio.");
  return session;
}

function authorizeMutation(session, logicalName) {
  const adminTables = new Set(["Usuarios", "Equipos", "HitosEquipo", "CompensacionesHorometro", "ServiciosMantenimiento", "ContactosWhatsApp", "Configuracion"]);
  if (adminTables.has(logicalName) && session.rol !== "ADMIN") throw new Error("Permiso de administrador requerido.");
}

function tableConfig(logicalName) {
  const config = tables[logicalName];
  if (!config) throw new Error(`Tabla no permitida: ${logicalName || "sin nombre"}.`);
  return config;
}

async function supabase(path, options = {}) {
  ensureConfig();
  const response = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    ...options,
    headers: {
      apikey: SUPABASE_SERVICE_ROLE_KEY,
      Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`,
      "Content-Type": "application/json",
      ...options.headers
    }
  });
  const text = await response.text();
  let data;
  try { data = text ? JSON.parse(text) : null; } catch { data = { raw: text }; }
  if (!response.ok) {
    const detail = data?.message || data?.details || data?.hint || data?.raw || text || `HTTP ${response.status}`;
    throw new Error(`Supabase ${response.status}: ${detail}`);
  }
  return data;
}

async function findRows(logicalName) {
  const { name } = tableConfig(logicalName);
  const select = logicalName === "Usuarios" ? "Codigo,Nombre,Rol,Numero,Activo,EsDemo,CreadoEn" : "*";
  const rows = await supabase(`${encodeURIComponent(name)}?select=${encodeURIComponent(select)}`, { method: "GET" });
  return { Rows: Array.isArray(rows) ? rows : [] };
}

async function insertRows(logicalName, rows = []) {
  const { name } = tableConfig(logicalName);
  const clean = rows.filter(row => row && typeof row === "object");
  if (!clean.length) return { added: 0, Rows: [] };
  const saved = await supabase(encodeURIComponent(name), {
    method: "POST",
    headers: { Prefer: "return=representation" },
    body: JSON.stringify(clean)
  });
  return { added: saved?.length || 0, Rows: saved || [] };
}

async function upsertRows(logicalName, rows = []) {
  const { name, key } = tableConfig(logicalName);
  const validRows = rows.filter(row => row && row[key] !== undefined && row[key] !== null && String(row[key]) !== "");
  const patchOnly = logicalName === "Usuarios" ? validRows.filter(row => !String(row.Contrasena || "").trim()) : [];
  const clean = validRows.filter(row => !patchOnly.includes(row));
  const patched = [];
  for (const row of patchOnly) {
    const item = { ...row };
    delete item.Contrasena;
    const result = await supabase(`${encodeURIComponent(name)}?${encodeURIComponent(key)}=eq.${encodeURIComponent(String(item[key]))}`, {
      method: "PATCH",
      headers: { Prefer: "return=representation" },
      body: JSON.stringify(item)
    });
    if (Array.isArray(result)) patched.push(...result);
  }
  if (!clean.length) return { upserted: patched.length, Rows: patched };
  const saved = await supabase(`${encodeURIComponent(name)}?on_conflict=${encodeURIComponent(key)}`, {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=representation" },
    body: JSON.stringify(clean)
  });
  return { upserted: patched.length + (saved?.length || 0), Rows: [...patched, ...(saved || [])] };
}

async function deleteRows(logicalName, rows = []) {
  const { name, key } = tableConfig(logicalName);
  let deleted = 0;
  for (const row of rows) {
    const value = row?.[key];
    if (value === undefined || value === null || String(value) === "") continue;
    const removed = await supabase(`${encodeURIComponent(name)}?${encodeURIComponent(key)}=eq.${encodeURIComponent(String(value))}`, {
      method: "DELETE",
      headers: { Prefer: "return=representation" }
    });
    deleted += Array.isArray(removed) ? removed.length : 0;
  }
  return { deleted };
}

async function login(payload = {}) {
  ensureConfig();
  const codigo = String(payload.user || payload.codigo || "").trim();
  const contrasena = String(payload.password || payload.pw || "");
  if (!/^\d{8}$/.test(codigo) || !contrasena) return null;
  const rows = await supabase("rpc/autenticar_usuario", {
    method: "POST",
    body: JSON.stringify({ p_codigo: codigo, p_contrasena: contrasena })
  });
  const user = Array.isArray(rows) ? rows[0] || null : rows || null;
  return user ? { ...user, Token: signSession(user) } : null;
}

module.exports = async function handler(req, res) {
  if (req.method === "OPTIONS") {
    Object.entries(corsHeaders).forEach(([key, value]) => res.setHeader(key, value));
    res.status(204).end();
    return;
  }
  if (req.method !== "POST") return send(res, 405, { error: "Metodo no permitido." });

  const body = typeof req.body === "string" ? JSON.parse(req.body || "{}") : req.body || {};
  const { action, table, payload = {}, rows = [] } = body;
  try {
    if (action === "health") {
      return send(res, 200, {
        ok: Boolean(SUPABASE_URL && SUPABASE_SERVICE_ROLE_KEY && APP_SESSION_SECRET),
        backend: "supabase",
        configured: Boolean(SUPABASE_URL && SUPABASE_SERVICE_ROLE_KEY && APP_SESSION_SECRET)
      });
    }
    if (action === "login") return send(res, 200, await login(payload));
    const session = verifySession(req);
    if (action === "find") return send(res, 200, await findRows(table));
    authorizeMutation(session, table);
    if (action === "add") return send(res, 200, await insertRows(table, rows));
    if (action === "edit" || action === "upsert") return send(res, 200, await upsertRows(table, rows));
    if (action === "delete") return send(res, 200, await deleteRows(table, rows));
    return send(res, 400, { error: "Accion desconocida." });
  } catch (error) {
    return send(res, 500, { error: error.message || "Error interno." });
  }
};
