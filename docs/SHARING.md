# Connect clipperZero Sharing

Sharing is optional. History, Saved, and Logins work locally. The pilot uses one Supabase project per team, plus one static HTTPS receiver page. Each person can connect a project they own for personal sharing. To switch to a shared resource, sign out of Sharing, enter the team owner’s project settings and receiver URL, then sign in with your own Google account. Uploads, storage, and quotas belong to the selected project. The app ships with empty connection fields. Team members need Google accounts. The owner configures the project once and shares three public settings with participants. Keep the service role key and Google client secret on the server.

## 1. Create the project

Use Supabase Free and create a dedicated project. Install the Supabase CLI, open Terminal in this repository, and run the commands below with the project reference from the dashboard URL.

    supabase login
    supabase link --project-ref YOUR_PROJECT_REF
    supabase db push
    supabase functions deploy share --no-verify-jwt --use-api

The migration creates private tables and the private cz-files bucket. The function verifies the Google user for signed-in actions. Guest downloads check the link and its expiry on every request. The gateway allows unauthenticated requests so recipients can use links meant for anyone.

In the Supabase SQL Editor, set your team's first owner using your Gmail or Google Workspace address in lowercase:

    insert into public.cz_members (email, owner)
    values ('your-address@example.com', true);

For a personal-only project, use the statement below instead of adding a team owner. Replace the email address with yours. This enables uploads without joining a team. People who only receive links do not need uploader privileges.

    insert into public.cz_uploaders (email) values ('your-address@example.com');

## 2. Publish the receiver page

Copy the web directory into a deployment folder. Edit its config.js with the project URL and publishable key from the Supabase Connect dialog. Upload those three files at the root of a free static HTTPS site, for example using Cloudflare Pages Direct Upload. Use the provider's assigned subdomain. Keep one project per receiver site. Check index.html opens and asks for a complete share link. Record its exact HTTPS URL including the trailing slash if present.

[Cloudflare Pages Direct Upload](https://developers.cloudflare.com/pages/get-started/direct-upload/)

## 3. Connect Google sign-in

In Google Cloud create an OAuth web client. Configure the external audience and email, profile and openid scopes. Register the exact Supabase HTTPS callback shown in Authentication → Sign In / Providers → Google. Paste the client ID and secret in that Supabase provider's settings and enable Google. For a test audience, add pilot users as needed.

In Supabase Authentication → URL Configuration, allow both the exact receiver page URL and clipperzero-sharing://auth/callback as redirect URLs. Set the site URL to the receiver page. The native client uses a system browser sign-in with PKCE. The receiver uses the same Google provider. Verification accepts Gmail and Google-hosted Workspace identities and matches the invited email for restricted access.

[Supabase Google sign-in](https://supabase.com/docs/guides/auth/social-sign-in/auth-google)

## 4. Schedule cleanup

The download handler enforces expiration immediately. To reclaim storage, enable Supabase Cron, pg_net and Vault. Generate a random cleanup secret (for example with openssl rand -hex 32). Store that value as a function secret named CZ_CLEANUP_KEY in the dashboard and as a Vault secret named cz_cleanup_key. In the SQL Editor schedule cleanup, replacing YOUR_PROJECT_REF:

    select cron.schedule('cz-cleanup', '*/10 * * * *', $job$
      select net.http_post(
        url := 'https://YOUR_PROJECT_REF.supabase.co/functions/v1/share?op=cleanup',
        headers := jsonb_build_object('Authorization', 'Bearer ' ||
          (select decrypted_secret from vault.decrypted_secrets where name='cz_cleanup_key')),
        body := '{}'::jsonb
      );
    $job$);

Each run removes up to 100 expired or abandoned uploads plus expired links. Check the Cron and function logs after setup. The project reserves up to 900 MB of uploaded files, including permanent copies. Monitor project-wide storage and transfer in Supabase. Free projects can pause during inactivity.

## 5. Use the Sharing tab

Open the Mac app → Sharing. Include `https://` in the project and receiver URLs. Enter the project URL, publishable key and receiver page URL, then sign in. Share these settings and this walkthrough with team members. An owner can invite or remove email addresses here. Deliver the invitation details to the recipient through your usual messaging app.

Choose a file up to 25 MB, or select a copied file or image under Upload from History or Saved. Team library uploads are available to current members. A personal upload belongs to its sender. Choose Manage to create, copy or revoke a 1-day or 7-day guest link. Optional email verification limits a link to one invited Google address. A guest link expires no later than its file. Keep permanently removes the automatic seven-day deletion of the file. Remove uploaded copy deletes it from this project.

Links open in the recipient's browser, including Safari on iPhone. Open a shared image to preview it or use Download file. A download already saved on another device stays there after you revoke a link.

## Pilot verification

Use sample files and two accounts. Check an anonymous photo link on iPhone, a guest link restricted to one email, rejection of an unrelated account, and a team download after the sender disconnects. Remove the member, revoke the guest link and confirm new downloads fail. Check cleanup removes expired objects. Verify History, Saved and local Logins also work with Sharing signed out.
