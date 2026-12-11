import { postHogMiddleware } from "@posthog/next";

// Only forwards PostHog traffic through /ingest so ad blockers don't drop it.
// No identity cookie: the client runs cookieless.
export default postHogMiddleware({ proxy: true, seedAnonymousCookie: false });

export const config = {
  matcher: ["/ingest/:path*"],
};
