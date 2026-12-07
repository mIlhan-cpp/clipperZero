import { createClient } from "npm:@supabase/supabase-js@2.89.0";

const db = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  {
    auth: { persistSession: false, autoRefreshToken: false },
  },
);
const bucket = db.storage.from("cz-files");
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Cache-Control": "no-store",
};
function fail(status: number, message: string): never {
  throw new Response(message, { status, headers: cors });
}
function json(value: unknown) {
  return Response.json(value, { headers: cors });
}
function checked<T>(result: { data: T; error: unknown }): T {
  if (result.error) {
    fail(
      503,
      "Sharing request failed. Check project setup, storage quota, and connection.",
    );
  }
  return result.data;
}
const emailPattern = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const deadline = (days: number) =>
  new Date(Date.now() + days * 86400000).toISOString();
async function removeFile(id: string) {
  checked(await bucket.remove([id]));
  checked(await db.from("cz_files").delete().eq("id", id));
}
Deno.serve(async (req) => {
  try {
    if (req.method === "OPTIONS") return new Response(null, { headers: cors });
    const url = new URL(req.url), op = url.searchParams.get("op");
    if (req.method !== (op === "download" ? "GET" : "POST")) {
      fail(405, "Unsupported method.");
    }
    const auth = req.headers.get("Authorization") || "";
    if (op === "cleanup") {
      const key = Deno.env.get("CZ_CLEANUP_KEY");
      if (!key || auth !== "Bearer " + key) fail(403, "Forbidden");
      const now = new Date().toISOString(),
        stale = new Date(Date.now() - 3600000).toISOString();
      const rows = checked(
        await db.from("cz_files").select("id").or(
          `expires.lt.${now},and(ready.eq.false,created.lt.${stale})`,
        ).limit(100),
      ) ?? [];
      for (const row of rows) await removeFile(row.id);
      checked(await db.from("cz_links").delete().lt("expires", now));
      return json({ removed: rows.length });
    }
    let uid = "", email = "";
    if (auth) {
      const { data, error } = await db.auth.getUser(
        auth.replace(/^Bearer /, ""),
      );
      if (error || !data.user) fail(401, "Sign in again.");
      uid = data.user.id;
      if (op === "verify") {
        const body = await req.json();
        const res = await fetch(
          "https://openidconnect.googleapis.com/v1/userinfo",
          { headers: { Authorization: "Bearer " + body.providerToken } },
        );
        if (!res.ok) fail(403, "Google verification failed.");
        const g = await res.json();
        if (
          g.email_verified !== true ||
          !(g.email.endsWith("@gmail.com") || g.hd) ||
          !data.user.identities?.some((i) =>
            i.provider === "google" && i.identity_data?.sub === g.sub
          )
        ) fail(403, "Use a verified Gmail or Workspace account.");
        checked(
          await db.from("cz_accounts").upsert({
            id: uid,
            email: g.email.toLowerCase(),
          }),
        );
        return json({ ok: true });
      }
      email = checked(
        await db.from("cz_accounts").select("email").eq("id", uid)
          .maybeSingle(),
      )?.email || "";
    }
    const member = email
      ? checked(
        await db.from("cz_members").select("owner").eq("email", email)
          .maybeSingle(),
      )
      : null;
    if (op === "download") {
      const guest = url.searchParams.get("guest");
      let id = url.searchParams.get("file");
      if (guest) {
        const link = checked(
          await db.from("cz_links").select("*").eq("id", guest).gt(
            "expires",
            new Date().toISOString(),
          ).maybeSingle(),
        );
        if (!link) fail(404, "Link expired or revoked.");
        if (link.email && link.email !== email) {
          fail(email ? 403 : 401, "Sign in with the invited Google account.");
        }
        id = link.file;
      }
      if (!id) fail(400, "Missing file.");
      const f = checked(
        await db.from("cz_files").select("*").eq("id", id).eq("ready", true)
          .maybeSingle(),
      );
      if (!f || (f.expires && Date.parse(f.expires) <= Date.now())) {
        fail(404, "File unavailable.");
      }
      if (!guest && !(f.team ? member : uid === f.uploader)) {
        fail(email ? 403 : 401, "Team access required.");
      }
      const blob = checked(await bucket.download(f.id));
      return new Response(blob, {
        headers: {
          ...cors,
          "Content-Type": "application/octet-stream",
          "X-Content-Type-Options": "nosniff",
          "Content-Disposition": "attachment; filename*=UTF-8''" +
            encodeURIComponent(f.name),
          "Access-Control-Expose-Headers": "Content-Disposition",
        },
      });
    }
    if (!email) fail(401, "Sign in with Google.");
    if (op === "upload") {
      const team = url.searchParams.get("team") === "true";
      if (team && !member) fail(403, "Join this team first.");
      if (
        !member &&
        !checked(
          await db.from("cz_uploaders").select("email").eq("email", email)
            .maybeSingle(),
        )
      ) {
        fail(
          403,
          "This project owner has not enabled uploads for this account. Connect your own project or request an invitation.",
        );
      }
      const name = (url.searchParams.get("name") || "").slice(0, 240);
      if (!name || Number(req.headers.get("content-length")) > 25000000) {
        fail(400, "Select a file up to 25 MB.");
      }
      const reader = req.body?.getReader();
      if (!reader) fail(400, "Missing file.");
      const chunks: Uint8Array[] = [];
      let total = 0;
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        total += value.length;
        if (total > 25000000) {
          await reader.cancel();
          fail(413, "Maximum file size is 25 MB.");
        }
        chunks.push(value);
      }
      const bytes = new Uint8Array(total);
      let offset = 0;
      for (const chunk of chunks) {
        bytes.set(chunk, offset);
        offset += chunk.length;
      }
      if (bytes.byteLength < 1 || bytes.byteLength > 25000000) {
        fail(413, "Select a file from 1 byte to 25 MB.");
      }
      const id = crypto.randomUUID();
      checked(
        await db.from("cz_files").insert({
          id,
          uploader: uid,
          name,
          bytes: bytes.byteLength,
          team,
          expires: url.searchParams.get("keep") === "true" ? null : deadline(7),
        }),
      );
      checked(
        await bucket.upload(id, bytes, {
          contentType: "application/octet-stream",
        }),
      );
      checked(await db.from("cz_files").update({ ready: true }).eq("id", id));
      return json({ id });
    }
    const body = await req.json();
    if (op === "list") {
      let q = db.from("cz_files").select("id,name,team,uploader,expires").eq(
        "ready",
        true,
      ).or("expires.is.null,expires.gt." + new Date().toISOString());
      q = member
        ? q.or("team.eq.true,uploader.eq." + uid)
        : q.eq("uploader", uid);
      const rows =
        checked(await q.order("created", { ascending: false }).limit(500)) ??
          [];
      return json({
        files: rows.map((f) => ({ ...f, mine: f.uploader === uid })),
        member: !!member,
        owner: !!member?.owner,
      });
    }
    if (op === "members" || op === "invite" || op === "removeMember") {
      if (!member?.owner) fail(403, "Owner access required.");
      if (op === "members") {
        return json(
          checked(
            await db.from("cz_members").select("email,owner").order("email"),
          ),
        );
      }
      const target = String(body.email).trim().toLowerCase();
      if (!emailPattern.test(target)) fail(400, "Enter an email address.");
      if (op === "invite") {
        checked(
          await db.from("cz_members").upsert({ email: target }, {
            ignoreDuplicates: true,
          }),
        );
      } else {checked(
          await db.from("cz_members").delete().eq("email", target).eq(
            "owner",
            false,
          ),
        );}
      return json({ ok: true });
    }
    const f = checked(
      await db.from("cz_files").select("*").eq("id", body.file).eq(
        "uploader",
        uid,
      ).maybeSingle(),
    );
    if (!f) fail(404, "File unavailable.");
    if (op === "delete") {
      await removeFile(f.id);
      return json({ ok: true });
    }
    if (f.team && !member) fail(403, "Team access required.");
    if (op === "links") {
      return json(
        checked(
          await db.from("cz_links").select("id,expires,email").eq("file", f.id)
            .gt("expires", new Date().toISOString()),
        ),
      );
    }
    if (op === "revoke") {
      checked(
        await db.from("cz_links").delete().eq("file", f.id).eq("id", body.link),
      );
      return json({ ok: true });
    }
    if (op === "guest") {
      if (
        ![1, 7].includes(body.days) ||
        (body.email && !emailPattern.test(body.email))
      ) fail(400, "Invalid guest settings.");
      const expires = deadline(body.days);
      return json(
        checked(
          await db.from("cz_links").insert({
            file: f.id,
            email: body.email?.trim().toLowerCase() || null,
            expires: f.expires && f.expires < expires ? f.expires : expires,
          }).select("id").single(),
        ),
      );
    }
    fail(400, "Unknown sharing operation.");
  } catch (e) {
    return e instanceof Response
      ? e
      : new Response("Sharing request failed.", { status: 500, headers: cors });
  }
});
