const APP_ORIGIN = "https://jisoo0222.github.io";
const DICTIONARY = "https://opendict.korean.go.kr";

type SearchSense = {
  target_code?: number | string;
  definition?: string;
  pos?: string;
  origin?: string;
};

type SearchItem = {
  word?: string;
  sense?: SearchSense | SearchSense[];
};

type SearchResponse = {
  channel?: { item?: SearchItem | SearchItem[] };
  error?: unknown;
};

function asArray<T>(value?: T | T[]): T[] {
  if (value == null) return [];
  return Array.isArray(value) ? value : [value];
}

function cleanText(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

export async function handleDictionaryRequest(
  request: Request,
  env = (name: string) => Deno.env.get(name),
  send = fetch,
): Promise<Response> {
  const headers = new Headers({ "Cache-Control": "no-store", Vary: "Origin" });
  const origin = request.headers.get("Origin");
  if (origin === APP_ORIGIN) {
    headers.set("Access-Control-Allow-Origin", APP_ORIGIN);
    headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, content-type");
  }
  const json = (result: object, status = 200) => Response.json(result, { headers, status });
  if (origin && origin !== APP_ORIGIN) return json({ code: "origin_not_allowed" }, 403);
  if (request.method === "OPTIONS") return new Response(null, { headers, status: 204 });
  if (request.method !== "POST") return json({ code: "method_not_allowed" }, 405);

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return json({ code: "login_required" }, 401);
  const base = env("SUPABASE_URL");
  const anonKey = env("SUPABASE_ANON_KEY");
  if (!base || !anonKey) return json({ code: "dictionary_unavailable" }, 503);

  try {
    const member = await send(base + "/auth/v1/user", {
      headers: { authorization, apikey: anonKey },
      signal: AbortSignal.timeout(5000),
    });
    if (member.status === 401 || member.status === 403) {
      return json({ code: "login_required" }, 401);
    }
    if (!member.ok) return json({ code: "dictionary_unavailable" }, 503);

    const input = await request.json().catch(() => null);
    const word = cleanText(input?.query).normalize("NFC");
    if (!/^[\p{L}\p{M}\p{N} -]{1,40}$/u.test(word) || !/\p{L}/u.test(word)) {
      return json({ code: "invalid_query" }, 400);
    }

    const key = env("URIMALSAEM_API_KEY")?.trim();
    if (!key) return json({ code: "dictionary_unavailable" }, 503);
    const url = new URL(DICTIONARY + "/api/search");
    url.search = new URLSearchParams({ key, q: word, req_type: "json", part: "word", num: "10" }).toString();
    const upstream = await send(url, {
      headers: { Accept: "application/json" },
      redirect: "error",
      signal: AbortSignal.timeout(7000),
    });
    if (!upstream.ok) return json({ code: "dictionary_unavailable" }, 502);
    const data: SearchResponse = await upstream.json();
    if (!data?.channel || data.error) return json({ code: "dictionary_unavailable" }, 502);

    const entries = asArray(data.channel.item).flatMap((item) => {
      const word = cleanText(item?.word);
      if (!word) return [];
      return asArray(item.sense).flatMap((sense) => {
        const definition = cleanText(sense?.definition);
        if (!definition) return [];
        const id = String(sense.target_code ?? "");
        const link = /^\d{1,10}$/.test(id) ? DICTIONARY + "/dictionary/view?sense_no=" + id : "";
        return [{ word, part: cleanText(sense.pos), origin: cleanText(sense.origin), definitions: [definition], link }];
      });
    }).slice(0, 10);
    return json({ entries });
  } catch {
    return json({ code: "dictionary_unavailable" }, 502);
  }
}

if (import.meta.main) Deno.serve((request) => handleDictionaryRequest(request));
