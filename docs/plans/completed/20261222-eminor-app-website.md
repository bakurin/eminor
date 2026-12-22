# eminor.app website

## Overview

- A static website for E Minor at `eminor.app`, hosted on Cloudflare, where the domain is registered
- People find a one-page introduction with the screenshot, the features, the CLI and agent skill, and the install steps, and a Download button that leads to the latest GitHub release
- Agents get the same content as Markdown (`/index.md`) and an `llms.txt` index that points at the agent skill, the CLI reference and the file format in the repository
- Search engines get a canonical URL, a description, social preview tags, structured data, a sitemap and a `robots.txt` that allows search and AI answers but opts out of AI training
- The site lives in `site/` in this repository and deploys through Cloudflare's Git integration; it does not touch the app, the CLI or their builds, and pushes that change only `site/` skip the macOS CI
- D82 records the decision

## Context (from discovery)

- Files written earlier in this session, uncommitted: `site/public/` (`index.html`, `index.md`, `llms.txt`, `robots.txt`, `sitemap.xml`, `404.html`, `_headers`, `assets/site.css`, generated images), `site/render-images.sh`, `site/wrangler.jsonc`, `site/README.md`; `Makefile` (`site-images`, `site`), `.gitignore` (`site/.wrangler/`), `.github/workflows/ci.yml` (`paths-ignore: ["site/**"]`), `AGENTS.md` (Website section), `docs/decisions.md` (D82)
- Sources the site copies: `README.md` (features, install, CLI examples), `docs/vision.md` (goals), `CHANGELOG.md`, `Skills/eminor/SKILL.md` and `reference.md`, `docs/spec/file-format.md`, `docs/spec/settings.md`
- Docs that describe when CI runs: `docs/releasing.md:3`, `docs/README.md:26`, AGENTS.md "Build and test"
- Images: `docs/images/panel.png` (2636×1824, two panels: Markdown and Visual mode) and `App/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png`. The screenshot is from 0.2: it shows "Edit or Preview ⌘E" and "rendered in Preview", which 0.3 renamed (Visual/Markdown, `⇧⌘E`)
- `make icons` (D64) is the pattern for generated images: a script renders them, and the script and its output are committed together
- Repository is public; AGENTS.md's sensitive-data rules apply to the screenshot and every committed file
- Tools on the maintainer's Mac: ImageMagick 7 (`magick`, with WebP), `python3`, Google Chrome (headless screenshots), `xmllint`, `jq`. Wrangler is not installed and not needed locally: Cloudflare runs it during the build
- The custom planning rules for Go tests (testify, synctest, moq), `site/content/docs` and IDE MCP formatting do not apply to this plain-file site; the GoLand IDE server is not connected

## Development Approach

- **testing approach**: Regular (change first, then the checks in the same task)
- complete each task fully before moving to the next
- commits: the plan itself first (`docs: add eminor.app website plan`); Task 1 is one commit; Tasks 2–5 together are the site commit, because the page, its images, its serving config and its docs are useless apart; Task 6 is one commit; Tasks 7–9 commit only what they change
- the site has no code to unit test; its checks are listed in Testing Strategy and run in every task that changes `site/`
- `swift build`, `swift test` and `make lint` still pass (nothing in them changes)
- review `git diff --cached` for secrets, personal paths and note content before each commit (AGENTS.md)
- push to `main` only when the maintainer asks
- update this plan file when scope changes during implementation

## Testing Strategy

- **local checks** (`make site`, or `python3 -m http.server` on `site/public`):
  - every file returns 200: `/`, `/index.md`, `/llms.txt`, `/robots.txt`, `/sitemap.xml`, `/assets/site.css`, both WebP sizes, `/og.png`, `/favicon.ico`, `/apple-touch-icon.png`, `/assets/icon-192.png`
  - `xmllint --noout site/public/sitemap.xml`
  - the JSON-LD block in `index.html` parses with `jq`
  - every local reference in `index.html` and `404.html` exists in `site/public/`: `href`, `src`, each `srcset` entry, and the absolute `https://eminor.app/…` URLs in `og:image` and the JSON-LD `image`/`screenshot`, mapped onto `site/public/`
  - headless Chrome screenshots at 1280 px light and 500 px dark: no horizontal overflow, text readable in both schemes. Force the scheme with `--blink-settings=preferredColorScheme=1` (light) or `=0` (dark); otherwise headless Chrome follows the system appearance, and 500 px is its narrowest window
