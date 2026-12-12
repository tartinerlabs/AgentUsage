import type { Metadata } from "next";
import type { ReactNode } from "react";
import { AppIcon } from "@/components/app-icon";

// Nothing on this page depends on the request.
export const ensureStatic = "navigation";

export const metadata: Metadata = {
  title: "Privacy Policy | Agent Usage",
  description:
    "What Agent Usage reads, where it sends it, and how to turn each part off.",
};

const ISSUES = "https://github.com/tartinerlabs/AgentUsage/issues";
const REPORT_A_PROBLEM = "https://reportaproblem.apple.com";

const PROVIDERS: [string, string, string][] = [
  ["Claude", "api.anthropic.com", "Claude Code sign-in in your Keychain"],
  ["Codex", "chatgpt.com, auth.openai.com", "~/.codex/auth.json"],
  ["Grok", "cli-chat-proxy.grok.com, auth.x.ai", "~/.grok/auth.json"],
  ["Antigravity", "cloudcode-pa.googleapis.com", "Its local Google sign-in"],
];

const EVENTS: [string, string][] = [
  ["app_launched", "Platform: macOS, iOS or iPadOS"],
  [
    "onboarding_completed",
    "Whether you skipped it, and whether it was a rerun",
  ],
  ["provider_connected", "Which provider you turned on in Settings"],
  [
    "setting_changed",
    "Which setting and its new value, such as the refresh interval or usage alerts",
  ],
  [
    "live_activity_pinned",
    "Which provider, and whether you or the app pinned it",
  ],
  ["wrapped_shared", "The year of the Wrapped summary you shared"],
];

