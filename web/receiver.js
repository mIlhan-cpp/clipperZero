"use strict";
const { project, key } = window.sharingConfig;
const statusLine = document.getElementById("status"),
  login = document.getElementById("login");
const callback = location.origin + location.pathname;
const encode64 = (bytes) =>
  btoa(String.fromCharCode(...new Uint8Array(bytes))).replaceAll("+", "-")
    .replaceAll("/", "_").replaceAll("=", "");
async function signIn() {
  const verifier = encode64(crypto.getRandomValues(new Uint8Array(48)));
  sessionStorage.setItem("cz-verifier", verifier);
  const challenge = encode64(
    await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier)),
  );
  const url = new URL("/auth/v1/authorize", project);
  url.search = new URLSearchParams({
    provider: "google",
    redirect_to: callback,
    code_challenge: challenge,
    code_challenge_method: "s256",
  });
  location.assign(url);
}
async function openFile() {
  if (
    !/^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(project) ||
    !key.startsWith("sb_publishable_")
  ) throw Error("The receiver page needs its project settings.");
  const url = new URL(location.href), code = url.searchParams.get("code");
  const fragment = url.hash.slice(1) ||
    (code && sessionStorage.getItem("cz-link"));
  if (!fragment || !/^(guest|file)=[0-9a-f-]{36}$/i.test(fragment)) {
    throw Error("Open the complete share link from the sender.");
  }
  sessionStorage.setItem("cz-link", fragment);
  let token = sessionStorage.getItem("cz-session") || "";
  const api = project + "/functions/v1/share?";
  if (code) {
    const auth = await fetch(project + "/auth/v1/token?grant_type=pkce", {
      method: "POST",
      headers: { apikey: key, "Content-Type": "application/json" },
      body: JSON.stringify({
        auth_code: code,
        code_verifier: sessionStorage.getItem("cz-verifier"),
      }),
    });
    history.replaceState(null, "", callback + "#" + fragment);
    sessionStorage.removeItem("cz-verifier");
    if (!auth.ok) throw Error("Sign-in expired. Open the link and try again.");
    const session = await auth.json();
    const check = await fetch(api + "op=verify", {
      method: "POST",
      headers: {
        Authorization: "Bearer " + session.access_token,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ providerToken: session.provider_token }),
    });
    if (!check.ok) throw Error(await check.text());
    token = session.access_token;
    sessionStorage.setItem("cz-session", token);
  }
  const res = await fetch(api + "op=download&" + fragment, {
    headers: token ? { Authorization: "Bearer " + token } : {},
    cache: "no-store",
  });
  if (res.status === 401 || res.status === 403) {
    sessionStorage.removeItem("cz-session");
    login.hidden = false;
    statusLine.textContent = await res.text();
    return;
  }
  if (!res.ok) throw Error(await res.text());
  const filename = decodeURIComponent(
    (res.headers.get("Content-Disposition") || "").split(
      "filename*=UTF-8''",
    )[1] || "Shared file",
  );
  const blob = await res.blob(), link = document.getElementById("save");
  link.href = URL.createObjectURL(blob);
  link.download = filename;
  link.hidden = false;
  document.getElementById("name").textContent = filename;
  if (/\.(png|jpe?g|webp|gif)$/i.test(filename)) {
    const img = document.getElementById("preview");
    const type = {
      png: "image/png",
      jpg: "image/jpeg",
      jpeg: "image/jpeg",
      webp: "image/webp",
      gif: "image/gif",
    }[filename.split(".").pop().toLowerCase()];
    img.src = URL.createObjectURL(blob.slice(0, blob.size, type));
    img.alt = filename;
    img.hidden = false;
  }
  statusLine.textContent = "Ready to download.";
}
login.onclick = () => signIn().catch((e) => statusLine.textContent = e.message);
openFile().catch((e) => statusLine.textContent = e.message);