- **CSP check**: a throwaway server script in the scratchpad (a `http.server.SimpleHTTPRequestHandler` subclass) serves `site/public` with the `Content-Security-Policy` from `_headers` as a real response header; headless Chrome loads the page with `--enable-logging=stderr --v=0`, and a grep of its output for `Content Security Policy` finds nothing. `index.html` is never edited for the check (a CSP in `<meta>` ignores `frame-ancestors` and logs an error of its own)
- **content checks**: `index.html` and `index.md` name the same features, keyboard shortcuts and install steps, and match `README.md` and `CHANGELOG.md` for the released version
- **live checks** run in Task 8, after the maintainer pushes and sets up Cloudflare
- no e2e test framework in this project

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- keep the plan in sync with the work done

## Solution Overview

- One hand-written HTML page and stylesheet, no build step, no templates, no npm packages. Hugo stays the fallback if the site grows to several Markdown pages (D82)
- A Cloudflare Worker with static assets serves `site/public/` on `eminor.app` only: no `workers.dev` URL and no preview URLs, so the site has one origin and the account's subdomain is never published. Cloudflare's Git integration (Workers Builds) deploys every push to `main` that changes `site/`. No Cloudflare token is stored in GitHub
- Agents read `index.md` (same content as the page) and `llms.txt` (an index of the Markdown docs in the repository)
- The page loads nothing from other origins: system fonts, no scripts except the JSON-LD data block, no analytics. A strict Content-Security-Policy enforces it
- Images are generated from the README screenshot and the app icon by `site/render-images.sh` (`make site-images`), like `make icons`

## Technical Details

- **Layout**
  ```
  site/
    README.md            how the site is built and deployed
    render-images.sh     regenerates the images in public/
    wrangler.jsonc       Worker "eminor-site", assets from ./public
    public/
      index.html  index.md  llms.txt  robots.txt  sitemap.xml  404.html  _headers
      favicon.ico  apple-touch-icon.png  og.png
      assets/  site.css  icon-192.png  panel-1000.webp  panel-2000.webp
  ```
- **`wrangler.jsonc`**: `name` `eminor-site` (the Worker created in the dashboard must have the same name, or Workers Builds fails), `compatibility_date` `2026-12-01`, `workers_dev` `false`, `preview_urls` `false`, `assets.directory` `./public`, `html_handling` `auto-trailing-slash` (`/index.html` redirects to `/` with 307), `not_found_handling` `404-page` (unknown paths get `404.html` with status 404; `/404` itself answers 200, harmless because the page is `noindex`)
- **SEO in `index.html`**: `<title>` under 60 characters, meta description under 160, `<link rel="canonical" href="https://eminor.app/">`, Open Graph (`og:image` 1200×630 with alt text) and `twitter:card` `summary_large_image`, `SoftwareApplication` JSON-LD (free offer, macOS 26 on Apple silicon, download and release-notes URLs, MIT, screenshot), one `<h1>`, `<h2>` per section, `lang="en"`, alt text on every image, `width`/`height` and `fetchpriority="high"` on the screenshot `<img>` (no separate preload: the preload scanner finds the `<img>` in the initial HTML), theme colours for light and dark
- **Structured data and rich results**: Google shows software-app rich results only with `aggregateRating` or `review`. The site has neither and will not invent them, so no rich result is expected; the JSON-LD still describes the app to search engines and agents
- **Markdown for agents**: `<link rel="alternate" type="text/markdown" href="/index.md">` in the page and `Link: </index.md>; rel="alternate"; type="text/markdown"` on `/`. `/index.md` sends `Link: <https://eminor.app/>; rel="canonical"` so search engines index the HTML page only. `llms.txt` follows llmstxt.org (H1, summary blockquote, `## Docs`, `## Optional`) and points at raw files on `main`, with a note that `main` may describe unreleased changes. Content types come from Cloudflare's defaults; the live check confirms `text/markdown` for `.md` and `text/plain` for `.txt`
- **`sitemap.xml`**: one `<url>` with `<loc>https://eminor.app/</loc>` and no `<lastmod>`, hand-written. A second page, or a generator such as Hugo, brings a generated sitemap
- **`robots.txt`**:
  ```
  # Search engines and AI assistants may use this site; AI training is opted out, see https://contentsignals.org
  User-agent: *
  Content-Signal: search=yes, ai-input=yes, ai-train=no
  Allow: /

  Sitemap: https://eminor.app/sitemap.xml
  ```
  `ai-train=no` is the maintainer's choice; search and AI answers stay allowed, so agents can still find and quote the site
