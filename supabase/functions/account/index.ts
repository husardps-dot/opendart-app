// OpenDart – konta bez maili. Logowanie samym kodem (np. 7KQ2M-ZX4PA).
// Kod jest hasłem konta Supabase Auth, a adres konta to skrót kodu w nieistniejącej domenie:
// nikt go nie widzi i nic nie jest na niego wysyłane. Serwer nie zna kodu – zna tylko jego skrót.
import { createClient } from "npm:@supabase/supabase-js@2";

const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const ABC = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const fail = (msg: string, status = 400) => json({ error: msg }, status);

const rnd = (n: number) => Array.from(crypto.getRandomValues(new Uint8Array(n)), (b) => ABC[b % 32]).join("");
const norm = (s: unknown) => String(s ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");
const newCode = () => rnd(5) + "-" + rnd(5);
async function loginEmail(code: string) {
  const h = await crypto.subtle.digest("SHA-256", new TextEncoder().encode("opendart-login:" + norm(code)));
  return Array.from(new Uint8Array(h), (b) => b.toString(16).padStart(2, "0")).join("").slice(0, 32) + "@login.opendart.invalid";
}
const secretOf = (code: string) => "od-" + norm(code);

async function clubByJoin(join: unknown) {
  const j = norm(join);
  if (j.length !== 8) return null;
  const { data } = await admin.from("clubs").select("id,name,join_code").eq("join_code", j.slice(0, 4) + "-" + j.slice(4)).maybeSingle();
  return data;
}
async function newAuthUser(code: string) {
  const { data, error } = await admin.auth.admin.createUser({ email: await loginEmail(code), password: secretOf(code), email_confirm: true });
  if (error || !data.user) throw new Error("Nie udało się założyć konta" + (error ? ": " + error.message : ""));
  return data.user.id;
}
async function nickTaken(clubId: string, nick: string) {
  const { data } = await admin.from("club_members").select("profile_id, profiles(nick)").eq("club_id", clubId);
  return (data ?? []).some((m: any) => String(m.profiles?.nick ?? "").toLowerCase() === nick.toLowerCase());
}
async function freeId(prefix: string, table: string) {
  for (;;) {
    const id = prefix + rnd(6);
    const { data } = await admin.from(table).select("id").eq("id", id).maybeSingle();
    if (!data) return id;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return fail("Tylko POST", 405);
  let body: any;
  try { body = await req.json(); } catch { return fail("Błędne zapytanie"); }

  try {
    switch (body.action) {
      /* lista graczy klubu do wyboru „to ja” – tylko dla kogoś, kto zna kod klubu */
      case "preview": {
        const club = await clubByJoin(body.join);
        if (!club) return fail("Nie ma klubu z takim kodem", 404);
        const { data } = await admin.from("club_members").select("profile_id, out, profiles(nick, auth_uid)").eq("club_id", club.id);
        const players = (data ?? []).filter((m: any) => !m.out)
          .map((m: any) => ({ id: m.profile_id, n: m.profiles?.nick, claimed: !!m.profiles?.auth_uid }));
        return json({ club: { id: club.id, name: club.name }, players });
      }

      /* nowy gracz: dołącza do klubu kodem albo zakłada własny klub */
      case "create": {
        const nick = String(body.nick ?? "").trim().slice(0, 20);
        if (!nick) return fail("Podaj imię lub ksywkę");
        const club = body.join ? await clubByJoin(body.join) : null;
        const clubName = String(body.club_name ?? "").trim().slice(0, 40);
        if (body.join && !club) return fail("Nie ma klubu z takim kodem", 404);
        if (!club && !clubName) return fail("Podaj kod klubu albo nazwę nowego klubu");
        if (club && await nickTaken(club.id, nick)) return fail(`W klubie jest już gracz „${nick}”. Jeśli to Ty, wybierz go z listy.`, 409);
        const code = newCode();
        const uid = await newAuthUser(code);
        const pid = await freeId("P-", "profiles");
        const { error: pe } = await admin.from("profiles").insert({ id: pid, nick, auth_uid: uid });
        if (pe) { await admin.auth.admin.deleteUser(uid); return fail("Nie udało się założyć profilu", 500); }
        let clubOut: any = club ? { id: club.id, name: club.name } : null;
        if (club) {
          await admin.from("club_members").insert({ club_id: club.id, profile_id: pid });
        } else {
          const cid = await freeId("K-", "clubs");
          let join = "";
          for (;;) { join = rnd(4) + "-" + rnd(4); const { data } = await admin.from("clubs").select("id").eq("join_code", join).maybeSingle(); if (!data) break; }
          await admin.from("clubs").insert({ id: cid, name: clubName, join_code: join });
          await admin.from("club_members").insert({ club_id: cid, profile_id: pid, role: "owner" });
          clubOut = { id: cid, name: clubName, join };
        }
        return json({ code, profile: { id: pid, n: nick }, club: clubOut });
      }

      /* „to ja”: przejęcie profilu, który nie ma jeszcze konta */
      case "claim": {
        const club = await clubByJoin(body.join);
        if (!club) return fail("Nie ma klubu z takim kodem", 404);
        const pid = String(body.pid ?? "");
        const { data: m } = await admin.from("club_members").select("out, profiles(nick, auth_uid)").eq("club_id", club.id).eq("profile_id", pid).maybeSingle();
        if (!m || (m as any).out) return fail("Tego gracza nie ma w klubie", 404);
        if ((m as any).profiles?.auth_uid) return fail("Ten profil ma już kod logowania – zaloguj się nim", 409);
        const code = newCode();
        const uid = await newAuthUser(code);
        const { data: upd } = await admin.from("profiles").update({ auth_uid: uid }).eq("id", pid).is("auth_uid", null).select("id");
        if (!upd || !upd.length) { await admin.auth.admin.deleteUser(uid); return fail("Ktoś właśnie przejął ten profil", 409); }
        return json({ code, profile: { id: pid, n: (m as any).profiles?.nick } });
      }

      /* nowy kod dla zalogowanego gracza; stary przestaje działać, inne urządzenia są wylogowane */
      case "rotate": {
        const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
        const { data: u } = await admin.auth.getUser(jwt);
        if (!u?.user) return fail("Zaloguj się ponownie", 401);
        const code = newCode();
        const { error } = await admin.auth.admin.updateUserById(u.user.id, { email: await loginEmail(code), password: secretOf(code), email_confirm: true });
        if (error) return fail("Nie udało się zmienić kodu", 500);
        await admin.auth.admin.signOut(jwt, "others").catch(() => {});
        return json({ code });
      }
    }
    return fail("Nieznana akcja");
  } catch (e) {
    return fail((e as Error).message || "Błąd serwera", 500);
  }
});
