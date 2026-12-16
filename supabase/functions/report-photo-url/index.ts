const FIREBASE_PROJECT_ID = "project-manager-9280b";
const MEDIA_BUCKET = "project_manger_backt";
const PHOTO_ROOT = "admin/assets/";
const FIRESTORE_DOCUMENTS_URL =
  `https://firestore.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/databases/(default)/documents`;
const SIGNED_URL_SECONDS = 15 * 60;
const MAX_QUERY_DOCUMENTS = 1000;
const MAX_PHOTO_BYTES = 20 * 1024 * 1024;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};

type StorageObject = { bucket: string; path: string };

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function decodeJwtClaims(token: string): Record<string, unknown> | null {
  const parts = token.split(".");
  if (parts.length !== 3 || parts[1].length === 0) return null;
  try {
    const base64 = parts[1].replace(/-/g, "+").replace(/_/g, "/");
    const padded = base64.padEnd(Math.ceil(base64.length / 4) * 4, "=");
    const binary = atob(padded);
    const bytes = Uint8Array.from(binary, (character) => character.charCodeAt(0));
    const claims: unknown = JSON.parse(new TextDecoder().decode(bytes));
    if (claims === null || typeof claims !== "object" || Array.isArray(claims)) {
      return null;
    }
    return claims as Record<string, unknown>;
  } catch (_) {
    return null;
  }
}

function isCurrentFirebaseToken(token: string): boolean {
  const claims = decodeJwtClaims(token);
  if (!claims) return false;
  const now = Math.floor(Date.now() / 1000);
  return claims.iss === `https://securetoken.google.com/${FIREBASE_PROJECT_ID}` &&
    claims.aud === FIREBASE_PROJECT_ID &&
    typeof claims.sub === "string" && claims.sub.length > 0 &&
    typeof claims.exp === "number" && claims.exp > now;
}

function parseStorageObject(rawUrl: string, supabaseUrl: string): StorageObject | null {
  try {
    const url = new URL(rawUrl);
    const configuredOrigin = new URL(supabaseUrl).origin;
    if (url.origin !== configuredOrigin || url.username || url.password) return null;

    const rawSegments = url.pathname.split("/").slice(1);
    const segments = rawSegments.map((segment) => decodeURIComponent(segment));
    if (segments.length < 6 ||
      segments[0] !== "storage" ||
      segments[1] !== "v1" ||
      segments[2] !== "object" ||
      !["public", "sign", "authenticated"].includes(segments[3])) {
      return null;
    }

    const bucket = segments[4];
    const pathSegments = segments.slice(5);
    if (!bucket || pathSegments.length === 0 || pathSegments.some((segment) =>
      !segment || segment === "." || segment === ".." || segment.includes("/"))) {
      return null;
    }
    const path = pathSegments.join("/");
    if (!path.startsWith(PHOTO_ROOT)) return null;
    return { bucket, path };
  } catch (_) {
    return null;
  }
}

function hexProjectId(projectId: string): string {
  return Array.from(new TextEncoder().encode(projectId))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

// New uploads encode the exact project ID as hex; the first app version used
// the exact plain Firestore ID. Both markers are unambiguous because they end
// at an underscore. The caller must still pass canReadProject first.
function isTaggedForProject(path: string, projectId: string): boolean {
  const fileName = path.split("/").at(-1) ?? "";
  return fileName.startsWith(`project_photo_p${hexProjectId(projectId)}_`) ||
    fileName.startsWith(`project_photo_${projectId}_`);
}

function fieldString(fields: Record<string, unknown>, name: string): string {
  const field = fields[name];
  if (field === null || typeof field !== "object") return "";
  const value = (field as Record<string, unknown>).stringValue;
  return typeof value === "string" ? value : "";
}

function reportPhotoUrls(fields: Record<string, unknown>): string[] {
  const photoUrls = fields.photoUrls;
  if (photoUrls === null || typeof photoUrls !== "object") return [];
  const arrayValue = (photoUrls as Record<string, unknown>).arrayValue;
  if (arrayValue === null || typeof arrayValue !== "object") return [];
  const values = (arrayValue as Record<string, unknown>).values;
  if (!Array.isArray(values)) return [];
  return values.flatMap((entry) => {
    if (entry === null || typeof entry !== "object") return [];
    const value = (entry as Record<string, unknown>).stringValue;
    return typeof value === "string" ? [value] : [];
  });
}

async function canReadProject(token: string, projectId: string): Promise<boolean> {
  const url = `${FIRESTORE_DOCUMENTS_URL}/projects/${encodeURIComponent(projectId)}`;
  const response = await fetch(url, {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!response.ok) {
    await response.body?.cancel();
    return false;
  }
  await response.body?.cancel();
  return true;
}

type FirestoreFilter = {
  fieldFilter: {
    field: { fieldPath: string };
    op: string;
    value: { stringValue: string };
  };
};

async function runFirestoreQuery(
  token: string,
  collectionId: string,
  filters: FirestoreFilter[],
  limit: number,
): Promise<unknown[] | null> {
  const response = await fetch(`${FIRESTORE_DOCUMENTS_URL}:runQuery`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId }],
        where: { compositeFilter: { op: "AND", filters } },
        limit,
      },
    }),
  });
  if (!response.ok) {
    await response.body?.cancel();
    return null;
  }
  const result: unknown = await response.json();
  return Array.isArray(result) ? result : null;
}

