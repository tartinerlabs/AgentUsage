import type { ReactNode } from "react";
import { AppIcon } from "@/components/app-icon";
import { Mark, type ProviderId, SpriteIcon } from "@/components/icons";
import { HeroTitle } from "@/components/simulation/hero-title";
import { MenuBarStrip } from "@/components/simulation/menu-bar-strip";
import { PhoneAndWidgets, SyncLine } from "@/components/simulation/phone";
import { Popover } from "@/components/simulation/popover";
import { Terminal } from "@/components/simulation/terminal";
import { Toasts } from "@/components/simulation/toasts";
import { SpendWindow } from "@/components/spend-window";

// Nothing on this page depends on the request.
export const ensureStatic = "navigation";

// App Store Connect campaign link: `pt` is the provider token, `ct` names the placement.
const appStoreUrl = (campaign: string) =>
  `https://apps.apple.com/app/apple-store/id6791276836?pt=119121452&ct=${campaign}&mt=8`;

const NAV = [
  ["#iphone", "iPhone"],
  ["#spend", "Spend"],
  ["#setup", "Setup"],
  ["#providers", "Providers"],
  ["#download", "Download"],
];

const PROVIDERS: [ProviderId, string, string, string | null][] = [
  ["claude", "Claude", "Session and weekly windows", "From local logs"],
  [
    "codex",
    "Codex",
    "5-hour, weekly and code review limits",
    "From local logs",
  ],
];

const DETAILS = [
  [
    "Pace",
    "Each bar shows what you have used, with a tick for how far through the window you are. Until a quarter of the window has passed it reads “Too early to estimate”. After that it projects your pace: lasts to reset, or runs out early. A full limit reads “Limit reached” at any time.",
  ],
  [
    "Verdict",
    "One line at the top says what matters now, such as “Claude runs out about 3:40 pm”. The first time there is data, the popover opens that provider.",
  ],
  [
    "Alerts",
    "A notification at 25, 50, 75 and 100% of any tracked limit, and another when a limit you nearly used up resets. On the Mac, iPhone and iPad.",
  ],
  [
    "Private",
    "Provider credentials stay on the Mac. The app reads the sign-ins your tools already have, and only usage totals travel, through your private iCloud.",
  ],
  [
    "Macs",
    "Run it on more than one Mac, then view each machine's spend on its own or all of them combined.",
  ],
  [
    "History",
    "On the Mac, History charts each limit's peak use per day over the last 30 days.",
  ],
];

