const HEADERS = {
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff"
};

function json(body, status = 200) {
  return Response.json(body, { status, headers: HEADERS });
}

function decodeKey(value) {
  if (!value) return null;
  try {
    const binary = atob(value);
    const bytes = Uint8Array.from(binary, c => c.charCodeAt(0));
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    return null;
  }
}

function safeName(name) {
  return typeof name === "string" && name.length > 0 && name !== "." && name !== ".." &&
    name !== "catalogo" && name !== "versao" && !/[\\/\x00-\x1f\x7f]/.test(name);
}

function isPublishedFile(app, name) {
  const ext = name.toLowerCase();
  if (app === "3106") return ext.endsWith(".3106");
  return ext.endsWith(".txt") || ext.endsWith(".3105");
}

function stable(value) {
  if (Array.isArray(value)) return `[${value.map(stable).join(",")}]`;
  if (value && typeof value === "object") {
    return `{${Object.keys(value).sort().map(k => `${JSON.stringify(k)}:${stable(value[k])}`).join(",")}}`;
  }
  return JSON.stringify(value ?? null);
}

async function listFiles(kv, app) {
  const prefix = `recursos/${app}/`;
  const files = [];
  let cursor;

  do {
    const options = { prefix };
    if (cursor) options.cursor = cursor;
    const page = await kv.list(options);

    for (const key of page.keys ?? []) {
      const name = key.name.slice(prefix.length);
      if (safeName(name) && isPublishedFile(app, name)) {
        files.push({ name, expiration: key.expiration ?? null, metadata: key.metadata ?? null });
      }
    }

    if (page.list_complete) cursor = undefined;
    else if (page.cursor) cursor = page.cursor;
    else throw new Error("KV list incomplete without pagination cursor");
  } while (cursor);

  return files.sort((a, b) => a.name.localeCompare(b.name));
}

async function authorize(request) {
  const key = decodeKey(request.headers.get("X-License-Key"));
  const device = request.headers.get("X-Device-ID");
  if (!key || key.length > 128 || !device || device.length > 256) return false;

  const response = await fetch("https://teus7x-api.teus7x.workers.dev/validate", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ key, device }),
    redirect: "error"
  });
  if (!response.ok) return false;

  let result;
  try { result = await response.json(); }
  catch { return false; }
  return result?.valido === true && Number.isFinite(result.expires) && result.expires > Date.now();
}

async function versionFor(kv, app, files) {
  // File names catch additions/removals. KV metadata or the optional `versao`
  // key catches same-name replacements when the upload site updates either.
  const prefix = `recursos/${app}/`;
  const publishedVersion = await kv.get(prefix + "versao");
  const source = stable({ publishedVersion, files });
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(source));
  return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("");
}

export default {
  async fetch(request, env) {
    try {
      const url = new URL(request.url);
      if (url.pathname === "/") return json({ status: "online" });
      if (request.method !== "GET") return json({ erro: "Metodo invalido" }, 405);

      const match = url.pathname.match(/^\/(3105|3106)\/([^/]+)$/);
      if (!match) return json({ erro: "Rota inexistente" }, 404);
      const [, app, rawName] = match;
      let name;
      try { name = decodeURIComponent(rawName); }
      catch { return json({ erro: "Nome invalido" }, 400); }
      if (name !== "catalogo" && name !== "versao" && (!safeName(name) || !isPublishedFile(app, name))) {
        return json({ erro: "Nome invalido" }, 400);
      }
      if (!env.ARQUIVOS) return json({ erro: "Armazenamento nao configurado" }, 503);
      if (!await authorize(request)) return json({ erro: "Licenca invalida ou expirada" }, 403);

      const files = await listFiles(env.ARQUIVOS, app);
      if (name === "versao") return json({ versao: await versionFor(env.ARQUIVOS, app, files) });
      if (name === "catalogo") {
        if (app === "3106" && files.length === 0) {
          return json({ erro: "Nenhum pacote .3106 encontrado em recursos/3106/" }, 409);
        }
        return json(files.map(file => ({
          nome: file.name,
          url: `${url.origin}/${app}/${encodeURIComponent(file.name)}`
        })));
      }

      if (!files.some(file => file.name === name)) return json({ erro: "Arquivo inexistente" }, 404);
      const data = await env.ARQUIVOS.get(`recursos/${app}/${name}`, "arrayBuffer");
      if (data === null) return json({ erro: "Arquivo inexistente" }, 404);
      return new Response(data, {
        headers: {
          ...HEADERS,
          "Content-Type": "application/octet-stream",
          "Content-Length": String(data.byteLength)
        }
      });
    } catch (error) {
      console.error("arquivos-api: falha ao processar requisicao", {
        error: error instanceof Error ? error.message : String(error)
      });
      return json({ erro: "Falha ao processar requisicao" }, 503);
    }
  }
};