function queryRowsContainPhoto(
  rows: unknown[],
  collectionId: string,
  projectId: string,
  requestedObject: StorageObject,
  supabaseUrl: string,
): boolean {
  for (const row of rows) {
    if (row === null || typeof row !== "object") continue;
    const document = (row as Record<string, unknown>).document;
    if (document === null || typeof document !== "object") continue;
    const fields = (document as Record<string, unknown>).fields;
    if (fields === null || typeof fields !== "object") continue;
    const data = fields as Record<string, unknown>;
    if (fieldString(data, "projectId") !== projectId) continue;

    const urls = collectionId === "daily_project_photos"
      ? [fieldString(data, "photoUrl")]
      : reportPhotoUrls(data);
    for (const storedUrl of urls) {
      const storedObject = parseStorageObject(storedUrl, supabaseUrl);
      if (storedObject?.bucket === requestedObject.bucket &&
        storedObject.path === requestedObject.path) {
        return true;
      }
    }
  }
  return false;
}

async function isMappedPhoto(
  token: string,
  projectId: string,
  photoUrl: string,
  requestedObject: StorageObject,
  supabaseUrl: string,
): Promise<boolean> {
  const collections = [
    { collectionId: "daily_project_photos", field: "photoUrl", op: "EQUAL" },
    { collectionId: "daily_site_reports", field: "photoUrls", op: "ARRAY_CONTAINS" },
  ];

  for (const { collectionId, field, op } of collections) {
    const projectFilter: FirestoreFilter = {
      fieldFilter: {
        field: { fieldPath: "projectId" },
        op: "EQUAL",
        value: { stringValue: projectId },
      },
    };
    const photoFilter: FirestoreFilter = {
      fieldFilter: {
        field: { fieldPath: field },
        op,
        value: { stringValue: photoUrl },
      },
    };
    const exactRows = await runFirestoreQuery(
      token,
      collectionId,
      [projectFilter, photoFilter],
      1,
    );
    if (exactRows !== null && queryRowsContainPhoto(
      exactRows,
      collectionId,
      projectId,
      requestedObject,
      supabaseUrl,
    )) {
      return true;
    }

    // A successful exact-URL query can still miss a legacy mapping when its
    // URL has a different access mode or expired-token query string but points
    // to the same Storage object. Some projects may also lack the compound
    // index. In either case, fall back to the app's project-scoped query and
    // compare bucket/path; never perform a global photo lookup. The cap also
    // keeps a malformed request from scanning an unbounded collection.
    const projectRows = await runFirestoreQuery(
      token,
      collectionId,
      [projectFilter],
      MAX_QUERY_DOCUMENTS,
    );
    if (projectRows !== null && queryRowsContainPhoto(
      projectRows,
      collectionId,
      projectId,
      requestedObject,
      supabaseUrl,
    )) {
      return true;
    }
  }
  return false;
}

function encodeStoragePath(path: string): string {
  return path.split("/").map((segment) => encodeURIComponent(segment)).join("/");
}

function absoluteSignedUrl(rawUrl: string, supabaseUrl: string): URL | null {
  try {
    const origin = new URL(supabaseUrl).origin;
    const storageBase = `${origin}/storage/v1`;
    let resolved: URL;

    if (rawUrl.startsWith("https://") || rawUrl.startsWith("http://")) {
      resolved = new URL(rawUrl);
    } else if (rawUrl.startsWith("/storage/v1/")) {
      resolved = new URL(rawUrl, origin);
    } else if (rawUrl.startsWith("/object/")) {
      resolved = new URL(`${storageBase}${rawUrl}`);
    } else if (rawUrl.startsWith("object/")) {
      resolved = new URL(`${storageBase}/${rawUrl}`);
    } else {
      return null;
    }

    if (resolved.origin !== origin || resolved.username || resolved.password) {
      return null;
    }
    return resolved;
  } catch (_) {
    return null;
  }
}

type StoragePhoto = { bytes: Uint8Array; contentType: string };

/// Reads an authorized private object inside the function. Returning the image
/// bytes from the same CORS-enabled endpoint avoids a second browser request to
/// a signed Storage URL, which is less reliable on Flutter Web.
async function downloadStoragePhoto(
  supabaseUrl: string,
  serviceRoleKey: string,
  object: StorageObject,
): Promise<StoragePhoto | null> {
  const origin = new URL(supabaseUrl).origin;
  const endpoint = new URL(
    `/storage/v1/object/${encodeURIComponent(object.bucket)}/${encodeStoragePath(object.path)}`,
    origin,
  );
  const response = await fetch(endpoint, {
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
    },
  });

  if (!response.ok) {
    const detail = (await response.text()).slice(0, 500);
    console.error("report-photo-url: storage download failed", response.status, detail);
    return null;
  }

  const declaredLength = Number(response.headers.get("content-length") ?? "0");
  if (Number.isFinite(declaredLength) && declaredLength > MAX_PHOTO_BYTES) {
    await response.body?.cancel();
    return null;
  }
  const contentType = (response.headers.get("content-type") ?? "")
    .split(";", 1)[0]
    .trim()
    .toLowerCase();
  if (!contentType.startsWith("image/")) {
    await response.body?.cancel();
    return null;
  }

  const buffer = await response.arrayBuffer();
  if (buffer.byteLength === 0 || buffer.byteLength > MAX_PHOTO_BYTES) return null;
  return { bytes: new Uint8Array(buffer), contentType };
}