export default function Home() {
  return (
    <>
      <a
        href="#main"
        className="sr-only focus:not-sr-only focus:absolute focus:top-11 focus:left-3 focus:z-50 focus:bg-surface focus:px-3 focus:py-2"
      >
        Skip to content
      </a>

      <header className="sticky top-0 z-20 flex h-9 items-center gap-4.5 border-b border-line bg-ground/80 px-4 text-[13px] backdrop-blur-lg backdrop-saturate-140 max-xs:gap-2.5 max-xs:px-2.5">
        <a
          href="#top"
          className="flex items-center gap-2 font-bold whitespace-nowrap no-underline"
        >
          <AppIcon size={18} className="rounded" />
          <span>Agent Usage</span>
        </a>
        <nav
          aria-label="Sections"
          className="flex min-w-0 flex-1 gap-4 max-split:hidden"
        >
          {NAV.map(([href, label]) => (
            <a
              key={href}
              href={href}
              className="opacity-85 hover:underline hover:opacity-100"
            >
              {label}
            </a>
          ))}
        </nav>
        <a
          href={appStoreUrl("web-header")}
          className="font-bold whitespace-nowrap hover:underline max-xs:hidden"
        >
          App Store
        </a>
        <MenuBarStrip />
      </header>

      <main id="main">
        <section
          id="top"
          className="mx-auto grid max-w-300 scroll-mt-9 grid-cols-[minmax(0,1fr)_360px] items-start gap-14 px-6 pb-18 max-split:grid-cols-1 max-split:gap-7 max-split:px-4 max-split:pb-14"
        >
          <div className="flex min-w-0 flex-col gap-5 pt-14 max-split:pt-9">
            <Eyebrow>A five-hour session, replayed in about a minute</Eyebrow>
            <HeroTitle />
            <p className="max-w-[34em] text-[1.2rem] leading-normal max-xs:text-[1.08rem]">
              Agent Usage puts your AI coding limits in the Mac menu bar and
              tells you, in plain words, whether each one lasts until it resets.
              Claude and Codex, side by side.
            </p>
            <p className="font-mono text-sm font-medium text-ink-2">
              <span aria-hidden="true" className="font-bold text-brand">
                ↑
              </span>{" "}
              That menu bar is live. Send a few prompts and watch the popover
              change its mind.
            </p>
            <Terminal />
          </div>
          <Popover />
        </section>

        <Band id="iphone">
          <Split>
            <Copy>
              <Eyebrow>iPhone, iPad and widgets</Eyebrow>
              <Display>Leave the desk. The verdict comes with you.</Display>
              <p>
                Your Mac reads your limits and shares usage totals through your
                private iCloud. iPhone and iPad only show what it shares, so
                they never sign in to a provider and hold no credentials. The
                same alerts reach them too.
              </p>
              <p>
                Home Screen widgets carry the same pace bars and symbols, and
                the Lock Screen widget spells out the words. Pin a limit to the
                Lock Screen from the toolbar, or turn on Pin at Limit and it
                pins itself when a short limit runs out, as soon as the app is
                open.
              </p>
              <p className="text-[0.95rem] text-ink-2">
                The phone trails the menu bar by a beat on purpose. It shows the
                last snapshot your Mac shared.
              </p>
              <SyncLine />
            </Copy>
            <PhoneAndWidgets />
          </Split>
        </Band>

        <Band id="spend">
          <Split>
            <Copy>
              <Eyebrow>Spend</Eyebrow>
              <Display>What your usage would cost on the API.</Display>
              <p>
                Spend prices your token use at each provider's API list rates,
                by period and by provider, from the logs your CLIs already keep
                on the Mac. It is not what you paid: your subscription stays a
                flat fee. Run it on several Macs and choose All Macs or any one
                Mac.
              </p>
              <p>
                On the Mac it lives in one window with Usage, Spend and History.
                iPhone and iPad have Usage, Spend and Settings. Year in review
                sits at the bottom of Spend.
              </p>
              <p className="font-mono text-xs font-medium text-ink-2">
                Example figures.
              </p>
            </Copy>
            <SpendWindow />
          </Split>
        </Band>

        <Band id="setup">
          <Eyebrow>Setup</Eyebrow>
          <Display className="mt-3.5">Set it up once, on the Mac.</Display>
          <p className="mt-4.5 max-w-[38em] text-[1.08rem]">
            The Mac does the reading. Give it your home folder, read-only, and
            it finds the logs your coding agents already keep. Everything else
            follows from there.
          </p>
          <div className="mt-9 grid grid-cols-2 gap-6 max-split:grid-cols-1">
            <SetupCard
              where="On your Mac"
              title="Connect your coding agents"
              steps={[
                [
                  "Choose your home folder",
                  "Agent Usage reads the usage logs your CLIs already keep. It lists the folders it will look in first.",
                ],
                [
                  "Agent Usage is in your menu bar",
                  "It tells you which tools it found. Click its icon any time to check your limits.",
                ],
              ]}
              note="Read-only. Logs stay on this Mac; only usage totals sync to your iPhone through your private iCloud."
            />
            <SetupCard
              where="On your iPhone or iPad"
              title="Finish setup on your Mac"
              steps={[
                [
                  "Install Agent Usage on your Mac",
                  "Search for it on the Mac App Store",
                ],
                [
                  "Choose your home folder",
                  "So it can read your CLI usage logs",
                ],
                [
                  "Use the same iCloud account",
                  "Usage then arrives here on its own",
                ],
              ]}
              note="Logs stay on your Mac. Only usage totals sync, through your private iCloud."
            />
          </div>
        </Band>

        <Band id="providers">
          <Eyebrow>Providers</Eyebrow>
          <Display className="mt-3.5">Six tools. One strip.</Display>
          <p className="mt-4.5 max-w-[38em] text-[1.08rem]">
            Limits come from each tool's own account, read on your Mac. Token
            and cost totals are worked out on your Mac from the logs the CLI
            already writes.
          </p>
          <div className="mt-9 overflow-x-auto">
            <table className="w-full min-w-135 border-collapse">
              <thead>
                <tr>
                  {["Tool", "Usage limits", "Tokens and cost"].map((h) => (
                    <th
                      key={h}
                      scope="col"
                      className="border-b border-line py-3.75 pr-4 text-left font-mono text-xs font-medium tracking-eyebrow text-ink-2 uppercase"
                    >
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {PROVIDERS.map(([id, name, limits, tokens]) => (
                  <tr key={id}>
                    <th
                      scope="row"
                      className="border-b border-line py-3.75 pr-4 text-left font-display text-[1.35rem] font-bold whitespace-nowrap"
                    >
                      <Mark
                        id={id}
                        className="mr-3 inline-block align-[-3px] text-xl"
                      />
                      {name}
                    </th>
                    <td className="border-b border-line py-3.75 pr-4">
                      {limits}
                    </td>
                    <td
                      className={`border-b border-line py-3.75 pr-4 ${tokens ? "" : "text-ink-2"}`}
                    >
                      {tokens ?? "Not available"}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Band>

        <Band id="details">
          <Eyebrow>While you are not looking</Eyebrow>
          <Display className="mt-3.5">Quiet until it matters.</Display>
          <dl className="mt-9 grid grid-cols-2 gap-x-14 max-split:grid-cols-1">
            {DETAILS.map(([term, text]) => (
              <div
                key={term}
                className="grid grid-cols-[7.5rem_1fr] gap-4 border-t border-line py-5 max-xs:grid-cols-1 max-xs:gap-1"
              >
                <dt className="font-mono text-xs leading-[1.9] font-medium tracking-eyebrow text-ink-2 uppercase">
                  {term}
                </dt>
                <dd className="text-[1.05rem]">{text}</dd>
              </div>
            ))}
          </dl>
        </Band>

        <Band id="download">
          <div className="grid grid-cols-[auto_1fr] items-center gap-x-10 gap-y-5 max-split:grid-cols-1">
            <AppIcon
              size={120}
              alt="Agent Usage app icon"
              className="self-start max-split:size-22"
            />
            <div className="flex flex-col items-start gap-4.5">
              <Display>Stop finding out the hard way.</Display>
              <p>
                <b>Agent Usage: AI Limit Tracker</b> is out now on the App Store
                for iPhone and iPad. They show what your Mac shares, so the Mac
                app comes first, and it is coming soon to the Mac App Store.
              </p>
              <div className="flex flex-wrap gap-3">
                <a
                  href={appStoreUrl("web-download")}
                  className="inline-flex min-h-13 items-center rounded-full bg-ink px-6.5 text-[1.05rem] font-bold text-ground no-underline hover:opacity-90"
                >
                  Get it for iPhone and iPad
                </a>
                <p className="inline-flex min-h-13 items-center rounded-full border border-line px-6.5 text-[1.05rem] font-bold">
                  Coming soon to the Mac App Store
                </p>
              </div>
            </div>
          </div>
        </Band>
      </main>

      <footer className="mx-auto max-w-300 border-t border-line px-6 pt-7 pb-12 text-[13px] text-ink-2">
        <p>
          Agent Usage is made by Tartiner Labs. It is not affiliated with
          Anthropic or OpenAI. Provider marks belong to their owners. Every
          number on this page is simulated.
        </p>
        <p className="mt-3">
          <a href="/privacy" className="underline hover:text-ink">
            Privacy Policy
          </a>
        </p>
      </footer>

      <Toasts />
    </>
  );
}

function Band({ id, children }: { id: string; children: ReactNode }) {
  return (
    <section id={id} className="scroll-mt-9 border-t border-line">
      <div className="mx-auto max-w-300 px-6 py-20 max-split:px-4 max-split:py-14">
        {children}
      </div>
    </section>
  );
}

function Split({ children }: { children: ReactNode }) {
  return (
    <div className="grid grid-cols-[minmax(0,5fr)_minmax(0,6fr)] items-center gap-14 max-split:grid-cols-1 max-split:gap-10">
      {children}
    </div>
  );
}

function Copy({ children }: { children: ReactNode }) {
  return (
    <div className="flex max-w-[32em] flex-col gap-4.5 text-[1.08rem]">
      {children}
    </div>
  );
}

function Eyebrow({ children }: { children: ReactNode }) {
  return (
    <p className="font-mono text-xs font-medium tracking-eyebrow text-ink-2 uppercase">
      {children}
    </p>
  );
}

function Display({
  children,
  className = "",
}: {
  children: ReactNode;
  className?: string;
}) {
  return (
    <h2
      className={`font-display text-[clamp(2.1rem,5.2vw,4.2rem)] leading-[0.98] font-bold tracking-[-0.035em] text-balance ${className}`}
    >
      {children}
    </h2>
  );
}

function SetupCard({
  where,
  title,
  steps,
  note,
}: {
  where: string;
  title: string;
  steps: [string, string][];
  note: string;
}) {
  return (
    <div className="flex flex-col gap-3.5 rounded-card border border-line bg-surface p-5.5">
      <Eyebrow>{where}</Eyebrow>
      <h3 className="font-display text-[1.4rem] font-bold tracking-[-0.01em]">
        {title}
      </h3>
      <ol className="flex flex-col gap-3">
        {steps.map(([step, detail], i) => (
          <li key={step} className="grid grid-cols-[28px_1fr] gap-2.5">
            <span
              aria-hidden="true"
              className="grid size-6 place-items-center rounded-full bg-track font-mono text-xs font-semibold"
            >
              {i + 1}
            </span>
            <div>
              {step}
              <span className="block text-[0.92rem] text-ink-2">{detail}</span>
            </div>
          </li>
        ))}
      </ol>
      <p className="flex items-start gap-2 border-t border-line pt-3 text-[0.92rem] text-ink-2">
        <SpriteIcon
          id="lock"
          className="mt-0.75 size-3.5 flex-none fill-current"
        />
        {note}
      </p>
    </div>
  );
}
