import posthog from "posthog-js";

// Cookieless: no cookies, localStorage or sessionStorage, so no consent banner.
// Cookieless mode must also be on in the PostHog project settings, or events are dropped.
// Without a project token, PostHog stays uninitialised and capture() does nothing.
const token = process.env.NEXT_PUBLIC_POSTHOG_PROJECT_TOKEN;

if (token) {
  posthog.init(token, {
    api_host: "/ingest",
    // With a proxied api_host, PostHog needs its own host for the toolbar and links.
    ui_host: "https://eu.posthog.com",
    cookieless_mode: "always",
    defaults: "2026-08-30",
  });
}
