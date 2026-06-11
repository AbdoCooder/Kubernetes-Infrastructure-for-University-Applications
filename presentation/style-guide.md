# Visual Style Guide – University Kubernetes Platform

This guide defines the visual language for all project assets:
slides, diagrams, documentation, and any exported reports.
Follow it consistently so all milestones look cohesive.

---

## Colour Palette

| Role | Name | Hex | Usage |
|------|------|-----|-------|
| Primary | Navy | `#1B2A4A` | Title slide backgrounds, table headers, headings |
| Accent | Teal | `#00B4D8` | Underlines, highlights, code text, icons |
| Accent Dark | Teal Dark | `#0077A8` | H3 headings, hover states, links |
| Background | White | `#FFFFFF` | Content slide background |
| Surface | Light Blue | `#F4F7FB` | Highlight boxes, alternating table rows |
| Body Text | Charcoal | `#2D3748` | All body text on white backgrounds |
| Muted | Steel | `#5A6A85` | Captions, page numbers, secondary labels |
| Code BG | Dark Navy | `#1E2D45` | Code block backgrounds |
| Code Text | Sky | `#CDD9EE` | Code block body text |

### Colour Combinations (Contrast-Safe)

| Background | Text | Usage |
|------------|------|-------|
| `#1B2A4A` (Navy) | `#FFFFFF` (White) | Title / divider slides |
| `#1B2A4A` (Navy) | `#00B4D8` (Teal) | Section numbers on divider slides |
| `#FFFFFF` (White) | `#2D3748` (Charcoal) | Standard content slides |
| `#F4F7FB` (Light) | `#1B2A4A` (Navy) | Highlight boxes |
| `#1E2D45` (Code BG) | `#CDD9EE` (Code Text) | Code blocks |

> Do not put teal text on white — contrast ratio is too low for accessibility.

---

## Typography

### Fonts

| Role | Font | Fallback | Size (slides) |
|------|------|----------|---------------|
| Headings | Inter / Segoe UI | Arial, sans-serif | H1: 2em · H2: 1.5em · H3: 1.15em |
| Body | Inter / Segoe UI | Arial, sans-serif | 22px base |
| Code | JetBrains Mono | Courier New, monospace | 0.85em inline · 0.8em block |

### Hierarchy Rules

- **H1** — Slide title or cover title. Navy. Bold.
- **H2** — Section title on content slides. Navy with 3px teal underline.
- **H3** — Sub-section or callout label. Teal Dark. Semi-bold.
- **Body** — Regular weight, 1.5 line height.
- **Caption** — Muted Steel, 0.75em, italics.
- **Code inline** — Teal on dark-navy pill background.

---

## Slide Layout Templates

### Template A — Title / Cover

```
┌──────────────────────────────────────────┐
│  [Navy background]                        │
│                                           │
│           H1  Main Title                 │
│           H2  Subtitle / Technology List │
│                                           │
│           p   Date · Team names          │
└──────────────────────────────────────────┘
```

### Template B — Section Divider

```
┌──────────────────────────────────────────┐
│  [Navy gradient background]               │
│                                           │
│       Teal large number  "01"            │
│       White H2           Section Name    │
│       Muted p            one-line desc   │
└──────────────────────────────────────────┘
```

### Template C — Content (single column)

```
┌──────────────────────────────────────────┐
│  H2 Slide Title                [page #]  │
│  ────────────────────────────────────    │
│                                          │
│  Body text / table / code / diagram      │
│                                          │
│  [Optional: teal-border highlight box]   │
└──────────────────────────────────────────┘
```

### Template D — Two-Column Content

```
┌──────────────────────────────────────────┐
│  H2 Slide Title                [page #]  │
│  ────────────────────────────────────    │
│                                          │
│  Left column        │  Right column      │
│  bullet list /      │  diagram /         │
│  code block         │  table / callout   │
└──────────────────────────────────────────┘
```

---

## Diagram Conventions

### Component Colours

| Component Type | Fill Colour | Border |
|----------------|-------------|--------|
| Control-plane node | `#1B2A4A` (Navy) | none |
| Worker node | `#243B5E` (Dark Navy) | none |
| Application pod | `#00B4D8` (Teal) | none |
| Database pod | `#0077A8` (Teal Dark) | none |
| External traffic / browser | `#F4F7FB` (Light) | `#1B2A4A` 1px |
| Ingress controller | `#00B4D8` (Teal) | none |
| Persistent Volume | `#5A6A85` (Steel) | none |
| Kubernetes Secret | `#E8A838` (Amber) | none |

### Arrow Style

- Data/traffic flow: solid teal arrow `→`
- Logical grouping: dashed navy border
- Management/admin: dotted steel arrow
- Labels: Charcoal, 0.8em, placed above the arrow

### Diagram Tools

Use any of:
- **draw.io / diagrams.net** (export as SVG → commit to repo)
- **Mermaid** (embed in Markdown — renders in GitHub)
- **Excalidraw** (hand-drawn style, export SVG)

All exported diagrams go in `docs/diagrams/` as `.svg` files.
Never commit `.drawio` binary files without the SVG export alongside it.

---

## Code Block Style

- Language tag always specified (` ```bash `, ` ```yaml `, etc.)
- No trailing whitespace
- Commands that require sudo are prefixed with `sudo`
- Placeholder values use `<angle-brackets>` (e.g., `<pod-name>`)
- Output lines are separated from input by a blank line or comment

Example:
````
```bash
kubectl get pods -n student-portal
# NAME                              READY   STATUS    RESTARTS
# student-portal-backend-abc123     1/1     Running   0
```
````

---

## Table Style

- Header row: Navy background, white text, bold
- Alternating rows: white / light-blue (`#F4F7FB`)
- Text align: left for text columns, center for status/icon columns
- Status icons: `✔` (green-implied) for done, `✖` for failed, `⚠` for warning

---

## Screenshot Guidelines

- Crop to the relevant content — no full-desktop screenshots
- Add a thin `#1B2A4A` border (1px) around screenshots
- Caption every screenshot: *Figure N – description (date)*
- Terminal screenshots: use a dark terminal theme (matches the code-block palette)
- Rancher screenshots: capture at 1280 × 800 minimum resolution

---

## Report Document Style

| Element | Spec |
|---------|------|
| Page size | A4 |
| Margins | 2.5 cm all sides |
| Body font | Times New Roman 12pt or Arial 11pt |
| Line spacing | 1.5 |
| Heading 1 | Navy `#1B2A4A`, 18pt, bold |
| Heading 2 | Navy `#1B2A4A`, 14pt, bold |
| Heading 3 | Teal Dark `#0077A8`, 12pt, bold |
| Code font | Courier New 10pt on light-blue `#F4F7FB` background |
| Figure caption | Arial 10pt, italic, centered, below figure |
| Table caption | Arial 10pt, bold, above table |
| Page numbers | Bottom center, Arial 10pt |

---

## File Naming Convention

| Asset type | Pattern | Example |
|------------|---------|---------|
| Diagrams (SVG) | `diagram-<topic>.svg` | `diagram-cluster-topology.svg` |
| Screenshots | `screenshot-<topic>-<milestone>.png` | `screenshot-rancher-dashboard-m4.png` |
| Slide exports (PDF) | `slides-<milestone>.pdf` | `slides-final-presentation.pdf` |
| Report drafts | `report-draft-<version>.pdf` | `report-draft-v2.pdf` |

All assets go in their respective directories:
- Diagrams and screenshots → `docs/diagrams/`
- Slide exports → `presentation/`
- Report drafts → `docs/`
