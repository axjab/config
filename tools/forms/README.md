# Ask forms

Saved forms that an interactive omp session can render in its terminal form dialog.

| File | What it asks |
|---|---|
| [new-component.html](new-component.html) | demo component name, class, recipes, priority, file count |
| [all-features.html](all-features.html) | every control type, validation hints, context blocks, SVG, image and Mermaid |
| [deck-demo.html](deck-demo.html) | `<booldeck>` cards with picture, diagram and context |

## Using a form

Each file is a complete HTML document with one `<form>`; keep it self-contained (data URIs or
URLs for pictures, no `script`/`style`/buttons). Ask the assistant to render the file, for example
"render `tools/forms/all-features.html`". The assistant reads it and passes the document as the
`ask` tool's `html` field in an interactive omp session; answers return to the assistant as JSON.
There is no shell command that opens a form on its own.

Constraints of the ask tool: one `<form>`, at most 64 KiB, at least one named control; a form
holding `<booldeck>` holds only cards; `required`, `pattern` and `min`/`max` are checked on submit;
radio/checkbox groups of two or more options get an automatic "Other" row.

The forms were extracted on 2026-12-22 from the `ask` calls in a session transcript; the three
`<form>` bodies are verbatim.