async function createSignedStorageUrl(
  supabaseUrl: string,
  serviceRoleKey: string,
  object: StorageObject,
): Promise<string | null> {
  const origin = new URL(supabaseUrl).origin;
  const endpoint = new URL(
    `/storage/v1/object/sign/${encodeURIComponent(object.bucket)}/${encodeStoragePath(object.path)}`,
    origin,
  );
  const response = await fetch(endpoint, {
    method: "POST",
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ expiresIn: SIGNED_URL_SECONDS }),
  });

  if (!response.ok) {
    const detail = (await response.text()).slice(0, 500);
    console.error("report-photo-url: storage signing failed", response.status, detail);
    return null;
  }

  let payload: unknown;
  try {
    payload = await response.json();
  } catch (_) {
    return null;
  }
  if (payload === null || typeof payload !== "object") return null;

  const body = payload as Record<string, unknown>;
  const rawSignedUrl = typeof body.signedURL === "string"
    ? body.signedURL
    : typeof body.signedUrl === "string"
    ? body.signedUrl
    : "";
  if (!rawSignedUrl) return null;

  const signedUrl = absoluteSignedUrl(rawSignedUrl, supabaseUrl);
  const signedObject = signedUrl === null
    ? null
    : parseStorageObject(signedUrl.toString(), supabaseUrl);
  if (signedUrl === null || signedObject === null ||
    signedObject.bucket !== object.bucket || signedObject.path !== object.path ||
    !signedUrl.searchParams.has("token")) {
    return null;
  }
  return signedUrl.toString();
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, 405);
  }

  const authorization = request.headers.get("Authorization") ?? "";
  const separator = authorization.indexOf(" ");
  const authScheme = separator < 0 ? "" : authorization.slice(0, separator).trim();
  const firebaseToken = authScheme.toLowerCase() === "bearer"
    ? authorization.slice(separator + 1).trim()
    : "";
  if (!firebaseToken || firebaseToken.length > 8192 || !isCurrentFirebaseToken(firebaseToken)) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch (_) {
    return jsonResponse({ error: "invalid_request" }, 400);
  }
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    return jsonResponse({ error: "invalid_request" }, 400);
  }
  const input = body as Record<string, unknown>;
  const projectId = typeof input.projectId === "string" ? input.projectId.trim() : "";
  const photoUrl = typeof input.photoUrl === "string" ? input.photoUrl.trim() : "";
  const responseMode = input.responseMode === "bytes" ? "bytes" : "signedUrl";
  if (!projectId || projectId.includes("/") || projectId.length > 512 || !photoUrl) {
    return jsonResponse({ error: "invalid_request" }, 400);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({ error: "storage_unavailable" }, 503);
  }

  const object = parseStorageObject(photoUrl, supabaseUrl);
  if (!object || object.bucket !== MEDIA_BUCKET) {
    return jsonResponse({ error: "photo_not_found" }, 404);
  }

  try {
    // This call is authorized by the Firebase Security Rules for projects.
    // Do not use the client-supplied project ID alone as proof of access.
    if (!await canReadProject(firebaseToken, projectId)) {
      return jsonResponse({ error: "forbidden" }, 403);
    }

    const belongsToProject = isTaggedForProject(object.path, projectId) ||
      await isMappedPhoto(firebaseToken, projectId, photoUrl, object, supabaseUrl);
    if (!belongsToProject) {
      return jsonResponse({ error: "photo_not_found" }, 404);
    }

    if (responseMode === "bytes") {
      const photo = await downloadStoragePhoto(
        supabaseUrl,
        serviceRoleKey,
        object,
      );
      if (!photo) {
        return jsonResponse({ error: "photo_unavailable" }, 502);
      }
      return new Response(photo.bytes, {
        status: 200,
        headers: {
          ...corsHeaders,
          "Content-Type": photo.contentType,
          "Content-Length": String(photo.bytes.byteLength),
          "X-Content-Type-Options": "nosniff",
        },
      });
    }

    // Keep the signed-URL response for already deployed app versions.
    const signedUrl = await createSignedStorageUrl(
      supabaseUrl,
      serviceRoleKey,
      object,
    );
    if (!signedUrl) {
      return jsonResponse({ error: "photo_unavailable" }, 502);
    }

    return jsonResponse({ signedUrl });
  } catch (error) {
    console.error("report-photo-url: request failed", error instanceof Error ? error.message : "unknown");
    return jsonResponse({ error: "photo_unavailable" }, 502);
  }
});