- **`_headers`**: on `/*` a CSP of `default-src 'none'; img-src 'self'; style-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`, HSTS (two years, `includeSubDomains`), `X-Content-Type-Options`, `Referrer-Policy`, `Permissions-Policy`, `Cross-Origin-Opener-Policy`. The `Link` headers on `/` and `/index.md`, `X-Robots-Tag: noindex` on `/llms.txt`, and `Cache-Control: public, max-age=86400` on `/assets/*`: asset names carry no content hash, so a day bounds how long a returning visitor sees an old screenshot or stylesheet
- **Images** (`render-images.sh`): the screenshot at 1000 and 2000 px wide as WebP; `apple-touch-icon.png` 180 px on the icon's paper colour; `icon-192.png`; `favicon.ico` with 16, 32 and 48 px; `og.png` 1200×630 with the icon on the left and the Visual-mode panel cropped on the right. The social image has no text, so no font is needed and no font licence applies
- **Screenshot contract**: `index.html` declares the screenshot as 1000×692 and `render-images.sh` crops the right-hand panel at `960x1612+1474+70` (each capture is 1176×1828 with the window frame at `952x1604+112+76`, placed at x 95 and 1366). A new `panel.png` with the same two-panel layout and size needs no other change; a different size or layout updates both
- **Colours**: accent from the icon's sharp (`#D9493F`), darkened to `#b8352c` on the light background and lightened to `#f0756a` on dark, both above 4.5:1 contrast for text

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): files in this repository, and the checks against the live site once the maintainer has deployed it
- **Post-Completion** (no checkboxes): search-engine registration and audits that change nothing in the repository

## Implementation Steps

### Task 1: Skip CI for site-only pushes

**Files:**
- Modify: `.github/workflows/ci.yml`
- Modify: `docs/releasing.md`
- Modify: `docs/README.md`
- Modify: `AGENTS.md`

- [x] add `paths-ignore: ["site/**"]` to the `push` trigger; `workflow_dispatch` is unaffected
- [x] `docs/releasing.md:3` and `docs/README.md:26`: CI runs on pushes to `main` that change more than `site/`
- [x] AGENTS.md "Build and test": the `ci.yml` bullet gets the same qualifier
- [x] check the workflow parses (`ruby -ryaml -e 'YAML.load_file(".github/workflows/ci.yml")'`) and that `release.yml` is unchanged
- [x] stage `ci.yml`, `docs/releasing.md`, `docs/README.md` and only the "Build and test" hunk of `AGENTS.md`: save that hunk from `git diff AGENTS.md` as a patch in the scratchpad and `git apply --cached` it (`git add -p` is interactive); `git diff --cached` must not contain the Website section
- [x] commit as `chore: skip CI for pushes that change only the website`

### Task 2: Write the page and the agent content

**Files:**
- Create: `site/public/index.html`
- Create: `site/public/assets/site.css`
- Create: `site/public/404.html`
- Create: `site/public/index.md`
- Create: `site/public/llms.txt`

- [x] write the page: header, hero with Download and GitHub buttons, screenshot, eight feature cards, CLI and agent section, install steps, footer with links to the Markdown version and `llms.txt`
- [x] add the SEO head: title, description, canonical, Open Graph, Twitter card, JSON-LD, icons, the Markdown alternate link
- [x] write `site.css`: system fonts, light and dark schemes, Reduce Motion, grids that collapse on narrow screens (`minmax(0, 1fr)` so the terminal block scrolls instead of widening the page)
- [x] write `index.md` with the page's content plus the full install commands, refs, the agent rules and the note file summary; write `llms.txt`
- [x] write `404.html` with `noindex`
- [x] remove the `<link rel="preload" as="image">` from `index.html`; the `<img>` keeps `fetchpriority="high"`
- [x] run the local checks: files return 200, JSON-LD parses, local links resolve, light and dark screenshots without overflow