export default function Privacy() {
  return (
    <>
      <header className="sticky top-0 z-20 flex h-9 items-center border-b border-line bg-ground/80 px-4 text-[13px] backdrop-blur-lg backdrop-saturate-140 max-xs:px-2.5">
        <a
          href="/"
          className="flex items-center gap-2 font-bold whitespace-nowrap no-underline"
        >
          <AppIcon size={18} className="rounded" />
          <span>Agent Usage</span>
        </a>
      </header>

      <main
        id="main"
        className="mx-auto flex max-w-[44rem] flex-col gap-10 px-6 pt-14 pb-20 max-split:px-4 max-split:pt-9"
      >
        <div className="flex flex-col gap-4">
          <h1 className="font-display text-[clamp(2.1rem,5.2vw,3.4rem)] leading-[0.98] font-bold tracking-[-0.035em]">
            Privacy Policy
          </h1>
          <p className="text-ink-2">Last updated 12 December 2026</p>
          <p className="text-[1.08rem]">
            Agent Usage is made by Tartiner Labs. This policy covers the Agent
            Usage app for Mac, iPhone and iPad, its widgets, and this website.
            In short: your provider sign-ins never leave your Mac, your usage
            travels only through your own iCloud, and the only data that reaches
            us is anonymous product analytics, which you can turn off.
          </p>
        </div>

        <Section title="What the Mac app reads">
          <p>
            To show your limits and spend, the Mac app reads data that your AI
            coding tools already keep on your Mac. It reads only the folders you
            give it access to in Settings, and you can turn each provider off.
          </p>
          <ul>
            <li>
              <b>Usage logs</b> from Claude Code, Codex and Grok Build, such as{" "}
              <Code>~/.claude/projects</Code> and <Code>~/.codex/sessions</Code>
              . The app turns them into token counts and estimated cost on your
              Mac. It keeps the totals, not your prompts or code.
            </li>
            <li>
              <b>Sign-ins</b> those tools have already saved, such as Claude
              Code's Keychain item or <Code>~/.codex/auth.json</Code>. The app
              only reads them. It never writes them back, copies them to iCloud
              or sends them to us.
            </li>
          </ul>
          <p>
            The iPhone and iPad apps read no logs and hold no sign-ins. They
            show what your Mac publishes to your iCloud.
          </p>
        </Section>

        <Section title="Who the Mac app contacts">
          <p>
            For live limits, the Mac app asks each provider for your own usage,
            with your own sign-in, exactly as that provider's tool does. The
            request goes straight from your Mac to the provider. Nothing passes
            through us.
          </p>
          <div className="overflow-x-auto rounded-card border border-line bg-surface">
            <table className="w-full text-left text-[0.95rem]">
              <thead className="text-ink-2">
                <tr>
                  <Th>Provider</Th>
                  <Th>Servers</Th>
                  <Th>Sign-in used</Th>
                </tr>
              </thead>
              <tbody>
                {PROVIDERS.map(([name, hosts, signIn]) => (
                  <tr key={name} className="border-t border-line">
                    <Td>{name}</Td>
                    <Td>
                      <Code>{hosts}</Code>
                    </Td>
                    <Td>{signIn}</Td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p>
            Each provider's own privacy policy covers what it does with these
            requests. The Mac app also downloads a public price list from{" "}
            <Code>raw.githubusercontent.com</Code> about once a day, to estimate
            cost. That request carries no data about you.
          </p>
        </Section>

        <Section title="iCloud sync">
          <p>
            Continuity Sync sends your usage from the Mac to your iPhone and
            iPad through the private database of your own iCloud account. We
            cannot read it. It holds:
          </p>
          <ul>
            <li>
              Your limits, how much of each you have used, reset times, plan
              names and spend.
            </li>
            <li>
              For each Mac, a random ID, its computer name and its token and
              cost totals for the last 30 days.
            </li>
          </ul>
          <p>
            Sync is on when you are signed in to iCloud. To stop it and delete
            the synced data, choose <b>Revoke</b> in the app's Sync settings on
            your Mac. You can also remove one Mac from the list of Macs.
          </p>
        </Section>

        <Section title="Anonymous analytics">
          <p>
            To learn which features people use, the app sends a few anonymous
            events to PostHog, in its EU region. Each event carries a random ID
            made for this install, the app version and basic device details such
            as the system version. There is no name, email, account, credential,
            file path, spend or usage figure.
          </p>
          <div className="overflow-x-auto rounded-card border border-line bg-surface">
            <table className="w-full text-left text-[0.95rem]">
              <thead className="text-ink-2">
                <tr>
                  <Th>Event</Th>
                  <Th>What it includes</Th>
                </tr>
              </thead>
              <tbody>
                {EVENTS.map(([event, detail]) => (
                  <tr key={event} className="border-t border-line">
                    <Td>
                      <Code>{event}</Code>
                    </Td>
                    <Td>{detail}</Td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p>
            We do not record your IP address or location, build profiles, use
            the advertising identifier, record your screen or capture what you
            type. Analytics is on by default. To turn it off, switch off{" "}
            <b>Share Anonymous Analytics</b> in Settings on the Mac, iPhone or
            iPad. The app then sends nothing to PostHog.
          </p>
        </Section>

        <Section title="Notifications, widgets and Live Activities">
          <p>
            Usage alerts, reset alerts, widgets and Live Activities are made on
            your device from data already there. The iPhone and iPad apps
            receive silent iCloud notifications only to know when new usage is
            ready.
          </p>
        </Section>

        <Section title="This website">
          <p>
            This site uses Vercel Web Analytics and PostHog, in its EU region,
            to count visits and see how people use the page. Both run without
            cookies or other storage in your browser, do not identify you and
            cannot follow you from one day to the next. The site has no forms
            and no sign-in.
          </p>
        </Section>

        <Section title="What we never do">
          <ul>
            <li>Sell or share your data with advertisers or data brokers.</li>
            <li>Track you across other companies' apps or websites.</li>
            <li>Ask you to create an account with us.</li>
          </ul>
        </Section>

        <Section title="Keeping and deleting data">
          <p>
            Data on your devices stays until you delete the app. Synced data
            stays in your iCloud until you revoke sync or delete it in iCloud
            settings. Analytics events are kept in PostHog for product analysis.
            Because they carry no identity, we cannot tell which events are
            yours.
          </p>
        </Section>

        <Section title="Children">
          <p>
            Agent Usage is a tool for software developers and is not directed at
            children.
          </p>
        </Section>

        <Section title="Purchases and refunds">
          <p>
            Purchases are made through the App Store and handled by Apple. We
            never see your payment details. To ask for a refund, use Apple's{" "}
            <a href={REPORT_A_PROBLEM} className="underline hover:text-brand">
              Report a Problem
            </a>{" "}
            page.
          </p>
        </Section>

        <Section title="Changes and contact">
          <p>
            If this policy changes, we will update this page and its date. For
            questions or requests, open an issue at{" "}
            <a href={ISSUES} className="underline hover:text-brand">
              github.com/tartinerlabs/AgentUsage/issues
            </a>
            .
          </p>
        </Section>
      </main>

      <footer className="mx-auto max-w-[44rem] border-t border-line px-6 pt-7 pb-12 text-[13px] text-ink-2 max-split:px-4">
        <a href="/" className="underline hover:text-ink">
          Back to Agent Usage
        </a>
      </footer>
    </>
  );
}

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="flex flex-col gap-3.5 text-[1.02rem] [&_li]:pl-1 [&_ul]:flex [&_ul]:list-disc [&_ul]:flex-col [&_ul]:gap-2 [&_ul]:pl-5">
      <h2 className="font-display text-[1.5rem] font-bold tracking-[-0.01em]">
        {title}
      </h2>
      {children}
    </section>
  );
}

function Th({ children }: { children: ReactNode }) {
  return <th className="px-4 py-2.5 font-medium">{children}</th>;
}

function Td({ children }: { children: ReactNode }) {
  return <td className="px-4 py-2.5 align-top">{children}</td>;
}

function Code({ children }: { children: ReactNode }) {
  return <code className="font-mono text-[0.88em]">{children}</code>;
}
