# Gatherly brand

Gatherly is the product name everywhere people can see it (site, emails, app names, labels). Technical names in Salesforce still start with `Gatherly_` / `gatherly`: renaming objects, fields, permission sets or the site URL would lose data or break links (the Razorpay webhook URL and the Turnstile hostname), so they stay. In code, "Gatherly" in a name just means "this app".

## Logo
`G.svg` is the refined G. The logo is that G followed by "atherly" in Forum: the component `c-gatherly-mark` (navbar and footer) takes its colour from the surrounding text and its size from the surrounding font-size. `g_cursive.svg` is the small cursive g with the arrow, used only as the "g" of "gatherrr" in the home title.

## Colours (all defined once, in `lwc/gatherlyTheme/gatherlyTheme.css`)

The founder's green palette. Nothing else is used.

| Token | Hex | Used for |
|---|---|---|
| `--green` | `#0F3B27` | text, dark surfaces, footer, header colour |
| `--lime` | `#92FF55` | main buttons and highlights |
| `--white` | `#F7F9F7` | page background |
| `--orange` | `#FF7036` (text `#B8420F`) | VIP, sold out, warnings |
| `--ice` | `#BFF2F0` | text on green, soft accents |
| `--mint` | `#CFF1D2` | washes and hover fills |

The Event Type "Line Colour" picklist is Green, Orange, Lime, Ice, Mint, one value per colour above.

## Fonts (static resource `GatherlyFonts`, loaded by `c/gatherlyFonts`)

| Role | Font | CSS name |
|---|---|---|
| Headings, logo | Forum | `Forum` |
| Everything else | Comfortaa (variable weight 300-700) | `Comfortaa` |

Both are Google Fonts under the SIL Open Font Licence, so they are free to use on a public site. The `.woff2` files are in `force-app/main/default/staticresources/GatherlyFonts/`; `fonts.css` there declares them.