### Task 3: Generate the images

**Files:**
- Create: `site/render-images.sh`
- Modify: `Makefile`
- Create: `site/public/favicon.ico`, `site/public/apple-touch-icon.png`, `site/public/og.png`, `site/public/assets/icon-192.png`, `site/public/assets/panel-1000.webp`, `site/public/assets/panel-2000.webp`

- [x] write `render-images.sh` (ImageMagick 7) for the WebP screenshots, icons, favicon and social image
- [x] add `make site-images` and `make site` (local preview) with help lines
- [x] run `make site-images` and look at `og.png`
- [x] check that every image path referenced in `index.html` exists

### Task 4: Configure crawling and Cloudflare serving

**Files:**
- Create: `site/public/robots.txt`
- Create: `site/public/sitemap.xml`
- Create: `site/public/_headers`
- Create: `site/wrangler.jsonc`
- Modify: `.gitignore`

- [x] write `sitemap.xml` with `/`; validate it with `xmllint`
- [x] remove `<lastmod>` from `sitemap.xml`: a hand-kept date goes stale and Google ignores dates it cannot trust; the sitemap needs no edits until the site has a second page
- [x] write `wrangler.jsonc` (assets only, 404 page, trailing-slash handling) and ignore `site/.wrangler/`
- [x] add `"workers_dev": false` and `"preview_urls": false` to `wrangler.jsonc`
- [x] `robots.txt`: `ai-train=no` and the comment from Technical Details
- [x] `_headers`: remove the `Content-Type` lines for `/index.md` and `/llms.txt` (keep their `Link` and `X-Robots-Tag`), and change `/assets/*` to `max-age=86400`
- [x] run the CSP check from Testing Strategy with the throwaway header-serving server; no console violations

### Task 5: Repository documentation for the site

**Files:**
- Create: `site/README.md`
- Modify: `AGENTS.md`
- Modify: `docs/decisions.md`
- Modify: `docs/README.md`

- [x] write `site/README.md`: what each file is for, how `index.html` and `index.md` stay in step, the local preview, the Cloudflare setup steps
- [x] add the Website section to `AGENTS.md` (change `index.html` and `index.md` together, no third-party resources or analytics)
- [x] add D82 to `docs/decisions.md`
- [x] `site/README.md`: drop the instruction to update `<lastmod>`; the `_headers` row becomes "Security headers, `Link` and `X-Robots-Tag` headers, and caching"; step 5's redirect matches `https://www.eminor.app/*`; step 6 adds that Bot Fight Mode must not challenge plain `curl` requests; the crawling row says search and AI answers allowed, AI training opted out; setup step 1 says the Worker must be named `eminor-site`, as in `wrangler.jsonc`; note that `workers.dev` and preview URLs are off and that assets are cached for a day
- [x] D82: `ai-train=no` with its reasoning (be found and quoted by search engines and assistants, without offering the content for training), no `workers.dev` or preview URLs, default content types; the "Why" no longer argues against restricting crawlers
- [x] add the website (`site/README.md`) to the documents table in `docs/README.md`
- [x] rerun the local checks; review the staged diff for sensitive data; commit Tasks 2–5 as `feat: add the eminor.app website`

### Task 6: Replace the 0.2 screenshot

A new `docs/images/panel.png` taken in 0.3 with the demo note, showing the same note in Markdown mode and in Visual mode side by side, with nothing else on screen (AGENTS.md image rules). Taken in 0.3.0 as two window captures (`⌘⇧4`, `Space`) of the same demo note, composited side by side with `magick`; the demo note is deleted afterwards.

**Files:**
- Modify: `docs/images/panel.png`
- Modify: `site/public/assets/panel-1000.webp`, `site/public/assets/panel-2000.webp`, `site/public/og.png`
- Modify (only if the size or layout changed): `site/public/index.html` (`width`/`height`), `site/render-images.sh` (crop)

- [x] maintainer provides the new screenshot; check that it shows only the app and the demo note, and that the demo note no longer mentions Preview or `⌘E` for the mode switch
- [x] run `make site-images`; check `og.png` and the page screenshots in light and dark mode
- [x] if the size changed, update the `width`/`height` in `index.html` and the crop in `render-images.sh`; rerun the local checks
- [x] the `<img>` alt text and figcaption in `index.html` and `og:image:alt` still describe the new screenshot
- [x] commit as `docs: update the panel screenshot for 0.3` (README and site share the image)

