// Artisan Krew · buka pautan pendek Google Maps (maps.app.goo.gl) kepada pautan penuh
// supaya aplikasi boleh membaca nama tempat & koordinat GPS.
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const OK = /^https:\/\/(maps\.app\.goo\.gl|goo\.gl\/maps|(www\.|maps\.)?google\.[a-z.]+\/maps|maps\.google\.[a-z.]+)/i;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const { url } = await req.json();
    if (typeof url !== "string" || !OK.test(url)) {
      return Response.json({ error: "Bukan pautan Google Maps" }, { status: 400, headers: CORS });
    }
    let u = url;
    for (let i = 0; i < 6; i++) {
      const r = await fetch(u, { redirect: "manual", headers: { "User-Agent": "Mozilla/5.0" } });
      const loc = r.headers.get("location");
      if (!loc) break;
      u = new URL(loc, u).toString();
      if (!OK.test(u) && !/consent\.google/.test(u)) break;
    }
    // halaman persetujuan Google menyimpan pautan sebenar dalam ?continue=
    const cont = new URL(u).searchParams.get("continue");
    if (cont) u = cont;
    return Response.json({ url: u }, { headers: CORS });
  } catch (e) {
    return Response.json({ error: String(e) }, { status: 500, headers: CORS });
  }
});