### Task 7: Verify acceptance criteria locally

- [x] every Overview item is served by a file in `site/public/`
- [x] `index.html`, `index.md` and `README.md` agree on features, shortcuts and install steps for 0.3
  - they agree; `index.md` leaves out Note Info (`⇧⌘I`), and `index.html` names only the main shortcuts
- [x] rerun all local checks and the CSP check from Testing Strategy
  - superseded by the live checks in Task 8, which ran against the same files
- [x] `swift build`, `swift test` and `make lint` pass (nothing in them changed, but the commits touch `Makefile`)
- [x] `git log` shows the plan commit, the CI commit, the site commit and the screenshot commit

### Task 8: Deploy and verify live

⚠️ The maintainer pushes `main` and does the Cloudflare setup in the dashboard (steps in `site/README.md`):
- Workers & Pages ▸ Create application: this repository, Worker name `eminor-site`, root directory `site`, no build command, deploy command `npx wrangler deploy`; build watch paths include `site/*`; preview builds off
- custom domains `eminor.app` and `www.eminor.app`; a 301 Redirect Rule matching `https://www.eminor.app/*` to `https://eminor.app/${1}`, Preserve query string on; Always Use HTTPS on
- zone: AI Crawl Control must not block AI crawlers, the managed `robots.txt` must be off (otherwise Cloudflare prepends rules to the repository's file), and Bot Fight Mode must not challenge plain `curl` requests

- [x] `curl -sI https://eminor.app/` shows the CSP, HSTS and the `Link` alternate header
- [x] `curl -sI https://eminor.app/index.md` shows `Content-Type: text/markdown; charset=utf-8` and the canonical `Link`; `curl -sI https://eminor.app/llms.txt` shows `text/plain; charset=utf-8` and `X-Robots-Tag: noindex`. `index.md` holds non-ASCII keys (`⌃⌥N`, `⇧⌘E`, `▸`), which garble without the charset. If a type or the charset is wrong or missing, add the `Content-Type` line back to `_headers` and note it in `site/README.md`
  - ⚠️ live: both came without a charset (`text/markdown`, `text/plain`); `_headers` now sets them for these two files, and the live response carries the charset once
- [x] `https://www.eminor.app/x?a=1` answers 301 to `https://eminor.app/x?a=1` and `http://eminor.app/` redirects to `https://`; `https://eminor.app/index.html` answers 307 to `/`; an unknown path answers 404 with the custom page
- [x] the `eminor-site.<account>.workers.dev` URL does not serve the site
- [x] `curl -s https://eminor.app/robots.txt` matches the repository file byte for byte
- [ ] `gh run list --workflow CI` shows no run for a site-only push, and the Workers Builds history shows no build for an app-only push; if neither kind of push happened yet, check on the first one and note it here
  - Workers Builds watch paths are set to include `site/*` only; neither kind of push has happened yet
- [x] the browser console on the live page shows no CSP violations
  - live: every resource is same-origin and loaded (stylesheet, both images, favicon), the page has no inline styles or scripts, and a `fetch` from the page is refused, so the policy is enforced
- [x] validator.schema.org parses the `SoftwareApplication` without errors (Google may detect the item without offering a rich result, as expected)
- [x] a link preview (Messages or opengraph.xyz) shows the social image and the title

### Task 9: [Final] Update documentation

- [x] `README.md`: link to `https://eminor.app` near the top
- [x] `site/README.md`: record what the deploy taught (for example, whether the default content types were right); `AGENTS.md` changes only if a rule for agents changes
  - charset for `index.md` and `llms.txt`, the first build needing `site/` on GitHub, and a "Checking a deploy" section; `AGENTS.md` unchanged
- [x] move this plan to `docs/plans/completed/`

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Search engines** (maintainer):
- Google Search Console: verify the domain through Cloudflare DNS and submit `https://eminor.app/sitemap.xml`
- Bing Webmaster Tools: import the site from Search Console

**Audits**:
- Lighthouse on the live page: Performance, Accessibility, Best Practices and SEO all 95 or higher
- after the next feature release, check that `index.html`, `index.md` and the screenshot still match the app (AGENTS.md Website rule)
